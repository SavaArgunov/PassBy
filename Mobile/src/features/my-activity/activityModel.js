export const roles = [
  ['sender', 'Замовник'],
  ['courier', 'Кур’єр'],
]

export const filters = [
  ['all', 'Усі'],
  ['published', 'Публічні'],
  ['private', 'Приватні'],
  ['draft', 'Чернетки'],
  ['cancelled', 'Скасовані'],
]

export function availableRoles(progress) {
  const granted = new Set([...(progress?.roles ?? []), progress?.role])
  return roles.map(([role]) => role).filter(role => granted.has(role))
}

export function orderStatus(order) {
  if (['Draft', 'Published', 'Private', 'Cancelled'].includes(order.orderStatusCode)) {
    return order.orderStatusCode.toLowerCase()
  }
  if (order.status === 'draft' || order.status === 'cancelled') return order.status
  if (order.status === 'published') return order.visibility === 'private' ? 'private' : 'published'
  return null
}

export function orderAvailability(order) {
  if (orderStatus(order) === 'cancelled') return 'cancelled'
  if (Number(order.fulfilledDealCount) > 0) return 'fulfilled'
  if (order.activeDealId != null || Number(order.activeDealCount) > 0) return 'in-deal'
  if (orderStatus(order) === 'draft') return 'draft'
  if (order.isAvailableAsInitiator === true) return 'available'
  if (order.isAvailableAsInitiator === false) return 'unavailable'
  return 'unknown'
}

export function filterOrders(orders, role, filter, granted) {
  if (!granted.includes(role)) return []
  return orders.filter(order => order.role === role &&
    (filter === 'all' || orderStatus(order) === filter))
}

export function activeChats(chats) {
  return chats.filter(chat => ['Unilateral', 'Mutual'].includes(chat.interactionStatusCode) &&
    chat.isArchived === false)
}

export function rewardText({ minPrice, maxPrice }) {
  const present = value => value != null && value !== ''
  if (present(minPrice) && present(maxPrice)) return String(minPrice) === String(maxPrice)
    ? `${minPrice} грн` : `${minPrice}–${maxPrice} грн`
  if (present(minPrice)) return `від ${minPrice} грн`
  if (present(maxPrice)) return `до ${maxPrice} грн`
  return 'не вказано'
}

export function dimensionsText({ length, width, height }) {
  const dimensions = [length, width, height]
  if (dimensions.every(value => value == null || value === '')) return null
  return `${dimensions.map(value => value == null || value === '' ? '—' : value).join('×')} см`
}

export function dateText(value, timeOnly = false) {
  if (!value) return null
  const date = new Date(value)
  if (!Number.isFinite(date.getTime())) return null
  const time = new Intl.DateTimeFormat('uk-UA', { hour: '2-digit', minute: '2-digit' }).format(date)
  if (timeOnly) return time
  const day = new Intl.DateTimeFormat('uk-UA', { day: 'numeric', month: 'long' }).format(date)
  return `${day}, ${time}`
}

// IDs are scoped by order role. The target screen gets the exact selection.
export function relatedScreen(action, item, selectedRole, granted) {
  switch (action) {
    case 'add-parcel':
      return granted.includes('sender') ? { screen: 'parcel-form', role: 'sender' } : null
    case 'edit-parcel':
      return granted.includes('sender') && item?.id != null
        ? { screen: 'parcel-form', role: 'sender', parcelId: item.id } : null
    case 'create-order':
      return granted.includes(selectedRole)
        ? { screen: 'order-form', role: selectedRole, parcelId: selectedRole === 'sender' ? item?.id : undefined } : null
    case 'order-details':
      return item?.id != null && granted.includes(item.role)
        ? { screen: 'order-details', role: item.role, orderId: item.id } : null
    case 'deal':
      return item?.activeDealId != null && granted.includes(item.role)
        ? { screen: 'deal', id: item.activeDealId, item } : null
    case 'chat':
      return item?.interactionContextId != null && activeChats([item]).length
        ? { screen: 'chat', id: item.interactionContextId, item } : null
    default:
      return null
  }
}
