// Display the Sprint 3–4 DealPaymentState contract without inventing transaction facts.
// Read explicit provider outcomes from the restricted SCRUM-297 payment endpoint.
import { priceText } from './backendDealModel.js'

const state = (label, tone = 'neutral') => ({ label, tone })
const amount = (value, currency) => (
  typeof value === 'number' && Number.isFinite(value) && value >= 0
    ? priceText(value, currency) : 'Не вказано'
)

export function paymentStatusView(raw, { demoProviderResult = null, paymentDetail = null } = {}) {
  const summary = raw?.payment || {}
  const detail = paymentDetail?.status === 'available' ? paymentDetail.data : null
  const p = detail || summary
  const t = detail ? { finalPriceWithoutCommission: detail.finalPriceWithoutCommission, currency: detail.currency } : raw?.terms || {}
  const roles = Array.isArray(raw?.myRoles) ? raw.myRoles : []
  const isRequester = roles.includes('DeliveryRequester')
  const isCourier = roles.includes('Deliverer')
  if ((!isRequester && !isCourier) || paymentDetail?.status === 'forbidden') return null

  // Two independent GETs can observe different database states. Do not interpret
  // a stale rejection or inconsistent success as a new financial result.
  const snapshotMismatch = !!detail && (
    ['isAuthorizationSucceeded', 'isSettlementSucceeded', 'isCourierPayoutSucceeded',
      'isPaymentOutcomeUncertain', 'hasPaymentInconsistency',
      'commissionAmount', 'finalPriceWithCommission'].some(key =>
        summary[key] != null && detail[key] != null && summary[key] !== detail[key]) ||
    (raw?.terms?.currency && raw.terms.currency !== detail.currency) ||
    (raw?.terms?.finalPriceWithoutCommission != null &&
      raw.terms.finalPriceWithoutCommission !== detail.finalPriceWithoutCommission)
  )
  const rejected = detail?.lastOperationCode === 'Authorization' &&
    detail?.lastAttemptStatusCode === 'ProviderRejected'
  const detailNotice = paymentDetail?.status === 'unavailable'
    ? 'Детальний результат платежу недоступний. Показано стан із загальних деталей угоди.' : null

  const cancelled = !!raw.cancelledAtUtc || raw.status === 'Failed'
  const inconsistent = p.hasPaymentInconsistency === true || raw.hasDealInconsistency === true || snapshotMismatch
  const uncertain = p.isPaymentOutcomeUncertain === true
  const incomplete = typeof p.hasPaymentInconsistency !== 'boolean' ||
    typeof p.isPaymentOutcomeUncertain !== 'boolean' ||
    typeof raw.hasDealInconsistency !== 'boolean' || !raw.status
  const requested = raw.isAgreed === true
  const noMethod = raw.status === 'AwaitingPaymentMethodSelection'
  const submitted = p.isAuthorizationSucceeded === true
  const settled = p.isSettlementSucceeded === true
  const paid = p.isCourierPayoutSucceeded === true

  let authorization, settlement, payout, message = null
  if (inconsistent || incomplete) {
    authorization = settlement = payout = state('Стан не підтверджено', 'warning')
    message = 'Платіжний стан не узгоджено або не визначено. Оновіть деталі угоди.'
  } else {
    authorization = submitted
      ? state(cancelled ? 'Авторизацію було підтверджено' : 'Авторизацію підтверджено', 'success')
      : uncertain ? state('Результат невизначений', 'warning')
      : p.isAuthorizationSucceeded !== false ? state('Стан не визначено', 'warning')
      : cancelled ? state('Не підтверджено')
      : !requested ? state('Очікується погодження')
      : noMethod ? state('Очікується вибір способу оплати')
      : (rejected || demoProviderResult === 'ProviderRejected')
        ? state('Не вдалося авторизувати оплату', 'error')
        : state('Авторизацію ще не підтверджено')

    settlement = settled
      ? state('Списання підтверджено', 'success')
      : uncertain ? state('Результат невизначений', 'warning')
      : p.isSettlementSucceeded !== false ? state('Стан не визначено', 'warning')
      : cancelled ? state('Списання не підтверджено')
      : state('Списання ще не підтверджено')

    payout = paid
      ? state('Виплату підтверджено', 'success')
      : uncertain ? state('Результат невизначений', 'warning')
      : p.isCourierPayoutSucceeded !== false ? state('Стан не визначено', 'warning')
      : cancelled ? state('Виплату не підтверджено')
      : state('Виплату ще не підтверджено')

    if (uncertain) {
      message = 'Результат платіжної операції невизначений. Оновіть деталі; не повторюйте платіж, доки результат не з’ясовано.'
    } else if (cancelled) {
      message = detail?.isPaymentRefundSucceeded === true
        ? 'Угоду не виконано. Повернення коштів підтверджено.'
        : detail?.isAuthorizationCancellationSucceeded === true
          ? 'Угоду не виконано. Скасування авторизації підтверджено.'
          : detail ? 'Угоду не виконано. Повернення коштів не підтверджено.'
            : 'Угоду не виконано. Стан повернення коштів не надається цим API.'
    } else if (isRequester && rejected && p.isAuthorizationSucceeded === false && !noMethod && requested) {
      message = 'Останню спробу авторизації відхилено. Резервування коштів не підтверджено.'
    } else if (isRequester && demoProviderResult === 'ProviderRejected' && !submitted) {
      message = 'Тестове відхилення авторизації. Кошти не підтверджено як зарезервовані.'
    } else if (isRequester && submitted && !settled && p.isSettlementSucceeded === false) {
      message = 'Авторизацію підтверджено. Остаточне списання ще не підтверджено.'
    } else if (isRequester && !submitted && requested && !noMethod) {
      message = detail
        ? 'Сервер ще не підтвердив авторизацію.'
        : 'Сервер ще не підтвердив авторизацію. API не розрізняє очікування та відхилення.'
    }
  }

  return {
    message, detailNotice,
    requester: isRequester ? {
      reward: amount(t.finalPriceWithoutCommission, t.currency),
      commission: amount(p.commissionAmount, t.currency),
      total: amount(p.finalPriceWithCommission, t.currency),
      authorization, settlement,
    } : null,
    courier: isCourier ? {
      reward: amount(t.finalPriceWithoutCommission, t.currency),
      payout,
    } : null,
  }
}
