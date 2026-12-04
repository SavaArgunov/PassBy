import { HttpError } from './httpClient.js'

// Deliberately memory-only: no passwords/JWT in account objects or browser storage.
// Backend has no refresh endpoint; expiry requires a new login.
export function createAuthSession({ now = Date.now } = {}) {
  let session = null
  return {
    getToken() {
      if (session && session.expiresAt <= now()) session = null
      return session?.accessToken ?? null
    },
    clear(expectedToken) { if (!expectedToken || session?.accessToken === expectedToken) session = null },
    async login(client, email, password, { signal } = {}) {
      signal?.throwIfAborted()
      session = null
      const emailAddress = email.trim().toLowerCase()
      const data = await client.request('/api/auth/login', { method: 'POST', body: { emailAddress, password }, authenticated: false, signal })
      signal?.throwIfAborted()
      if (typeof data?.accessToken !== 'string' || !data.accessToken.trim() || !Number.isSafeInteger(data.expiresIn) || data.expiresIn <= 0) throw new HttpError('Некоректна відповідь сервера авторизації.', { code: 'CONTRACT' })
      session = { accessToken: data.accessToken, expiresAt: now() + data.expiresIn * 1000 }
      return { email: emailAddress }
    },
  }
}
