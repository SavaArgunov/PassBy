import { useEffect, useMemo, useState } from 'react'
import { buildCriteria } from './searchModel.js'
import { buildServerSearch } from './serverSearchQuery.js'
import { createSearchPager, emptySearch } from './searchPager.js'

export function useCourierSearch(repository, context, filters, scenario, { mode = 'order', ownerId = context?.ownerId, demo = false } = {}) {
  const [result, setResult] = useState(emptySearch)
  const pager = useMemo(() => createSearchPager(repository, setResult), [repository])
  useEffect(() => {
    pager.reset()
    return () => pager.reset()
  }, [pager, context, mode, ownerId, demo, filters.routeFrom, filters.routeTo, filters.weight, filters.length, filters.depth, filters.height,
    filters.timeMode, filters.day, filters.fromTime, filters.toTime, filters.minPrice, filters.maxPrice, filters.sort, scenario])

  function search() {
    try {
      const query = demo ? { criteria:buildCriteria(context, filters, {mode,ownerId}), sort:filters.sort } : buildServerSearch(context, filters, {mode})
      return pager.search(query, scenario)
    } catch (error) { pager.reset(); pager.fail(error) }
  }
  return { result, search, loadMore:() => pager.loadMore(), invalidate:() => pager.reset() }
}
