const API_URL = (import.meta.env.VITE_API_URL || '').replace(/\/$/, '')
const TOKEN_KEY = 'passby_access_token'
const MOCK_PREFIX = 'passby_mock_requester_v1'
const MOCK_UNHANDLED = Symbol('mock-unhandled')

export function getAccessToken() {
  return localStorage.getItem(TOKEN_KEY)
}

export function logout() {
  localStorage.removeItem(TOKEN_KEY)
}

function mockStorageKey(collection) {
  const token = getAccessToken() || 'anonymous'
  let hash = 2166136261
  for (let index = 0; index < token.length; index += 1) {
    hash = Math.imul(hash ^ token.charCodeAt(index), 16777619)
  }
  return `${MOCK_PREFIX}:${(hash >>> 0).toString(16)}:${collection}`
}

function readMockItems(collection) {
  try {
    const value = JSON.parse(localStorage.getItem(mockStorageKey(collection)) || '[]')
    return Array.isArray(value) ? value : []
  } catch {
    return []
  }
}

function writeMockItems(collection, items) {
  localStorage.setItem(mockStorageKey(collection), JSON.stringify(items))
}

function mockRequesterRequest(path, method, body) {
  const pathname = path.split('?')[0].replace(/\/$/, '')
  const shipmentPath = '/api/requester/shipments'
  const orderPath = '/api/requester/orders'

  if (pathname === shipmentPath) {
    const items = readMockItems('shipments')
    if (method === 'GET') return items
    if (method === 'POST') {
      const item = { ...body, shipmentId: Date.now(), createdAtUtc: new Date().toISOString() }
      writeMockItems('shipments', [item, ...items])
      return item
    }
    return MOCK_UNHANDLED
  }

  const shipmentMatch = pathname.match(/^\/api\/requester\/shipments\/([^/]+)$/)
  if (shipmentMatch && method === 'PUT') {
    const items = readMockItems('shipments')
    const updated = { ...body, shipmentId: Number(shipmentMatch[1]) }
    writeMockItems('shipments', items.map(item => String(item.shipmentId) === shipmentMatch[1] ? updated : item))
    return updated
  }

  if (pathname === orderPath) {
    const items = readMockItems('orders')
    if (method === 'GET') return items
    if (method === 'POST') {
      const item = {
        ...body,
        deliveryRequesterIntentId: Date.now(),
        orderStatusCode: body?.saveAsDraft ? 'Draft' : 'Private',
        createdAtUtc: new Date().toISOString(),
      }
      writeMockItems('orders', [item, ...items])
      return item
    }
    return MOCK_UNHANDLED
  }

  const orderMatch = pathname.match(/^\/api\/requester\/orders\/([^/]+)(?:\/(cancel|publish|unpublish))?$/)
  if (orderMatch) {
    const [, id, action] = orderMatch
    const items = readMockItems('orders')
    const index = items.findIndex(item => String(item.deliveryRequesterIntentId) === id)
    if (index < 0) return MOCK_UNHANDLED
    if (!action && method === 'GET') return items[index]
    if (!action && method === 'PUT') {
      items[index] = { ...items[index], ...body, deliveryRequesterIntentId: Number(id) }
    } else if (method === 'POST' && action) {
      items[index] = {
        ...items[index],
        orderStatusCode: action === 'publish' ? 'Published' : action === 'unpublish' ? 'Private' : 'Cancelled',
      }
    } else {
      return MOCK_UNHANDLED
    }
    writeMockItems('orders', items)
    return items[index]
  }

  return MOCK_UNHANDLED
}

async function request(path, { method = 'GET', body, auth = true, headers = {} } = {}) {
  if (!API_URL) throw new Error('Адресу сервера не налаштовано.')

  const requestHeaders = { Accept: 'application/json', ...headers }
  if (body !== undefined) requestHeaders['Content-Type'] = 'application/json'
  if (auth) {
    const token = getAccessToken()
    if (!token) throw new Error('Увійдіть до акаунта, щоб продовжити.')
    requestHeaders.Authorization = `Bearer ${token}`
  }

  let response
  try {
    response = await fetch(`${API_URL}${path}`, {
      method,
      headers: requestHeaders,
      ...(body === undefined ? {} : { body: JSON.stringify(body) }),
    })
  } catch {
    throw new Error('Не вдалося з’єднатися із сервером. Перевірте мережу та адресу API.')
  }

  const result = response.status === 204 ? null : await response.json().catch(() => ({}))
  if (!response.ok) {
    if (response.status === 404) {
      const mocked = mockRequesterRequest(path, method, body)
      if (mocked !== MOCK_UNHANDLED) return mocked
    }
    const message = result?.message || result?.title ||
      (response.status === 401 ? 'Сесія завершилась. Увійдіть ще раз.' :
        response.status === 500 ? 'Сервер тимчасово не працює.' : `Помилка сервера (${response.status}).`)
    if (response.status === 401 && auth) logout()
    throw new Error(message)
  }
  return result
}

