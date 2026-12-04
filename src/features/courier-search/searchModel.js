export class SearchError extends Error {
  constructor(message, code = 'VALIDATION') { super(message); this.code = code }
}

export const isAbsent = value => value == null || (typeof value === 'string' && !value.trim())

export function optionalNumber(value, { positive = false, decimals = 3 } = {}) {
  if (isAbsent(value)) return null
  const text = String(value).trim().replace(',', '.')
  if (!new RegExp(`^\\d+(?:\\.\\d{1,${decimals}})?$`).test(text)) throw new SearchError('Вкажіть коректне числове значення.')
  const number = Number(text)
  if (!Number.isFinite(number) || number < 0 || (positive && number === 0)) throw new SearchError('Вага та габарити мають бути додатними числами.')
  return number
}

export function optionalCoord(value) {
  if (isAbsent(value)) return null
  const text = String(value).trim().replace(',', '.')
  const number = Number(text)
  if (!Number.isFinite(number)) throw new SearchError('Вкажіть коректне числове значення координати.')
  return number
}

export function optionalMoney(value) {
  if (isAbsent(value)) return null
  const text = String(value).trim().replace(',', '.')
  if (!/^\d+(?:\.\d{1,2})?$/.test(text)) throw new SearchError('Вкажіть невід’ємну суму з точністю до копійок.')
  const [whole, fraction = ''] = text.split('.')
  const kopecks = Number(whole) * 100 + Number(fraction.padEnd(2, '0'))
  if (!Number.isSafeInteger(kopecks)) throw new SearchError('Сума завелика для точного розрахунку.')
  return kopecks
}

export function parseLocalDateTime(value) {
  if (isAbsent(value)) return null
  const match = /^(\d{4})-(\d{2})-(\d{2})T(\d{2}):(\d{2})(?::(\d{2}))?$/.exec(value)
  if (!match) throw new SearchError('Вкажіть коректні дату та час.')
  const [year, month, day, hour, minute] = match.slice(1, 6).map(Number)
  const second = Number(match[6] || 0)
  const date = new Date(year, month - 1, day, hour, minute, second)
  if (date.getFullYear() !== year || date.getMonth() !== month - 1 || date.getDate() !== day || date.getHours() !== hour || date.getMinutes() !== minute || date.getSeconds() !== second) {
    throw new SearchError('Дата або час не існують у часовому поясі пристрою.')
  }
  return date.getTime()
}

export function parseUtcDateTime(value) {
  if (isAbsent(value)) return null
  const parts = typeof value === 'string' && /^(\d{4})-(\d{2})-(\d{2})T(\d{2}):(\d{2})(?::\d{2}(?:\.\d+)?)?(?:Z|[+-]\d{2}:\d{2})$/i.exec(value)
  if (!parts) throw new SearchError('Серверний час має містити UTC або часовий зсув.')
  const calendar = new Date(Date.UTC(Number(parts[1]), Number(parts[2]) - 1, Number(parts[3])))
  if (calendar.getUTCFullYear() !== Number(parts[1]) || calendar.getUTCMonth() !== Number(parts[2]) - 1 || calendar.getUTCDate() !== Number(parts[3]) || Number(parts[4]) > 23 || Number(parts[5]) > 59) throw new SearchError('Некоректна серверна дата.')
  const timestamp = Date.parse(value)
  if (!Number.isFinite(timestamp)) throw new SearchError('Некоректний серверний час відправлення.')
  return timestamp
}

function range(min, max) {
  if (min !== null && max !== null && min > max) throw new SearchError('Мінімальна ціна не може перевищувати максимальну.')
  return { min, max }
}

export function normalizeLocalCourier(order, ownerId) {
  if (order.role !== 'courier') return null
  return {
    id: String(order.id),
    ownerId: String(order.ownerUserId ?? order.ownerEmail ?? ownerId),
    coordinates: {
      from: { latitude: optionalCoord(order.startLatitude), longitude: optionalCoord(order.startLongitude) },
      to: { latitude: optionalCoord(order.endLatitude), longitude: optionalCoord(order.endLongitude) },
    },
    departureMs: parseLocalDateTime(order.date),
    capacity: Object.fromEntries(['weight', 'length', 'width', 'height'].map(key => [key === 'width' ? 'depth' : key, optionalNumber(order[key], { positive: true })])),
    reward: range(optionalMoney(order.minPrice), optionalMoney(order.maxPrice)),
    isAvailable: order.status === 'published' && order.visibility === 'public'
      && order.isAvailableAsTarget !== false && !(order.activeDealCount > 0) && !(order.fulfilledDealCount > 0),
    name: order.courierName || 'Кур’єр',
  }
}

export function normalizeApiCourier(dto) {
  return {
    id: String(dto.delivererIntentId),
    ownerId: null,
    coordinates: {
      from: { latitude: Number(dto.startLatitude), longitude: Number(dto.startLongitude) },
      to: { latitude: Number(dto.endLatitude), longitude: Number(dto.endLongitude) },
    },
    departureMs: parseUtcDateTime(dto.departureTimeAtUtc),
    capacity: {
      weight: optionalNumber(dto.availableMaxWeight, { positive: true }),
      length: optionalNumber(dto.availableMaxLength, { positive: true }),
      depth: optionalNumber(dto.availableMaxDepth, { positive: true }),
      height: optionalNumber(dto.availableMaxHeight, { positive: true }),
    },
    reward: range(optionalMoney(dto.minRewardReceived), optionalMoney(dto.maxRewardReceived)),
    isAvailable: true,
    name: null,
  }
}

