import { readDeal } from './backendDealModel.js'

// SCRUM-297: read-only payment details are restricted to the contracting parties.
const flags = [
  'isAuthorizationSucceeded', 'isSettlementSucceeded', 'isCourierPayoutSucceeded',
  'isAuthorizationCancellationSucceeded', 'isPaymentRefundSucceeded',
  'isPaymentOutcomeUncertain', 'hasPaymentInconsistency',
]
const amounts = ['finalPriceWithoutCommission', 'commissionAmount', 'finalPriceWithCommission']
export function validPaymentDetail(value, id) {
  return value?.dealId === id && typeof value.currency === 'string' &&
    /^[A-Z]{3}$/.test(value.currency) &&
    amounts.every(key => value[key] === null || (typeof value[key] === 'number' && Number.isFinite(value[key]) && value[key] >= 0)) &&
    flags.every(key => value[key] === null || typeof value[key] === 'boolean') &&
    ['lastOperationCode', 'lastAttemptStatusCode'].every(key => value[key] === null || typeof value[key] === 'string')
}

export async function readPaymentDetail(api, raw) {
  if (!raw.myRoles.some(role => role === 'DeliveryRequester' || role === 'Deliverer') || raw.isAgreed !== true) {
    return { status: 'not-applicable' }
  }
  try {
    const data = await api.payment(raw.dealId)
    if (!validPaymentDetail(data, raw.dealId)) return { status: 'unavailable' }
    return { status: 'available', data }
  } catch (error) {
    if (error?.status === 401) throw error
    if (error?.status === 403) return { status: 'forbidden' }
    return { status: 'unavailable' }
  }
}

export async function readDealWithPayment(api, id) {
  const details = await readDeal(api, id)
  const paymentDetail = await readPaymentDetail(api, details.raw)
  return { ...details, paymentDetail }
}
