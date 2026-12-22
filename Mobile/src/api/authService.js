import { HttpError } from './httpClient.js'

// Deliberately memory-only: no passwords/JWT in account objects or browser storage.
// Backend has no refresh endpoint; expiry requires a new login.
export function createAuthSession({ now = Date.now } = {}) {
  let session = null
  let generation = 0
  const listeners = new Set()

  function clear(expectedToken, reason = 'logout') {
    if (expectedToken && expectedToken !== session?.accessToken) return
    generation++
    if (!session) return
    session = null
    for (const listener of listeners) listener(reason)
  }

  return {
    onEnd(listener) {
      listeners.add(listener)
      return () => listeners.delete(listener)
    },
    clear,
    getToken() {
      if (session && session.expiresAt <= now()) clear(session.accessToken, 'expired')
      return session?.accessToken ?? null
    },
    getAccount() {
      return session && { email:session.email, expiresAt:session.expiresAt }
    },
    updateEmail(email) {
      if (session) session.email = email
    },
    async login(client, email, password, { signal } = {}) {
      signal?.throwIfAborted()
      const attempt = ++generation
      session = null
      const emailAddress = email.trim().toLowerCase()
      const data = await client.request('/api/auth/login', { method: 'POST', body: { emailAddress, password }, authenticated: false, signal })
      signal?.throwIfAborted()
      if (typeof data?.accessToken !== 'string' || !data.accessToken.trim() || !Number.isSafeInteger(data.expiresIn) || data.expiresIn <= 0) throw new HttpError('Некоректна відповідь сервера авторизації.', { code: 'CONTRACT' })
      if (attempt !== generation) throw new DOMException('Запит скасовано', 'AbortError')
      session = { email:emailAddress, accessToken: data.accessToken, expiresAt: now() + data.expiresIn * 1000 }
      return { email: emailAddress }
    },
  }
}

export async function registerAccount(client, { email, password, phone }, signal) {
  const emailAddress = email.trim().toLowerCase()
  const phoneNumber = phone.trim()
  if (!phoneNumber || phoneNumber.length > 32) throw new HttpError('Перевірте номер телефону.')
  if (password.length < 12 || !password.trim()) throw new HttpError('Пароль має містити щонайменше 12 символів.')
  const data = await client.request('/api/auth/register', {
    authenticated:false, method:'POST', body:{ emailAddress, password, phoneNumber }, signal,
    parseResponse:response => {
      if (response.status !== 201) throw new Error('Expected HTTP 201')
      return response.json()
    },
  })
  if (data?.emailAddress !== emailAddress) throw new HttpError('Не вдалося підтвердити реєстрацію.')
  return { email:emailAddress }
}
