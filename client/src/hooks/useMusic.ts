import { useQuery } from '@tanstack/react-query'
import { trpcClient } from '../lib/trpc'
import { qk } from '../lib/queryKeys'

export interface MusicShow {
  _id?: string
  id?: string
  name: string
  thumbnail?: string
  englishName?: string
  nativeName?: string
  type?: string
  year?: number
  entity?: string
  animeSlug?: string
  themeSlug?: string
}

export interface MusicFilterOption {
  value: string
  label: string
}

export interface MusicFilters {
  provider?: string
  entities: MusicFilterOption[]
  firstLetterOptions: string[]
  seasonOptions: MusicFilterOption[]
  yearOptions: number[]
  formatOptions: MusicFilterOption[]
  themeTypeOptions: MusicFilterOption[]
  sortOptions: Record<string, MusicFilterOption[]>
  filters: Record<string, string[]>
  supportsShuffle?: boolean
  supportsCurrentSeason?: boolean
}

export interface MusicBrowseResult {
  shows: MusicShow[]
  hasNext: boolean
  provider?: string
}

export interface MusicEpisodeDetail {
  number: string
  title?: string
  songTitle?: string
  songNativeTitle?: string
  animeTitle?: string
  animeEnglishTitle?: string
  animeNativeTitle?: string
  artists?: string[]
  slug?: string
  type?: string
  sequence?: number
  episodes?: string
  nsfw?: boolean
  resolution?: number
  source?: string
  nc?: boolean
  lyrics?: boolean
}

export interface MusicEpisodes {
  showId: string
  episodes: string[]
  availableEpisodesDetail: MusicEpisodeDetail[]
  description: string
  provider?: string
}

export interface MusicSourceLink {
  resolutionStr: string
  link: string
  hls: boolean
}

export interface MusicSource {
  sourceName?: string
  links: MusicSourceLink[]
  type?: string
  actualEpisodeNumber?: string
}

export interface MusicStreams {
  showId: string
  episode: string
  sources: MusicSource[]
  provider?: string
}

export interface MusicBrowseParams {
  q?: string
  page?: number
  entity?: string
  firstLetter?: string
  season?: string
  year?: number
  format?: string
  type?: string
  sort?: string
  shuffle?: boolean
  currentSeason?: boolean
  yearFrom?: number
  yearTo?: number
  nonce?: number
  provider?: string
}

const STALE_5_MIN = 5 * 60 * 1000

export const useMusicFilters = (provider = '') => {
  const query = useQuery({
    queryKey: [qk.musicFilters, provider],
    queryFn: () =>
      trpcClient.music.filters.query({ provider: provider || undefined }) as Promise<MusicFilters>,
    staleTime: STALE_5_MIN,
  })
  return { ...query, data: query.data as MusicFilters | undefined }
}

export const useMusicBrowse = (params: MusicBrowseParams) => {
  const query = useQuery({
    queryKey: [qk.musicBrowse, params],
    queryFn: () =>
      trpcClient.music.browse.query({
        q: params.q || undefined,
        page: params.page || 1,
        entity: params.entity || undefined,
        firstLetter: params.firstLetter || undefined,
        season: params.season || undefined,
        year: params.year,
        format: params.format || undefined,
        type: params.type || undefined,
        sort: params.sort || undefined,
        shuffle: params.shuffle || undefined,
        currentSeason: params.currentSeason || undefined,
        yearFrom: params.yearFrom,
        yearTo: params.yearTo,
        provider: params.provider || undefined,
      }) as Promise<MusicBrowseResult>,
    staleTime: params.shuffle ? 0 : STALE_5_MIN,
  })
  return { ...query, data: query.data as MusicBrowseResult | undefined }
}

export const useMusicEpisodes = (showId: string | null, provider = '') => {
  const query = useQuery({
    queryKey: [qk.musicEpisodes, showId, provider],
    queryFn: () =>
      trpcClient.music.episodes.query({
        showId: showId as string,
        provider: provider || undefined,
      }) as Promise<MusicEpisodes>,
    enabled: !!showId,
    staleTime: STALE_5_MIN,
  })
  return { ...query, data: query.data as MusicEpisodes | undefined }
}

export const useMusicStreams = (showId: string | null, episode: string | null, provider = '') => {
  const query = useQuery({
    queryKey: [qk.musicStreams, showId, episode, provider],
    queryFn: () =>
      trpcClient.music.streams.query({
        showId: showId as string,
        episode: episode as string,
        provider: provider || undefined,
      }) as Promise<MusicStreams>,
    enabled: !!showId && !!episode,
    staleTime: STALE_5_MIN,
  })
  return { ...query, data: query.data as MusicStreams | undefined }
}
