export const COMMENT_LIMIT = 2000

export class ReviewError extends Error {
  constructor(code, message) {
    super(message)
    this.code = code
  }
}

export function reviewInput({ rating, comment = null }) {
  if (!Number.isInteger(rating) || rating < 1 || rating > 5) {
    throw new ReviewError('INVALID_RATING', 'Оберіть оцінку від 1 до 5.')
  }
  if (comment !== null && typeof comment !== 'string') {
    throw new ReviewError('INVALID_COMMENT', 'Введіть коментар текстом.')
  }
  // SQL Server TRIM without a character list removes ordinary spaces.
  const normalized = comment?.replace(/^ +| +$/g, '') || null
  if (normalized !== null && normalized.length > COMMENT_LIMIT) {
    throw new ReviewError('INVALID_COMMENT', 'Коментар має містити не більше 2000 символів.')
  }
  return { rating, comment: normalized }
}
