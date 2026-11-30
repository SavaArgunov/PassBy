import { SearchError } from './searchModel.js'
import { DecimalError } from './serverDecimal.js'
import { HttpError } from '../../api/httpClient.js'

export const emptySearch = () => ({ status:'idle', items:[], page:0, hasMore:false, loadingMore:false, message:'' })

// One user action = one page. No local predicates or comparators on API results.
export function createSearchPager(repository, onChange) {
  let state = emptySearch(), generation = 0, controller = null, submitted = null, busy = false
  const publish = value => { state = value; onChange(state) }
  function reset() {
    generation++; controller?.abort(); controller = null; busy = false; submitted = null
    publish(emptySearch())
  }
  function fail(error, more = false) {
    const message = error instanceof SearchError || error instanceof DecimalError || error instanceof HttpError ? error.message : 'Не вдалося виконати пошук. Спробуйте ще раз.'
    publish({ ...(more ? state : emptySearch()), status:more ? 'success' : 'error', loadingMore:false, moreError:more, code:error.code, fieldErrors:error.fieldErrors, message })
  }
  async function load(more) {
    if (busy || !submitted || (more && !state.hasMore)) return
    busy = true
    const request = ++generation, abort = new AbortController()
    controller = abort
    const next = more ? state.page + 1 : 1
    publish({ ...(more ? state : emptySearch()), status:more ? 'success' : 'loading', loadingMore:more, moreError:false, message:'' })
    try {
      const data = await repository.getPage({ ...submitted, page:next, signal:abort.signal })
      if (request !== generation || abort.signal.aborted) return
      const items = more ? [...state.items] : [], ids = new Set(items.map(x=>x.id))
      for (const item of data.items) if (!ids.has(item.id)) { ids.add(item.id); items.push(item) }
      publish({ status:items.length ? 'success' : 'empty', items, page:data.page, hasMore:data.hasMore, total:data.total, loadingMore:false, message:'' })
    } catch (error) {
      if (request !== generation || abort.signal.aborted) return
      fail(error, more)
    } finally { if (request === generation) busy = false }
  }
  return {
    reset, fail,
    search(query, scenario) { reset(); submitted = { query, scenario }; return load(false) },
    loadMore() { return load(true) },
  }
}
