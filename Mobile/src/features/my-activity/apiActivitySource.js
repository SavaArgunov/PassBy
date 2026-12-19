import { HttpError } from '../../api/httpClient.js'

const statuses = { draft:'Draft', private:'Private', published:'Published', cancelled:'Cancelled' }
const roleNames = { sender:'DeliveryRequester', courier:'Deliverer' }
const pageSize = 20

// ASP.NET sends bigint IDs and decimals as JSON numbers. Preserve selected tokens
// before JSON.parse can round them. The first alternative consumes quoted strings.
export function parseActivityJson(text) {
  return JSON.parse(text.replace(/"(?:\\.|[^"\\])*"(?:\s*:\s*-?(?:0|[1-9]\d*)(?:\.\d+)?(?:[eE][+-]?\d+)?)?/g,
    token => token.replace(/^"([a-zA-Z]+(?:Id|PriceWithoutCommission|RewardReceived))"\s*:\s*(-?\d+(?:\.\d+)?)(?![.\deE+-])$/, '"$1":"$2"')))
}

function contractError() {
  return new HttpError('Сервер повернув некоректні дані активності.', { code:'CONTRACT' })
}

function id(value) {
  if ((typeof value === 'number' && !Number.isSafeInteger(value)) || !/^[1-9]\d{0,18}$/.test(String(value)) ||
      BigInt(value) > 9223372036854775807n) throw contractError()
  return String(value)
}

function point(latitude, longitude) {
  return Number.isFinite(latitude) && Math.abs(latitude) <= 90 &&
    Number.isFinite(longitude) && Math.abs(longitude) <= 180
    ? `${latitude.toFixed(4)}, ${longitude.toFixed(4)}` : null
}

function shipment(dto) {
  const { shipmentName: name, shipmentDescription: description, shipmentWeight: weight,
    shipmentLength: length, shipmentDepth: width, shipmentHeight: height } = dto
  return { id:id(dto.deliveryRequesterShipmentId), name, description, weight, length, width, height }
}

function requesterOrder(dto) {
  return {
    id:id(dto.deliveryRequesterIntentId), role:'sender', orderStatusCode:dto.orderStatusCode,
    from:point(dto.receivingLatitude,dto.receivingLongitude), to:point(dto.destinationLatitude,dto.destinationLongitude),
    createdAt:dto.createdAtUtc, minPrice:dto.minPriceWithoutCommission, maxPrice:dto.maxPriceWithoutCommission,
    shipment:shipment(dto),
  }
}

function courierOrder(dto) {
  return {
    id:id(dto.delivererIntentId), role:'courier', orderStatusCode:dto.orderStatusCode,
    from:point(dto.startLatitude,dto.startLongitude), to:point(dto.endLatitude,dto.endLongitude),
    date:dto.departureTimeAtUtc, createdAt:dto.createdAtUtc,
    minPrice:dto.minRewardReceived, maxPrice:dto.maxRewardReceived,
    weight:dto.availableMaxWeight, length:dto.availableMaxLength, width:dto.availableMaxDepth, height:dto.availableMaxHeight,
    activeDealId:dto.activeDealId == null ? null : id(dto.activeDealId),
    activeDealCount:dto.activeDealCount, fulfilledDealCount:dto.fulfilledDealCount,
    isAvailableAsInitiator:dto.isAvailableAsInitiator,
  }
}

function chat(dto) {
  return {
    id:id(dto.interactionContextId), interactionContextId:id(dto.interactionContextId),
    interactionStatusCode:dto.interactionStatusCode, startedAt:dto.interactionStartAtUtc,
    messageCount:dto.messageCount, canSendMessage:dto.canSendMessage,
  }
}

function message(dto) {
  return { id:id(dto.userMessageId), text:dto.userMessageText, sentAt:dto.sentAtUtc, authorId:id(dto.authorUserId) }
}

function deal(dto) {
  return { ...dto, id:id(dto.dealId) }
}

export async function getActivityIdentity(client, signal) {
  const data = await client.request('/api/roles/my', { signal, parseResponse: async response => parseActivityJson(await response.text()) })
  if (!Array.isArray(data?.roles)) throw contractError()
  return {
    userId:id(data.userId),
    granted:Object.entries(roleNames).filter(([, name]) => data.roles.some(role => role.name === name && role.isBlocked === false))
      .map(([role]) => role),
  }
}

export function createApiActivitySource(client) {
  function request(path, params, signal) {
    const query = new URLSearchParams(params)
    return client.request(query.size ? `${path}?${query}` : path,
      { signal, parseResponse: async response => parseActivityJson(await response.text()) })
  }

  async function paged(path, page, signal, map, params = {}, size = pageSize) {
    if (!Number.isInteger(page) || page < 1 || page > 1000000) throw contractError()
    const data = await request(path, { ...params, page, pageSize:size }, signal)
    if (!Array.isArray(data?.items) || data.page !== page || data.pageSize !== size ||
        data.items.length > size || typeof data.hasMore !== 'boolean' || (data.hasMore && !data.items.length)) throw contractError()
    return { items:data.items.map(map), hasMore:data.hasMore }
  }

  const history = '/api/activity/history'
  const messages = (interactionId, page, signal, size) =>
    paged(`${history}/interactions/${id(interactionId)}/messages`, page, signal, message, {}, size)

  async function latestMessages(items, signal) {
    // List response has no preview. Limit concurrent supplemental reads to four.
    let next = 0
    async function worker() {
      while (next < items.length) {
        signal?.throwIfAborted()
        const item = items[next++]
        if (!(item.messageCount > 0)) continue
        try {
          const last = (await messages(item.id, 1, signal, 1)).items[0]
          if (last) { item.lastMessage = last.text; item.lastMessageAt = last.sentAt }
        } catch (error) {
          if (signal?.aborted || error?.status === 401) throw error
          item.previewUnavailable = true
        }
      }
    }
    await Promise.all(Array.from({ length:Math.min(items.length,4) }, worker))
  }

  return {
    server:true,
    async loadPage(tab, { role, filter = 'all', page, signal }) {
      if (tab === 'parcels') return paged('/api/activity/shipments', page, signal, shipment)
      if (tab === 'chats') {
        const result = await paged('/api/activity/chats', page, signal, chat)
        await latestMessages(result.items, signal)
        return result
      }
      if (tab !== 'orders' || !Object.hasOwn(roleNames,role) || (filter !== 'all' && !Object.hasOwn(statuses,filter))) throw contractError()
      const params = filter === 'all' ? {} : { status:statuses[filter] }
      if (role === 'sender') return paged('/api/activity/requester/orders', page, signal, requesterOrder, params)
      const data = await request('/api/deliverer/orders', params, signal)
      if (!Array.isArray(data)) throw contractError()
      return { items:data.map(courierOrder), hasMore:false }
    },
    async getCourierOrder(orderId, signal) {
      return courierOrder(await request(`/api/deliverer/orders/${id(orderId)}`, {}, signal))
    },
    orderInteractions(orderId, role, page, signal) {
      return paged(`${history}/orders/${id(orderId)}/interactions`, page, signal, chat, { role:roleNames[role] })
    },
    messages,
    interactionDeals(interactionId, page, signal) {
      return paged(`${history}/interactions/${id(interactionId)}/deals`, page, signal, deal)
    },
    async getDeal(dealId, signal) {
      return deal(await request(`/api/deals/${id(dealId)}`, {}, signal))
    },
  }
}
