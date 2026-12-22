import test from 'node:test'
import assert from 'node:assert/strict'
import { createHttpClient } from '../../api/httpClient.js'
import { createAuthSession } from '../../api/authService.js'
import { loadAccount } from '../../api/account.js'
import { createApiActivitySource, parseActivityJson } from './apiActivitySource.js'

const reply = (value, status = 200) => new Response(JSON.stringify(value), { status })
const pageData = (items, page = 1, hasMore = false, pageSize = 20) => ({ items,page,pageSize,hasMore })
const item = { deliveryRequesterShipmentId:3, shipmentName:'Посилка', shipmentWeight:2, shipmentDepth:30 }
const client = (fetchImpl, extra) => createHttpClient({ baseUrl:'http://localhost:8080', getToken:()=> 'fixture-token', fetchImpl, ...extra })

test('activity uses the main login and roles, then loses access on logout', async () => {
  const session = createAuthSession()
  const paths = []
  const api = client(async (url, options) => {
    paths.push(url.pathname)
    if (url.pathname === '/api/auth/login') {
      assert.equal(options.headers.Authorization,undefined)
      return reply({ accessToken:'fixture-token', expiresIn:900 })
    }
    assert.equal(options.headers.Authorization,'Bearer fixture-token')
    if (url.pathname === '/api/roles/my') return reply({ userId:17, roles:[
      { name:'Deliverer',isBlocked:false }, { name:'DeliveryRequester',isBlocked:true },
    ] })
    if (url.pathname === '/api/verification/status') return reply({lastAttempt:null})
    if (url.pathname === '/api/users/me/payment-methods') return reply([])
    assert.equal(url.pathname,'/api/deliverer/orders')
    return reply([])
  }, { getToken:()=>session.getToken() })
  await session.login(api,'test@example.test','fixture-only')
  const account = await loadAccount(api)
  assert.equal(account.userId,'17')
  assert.deepEqual(account.roles,['courier'])
  const source = createApiActivitySource(api)
  await source.loadPage('orders',{role:account.role,page:1})
  assert.equal(paths.filter(path => path === '/api/auth/login').length,1)
  assert.equal(paths.filter(path => path === '/api/roles/my').length,1)
  session.clear()
  await assert.rejects(source.loadPage('orders',{role:account.role,page:1}), { status:401 })
})

test('both order lists use only server status values, with no status for All', async () => {
  const calls = []
  const source = createApiActivitySource(client(async url => {
    calls.push(url)
    return url.pathname === '/api/deliverer/orders' ? reply([{ delivererIntentId:1, orderStatusCode:'Draft' }])
      : reply(pageData([{ ...item, deliveryRequesterIntentId:4, orderStatusCode:'Cancelled',
        receivingLatitude:50.45,receivingLongitude:30.52,minPriceWithoutCommission:0 }],2,true))
  }))
  for (const [filter,status] of [['all',null],['draft','Draft'],['private','Private'],['published','Published'],['cancelled','Cancelled']]) {
    const requester = await source.loadPage('orders',{page:2,role:'sender',filter})
    const senderPath = calls.at(-1)
    assert.equal(senderPath.pathname,'/api/activity/requester/orders')
    assert.equal(senderPath.searchParams.get('status'),status)
    assert.equal(senderPath.searchParams.get('page'),'2')
    assert.equal(requester.items[0].id,'4')
    assert.equal(requester.items[0].orderStatusCode,'Cancelled')
    assert.equal(requester.items[0].from,'50.4500, 30.5200')
    assert.equal(requester.items[0].shipment.width,30)
    assert.equal(requester.items[0].isAvailableAsInitiator,undefined)
    const courier = await source.loadPage('orders',{page:1,role:'courier',filter})
    const courierPath = calls.at(-1)
    assert.equal(courierPath.pathname,'/api/deliverer/orders')
    assert.equal(courierPath.searchParams.get('status'),status)
    assert.equal(courierPath.searchParams.has('page'),false)
    assert.equal(courier.hasMore,false)
  }
  await assert.rejects(source.loadPage('orders',{page:1,role:'courier',filter:'Fulfilled'}), { code:'CONTRACT' })
})

