import { useCallback, useEffect, useRef, useState } from 'react'
import { buildCriteria, SearchError } from './searchModel.js'
import { filterCouriers } from './searchPredicates.js'
import { HttpError } from '../../api/httpClient.js'

export function useCourierSearch(repository, context, filters, scenario, { mode = 'order', ownerId = context?.ownerId } = {}) {
  const [result, setResult] = useState({ status: 'idle', items: [], message: '' })
  const activeRequest = useRef(0)
  const controller = useRef(null)
  const invalidate = useCallback(() => {
    activeRequest.current += 1; controller.current?.abort()
    setResult({ status: 'idle', items: [], message: '' })
  }, [])
  // Sort is presentation-only; all other changes invalidate the submitted query.
  useEffect(() => { invalidate(); return () => { activeRequest.current += 1; controller.current?.abort() } },
    [repository, context, mode, ownerId, filters.routeFrom, filters.routeTo, filters.weight, filters.length, filters.depth, filters.height,
      filters.timeMode, filters.day, filters.fromTime, filters.toTime, filters.minPrice, filters.maxPrice, scenario, invalidate])

  async function search() {
    controller.current?.abort()
    const request = ++activeRequest.current
    const abort = new AbortController()
    controller.current = abort
    let criteria
    try { criteria = buildCriteria(context, filters, { mode, ownerId }) }
    catch (reason) { setResult({ status: 'error', items: [], message: reason.message }); return }
    setResult({ status: 'loading', items: [], message: '' })
    try {
      const data = await repository.getAll({ signal: abort.signal, scenario, criteria, onProgress: progress => {
        if (request === activeRequest.current && !abort.signal.aborted) setResult({ status: 'loading', items: [], message: '', progress })
      } })
      if (request !== activeRequest.current || abort.signal.aborted) return
      if (!data.complete) throw new SearchError('Завантажено лише частину пропозицій. Повний пошук ще недоступний.', 'INCOMPLETE')
      const items = filterCouriers(data.items, criteria)
      setResult({ status: items.length ? 'success' : 'empty', items, message: '' })
    } catch (reason) {
      if (request !== activeRequest.current || abort.signal.aborted) return
      setResult({ status: 'error', items: [], code: reason.code, message: reason instanceof SearchError || reason instanceof HttpError ? reason.message : 'Не вдалося виконати пошук. Спробуйте ще раз.' })
    }
  }
  return { result, search, invalidate }
}
