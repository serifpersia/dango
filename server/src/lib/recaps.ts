import type { DatabaseWrapper } from '../db.js'
import { InsightsRepository } from '../repositories/insights.repository.js'
import { SettingsRepository } from '../repositories/settings.repository.js'

export const RECAP_SEASONS = ['winter', 'spring', 'summer', 'fall'] as const
export type RecapSeason = (typeof RECAP_SEASONS)[number]
export type RecapKind = 'season' | 'year'

export const RECAP_DISMISSED_PREFIX = 'recapDismissed:'

interface PeriodWindow {
  season: RecapSeason | null
  startMonth: number
  endMonth: number
  endDay: number
  endYearOffset: number
  monthsEnd: number
  triggerStartMonth: number
  triggerStartDay: number
  triggerEndMonth: number
  triggerEndDay: number
  triggerEndYearOffset: number
}

const PERIOD_WINDOWS: Record<RecapSeason | 'year', PeriodWindow> = {
  winter: {
    season: 'winter',
    startMonth: 1,
    endMonth: 4,
    endDay: 1,
    endYearOffset: 0,
    monthsEnd: 3,
    triggerStartMonth: 4,
    triggerStartDay: 1,
    triggerEndMonth: 4,
    triggerEndDay: 8,
    triggerEndYearOffset: 0,
  },
  spring: {
    season: 'spring',
    startMonth: 4,
    endMonth: 7,
    endDay: 1,
    endYearOffset: 0,
    monthsEnd: 6,
    triggerStartMonth: 7,
    triggerStartDay: 1,
    triggerEndMonth: 7,
    triggerEndDay: 8,
    triggerEndYearOffset: 0,
  },
  summer: {
    season: 'summer',
    startMonth: 7,
    endMonth: 10,
    endDay: 1,
    endYearOffset: 0,
    monthsEnd: 9,
    triggerStartMonth: 10,
    triggerStartDay: 1,
    triggerEndMonth: 10,
    triggerEndDay: 8,
    triggerEndYearOffset: 0,
  },
  fall: {
    season: 'fall',
    startMonth: 10,
    endMonth: 1,
    endDay: 1,
    endYearOffset: 1,
    monthsEnd: 12,
    triggerStartMonth: 12,
    triggerStartDay: 25,
    triggerEndMonth: 1,
    triggerEndDay: 1,
    triggerEndYearOffset: 1,
  },
  year: {
    season: null,
    startMonth: 1,
    endMonth: 1,
    endDay: 1,
    endYearOffset: 1,
    monthsEnd: 12,
    triggerStartMonth: 12,
    triggerStartDay: 25,
    triggerEndMonth: 1,
    triggerEndDay: 1,
    triggerEndYearOffset: 1,
  },
}

const SEASON_LABELS: Record<RecapSeason, string> = {
  winter: 'Winter',
  spring: 'Spring',
  summer: 'Summer',
  fall: 'Fall',
}

const pad2 = (n: number) => String(n).padStart(2, '0')
const dateStr = (year: number, month: number, day: number) => `${year}-${pad2(month)}-${pad2(day)}`
const dbDate = (date: string) => `${date} 00:00:00`
const monthList = (startMonth: number, endMonth: number) =>
  Array.from({ length: endMonth - startMonth + 1 }, (_, i) => startMonth + i)

export interface RecapPeriod {
  id: string
  kind: RecapKind
  year: number
  season: RecapSeason | null
  label: string
  start: string
  end: string
  startDate: string
  endDate: string
  months: number[]
  triggerStartDate: string
  triggerEndDate: string
}

