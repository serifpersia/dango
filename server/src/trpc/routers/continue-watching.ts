import { protectedProcedure, router } from '../index.js'
import type { DatabaseWrapper } from '../../db.js'
import { performWriteTransactionAsync } from '../../db/transaction.js'
import { WatchedEpisodesRepository } from '../../repositories/watched-episodes.repository.js'
import { NotificationsRepository } from '../../repositories/notifications.repository.js'
import { SettingsRepository } from '../../repositories/settings.repository.js'
import { getMigratedId } from '../../lib/migration.js'
import { adultNonListIds } from '../../utils/db-utils.js'
import { defineSchema, idsInput, optStr, reqObj, showIdInput } from '../validation.js'

const contentTypeInput = () =>
  defineSchema<
    { contentType?: 'anime' | 'tv' | 'asmr' } | undefined,
    { contentType?: 'anime' | 'tv' | 'asmr' }
  >((value) => {
    if (value === undefined || value === null) return {}
    const obj = reqObj(value)
    const ct = optStr(obj, 'contentType')
    if (ct === 'anime' || ct === 'tv' || ct === 'asmr') return { contentType: ct }
    return {}
  })

const getAdultNonListIds = async (
  db: DatabaseWrapper,
  contentType: 'anime' | 'tv' | 'asmr' = 'anime'
) => {
  if (contentType === 'tv') {
    return adultNonListIds(
      db,
      'tv_progress',
      'tv_library',
      'mediaId',
      'COALESCE(l.adult, p.adult) = 1'
    )
  }
  if (contentType === 'asmr') {
    return adultNonListIds(
      db,
      'asmr_progress',
      'asmr_library',
      'workId',
      'COALESCE(l.isAdult, p.isAdult) = 1'
    )
  }
  return adultNonListIds(
    db,
    'watched_episodes',
    'watchlist',
    'showId',
    '(SELECT isAdult FROM shows_meta WHERE id = p.showId) = 1'
  )
}

export const continueWatchingRouter = router({
  remove: protectedProcedure.input(showIdInput()).mutation(async ({ ctx, input }) => {
    const showId = await getMigratedId(ctx.db, input.showId)
    await performWriteTransactionAsync(ctx.db, async (tx) => {
      await WatchedEpisodesRepository.deleteByShow(tx, showId)
      await NotificationsRepository.deleteByShow(tx, showId)
    })
    return { success: true }
  }),

  removeMany: protectedProcedure.input(idsInput()).mutation(async ({ ctx, input }) => {
    const ids = await Promise.all(input.ids.map((id: string) => getMigratedId(ctx.db, id)))
    await performWriteTransactionAsync(ctx.db, async (tx) => {
      for (const id of ids) {
        await WatchedEpisodesRepository.deleteByShow(tx, id)
        await NotificationsRepository.deleteByShow(tx, id)
      }
    })

    return { success: true, removed: ids.length }
  }),

  adultCount: protectedProcedure.input(contentTypeInput()).query(async ({ ctx, input }) => {
    const contentType = input?.contentType ?? 'anime'
    const ids = await getAdultNonListIds(ctx.db, contentType)
    return { count: ids.length }
  }),

  purgeAdult: protectedProcedure.input(contentTypeInput()).mutation(async ({ ctx, input }) => {
    const contentType = input?.contentType ?? 'anime'
    const ids = await getAdultNonListIds(ctx.db, contentType)
    if (ids.length > 0) {
      await performWriteTransactionAsync(ctx.db, async (tx) => {
        if (contentType === 'tv') {
          for (const id of ids) tx.run('DELETE FROM tv_progress WHERE mediaId = ?', [id])
        } else if (contentType === 'asmr') {
          for (const id of ids) tx.run('DELETE FROM asmr_progress WHERE workId = ?', [id])
        } else {
          for (const id of ids) {
            await WatchedEpisodesRepository.deleteByShow(tx, id)
            await NotificationsRepository.deleteByShow(tx, id)
          }
        }
      })
    }
    return { success: true, removed: ids.length }
  }),

  thisWeek: protectedProcedure.query(async ({ ctx }) => {
    const ignoreRow = await SettingsRepository.getByKey(ctx.db, 'ignoreAdultContent')
    const ignoreAdult = ignoreRow ? ignoreRow.value !== 'false' : true
    const rows = await NotificationsRepository.getThisWeekDiscovered(ctx.db, ignoreAdult)

    return rows.map((row) => ({
      _id: row.id,
      id: row.id,
      name: row.name,
      thumbnail: row.thumbnail || '',
      nativeName: row.nativeName,
      englishName: row.englishName,
      type: row.type,
      episodeNumber: parseInt(row.episodeNumber) || row.episodeNumber,
    }))
  }),
})
