import { useQueries, useQuery } from '@tanstack/react-query'
import { trpcClient, useTRPC } from '../lib/trpc'
import type { RouterOutputs } from '../lib/trpc'
import { qk } from '../lib/queryKeys'

export interface AsmrEpisodeAvailability {
  sub?: number
  dub?: number
}

export interface AsmrEpisodeAvailabilityDetail {
  sub?: string[]
  dub?: string[]
}

export interface AsmrWork {
  _id: string
  id?: string
  name: string
  thumbnail?: string
  description?: string
  isAdult?: boolean
  rating?: string
  type?: string
  nativeName?: string
  englishName?: string
  availableEpisodes?: AsmrEpisodeAvailability
  availableEpisodesDetail?: AsmrEpisodeAvailabilityDetail
}

export interface AsmrBrowseResult {
  shows: AsmrWork[]
  hasNext: boolean
  provider?: string
}

export interface AsmrTrack {
  resolutionStr: string
  link: string
  hls: boolean
}

export interface AsmrChapter {
  time: number
  label: string
}

export interface AsmrWorkDetail {
  rjCode: string
  description: string
  tracks: AsmrTrack[]
  images?: string[]
  chapters?: AsmrChapter[]
}

const STALE_5_MIN = 5 * 60 * 1000

export const PER_PAGE = 15

export const useAsmrBrowse = (
  query: string,
  page: number,
  sort: string,
  rating: string,
  provider = ''
) => {
  const pageCount = page + 1

  const queries = useQueries({
    queries: Array.from({ length: pageCount }, (_, i) => {
      const n = i + 1
      return {
        queryKey: [qk.asmrBrowse, provider, query, n, sort, rating],
        queryFn: () => {
          const trimmed = query.trim()
          return trpcClient.asmr.browse.query({
            provider: provider || undefined,
            q: trimmed || undefined,
            page: n,
            sort: sort && sort !== 'latest' ? sort : undefined,
            rating: rating || undefined,
          })
        },
        staleTime: STALE_5_MIN,
      }
    }),
  })

  const seen = new Set<string>()
  const flat: AsmrWork[] = []
  for (const q of queries) {
    for (const w of (q.data as AsmrBrowseResult | undefined)?.shows ?? []) {
      const k = w.id || w._id
      if (!k || seen.has(k)) continue
      seen.add(k)
      flat.push(w)
    }
  }
  const windowShows = flat.slice((page - 1) * PER_PAGE, page * PER_PAGE)

  const lastData = queries[queries.length - 1]?.data as AsmrBrowseResult | undefined
  const hasNext = Boolean(lastData && (lastData.hasNext || flat.length > page * PER_PAGE))

  const isLoading = queries.some((q) => q.isLoading)
  const isFetching = queries.some((q) => q.isFetching)
  const isError = queries.some((q) => q.isError)

  return {
    data: {
      shows: windowShows,
      hasNext,
      provider: lastData?.provider || provider,
    } as AsmrBrowseResult,
    isLoading,
    isError,
    isFetching,
  }
}

export const useAsmrWork = (rjCode: string | null, provider = '') => {
  const trpc = useTRPC()
  const query = useQuery({
    ...trpc.asmr.work.queryOptions({ rj: rjCode as string, provider: provider || undefined }),
    enabled: !!rjCode,
    staleTime: STALE_5_MIN,
    refetchOnMount: 'always',
  })
  return { ...query, data: query.data as RouterOutputs['asmr']['work'] | undefined }
}

const SPOTLIGHT_MONTH_PAGES = 15
const SPOTLIGHT_NEED = 6

export function isAsmrSpotlightSafe(work: AsmrWork): boolean {
  if (work.isAdult) return false
  if (!work.thumbnail) return false
  const rating = (work.rating || '').toLowerCase()
  return rating === '' || rating === 'sfw'
}

function mergeSpotlightShows(lists: AsmrWork[][], need: number): AsmrWork[] {
  const seen = new Set<string>()
  const out: AsmrWork[] = []
  for (const shows of lists) {
    for (const work of shows) {
      if (out.length >= need) return out
      const id = work.id || work._id
      if (!id || seen.has(id)) continue
      seen.add(id)
      if (isAsmrSpotlightSafe(work)) out.push(work)
    }
  }
  return out
}

export interface AsmrFilterOption {
  value: string
  label: string
}
export interface AsmrSortGroup {
  label: string
  options: AsmrFilterOption[]
}
export interface AsmrFilters {
  provider?: string
  sortGroups: AsmrSortGroup[]
  ratingOptions: AsmrFilterOption[]
  safeRatingOptions: AsmrFilterOption[]
  ratingLabel?: string
}

export const useAsmrFilters = (provider = '') => {
  const trpc = useTRPC()
  const q = useQuery({
    ...trpc.asmr.filters.queryOptions({ provider: provider || undefined }),
    staleTime: STALE_5_MIN,
  })
  return { ...q, data: q.data as AsmrFilters | undefined }
}

export const useAsmrSpotlight = (enabled = true, provider = '') => {
  const month = useQueries({
    queries: Array.from({ length: SPOTLIGHT_MONTH_PAGES }, (_, i) => {
      const n = i + 1
      return {
        queryKey: [qk.asmrBrowse, provider, '', n, 'popular_month', ''],
        queryFn: () =>
          trpcClient.asmr.browse.query({
            provider: provider || undefined,
            page: n,
            sort: 'popular_month',
          }),
        staleTime: STALE_5_MIN,
        enabled,
        retry: 1,
      }
    }),
  })

  const monthLists = month.map((q) => (q.data as AsmrBrowseResult | undefined)?.shows ?? [])
  const merged = mergeSpotlightShows(monthLists, SPOTLIGHT_NEED)

  const settled = month.every((q) => q.isFetched)
  const needFallback = enabled && settled && merged.length < SPOTLIGHT_NEED
  const fallback = useQuery({
    queryKey: [qk.asmrBrowse, provider, '', 1, 'popular', 'sfw'],
    queryFn: () =>
      trpcClient.asmr.browse.query({
        provider: provider || undefined,
        page: 1,
        sort: 'popular',
        rating: 'sfw',
      }),
    staleTime: STALE_5_MIN,
    enabled: needFallback,
    retry: 1,
  })
  const fallbackShows = (fallback.data as AsmrBrowseResult | undefined)?.shows ?? []
  const works =
    merged.length >= SPOTLIGHT_NEED
      ? merged.slice(0, SPOTLIGHT_NEED)
      : mergeSpotlightShows([merged, fallbackShows], SPOTLIGHT_NEED)

  const isLoading =
    enabled && (month.some((q) => q.isLoading) || (needFallback && fallback.isLoading))
  const isError = enabled && settled && works.length === 0 && month.some((q) => q.isError)

  return { data: works, isLoading, isError }
}
