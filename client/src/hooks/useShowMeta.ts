import { useEffect } from 'react'
import { useQuery, useQueryClient } from '@tanstack/react-query'
import { trpcClient, useTRPC } from '../lib/trpc'
import { qk } from '../lib/queryKeys'

const TITLE_CACHE_KEYS = [
  qk.watchlist,
  qk.continueWatching,
  qk.notifications,
  qk.queue,
  qk.genreCards,
  qk.insights,
  qk.insightsCleanup,
  qk.insightsDay,
  qk.insightsRecommendations,
] as const

export function useShowMeta(showId: string | undefined) {
  const trpc = useTRPC()
  const queryClient = useQueryClient()
  const query = useQuery({
    queryKey: [qk.showMeta, showId],
    queryFn: async () => {
      if (!showId) return {}
      return trpcClient.data.showMeta.query({ id: showId }) as Promise<Record<string, unknown>>
    },
    enabled: !!showId,
    staleTime: 30000,
  })
  const meta = query.data
  useEffect(() => {
    if (!showId || !meta || Object.keys(meta).length === 0) return
    for (const key of TITLE_CACHE_KEYS) {
      void queryClient.invalidateQueries({ queryKey: [key] })
    }
    void queryClient.invalidateQueries(trpc.continueWatching.pathFilter())
    void queryClient.invalidateQueries(trpc.notifications.pathFilter())
    void queryClient.invalidateQueries(trpc.queue.pathFilter())
  }, [meta, queryClient, showId, trpc])
  return query
}
