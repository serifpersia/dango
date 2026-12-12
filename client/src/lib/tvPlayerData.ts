import { profileStorage } from './profileStorage'
import { pickSubtitleIndex, subtitleKey } from './subtitles'
import type { ProviderOption } from '../types/providers'
import type { SubtitleTrack } from '../hooks/useTvSubtitles'

export interface TvAiringEpisode {
  episode_number: number
  season_number: number
  air_date?: string | null
  name?: string
  air_timestamp?: number | null
}

export interface TvDetails {
  id: number
  title: string
  overview: string
  vote_average?: number
  vote_count?: number
  year: string
  poster: string
  backdrop: string
  imdb_id?: string
  adult?: boolean
  status?: string
  genres?: { id: number; name: string }[]
  in_production?: boolean
  seasons?: { season_number: number; episode_count: number; name?: string }[]
  number_of_seasons?: number
  number_of_episodes?: number
  first_air_date?: string
  last_air_date?: string
  next_episode_to_air?: TvAiringEpisode | null
  last_episode_to_air?: TvAiringEpisode | null
  networks?: { name: string }[]
  created_by?: { name: string }[]
  episode_run_time?: number[]
}

export interface Episode {
  episode_number: number
  name: string
  vote_average?: number
  overview: string
  still_path: string
}

export interface StreamSource {
  url: string
  quality: string
  type: 'hls' | 'mp4' | 'iframe'
  width?: number
  height?: number
  bandwidth?: number
  frameRate?: number
}

export interface AudioTrack {
  language: string
  label: string
}

export interface TvStreamResponse {
  server?: string
  valid?: boolean
  error?: string
  sources?: StreamSource[]
  referer?: string
  audioTracks?: AudioTrack[]
  subtitles?: SubtitleTrack[]
  servers?: string[]
  embedUrl?: string
}

export interface TvProviderOption {
  id: string
  label: string
  tier: 'direct' | 'embed'
  servers?: string[]
}

interface TvDetailsResponse {
  id: number
  title?: string | null
  overview?: string | null
  vote_average?: number
  year: string
  poster: string
  backdrop: string
  imdb_id?: string | null
  adult?: boolean
  status?: string
  in_production?: boolean
  seasons?: TvDetails['seasons']
  number_of_seasons?: number
  number_of_episodes?: number
  first_air_date?: string
  last_air_date?: string
  next_episode_to_air?: TvAiringEpisode | null
  last_episode_to_air?: TvAiringEpisode | null
}

export function mapTvDetails(d: TvDetailsResponse): TvDetails {
  return {
    id: d.id,
    title: d.title || '',
    overview: d.overview || '',
    vote_average: d.vote_average,
    year: d.year,
    poster: d.poster,
    backdrop: d.backdrop,
    imdb_id: d.imdb_id || undefined,
    adult: d.adult,
    status: d.status,
    in_production: d.in_production,
    seasons: d.seasons,
    number_of_seasons: d.number_of_seasons,
    number_of_episodes: d.number_of_episodes,
    first_air_date: d.first_air_date,
    last_air_date: d.last_air_date,
    next_episode_to_air: d.next_episode_to_air,
    last_episode_to_air: d.last_episode_to_air,
  }
}

interface TvEpisodeResponse {
  episode_number: number
  name?: string | null
  vote_average?: number
  overview?: string | null
  still_path?: string | null
}

export function mapTvEpisodes(list: TvEpisodeResponse[] | undefined): Episode[] {
  return (list || []).map((ep) => ({
    episode_number: ep.episode_number,
    name: ep.name || '',
    vote_average: ep.vote_average,
    overview: ep.overview || '',
    still_path: ep.still_path || '',
  }))
}

interface TvSourcesData {
  valid?: boolean
  error?: string
  sources?: StreamSource[]
  referer?: string
  audioTracks?: AudioTrack[]
  subtitles?: SubtitleTrack[]
  servers?: string[]
  server?: string
  embedUrl?: string
}

export function normalizeTvStreamResponse(data: TvSourcesData): TvStreamResponse {
  return {
    valid: data.valid ?? false,
    error: data.error,
    sources: data.sources,
    referer: data.referer,
    audioTracks: data.audioTracks,
    subtitles: data.subtitles,
    servers: data.servers,
    server: data.server,
    embedUrl: data.embedUrl,
  }
}

export function toTvProviderOptions(options: ProviderOption[]): TvProviderOption[] {
  return options
    .filter((o) => (o.kind ?? 'tv') === 'tv')
    .map((o) => ({
      id: o.id,
      label: o.label,
      tier: o.tier === 'embed' ? ('embed' as const) : ('direct' as const),
      servers: o.servers,
    }))
}

export function pickDefaultTvAudio(tracks: AudioTrack[]): number {
  if (tracks.length === 0) return 0
  let lastKey: string | null = null
  try {
    lastKey = profileStorage.getItem('tvLastAudio')
  } catch {
    // ignore
  }
  if (lastKey) {
    const exact = tracks.findIndex((t) => subtitleKey(t) === lastKey)
    if (exact >= 0) return exact
    const sep = lastKey.indexOf('|||')
    const lastLang = sep >= 0 ? lastKey.slice(0, sep) : lastKey
    const lastLabel = sep >= 0 ? lastKey.slice(sep + 3) : lastKey
    const fuzzy = tracks.findIndex((t) => t.language === lastLang || t.label === lastLabel)
    if (fuzzy >= 0) return fuzzy
  }
  return pickSubtitleIndex(tracks, { lastKey: null, enabled: true })
}

export function pickDefaultTvQuality(streams: { quality?: string }[]): number {
  let lastQuality: string | null = null
  try {
    lastQuality = profileStorage.getItem('tvLastQuality')
  } catch {
    // ignore
  }
  if (!lastQuality || streams.length === 0) return 0
  const exact = streams.findIndex((s) => (s.quality || '') === lastQuality)
  if (exact >= 0) return exact
  const pickHeight = (q?: string): number => {
    const m = /(\d{3,4})/.exec(q || '')
    return m ? parseInt(m[1], 10) : 0
  }
  const wanted = pickHeight(lastQuality)
  if (!wanted) return 0
  let best = 0
  let bestDiff = Infinity
  streams.forEach((s, i) => {
    const h = pickHeight(s.quality)
    const diff = Math.abs(h - wanted)
    if (h > 0 && diff < bestDiff) {
      bestDiff = diff
      best = i
    }
  })
  return best
}
