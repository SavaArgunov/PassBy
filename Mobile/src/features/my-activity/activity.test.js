import test from 'node:test'
import assert from 'node:assert/strict'
import { availableRoles, activeChats, dateText, dimensionsText, filterOrders, orderAvailability, relatedScreen, rewardText } from './activityModel.js'
import { createLocalActivitySource } from './activitySource.js'
import { createDemoActivitySource } from './demoActivitySource.js'

const fixtureSource = scenario => createDemoActivitySource(scenario, async () => {})
const senderAndCourier = ['sender', 'courier']

test('local reads and form writes stay in the signed-in account scope', async () => {
  const keys = new Map([
    ['passby-parcels:one@example.test', '[{"id":"p1"}]'],
    ['passby-orders:one@example.test', '[{"id":"o1","role":"courier"}]'],
    ['passby-parcels:other@example.test', '[{"id":"private"}]'],
    ['passby-parcels:demo', '[{"id":"demo"}]'],
  ])
  const storage = { getItem: key => keys.get(key) ?? null, setItem: (key, value) => keys.set(key, value) }
  assert.throws(() => createLocalActivitySource(null, storage))
  const source = createLocalActivitySource('one@example.test', storage)
  assert.deepEqual(await source.listParcels(), [{ id: 'p1' }])
  assert.deepEqual(await source.listOrders(), [{ id: 'o1', role: 'courier' }])
  assert.deepEqual(await source.listChats(), [])
  assert.equal(source.chatsConnected, false)
  source.ordersStore.write('parcels', [{ id: 'p2' }])
  assert.deepEqual(await source.listParcels(), [{ id: 'p2' }])
  assert.equal(keys.get('passby-parcels:other@example.test'), '[{"id":"private"}]')
  keys.set('passby-orders:one@example.test', '{bad')
  await assert.rejects(source.listOrders(), SyntaxError)
  keys.set('passby-orders:one@example.test', '[null]')
  await assert.rejects(source.listOrders(), /Invalid activity data/)
})

test('filtering follows role entitlement and physical publication status', async () => {
  const items = [...await fixtureSource('filled').listOrders(),
    { id: 'd', role: 'sender', status: 'draft', visibility: 'public' },
    { id: 'x', role: 'sender', orderStatusCode: 'Cancelled', status: 'published', visibility: 'public' },
  ]
  assert.deepEqual(availableRoles({ roles: ['courier', 'admin', 'courier'] }), ['courier'])
  assert.deepEqual(availableRoles({ role: 'sender' }), ['sender'])
  assert.deepEqual(availableRoles({}), [])
  const ids = (role, filter, granted = senderAndCourier) => filterOrders(items, role, filter, granted).map(x => x.id)
  assert.deepEqual(ids('sender', 'published'), ['o1'])
  assert.deepEqual(ids('sender', 'private'), ['o2'])
  assert.deepEqual(ids('sender', 'draft'), ['d'])
  assert.deepEqual(ids('sender', 'cancelled'), ['x'])
  assert.deepEqual(ids('sender', 'all'), ['o1', 'o2', 'd', 'x'])
  assert.deepEqual(ids('courier', 'all'), ['o3'])
  assert.deepEqual(ids('courier', 'private'), [])
  assert.deepEqual(ids('courier', 'all', ['sender']), [])
})

test('visibility alone never grants availability; real deal facts take priority', () => {
  assert.equal(orderAvailability({ status: 'published', visibility: 'public' }), 'unknown')
  assert.equal(orderAvailability({ orderStatusCode: 'Private', isAvailableAsInitiator: true }), 'available')
  assert.equal(orderAvailability({ orderStatusCode: 'Published', isAvailableAsInitiator: false }), 'unavailable')
  assert.equal(orderAvailability({ orderStatusCode: 'Draft' }), 'draft')
  assert.equal(orderAvailability({ orderStatusCode: 'Published', activeDealId: '7' }), 'in-deal')
  assert.equal(orderAvailability({ orderStatusCode: 'Published', fulfilledDealCount: 1 }), 'fulfilled')
  assert.equal(orderAvailability({ orderStatusCode: 'Cancelled' }), 'cancelled')
})

test('only current non-archived bilateral context projections enter the chat list', () => {
  const chat = (interactionStatusCode, isArchived) => ({ interactionStatusCode, isArchived })
  const unilateral = chat('Unilateral', false)
  const mutual = chat('Mutual', false)
  assert.deepEqual(activeChats([unilateral, mutual, chat('Rejected', false), chat('Mutual', true), chat('Mutual')]), [unilateral, mutual])
})

test('navigation preserves parcel and actual deal/chat identity and rejects ungranted roles', () => {
  assert.deepEqual(relatedScreen('edit-parcel', { id: 'p2' }, 'sender', senderAndCourier), { screen: 'parcel-form', role: 'sender', parcelId: 'p2' })
  assert.deepEqual(relatedScreen('create-order', { id: 'p2' }, 'sender', senderAndCourier), { screen: 'order-form', role: 'sender', parcelId: 'p2' })
  assert.equal(relatedScreen('add-parcel', null, 'courier', ['courier']), null)
  assert.equal(relatedScreen('create-order', null, 'courier', ['sender']), null)
  const order = { id: 'o2', role: 'sender', activeDealId: 'd-1' }
  assert.deepEqual(relatedScreen('order-details', order, 'sender', senderAndCourier), { screen: 'order-details', role: 'sender', orderId: 'o2' })
  assert.equal(relatedScreen('deal', order, 'sender', senderAndCourier).id, 'd-1')
  assert.equal(relatedScreen('deal', { role: 'sender', activeDealCount: 1 }, 'sender', senderAndCourier), null)
  const chat = { interactionContextId: 'int-1', interactionStatusCode: 'Mutual', isArchived: false }
  assert.equal(relatedScreen('chat', chat, 'sender', senderAndCourier).id, 'int-1')
  assert.equal(relatedScreen('chat', { ...chat, isArchived: true }, 'sender', senderAndCourier), null)
})

test('demo empty state, retry and writes are isolated per demo session', async () => {
  const empty = fixtureSource('empty')
  assert.deepEqual(await Promise.all([empty.listParcels(), empty.listOrders(), empty.listChats()]), [[], [], []])
  const failing = fixtureSource('error')
  await assert.rejects(failing.listParcels())
  assert.equal((await failing.listParcels()).length, 3)
  empty.ordersStore.write('parcels', [{ id: 'new' }])
  assert.deepEqual(await empty.listParcels(), [{ id: 'new' }])
  assert.deepEqual(await fixtureSource('empty').listParcels(), [])
  const abort = new AbortController()
  abort.abort()
  const aborted = fixtureSource('error')
  await assert.rejects(aborted.listParcels(abort.signal), { name: 'AbortError' })
  await assert.rejects(aborted.listParcels(), /Demo loading error/)
})

test('missing values and zero reward are represented without fabrication', () => {
  assert.equal(rewardText({ minPrice: 0, maxPrice: 0 }), '0 грн')
  assert.equal(rewardText({ maxPrice: '300' }), 'до 300 грн')
  assert.equal(dimensionsText({ length: 40, height: 10 }), '40×—×10 см')
  assert.equal(dimensionsText({}), null)
  assert.equal(dateText(''), null)
  assert.equal(dateText('2026-12-19T08:30'), '19 грудня, 08:30')
})
