import test from 'node:test'
import assert from 'node:assert/strict'
import { createAuthSession } from '../../api/authService.js'
import { createHttpClient } from '../../api/httpClient.js'
import { createCredentials, errorText, maskPhone, singleFlight, validate } from './credentials.js'
import { demoCredentials } from './demoCredentials.js'

const currentPassword = 'a'.repeat(12)
const newPassword = 'b'.repeat(12)
const fields = { email:' Next@Example.test ', currentPassword, newPassword, repeat:newPassword }
const reply = (value,status=200) => new Response(JSON.stringify(value),{status})

function setup(respond) {
  const calls = []
  const session = createAuthSession()
  const client = createHttpClient({
    baseUrl:'https://example.test',
    getToken:() => session.getToken(),
    onUnauthorized:token => session.clear(token),
    fetchImpl:async (url, options) => {
      calls.push({ path:url.pathname, ...options })
      if (url.pathname === '/api/auth/login') return reply({ accessToken:'synthetic', expiresIn:900 })
      return respond(url)
    },
  })
  const login = fields => session.login(client,fields.email,fields.currentPassword)
  return { calls, session, login, service:createCredentials(client,session) }
}

test('server login identifies account, status uses bearer and active verification', async () => {
  const { calls, service, login } = setup(() => reply({lastAttempt:{verificationCode:'Succeeded',validUntilUtc:'2099-01-01T00:00:00'}}))
  assert.deepEqual(await login(fields),{email:'next@example.test'})
  assert.equal(await service.status(),true)
  assert.equal(calls[1].path,'/api/verification/status')
  assert.equal(calls[1].headers.Authorization,'Bearer synthetic')
  assert.equal(service.phone,undefined)
})

test('missing, failed and expired verifications do not grant access', async () => {
  for (const lastAttempt of [null,{verificationCode:'Failed'}, {verificationCode:'Succeeded',validUntilUtc:'2000-01-01T00:00:00Z'}]) {
    const { service, login } = setup(() => reply({lastAttempt}))
    await login(fields)
    assert.equal(await service.status(),false)
  }
})

test('email updates only on 204 and password ends the local JWT session', async () => {
  const { calls, session, service, login } = setup(() => new Response(null,{status:204}))
  const account = await login({...fields,email:'user@example.test'})
  Object.assign(account,await service.email(fields))
  assert.equal(account.email,'next@example.test')
  assert.equal(session.getAccount().email,account.email)
  assert.equal(calls[1].path,'/api/users/me/email')
  assert.equal(calls[1].method,'PUT')
  assert.deepEqual(JSON.parse(calls[1].body),{emailAddress:account.email,currentPassword})
  await service.password(fields)
  assert.equal(calls[2].path,'/api/users/me/password')
  assert.equal(calls[2].method,'PUT')
  assert.deepEqual(JSON.parse(calls[2].body),{currentPassword,newPassword})
  assert.equal(session.getToken(),null)
})

test('validation excludes malformed input, short or oversized passwords and mismatches', () => {
  assert.equal(validate('password',fields),'')
  for (const patch of [{repeat:'x'},{currentPassword:' '},{newPassword:'x'.repeat(11),repeat:'x'.repeat(11)},
    {newPassword:'z'.repeat(1025),repeat:'z'.repeat(1025)}]) assert.ok(validate('password',{...fields,...patch}))
  assert.ok(validate('email',{...fields,email:'bad'}))
  assert.ok(validate('email',{...fields,email:'x'.repeat(320)+'@test.ua'}))
  assert.ok(validate('phone',{phone:'123'}))
  assert.ok(validate('code',{code:'12345a'}))
})

test('failed writes preserve email and report contract, validation, access, conflict and network errors', async () => {
  for (const status of [200,400,401,403,409,500,0]) {
    const { service, login } = setup(() => {
      if (!status) throw new TypeError()
      return reply({message:'Current password is incorrect.'},status)
    })
    const account = await login({...fields,email:'old@example.test'})
    await assert.rejects(async () => Object.assign(account,await service.email(fields)),error => {
      if (status === 200) assert.equal(error.code,'CONTRACT')
      else assert.equal(error.status,status)
      if (status === 400) assert.equal(error.code,'CURRENT_PASSWORD')
      if (status === 403) assert.match(errorText(error,'email'),/верифікація/)
      if (status === 409) assert.match(errorText(error,'email'),/зайнята/)
      return true
    })
    assert.equal(account.email,'old@example.test')
  }
})

test('one pending submission, retry after failure', async () => {
  const submit = singleFlight()
  let attempts = 0
  const action = async () => { attempts++; throw new Error() }
  const first = submit(action)
  await submit(action)
  await assert.rejects(first)
  assert.equal(attempts,1)
  await assert.rejects(submit(action))
  assert.equal(attempts,2)
})

test('demo phone change requires code and only updates after confirmation',async () => {
  const { service, account } = demoCredentials('success')
  const original = account.phone
  await service.phone({phone:'+380501234563'})
  await service.resend()
  await assert.rejects(service.code({code:'000000'}))
  assert.equal(account.phone,original)
  Object.assign(account,await service.code({code:'482163'}))
  assert.equal(maskPhone(account.phone),'+380 50 ••• •• 63')
  await assert.rejects(service.code({code:'482163'}))
})
