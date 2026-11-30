export class DecimalError extends Error { constructor(message) { super(message); this.code = 'VALIDATION' } }

// Decimal query values remain strings; BigInt comparisons never round cents.
export function decimalValue(value, scale, max, positive = false) {
  if (value == null || String(value).trim() === '') return null
  const text = String(value).trim().replace(',', '.')
  if (!/^\d+(?:\.\d+)?$/.test(text)) throw new DecimalError('Вкажіть коректне невід’ємне число.')
  const [whole, fraction = ''] = text.split('.')
  const trimmed = fraction.replace(/0+$/, '')
  if (trimmed.length > scale) throw new DecimalError(`Допустимо до ${scale} знаків після коми без округлення.`)
  const normalized = `${BigInt(whole)}${trimmed ? `.${trimmed}` : ''}`
  const units = decimalUnits(normalized, scale)
  if ((positive && units === 0n) || units > decimalUnits(max, scale)) throw new DecimalError(positive ? `Вага та габарити мають бути більші за 0 і не перевищувати ${max}.` : `Винагорода не має перевищувати ${max}.`)
  return normalized
}

export function decimalUnits(text, scale = 2) {
  const [whole, fraction = ''] = text.split('.')
  return BigInt(whole) * 10n ** BigInt(scale) + BigInt(fraction.padEnd(scale, '0'))
}

export function rewardRange(min, max) {
  const result = { min: decimalValue(min, 2, '9999999999999999.99'), max: decimalValue(max, 2, '9999999999999999.99') }
  if (result.min !== null && result.max !== null && decimalUnits(result.min) > decimalUnits(result.max)) throw new DecimalError('Мінімальна ціна не може перевищувати максимальну.')
  return result
}

export function formatServerReward({ min, max }) {
  const money = value => {
    const [whole, fraction] = value.split('.')
    return `${new Intl.NumberFormat('uk-UA').format(BigInt(whole))}${fraction ? `,${fraction.padEnd(2,'0')}` : ''} грн`
  }
  if (min !== null && max !== null) return `${money(min)} – ${money(max)}`
  if (min !== null) return `від ${money(min)}`
  if (max !== null) return `до ${money(max)}`
  return 'Винагороду не вказано'
}
