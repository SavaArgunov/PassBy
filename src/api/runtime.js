import { createAuthSession } from './authService.js'
import { createHttpClient } from './httpClient.js'

export const authSession = createAuthSession()
export const apiClient = createHttpClient({
  baseUrl: import.meta.env.DEV
    ? window.location.origin
    : import.meta.env.VITE_API_URL || import.meta.env.VITE_API_BASE_URL || 'http://localhost:8080',
  getToken: () => localStorage.getItem('passby_access_token') || authSession.getToken(),
  onUnauthorized: token => {
    authSession.clear(token)
    if (localStorage.getItem('passby_access_token') === token) localStorage.removeItem('passby_access_token')
  },
})
