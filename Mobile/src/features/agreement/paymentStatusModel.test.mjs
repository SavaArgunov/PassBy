import test from 'node:test'
import assert from 'node:assert/strict'
import { paymentStatusView } from './paymentStatusModel.js'
import { paymentDemoFixture, paymentDemoCases } from './paymentDemoFixtures.js'
const customer = 'DeliveryRequester'
const courier = 'Deliverer'
const read = (id, role = customer, demo = false) => {
  const { raw, providerResult } = paymentDemoFixture(id, role)
  return paymentStatusView(raw, demo ? { demoProviderResult: providerResult } : {})
}
test('requester sees actual server amounts including commission, courier amount and total', () => {
  const result = read('fulfilled')
  assert.match(result.requester.total, /385/)
  assert.match(result.requester.commission, /35/)
  assert.match(result.requester.reward, /350/)
  assert.equal(result.courier, null)
})
test('courier only sees own agreed reward and payout; nonfinancial participant gets no panel', () => {
  const result = read('fulfilled', courier)
  assert.equal(result.requester, null)
  assert.match(result.courier.reward, /350/)
  assert.equal(result.courier.payout.tone, 'success')
  for (const role of ['Sender', 'Receiver', 'Unknown']) assert.equal(read('fulfilled', role), null)
})
test('missing commission is not treated as zero or calculated using an invented rate', () => {
  const result = read('missingCommission').requester
  assert.equal(result.commission, 'Не вказано')
  assert.equal(result.total, 'Не вказано')
})
test('zero commission is displayed; currency is from deal terms', () => {
  const { raw } = paymentDemoFixture('fulfilled', customer)
  raw.terms.currency = 'USD'
  raw.payment.commissionAmount = 0
  raw.payment.finalPriceWithCommission = 350
  const view = paymentStatusView(raw).requester
  assert.match(view.commission, /0/)
  assert.notEqual(view.commission, 'Не вказано')
  assert.match(view.total, /350/)
  assert.doesNotMatch(view.total, /грн|₴/)
})
test('authorization alone is not settlement or payout', () => {
  const result = read('authorized').requester
  assert.equal(result.authorization.tone, 'success')
  assert.notEqual(result.settlement.tone, 'success')
  assert.notEqual(read('authorized', courier).courier.payout.tone, 'success')
})
test('delivery does not establish a successful settlement; settlement is not payout', () => {
  assert.notEqual(read('delivered').requester.settlement.tone, 'success')
  assert.equal(read('settled').requester.settlement.tone, 'success')
  assert.notEqual(read('settled', courier).courier.payout.tone, 'success')
})
test('confirmed final status uses separate authorization, settlement and payout flags', () => {
  assert.equal(read('fulfilled').requester.authorization.tone, 'success')
  assert.equal(read('fulfilled').requester.settlement.tone, 'success')
  assert.equal(read('fulfilled', courier).courier.payout.tone, 'success')
})
test('false live authorization flag is not an explicit provider rejection', () => {
  assert.equal(read('awaiting').requester.authorization.tone, 'neutral')
  assert.equal(read('rejected').requester.authorization.tone, 'neutral')
  assert.match(read('rejected').message, /не розрізняє/)
})
test('only synthetic explicit provider rejection displays rejection', () => {
  const result = read('rejected', customer, true)
  assert.equal(result.requester.authorization.tone, 'error')
  assert.notEqual(result.requester.settlement.tone, 'success')
  assert.match(result.message, /Тестове/)
})
test('uncertain state warns against repeated payments', () => {
  const result = read('uncertain')
  assert.equal(result.requester.authorization.tone, 'warning')
  assert.match(result.message, /не повторюйте/)
})
test('cancelled deal never labels historical authorization as current hold or invents a refund', () => {
  const result = read('cancelled')
  assert.match(result.requester.authorization.label, /було/)
  assert.match(result.message, /Стан повернення коштів не надається/)
  assert.notEqual(result.requester.settlement.tone, 'success')
})
test('inconsistency takes precedence over contradictory success flags', () => {
  const result = read('inconsistent')
  assert.equal(result.requester.authorization.tone, 'warning')
  assert.equal(read('inconsistent', courier).courier.payout.tone, 'warning')
})
test('missing flags or missing status never imply successful transaction', () => {
  const { raw } = paymentDemoFixture('fulfilled', customer)
  delete raw.payment.isPaymentOutcomeUncertain
  assert.equal(paymentStatusView(raw).requester.authorization.tone, 'warning')
  const empty = { ...raw, status: null }
  assert.equal(paymentStatusView(empty).requester.settlement.tone, 'warning')
})
test('all synthetic scenarios are renderable for each supported role', () => {
  for (const item of paymentDemoCases) {
    for (const role of [customer, courier]) assert.ok(read(item.id, role, true))
  }
})
