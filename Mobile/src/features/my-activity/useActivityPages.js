import { useEffect, useState } from 'react'

export function useActivityPages(load) {
  const [request, setRequest] = useState({ page:1, attempt:0 })
  const [result, setResult] = useState(null)
  useEffect(() => {
    const controller = new AbortController()
    const { signal } = controller
    async function run() {
      try {
        const data = await load(request.page, signal)
        if (signal.aborted) return
        setResult(previous => {
          const combined = request.page === 1 ? data.items : [...(previous?.items ?? []), ...data.items]
          const seen = new Set()
          const items = combined.filter(item => {
            const key = item.id ?? item.interactionContextId
            if (seen.has(key)) return false
            seen.add(key)
            return true
          })
          return { request, items, hasMore:data.hasMore }
        })
      } catch (error) {
        if (!signal.aborted) setResult(previous => ({
          request, items:request.page > 1 ? previous?.items ?? [] : [], error, hasMore:false,
        }))
      }
    }
    run()
    return () => controller.abort()
  }, [request, load])

  const busy = result?.request !== request
  return {
    items:result?.items ?? [], busy, error:busy ? null : result?.error,
    hasMore:!busy && Boolean(result?.hasMore),
    loadMore:() => {
      if (!busy && result?.hasMore) setRequest(current => current === request ? { page:current.page + 1, attempt:0 } : current)
    },
    retry:() => setRequest(current => ({ ...current, attempt:current.attempt + 1 })),
  }
}
