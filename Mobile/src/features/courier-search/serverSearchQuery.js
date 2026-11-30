import { buildCriteria, initialManualFilters, SearchError } from './searchModel.js'
import { decimalValue, decimalUnits, rewardRange } from './serverDecimal.js'

const sorts = { default: null, 'price-asc': 'rewardAsc', 'price-desc': 'rewardDesc', departure: 'departureSoonest' }

export function buildServerSearch(context, filters, { mode = 'order' } = {}) {
  if (!['order','manual'].includes(mode)) throw new SearchError('Невідомий режим пошуку.')
  if (mode === 'order' && !context) throw new SearchError('Оберіть власне доступне замовлення.')
  if (!Object.hasOwn(sorts, filters.sort)) throw new SearchError('Невідомий спосіб сортування.')
  const query = {}
  for (const key of ['weight','length','depth','height']) {
    const raw = mode === 'order' ? context.parcel[key === 'depth' ? 'width' : key] : filters[key]
    const value = decimalValue(raw, 3, '999999999.999', true)
    if (value !== null) query[key] = value
  }
  const extra = rewardRange(filters.minPrice, filters.maxPrice)
  const base = mode === 'order' ? rewardRange(context.order.minPrice, context.order.maxPrice) : {min:null,max:null}
  const minima = [base.min,extra.min].filter(x=>x!==null)
  const maxima = [base.max,extra.max].filter(x=>x!==null)
  const min = minima.reduce((a,b)=>decimalUnits(a)>decimalUnits(b)?a:b, minima[0])
  const max = maxima.reduce((a,b)=>decimalUnits(a)<decimalUnits(b)?a:b, maxima[0])
  if (min !== undefined && max !== undefined && decimalUnits(min)>decimalUnits(max)) throw new SearchError('Додатковий бюджет не перетинається з бюджетом замовлення. Змініть межі або скиньте параметри.')
  if (min !== undefined) query.minReward = min
  if (max !== undefined) query.maxReward = max
  // Reuse local-calendar/DST validation, independently of demo money arithmetic.
  const time = buildCriteria(null, { ...initialManualFilters(), timeMode: filters.timeMode, day: filters.day, fromTime: filters.fromTime, toTime: filters.toTime }, {mode:'manual'})
  if (time.timeFrom !== null) query.departureFrom = new Date(time.timeFrom).toISOString()
  if (time.timeTo !== null) query.departureTo = time.timeToExclusive
    ? new Date(time.timeTo - 1).toISOString().replace(/(\.\d{3})Z$/, '$19999Z')
    : new Date(time.timeTo).toISOString()
  if (sorts[filters.sort]) query.sortBy = sorts[filters.sort]
  // No route fields: the API does not support geographic filtering.
  return query
}
