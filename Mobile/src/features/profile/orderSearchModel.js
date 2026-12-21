import { validUserId, hasNumber, formatNumber } from './profileModel.js'

export const SEARCH_SORTS = ['departureSoonest', 'rewardAsc', 'rewardDesc']

export function searchPath(page = 1, sortBy = 'departureSoonest') {
  if (!Number.isSafeInteger(page) || page < 1 || page > 1000000) throw new Error('Некоректна сторінка.')
  if (!SEARCH_SORTS.includes(sortBy)) throw new Error('Некоректне сортування.')
  return `/api/deliverer/orders/search?page=${page}&pageSize=20&sortBy=${sortBy}`
}

export function parseOrderPage(data, expectedPage) {
  if (!data || !Array.isArray(data.items) || data.page !== expectedPage || typeof data.hasMore !== 'boolean') {
    throw new Error('Неочікуваний формат замовлень.')
  }
  if (data.items.some(item => !item || !validUserId(item.delivererIntentId))) {
    throw new Error('Сервер повернув некоректні ідентифікатори замовлень.')
  }
  return data
}

export function orderAuthor(order, viewerId) {
  const author = order?.authorDelivererUserId
  return validUserId(author) && String(author) !== String(viewerId) ? { userId: author, role: 'Deliverer' } : null
}

export function coords(latitude, longitude) {
  if (!hasNumber(latitude) || !hasNumber(longitude) || Math.abs(latitude) > 90 || Math.abs(longitude) > 180) return 'Координати недоступні'
  return `${latitude.toFixed(5)}, ${longitude.toFixed(5)}`
}

export function rewardLabel(min, max) {
  const valid = value => hasNumber(value) && value >= 0
  if (valid(min) && valid(max) && min <= max) return min === max ? `${formatNumber(min)} грн` : `${formatNumber(min)}–${formatNumber(max)} грн`
  if (valid(min) && !valid(max)) return `Від ${formatNumber(min)} грн`
  if (!valid(min) && valid(max)) return `До ${formatNumber(max)} грн`
  return 'Не вказано'
}
