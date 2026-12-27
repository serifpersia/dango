import { protectedProcedure, router } from '../index.js'
import {
  getWatchInsights,
  getGenreCards,
  getDayActivity,
  getCleanupCandidates,
} from '../../lib/insights.js'
import { getCachedRecommendations } from '../../lib/recommendations.service.js'
import { getWatchRecap, recapPeriodId, RECAP_SEASONS, type RecapSeason } from '../../lib/recaps.js'
import { SettingsRepository } from '../../repositories/settings.repository.js'
import { badRequest } from '../errors.js'
import { defineSchema, reqObj, reqStr } from '../validation.js'

type RecommendationsInput = { refresh?: boolean } | undefined

const recommendationsInput = () =>
  defineSchema<RecommendationsInput, RecommendationsInput>((value) => {
    if (value === undefined || value === null) return undefined
    const obj = reqObj(value)
    if (obj.refresh !== undefined && typeof obj.refresh !== 'boolean') {
      throw badRequest('refresh must be a boolean')
    }
    return { refresh: obj.refresh as boolean | undefined }
  })

const dayInput = () =>
  defineSchema<{ day: string }, { day: string }>((value) => {
    const obj = reqObj(value)
    return { day: reqStr(obj, 'day') }
  })

type RecapInput = { year: number; season?: RecapSeason | null }

const recapInput = () =>
  defineSchema<RecapInput, { year: number; season: RecapSeason | null }>((value) => {
    const obj = reqObj(value)
    const year = obj.year
    if (typeof year !== 'number' || !Number.isInteger(year) || year < 1970 || year > 2100) {
      throw badRequest('year must be a valid recap year')
    }
    const rawSeason = obj.season
    let season: RecapSeason | null = null
    if (rawSeason !== undefined && rawSeason !== null) {
      if (typeof rawSeason !== 'string' || !RECAP_SEASONS.includes(rawSeason as RecapSeason)) {
        throw badRequest('season must be winter, spring, summer, or fall')
      }
      season = rawSeason as RecapSeason
    }
    return { year, season }
  })

export const insightsRouter = router({
  summary: protectedProcedure.query(async ({ ctx }) => {
    return getWatchInsights(ctx.db)
  }),

  dayEpisodes: protectedProcedure.input(dayInput()).query(async ({ ctx, input }) => {
    return getDayActivity(ctx.db, input.day)
  }),

  genreCards: protectedProcedure.query(async ({ ctx }) => {
    return getGenreCards(ctx.db)
  }),

  recommendations: protectedProcedure
    .input(recommendationsInput())
    .query(async ({ ctx, input }) => {
      return { candidates: await getCachedRecommendations(ctx.db, input?.refresh) }
    }),

  cleanup: protectedProcedure.query(async ({ ctx }) => {
    return { items: await getCleanupCandidates(ctx.db) }
  }),

  recap: protectedProcedure.input(recapInput()).query(async ({ ctx, input }) => {
    return getWatchRecap(ctx.db, input.year, input.season)
  }),

  dismissRecap: protectedProcedure.input(recapInput()).mutation(async ({ ctx, input }) => {
    const id = recapPeriodId(input.year, input.season)
    await SettingsRepository.upsert(ctx.db, `recapDismissed:${id}`, new Date().toISOString())
    return { success: true, id }
  }),
})
