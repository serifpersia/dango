import { beforeEach, describe, expect, it, vi } from 'vitest'

const store = new Map<string, string>()
vi.mock('../lib/profileStorage', () => ({
  profileStorage: {
    getItem: (key: string) => store.get(key) ?? null,
    setItem: (key: string, value: string) => {
      store.set(key, value)
    },
  },
}))

const { pickDefaultTvSubtitle, persistTvSubtitlePick } = await import('./useTvSubtitles')
import type { SubtitleTrack } from './useTvSubtitles'

const subs: SubtitleTrack[] = [
  { language: 'es', label: 'Spanish', url: 'https://x/es.vtt' },
  { language: 'en', label: 'English', url: 'https://x/en.vtt' },
  { language: 'fr', label: 'French', url: 'https://x/fr.vtt' },
]

describe('pickDefaultTvSubtitle', () => {
  beforeEach(() => store.clear())

  it('returns -1 when subtitles are disabled', () => {
    store.set('tvSubtitlesEnabled', 'false')
    expect(pickDefaultTvSubtitle(subs)).toBe(-1)
  })

  it('picks the track matching the last used subtitle key', () => {
    store.set('tvLastSubtitle', 'fr|||French')
    expect(pickDefaultTvSubtitle(subs)).toBe(2)
  })

  it('falls back to the first English track', () => {
    expect(pickDefaultTvSubtitle(subs)).toBe(1)
  })

  it('returns -1 for an empty list', () => {
    expect(pickDefaultTvSubtitle([])).toBe(-1)
  })
})

describe('persistTvSubtitlePick', () => {
  beforeEach(() => store.clear())

  it('stores enabled, index and the chosen subtitle key', () => {
    persistTvSubtitlePick(2, subs)
    expect(store.get('tvSubtitlesEnabled')).toBe('true')
    expect(store.get('tvSelectedSubtitle')).toBe('2')
    expect(store.get('tvLastSubtitle')).toBe('fr|||French')
  })

  it('does nothing for a negative pick', () => {
    persistTvSubtitlePick(-1, subs)
    expect(store.size).toBe(0)
  })

  it('stores enabled and index without a key when the index is out of range', () => {
    persistTvSubtitlePick(9, subs)
    expect(store.get('tvSubtitlesEnabled')).toBe('true')
    expect(store.get('tvSelectedSubtitle')).toBe('9')
    expect(store.has('tvLastSubtitle')).toBe(false)
  })
})
