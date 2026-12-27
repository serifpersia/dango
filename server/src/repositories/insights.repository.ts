import { sql } from 'drizzle-orm'
import { DatabaseWrapper } from '../db.js'
import { getDrizzle } from '../db/drizzle.js'

export const InsightsRepository = {
  getCoreStats: async (db: DatabaseWrapper) =>
    (
      await getDrizzle(db).all<unknown>(sql`
      SELECT
        (SELECT SUM(
          CASE WHEN we.currentTime > 0 THEN we.currentTime
               WHEN we.currentTime = 0 AND we.duration = 0 THEN
                 COALESCE(sm.episodeDuration * 60,
                   CASE UPPER(COALESCE(sm.type, ''))
                     WHEN 'MOVIE' THEN 6000
                     WHEN 'TV_SHORT' THEN 720
                     WHEN 'MUSIC' THEN 300
                     ELSE 1440 END)
               ELSE 0 END)
         FROM watched_episodes we
         LEFT JOIN shows_meta sm ON sm.id = we.showId) as totalSeconds,
        (SELECT COUNT(*) FROM watched_episodes) as totalEpisodes,
        (SELECT COUNT(DISTINCT showId) FROM watched_episodes) as totalAnime,
        (SELECT COUNT(*) FROM watchlist WHERE status = 'Completed') as completedCount,
        (SELECT COUNT(*) FROM watchlist) as totalWatchlist`)
    )[0],

  getActivityGrid: (db: DatabaseWrapper) =>
    getDrizzle(db).all<unknown>(sql`
      SELECT date(watchedAt) as day, COUNT(*) as count FROM watched_episodes WHERE NOT (currentTime = 0 AND duration = 0) GROUP BY day`),

  getHourlyDist: (db: DatabaseWrapper) =>
    getDrizzle(db).all<unknown>(sql`
      SELECT strftime('%H', watchedAt) as hour, COUNT(*) as count FROM watched_episodes WHERE NOT (currentTime = 0 AND duration = 0) GROUP BY hour`),

  getSeasonality: (db: DatabaseWrapper) =>
    getDrizzle(db).all<unknown>(sql`
      SELECT strftime('%m', we.watchedAt) as month, SUM(
        CASE WHEN we.currentTime > 0 THEN we.currentTime
             WHEN we.currentTime = 0 AND we.duration = 0 THEN
               COALESCE(sm.episodeDuration * 60,
                 CASE UPPER(COALESCE(sm.type, ''))
                   WHEN 'MOVIE' THEN 6000
                   WHEN 'TV_SHORT' THEN 720
                   WHEN 'MUSIC' THEN 300
                   ELSE 1440 END)
             ELSE 0 END) as seconds
       FROM watched_episodes we
       LEFT JOIN shows_meta sm ON sm.id = we.showId
       WHERE we.watchedAt IS NOT NULL
       GROUP BY month`),

  getAllWatches: (db: DatabaseWrapper) =>
    getDrizzle(db).all<unknown>(sql`
      SELECT we.watchedAt, we.currentTime,
        CASE WHEN we.currentTime > 0 THEN we.currentTime
             WHEN we.currentTime = 0 AND we.duration = 0 THEN
               COALESCE(sm.episodeDuration * 60,
                 CASE UPPER(COALESCE(sm.type, ''))
                   WHEN 'MOVIE' THEN 6000
                   WHEN 'TV_SHORT' THEN 720
                   WHEN 'MUSIC' THEN 300
                   ELSE 1440 END)
             ELSE 0 END as effectiveSeconds
       FROM watched_episodes we
       LEFT JOIN shows_meta sm ON sm.id = we.showId
       WHERE we.watchedAt IS NOT NULL
       ORDER BY we.watchedAt ASC`),

  getWatchedShowsMeta: (db: DatabaseWrapper) =>
    getDrizzle(db).all<unknown>(sql`
      SELECT DISTINCT sm.id, sm.genres, sm.popularityScore
      FROM shows_meta sm
      JOIN watched_episodes we ON sm.id = we.showId`),

  getDroppedShows: (db: DatabaseWrapper) =>
    getDrizzle(db).all<unknown>(sql`
      SELECT w.id, w.name, MAX(we.watchedAt) as lastActivity
        FROM watchlist w
        JOIN watched_episodes we ON w.id = we.showId
        WHERE w.status = 'Watching' AND NOT (we.currentTime = 0 AND we.duration = 0)
        GROUP BY w.id
        HAVING lastActivity < date('now', '-90 days')`),

  getCompletionVelocities: (db: DatabaseWrapper) =>
    getDrizzle(db).all<unknown>(sql`
      SELECT
        (julianday(MAX(we.watchedAt)) - julianday(MIN(we.watchedAt))) as daysToFinish
        FROM watchlist w
        JOIN watched_episodes we ON w.id = we.showId
        WHERE w.status = 'Completed'
        GROUP BY w.id
        HAVING SUM(we.currentTime) > 0`),

  getWatchedEpisodesWithMeta: (db: DatabaseWrapper) =>
    getDrizzle(db).all<{
      showId: string
      currentTime: number
      duration: number
      effectiveSeconds: number
      genres: string
      popularityScore: number
      name: string
      nativeName?: string
      englishName?: string
      thumbnail: string
    }>(sql`
      SELECT
        we.showId,
        we.currentTime,
        we.duration,
        CASE WHEN we.currentTime > 0 THEN we.currentTime
             WHEN we.currentTime = 0 AND we.duration = 0 THEN
               COALESCE(sm.episodeDuration * 60,
                 CASE UPPER(COALESCE(sm.type, ''))
                   WHEN 'MOVIE' THEN 6000
                   WHEN 'TV_SHORT' THEN 720
                   WHEN 'MUSIC' THEN 300
                   ELSE 1440 END)
             ELSE 0 END as effectiveSeconds,
        sm.genres,
        sm.popularityScore,
        sm.name,
        sm.nativeName,
        sm.englishName,
        sm.thumbnail
      FROM watched_episodes we
      JOIN shows_meta sm ON we.showId = sm.id`),

  getLibraryShowsWithGenres: (db: DatabaseWrapper) =>
    getDrizzle(db).all<{
      id: string
      status: string
      title: string
      genres: string
      episodesWatched: number
      popularityScore: number
    }>(sql`
      SELECT
        w.id,
        w.status,
        COALESCE(NULLIF(sm.englishName, ''), sm.name, w.name) as title,
        sm.genres,
        (SELECT COUNT(*) FROM watched_episodes we WHERE we.showId = w.id) as episodesWatched,
        COALESCE(sm.popularityScore, 0) as popularityScore
      FROM watchlist w
      LEFT JOIN shows_meta sm ON sm.id = w.id`),

  getDayEpisodes: (db: DatabaseWrapper, day: string) =>
    getDrizzle(db).all<{
      showId: string
      episodeNumber: string
      name: string
      thumbnail: string | null
      isAdult: number | null
    }>(sql`
      SELECT we.showId, we.episodeNumber,
        COALESCE(NULLIF(sm.englishName, ''), sm.name, w.name, we.showId) as name,
        sm.thumbnail, sm.isAdult
      FROM watched_episodes we
      LEFT JOIN shows_meta sm ON sm.id = we.showId
      LEFT JOIN watchlist w ON w.id = we.showId
      WHERE date(we.watchedAt) = ${day} AND NOT (we.currentTime = 0 AND we.duration = 0)
      ORDER BY we.watchedAt ASC`),

  getCleanupCandidates: (db: DatabaseWrapper) =>
    getDrizzle(db).all<{
      id: string
      name: string | null
      englishName: string | null
      nativeName: string | null
      thumbnail: string | null
      status: string | null
      episodeCount: number | null
      watchedCount: number
      lastActivity: string | null
      isAdult: number | null
    }>(sql`
      SELECT
        w.id,
        COALESCE(NULLIF(sm.name, ''), w.name, w.id) as name,
        COALESCE(NULLIF(sm.englishName, ''), w.englishName) as englishName,
        COALESCE(NULLIF(sm.nativeName, ''), w.nativeName) as nativeName,
        COALESCE(NULLIF(sm.thumbnail, ''), w.thumbnail) as thumbnail,
        w.status,
        sm.episodeCount,
        COUNT(we.episodeNumber) as watchedCount,
        MAX(we.watchedAt) as lastActivity,
        sm.isAdult
      FROM watchlist w
      LEFT JOIN shows_meta sm ON sm.id = w.id
      LEFT JOIN watched_episodes we ON we.showId = w.id AND NOT (we.currentTime = 0 AND we.duration = 0)
      WHERE w.status IN ('Watching', 'Plan to Watch', 'Completed')
      GROUP BY w.id, w.name, w.thumbnail, w.status, w.englishName, w.nativeName, sm.episodeCount, sm.englishName, sm.nativeName, sm.name, sm.thumbnail, sm.isAdult
      ORDER BY lastActivity IS NULL DESC, lastActivity ASC, name ASC
      LIMIT 200
    `),

  getAllAnilistIds: (db: DatabaseWrapper) =>
    getDrizzle(db).all<{ anilistId: number }>(
      sql`SELECT anilistId FROM shows_meta WHERE anilistId IS NOT NULL`
    ),

  getRecapRows: (db: DatabaseWrapper, start: string, end: string) =>
    getDrizzle(db).all<{
      showId: string
      episodeNumber: string
      watchedAt: string
      currentTime: number | null
      duration: number | null
      effectiveSeconds: number | null
      name: string | null
      nativeName: string | null
      englishName: string | null
      thumbnail: string | null
      genres: string | null
      popularityScore: number | null
      type: string | null
      episodeCount: number | null
      isAdult: number | null
      watchlistStatus: string | null
    }>(sql`
      SELECT
        we.showId,
        we.episodeNumber,
        we.watchedAt,
        we.currentTime,
        we.duration,
        CASE WHEN we.currentTime > 0 THEN we.currentTime
             WHEN we.currentTime = 0 AND we.duration = 0 THEN
               COALESCE(sm.episodeDuration * 60,
                 CASE UPPER(COALESCE(sm.type, ''))
                   WHEN 'MOVIE' THEN 6000
                   WHEN 'TV_SHORT' THEN 720
                   WHEN 'MUSIC' THEN 300
                   ELSE 1440 END)
             ELSE 0 END as effectiveSeconds,
        sm.name,
        sm.nativeName,
        sm.englishName,
        sm.thumbnail,
        sm.genres,
        sm.popularityScore,
        sm.type,
        sm.episodeCount,
        sm.isAdult,
        w.status as watchlistStatus
      FROM watched_episodes we
      LEFT JOIN shows_meta sm ON sm.id = we.showId
      LEFT JOIN watchlist w ON w.id = we.showId
      WHERE we.watchedAt IS NOT NULL AND we.watchedAt >= ${start} AND we.watchedAt < ${end}
      ORDER BY we.watchedAt ASC`),

  hasRecapActivity: async (db: DatabaseWrapper, start: string, end: string) => {
    const rows = await getDrizzle(db).all<{ found: number }>(sql`
      SELECT 1 as found FROM watched_episodes
      WHERE watchedAt IS NOT NULL AND watchedAt >= ${start} AND watchedAt < ${end}
      LIMIT 1`)
    return rows.length > 0
  },

  getRecapYears: (db: DatabaseWrapper) =>
    getDrizzle(db).all<{ year: string }>(sql`
      SELECT DISTINCT substr(watchedAt, 1, 4) as year FROM watched_episodes
      WHERE watchedAt IS NOT NULL`),
}
