import React, { useEffect, useMemo, useRef } from 'react'
import { useQuery } from '@tanstack/react-query'
import { Link, useSearchParams } from 'react-router'
import Icon from '../components/common/Icon'
import FadeImage from '../components/common/FadeImage'
import { fixThumbnailUrl } from '../lib/utils'
import { useTRPC } from '../lib/trpc'
import { useTitlePreference } from '../contexts/TitlePreferenceContext'
import { useMatureConsent } from '../hooks/useMatureConsent'
import { useDismissRecap } from '../hooks/useAnimeData'
import styles from './InsightsRecap.module.css'

const SEASONS = ['winter', 'spring', 'summer', 'fall'] as const
type Season = (typeof SEASONS)[number]

const SEASON_LABELS: Record<Season, string> = {
  winter: 'Winter',
  spring: 'Spring',
  summer: 'Summer',
  fall: 'Fall',
}

const MONTH_LABELS = [
  'Jan',
  'Feb',
  'Mar',
  'Apr',
  'May',
  'Jun',
  'Jul',
  'Aug',
  'Sep',
  'Oct',
  'Nov',
  'Dec',
]

const WEEKDAY_LABELS = [
  'Sunday',
  'Monday',
  'Tuesday',
  'Wednesday',
  'Thursday',
  'Friday',
  'Saturday',
]

const FORMAT_LABELS: Record<string, string> = {
  TV: 'TV Series',
  TV_SHORT: 'TV Short',
  MOVIE: 'Movie',
  SPECIAL: 'Special',
  OVA: 'OVA',
  ONA: 'ONA',
  MUSIC: 'Music',
}

function isSeason(value: string | null): value is Season {
  return value !== null && (SEASONS as readonly string[]).includes(value)
}

function formatDuration(seconds: number): string {
  const hours = seconds / 3600
  if (hours >= 10) return `${Math.round(hours)}h`
  if (hours >= 1) return `${hours.toFixed(1)}h`
  return `${Math.max(0, Math.round(seconds / 60))}m`
}

function formatDate(iso: string): string {
  const date = new Date(`${iso}T00:00:00`)
  if (Number.isNaN(date.getTime())) return iso
  return date.toLocaleDateString(undefined, { month: 'short', day: 'numeric', year: 'numeric' })
}

function formatHour(hour: number): string {
  const h = hour % 12 || 12
  return `${h}${hour < 12 ? 'am' : 'pm'}`
}

function formatMonth(month: string): string {
  const index = Number(month) - 1
  return MONTH_LABELS[index] ?? month
}

