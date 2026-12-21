export class HttpError extends Error {
  constructor(message, { status = 0, code = 'NETWORK', fieldErrors } = {}) { super(message); this.status = status; this.code = code; this.fieldErrors = fieldErrors }
}

export function createHttpClient({ baseUrl, getToken = () => null, onUnauthorized = () => {}, fetchImpl = globalThis.fetch, timeoutMs = 30000 }) {
  const base = new URL(baseUrl)
  if (!['http:', 'https:'].includes(base.protocol) || base.username || base.password || base.search || base.hash) throw new Error('Некоректний API Base URL.')
  base.pathname = `${base.pathname.replace(/\/$/, '')}/`
  return {
    async request(path, { method = 'GET', body, signal, authenticated = true, parseResponse = response => response.json() } = {}) {
      // Callers supply application-relative paths only; never send JWT to another origin.
      if (!path.startsWith('/') || path.startsWith('//')) throw new Error('Потрібен відносний API-шлях.')
      const url = new URL(path.slice(1), base)
      if (url.origin !== base.origin || !url.pathname.startsWith(base.pathname) || url.username || url.password || url.hash) throw new Error('API-шлях виходить за межі Base URL.')
      signal?.throwIfAborted()
      const token = authenticated ? getToken() : null
      if (authenticated && !token) throw new HttpError('Увійдіть до серверного акаунта.', { status: 401, code: 'UNAUTHORIZED' })
      const controller = new AbortController()
      const abort = () => controller.abort()
      signal?.addEventListener('abort', abort, { once: true })
      let timedOut = false
      const timer = setTimeout(() => { timedOut = true; controller.abort() }, timeoutMs)
      try {
        const response = await fetchImpl(url, {
          method, signal: controller.signal, credentials: 'omit', redirect: 'error',
          headers: { Accept: 'application/json', ...(body !== undefined ? { 'Content-Type': 'application/json' } : {}), ...(token ? { Authorization: `Bearer ${token}` } : {}) },
          ...(body !== undefined ? { body: JSON.stringify(body) } : {}),
        })
        if (response.status === 401) {
          if (authenticated) onUnauthorized(token)
          throw new HttpError(authenticated ? 'Сеанс завершився. Увійдіть повторно.' : 'Неправильна електронна пошта або пароль.', { status: 401, code: 'UNAUTHORIZED' })
        }
        if (response.status === 403) throw new HttpError(authenticated ? 'Ваш серверний акаунт не має доступу до цієї дії.' : 'Вхід заборонено. Зверніться до адміністратора.', { status: 403, code: 'FORBIDDEN' })
        if (response.status === 404) throw new HttpError('Запис не знайдено або він недоступний.', { status:404, code:'NOT_FOUND' })
        if (response.status === 400) {
          const problem = await response.json().catch(() => null)
          if (problem?.message === 'Current password is incorrect.') {
            throw new HttpError('Поточний пароль неправильний.', { status:400, code:'CURRENT_PASSWORD' })
          }
          const fieldErrors = Object.create(null)
          if (problem?.errors && typeof problem.errors === 'object' && !Array.isArray(problem.errors)) {
            for (const key of Object.keys(problem.errors)) fieldErrors[key.replace(/^\$\./,'').split('.').at(-1).toLowerCase()] = true
          }
          // Field names are a contract; server wording/title/traceId are not UI copy.
          throw new HttpError('Сервер відхилив параметри запиту. Перевірте введені дані.', { status:400, code:'VALIDATION', fieldErrors })
        }
        if (!response.ok) throw new HttpError(`Сервер не зміг виконати запит (${response.status}). Спробуйте ще раз.`, { status: response.status, code: 'HTTP' })
        if (response.status === 204) return null
        try { return await parseResponse(response) } catch { throw new HttpError('Сервер повернув некоректну відповідь.', { code: 'CONTRACT' }) }
      } catch (error) {
        if (signal?.aborted) throw new DOMException('Запит скасовано', 'AbortError')
        if (timedOut) throw new HttpError('Час очікування відповіді вичерпано. Спробуйте ще раз.', { code: 'TIMEOUT' })
        if (error instanceof HttpError) throw error
        throw new HttpError('Не вдалося з’єднатися із сервером. Перевірте мережу та спробуйте ще раз.', { code: 'NETWORK' })
      } finally { clearTimeout(timer); signal?.removeEventListener('abort', abort) }
    },
  }
}