test('shipments are paginated and preserve backend IDs with full BIGINT precision', async () => {
  const source = createApiActivitySource(client(async url => {
    assert.equal(url.pathname,'/api/activity/shipments')
    assert.equal(url.searchParams.get('page'),'2')
    return new Response('{"items":[{"deliveryRequesterShipmentId":9223372036854775807,"shipmentName":"Коробка"}],"page":2,"pageSize":20,"hasMore":false}')
  }))
  const result = await source.loadPage('parcels',{page:2})
  assert.equal(result.items[0].id,'9223372036854775807')
  assert.equal(result.hasMore,false)
  assert.deepEqual(parseActivityJson('{"text":"abc \\"userId\\":9999","userId":22,"minRewardReceived":9999999999999999.98}'),
    { text:'abc "userId":9999',userId:'22',minRewardReceived:'9999999999999999.98' })
})

test('server chat membership is retained, preview comes from history, no identity or unread fabricated', async () => {
  const calls=[]
  const source = createApiActivitySource(client(async url => {
    calls.push(url)
    if (url.pathname === '/api/activity/chats') return reply(pageData([
      { interactionContextId:51,interactionStatusCode:'Rejected',messageCount:1,canSendMessage:true },
      { interactionContextId:52,interactionStatusCode:'Mutual',messageCount:0,canSendMessage:true },
    ], 1, true))
    return reply(pageData([{ userMessageId:9,authorUserId:2,userMessageText:'Привіт',sentAtUtc:'2026-12-18T10:00:00Z' }],1,false,1))
  }))
  const result = await source.loadPage('chats',{page:1})
  assert.deepEqual(result.items.map(chat=>chat.id),['51','52'])
  assert.equal(result.hasMore,true)
  assert.equal(result.items[0].lastMessage,'Привіт')
  assert.equal(result.items[0].counterpartyName,undefined)
  assert.equal(result.items[0].unreadCount,undefined)
  assert.equal(calls.length,2)
  assert.equal(calls[1].pathname,'/api/activity/history/interactions/51/messages')
  assert.equal(calls[1].searchParams.get('pageSize'),'1')
})

test('detail calls use their own server IDs and preserve roles in order interaction URLs', async () => {
  const calls=[]
  const source = createApiActivitySource(client(async url => {
    calls.push(url)
    if (url.pathname === '/api/deliverer/orders/9007199254740993') return reply({ delivererIntentId:'9007199254740993' })
    if (url.pathname === '/api/deals/72') return reply({ dealId:72,status:'InTransit' })
    return reply(pageData([]))
  }))
  assert.equal((await source.getCourierOrder('9007199254740993')).id,'9007199254740993')
  assert.equal((await source.getDeal('72')).status,'InTransit')
  await source.orderInteractions('1','sender',1)
  await source.interactionDeals('3',1)
  assert.equal(calls[2].pathname,'/api/activity/history/orders/1/interactions')
  assert.equal(calls[2].searchParams.get('role'),'DeliveryRequester')
  assert.equal(calls[3].pathname,'/api/activity/history/interactions/3/deals')
  await assert.rejects(source.getDeal('local-uuid'),{code:'CONTRACT'})
})

test('HTTP errors and invalid envelopes surface without switching sources', async () => {
  for (const status of [400,401,403,500]) {
    let cleared
    const source = createApiActivitySource(client(async()=>reply({ errors:{ Page:['bad'] } },status), { onUnauthorized:token=>{ cleared=token } }))
    await assert.rejects(source.loadPage('parcels',{page:1}), { status })
    assert.equal(Boolean(cleared),status === 401)
  }
  const offline = createApiActivitySource(client(async()=>{ throw new TypeError('offline') }))
  await assert.rejects(offline.loadPage('parcels',{page:1}),{code:'NETWORK'})
  const bad = createApiActivitySource(client(async()=>reply(pageData([],2))))
  await assert.rejects(bad.loadPage('parcels',{page:1}),{code:'CONTRACT'})
})
