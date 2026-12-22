export const ROLES = ['Deliverer', 'DeliveryRequester']
export const roleName = role => role === 'Deliverer' ? 'Кур’єр' : 'Відправник'

export function validUserId(value) {
  if (typeof value === 'number' && !Number.isSafeInteger(value)) return false
  if (typeof value !== 'number' && typeof value !== 'string') return false
  const id = String(value)
  return /^[1-9]\d{0,18}$/.test(id) && BigInt(id) <= 9223372036854775807n
}

export function profilePath(userId, role, suffix = 'public-profile') {
  if (!validUserId(userId)) throw new Error('Некоректний ідентифікатор користувача.')
  if (!ROLES.includes(role)) throw new Error('Некоректна роль користувача.')
  return `/api/users/${userId}/${suffix}?role=${role}`
}

export const hasCount = value => Number.isSafeInteger(value) && value >= 0
export const hasNumber = value => typeof value === 'number' && Number.isFinite(value)
export function formatNumber(value) {
  return hasNumber(value) ? new Intl.NumberFormat('uk-UA', { maximumFractionDigits: 2 }).format(value) : '—'
}
export function formatPercent(value) {
  return hasNumber(value) && value >= 0 && value <= 100 ? `${formatNumber(value)}%` : '—'
}
export function fullName(data, fallback = 'Користувач') {
  return [data?.givenName, data?.familyName].filter(s => typeof s === 'string' && s.trim()).join(' ').trim() || fallback
}
export function formatDate(value, options = { day: 'numeric', month: 'long', year: 'numeric' }) {
  if (!value) return null
  const d = new Date(value)
  return Number.isNaN(d.getTime()) ? null : new Intl.DateTimeFormat('uk-UA', options).format(d)
}

export function ratingState(rating) {
  if (!rating || !hasCount(rating.reviewCount)) return { kind: 'unknown', count: null, average: null }
  if (rating.hasRating === false && rating.reviewCount === 0 && rating.averageRating == null) {
    return { kind: 'empty', count: 0, average: null }
  }
  if (rating.hasRating === true && rating.reviewCount > 0 && hasNumber(rating.averageRating) && rating.averageRating >= 1 && rating.averageRating <= 5) {
    return { kind: 'rated', count: rating.reviewCount, average: rating.averageRating }
  }
  return { kind: 'unknown', count: rating.reviewCount, average: null }
}

export function validateProfile(data, userId, role) {
  if (!data || !validUserId(data.userId) || String(data.userId) !== String(userId) || data.roleCode !== role) {
    throw new Error('Неочікуваний формат публічного профілю.')
  }
  return data
}

export function profileError(error) {
  switch (error?.status) {
    case 400: return 'Сервер не підтримує запит для цієї ролі.'
    case 401: return 'Сеанс завершено. Поверніться та увійдіть знову.'
    case 403: return 'Для перегляду потрібна активна роль.'
    case 404: return 'Профіль у цій ролі недоступний або не пройшов верифікацію.'
    default: return error?.message || 'Не вдалося завантажити дані.'
  }
}

export function dealProfileTargets(participants, viewerId) {
  return [
    { role: 'Deliverer', userId: participants?.delivererUserId },
    { role: 'DeliveryRequester', userId: participants?.deliveryRequesterUserId },
  ].filter(target => validUserId(target.userId) && String(target.userId) !== String(viewerId))
}
