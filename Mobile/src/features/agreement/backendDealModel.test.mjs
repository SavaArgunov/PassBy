import test from 'node:test'
import assert from 'node:assert/strict'
import { actionsFor, readDeal, deliveryTimeline, participantText, priceText, checkDeal } from './backendDealModel.js'
import { dealsApi } from '../../api.js'

const base = {
  dealId: 118, interactionContextId: 135, delivererIntentId: 131, deliveryRequesterIntentId: 137,
  status: 'AwaitingHandover', isAgreed: true, isActive: true, isFinalized: false,
  hasDealInconsistency: false, isExecutionBlocked: false,
  myRoles: ['Deliverer'],
  participants: { delivererUserId: 87, deliveryRequesterUserId: 88,
    senderUserId: 88, receiverUserId: null, senderParticipantId: 235, receiverParticipantId: 236,
    areDeliveryParticipantsActive: true },
  terms: { finalPriceWithoutCommission: 350, currency: 'UAH' },
  payment: { isAuthorizationSucceeded: true, hasPaymentInconsistency: false, isPaymentOutcomeUncertain: false },
}
const handover = { sequence: 1, previousStage: null, stage: 'Handover', changedAtUtc: '2026-12-18T12:00:00Z', changedByUserId: 87 }
const delivery = { sequence: 2, previousStage: 'Handover', stage: 'Delivery', changedAtUtc: '2026-12-18T13:00:00Z', changedByUserId: 87 }
function fixture(raw = base, changes = [], extra = {}) {
  return {
    get: async () => raw,
    stage: async () => ({ dealId: 118, dealStatus: raw.status, currentStage: changes.at(-1)?.stage ?? null, lastChange: changes.at(-1) ?? null }),
    history: async () => ({ dealId: 118, changes }),
    completion: async () => ({ dealId: 118, dealStatus: raw.status, isCompleted: changes.some(e => e.stage === 'Delivery'), completedAtUtc: changes.find(e => e.stage === 'Delivery')?.changedAtUtc ?? null }),
    ...extra,
  }
}
test('courier can confirm pickup only on initial authorized stage; guest is distinct', async () => {
  const d = await readDeal(fixture(), 118)
  assert.equal(d.consistent, true)
  assert.equal(actionsFor(d).canScanPickup, true)
  assert.equal(actionsFor(d).canScanDelivery, false)
  assert.equal(actionsFor(d).canCheckPickupCode, false)
  assert.equal(participantText(null,236), 'Учасник №236 · без прив’язаного акаунта')
  assert.equal(deliveryTimeline(d)[2].state, 'current')
})
test('requester who is sender may test code access; cannot scan', async () => {
  const d = await readDeal(fixture({ ...base, myRoles: ['DeliveryRequester', 'Sender'] }), 118)
  assert.equal(actionsFor(d).canCheckPickupCode, true)
  assert.equal(actionsFor(d).canScanPickup, false)
  assert.equal(actionsFor(d).canCheckDeliveryCode, false)
})
test('requester alone cannot get receiver code', async () => {
  const d = await readDeal(fixture({ ...base, status: 'InTransit', myRoles: ['DeliveryRequester'] }, [handover]), 118)
  assert.equal(actionsFor(d).canCheckDeliveryCode, false)
  assert.equal(actionsFor(d).canScanDelivery, false)
})
test('courier scans delivery only after actual Handover', async () => {
  const d = await readDeal(fixture({ ...base, status: 'InTransit' }, [handover]), 118)
  assert.equal(actionsFor(d).canScanPickup, false)
  assert.equal(actionsFor(d).canScanDelivery, true)
  assert.equal(deliveryTimeline(d)[2].date, handover.changedAtUtc)
})
test('physical delivery differs from final completion', async () => {
  const d = await readDeal(fixture({ ...base, status: 'AwaitingPayout' }, [handover,delivery]), 118)
  assert.equal(d.completion.isCompleted,true)
  assert.equal(deliveryTimeline(d)[3].done,true)
  assert.equal(deliveryTimeline(d)[4].done,false)
  assert.equal(actionsFor(d).canScanDelivery,false)
})
test('no repeat actions once fulfilled', async () => {
  const d = await readDeal(fixture({ ...base, status: 'Fulfilled', isActive: false, isFinalized: true }, [handover,delivery]), 118)
  assert.equal(deliveryTimeline(d)[4].done,true)
  assert.equal(actionsFor(d).canScanDelivery,false)
})
test('inconsistency, unknown status, blocked execution, and uncertain payment cannot authorize scanning', async () => {
  for (const raw of [
    {...base, status:null}, {...base, isExecutionBlocked:true}, {...base, hasDealInconsistency:true},
    {...base, payment:{...base.payment,isPaymentOutcomeUncertain:true}},
    {...base, payment:{...base.payment,isAuthorizationSucceeded:false}},
  ]) {
    const d = await readDeal(fixture(raw),118)
    assert.equal(actionsFor(d).canScanPickup,false)
  }
  const d = await readDeal(fixture(base,[],{stage:async()=>({dealId:118,dealStatus:'InTransit',currentStage:'Handover'})}),118)
  assert.equal(d.consistent,false)
  assert.equal(actionsFor(d).canScanPickup,false)
})
test('missing new DTO or wrong id rejected, absent price not zero', () => {
  assert.throws(()=>checkDeal({dealId:118}),/формат/)
  assert.throws(()=>checkDeal(base,117),/формат/)
  assert.equal(priceText(null,'UAH'),'Не вказано')
})
test('request payloads and structured QR issuance error match current backend', async () => {
  const calls = []
  globalThis.sessionStorage = {getItem:()=> 'synthetic-test-auth',removeItem:()=>{}}
  const originalFetch = globalThis.fetch
  globalThis.fetch = async (path,options) => {
    calls.push([path,options])
    if (path.endsWith('confirmation-codes')) return new Response(JSON.stringify({code:'code_issuance_unavailable',message:'Not available'}),{status:409})
    return new Response('{}')
  }
  try {
    await dealsApi.confirmHandover(118,'FAKE-PICKUP')
    await dealsApi.confirmDelivery(118,'FAKE-DELIVERY')
    await assert.rejects(dealsApi.codes(118),e=>e.status===409 && e.code==='code_issuance_unavailable')
    assert.deepEqual(JSON.parse(calls[0][1].body),{stage:'Handover',pickupCode:'FAKE-PICKUP'})
    assert.deepEqual(JSON.parse(calls[1][1].body),{deliveryCode:'FAKE-DELIVERY'})
    assert.equal(calls[0][0],'/api/deals/118/stage')
    assert.equal(calls[1][0],'/api/deals/118/completion')
    assert.equal(calls[0][1].headers.Authorization,'Bearer synthetic-test-auth')
  } finally {globalThis.fetch=originalFetch;delete globalThis.sessionStorage}
})
