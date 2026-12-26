import { protectedProcedure, router } from '../index.js'
import { defineSchema, optStr, reqObj, reqStr } from '../validation.js'
import { authRequiredError } from '../errors.js'
import { cached } from '../cache.js'
import logger from '../../logger.js'
import type { MusicApi, MusicFilters } from '../../providers/music/music.types.js'
import type { TrpcContext } from '../context.js'

export type MusicBrowseInput = {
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
  provider?: string
}

const musicBrowseInput = () =>
  defineSchema<MusicBrowseInput, MusicBrowseInput>((value) => {
    if (value === undefined || value === null) return {}
    const obj = reqObj(value)
    const out: MusicBrowseInput = {}
    const q = optStr(obj, 'q')
    if (q !== undefined) out.q = q
    if (obj.page !== undefined) out.page = Math.max(1, parseInt(String(obj.page), 10) || 1)
    const entity = optStr(obj, 'entity')
    if (entity !== undefined) out.entity = entity
    const firstLetter = optStr(obj, 'firstLetter')
    if (firstLetter !== undefined) out.firstLetter = firstLetter
    const season = optStr(obj, 'season')
    if (season !== undefined) out.season = season
    const format = optStr(obj, 'format')
    if (format !== undefined) out.format = format
    const type = optStr(obj, 'type')
    if (type !== undefined) out.type = type
    const sort = optStr(obj, 'sort')
    if (sort !== undefined) out.sort = sort
    const provider = optStr(obj, 'provider')
    if (provider !== undefined) out.provider = provider
    for (const key of ['year', 'yearFrom', 'yearTo'] as const) {
      const raw = obj[key]
      if (raw === undefined || raw === null || raw === '') continue
      const num = Number(raw)
      if (Number.isFinite(num)) out[key] = num
    }
    if (typeof obj.shuffle === 'boolean') out.shuffle = obj.shuffle
    if (typeof obj.currentSeason === 'boolean') out.currentSeason = obj.currentSeason
    return out
  })

export type MusicShowInput = { showId: string; provider?: string }

const musicShowInput = () =>
  defineSchema<MusicShowInput, MusicShowInput>((value) => {
    const obj = reqObj(value)
    const out: MusicShowInput = { showId: reqStr(obj, 'showId') }
    const provider = optStr(obj, 'provider')
    if (provider !== undefined) out.provider = provider
    return out
  })

export type MusicStreamsInput = { showId: string; episode: string; provider?: string }

const musicStreamsInput = () =>
  defineSchema<MusicStreamsInput, MusicStreamsInput>((value) => {
    const obj = reqObj(value)
    const out: MusicStreamsInput = {
      showId: reqStr(obj, 'showId'),
      episode: reqStr(obj, 'episode'),
    }
    const provider = optStr(obj, 'provider')
    if (provider !== undefined) out.provider = provider
    return out
  })

function pick(ctx: TrpcContext, name: string): MusicApi | undefined {
  return ctx.getMusicProvider(name.toLowerCase())
}

function musicNames(ctx: TrpcContext): string[] {
  const ids = ctx
    .getCatalog()
    .filter((c) => c.kind === 'music' && c.loaded)
    .map((c) => c.id)
  const preferred = ['animethemes']
  const ordered = [
    ...preferred.filter((id) => ids.includes(id)),
    ...ids.filter((id) => !preferred.includes(id)),
  ]
  return ordered.length > 0 ? ordered : preferred
}

async function runBrowse(
  ctx: TrpcContext,
  provider: string,
  input: MusicBrowseInput
): Promise<{ shows: unknown[]; hasNext: boolean; provider: string }> {
  const names = provider ? [provider] : musicNames(ctx)
  for (const name of names) {
    const api = pick(ctx, name)
    if (!api) continue
    try {
      const result = await api.browse({
        entity: input.entity,
        query: input.q,
        page: input.page,
        firstLetter: input.firstLetter,
        season: input.season,
        year: input.year,
        format: input.format,
        type: input.type,
        sort: input.sort,
        shuffle: input.shuffle,
        currentSeason: input.currentSeason,
        yearFrom: input.yearFrom,
        yearTo: input.yearTo,
      })
      const shows = Array.isArray(result?.shows) ? result.shows : []
      if (shows.length > 0 || provider) return { shows, hasNext: !!result?.hasNext, provider: name }
    } catch (err) {
      if ((err as Error).message === 'AUTH_REQUIRED') {
        if (provider) throw err
        continue
      }
      logger.error({ err, provider: name }, '[Music] browse failed')
      if (provider) return { shows: [], hasNext: false, provider: name }
    }
  }
  return { shows: [], hasNext: false, provider: provider || names[0] || '' }
}

