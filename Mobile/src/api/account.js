import { HttpError } from './httpClient.js'

const roleNames = { sender:'DeliveryRequester', courier:'Deliverer' }

export async function verificationStatus(client, signal) {
  const data = await client.request('/api/verification/status', { signal })
  if (!data || !Object.hasOwn(data,'lastAttempt')) throw new HttpError('Не вдалося перевірити статус.')
  const attempt = data.lastAttempt
  if (attempt?.verificationCode !== 'Succeeded' || !attempt.validUntilUtc) return false
  const date = attempt.validUntilUtc
  return Date.parse(/Z$|[+-]\d\d:\d\d$/i.test(date) ? date : date + 'Z') > Date.now()
}

function readRoles(data) {
  if (!Array.isArray(data?.roles)) throw new HttpError('Не вдалося отримати ролі.')
  return Object.keys(roleNames).filter(key =>
    data.roles.some(role => role.name === roleNames[key] && role.isBlocked === false))
}

export async function acquireRole(client, role, signal) {
  const data = await client.request('/api/roles/acquire', {
    method:'POST', body:{ role:roleNames[role] }, signal,
  })
  const roles = readRoles(data)
  if (!roles.includes(role)) throw new HttpError('Роль недоступна.')
  return roles
}

export async function loadAccount(client, signal) {
  const [identity, identityVerified, methods] = await Promise.all([
    client.request('/api/roles/my', { signal, parseResponse:async response => {
      // Preserve the int64 identity before converting the response to JS numbers.
      const text = await response.text()
      return JSON.parse(text.replace(/"userId"\s*:\s*(\d+)/, '"userId":"$1"'))
    } }),
    verificationStatus(client,signal),
    client.request('/api/users/me/payment-methods', { signal }).catch(error => {
      if (signal?.aborted || error.status === 401) throw error
      return null
    }),
  ])
  const roles = readRoles(identity)
  if (!/^[1-9]\d*$/.test(identity.userId)) throw new HttpError('Не вдалося визначити акаунт.')
  return {
    userId:identity.userId, roles, role:roles[0] ?? null, identityVerified,
    paymentAdded:Array.isArray(methods) ? methods.length > 0 : null,
  }
}
