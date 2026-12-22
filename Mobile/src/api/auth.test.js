import test from 'node:test'
import assert from 'node:assert/strict'
import { createAuthSession, registerAccount } from './authService.js'
import { createHttpClient } from './httpClient.js'
import { acquireRole, loadAccount } from './account.js'

const address = 'example@example.test'
const reply = (value,status=200) => new Response(JSON.stringify(value),{status})
function setup(fetchImpl, now) {
  const session = createAuthSession({now})
  const client = createHttpClient({
    baseUrl:'https://example.test', fetchImpl,
    getToken:() => session.getToken(),
    onUnauthorized:token => session.clear(token,'expired'),
  })
  return {client,session}
}

test('registration sends only the required DTO, checks 201 and opens no session',async () => {
  const fields = {email:address, phone:'+380501234567', password:'x'.repeat(12)}
  let calls = 0
  const {client,session} = setup(async (url,options) => {
    calls++
    assert.equal(url.pathname,'/api/auth/register')
    assert.equal(options.method,'POST')
    assert.equal(options.headers.Authorization,undefined)
    assert.deepEqual(JSON.parse(options.body),{
      emailAddress:address,phoneNumber:fields.phone,password:fields.password,
    })
    return reply({userId:1,emailAddress:address,phoneNumber:fields.phone},201)
  })
  await assert.rejects(registerAccount(client,{...fields,password:'x'.repeat(11)}))
  assert.deepEqual(await registerAccount(client,fields),{email:address})
  assert.equal(calls,1)
  assert.equal(session.getToken(),null)
})

test('invalid password, blocked account, unavailable backend and malformed login never authorize',async () => {
  for (const status of [401,403,500,0,200]) {
    const {client,session} = setup(async () => {
      if (!status) throw new TypeError()
      return reply({},status)
    })
    await assert.rejects(session.login(client,address,'x'),status===200 ? {code:'CONTRACT'} : {status})
    assert.equal(session.getToken(),null)
  }
})

test('roles, verification and active payment methods use one session and preserve int64 IDs',async () => {
  const {client,session} = setup(async (url,options) => {
    if (url.pathname === '/api/auth/login') return reply({accessToken:'synthetic',expiresIn:900})
    assert.equal(options.headers.Authorization,'Bearer synthetic')
    if (url.pathname === '/api/roles/my') return new Response('{"userId":9007199254740993,"roles":[{"name":"Deliverer","isBlocked":false},{"name":"DeliveryRequester","isBlocked":true}]}')
    if (url.pathname === '/api/verification/status') return reply({lastAttempt:null})
    assert.equal(url.pathname,'/api/users/me/payment-methods')
    return reply([])
  })
  await session.login(client,address,'x')
  assert.deepEqual(await loadAccount(client,new AbortController().signal),{
    userId:'9007199254740993',roles:['courier'],role:'courier',identityVerified:false,paymentAdded:false,
  })
})

test('logout, expiry, reauthentication and stale 401 handling',async () => {
  let time = 0
  let generation = 0
  const {client,session} = setup(async url => url.pathname === '/api/auth/login'
    ? reply({accessToken:String(++generation),expiresIn:1}) : reply({},401), () => time)
  const events = []
  session.onEnd(reason => events.push(reason))
  await session.login(client,address,'x')
  const old = session.getToken()
  session.clear()
  assert.equal(session.getAccount(),null)
  await session.login(client,address,'y')
  session.clear(old,'expired')
  assert.ok(session.getToken())
  time = 1000
  assert.equal(session.getToken(),null)
  await session.login(client,address,'y')
  await assert.rejects(client.request('/api/roles/my'),{status:401})
  assert.equal(session.getToken(),null)
  assert.deepEqual(events,['logout','expired','expired'])
})

test('registration conflict leaves the user signed out', async () => {
  const {client,session} = setup(async () => reply({},409))
  await assert.rejects(registerAccount(client,{
    email:address, phone:'+380501234567', password:'x'.repeat(12),
  }),{status:409})
  assert.equal(session.getAccount(),null)
})

test('an unavailable payment list cannot hide an active role or grant setup completion', async () => {
  const {client,session} = setup(async url => {
    if (url.pathname === '/api/auth/login') return reply({accessToken:'synthetic',expiresIn:900})
    if (url.pathname === '/api/roles/my') return reply({userId:5,roles:[{name:'DeliveryRequester',isBlocked:false}]})
    if (url.pathname === '/api/verification/status') return reply({lastAttempt:null})
    return reply({},500)
  })
  await session.login(client,address,'x')
  const profile = await loadAccount(client)
  assert.equal(profile.paymentAdded,null)
  assert.equal(profile.role,'sender')
})

test('only a role confirmed by the server becomes available', async () => {
  const {client,session} = setup(async (url,options) => {
    if (url.pathname === '/api/auth/login') return reply({accessToken:'synthetic',expiresIn:900})
    assert.equal(url.pathname,'/api/roles/acquire')
    assert.equal(options.method,'POST')
    const {role} = JSON.parse(options.body)
    return reply({roles:[{name:role,isBlocked:role === 'DeliveryRequester'}]})
  })
  await session.login(client,address,'x')
  await assert.rejects(acquireRole(client,'sender'))
  assert.deepEqual(await acquireRole(client,'courier'),['courier'])
})
