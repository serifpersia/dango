import logger from '../logger.js'
import { InsightsRepository } from '../repositories/insights.repository.js'
import type { DatabaseWrapper } from '../db.js'

function parseGenres(raw: string | undefined, showId: string, context: string): string[] {
  if (!raw) return []
  try {
    if (raw.startsWith('[')) return JSON.parse(raw) as string[]
    return raw.split(',').map((g: string) => g.trim())
  } catch (e) {
    logger.warn({ err: e, showId }, `Failed to parse genres for ${context}`)
    return []
  }
}

interface CoreStats {
  totalSeconds?: number
  totalEpisodes?: number
  totalAnime: number
  completedCount: number
  totalWatchlist: number
}

interface ActivityDay {
  day: string
  count: number
}

interface HourlyStat {
  hour: string
  count: number
}

interface SeasonalStat {
  month: string
  seconds: number
}

interface WatchedShowMeta {
  id: string
  genres: string
  popularityScore: number
}

interface DroppedShow {
  id: string
  name: string
  lastActivity: string
}

interface CompletionVelocity {
  daysToFinish: number
}

interface TopShow {
  id: string
  name: string
  nativeName?: string
  englishName?: string
  thumbnail: string
}

interface GenreCard {
  rank: number
  name: string
  count: number
  meanScore: number
  timeWatched: string
  topShows: TopShow[]
}

interface WatchedEpisodeWithMeta {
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
}

export async function getWatchInsights(db: DatabaseWrapper) {
  const [
    core,
    activityGrid,
    hourlyDist,
    seasonality,
    allWatches,
    watchedShows,
    droppedWarning,
    velocities,
  ] = (await Promise.all([
    InsightsRepository.getCoreStats(db),
    InsightsRepository.getActivityGrid(db),
    InsightsRepository.getHourlyDist(db),
    InsightsRepository.getSeasonality(db),
    InsightsRepository.getAllWatches(db),
    InsightsRepository.getWatchedShowsMeta(db),
    InsightsRepository.getDroppedShows(db),
    InsightsRepository.getCompletionVelocities(db),
  ])) as [
    CoreStats,
    ActivityDay[],
    HourlyStat[],
    SeasonalStat[],
    { watchedAt: string; currentTime: number; effectiveSeconds?: number }[],
    WatchedShowMeta[],
    DroppedShow[],
    CompletionVelocity[],
  ]

  const bingeFactor = activityGrid.length > 0 ? Math.max(...activityGrid.map((a) => a.count)) : 0

  const sessions: number[] = []
  if (allWatches.length > 0) {
    let currentSessionSeconds = allWatches[0].effectiveSeconds ?? allWatches[0].currentTime
    for (let i = 1; i < allWatches.length; i++) {
      const prev = new Date(allWatches[i - 1].watchedAt).getTime()
      const curr = new Date(allWatches[i].watchedAt).getTime()
      const gap = curr - prev
      if (Number.isFinite(gap) && gap > 0 && gap < 3600000) {
        currentSessionSeconds += allWatches[i].effectiveSeconds ?? allWatches[i].currentTime
      } else {
        sessions.push(currentSessionSeconds)
        currentSessionSeconds = allWatches[i].effectiveSeconds ?? allWatches[i].currentTime
      }
    }
    sessions.push(currentSessionSeconds)
  }
  const avgSessionMinutes =
    sessions.length > 0 ? Math.round(sessions.reduce((a, b) => a + b, 0) / sessions.length / 60) : 0

  const genreCounts: Record<string, number> = {}
  let totalPopScore = 0
  let popCount = 0

  for (const show of watchedShows) {
    const genres = parseGenres(show.genres, show.id, 'insights')

    for (const g of genres) {
      genreCounts[g] = (genreCounts[g] || 0) + 1
    }

    if (show.popularityScore) {
      let score = show.popularityScore
      if (score > 10) score = score / 10
      totalPopScore += score
      popCount++
    }
  }

  const topGenre = Object.entries(genreCounts).sort((a, b) => b[1] - a[1])[0]?.[0]
  const personaMap: Record<string, string> = {
    Action: 'Battle Shōnen Fan',
    Romance: 'Romance Anime Fan',
    Comedy: 'Comedy Anime Fan',
    'Slice of Life': 'Iyashikei Fan',
    Horror: 'Horror Anime Fan',
    Fantasy: 'Isekai Fan',
    'Sci-Fi': 'Sci-Fi Anime Fan',
    Drama: 'Drama Anime Fan',
    Mecha: 'Mecha Fan',
    Mystery: 'Mystery Anime Fan',
    Sports: 'Sports Anime Fan',
  }
  const persona = personaMap[topGenre || ''] || 'Anime Fan'

  const avgCompletionDays =
    velocities.length > 0
      ? Math.round(velocities.reduce((a, b) => a + b.daysToFinish, 0) / velocities.length)
      : 0

  return {
    totalHours: Math.round((core?.totalSeconds || 0) / 3600),
    totalEpisodes: core?.totalEpisodes || 0,
    totalAnime: core?.totalAnime || 0,
    completedAnime: core?.completedCount || 0,
    completionRate:
      core?.totalWatchlist > 0 ? Math.round((core.completedCount / core.totalWatchlist) * 100) : 0,
    persona,
    bingeFactor,
    avgSessionMinutes,
    avgCompletionDays,
    popularityScore: popCount > 0 ? Math.round(totalPopScore / popCount) : 0,
    genreSplit:
      Object.entries(genreCounts)
        .map(([name, count]) => ({ name, count }))
        .sort((a, b) => b.count - a.count)
        .slice(0, 8) || [],
    activityGrid: activityGrid || [],
    hourlyDist:
      Array.from({ length: 24 }, (_, i) => {
        const hour = i.toString().padStart(2, '0')
        return { hour, count: hourlyDist?.find((d) => d.hour === hour)?.count || 0 }
      }) || [],
    seasonality:
      Array.from({ length: 12 }, (_, i) => {
        const month = (i + 1).toString().padStart(2, '0')
        return {
          month,
          seconds: seasonality?.find((s) => s.month === month)?.seconds || 0,
        }
      }) || [],
    droppedShows: (droppedWarning || []).slice(0, 5),
  }
}

