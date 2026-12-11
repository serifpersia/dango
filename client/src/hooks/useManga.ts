import { useInfiniteQuery, useQuery } from '@tanstack/react-query'
import { trpcClient, useTRPC } from '../lib/trpc'
import type { RouterOutputs } from '../lib/trpc'
import { qk } from '../lib/queryKeys'
import { profileStorage } from '../lib/profileStorage'

export type MangaProviderName = string

export interface MangaCard {
  id: string
  provider: MangaProviderName
  title: string
  altTitle?: string
  cover: string
  status?: string
  year?: number | null
  type?: string
  genres?: string[]
  contentRating?: string
  latestChapter?: string
}

export interface MangaChapter {
  id: string
  provider: MangaProviderName
  mangaId: string
  number: string
  title?: string
  volume?: string
  language?: string
  pages?: number
  group?: string
  externalUrl?: string
  publishedAt?: string
}

export interface MangaDetail extends MangaCard {
  description?: string
  author?: string
  artist?: string
  chapters: MangaChapter[]
}

export interface MangaBrowseResult {
  items: MangaCard[]
  hasNext: boolean
  total?: number
}

const STALE_5_MIN = 5 * 60 * 1000

export interface ProviderImageRule {
  referer?: string
  ua?: boolean
}

const imageRules = new Map<string, ProviderImageRule>()

export function registerProviderImages(
  options: { id: string; image?: ProviderImageRule }[]
): void {
  imageRules.clear()
  for (const o of options) if (o.image) imageRules.set(o.id, o.image)
}

const MANGA_COVER_UA = 'Dango/3.0 (+https://github.com/serifpersia/dango)'

export const mangaPageSrc = (provider: MangaProviderName, url: string) => {
  const referer = imageRules.get(provider)?.referer
  return referer
    ? `/api/proxy?url=${encodeURIComponent(url)}&referer=${encodeURIComponent(referer)}`
    : url
}

export const mangaCoverSrc = (provider: MangaProviderName, url: string) => {
  if (!url) return url
  const rule = imageRules.get(provider)
  if (rule?.ua) {
    return `/api/image-proxy?url=${encodeURIComponent(url)}&ua=${encodeURIComponent(MANGA_COVER_UA)}`
  }
  if (rule?.referer) return mangaPageSrc(provider, url)
  return url
}

export interface MangaBrowseParams {
  provider: MangaProviderName
  query: string
  page: number
  sort: string
  status: string
  type: string
  rating: string
  mature: boolean
}

export const useMangaBrowse = (params: MangaBrowseParams, enabled: boolean = true) => {
  const { provider, query, page, sort, status, type, rating, mature } = params
  return useQuery<MangaBrowseResult>({
    queryKey: [qk.mangaBrowse, provider, query, page, sort, status, type, rating, mature],
    queryFn: () => {
      return trpcClient.manga.search.query({
        provider,
        q: query.trim() || undefined,
        page,
        sort: sort || undefined,
        status: status || undefined,
        type: type || undefined,
        rating: rating || undefined,
        mature: mature ? '1' : undefined,
      }) as Promise<MangaBrowseResult>
    },
    staleTime: STALE_5_MIN,
    enabled,
  })
}

export const useInfiniteMangaBrowse = (
  params: Omit<MangaBrowseParams, 'page'>,
  size: number = 14
) => {
  const { provider, query, sort, status, type, rating, mature } = params
  return useInfiniteQuery<MangaBrowseResult>({
    queryKey: [qk.mangaBrowseInfinite, provider, query, sort, status, type, rating, mature, size],
    queryFn: ({ pageParam = 1 }) => {
      return trpcClient.manga.search.query({
        provider,
        q: query.trim() || undefined,
        page: pageParam as number,
        limit: size,
        sort: sort || undefined,
        status: status || undefined,
        type: type || undefined,
        rating: rating || undefined,
        mature: mature ? '1' : undefined,
      }) as Promise<MangaBrowseResult>
    },
    initialPageParam: 1,
    getNextPageParam: (lastPage, allPages) => (lastPage.hasNext ? allPages.length + 1 : undefined),
    staleTime: STALE_5_MIN,
    enabled: true,
  })
}

export const useMangaDetail = (
  provider: MangaProviderName | null,
  id: string | null,
  rating = 'safe',
  mature = false
) => {
  return useQuery({
    queryKey: [qk.mangaDetail, provider, id, rating, mature],
    queryFn: () => {
      return trpcClient.manga.info.query({
        provider: provider || '',
        id: id || '',
        rating,
        mature: mature ? '1' : undefined,
      }) as Promise<MangaDetail>
    },
    enabled: !!provider && !!id,
    staleTime: STALE_5_MIN,
  })
}

export const useMangaPages = (
  provider: MangaProviderName | null,
  chapterId: string | null,
  enabled: boolean
) => {
  return useQuery({
    queryKey: [qk.mangaPages, provider, chapterId],
    queryFn: () =>
      trpcClient.manga.pages.query({
        provider: provider || '',
        id: chapterId || '',
      }) as Promise<{ pages: string[] }>,
    enabled: enabled && !!provider && !!chapterId,
    staleTime: 30 * 60 * 1000,
  })
}

export interface MangaTrendingItem {
  id: string
  provider: string
  title: string
  description: string
  tags: string[]
  year: number | null
  status: string | null
  cover: string
}

export const getMangaPreferredProvider = (): string =>
  profileStorage.getItem('mangaPreferredProvider') ?? ''

export interface MangaFilterOption {
  value: string
  label: string
}

export interface MangaFilters {
  sortOptions: MangaFilterOption[]
  statusOptions: MangaFilterOption[]
  typeOptions?: MangaFilterOption[]
  ratingOptions?: MangaFilterOption[]
  safeRatingOptions?: MangaFilterOption[]
}

export const useMangaFilters = (provider = '') => {
  const trpc = useTRPC()
  const q = useQuery({
    ...trpc.manga.filters.queryOptions({ provider: provider || undefined }),
    staleTime: STALE_5_MIN,
  })
  return { ...q, data: q.data as (MangaFilters & { provider?: string }) | undefined }
}

export const useMangaTrending = (provider = '') => {
  const trpc = useTRPC()
  const query = useQuery({
    ...trpc.manga.trending.queryOptions({ provider: provider || undefined }),
    staleTime: 10 * 60 * 1000,
    retry: 1,
  })
  return { ...query, data: query.data as RouterOutputs['manga']['trending'] | undefined }
}
