import { SearchError } from '../searchModel.js'

// Read-only: same namespaces as SCRUM-57, no migration or demo writes.
export function readLocalOrderData(email, storage = { getItem: key => globalThis.localStorage.getItem(key) }) {
  if (!email) return { orders: [], parcels: [] }
  function read(key) {
    try {
      const raw = storage.getItem(key)
      if (raw === null) return []
      const value = JSON.parse(raw)
      if (!Array.isArray(value)) throw new Error('Invalid list')
      return value
    } catch { throw new SearchError('Не вдалося прочитати збережені замовлення. Перевірте доступ до сховища та повторіть спробу.', 'STORAGE') }
  }
  return { orders: read(`passby-orders:${email}`), parcels: read(`passby-parcels:${email}`) }
}