export interface CleanupCandidate {
  id: string
  name: string
  englishName: string
  nativeName: string
  thumbnail: string
  status: string
  reason: 'stale_watching' | 'never_started' | 'completed_empty'
  lastActivity: string | null
  watchedCount: number
  episodeCount: number | null
  isAdult: boolean
}

export async function getCleanupCandidates(db: DatabaseWrapper): Promise<CleanupCandidate[]> {
  const rows = (await InsightsRepository.getCleanupCandidates(db)) as Array<{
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
  }>
  const now = Date.now()
  const staleMs = 90 * 24 * 60 * 60 * 1000
  const out: CleanupCandidate[] = []
  for (const row of rows) {
    const status = row.status || ''
    const watchedCount = Number(row.watchedCount || 0)
    const lastMs = row.lastActivity ? Date.parse(row.lastActivity) : NaN
    let reason: CleanupCandidate['reason'] | null = null
    if (status === 'Watching' && Number.isFinite(lastMs) && now - lastMs > staleMs)
      reason = 'stale_watching'
    else if ((status === 'Watching' || status === 'Plan to Watch') && watchedCount === 0)
      reason = 'never_started'
    else if (status === 'Completed' && watchedCount === 0) reason = 'completed_empty'
    if (!reason) continue
    out.push({
      id: row.id,
      name: row.name || row.id,
      englishName: row.englishName || '',
      nativeName: row.nativeName || '',
      thumbnail: row.thumbnail || '',
      status,
      reason,
      lastActivity: row.lastActivity || null,
      watchedCount,
      episodeCount: row.episodeCount ?? null,
      isAdult: !!row.isAdult,
    })
  }
  return out.slice(0, 30)
}

export interface DayActivityShow {
  id: string
  name: string
  thumbnail: string
  isAdult: boolean
  episodes: string[]
}

export async function getDayActivity(db: DatabaseWrapper, day: string) {
  const rows = await InsightsRepository.getDayEpisodes(db, day)
  const shows: DayActivityShow[] = []
  const byId = new Map<string, DayActivityShow>()
  for (const row of rows) {
    let show = byId.get(row.showId)
    if (!show) {
      show = {
        id: row.showId,
        name: row.name,
        thumbnail: row.thumbnail || '',
        isAdult: !!row.isAdult,
        episodes: [],
      }
      byId.set(row.showId, show)
      shows.push(show)
    }
    show.episodes.push(row.episodeNumber)
  }
  return { day, shows }
}

export async function getGenreCards(db: DatabaseWrapper): Promise<GenreCard[]> {
  const rows: WatchedEpisodeWithMeta[] = await InsightsRepository.getWatchedEpisodesWithMeta(db)

  const genreData: Record<
    string,
    {
      count: number
      totalTime: number
      scores: number[]
      showWatches: Record<string, number>
      showMeta: Record<
        string,
        { name: string; nativeName?: string; englishName?: string; thumbnail: string }
      >
    }
  > = {}

  for (const row of rows) {
    const genres = parseGenres(row.genres, row.showId, 'genre cards')

    const timeWatched = (row.effectiveSeconds ?? row.currentTime) || 0
    let score = row.popularityScore || 0
    if (score > 10) score = score / 10

    for (const genre of genres) {
      if (!genreData[genre]) {
        genreData[genre] = { count: 0, totalTime: 0, scores: [], showWatches: {}, showMeta: {} }
      }
      genreData[genre].count++
      genreData[genre].totalTime += timeWatched
      if (score > 0) genreData[genre].scores.push(score)
      genreData[genre].showWatches[row.showId] = (genreData[genre].showWatches[row.showId] || 0) + 1
      if (row.name || row.thumbnail) {
        genreData[genre].showMeta[row.showId] = {
          name: row.name,
          nativeName: row.nativeName,
          englishName: row.englishName,
          thumbnail: row.thumbnail,
        }
      }
    }
  }

  const genreCards: GenreCard[] = Object.entries(genreData).map(([name, data]) => {
    const topShows = Object.entries(data.showWatches)
      .sort((a, b) => b[1] - a[1])
      .slice(0, 4)
      .map(([showId]) => ({
        id: showId,
        name: data.showMeta[showId]?.name || '',
        nativeName: data.showMeta[showId]?.nativeName,
        englishName: data.showMeta[showId]?.englishName,
        thumbnail: data.showMeta[showId]?.thumbnail || '',
      }))

    return {
      rank: 0,
      name,
      count: data.count,
      meanScore:
        data.scores.length > 0 ? data.scores.reduce((a, b) => a + b, 0) / data.scores.length : 0,
      timeWatched: formatTime(data.totalTime),
      topShows,
    }
  })

  genreCards.sort((a, b) => b.count - a.count)
  genreCards.forEach((card, i) => {
    card.rank = i + 1
  })

  return genreCards
}

function formatTime(seconds: number): string {
  const days = Math.floor(seconds / 86400)
  const hours = Math.floor((seconds % 86400) / 3600)
  const minutes = Math.floor((seconds % 3600) / 60)

  if (days > 0) {
    return `${days} days ${hours > 0 ? `${hours} hours` : ''}`
  }
  if (hours > 0) {
    return `${hours} hours${minutes > 0 ? ` ${minutes} mins` : ''}`
  }
  return `${minutes} mins`
}
