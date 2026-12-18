export function createLocalActivitySource(email, storage) {
  if (!email) throw new Error('Account required')
  function read(collection) {
    const raw = (storage ?? globalThis.localStorage).getItem(`passby-${collection}:${email}`)
    const items = raw === null ? [] : JSON.parse(raw)
    if (!Array.isArray(items) || items.some(item => !item || typeof item !== 'object' || item.id == null)) {
      throw new Error('Invalid activity data')
    }
    return items
  }
  function write(collection, items) {
    const target = storage ?? globalThis.localStorage
    target.setItem(`passby-${collection}:${email}`, JSON.stringify(items))
  }
  return {
    listParcels: async () => read('parcels'),
    listOrders: async () => read('orders'),
    listChats: async () => [],
    ordersStore: { read, write },
    chatsConnected: false,
  }
}
