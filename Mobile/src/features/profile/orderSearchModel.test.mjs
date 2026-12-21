import test from 'node:test'
import assert from 'node:assert/strict'
import { searchPath, parseOrderPage, orderAuthor, coords, rewardLabel } from './orderSearchModel.js'
import { publishedOrdersApi } from './profileApi.js'

test('search query matches exact server page and sorting, without fabricated filters', () => {
  assert.equal(searchPath(2, 'rewardAsc'), '/api/deliverer/orders/search?page=2&pageSize=20&sortBy=rewardAsc')
  assert.throws(() => searchPath(0, 'rewardAsc'))
  assert.throws(() => searchPath(1, 'priceAsc'))
})
test('order author is account ID, never the order ID', () => {
  assert.deepEqual(orderAuthor({ delivererIntentId: 123, authorDelivererUserId: 42 }, 7), { userId: 42, role: 'Deliverer' })
  assert.equal(orderAuthor({ delivererIntentId: 123 }, 7), null)
  assert.equal(orderAuthor({ authorDelivererUserId: 7 }, 7), null)
})
test('page response must correspond to current page', () => {
  const page = { items: [{ delivererIntentId: 123, authorDelivererUserId: 42 }], page: 1, pageSize: 20, hasMore: false }
  assert.equal(parseOrderPage(page, 1), page)
  assert.throws(() => parseOrderPage(page, 2))
  assert.throws(() => parseOrderPage({ ...page, items: [{ delivererIntentId: 0 }] }, 1))
  assert.deepEqual(parseOrderPage({ ...page, items: [] }, 1).items, [])
})
test('null coordinates and reward differ from zero', () => {
  assert.equal(coords(null, 0), 'Координати недоступні')
  assert.equal(coords(0, 0), '0.00000, 0.00000')
  assert.equal(rewardLabel(null, null), 'Не вказано')
  assert.equal(rewardLabel(0, 0), '0 грн')
  assert.equal(rewardLabel(20, 10), 'Не вказано')
})
test('search API uses authenticated GET and validates server response', async () => {
  const oldFetch = globalThis.fetch
  const oldStorage = Object.getOwnPropertyDescriptor(globalThis, 'sessionStorage')
  const calls = []
  Object.defineProperty(globalThis, 'sessionStorage', { configurable: true, value: { getItem: () => 'test-only-token' } })
  globalThis.fetch = async (path, opts) => {
    calls.push([path, opts.method, opts.headers.Authorization])
    return { ok: true, json: async () => ({ items: [], page: 1, pageSize: 20, hasMore: false }) }
  }
  try {
    assert.equal((await publishedOrdersApi.search(1, 'departureSoonest')).hasMore, false)
    assert.deepEqual(calls, [['/api/deliverer/orders/search?page=1&pageSize=20&sortBy=departureSoonest', 'GET', 'Bearer test-only-token']])
  } finally {
    globalThis.fetch = oldFetch
    if (oldStorage) Object.defineProperty(globalThis, 'sessionStorage', oldStorage)
    else delete globalThis.sessionStorage
  }
})
