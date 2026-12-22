// Local, synthetic data only. No account, payment provider, persistence or network calls.
export const paymentDemoCases = [
  { id: 'selection', label: 'Очікування вибору способу оплати', status: 'AwaitingPaymentMethodSelection' },
  { id: 'awaiting', label: 'Очікування авторизації', status: 'AwaitingPaymentAuthorization', nextPaymentOperationCode: 'Authorization' },
  { id: 'rejected', label: 'Авторизацію відхилено (mock)', status: 'AwaitingPaymentAuthorization', providerResult: 'ProviderRejected', nextPaymentOperationCode: 'Authorization' },
  { id: 'uncertain', label: 'Невизначений результат', status: 'AwaitingPaymentAuthorization', isPaymentOutcomeUncertain: true },
  { id: 'authorized', label: 'Авторизацію підтверджено', status: 'AwaitingHandover', isAuthorizationSucceeded: true },
  { id: 'delivered', label: 'Доставлено, очікується списання', status: 'AwaitingPayout', isAuthorizationSucceeded: true, nextPaymentOperationCode: 'Settlement' },
  { id: 'settled', label: 'Списано, очікується виплата', status: 'AwaitingPayout', isAuthorizationSucceeded: true, isSettlementSucceeded: true, nextPaymentOperationCode: 'CourierPayout' },
  { id: 'fulfilled', label: 'Угоду виконано, виплачено', status: 'Fulfilled', isAuthorizationSucceeded: true, isSettlementSucceeded: true, isCourierPayoutSucceeded: true },
  { id: 'cancelled', label: 'Угоду скасовано', status: 'Failed', isAuthorizationSucceeded: true, cancelledAtUtc: '2026-12-20T14:00:00Z' },
  { id: 'inconsistent', label: 'Неузгоджені дані', status: null, hasPaymentInconsistency: true, isAuthorizationSucceeded: true },
  { id: 'missingCommission', label: 'Комісію не визначено', status: 'AwaitingPaymentAuthorization', commissionAmount: null, finalPriceWithCommission: null },
]

export function paymentDemoFixture(id, role) {
  const scenario = paymentDemoCases.find(item => item.id === id)
  if (!scenario) throw new Error('Невідомий тестовий сценарій')
  const { id: _, label, status, cancelledAtUtc, providerResult, ...paymentOverrides } = scenario
  return {
    providerResult,
    raw: {
      dealId: 1, status, isAgreed: true,
      isActive: !['Failed', 'Fulfilled'].includes(status),
      isFinalized: ['Failed', 'Fulfilled'].includes(status),
      cancelledAtUtc, hasDealInconsistency: false,
      myRoles: [role],
      terms: { finalPriceWithoutCommission: 350, currency: 'UAH' },
      payment: {
        commissionAmount: 35, finalPriceWithCommission: 385,
        isAuthorizationSucceeded: false, isSettlementSucceeded: false,
        isCourierPayoutSucceeded: false, isPaymentOutcomeUncertain: false,
        hasPaymentInconsistency: false,
        ...paymentOverrides,
      },
    },
  }
}
