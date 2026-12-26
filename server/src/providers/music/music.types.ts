import type { Show, VideoSource } from '../provider.interface.js'

export interface MusicFilterOption {
  value: string
  label: string
}

export interface MusicFilters {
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

export interface MusicBrowseOptions {
  entity?: string
  query?: string
  page?: number
  first?: number
  firstLetter?: string
  season?: string
  year?: number | string
  format?: string
  type?: string
  sort?: string
  shuffle?: boolean
  currentSeason?: boolean
  yearFrom?: number | string
  yearTo?: number | string
}

export interface MusicBrowseResult {
  shows: Show[]
  hasNext: boolean
}

export interface MusicEpisodes {
  episodes: string[]
  description?: string
  availableEpisodesDetail?: {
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
  }[]
}

export interface MusicApi {
  name: string
  browse(options: MusicBrowseOptions): Promise<MusicBrowseResult>
  getFilters?: () => Promise<MusicFilters> | MusicFilters
  getEpisodes(showId: string): Promise<MusicEpisodes | null>
  getStreamUrls(showId: string, episode: string): Promise<VideoSource[] | null>
}

export function isMusicApi(mod: unknown): mod is MusicApi {
  if (!mod || typeof mod !== 'object') return false
  const m = mod as Record<string, unknown>
  return (
    typeof m.browse === 'function' &&
    typeof m.getEpisodes === 'function' &&
    typeof m.getStreamUrls === 'function'
  )
}
