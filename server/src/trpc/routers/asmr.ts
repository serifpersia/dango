import { protectedProcedure, router } from '../index.js'
import { defineSchema, optStr, reqObj, reqStr } from '../validation.js'
import { authRequiredError } from '../errors.js'
import { cached } from '../cache.js'
import logger from '../../logger.js'
import type { JasmrApi } from '../../providers/asmr/asmr.types.js'
import type { TrpcContext } from '../context.js'

export type AsmrBrowseInput = {
  q?: string
  page?: number
  sort?: string
  rating?: string
  provider?: string
}

const asmrBrowseInput = () =>
  defineSchema<AsmrBrowseInput, AsmrBrowseInput>((value) => {
    if (value === undefined || value === null) return {}
    const obj = reqObj(value)
    const out: AsmrBrowseInput = {}
    const q = optStr(obj, 'q')
    if (q !== undefined) out.q = q
    if (obj.page !== undefined) out.page = parseInt(String(obj.page), 10) || 1
    const sort = optStr(obj, 'sort')
    if (sort !== undefined) out.sort = sort
    const rating = optStr(obj, 'rating')
    if (rating !== undefined) out.rating = rating
    const provider = optStr(obj, 'provider')
    if (provider !== undefined) out.provider = provider
    return out
  })

export type AsmrWorkInput = { rj: string; provider?: string }

const asmrWorkInput = () =>
  defineSchema<AsmrWorkInput, AsmrWorkInput>((value) => {
    const obj = reqObj(value)
    const out: AsmrWorkInput = { rj: reqStr(obj, 'rj') }
    const provider = optStr(obj, 'provider')
    if (provider !== undefined) out.provider = provider
    return out
  })

function pick(ctx: TrpcContext, name: string): JasmrApi | undefined {
  return ctx.getAsmrProvider(name.toLowerCase())
}

function asmrNames(ctx: TrpcContext): string[] {
  const ids = ctx
    .getCatalog()
    .filter((c) => c.kind === 'asmr' && c.loaded)
    .map((c) => c.id)
  const preferred = ['jasmrnet', 'jasmr']
  const ordered = [
    ...preferred.filter((id) => ids.includes(id)),
    ...ids.filter((id) => !preferred.includes(id)),
  ]
  return ordered.length > 0 ? ordered : preferred
}

async function runBrowse(
  ctx: TrpcContext,
  provider: string,
  input: { q: string; page: number; sort: string; rating: string }
) {
  const names = provider ? [provider] : asmrNames(ctx)
  for (const name of names) {
    const api = pick(ctx, name)
    if (!api) continue
    try {
      const result = await api.browse({
        query: input.q,
        page: input.page,
        sort: input.sort,
        rating: input.rating,
      })
      const shows = Array.isArray(result?.shows) ? result.shows : []
      if (shows.length > 0 || provider) return { shows, hasNext: !!result?.hasNext, provider: name }
    } catch (err) {
      if ((err as Error).message === 'AUTH_REQUIRED') {
        if (provider) throw err
        continue
      }
      logger.error({ err, provider: name }, '[Asmr] browse failed')
      if (provider) return { shows: [], hasNext: false, provider: name }
    }
  }
  return { shows: [], hasNext: false, provider: provider || names[0] || '' }
}

export const asmrRouter = router({
  browse: protectedProcedure.input(asmrBrowseInput()).query(async ({ ctx, input }) => {
    const q = input.q || ''
    const page = input.page || 1
    const sort = input.sort || ''
    const rating = input.rating || ''
    const provider = String(input.provider || '').toLowerCase()
    return cached(
      ctx,
      `route-asmr-browse-${provider}-${q}-${page}-${sort}-${rating}-${sort === 'random' ? Date.now() : ''}`,
      300,
      async () => {
        try {
          return await runBrowse(ctx, provider, { q, page, sort, rating })
        } catch (err) {
          if ((err as Error).message === 'AUTH_REQUIRED')
            throw authRequiredError(provider || 'jasmrnet')
          logger.error({ err }, '[Asmr] browse failed')
          return { shows: [], hasNext: false, provider: provider || '' }
        }
      }
    )
  }),

  work: protectedProcedure.input(asmrWorkInput()).query(async ({ ctx, input }) => {
    const rj = input.rj
    const provider = String(input.provider || '').toLowerCase()
    return cached(ctx, `route-asmr-work-${provider}-${rj}`, 1800, async () => {
      try {
        const names = provider ? [provider] : asmrNames(ctx)
        for (const name of names) {
          const api = pick(ctx, name)
          if (!api) continue
          try {
            const rjCode = String(rj).trim().toUpperCase()
            const episodes = await api.getEpisodes(rjCode)
            if (!episodes && !provider) continue
            const [streams, images, chapters] = await Promise.all([
              api.getStreamUrls(rjCode, '1'),
              api.getImages(rjCode),
              api.getChapters(rjCode),
            ])
            return {
              rjCode,
              description: episodes?.description || '',
              tracks: streams?.[0]?.links || [],
              images,
              chapters,
              provider: name,
            }
          } catch (err) {
            if ((err as Error).message === 'AUTH_REQUIRED') {
              if (provider) throw err
              continue
            }
            if (provider) throw err
          }
        }
        return {
          rjCode: rj,
          description: '',
          tracks: [],
          images: [],
          chapters: [],
          provider: provider || '',
        }
      } catch (err) {
        if ((err as Error).message === 'AUTH_REQUIRED')
          throw authRequiredError(provider || 'jasmrnet')
        logger.error({ err, rj }, '[Asmr] work fetch failed')
        return {
          rjCode: rj,
          description: '',
          tracks: [],
          images: [],
          chapters: [],
          provider: provider || '',
        }
      }
    })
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
      const names = provider ? [provider] : asmrNames(ctx)
      for (const name of names) {
        const api = pick(ctx, name)
        if (!api?.getFilters) continue
        try {
          const filters = await api.getFilters()
          if (filters) return { ...filters, provider: name }
        } catch (err) {
          logger.error({ err, provider: name }, '[Asmr] filters failed')
        }
      }
      return {
        provider: provider || names[0] || '',
        sortGroups: [{ label: 'Sort', options: [{ value: 'latest', label: 'Latest' }] }],
        ratingOptions: [{ value: '', label: 'All' }],
        safeRatingOptions: [{ value: 'sfw', label: 'SFW' }],
        ratingLabel: 'Type',
      }
    }),
})