export function ownOrderContext(order, parcels, ownerId) {
  if (!order || order.role !== 'sender' || order.status !== 'published'
    || !['public', 'private'].includes(order.visibility)
    || order.isAvailableAsInitiator === false || order.activeDealCount > 0 || order.fulfilledDealCount > 0
    || (order.ownerEmail != null && order.ownerEmail !== ownerId)
    || (order.ownerUserId != null && String(order.ownerUserId) !== String(ownerId))) return null
  const parcel = parcels.find(item => item?.id === order.parcelId)
  if (!parcel) return null

  const x1 = optionalCoord(order.startLatitude)
  const y1 = optionalCoord(order.startLongitude)
  const x2 = optionalCoord(order.endLatitude)
  const y2 = optionalCoord(order.endLongitude)
  if (x1 === null || y1 === null || x2 === null || y2 === null) return null

  const packageSize = Object.fromEntries(['weight', 'length', 'width', 'height'].map(key => {
    const value = optionalNumber(parcel[key], { positive: true })
    if (value === null) throw new SearchError('У посилки не вказано вагу або всі габарити.')
    return [key === 'width' ? 'depth' : key, value]
  }))

  return {
    id: String(order.id),
    ownerId,
    order,
    parcel,
    coordinates: {
      from: { latitude: x1, longitude: y1 },
      to: { latitude: x2, longitude: y2 },
    },
    packageSize,
    budget: range(optionalMoney(order.minPrice), optionalMoney(order.maxPrice)),
  }
}

export function getEligibleContexts(data, ownerId) {
  const contexts = []
  let excluded = 0
  for (const order of data.orders) {
    try {
      const context = ownOrderContext(order, data.parcels, ownerId)
      if (context) contexts.push(context)
      else if (order?.role === 'sender') excluded += 1
    } catch {
      if (order?.role === 'sender') excluded += 1
    }
  }
  return { contexts, excluded }
}

export function initialFilters(context) {
  return {
    areaDelta: '0.1',
    timeMode: 'any',
    day: '',
    fromTime: '',
    toTime: '',
    minPrice: context?.order.minPrice ?? '',
    maxPrice: context?.order.maxPrice ?? '',
    sort: 'default',
  }
}

export function initialManualFilters() {
  return {
    ...initialFilters(),
    startLatitude: '',
    startLongitude: '',
    endLatitude: '',
    endLongitude: '',
    weight: '',
    length: '',
    depth: '',
    height: '',
  }
}

export function buildCriteria(context, filters, { mode = 'order', ownerId = context?.ownerId } = {}) {
  if (!['order', 'manual'].includes(mode)) throw new SearchError('Невідомий режим пошуку.')
  if (mode === 'order' && !context) throw new SearchError('Оберіть власне доступне замовлення.')

  const areaDelta = isAbsent(filters.areaDelta) ? 0 : optionalNumber(filters.areaDelta, { positive: false, decimals: 6 })
  const extraBudget = range(optionalMoney(filters.minPrice), optionalMoney(filters.maxPrice))
  let budget = extraBudget
  if (mode === 'order') {
    const minima = [context.budget.min, extraBudget.min].filter(value => value !== null)
    const maxima = [context.budget.max, extraBudget.max].filter(value => value !== null)
    budget = { min: minima.length ? Math.max(...minima) : null, max: maxima.length ? Math.min(...maxima) : null }
  }

  const coordinates = mode === 'order'
    ? context.coordinates
    : {
      from: { latitude: optionalCoord(filters.startLatitude), longitude: optionalCoord(filters.startLongitude) },
      to: { latitude: optionalCoord(filters.endLatitude), longitude: optionalCoord(filters.endLongitude) },
    }

  const packageSize = mode === 'order'
    ? context.packageSize
    : Object.fromEntries(['weight', 'length', 'depth', 'height'].map(key => [key, optionalNumber(filters[key], { positive: true })]))

  let timeFrom = null, timeTo = null, timeToExclusive = false
  if (filters.timeMode === 'day') {
    if (mode === 'order' || !isAbsent(filters.day)) {
      if (!/^\d{4}-\d{2}-\d{2}$/.test(filters.day)) throw new SearchError('Оберіть дату відправлення.')
      timeFrom = parseLocalDateTime(`${filters.day}T00:00`)
      const nextDay = new Date(timeFrom)
      nextDay.setDate(nextDay.getDate() + 1)
      timeTo = nextDay.getTime()
      timeToExclusive = true
    }
  } else if (filters.timeMode === 'interval') {
    timeFrom = parseLocalDateTime(filters.fromTime)
    timeTo = parseLocalDateTime(filters.toTime)
    if (mode === 'order' && timeFrom === null && timeTo === null) throw new SearchError('Вкажіть початок або кінець часового інтервалу.')
    if (timeFrom !== null && timeTo !== null && timeFrom > timeTo) throw new SearchError('Початок інтервалу не може бути пізніше завершення.')
  } else if (filters.timeMode !== 'any') throw new SearchError('Невідомий режим часу.')

  return {
    ownerId: mode === 'order' ? context.ownerId : ownerId,
    coordinates,
    areaDelta,
    packageSize,
    budget,
    timeFrom,
    timeTo,
    timeToExclusive,
  }
}

export const formatNumber = value => new Intl.NumberFormat('uk-UA', { maximumFractionDigits: 6 }).format(value)
export const formatMoney = value => `${new Intl.NumberFormat('uk-UA', { minimumFractionDigits: value % 100 ? 2 : 0, maximumFractionDigits: 2 }).format(value / 100)} грн`
export function formatRange(reward) {
  if (reward.min !== null && reward.max !== null) return `${formatMoney(reward.min)} – ${formatMoney(reward.max)}`
  if (reward.min !== null) return `від ${formatMoney(reward.min)}`
  if (reward.max !== null) return `до ${formatMoney(reward.max)}`
  return 'Винагороду не вказано'
}