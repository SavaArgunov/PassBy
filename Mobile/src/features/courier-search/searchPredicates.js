export function cityRouteMatches(candidate, requested) {
  return (!requested?.from || (!!candidate?.from && candidate.from === requested.from))
    && (!requested?.to || (!!candidate?.to && candidate.to === requested.to))
}

export function capacityMatches(capacity, parcel) {
  return ['weight', 'length', 'depth', 'height'].every(key => parcel[key] == null || capacity[key] == null || parcel[key] <= capacity[key])
}

export function rangesOverlap(a, b) {
  if (a.min != null && a.max != null && a.min > a.max) return false
  if (b.min != null && b.max != null && b.min > b.max) return false
  return (a.min == null || b.max == null || a.min <= b.max) && (b.min == null || a.max == null || b.min <= a.max)
}

export function timeMatches(time, criteria) {
  if (criteria.timeFrom === null && criteria.timeTo === null) return true
  if (time == null) return false
  return (criteria.timeFrom === null || time >= criteria.timeFrom)
    && (criteria.timeTo === null || (criteria.timeToExclusive ? time < criteria.timeTo : time <= criteria.timeTo))
}

export function filterCouriers(offers, criteria, routeMatches = cityRouteMatches) {
  return offers.filter(offer => offer.isAvailable && (criteria.ownerId == null || offer.ownerId !== String(criteria.ownerId))
    && routeMatches(offer.route, criteria.route) && capacityMatches(offer.capacity, criteria.packageSize)
    && rangesOverlap(offer.reward, criteria.budget) && timeMatches(offer.departureMs, criteria))
}
