import { hasCount } from './profileModel.js'

const GROUP_FIELDS = {
  dealsAndDeliveries: ['totalDealCount', 'agreedDealCount', 'activeDealCount', 'draftDealCount', 'fulfilledDealCount', 'failedDealCount', 'undefinedDealCount', 'handoverConfirmedCount', 'deliveryConfirmedCount'],
  uniqueUsers: ['uniqueCounterpartyCount', 'uniqueMutualCounterpartyCount'],
  roles: ['delivererInteractionCount', 'deliveryRequesterInteractionCount'],
  interactions: ['totalInteractionCount', 'unilateralInteractionCount', 'mutualInteractionCount', 'rejectedInteractionCount'],
}

export function parseStatistics(data) {
  if (!data || !Object.keys(GROUP_FIELDS).every(group => data[group] && GROUP_FIELDS[group].every(field => hasCount(data[group][field])))) {
    throw new Error('Неочікуваний формат статистики.')
  }
  return data
}

export function noActivity(data) {
  return Object.entries(GROUP_FIELDS).every(([group, fields]) => fields.every(field => data[group][field] === 0))
}

export function parseGeography(data) {
  if (!Array.isArray(data?.items)) throw new Error('Неочікуваний формат географічної статистики.')
  const points = data.items.flatMap((item, index) => {
    if (!item || typeof item.latitude !== 'number' || typeof item.longitude !== 'number' ||
      !Number.isFinite(item.latitude) || !Number.isFinite(item.longitude) ||
      Math.abs(item.latitude) > 90 || Math.abs(item.longitude) > 180) return []
    return [{ ...item, key: index }]
  })
  return { points, omitted: data.items.length - points.length }
}

export const TILE = 256
export const MAP_WIDTH = 360
export const MAP_HEIGHT = 260
const MAX_LAT = 85.05112878
const clamp = (x, min, max) => Math.min(max, Math.max(min, x))

// World Mercator normalized coordinates; geography points are already aggregated
// by the server, no inferred routes or distances.
export function project(latitude, longitude) {
  const radians = clamp(latitude, -MAX_LAT, MAX_LAT) * Math.PI / 180
  return {
    x: (longitude + 180) / 360,
    y: clamp((1 - Math.log(Math.tan(Math.PI / 4 + radians / 2)) / Math.PI) / 2, 0, 1),
  }
}

export function fitViewport(points) {
  const coords = points.map(p => project(p.latitude, p.longitude))
  if (!coords.length) return { x: 0.587, y: 0.346, zoom: 5 }
  const xs = coords.map(p => p.x), ys = coords.map(p => p.y)
  const minX = Math.min(...xs), maxX = Math.max(...xs), minY = Math.min(...ys), maxY = Math.max(...ys)
  const zoom = Math.floor(Math.log2(Math.min(
    (MAP_WIDTH - 52) / (TILE * Math.max(maxX - minX, 0.00001)),
    (MAP_HEIGHT - 52) / (TILE * Math.max(maxY - minY, 0.00001))
  )))
  return { x: (minX + maxX) / 2, y: (minY + maxY) / 2, zoom: clamp(zoom, 1, 13) }
}

export function mapGeometry(viewport) {
  const world = TILE * 2 ** viewport.zoom
  return { world, left: viewport.x * world - MAP_WIDTH / 2, top: viewport.y * world - MAP_HEIGHT / 2 }
}

export function markerPosition(point, viewport) {
  const p = project(point.latitude, point.longitude)
  const { world, left, top } = mapGeometry(viewport)
  return { x: p.x * world - left, y: p.y * world - top }
}

export function panViewport(viewport, dx, dy) {
  const { world } = mapGeometry(viewport)
  return { ...viewport, x: clamp(viewport.x + dx / world, 0, 1), y: clamp(viewport.y + dy / world, 0, 1) }
}

export function visibleTiles(viewport) {
  const { left, top } = mapGeometry(viewport)
  const size = 2 ** viewport.zoom
  const tiles = []
  for (let x = Math.floor(left / TILE); x <= Math.floor((left + MAP_WIDTH) / TILE); x++) {
    for (let y = Math.floor(top / TILE); y <= Math.floor((top + MAP_HEIGHT) / TILE); y++) {
      if (x < 0 || y < 0 || x >= size || y >= size) continue
      tiles.push({ x, y, z: viewport.zoom, left: x * TILE - left, top: y * TILE - top })
    }
  }
  return tiles
}
