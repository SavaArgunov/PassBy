import { createAuthSession } from './authService.js'
import { createHttpClient } from './httpClient.js'

export const authSession = createAuthSession()
export const apiClient = createHttpClient({
  baseUrl: import.meta.env.VITE_API_BASE_URL || 'http://localhost:8080',
  getToken: () => authSession.getToken(),
  onUnauthorized: token => authSession.clear(token, 'expired'),
})
