import { test } from 'node:test'
import assert from 'node:assert/strict'
import { reviewInput } from './reviewModel.js'
import { createMockReviewService, people, reviewDeals } from './mockReviewService.js'

const makeService = options => createMockReviewService({ wait: async () => {}, ...options })
const vote = { rating: 4, comment: '  Дякую!  ' }

test('only integer ratings 1–5 are accepted; optional comments match SQL normalization', () => {
  for (const rating of [0, 6, 3.5, '4', null, NaN]) {
    assert.throws(() => reviewInput({ rating }), { code: 'INVALID_RATING' })
  }
  assert.deepEqual(reviewInput({ rating: 1 }), { rating: 1, comment: null })
  assert.deepEqual(reviewInput({ rating: 5, comment: '    ' }), { rating: 5, comment: null })
  assert.equal(reviewInput(vote).comment, 'Дякую!')
  const limit = '🙂'.repeat(1000)
  assert.equal(reviewInput({ rating: 5, comment: ` ${limit} ` }).comment.length, 2000)
  assert.throws(() => reviewInput({ rating: 5, comment: limit + 'a' }), { code: 'INVALID_COMMENT' })
})

test('both participants review independently and target roles come from the deal', async () => {
  const mock = makeService()
  const requester = mock.forActor(people.requester.id)
  const courier = mock.forActor(people.courier.id)
  assert.equal((await requester.getEligibility('1048')).canCreateReview, true)
  const first = await requester.createReview('1048', { ...vote, targetUserId: 'other' })
  assert.equal(first.review.authorUserId, people.requester.id)
  assert.equal(first.review.targetUserId, people.courier.id)
  assert.equal(first.review.targetRoleCode, 'Deliverer')
  assert.equal(first.eligibility.hasReview, true)
  assert.equal(first.eligibility.canCreateReview, false)
  assert.equal((await courier.getEligibility('1048')).canCreateReview, true)
  const second = await courier.createReview('1048', { rating: 5 })
  assert.equal(second.review.targetUserId, people.requester.id)
  assert.equal(second.review.targetRoleCode, 'DeliveryRequester')
  assert.equal(second.review.comment, null)
})

test('non-final, unagreed, blocked, unrelated and already reviewed cases deny eligibility', async () => {
  const deal = reviewDeals[0]
  for (const changed of [
    { isAgreed: false }, { isFinalized: false }, { isExecutionBlocked: true },
    { status: 'AwaitingPayout' }, { requester: { ...people.requester, isBlocked: true } },
    { requester: people.courier },
  ]) {
    const actor = changed.requester === people.courier ? people.courier : people.requester
    const service = makeService({ deals: [{ ...deal, ...changed }] }).forActor(actor.id)
    assert.equal((await service.getEligibility(deal.id)).canCreateReview, false)
    await assert.rejects(service.createReview(deal.id, vote), { code: 'INELIGIBLE' })
  }
  const mock = makeService()
  const outsider = mock.forActor('999')
  assert.equal((await outsider.getEligibility(deal.id)).canCreateReview, false)
  await assert.rejects(outsider.createReview(deal.id, vote), { code: 'INELIGIBLE' })
  const service = mock.forActor(people.requester.id)
  assert.equal((await service.getEligibility('1055')).hasReview, true)
  await assert.rejects(service.createReview('1055', vote), { code: 'DUPLICATE' })
  await assert.rejects(service.getEligibility('unknown'), { code: 'NOT_FOUND' })
})

test('concurrent submissions produce one review and a second entry reads the same result', async () => {
  let stored = []
  const options = { read: () => stored, write: value => { stored = value } }
  const firstEntry = makeService(options).forActor(people.requester.id)
  const otherEntry = makeService(options).forActor(people.requester.id)
  const responses = await Promise.allSettled([firstEntry.createReview('1048', vote), otherEntry.createReview('1048', vote)])
  assert.equal(responses.filter(result => result.status === 'fulfilled').length, 1)
  assert.equal(responses.find(result => result.status === 'rejected').reason.code, 'DUPLICATE')
  assert.equal(stored.length, 1)
  assert.equal((await otherEntry.getEligibility('1048')).reviewId, stored[0].id)
})

test('one-shot network failure leaves eligibility and input intact; retry publishes once', async () => {
  const mock = makeService()
  const service = mock.forActor(people.courier.id)
  const payload = Object.freeze({ ...vote })
  mock.failNextSubmission()
  await assert.rejects(service.createReview('1048', payload), { code: 'NETWORK' })
  assert.equal((await service.getEligibility('1048')).hasReview, false)
  const result = await service.createReview('1048', payload)
  assert.equal(result.review.comment, 'Дякую!')
  assert.deepEqual(payload, vote)
  await assert.rejects(service.createReview('1048', payload), { code: 'DUPLICATE' })
})