export const authApi = {
  register: ({ email, password, phone }) => request('/api/auth/register', {
    method: 'POST', auth: false,
    body: { emailAddress: email, password, phoneNumber: phone },
  }),
  async login({ email, password }) {
    const result = await request('/api/auth/login', {
      method: 'POST', auth: false,
      body: { emailAddress: email, password },
    })
    if (result?.accessToken) localStorage.setItem(TOKEN_KEY, result.accessToken)
    return result
  },
}

export const rolesApi = {
  mine: () => request('/api/roles/my'),
  acquire: role => request('/api/roles/acquire', { method: 'POST', body: { role } }),
}

export const verificationApi = {
  documents: () => request('/api/verification/documents'),
  document: id => request(`/api/verification/documents/${encodeURIComponent(id)}`),
  status: () => request('/api/verification/status'),
  validateDocument: documentReference => request('/api/verification/documents/validate', {
    method: 'POST', body: { providerCode: 'MockBank', documentReference },
  }),
  verifyIdentity: ({ documentId, proof, requestId }) => request('/api/verification/attempts', {
    method: 'POST', body: { documentId, proof },
    headers: { 'Idempotency-Key': requestId },
  }),
}

export const delivererOrdersApi = {
  list: () => request('/api/deliverer/orders'),
  get: id => request(`/api/deliverer/orders/${encodeURIComponent(id)}`),
  create: body => request('/api/deliverer/orders', { method: 'POST', body }),
  update: (id, body) => request(`/api/deliverer/orders/${encodeURIComponent(id)}`, { method: 'PATCH', body }),
  cancel: id => request(`/api/deliverer/orders/${encodeURIComponent(id)}/cancel`, { method: 'POST' }),
  publish: id => request(`/api/deliverer/orders/${encodeURIComponent(id)}/publish`, { method: 'POST' }),
  unpublish: id => request(`/api/deliverer/orders/${encodeURIComponent(id)}/unpublish`, { method: 'POST' }),
  search: ({ page = 1, pageSize = 20 } = {}) =>
    request(`/api/deliverer/orders/search?page=${page}&pageSize=${pageSize}`),
}

export const requesterShipmentsApi = {
  list: () => request('/api/requester/shipments'),
  create: body => request('/api/requester/shipments', { method: 'POST', body }),
  update: (id, body) => request(`/api/requester/shipments/${encodeURIComponent(id)}`, { method: 'PUT', body }),
}

export const requesterOrdersApi = {
  list: () => request('/api/requester/orders'),
  get: id => request(`/api/requester/orders/${encodeURIComponent(id)}`),
  create: body => request('/api/requester/orders', { method: 'POST', body }),
  update: (id, body) => request(`/api/requester/orders/${encodeURIComponent(id)}`, { method: 'PUT', body }),
  cancel: id => request(`/api/requester/orders/${encodeURIComponent(id)}/cancel`, { method: 'POST' }),
  publish: id => request(`/api/requester/orders/${encodeURIComponent(id)}/publish`, { method: 'POST' }),
  unpublish: id => request(`/api/requester/orders/${encodeURIComponent(id)}/unpublish`, { method: 'POST' }),
}

export const dealsApi = {
  list: ({ active } = {}) => request(`/api/deals${active === undefined ? '' : `?active=${active}`}`),
  get: id => request(`/api/deals/${encodeURIComponent(id)}`),
  create: body => request('/api/deals', { method: 'POST', body }),
  updateTerms: (id, body) => request(`/api/deals/${encodeURIComponent(id)}/terms`, { method: 'PUT', body }),
  cancel: id => request(`/api/deals/${encodeURIComponent(id)}/cancel`, { method: 'POST' }),
  confirmation: id => request(`/api/deals/${encodeURIComponent(id)}/confirmation`),
  confirm: (id, body) => request(`/api/deals/${encodeURIComponent(id)}/confirmation`, { method: 'POST', body }),
  confirmationCodes: id => request(`/api/deals/${encodeURIComponent(id)}/confirmation-codes`),
  stage: id => request(`/api/deals/${encodeURIComponent(id)}/stage`),
  stageHistory: id => request(`/api/deals/${encodeURIComponent(id)}/stage/history`),
  changeStage: (id, body) => request(`/api/deals/${encodeURIComponent(id)}/stage`, { method: 'POST', body }),
  completion: id => request(`/api/deals/${encodeURIComponent(id)}/completion`),
  confirmCompletion: (id, body) => request(`/api/deals/${encodeURIComponent(id)}/completion`, { method: 'POST', body }),
}
