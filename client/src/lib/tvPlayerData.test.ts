import { beforeEach, describe, expect, it, vi } from 'vitest'

const store = new Map<string, string>()
vi.mock('./profileStorage', () => ({
  profileStorage: {
    getItem: (key: string) => store.get(key) ?? null,
    setItem: (key: string, value: string) => {
      store.set(key, value)
    },
  },
}))

const {
  mapTvDetails,
  mapTvEpisodes,
  normalizeTvStreamResponse,
  toTvProviderOptions,
  pickDefaultTvAudio,
  pickDefaultTvQuality,
} = await import('./tvPlayerData')
import type { ProviderOption } from '../types/providers'

const baseDetails = {
  id: 42,
  title: 'Show',
  overview: 'About',
  year: '2024',
  poster: 'p.jpg',
  backdrop: 'b.jpg',
}

describe('mapTvDetails', () => {
  it('defaults missing title/overview to empty strings and imdb_id to undefined', () => {
    const mapped = mapTvDetails({ ...baseDetails, title: null, overview: null, imdb_id: null })
    expect(mapped.title).toBe('')
    expect(mapped.overview).toBe('')
    expect(mapped.imdb_id).toBeUndefined()
  })

  it('passes through seasons and airing data', () => {
    const mapped = mapTvDetails({
      ...baseDetails,
      seasons: [{ season_number: 1, episode_count: 8 }],
      next_episode_to_air: { episode_number: 3, season_number: 1, air_timestamp: 123 },
    })
    expect(mapped.seasons).toEqual([{ season_number: 1, episode_count: 8 }])
    expect(mapped.next_episode_to_air?.episode_number).toBe(3)
  })
})

describe('mapTvEpisodes', () => {
  it('defaults missing fields and handles undefined input', () => {
    expect(mapTvEpisodes(undefined)).toEqual([])
    expect(mapTvEpisodes([{ episode_number: 2 }])).toEqual([
      { episode_number: 2, name: '', vote_average: undefined, overview: '', still_path: '' },
    ])
  })
})

describe('normalizeTvStreamResponse', () => {
  it('defaults valid to false when absent', () => {
    expect(normalizeTvStreamResponse({}).valid).toBe(false)
    expect(normalizeTvStreamResponse({ valid: true }).valid).toBe(true)
  })

  it('passes through sources, subtitles and embedUrl', () => {
    const out = normalizeTvStreamResponse({
      sources: [{ url: 'u', quality: '720p', type: 'hls' }],
      subtitles: [{ language: 'en', label: 'English', url: 's.vtt' }],
      embedUrl: 'https://embed/x',
    })
    expect(out.sources).toHaveLength(1)
    expect(out.subtitles?.[0].language).toBe('en')
    expect(out.embedUrl).toBe('https://embed/x')
  })
})

describe('toTvProviderOptions', () => {
  const opt = (partial: Partial<ProviderOption>): ProviderOption =>
    ({
      id: 'p1',
      label: 'P1',
      version: '1',
      mature: false,
      loaded: true,
      remote: false,
      ...partial,
    }) as ProviderOption

  it('keeps only tv-kind providers and maps tiers', () => {
    const out = toTvProviderOptions([
      opt({ id: 'a', kind: 'anime' }),
      opt({ id: 'b', tier: 'embed', servers: ['S1'] }),
      opt({ id: 'c', kind: 'tv', tier: 'cookie' }),
      opt({ id: 'd' }),
    ])
    expect(out.map((p) => p.id)).toEqual(['b', 'c', 'd'])
    expect(out.map((p) => p.tier)).toEqual(['embed', 'direct', 'direct'])
    expect(out[0].servers).toEqual(['S1'])
  })
})

describe('pickDefaultTvAudio', () => {
  beforeEach(() => store.clear())

  const tracks = [
    { language: 'en', label: 'English' },
    { language: 'ja', label: 'Japanese' },
  ]

  it('returns 0 for an empty list', () => {
    expect(pickDefaultTvAudio([])).toBe(0)
  })

  it('picks the last used audio track by key', () => {
    store.set('tvLastAudio', 'ja|||Japanese')
    expect(pickDefaultTvAudio(tracks)).toBe(1)
  })

  it('falls back to English when nothing is stored', () => {
    expect(pickDefaultTvAudio(tracks)).toBe(0)
  })
})

describe('pickDefaultTvQuality', () => {
  beforeEach(() => store.clear())

  const streams = [{ quality: '360p' }, { quality: '720p' }, { quality: '1080p' }]

  it('returns 0 when nothing is stored', () => {
    expect(pickDefaultTvQuality(streams)).toBe(0)
  })

  it('picks the stored quality exactly', () => {
    store.set('tvLastQuality', '720p')
    expect(pickDefaultTvQuality(streams)).toBe(1)
  })

  it('picks the closest height when the stored quality is gone', () => {
    store.set('tvLastQuality', '900p')
    // 720p and 1080p are equidistant from 900p; the first minimum wins
    expect(pickDefaultTvQuality(streams)).toBe(1)
  })
})
