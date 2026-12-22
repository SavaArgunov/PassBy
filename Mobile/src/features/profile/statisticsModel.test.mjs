import test from 'node:test'
import assert from 'node:assert/strict'
import { parseStatistics, noActivity, parseGeography, project, fitViewport, markerPosition, panViewport, visibleTiles, MAP_WIDTH, MAP_HEIGHT } from './statisticsModel.js'
import { statisticsApi, profileApi } from './profileApi.js'

const empty = {
  dealsAndDeliveries: { totalDealCount: 0, agreedDealCount: 0, activeDealCount: 0, draftDealCount: 0, fulfilledDealCount: 0, failedDealCount: 0, undefinedDealCount: 0, handoverConfirmedCount: 0, deliveryConfirmedCount: 0, dealSuccessRatePercent: null },
  uniqueUsers: { uniqueCounterpartyCount: 0, uniqueMutualCounterpartyCount: 0 },
  roles: { delivererInteractionCount: 0, deliveryRequesterInteractionCount: 0, mostPopularRoleCode: null, isRolePopularityTied: false },
  interactions: { totalInteractionCount: 0, unilateralInteractionCount: 0, mutualInteractionCount: 0, rejectedInteractionCount: 0 },
}
test('valid zero-activity data and missing response differ', () => {
  assert.equal(noActivity(parseStatistics(empty)), true)
  assert.equal(noActivity(parseStatistics({ ...empty, roles: { ...empty.roles, delivererInteractionCount: 2 } })), false)
  assert.throws(() => parseStatistics({}))
  assert.throws(() => parseStatistics({ ...empty, dealsAndDeliveries: { ...empty.dealsAndDeliveries, fulfilledDealCount: null } }))
})
test('null coordinates are omitted without zero substitution; null counters retained', () => {
  const valid = { latitude: 0, longitude: 0, activityPointCount: null, distinctDealCount: 0, activityRank: null }
  const parsed = parseGeography({ items: [valid, { latitude: null, longitude: 30 }, { latitude: 91, longitude: 30 }] })
  assert.equal(parsed.omitted, 2)
  assert.deepEqual(parsed.points, [{ ...valid, key: 0 }])
  assert.deepEqual(parseGeography({ items: [] }), { points: [], omitted: 0 })
  assert.throws(() => parseGeography({}))
})
test('Mercator orientation: north above, west left', () => {
  const lviv = project(49.84, 24.03), kyiv = project(50.45, 30.52)
  assert.ok(lviv.x < kyiv.x && kyiv.y < lviv.y)
  assert.ok(Math.abs(project(0, 0).y - 0.5) < 1e-10)
})
test('fit contains actual activity points and visible tiles bounded to world', () => {
  const points = [{ latitude: 49.84, longitude: 24.03 }, { latitude: 50.45, longitude: 30.52 }, { latitude: 46.48, longitude: 30.73 }]
  const view = fitViewport(points)
  for (const point of points) {
    const pos = markerPosition(point, view)
    assert.ok(pos.x >= 0 && pos.x <= MAP_WIDTH && pos.y >= 0 && pos.y <= MAP_HEIGHT)
  }
  assert.ok(visibleTiles(view).every(tile => tile.x >= 0 && tile.y >= 0 && tile.x < 2 ** tile.z && tile.y < 2 ** tile.z))
  assert.ok(panViewport(view, 100, 0).x > view.x)
})
test('one point and zero coordinates fit without NaN', () => {
  const p = { latitude: 0, longitude: 0 }
  const view = fitViewport([p])
  assert.equal(markerPosition(p, view).x, MAP_WIDTH / 2)
  assert.ok(Math.abs(markerPosition(p, view).y - MAP_HEIGHT / 2) < 1e-8)
})
test('statistics API requests use /me, reviews enforce actual contract', async () => {
  const oldFetch = globalThis.fetch
  const oldStorage = Object.getOwnPropertyDescriptor(globalThis, 'sessionStorage')
  const calls = []
  Object.defineProperty(globalThis, 'sessionStorage', { configurable: true, value: { getItem: () => 'test-only-token' } })
  globalThis.fetch = async (path, opts) => { calls.push([path, opts.headers.Authorization]); return { ok: true, json: async () => ({}) } }
  try {
    await statisticsApi.mine()
    await statisticsApi.geography()
    await profileApi.reviews(42, 'Deliverer', 1, 'dateAsc')
    assert.deepEqual(calls, [
      ['/api/statistics/me', 'Bearer test-only-token'],
      ['/api/statistics/me/geography', 'Bearer test-only-token'],
      ['/api/users/42/reviews?role=Deliverer&page=1&pageSize=20&sortBy=dateAsc', 'Bearer test-only-token'],
    ])
    assert.throws(() => profileApi.reviews(42, 'Deliverer', 1000001))
    assert.throws(() => profileApi.reviews(42, 'Deliverer', 1, 'dateUnknown'))
  } finally {
    globalThis.fetch = oldFetch
    if (oldStorage) Object.defineProperty(globalThis, 'sessionStorage', oldStorage)
    else delete globalThis.sessionStorage
  }
})
