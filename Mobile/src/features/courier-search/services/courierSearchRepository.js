import { normalizeLocalCourier, SearchError } from '../searchModel.js'
import { filterCouriers } from '../searchPredicates.js'
import { sortCouriers } from '../searchSort.js'

export const DEMO_OWNER = 'courier-search-demo'
export const DEMO_ORDERS = {
  parcels: [{ id: 'demo-parcel', name: 'Ноутбук MacBook Pro 16', weight: '2.5', length: '40', width: '30', height: '10' }],
  orders: [
    { id: 'PB-1048', role: 'sender', status: 'published', visibility: 'public', parcelId: 'demo-parcel', from: 'Київ, Вокзальна пл., 1', to: 'Львів, пл. Ринок, 1', minPrice: '300', maxPrice: '450' },
    { id: 'PB-1055', role: 'sender', status: 'published', visibility: 'private', parcelId: 'demo-parcel', from: 'Одеса', to: 'Київ', minPrice: '', maxPrice: '' },
  ],
}

function localTime(now, days, hour = 8) {
  const date = new Date(now)
  date.setDate(date.getDate() + days); date.setHours(hour, 30, 0, 0)
  const two = value => String(value).padStart(2, '0')
  return `${date.getFullYear()}-${two(date.getMonth() + 1)}-${two(date.getDate())}T${two(date.getHours())}:${two(date.getMinutes())}`
}

export function demoOffers(now = Date.now()) {
  const base = { role: 'courier', status: 'published', visibility: 'public', from: 'м. Київ', to: 'Львів', date: localTime(now, 1), weight: '15', length: '80', width: '50', height: '40', minPrice: '300', maxPrice: '500' }
  const variants = [
    { id: '01', courierName: 'Марко', minPrice: '400', maxPrice: '700' },
    { id: '02', courierName: 'Олена', weight: '2.5', length: '40', width: '30', height: '10', minPrice: '300', maxPrice: '450' },
    { id: '03', courierName: 'Андрій', weight: null, length: null, width: null, height: null, minPrice: null, maxPrice: null },
    { id: '04', courierName: 'Ірина', from: '  М.   КИЇВ  ', to: '  ЛЬВІВ ', minPrice: '300', date: localTime(now, 2, 12) },
    { id: '05', courierName: 'Дмитро', from: 'Одеса' },
    { id: '06', courierName: 'Тарас', from: 'Львів', to: 'Київ' },
    { id: '07', courierName: 'Богдан', weight: '2' },
    { id: '08', courierName: 'Оксана', length: '39' },
    { id: '09', courierName: 'Назар', width: '29' },
    { id: '10', courierName: 'Юлія', height: '9' },
    { id: '11', courierName: 'Сергій', minPrice: '600', maxPrice: '800' },
    { id: '12', courierName: 'Катерина', status: 'draft' },
    { id: '13', courierName: 'Віктор', visibility: 'private' },
    { id: '14', courierName: 'Власна пропозиція', ownerUserId: DEMO_OWNER },
    { id: '15', courierName: 'Активна угода', activeDealCount: 1 },
    { id: '16', courierName: 'Завершене замовлення', fulfilledDealCount: 1 },
    { id: '17', courierName: 'Попередня поїздка', date: localTime(now, -1) },
    ...Array.from({ length: 8 }, (_, index) => ({ id: `2${index}`, courierName: ['Софія', 'Роман', 'Олег', 'Анна'][index % 4], date: localTime(now, index + 1, 9), minPrice: String(320 + index * 10) })),
  ]
  return variants.map(item => normalizeLocalCourier({ ...base, ...item }, `demo-courier-${item.id}`))
}

function pause(ms, signal) {
  return new Promise((resolve, reject) => {
    if (signal?.aborted) return reject(new DOMException('Запит скасовано', 'AbortError'))
    const abort = () => { clearTimeout(timer); reject(new DOMException('Запит скасовано', 'AbortError')) }
    const timer = setTimeout(() => { signal?.removeEventListener('abort', abort); resolve() }, ms)
    signal?.addEventListener('abort', abort, { once: true })
  })
}

export function createDemoRepository({ now = Date.now, delay = 300 } = {}) {
  return {
    label: 'Демонстраційні пропозиції',
    async getPage({ signal, scenario = 'all', query, page = 1 } = {}) {
      const data = await this.getAll({ signal, scenario })
      const items = sortCouriers(filterCouriers(data.items, query.criteria), query.sort, now())
      return { items:items.slice((page - 1) * 6, page * 6), page, hasMore:items.length > page * 6, total:items.length }
    },
    async getAll({ signal, scenario = 'all' } = {}) {
      await pause(delay, signal)
      if (scenario === 'error') throw new SearchError('Не вдалося завантажити пропозиції. Це демонстраційна помилка з’єднання.', 'NETWORK')
      return { items: scenario === 'empty' ? [] : demoOffers(now()), complete: true }
    },
  }
}

export function createLocalRepository(getData, ownerId) {
  return {
    label: 'Локальні дані · API ще не підключено',
    async getAll({ signal } = {}) {
      await pause(100, signal)
      // No cross-account storage scan. Own offers are rejected by the mandatory predicate.
      const items = getData().orders.filter(order => order.role === 'courier').map(order => normalizeLocalCourier(order, ownerId))
      return { items, complete: true }
    },
  }
}
