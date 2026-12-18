import { ReviewError, reviewInput } from './reviewModel.js'

export const people = {
  requester: { id: '101', name: 'Олена Коваль', role: 'DeliveryRequester' },
  courier: { id: '102', name: 'ЯроСава Жижа', role: 'Deliverer' },
}

const completed = {
  reference: 'PB-1048', status: 'Fulfilled', isAgreed: true, isFinalized: true,
  isExecutionBlocked: false, requester: people.requester, courier: people.courier,
}

export const reviewDeals = [
  { ...completed, id: '1048' },
  { ...completed, id: '1051', reference: 'PB-1051', status: 'InTransit', isFinalized: false },
  { ...completed, id: '1055', reference: 'PB-1055', seeded: true },
]

export function createMockReviewService({
  deals = reviewDeals,
  read = () => undefined,
  write = () => {},
  wait = () => new Promise(resolve => setTimeout(resolve, 300)),
  now = () => new Date().toISOString(),
} = {}) {
  let memory = []
  let failNext = false

  function records() {
    return read() ?? memory
  }

  function eligibility(dealId, actorId) {
    const deal = deals.find(item => item.id === dealId)
    if (!deal) throw new ReviewError('NOT_FOUND', 'Угоду не знайдено.')
    const author = [deal.requester, deal.courier].find(person => person.id === actorId)
    const target = author && [deal.requester, deal.courier].find(person => person.id !== actorId)
    const existing = records().find(review => review.negotiationId === dealId && review.authorUserId === actorId)
    const reviewId = existing?.id ?? (deal.seeded && target ? `seed-${dealId}-${actorId}` : null)
    const canCreateReview = Boolean(target && !author.isBlocked && deal.isAgreed &&
      deal.status === 'Fulfilled' && deal.isFinalized && !deal.isExecutionBlocked && !reviewId)
    return {
      negotiationId: dealId, reference: deal.reference, canCreateReview, hasReview: Boolean(reviewId),
      reviewId, target: target ?? null,
    }
  }

  // A real adapter binds its authenticated session here. The form sends no user IDs.
  return {
    forActor(actorId) {
      return {
        async getEligibility(dealId) {
          await wait()
          return eligibility(dealId, actorId)
        },
        async createReview(dealId, input) {
          const payload = reviewInput(input)
          await wait()
          const current = eligibility(dealId, actorId)
          if (current.hasReview) throw new ReviewError('DUPLICATE', 'Ви вже залишили відгук за цією угодою.')
          if (!current.canCreateReview) throw new ReviewError('INELIGIBLE', 'Зараз залишити відгук за цією угодою неможливо.')
          if (failNext) {
            failNext = false
            throw new ReviewError('NETWORK', 'Не вдалося опублікувати відгук. Спробуйте ще раз.')
          }
          const review = {
            id: `demo-${dealId}-${actorId}`, negotiationId: dealId, authorUserId: actorId,
            targetUserId: current.target.id, targetRoleCode: current.target.role, ...payload, createdAtUtc: now(),
          }
          const next = [...records(), review]
          write(next)
          memory = next
          return { review, eligibility: eligibility(dealId, actorId) }
        },
      }
    },
    failNextSubmission(value = true) { failNext = value },
  }
}
