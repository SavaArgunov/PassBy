import { normalizeApiCourier, SearchError } from '../searchModel.js'
import { parseSearchResponse } from './searchResponseJson.js'

export function createApiCourierSearchRepository(client, { pageSize = 20 } = {}) {
  if (!Number.isInteger(pageSize) || pageSize < 1 || pageSize > 100) throw new SearchError('Розмір сторінки має бути від 1 до 100.')
  return {
    label: 'Пропозиції кур’єрів',
    async getPage({ signal, query = {}, page = 1 } = {}) {
      if (!Number.isInteger(page) || page < 1 || page > 1000000) throw new SearchError('Некоректний номер сторінки.')
      signal?.throwIfAborted()
      const params = new URLSearchParams()
      for (const key of ['departureFrom','departureTo','weight','length','depth','height','minReward','maxReward','sortBy']) {
        if (query[key] != null && query[key] !== '') params.set(key, query[key])
      }
      params.set('page',page); params.set('pageSize',pageSize)
      const data = await client.request(`/api/deliverer/orders/search?${params}`, { signal, parseResponse:async response=>parseSearchResponse(await response.text()) })
      signal?.throwIfAborted()
      if (!Array.isArray(data?.items) || data.page !== page || data.pageSize !== pageSize || typeof data.hasMore !== 'boolean' || data.items.length > pageSize || (data.hasMore && !data.items.length)) throw new SearchError('Некоректна відповідь пагінації. Спробуйте повторити запит.', 'CONTRACT')
      const items = data.items.map(dto => {
          const id = dto?.delivererIntentId
          if (!((typeof id === 'number' && Number.isSafeInteger(id) && id > 0) || (typeof id === 'string' && /^[1-9]\d{0,18}$/.test(id) && BigInt(id) <= 9223372036854775807n))) throw new SearchError('Некоректний ідентифікатор пропозиції.', 'CONTRACT')
          for (const [key, limit] of [['startLatitude',90],['endLatitude',90],['startLongitude',180],['endLongitude',180]]) {
            if (!Number.isFinite(dto[key]) || Math.abs(dto[key]) > limit) throw new SearchError('Некоректні координати пропозиції.', 'CONTRACT')
          }
          return normalizeApiCourier(dto)
      })
      return { items, page:data.page, hasMore:data.hasMore }
    },
  }
}
