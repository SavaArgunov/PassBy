import { normalizeApiCourier, SearchError } from '../searchModel.js'

export function createApiCourierSearchRepository(client, { pageSize = 100, maxPages = 100 } = {}) {
  if (!Number.isInteger(pageSize) || pageSize < 1 || pageSize > 100 || !Number.isInteger(maxPages) || maxPages < 1) throw new Error('Некоректні межі пагінації.')
  return {
    label: 'Пропозиції кур’єрів',
    // Future server filtering belongs here, before pagination. Never invent query keys.
    async getAll({ signal, criteria, onProgress = () => {} } = {}) {
      if (criteria?.route?.from || criteria?.route?.to) throw new SearchError('Пошук за назвою міста поки недоступний. Для ручного пошуку приберіть маршрут. Пошук за маршрутом замовлення потребує підключення зіставлення адрес.', 'ROUTE_UNAVAILABLE')
      const offers = new Map()
      for (let page = 1; page <= maxPages; page += 1) {
        signal?.throwIfAborted()
        const data = await client.request(`/api/deliverer/orders/search?page=${page}&pageSize=${pageSize}`, { signal })
        signal?.throwIfAborted()
        if (!Array.isArray(data?.items) || data.page !== page || data.pageSize !== pageSize || typeof data.hasMore !== 'boolean' || data.items.length > pageSize || (data.hasMore && !data.items.length)) throw new SearchError('Некоректна відповідь пагінації. Повний пошук не виконано.', 'CONTRACT')
        let added = 0
        for (const dto of data.items) {
          if (!Number.isSafeInteger(dto?.delivererIntentId) || dto.delivererIntentId <= 0) throw new SearchError('Некоректний ідентифікатор пропозиції.', 'CONTRACT')
          for (const [key, limit] of [['startLatitude',90],['endLatitude',90],['startLongitude',180],['endLongitude',180]]) {
            if (!Number.isFinite(dto[key]) || Math.abs(dto[key]) > limit) throw new SearchError('Некоректні координати пропозиції.', 'CONTRACT')
          }
          const offer = normalizeApiCourier(dto)
          if (!offers.has(offer.id)) { offers.set(offer.id, offer); added += 1 }
        }
        if (data.hasMore && !added) throw new SearchError('Сторінки повторюються. Повний пошук не виконано.', 'INCOMPLETE')
        onProgress({ pages: page, loaded: offers.size })
        if (!data.hasMore) return { items: [...offers.values()], complete: true }
      }
      // No partial success/empty when a safety cap is reached or a later page fails.
      throw new SearchError('Забагато пропозицій для повного пошуку. Спробуйте пізніше; потрібне серверне фільтрування.', 'INCOMPLETE')
    },
  }
}
