// API Sprint 3–4, penguin-backend 1382e3f.
// Keep live response mapping independent from the Sprint 2 demo model.
const labels = {
  Draft: 'Чернетка',
  AwaitingPaymentMethodSelection: 'Очікується вибір способу оплати',
  AwaitingPaymentAuthorization: 'Очікується авторизація оплати',
  AwaitingHandover: 'Очікується передавання',
  InTransit: 'Посилка в дорозі',
  AwaitingPayout: 'Доставлено · очікується виплата',
  Fulfilled: 'Угоду виконано',
  Failed: 'Угоду не виконано',
}
const roles = {
  Deliverer: 'Кур’єр',
  DeliveryRequester: 'Замовник',
  Sender: 'Відправник',
  Receiver: 'Отримувач',
}
export const roleLabel = role => roles[role] || role
export const statusLabel = deal =>
  deal?.cancelledAtUtc ? 'Скасовано' :
    labels[deal?.status] || deal?.status || 'Стан не визначено'

export function dateText(value) {
  if (!value) return '—'
  // SQL DateTime values can arrive without a timezone; AtUtc means UTC.
  const text = String(value)
  const date = new Date(/T/.test(text) && !/(Z|[+-]\d\d:\d\d)$/i.test(text) ? text + 'Z' : text)
  return Number.isNaN(date.getTime()) ? '—' :
    date.toLocaleString('uk-UA')
}

export function priceText(value, currency) {
  if (value == null || !Number.isFinite(Number(value))) return 'Не вказано'
  if (typeof currency !== 'string' || !/^[A-Z]{3}$/.test(currency)) return String(value)
  return new Intl.NumberFormat('uk-UA', { style: 'currency', currency }).format(Number(value))
}

export function coordinateText(lat, lon) {
  return Number.isFinite(lat) && Number.isFinite(lon)
    ? lat.toFixed(5) + ', ' + lon.toFixed(5) : 'Не вказано'
}

function validId(id) {
  return Number.isSafeInteger(id) && id > 0
}

export function checkDeal(raw, expectedId) {
  if (!raw || !validId(raw.dealId) || (expectedId != null && raw.dealId !== expectedId) ||
      !raw.participants || !raw.terms || !raw.payment || !Array.isArray(raw.myRoles)) {
    throw new Error('Неочікуваний формат угоди. Перевірте версію backend.')
  }
  return raw
}

export async function readDeal(api, id) {
  const raw = checkDeal(await api.get(id), id)
  const [stage, history, completion] = await Promise.all([
    api.stage(id),
    api.history(id),
    api.completion(id),
  ])
  if (!stage || stage.dealId !== id ||
      !history || history.dealId !== id || !Array.isArray(history.changes) ||
      !completion || completion.dealId !== id || typeof completion.isCompleted !== 'boolean') {
    throw new Error('Неочікуваний формат етапів доставки.')
  }
  const changes = [...history.changes].sort((a, b) => a.sequence - b.sequence)
  const handover = changes.find(event => event.stage === 'Handover') || null
  const delivery = changes.find(event => event.stage === 'Delivery') || null
  const last = changes.at(-1) || null
  const consistent = changes.length <= 2 &&
    changes.every(event => ['Handover', 'Delivery'].includes(event.stage) && !!event.changedAtUtc) &&
    changes.filter(event => event.stage === 'Handover').length <= 1 &&
    changes.filter(event => event.stage === 'Delivery').length <= 1 &&
    (!delivery || !!handover) &&
    (stage.currentStage ?? null) === (last?.stage ?? null) &&
    stage.dealStatus === raw.status && completion.dealStatus === raw.status &&
    completion.isCompleted === !!delivery &&
    (!completion.isCompleted || !!completion.completedAtUtc)
  return { raw, stage, changes, completion, handover, delivery, consistent }
}

export function actionsFor(details) {
  const { raw, handover, delivery, completion, consistent } = details
  const blocked = !consistent || !raw.status || raw.isExecutionBlocked !== false ||
    raw.hasDealInconsistency !== false || raw.payment.hasPaymentInconsistency !== false ||
    raw.payment.isPaymentOutcomeUncertain !== false
  const active = !blocked && raw.isActive === true && raw.isFinalized === false &&
    raw.isAgreed === true && raw.payment.isAuthorizationSucceeded === true &&
    raw.participants.areDeliveryParticipantsActive === true
  const pickup = active && raw.status === 'AwaitingHandover' && !handover && !delivery
  const dropoff = active && raw.status === 'InTransit' && !!handover && !delivery && !completion.isCompleted
  const isCourier = raw.myRoles.includes('Deliverer')
  return {
    blocked,
    canScanPickup: !!(isCourier && pickup),
    canScanDelivery: !!(isCourier && dropoff),
    canCheckPickupCode: !!(!isCourier && raw.myRoles.includes('Sender') && pickup),
    canCheckDeliveryCode: !!(!isCourier && raw.myRoles.includes('Receiver') && dropoff),
  }
}

export function deliveryTimeline(details) {
  const { raw, handover, delivery, completion } = details
  const failed = raw.status === 'Failed' || !!raw.cancelledAtUtc
  const paid = raw.status === 'Fulfilled' && raw.isFinalized === true
  const items = [
    { title: 'Угоду погоджено', done: raw.isAgreed === true, date: raw.agreedAtUtc },
    { title: 'Оплату авторизовано', done: raw.payment.isAuthorizationSucceeded === true },
    { title: 'Посилку передано кур’єру', done: !!handover, date: handover?.changedAtUtc },
    { title: 'Посилку вручено отримувачу', done: completion.isCompleted === true && !!delivery,
      date: completion.isCompleted ? completion.completedAtUtc : null },
    { title: 'Угоду виконано', done: paid },
  ]
  const current = failed || !details.consistent || actionsFor(details).blocked
    ? -1 : items.findIndex(item => !item.done)
  return items.map((item, index) => ({
    ...item, state: item.done ? 'completed' : index === current ? 'current' : 'pending',
  }))
}

export function participantText(userId, participantId) {
  if (participantId == null && userId == null) return 'Не призначено'
  if (participantId == null) return 'Користувач №' + userId
  return 'Учасник №' + participantId +
    (userId == null ? ' · без прив’язаного акаунта' : ' · користувач №' + userId)
}
