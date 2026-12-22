import test from 'node:test'
import assert from 'node:assert/strict'
import { dealsApi } from '../../api.js'
import { paymentDemoFixture } from './paymentDemoFixtures.js'
import { paymentStatusView } from './paymentStatusModel.js'
import { readPaymentDetail, validPaymentDetail } from './paymentDetailSource.js'

function fixture(scenario = 'rejected', role = 'DeliveryRequester') {
  const { raw } = paymentDemoFixture(scenario, role)
  const data = {
    dealId: raw.dealId, currency: raw.terms.currency, finalPriceWithoutCommission: raw.terms.finalPriceWithoutCommission,
    ...raw.payment, isAuthorizationCancellationSucceeded: false, isPaymentRefundSucceeded: false,
    lastOperationCode: 'Authorization', lastAttemptStatusCode: 'ProviderRejected',
  }
  return { raw, data }
}
const view = (raw, data) => paymentStatusView(raw, { paymentDetail: { status: 'available', data } })

test('explicit rejection from detailed backend response is shown without demo message', () => {
  const { raw, data } = fixture()
  assert.equal(validPaymentDetail(data, raw.dealId), true)
  const result = view(raw, data)
  assert.equal(result.requester.authorization.tone, 'error')
  assert.match(result.message, /відхилено/)
  assert.doesNotMatch(result.message, /Тестове/)
})
test('unknown or another operation result never becomes authorization failure', () => {
  const { raw, data } = fixture()
  for (const patch of [{ lastOperationCode:'Settlement' }, { lastAttemptStatusCode:null }, { isAuthorizationSucceeded:null }]) {
    assert.notEqual(view(raw, { ...data, ...patch }).requester.authorization.tone, 'error')
  }
})
test('uncertainty takes precedence over rejection; previous operation cannot authorize retry', () => {
  const { raw, data } = fixture('uncertain')
  const result = view(raw, data)
  assert.equal(result.requester.authorization.tone, 'warning')
  assert.match(result.message, /не повторюйте/)
})
test('differing snapshots are not presented as a verified transaction', () => {
  const { raw, data } = fixture()
  assert.equal(view(raw,{...data,isAuthorizationSucceeded:true}).requester.authorization.tone,'warning')
  assert.equal(view(raw,{...data,commissionAmount:30}).requester.settlement.tone,'warning')
})
test('successful earlier authorization is not reversed by a historical rejected attempt', () => {
  const { raw, data } = fixture('fulfilled')
  assert.equal(view(raw,data).requester.authorization.tone,'success')
})
test('cancellation and refund only use explicit server facts', () => {
  const { raw, data } = fixture('cancelled')
  assert.match(view(raw,{...data,isAuthorizationCancellationSucceeded:true}).message,/Скасування авторизації підтверджено/)
  assert.match(view(raw,{...data,isPaymentRefundSucceeded:true}).message,/Повернення коштів підтверджено/)
})
test('read detail only for signed contracting parties and preserve nullable data', async () => {
  const { raw, data } = fixture()
  const nullable = { ...data, isAuthorizationSucceeded:null, lastAttemptStatusCode:null }
  let calls = 0
  const api = { payment: async id => { calls++; assert.equal(id, raw.dealId); return nullable } }
  assert.deepEqual(await readPaymentDetail(api,raw),{status:'available',data:nullable})
  assert.equal((await readPaymentDetail(api,{ ...raw,myRoles:['Receiver'] })).status,'not-applicable')
  assert.equal((await readPaymentDetail(api,{ ...raw,isAgreed:false })).status,'not-applicable')
  assert.equal(calls,1)
  assert.equal(validPaymentDetail({...data,dealId:999},raw.dealId),false)
  assert.equal(validPaymentDetail({...data,isAuthorizationSucceeded:'yes'},raw.dealId),false)
})
test('access and server errors are handled without fabricating a rejected payment', async () => {
  const { raw } = fixture()
  for (const status of [403,404,409,500]) {
    const read = await readPaymentDetail({payment:async()=>{throw Object.assign(new Error('test'),{status})}},raw)
    assert.equal(read.status,status===403?'forbidden':'unavailable')
    const result = paymentStatusView(raw,{paymentDetail:read})
    if (status===403) assert.equal(result,null)
    else {
      assert.notEqual(result.requester.authorization.tone,'error')
      assert.match(result.detailNotice,/недоступний/)
    }
  }
  await assert.rejects(readPaymentDetail({payment:async()=>{throw Object.assign(new Error('test'),{status:401})}},raw),{status:401})
})
test('GET payment path is read-only and carries existing bearer session', async () => {
  const originalFetch=globalThis.fetch
  globalThis.sessionStorage = {getItem:()=> 'synthetic-test-auth',removeItem:()=>{}}
  let request
  globalThis.fetch=async (path,options)=>{ request={path,options}; return new Response('{}') }
  try {
    await dealsApi.payment(33)
    assert.equal(request.path,'/api/deals/33/payment')
    assert.ok(!request.options.method || request.options.method==='GET')
    assert.equal(request.options.headers.Authorization,'Bearer synthetic-test-auth')
  } finally {globalThis.fetch=originalFetch;delete globalThis.sessionStorage}
})
