export const SORT_OPTIONS = [
  ['default', 'За замовчуванням'], ['price-asc', 'Від дешевих до дорогих'],
  ['price-desc', 'Від дорогих до дешевих'], ['departure', 'Найближче відправлення'],
]

function nullLast(a, b, direction = 1) {
  if (a == null && b == null) return 0
  if (a == null) return 1
  if (b == null) return -1
  return (a - b) * direction
}

function departureCompare(a, b, now) {
  const group = value => value == null ? 2 : value >= now ? 0 : 1
  const delta = group(a) - group(b)
  if (delta) return delta
  return nullLast(a, b, group(a) === 1 ? -1 : 1)
}

export function sortCouriers(offers, sort = 'default', now = Date.now()) {
  if (sort === 'default') return [...offers]
  const comparator = {
    'price-asc': (a, b) => nullLast(a.reward.min, b.reward.min),
    'price-desc': (a, b) => nullLast(a.reward.min, b.reward.min, -1),
    departure: (a, b) => departureCompare(a.departureMs, b.departureMs, now),
  }[sort]
  if (!comparator) throw new Error('Невідоме сортування.')
  return offers.map((offer, index) => ({ offer, index })).sort((a, b) => comparator(a.offer, b.offer)
    || (a.offer.id < b.offer.id ? -1 : a.offer.id > b.offer.id ? 1 : a.index - b.index)).map(item => item.offer)
}
