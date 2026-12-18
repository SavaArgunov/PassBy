const fixtures = {
  parcels: [
    { id: 'p1', name: 'Ноутбук MacBook Pro 16', description: 'У захисному чохлі та коробці', weight: '2.5', length: '40', width: '30', height: '10' },
    { id: 'p2', name: 'Документи А4 (договір)', description: 'Герметичний конверт, не згинати', weight: '0.3', length: '32', width: '24', height: '2' },
    { id: 'p3', name: 'Зимове взуття у коробці', description: '', weight: '1.8', length: '35', width: '25', height: '15' },
    // The first demo order has its own shipment snapshot for the card.
  ],
  orders: [
    { id: 'o1', role: 'sender', status: 'published', visibility: 'public', from: 'Київ', to: 'Львів',
      date: '2026-12-19T08:30', minPrice: '350', maxPrice: '350', parcelId: 'p1', isAvailableAsInitiator: true,
      shipment: { name: 'Одяг і аксесуари', weight: '2,5', length: '40', width: '30', height: '10' } },
    { id: 'o2', role: 'sender', status: 'published', visibility: 'private', from: 'Одеса', to: 'Київ',
      date: '2026-12-20T14:00', minPrice: '250', maxPrice: '250', parcelId: 'p2', isAvailableAsInitiator: false,
      activeDealId: 'd1', activeDealCount: 1,
      shipment: { name: 'Документи А4', weight: '0,3', length: '32', width: '24', height: '2' } },
    { id: 'o3', role: 'courier', status: 'published', visibility: 'public', from: 'Харків', to: 'Полтава',
      date: '2026-12-19T14:00', weight: '2,5', length: '40', width: '30', height: '10',
      minPrice: '250', maxPrice: '300', isAvailableAsInitiator: true },
  ],
  chats: [
    { interactionContextId: 'i1', interactionStatusCode: 'Mutual', isArchived: false,
      counterpartyName: 'ЯроСава Жижа', counterpartyRole: 'Кур’єр', lastMessage: 'Так, підходить.',
      lastMessageAt: '2026-12-18T12:43', unreadCount: 1 },
  ],
}

export function createDemoActivitySource(scenario, wait = () => new Promise(resolve => setTimeout(resolve, 180))) {
  const data = scenario === 'empty' ? { parcels: [], orders: [], chats: [] } : structuredClone(fixtures)
  let fail = scenario === 'error'
  async function list(collection, signal) {
    await wait()
    signal?.throwIfAborted()
    const reject = fail
    fail = false
    if (reject) throw new Error('Demo loading error')
    return structuredClone(data[collection])
  }
  return {
    listParcels: signal => list('parcels', signal),
    listOrders: signal => list('orders', signal),
    listChats: signal => list('chats', signal),
    ordersStore: {
      read: collection => structuredClone(data[collection]),
      write: (collection, value) => { data[collection] = structuredClone(value) },
    },
    chatsConnected: true,
  }
}