export function getRecapPeriod(year: number, season: RecapSeason | null): RecapPeriod | null {
  if (!Number.isInteger(year) || year < 1970 || year > 2100) return null
  if (season !== null && !RECAP_SEASONS.includes(season)) return null

  const key: RecapSeason | 'year' = season ?? 'year'
  const window = PERIOD_WINDOWS[key]
  const startDate = dateStr(year, window.startMonth, 1)
  const endDate = dateStr(year + window.endYearOffset, window.endMonth, window.endDay)
  const triggerStartDate = dateStr(year, window.triggerStartMonth, window.triggerStartDay)
  const triggerEndDate = dateStr(
    year + window.triggerEndYearOffset,
    window.triggerEndMonth,
    window.triggerEndDay
  )

  return {
    id: `recap-${year}-${season ?? 'year'}`,
    kind: season ? 'season' : 'year',
    year,
    season,
    label: season ? `${SEASON_LABELS[season]} ${year}` : `${year} Year in Anime`,
    start: dbDate(startDate),
    end: dbDate(endDate),
    startDate,
    endDate,
    months: monthList(window.startMonth, window.monthsEnd),
    triggerStartDate,
    triggerEndDate,
  }
}

export function recapPeriodId(year: number, season: RecapSeason | null): string {
  return `recap-${year}-${season ?? 'year'}`
}

export interface RecapSystemNotification {
  id: string
  type: 'recap'
  title: string
  message: string
  icon: string
  createdAt: number
  year: number
  season: RecapSeason | null
}

export async function getRecapNotifications(
  db: DatabaseWrapper,
  now: Date = new Date()
): Promise<RecapSystemNotification[]> {
  const today = dateStr(now.getFullYear(), now.getMonth() + 1, now.getDate())
  const candidates: Array<RecapSeason | null> = [...RECAP_SEASONS, null]
  const activePeriods = candidates
    .map((season) => getRecapPeriod(now.getFullYear(), season))
    .filter(
      (period): period is RecapPeriod =>
        !!period && today >= period.triggerStartDate && today < period.triggerEndDate
    )
  if (activePeriods.length === 0) return []

  const dismissedRows = await SettingsRepository.getByPrefix(db, RECAP_DISMISSED_PREFIX)
  const dismissed = new Set(
    dismissedRows.map((row) => row.key.slice(RECAP_DISMISSED_PREFIX.length))
  )

  const notifications: RecapSystemNotification[] = []
  for (const period of activePeriods) {
    if (dismissed.has(period.id)) continue
    if (!(await InsightsRepository.hasRecapActivity(db, period.start, period.end))) continue
    const isYear = period.kind === 'year'
    notifications.push({
      id: period.id,
      type: 'recap',
      title: isYear ? `Your ${period.year} anime recap is ready` : `${period.label} recap is ready`,
      message: isYear
        ? `See your year in anime: watch time, top shows, genres and more.`
        : `Look back at your ${period.label} anime: watch time, top shows, genres and more.`,
      icon: 'star',
      createdAt: Date.parse(`${period.triggerStartDate}T00:00:00Z`) || now.getTime(),
      year: period.year,
      season: period.season,
    })
  }
  return notifications
}

interface RecapWatchRow {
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
}

function parseGenres(raw: string | null): string[] {
  if (!raw) return []
  try {
    if (raw.startsWith('[')) {
      const parsed = JSON.parse(raw) as unknown
      return Array.isArray(parsed) ? parsed.map(String) : []
    }
    return raw
      .split(',')
      .map((g) => g.trim())
      .filter(Boolean)
  } catch {
    return []
  }
}

function parseWatchDate(raw: string): Date | null {
  if (!raw) return null
  const base = raw.includes('T') ? raw : raw.replace(' ', 'T')
  const hasZone = /(?:z|[+-]\d\d:?\d\d)$/i.test(base)
  const date = new Date(hasZone ? base : `${base}Z`)
  return Number.isNaN(date.getTime()) ? null : date
}

function isPlaceholder(row: RecapWatchRow): boolean {
  return Number(row.currentTime || 0) === 0 && Number(row.duration || 0) === 0
}

