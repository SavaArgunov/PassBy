import test from 'node:test'
import assert from 'node:assert/strict'
import { validUserId, profilePath, ratingState, formatPercent, fullName, validateProfile, profileError, dealProfileTargets } from './profileModel.js'

test('profile keys are account IDs, not order IDs or ambiguous large JS numbers', () => {
  assert.equal(validUserId(42), true)
  assert.equal(validUserId('9223372036854775807'), true)
  for (const bad of [0, -1, '042', 'PB-42', '', null, {}, 9007199254740992, '9223372036854775808']) assert.equal(validUserId(bad), false)
  assert.equal(profilePath(42, 'Deliverer'), '/api/users/42/public-profile?role=Deliverer')
  assert.throws(() => profilePath(42, 'sender'))
})
test('unrated differs from unavailable; no invented zero score', () => {
  assert.deepEqual(ratingState({ averageRating: null, reviewCount: 0, hasRating: false }), { kind: 'empty', count: 0, average: null })
  assert.equal(ratingState(null).kind, 'unknown')
  assert.equal(ratingState({ averageRating: 0, reviewCount: 0, hasRating: false }).kind, 'unknown')
  assert.deepEqual(ratingState({ averageRating: 4.5, reviewCount: 6, hasRating: true }), { kind: 'rated', count: 6, average: 4.5 })
})
test('success rate is not timeliness; missing percent differs from zero', () => {
  assert.equal(formatPercent(null), '—')
  assert.equal(formatPercent(0), '0%')
  assert.equal(formatPercent(100), '100%')
})
test('profile response must match requested role and user', () => {
  const profile = { userId: 42, roleCode: 'Deliverer' }
  assert.equal(validateProfile(profile, 42, 'Deliverer'), profile)
  assert.throws(() => validateProfile(profile, 43, 'Deliverer'))
  assert.throws(() => validateProfile(profile, 42, 'DeliveryRequester'))
})
test('missing name has no fabricated personal information', () => {
  assert.equal(fullName({ givenName: 'Олена' }), 'Олена')
  assert.equal(fullName({ givenName: null, familyName: null }), 'Користувач')
})
test('deal opens only contractual counterpart account IDs, never guest or own account', () => {
  const participants = { delivererUserId: 42, deliveryRequesterUserId: 11, senderParticipantId: 235, receiverParticipantId: 236 }
  assert.deepEqual(dealProfileTargets(participants, 11), [{ role: 'Deliverer', userId: 42 }])
  assert.deepEqual(dealProfileTargets({ senderParticipantId: 235 }, 11), [])
})
test('errors distinguish unavailable role and unauthorized session', () => {
  assert.match(profileError({ status: 404 }), /недоступний/)
  assert.match(profileError({ status: 401 }), /Сеанс/)
})

test('API uses account/role contract, bearer token, and distinct review path', async () => {
  const { profileApi } = await import('./profileApi.js')
  const originalFetch = globalThis.fetch
  const originalStorage = Object.getOwnPropertyDescriptor(globalThis, 'sessionStorage')
  const calls = []
  Object.defineProperty(globalThis, 'sessionStorage', { configurable: true, value: { getItem: () => 'test-only-token', removeItem() {} } })
  globalThis.fetch = async (path, options) => {
    calls.push([path, options.headers.Authorization])
    return { ok: true, json: async () => path.includes('public-profile') ? { userId: 42, roleCode: 'Deliverer' } : { items: [], page: 2, hasMore: false } }
  }
  try {
    await profileApi.publicProfile(42, 'Deliverer')
    await profileApi.reviews(42, 'DeliveryRequester', 2)
    assert.deepEqual(calls, [
      ['/api/users/42/public-profile?role=Deliverer', 'Bearer test-only-token'],
      ['/api/users/42/reviews?role=DeliveryRequester&page=2&pageSize=20&sortBy=dateDesc', 'Bearer test-only-token'],
    ])
    await assert.rejects(() => profileApi.publicProfile(0, 'Deliverer'))
  } finally {
    globalThis.fetch = originalFetch
    if (originalStorage) Object.defineProperty(globalThis, 'sessionStorage', originalStorage)
    else delete globalThis.sessionStorage
  }
})
