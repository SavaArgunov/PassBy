function coordInArea(candidateValue, requestedValue, delta) {
  if (requestedValue == null) return true
  if (candidateValue == null || !Number.isFinite(candidateValue)) return false
  return Math.abs(candidateValue - requestedValue) <= delta
}

export function coordinateAreaMatches(candidateCoords, requestedCoords, delta = 0) {
  if (!requestedCoords) return true
  const fromReq = requestedCoords.from || {}
  const toReq = requestedCoords.to || {}
  const fromCand = candidateCoords?.from || {}
  const toCand = candidateCoords?.to || {}

  return coordInArea(fromCand.latitude, fromReq.latitude, delta)
    && coordInArea(fromCand.longitude, fromReq.longitude, delta)
    && coordInArea(toCand.latitude, toReq.latitude, delta)
    && coordInArea(toCand.longitude, toReq.longitude, delta)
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

export function filterCouriers(offers, criteria) {
  return offers.filter(offer =>
    offer.isAvailable
    && (criteria.ownerId == null || offer.ownerId !== String(criteria.ownerId))
    && coordinateAreaMatches(offer.coordinates, criteria.coordinates, criteria.areaDelta ?? 0)
    && capacityMatches(offer.capacity, criteria.packageSize)
    && rangesOverlap(offer.reward, criteria.budget)
    && timeMatches(offer.departureMs, criteria)
  )
}