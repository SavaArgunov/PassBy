const TOKEN_KEY = 'passby_mobile_token'

export function getToken() {
  return sessionStorage.getItem(TOKEN_KEY)
}

export function setToken(token) {
  if (token) {
    sessionStorage.setItem(TOKEN_KEY, token)
  } else {
    sessionStorage.removeItem(TOKEN_KEY)
  }
}

export async function apiRequest(
  path,
  { method = 'GET', body, auth = true } = {}
) {
  const headers = {
    Accept: 'application/json',
  }

  if (body !== undefined) {
    headers['Content-Type'] = 'application/json'
  }

  if (auth) {
    const token = getToken()

    if (!token) {
      throw new Error('Необхідно авторизуватися.')
    }

    headers.Authorization = `Bearer ${token}`
  }

  let response

  try {
    response = await fetch(path, {
      method,
      headers,
      body: body !== undefined
        ? JSON.stringify(body)
        : undefined,
    })
  } catch {
    const error = new Error('Немає з’єднання з сервером.')
    error.status = 0
    throw error
  }

  const data = await response.json().catch(() => null)

  if (!response.ok) {
    if (response.status === 401 && auth) {
      setToken(null)
    }

    const error = new Error(
      response.status >= 500 ? `Помилка сервера: ${response.status}` :
        data?.message || `Помилка сервера: ${response.status}`
    )
    error.status = response.status
    error.code = data?.code
    throw error
  }

  return data
}

export const authApi = {
  register: (emailAddress, password, phoneNumber) =>
    apiRequest('/api/auth/register', {
      method: 'POST',
      auth: false,
      body: {
        emailAddress,
        password,
        phoneNumber,
      },
    }),

  login: async (emailAddress, password) => {
    const data = await apiRequest('/api/auth/login', {
      method: 'POST',
      auth: false,
      body: {
        emailAddress,
        password,
      },
    })

    if (!data?.accessToken) {
      throw new Error('Сервер не повернув токен.')
    }

    setToken(data.accessToken)

    return data
  },

  logout: () => setToken(null),
}

export const rolesApi = {
  mine: () => apiRequest('/api/roles/my'),

  acquire: role =>
    apiRequest('/api/roles/acquire', {
      method: 'POST',
      body: { role },
    }),
}

const ordersPath = '/api/deliverer/orders'

export const courierOrdersApi = {
  list: () => apiRequest(ordersPath),

  get: id => apiRequest(`${ordersPath}/${id}`),

  create: data => apiRequest(ordersPath, {
    method: 'POST',
    body: data,
  }),

  update: (id, data) =>
    apiRequest(`${ordersPath}/${id}`, {
      method: 'PATCH',
      body: data,
    }),

  publish: id =>
    apiRequest(`${ordersPath}/${id}/publish`, {
      method: 'POST',
    }),

  unpublish: id =>
    apiRequest(`${ordersPath}/${id}/unpublish`, {
      method: 'POST',
    }),

  cancel: id =>
    apiRequest(`${ordersPath}/${id}/cancel`, {
      method: 'POST',
    }),
}

const dealsPath = '/api/deals'

export const dealsApi = {
  list: () =>
    apiRequest(dealsPath),

  get: id =>
    apiRequest(`${dealsPath}/${id}`),

  payment: id =>
    apiRequest(`${dealsPath}/${id}/payment`),

  stage: id =>
    apiRequest(`${dealsPath}/${id}/stage`),

  history: id =>
    apiRequest(`${dealsPath}/${id}/stage/history`),

  confirmHandover: (id, pickupCode) =>
    apiRequest(`${dealsPath}/${id}/stage`, {
      method: 'POST',
      body: { stage: 'Handover', pickupCode },
    }),

  confirmDelivery: (id, deliveryCode) =>
    apiRequest(`${dealsPath}/${id}/completion`, {
      method: 'POST',
      body: { deliveryCode },
    }),

  changeStage: (id, data) =>
    apiRequest(`${dealsPath}/${id}/stage`, {
      method: 'POST',
      body: data,
    }),

  codes: id =>
    apiRequest(`${dealsPath}/${id}/confirmation-codes`),

  completion: id =>
    apiRequest(`${dealsPath}/${id}/completion`),

  confirmCompletion: (id, data = {}) =>
    apiRequest(`${dealsPath}/${id}/completion`, {
      method: 'POST',
      body: data,
    }),
}