const DEFAULT_FILTERS: MusicFilters = {
  entities: [
    { value: 'anime', label: 'Anime' },
    { value: 'theme', label: 'Theme' },
    { value: 'artist', label: 'Artist' },
    { value: 'series', label: 'Series' },
    { value: 'studio', label: 'Studio' },
  ],
  firstLetterOptions: [],
  seasonOptions: [],
  yearOptions: [],
  formatOptions: [],
  themeTypeOptions: [],
  sortOptions: {},
  filters: {},
}

export const musicRouter = router({
  browse: protectedProcedure.input(musicBrowseInput()).query(async ({ ctx, input }) => {
    const provider = String(input.provider || '').toLowerCase()
    const key = JSON.stringify({ ...input, provider })
    return cached(
      ctx,
      `route-music-browse-${key}${input.shuffle ? `-${Date.now()}` : ''}`,
      input.shuffle ? undefined : 300,
      async () => {
        try {
          return await runBrowse(ctx, provider, input)
        } catch (err) {
          if ((err as Error).message === 'AUTH_REQUIRED')
            throw authRequiredError(provider || 'animethemes')
          logger.error({ err }, '[Music] browse failed')
          return { shows: [], hasNext: false, provider: provider || '' }
        }
      }
    )
  }),

  filters: protectedProcedure
    .input(
      defineSchema<{ provider?: string }, { provider?: string }>((value) => {
        if (value === undefined || value === null) return {}
        const obj = reqObj(value)
        const provider = optStr(obj, 'provider')
        return provider !== undefined ? { provider } : {}
      })
    )
    .query(async ({ ctx, input }) => {
      const provider = String(input.provider || '').toLowerCase()
      const names = provider ? [provider] : musicNames(ctx)
      for (const name of names) {
        const api = pick(ctx, name)
        if (!api?.getFilters) continue
        try {
          const filters = await api.getFilters()
          if (filters) return { ...DEFAULT_FILTERS, ...filters, provider: name }
        } catch (err) {
          logger.error({ err, provider: name }, '[Music] filters failed')
        }
      }
      return { ...DEFAULT_FILTERS, provider: provider || names[0] || '' }
    }),

  episodes: protectedProcedure.input(musicShowInput()).query(async ({ ctx, input }) => {
    const provider = String(input.provider || '').toLowerCase()
    return cached(ctx, `route-music-episodes-${provider}-${input.showId}`, 1800, async () => {
      const names = provider ? [provider] : musicNames(ctx)
      for (const name of names) {
        const api = pick(ctx, name)
        if (!api) continue
        try {
          const result = await api.getEpisodes(input.showId)
          if (!result && !provider) continue
          const episodes = Array.isArray(result?.episodes) ? result.episodes : []
          return {
            showId: input.showId,
            episodes,
            availableEpisodesDetail:
              result?.availableEpisodesDetail ??
              episodes.map((number) => ({ number, title: undefined })),
            description: result?.description || '',
            provider: name,
          }
        } catch (err) {
          if ((err as Error).message === 'AUTH_REQUIRED') {
            if (provider) throw err
            continue
          }
          logger.error({ err, provider: name }, '[Music] episodes failed')
          if (provider) throw err
        }
      }
      return {
        showId: input.showId,
        episodes: [],
        availableEpisodesDetail: [],
        description: '',
        provider: provider || '',
      }
    })
  }),

  streams: protectedProcedure.input(musicStreamsInput()).query(async ({ ctx, input }) => {
    const provider = String(input.provider || '').toLowerCase()
    return cached(
      ctx,
      `route-music-streams-${provider}-${input.showId}-${input.episode}`,
      1800,
      async () => {
        const names = provider ? [provider] : musicNames(ctx)
        for (const name of names) {
          const api = pick(ctx, name)
          if (!api) continue
          try {
            const sources = (await api.getStreamUrls(input.showId, input.episode)) ?? []
            if (!sources.length && !provider) continue
            return { showId: input.showId, episode: input.episode, sources, provider: name }
          } catch (err) {
            if ((err as Error).message === 'AUTH_REQUIRED') {
              if (provider) throw err
              continue
            }
            logger.error({ err, provider: name }, '[Music] streams failed')
            if (provider) throw err
          }
        }
        return {
          showId: input.showId,
          episode: input.episode,
          sources: [],
          provider: provider || '',
        }
      }
    )
  }),
})