const InsightsRecap: React.FC = () => {
  const [searchParams, setSearchParams] = useSearchParams()
  const trpc = useTRPC()
  const { titlePreference } = useTitlePreference()
  const { hasConsent: hasMatureConsent } = useMatureConsent()
  const { mutate: dismissRecap } = useDismissRecap()
  const lastDismissed = useRef('')

  const currentYear = new Date().getFullYear()
  const parsedYear = Number(searchParams.get('year'))
  const year =
    Number.isInteger(parsedYear) && parsedYear >= 1970 && parsedYear <= 2100
      ? parsedYear
      : currentYear
  const rawSeason = searchParams.get('season')
  const season: Season | null = isSeason(rawSeason) ? rawSeason : null

  const { data, isLoading, isError } = useQuery(trpc.insights.recap.queryOptions({ year, season }))

  useEffect(() => {
    const label = season ? `${SEASON_LABELS[season]} ${year}` : `${year} Year in Anime`
    document.title = `${label} Recap - dango`
  }, [season, year])

  useEffect(() => {
    if (!data?.hasData) return
    const key = `${year}-${season ?? 'year'}`
    if (lastDismissed.current === key) return
    lastDismissed.current = key
    dismissRecap({ year, season })
  }, [data?.hasData, dismissRecap, season, year])

  const updatePeriod = (nextYear: number, nextSeason: Season | null) => {
    const params = new URLSearchParams()
    params.set('year', String(nextYear))
    if (nextSeason) params.set('season', nextSeason)
    setSearchParams(params)
  }

  const titleFor = (show: {
    name?: string | null
    englishName?: string | null
    nativeName?: string | null
  }) => {
    const fallback = show.name || show.englishName || show.nativeName || ''
    switch (titlePreference) {
      case 'nativeName':
        return show.nativeName || fallback
      case 'englishName':
        return show.englishName || fallback
      default:
        return fallback
    }
  }

  const years = useMemo(() => {
    const values = new Set<number>(data?.availableYears ?? [])
    values.add(year)
    values.add(currentYear)
    return Array.from(values).sort((a, b) => b - a)
  }, [currentYear, data?.availableYears, year])

  const topShows = useMemo(
    () =>
      (data?.topShows ?? [])
        .filter((show) => hasMatureConsent || !show.isAdult)
        .slice(0, data?.kind === 'year' ? 10 : 5),
    [data?.kind, data?.topShows, hasMatureConsent]
  )

  const maxGenreSeconds = Math.max(1, ...(data?.topGenres.map((g) => g.seconds) ?? [0]))
  const maxFormatSeconds = Math.max(1, ...(data?.formats.map((f) => f.seconds) ?? [0]))
  const maxMonthlySeconds = Math.max(1, ...(data?.monthly.map((m) => m.seconds) ?? [0]))

  const rangeLabel = useMemo(() => {
    if (!data) return ''
    const end = new Date(`${data.endDate}T00:00:00`)
    end.setDate(end.getDate() - 1)
    const endIso = `${end.getFullYear()}-${String(end.getMonth() + 1).padStart(2, '0')}-${String(end.getDate()).padStart(2, '0')}`
    return `${formatDate(data.startDate)} - ${formatDate(endIso)}`
  }, [data])

  const totalHoursLabel = data ? formatDuration(data.totalSeconds) : '0m'
  const heroTitle = data ? (data.kind === 'year' ? data.label : `${data.label} in anime`) : ''

  return (
    <div className="page-container">
      <div className={styles.topBar}>
        <Link to="/insights" className={styles.backLink}>
          <Icon name="arrow-left" size={15} />
          Back to Insights
        </Link>
        <div className={styles.controls}>
          <select
            className={styles.select}
            value={year}
            aria-label="Recap year"
            onChange={(e) => updatePeriod(Number(e.currentTarget.value), season)}
          >
            {years.map((value) => (
              <option key={value} value={value}>
                {value}
              </option>
            ))}
          </select>
          <select
            className={styles.select}
            value={season ?? 'year'}
            aria-label="Recap period"
            onChange={(e) => {
              const value = e.currentTarget.value
              updatePeriod(year, isSeason(value) ? value : null)
            }}
          >
            <option value="year">Yearly</option>
            {SEASONS.map((value) => (
              <option key={value} value={value}>
                {SEASON_LABELS[value]}
              </option>
            ))}
          </select>
        </div>
      </div>

      {isLoading ? (
        <div className={styles.loading}>
          <Icon name="spinner" size={22} />
          Loading recap...
        </div>
      ) : isError ? (
        <div className={styles.error}>
          Could not load this recap. <Link to="/insights">Return to Insights</Link>
        </div>
      ) : data ? (
        <>
          <section className={styles.hero}>
            <div className={styles.heroTop}>
              <span className={styles.eyebrow}>
                <Icon name="star" size={14} />
                {data.kind === 'year'
                  ? 'Yearly recap'
                  : `${SEASON_LABELS[season ?? 'winter']} recap`}
              </span>
              <span className={styles.heroRange}>{rangeLabel}</span>
            </div>
            <h1 className={styles.heroTitle}>{heroTitle}</h1>
            {data.hasData ? (
              <>
                <p className={styles.heroSubtitle}>
                  You were <strong>{data.persona}</strong> — {totalHoursLabel} across{' '}
                  {data.totalEpisodes} {data.totalEpisodes === 1 ? 'episode' : 'episodes'} and{' '}
                  {data.totalShows} {data.totalShows === 1 ? 'show' : 'shows'}.
                </p>
                <div className={styles.heroStats}>
                  <div className={styles.heroStat}>
                    <span className={styles.heroStatValue}>{totalHoursLabel}</span>
                    <span className={styles.heroStatLabel}>Watch time</span>
                  </div>
                  <div className={styles.heroStat}>
                    <span className={styles.heroStatValue}>{data.totalEpisodes}</span>
                    <span className={styles.heroStatLabel}>Episodes</span>
                  </div>
                  <div className={styles.heroStat}>
                    <span className={styles.heroStatValue}>{data.totalShows}</span>
                    <span className={styles.heroStatLabel}>Shows</span>
                  </div>
                  <div className={styles.heroStat}>
                    <span className={styles.heroStatValue}>{data.activeDays}</span>
                    <span className={styles.heroStatLabel}>Active days</span>
                  </div>
                </div>
              </>
            ) : (
              <p className={styles.heroSubtitle}>
                No watch activity in this period yet. Pick another season or year to see a recap.
              </p>
            )}
          </section>

          {!data.hasData ? (
            <div className={styles.empty}>
              <span className={styles.emptyIcon}>
                <Icon name="history" size={24} />
              </span>
              <strong>Nothing to recap yet</strong>
              <span>Watch a few episodes in this period and come back to see your stats.</span>
            </div>
          ) : (
            <>
              <section className={styles.statsGrid} aria-label="Recap at a glance">
                <div className={styles.statCard}>
                  <div
                    className={styles.statIcon}
                    style={{ background: 'rgba(138, 79, 255, 0.2)', color: 'var(--accent)' }}
                  >
                    <Icon name="clock" />
                  </div>
                  <div className={styles.statInfo}>
                    <span className={styles.statValue}>{totalHoursLabel}</span>
                    <span className={styles.statLabel}>Watch Time</span>
                  </div>
                </div>
                <div className={styles.statCard}>
                  <div
                    className={styles.statIcon}
                    style={{ background: 'rgba(167, 139, 250, 0.2)', color: '#a78bfa' }}
                  >
                    <Icon name="play" />
                  </div>
                  <div className={styles.statInfo}>
                    <span className={styles.statValue}>{data.totalEpisodes}</span>
                    <span className={styles.statLabel}>Episodes</span>
                  </div>
                </div>
                <div className={styles.statCard}>
                  <div
                    className={styles.statIcon}
                    style={{ background: 'rgba(45, 212, 191, 0.2)', color: '#2dd4bf' }}
                  >
                    <Icon name="tv" />
                  </div>
                  <div className={styles.statInfo}>
                    <span className={styles.statValue}>{data.completedShows}</span>
                    <span className={styles.statLabel}>Completed Shows</span>
                  </div>
                </div>
                <div className={styles.statCard}>
                  <div
                    className={styles.statIcon}
                    style={{ background: 'rgba(239, 68, 68, 0.2)', color: '#ef4444' }}
                  >
                    <Icon name="fire" />
                  </div>
                  <div className={styles.statInfo}>
                    <span className={styles.statValue}>{data.longestStreak}d</span>
                    <span className={styles.statLabel}>Longest Streak</span>
                  </div>
                </div>
              </section>

              <div className={styles.twoCol}>
                <section className={styles.panel}>
                  <div className={styles.sectionHeader}>
                    <h2>
                      <Icon name="star" size={18} />
                      Top Shows
                    </h2>
                    <span className={styles.sectionHint}>
                      {data.kind === 'year' ? 'Top 10' : 'Top 5'}
                    </span>
                  </div>
                  <div className={styles.rankList}>
                    {topShows.map((show, index) => (
                      <Link key={show.id} to={`/anime/${show.id}`} className={styles.showRow}>
                        <span className={styles.rank}>{index + 1}</span>
                        <span className={styles.poster}>
                          <FadeImage
                            src={fixThumbnailUrl(show.thumbnail, 80, 112)}
                            alt={show.name}
                            loading="lazy"
                            decoding="async"
                          />
                        </span>
                        <span className={styles.showInfo}>
                          <span className={styles.showTitle}>{titleFor(show)}</span>
                          <span className={styles.showMeta}>
                            {show.episodes} {show.episodes === 1 ? 'episode' : 'episodes'} ·{' '}
                            {formatDuration(show.seconds)}
                            {show.status ? ` · ${show.status}` : ''}
                          </span>
                        </span>
                      </Link>
                    ))}
                    {topShows.length === 0 && (
                      <p className={styles.panelEmpty}>No eligible shows to show here.</p>
                    )}
                  </div>
                </section>

                <div className={styles.sideCol}>
                  <section className={styles.panel}>
                    <div className={styles.sectionHeader}>
                      <h2>
                        <Icon name="list" size={18} />
                        Top Genres
                      </h2>
                    </div>
                    <div className={styles.barList}>
                      {data.topGenres.map((genre) => (
                        <div key={genre.name} className={styles.barRow}>
                          <div className={styles.barRowTop}>
                            <span className={styles.barLabel}>{genre.name}</span>
                            <span className={styles.barValue}>
                              {formatDuration(genre.seconds)} · {genre.episodes} ep
                            </span>
                          </div>
                          <div className={styles.barTrack}>
                            <div
                              className={styles.barFill}
                              style={{
                                width: `${Math.max(4, Math.round((genre.seconds / maxGenreSeconds) * 100))}%`,
                              }}
                            />
                          </div>
                        </div>
                      ))}
                      {data.topGenres.length === 0 && (
                        <p className={styles.panelEmpty}>No genre data for this period.</p>
                      )}
                    </div>
                  </section>

                  <section className={styles.panel}>
                    <div className={styles.sectionHeader}>
                      <h2>
                        <Icon name="layer-group" size={18} />
                        Format Mix
                      </h2>
                    </div>
                    <div className={styles.barList}>
                      {data.formats.map((format) => (
                        <div key={format.type} className={styles.barRow}>
                          <div className={styles.barRowTop}>
                            <span className={styles.barLabel}>
                              {FORMAT_LABELS[format.type] || format.type}
                            </span>
                            <span className={styles.barValue}>
                              {format.episodes} ep · {formatDuration(format.seconds)}
                            </span>
                          </div>
                          <div className={styles.barTrack}>
                            <div
                              className={styles.barFill}
                              style={{
                                width: `${Math.max(4, Math.round((format.seconds / maxFormatSeconds) * 100))}%`,
                              }}
                            />
                          </div>
                        </div>
                      ))}
                    </div>
                  </section>
                </div>
              </div>

              <section className={styles.panel}>
                <div className={styles.sectionHeader}>
                  <h2>
                    <Icon name="chart-pie" size={18} />
                    Monthly Activity
                  </h2>
                  <span className={styles.sectionHint}>Watch time by month</span>
                </div>
                <div className={styles.monthlyChart}>
                  {data.monthly.map((month) => (
                    <div
                      key={month.month}
                      className={styles.monthlyColumn}
                      title={`${formatMonth(month.month)}: ${formatDuration(month.seconds)}`}
                    >
                      <span className={styles.monthlyValue}>
                        {month.seconds > 0 ? formatDuration(month.seconds) : ''}
                      </span>
                      <div className={styles.monthlyBarTrack}>
                        <div
                          className={styles.monthlyBar}
                          style={{
                            height:
                              month.seconds > 0
                                ? `${Math.max(4, (month.seconds / maxMonthlySeconds) * 100)}%`
                                : '2px',
                          }}
                        />
                      </div>
                      <span className={styles.monthlyLabel}>{formatMonth(month.month)}</span>
                    </div>
                  ))}
                </div>
              </section>

              <section className={styles.highlightGrid} aria-label="Recap highlights">
                <div className={styles.highlightCard}>
                  <span className={styles.highlightIcon}>
                    <Icon name="user-astronaut" size={20} />
                  </span>
                  <span className={styles.highlightLabel}>Your persona</span>
                  <span className={styles.highlightValue}>{data.persona}</span>
                </div>
                <div className={styles.highlightCard}>
                  <span className={styles.highlightIcon}>
                    <Icon name="fire" size={20} />
                  </span>
                  <span className={styles.highlightLabel}>Busiest day</span>
                  <span className={styles.highlightValue}>
                    {data.busiestDay ? formatDate(data.busiestDay.day) : '—'}
                  </span>
                  <span className={styles.highlightSub}>
                    {data.busiestDay
                      ? `${data.busiestDay.count} ${data.busiestDay.count === 1 ? 'episode' : 'episodes'}`
                      : 'No activity'}
                  </span>
                </div>
                <div className={styles.highlightCard}>
                  <span className={styles.highlightIcon}>
                    <Icon name="clock" size={20} />
                  </span>
                  <span className={styles.highlightLabel}>Favorite time</span>
                  <span className={styles.highlightValue}>
                    {data.favoriteWeekday !== null && data.favoriteHour !== null
                      ? `${WEEKDAY_LABELS[data.favoriteWeekday]} ${formatHour(data.favoriteHour)}`
                      : '—'}
                  </span>
                  <span className={styles.highlightSub}>Most common watch window</span>
                </div>
                <div className={styles.highlightCard}>
                  <span className={styles.highlightIcon}>
                    <Icon name="history" size={20} />
                  </span>
                  <span className={styles.highlightLabel}>Average session</span>
                  <span className={styles.highlightValue}>{data.avgSessionMinutes}m</span>
                  <span className={styles.highlightSub}>{data.activeDays} active days</span>
                </div>
                <div className={styles.highlightCard}>
                  <span className={styles.highlightIcon}>
                    <Icon name="star" size={20} />
                  </span>
                  <span className={styles.highlightLabel}>Mainstream score</span>
                  <span className={styles.highlightValue}>{data.popularityScore}/10</span>
                  <span className={styles.highlightSub}>
                    {data.popularityScore >= 8
                      ? 'Watching the hits'
                      : data.popularityScore >= 5
                        ? 'A balanced mix'
                        : 'Deep in the hidden gems'}
                  </span>
                </div>
                <div className={styles.highlightCard}>
                  <span className={styles.highlightIcon}>
                    <Icon name="check-circle" size={20} />
                  </span>
                  <span className={styles.highlightLabel}>Shows completed</span>
                  <span className={styles.highlightValue}>{data.completedShows}</span>
                  <span className={styles.highlightSub}>
                    Out of {data.totalShows} {data.totalShows === 1 ? 'show' : 'shows'} watched
                  </span>
                </div>
              </section>
            </>
          )}
        </>
      ) : null}
    </div>
  )
}

export default InsightsRecap