const PERSONA_MAP: Record<string, string> = {
  Action: 'Battle Shonen Fan',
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

export interface RecapTopShow {
  id: string
  name: string
  englishName: string
  nativeName: string
  thumbnail: string
  type: string
  episodeCount: number | null
  isAdult: boolean
  episodes: number
  seconds: number
  status: string | null
}

export interface RecapGenre {
  name: string
  seconds: number
  episodes: number
}

export interface RecapFormat {
  type: string
  episodes: number
  seconds: number
}

export interface RecapMonthly {
  month: string
  seconds: number
}

export interface WatchRecap {
  id: string
  kind: RecapKind
  year: number
  season: RecapSeason | null
  label: string
  startDate: string
  endDate: string
  hasData: boolean
  totalSeconds: number
  totalEpisodes: number
  totalShows: number
  activeDays: number
  longestStreak: number
  avgSessionMinutes: number
  completedShows: number
  popularityScore: number
  persona: string
  busiestDay: { day: string; count: number } | null
  favoriteWeekday: number | null
  favoriteHour: number | null
  topShows: RecapTopShow[]
  topGenres: RecapGenre[]
  formats: RecapFormat[]
  monthly: RecapMonthly[]
  availableYears: number[]
}

export async function getWatchRecap(
  db: DatabaseWrapper,
  year: number,
  season: RecapSeason | null,
  now: Date = new Date()
): Promise<WatchRecap> {
  const period = getRecapPeriod(year, season)!
  const rows = await InsightsRepository.getRecapRows(db, period.start, period.end)
  const recapYears = await InsightsRepository.getRecapYears(db)

  const availableYears = Array.from(
    new Set(
      [...recapYears.map((r) => Number(r.year)), year, now.getFullYear()].filter(
        (y) => Number.isInteger(y) && y > 0
      )
    )
  ).sort((a, b) => b - a)

  interface ShowAgg {
    id: string
    name: string
    englishName: string
    nativeName: string
    thumbnail: string
    type: string
    episodeCount: number | null
    isAdult: boolean
    status: string | null
    popularityScore: number
    episodes: number
    seconds: number
  }

  const shows = new Map<string, ShowAgg>()
  const genres = new Map<string, RecapGenre>()
  const formats = new Map<string, RecapFormat>()
  const monthSeconds = new Map<string, number>()
  const dayCounts = new Map<string, number>()
  const weekdayCounts = Array.from({ length: 7 }, () => 0)
  const hourCounts = Array.from({ length: 24 }, () => 0)

  let totalSeconds = 0
  let popularityTotal = 0
  let popularityShows = 0

  for (const row of rows) {
    const seconds = Number(row.effectiveSeconds || 0)
    totalSeconds += seconds
    const rowGenres = parseGenres(row.genres)

    const day = row.watchedAt?.slice(0, 10)
    const month = row.watchedAt?.slice(5, 7)
    if (day && /^\d{4}-\d{2}-\d{2}$/.test(day)) {
      monthSeconds.set(month, (monthSeconds.get(month) || 0) + seconds)
      if (!isPlaceholder(row)) {
        dayCounts.set(day, (dayCounts.get(day) || 0) + 1)
        const date = parseWatchDate(row.watchedAt)
        if (date) {
          weekdayCounts[date.getUTCDay()] += 1
          hourCounts[date.getUTCHours()] += 1
        }
      }
    }

    let show = shows.get(row.showId)
    if (!show) {
      show = {
        id: row.showId,
        name: row.name || row.englishName || row.nativeName || row.showId,
        englishName: row.englishName || '',
        nativeName: row.nativeName || '',
        thumbnail: row.thumbnail || '',
        type: row.type || '',
        episodeCount: row.episodeCount ?? null,
        isAdult: !!row.isAdult,
        status: row.watchlistStatus,
        popularityScore: Number(row.popularityScore || 0),
        episodes: 0,
        seconds: 0,
      }
      shows.set(row.showId, show)

      if (show.popularityScore > 0) {
        let score = show.popularityScore
        if (score > 10) score = score / 10
        popularityTotal += score
        popularityShows++
      }
    }
    show.episodes += 1
    show.seconds += seconds

    for (const genre of rowGenres) {
      const entry = genres.get(genre) || { name: genre, seconds: 0, episodes: 0 }
      entry.episodes += 1
      entry.seconds += seconds
      genres.set(genre, entry)
    }

    const formatType = (row.type || 'TV').trim().toUpperCase() || 'TV'
    const format = formats.get(formatType) || { type: formatType, episodes: 0, seconds: 0 }
    format.episodes += 1
    format.seconds += seconds
    formats.set(formatType, format)

    if (isPlaceholder(row)) continue
  }

  const days = Array.from(dayCounts.keys()).sort()
  let longestStreak = 0
  let currentStreak = 0
  let previousMs: number | null = null
  for (const day of days) {
    const ms = Date.parse(`${day}T00:00:00Z`)
    if (!Number.isFinite(ms)) continue
    if (previousMs !== null && ms - previousMs === 86400000) currentStreak += 1
    else currentStreak = 1
    longestStreak = Math.max(longestStreak, currentStreak)
    previousMs = ms
  }

  const sortedWatchRows = rows
    .map((row) => ({
      date: parseWatchDate(row.watchedAt),
      seconds: Number(row.effectiveSeconds || 0),
    }))
    .filter((row): row is { date: Date; seconds: number } => !!row.date)
    .sort((a, b) => a.date.getTime() - b.date.getTime())

  const sessions: number[] = []
  if (sortedWatchRows.length > 0) {
    let sessionSeconds = sortedWatchRows[0].seconds
    for (let i = 1; i < sortedWatchRows.length; i++) {
      const gap = sortedWatchRows[i].date.getTime() - sortedWatchRows[i - 1].date.getTime()
      if (gap > 0 && gap < 3600000) sessionSeconds += sortedWatchRows[i].seconds
      else {
        sessions.push(sessionSeconds)
        sessionSeconds = sortedWatchRows[i].seconds
      }
    }
    sessions.push(sessionSeconds)
  }
  const avgSessionMinutes =
    sessions.length > 0 ? Math.round(sessions.reduce((a, b) => a + b, 0) / sessions.length / 60) : 0

  const busiestEntry = Array.from(dayCounts.entries()).sort(
    (a, b) => b[1] - a[1] || a[0].localeCompare(b[0])
  )[0]

  const topWeekdayCount = Math.max(...weekdayCounts)
  const topHourCount = Math.max(...hourCounts)

  const topGenres = Array.from(genres.values())
    .sort(
      (a, b) => b.seconds - a.seconds || b.episodes - a.episodes || a.name.localeCompare(b.name)
    )
    .slice(0, 6)
  const topGenre = topGenres[0]?.name

  const topShows = Array.from(shows.values())
    .sort(
      (a, b) => b.seconds - a.seconds || b.episodes - a.episodes || a.name.localeCompare(b.name)
    )
    .slice(0, 10)
    .map<RecapTopShow>((show) => ({
      id: show.id,
      name: show.name,
      englishName: show.englishName,
      nativeName: show.nativeName,
      thumbnail: show.thumbnail,
      type: show.type,
      episodeCount: show.episodeCount,
      isAdult: show.isAdult,
      episodes: show.episodes,
      seconds: show.seconds,
      status: show.status,
    }))

  const formatList = Array.from(formats.values()).sort(
    (a, b) => b.episodes - a.episodes || b.seconds - a.seconds || a.type.localeCompare(b.type)
  )

  const monthly = period.months.map((monthNumber) => {
    const month = pad2(monthNumber)
    return { month, seconds: monthSeconds.get(month) || 0 }
  })

  const completedShows = Array.from(shows.values()).filter(
    (show) => show.status === 'Completed'
  ).length

  const popularityScore =
    popularityShows > 0
      ? Math.max(0, Math.min(10, Math.round(popularityTotal / popularityShows)))
      : 0

  return {
    id: period.id,
    kind: period.kind,
    year: period.year,
    season: period.season,
    label: period.label,
    startDate: period.startDate,
    endDate: period.endDate,
    hasData: rows.length > 0,
    totalSeconds,
    totalEpisodes: rows.length,
    totalShows: shows.size,
    activeDays: days.length,
    longestStreak,
    avgSessionMinutes,
    completedShows,
    popularityScore,
    persona: (topGenre && PERSONA_MAP[topGenre]) || 'Anime Fan',
    busiestDay: busiestEntry ? { day: busiestEntry[0], count: busiestEntry[1] } : null,
    favoriteWeekday: topWeekdayCount > 0 ? weekdayCounts.indexOf(topWeekdayCount) : null,
    favoriteHour: topHourCount > 0 ? hourCounts.indexOf(topHourCount) : null,
    topShows,
    topGenres,
    formats: formatList,
    monthly,
    availableYears,
  }
}
