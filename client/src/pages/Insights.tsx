import React, { useMemo, useState, useEffect, useRef } from 'react'
import { useQuery, useMutation, useQueryClient } from '@tanstack/react-query'
import { Link } from 'react-router'
import toast from 'react-hot-toast'
import Icon from '../components/common/Icon'
import FadeImage from '../components/common/FadeImage'
import MediaPopupShell from '../components/common/MediaPopupShell'
import { useGenreCards, type GenreCard, type TopShow } from '../hooks/useAnimeData'
import { fixThumbnailUrl } from '../lib/utils'
import { trpcClient } from '../lib/trpc'
import { useTitlePreference } from '../contexts/TitlePreferenceContext'
import { useMatureConsent } from '../hooks/useMatureConsent'
import { useLowEndMode } from '../contexts/LowEndModeContext'
import { useCarousel } from '../hooks/useCarousel'
import MatureConsentModal from '../components/common/MatureConsentModal'
import styles from './Insights.module.css'
import { qk } from '../lib/queryKeys'
import type { RouterOutputs } from '../lib/trpc'

interface GenreStat {
  name: string
  count: number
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

interface DroppedShow {
  id: string
  name: string
  lastActivity: string
}

interface InsightData {
  totalHours: number
  totalEpisodes: number
  totalAnime: number
  completedAnime: number
  completionRate: number
  persona: string
  bingeFactor: number
  avgSessionMinutes: number
  avgCompletionDays: number
  popularityScore: number
  genreSplit: GenreStat[]
  activityGrid: ActivityDay[]
  hourlyDist: HourlyStat[]
  seasonality: SeasonalStat[]
  droppedShows: DroppedShow[]
}

interface RecCandidate {
  id: number
  title: string
  url: string
  cover: string | null
  year: number | null
  format: string
  episodes: number | null
  averageScore: number | null
  matchPct: number
  sharedGenres: string[]
  exemplars: string[]
  kind: 'entry' | 'continue' | 'sequel'
  prequelTitle: string | null
}

const Insights: React.FC = () => {
  const [recOffset, setRecOffset] = useState(0)
  const { lowEndMode } = useLowEndMode()
  useEffect(() => {
    document.title = 'Insights - dango'
  }, [])

  const { data, isLoading, isError } = useQuery<InsightData>({
    queryKey: [qk.insights],
    queryFn: async () => {
      const data = await trpcClient.insights.summary.query()
      return data as unknown as InsightData
    },
  })

  const { data: genreCardsData, isLoading: isLoadingGenreCards } = useGenreCards()
  const { hasConsent: hasMatureConsent, grant: grantMatureConsent } = useMatureConsent()
  const [showMatureModal, setShowMatureModal] = useState(false)
  const { titlePreference } = useTitlePreference()
  const queryClient = useQueryClient()

  const {
    data: recsData,
    isLoading: loadingRecs,
    isFetching: fetchingRecs,
    isError: recsError,
  } = useQuery<{ candidates: RecCandidate[] }>({
    queryKey: [qk.insightsRecommendations],
    queryFn: async () => {
      const data = await trpcClient.insights.recommendations.query()
      return data as unknown as { candidates: RecCandidate[] }
    },
    staleTime: 5 * 60 * 1000,
    retry: 1,
  })

  const refreshRecs = useMutation({
    mutationFn: () => trpcClient.insights.recommendations.query({ refresh: true }),
    onSuccess: (result) => {
      queryClient.setQueryData([qk.insightsRecommendations], result)
      setRecOffset(0)
    },
    onError: () => toast.error('Could not refresh recommendations'),
  })

  const addToPlan = useMutation({
    mutationFn: async (c: RecCandidate) => {
      await trpcClient.watchlist.add.mutate({
        id: String(c.id),
        name: c.title,
        thumbnail: c.cover || '',
        status: 'Plan to Watch',
        type: c.format,
      })
    },
    onSuccess: () => {
      queryClient.invalidateQueries({ queryKey: [qk.watchlist] })
      queryClient.invalidateQueries({ queryKey: [qk.insightsRecommendations] })
      toast.success('Added to Plan to Watch')
    },
    onError: () => toast.error('Could not add to watchlist'),
  })

  const recCandidates = useMemo(
    () => [...(recsData?.candidates || [])].sort((a, b) => b.matchPct - a.matchPct),
    [recsData]
  )
  const topRecs = useMemo(() => {
    if (!recCandidates.length) return []
    const start = recOffset % recCandidates.length
    return [...recCandidates, ...recCandidates].slice(
      start,
      start + Math.min(12, recCandidates.length)
    )
  }, [recCandidates, recOffset])

  const {
    emblaRef: recEmblaRef,
    stepBy: recStepBy,
    canScrollPrev: recPrev,
    canScrollNext: recNext,
  } = useCarousel({
    slideCount: topRecs.length,
  })

  const { data: cleanupData, isLoading: cleanupLoading } = useQuery({
    queryKey: [qk.insightsCleanup],
    queryFn: () => trpcClient.insights.cleanup.query(),
    staleTime: 60 * 1000,
  })
  const cleanupItems = cleanupData?.items ?? []
  const {
    emblaRef: cleanEmblaRef,
    stepBy: cleanStepBy,
    canScrollPrev: cleanPrev,
    canScrollNext: cleanNext,
  } = useCarousel({
    slideCount: cleanupItems.length,
  })
  const cleanupAction = useMutation({
    mutationFn: async (input: {
      id: string
      action: 'watching' | 'hold' | 'dropped' | 'remove'
    }) => {
      if (input.action === 'remove') await trpcClient.watchlist.remove.mutate({ id: input.id })
      else {
        const status =
          input.action === 'watching' ? 'Watching' : input.action === 'hold' ? 'On Hold' : 'Dropped'
        await trpcClient.watchlist.setStatus.mutate({ id: input.id, status })
      }
    },
    onSuccess: () => {
      queryClient.invalidateQueries({ queryKey: [qk.insightsCleanup] })
      queryClient.invalidateQueries({ queryKey: [qk.insights] })
      queryClient.invalidateQueries({ queryKey: [qk.watchlist] })
      queryClient.invalidateQueries({ queryKey: [qk.continueWatching] })
    },
    onError: () => toast.error('Could not update entry'),
  })

  const getShowTitle = (show: {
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

  const [selectedYear, setSelectedYear] = useState<number>(new Date().getFullYear())
  const [dayPopup, setDayPopup] = useState<{ date: string; rect: DOMRect } | null>(null)
  const dayPopupCloseTimer = useRef<number | null>(null)
  const dayEpisodesQuery = useQuery<RouterOutputs['insights']['dayEpisodes']>({
    queryKey: [qk.insightsDay, dayPopup?.date],
    queryFn: async () => {
      const res = await trpcClient.insights.dayEpisodes.query({ day: dayPopup?.date ?? '' })
      return res
    },
    enabled: !!dayPopup?.date,
    staleTime: 60 * 1000,
  })

  const openDayPopup = (date: string, rect: DOMRect) => {
    if (dayPopupCloseTimer.current !== null) {
      window.clearTimeout(dayPopupCloseTimer.current)
      dayPopupCloseTimer.current = null
    }
    setDayPopup({ date, rect })
  }
  const scheduleDayPopupClose = () => {
    dayPopupCloseTimer.current = window.setTimeout(() => {
      dayPopupCloseTimer.current = null
      setDayPopup(null)
    }, 120)
  }
  const cancelDayPopupClose = () => {
    if (dayPopupCloseTimer.current !== null) {
      window.clearTimeout(dayPopupCloseTimer.current)
      dayPopupCloseTimer.current = null
    }
  }
  useEffect(
    () => () => {
      if (dayPopupCloseTimer.current !== null) window.clearTimeout(dayPopupCloseTimer.current)
    },
    []
  )

  const dayShows = (dayEpisodesQuery.data?.shows ?? []).filter(
    (show) => hasMatureConsent || !show.isAdult
  )

  const availableYears = useMemo(() => {
    if (!data?.activityGrid) return [new Date().getFullYear()]
    const years = new Set(data.activityGrid.map((d) => parseInt(d.day.split('-')[0])))
    years.add(new Date().getFullYear())
    return Array.from(years).sort((a, b) => b - a)
  }, [data])

  const heatmapData = useMemo(() => {
    if (!data?.activityGrid) return []
    const daysMap = new Map(data.activityGrid.map((d) => [d.day, d.count]))
    const result = []

    const startDate = new Date(selectedYear, 0, 1)
    const endDate = new Date(selectedYear, 11, 31)

    const startOffset = startDate.getDay()
    const current = new Date(startDate)
    current.setDate(current.getDate() - startOffset)

    while (current <= endDate || current.getDay() !== 0) {
      if (current > endDate && current.getDay() === 0) break

      const year = current.getFullYear()
      const month = String(current.getMonth() + 1).padStart(2, '0')
      const day = String(current.getDate()).padStart(2, '0')
      const dateStr = `${year}-${month}-${day}`

      const isOutOfRange = current < startDate || current > endDate

      result.push({
        date: dateStr,
        count: isOutOfRange ? 0 : daysMap.get(dateStr) || 0,
        month: current.getMonth(),
        isOutOfRange,
      })
      current.setDate(current.getDate() + 1)
    }
    return result
  }, [data, selectedYear])

  const maxSeasonal = useMemo(() => {
    if (!data?.seasonality?.length) return 0
    return Math.max(...data.seasonality.map((s) => s.seconds), 1)
  }, [data])

  const maxHourly = useMemo(() => {
    if (!data?.hourlyDist?.length) return 0
    return Math.max(...data.hourlyDist.map((h) => h.count), 1)
  }, [data])

  if (isLoading || isLoadingGenreCards)
    return <div className={styles.loading}>Analyzing your anime lifestyle...</div>
  if (isError)
    return <div className={styles.error}>Could not load insights. Data might be syncing.</div>
  if (!data) return null

  return (
    <div className="page-container">
      <div className={styles.header}>
        <div className="title-stack">
          <div className="section-eyebrow">Your viewing habits</div>
          <h2 className="section-title">Watch Insights</h2>
        </div>
        <div className={styles.personaBadge}>
          <Icon name="user-astronaut" />
          <div className={styles.personaInfo}>
            <span className={styles.personaLabel}>Your Persona</span>
            <span className={styles.personaValue}>{data.persona}</span>
          </div>
        </div>
      </div>

      <div className={styles.statsGrid}>
        <div className={styles.statCard}>
          <div
            className={styles.statIcon}
            style={{ background: 'rgba(138, 79, 255, 0.2)', color: 'var(--accent)' }}
          >
            <Icon name="clock" />
          </div>
          <div className={styles.statInfo}>
            <span className={styles.statValue}>{data.totalHours}h</span>
            <span className={styles.statLabel}>Watch Time</span>
          </div>
        </div>

        <div className={styles.statCard}>
          <div
            className={styles.statIcon}
            style={{ background: 'rgba(167, 139, 250, 0.2)', color: '#a78bfa' }}
          >
            <Icon name="bookmark" />
          </div>
          <div className={styles.statInfo}>
            <span className={styles.statValue}>{data.totalAnime}</span>
            <span className={styles.statLabel}>Total Anime</span>
          </div>
        </div>

        <div className={styles.statCard}>
          <div
            className={styles.statIcon}
            style={{ background: 'rgba(34, 197, 94, 0.2)', color: '#22c55e' }}
          >
            <Icon name="check-circle" />
          </div>
          <div className={styles.statInfo}>
            <span className={styles.statValue}>{data.totalEpisodes}</span>
            <span className={styles.statLabel}>Episodes Watched</span>
          </div>
        </div>

        <div className={styles.statCard}>
          <div
            className={styles.statIcon}
            style={{ background: 'rgba(34, 197, 94, 0.2)', color: '#22c55e' }}
          >
            <Icon name="check-circle" />
          </div>
          <div className={styles.statInfo}>
            <span className={styles.statValue}>{data.completionRate}%</span>
            <span className={styles.statLabel}>Completion Rate</span>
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
            <span className={styles.statValue}>{data.completedAnime}</span>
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
            <span className={styles.statValue}>{data.bingeFactor}</span>
            <span className={styles.statLabel}>Max Daily Binge</span>
          </div>
        </div>

        <div className={styles.statCard}>
          <div
            className={styles.statIcon}
            style={{ background: 'rgba(59, 130, 246, 0.2)', color: '#3b82f6' }}
          >
            <Icon name="history" />
          </div>
          <div className={styles.statInfo}>
            <span className={styles.statValue}>{data.avgSessionMinutes}m</span>
            <span className={styles.statLabel}>Avg. Session</span>
          </div>
        </div>

        <div className={styles.statCard}>
          <div
            className={styles.statIcon}
            style={{ background: 'rgba(251, 191, 36, 0.2)', color: '#fbbf24' }}
          >
            <Icon name="layer-group" />
          </div>
          <div className={styles.statInfo}>
            <span className={styles.statValue}>{data.avgCompletionDays}d</span>
            <span className={styles.statLabel}>Avg. Speed</span>
          </div>
        </div>
      </div>

      <div className={styles.wideSection}>
        <div className={styles.sectionHeader}>
          <h3>Activity</h3>
          <div className={styles.activityControls}>
            <Link className={styles.recapLink} to={`/insights/recap?year=${selectedYear}`}>
              <Icon name="star" size={15} />
              Recaps
            </Link>
            <select
              className={styles.yearSelect}
              value={selectedYear}
              onChange={(e) => setSelectedYear(Number(e.currentTarget.value))}
            >
              {availableYears.map((year) => (
                <option key={year} value={year}>
                  {year}
                </option>
              ))}
            </select>
          </div>
        </div>
        <div className={styles.heatmapLayout}>
          <div className={styles.dayLabels}>
            <span style={{ gridRow: 2 }}>Mon</span>
            <span style={{ gridRow: 4 }}>Wed</span>
            <span style={{ gridRow: 6 }}>Fri</span>
          </div>
          <div className={styles.heatmapWrapper}>
            <div className={styles.heatmapScroll}>
              <div className={styles.heatmapMonthLabels}>
                {(() => {
                  const labels: React.ReactElement[] = []
                  let lastMonth = -1
                  heatmapData.forEach((d, i) => {
                    if (d.month !== lastMonth && !d.isOutOfRange) {
                      const weekIdx = Math.floor(i / 7) + 1
                      if (
                        weekIdx >
                        (labels.length > 0
                          ? ((
                              labels[labels.length - 1].props as { style?: { gridColumn?: number } }
                            ).style?.gridColumn as number) + 2
                          : -1)
                      ) {
                        labels.push(
                          <span
                            key={i}
                            style={{
                              gridColumn: weekIdx,
                              whiteSpace: 'nowrap',
                            }}
                          >
                            {new Date(0, d.month).toLocaleString('default', { month: 'short' })}
                          </span>
                        )
                        lastMonth = d.month
                      }
                    }
                  })
                  return labels
                })()}
              </div>
              <div className={styles.heatmapGrid}>
                {heatmapData.map((d, i) => {
                  let level = 0
                  if (d.count > 0 && !d.isOutOfRange) level = 1
                  if (d.count > 2 && !d.isOutOfRange) level = 2
                  if (d.count > 5 && !d.isOutOfRange) level = 3
                  if (d.count > 10 && !d.isOutOfRange) level = 4

                  return (
                    <div
                      key={i}
                      className={`${styles.heatBox} ${styles[`level${level}`]} ${d.isOutOfRange ? styles.hiddenBox : ''}`}
                      onMouseEnter={
                        d.isOutOfRange || d.count === 0
                          ? undefined
                          : (e) => openDayPopup(d.date, e.currentTarget.getBoundingClientRect())
                      }
                      onMouseLeave={
                        d.isOutOfRange || d.count === 0 ? undefined : scheduleDayPopupClose
                      }
                      onClick={
                        d.isOutOfRange || d.count === 0
                          ? undefined
                          : (e) => {
                              if (dayPopup?.date === d.date) setDayPopup(null)
                              else openDayPopup(d.date, e.currentTarget.getBoundingClientRect())
                            }
                      }
                    />
                  )
                })}
              </div>
            </div>
            <div className={styles.heatmapFooter}>
              <div className={styles.heatLegend}>
                <span>Less</span>
                <div className={`${styles.heatBox} ${styles.level0}`} />
                <div className={`${styles.heatBox} ${styles.level1}`} />
                <div className={`${styles.heatBox} ${styles.level2}`} />
                <div className={`${styles.heatBox} ${styles.level3}`} />
                <div className={`${styles.heatBox} ${styles.level4}`} />
                <span>More</span>
              </div>
            </div>
          </div>
        </div>
      </div>

      <div className={styles.chartsContainer}>
        <div className={styles.chartWrapper}>
          <h3>Time Distribution (24h)</h3>
          <div className={styles.hourlyChart}>
            {data.hourlyDist?.map((h, i) => (
              <div key={i} className={styles.hourlyBarContainer}>
                <div
                  className={styles.hourlyBar}
                  style={{
                    height: `${(h.count / maxHourly) * 100 || 2}%`,
                    width: '100%',
                    maxWidth: '12px',
                  }}
                  title={`${h.count} watches at ${h.hour}:00`}
                />
                <span
                  className={styles.hourlyLabel}
                  style={{ visibility: i % 4 === 0 ? 'visible' : 'hidden' }}
                >
                  {h.hour}
                </span>
              </div>
            ))}
          </div>
          <div className={styles.chartSubtext}>
            {(() => {
              if (!data.hourlyDist?.length) {
                return 'Watch more to see your peak hours!'
              }
              const peakHour = parseInt(
                [...data.hourlyDist].sort((a, b) => b.count - a.count)[0].hour
              )
              return peakHour >= 6 && peakHour < 19
                ? 'You prefer daytime watching ☀️'
                : "You're a confirmed Night Owl 🦉"
            })()}
          </div>
        </div>
        <div className={styles.chartWrapper}>
          <h3>Popularity Bias</h3>
          <div className={styles.popScale}>
            <div className={styles.popTrack}>
              <div
                className={styles.popThumb}
                style={{ left: `${Math.max(0, Math.min(100, 100 - data.popularityScore * 10))}%` }}
              />
            </div>
            <div className={styles.popLabels}>
              <span>Mainstream</span>
              <span>Underground</span>
            </div>
          </div>
          <p className={styles.popDescription}>
            Your taste score is <strong>{data.popularityScore}/10</strong>.
            {data.popularityScore >= 5
              ? ' You follow the big hits!'
              : " You're a connoisseur of the obscure!"}
          </p>
        </div>
        <div className={styles.chartWrapper}>
          <h3>Monthly Activity</h3>
          <div className={styles.seasonalChart}>
            {data.seasonality?.map((s, i) => (
              <div key={i} className={styles.seasonalBarContainer}>
                <div
                  className={styles.seasonalBar}
                  style={{
                    height: `${(s.seconds / maxSeasonal) * 100 || 5}%`,
                    width: '100%',
                    maxWidth: '24px',
                  }}
                  title={`${Math.round(s.seconds / 3600)}h in ${new Date(0, i).toLocaleString('default', { month: 'long' })}`}
                />
                <span className={styles.seasonalLabel}>
                  {new Date(0, i).toLocaleString('default', { month: 'short' })}
                </span>
              </div>
            ))}
          </div>
        </div>
      </div>

      <div className={styles.genreGrid}>
        {isLoadingGenreCards
          ? Array.from({ length: 4 }).map((_, i) => (
              <div key={i} className={styles.genreCardSkeleton}>
                <div className={styles.skeletonRank} />
                <div className={styles.skeletonTitle} />
                <div className={styles.skeletonStats} />
                <div className={styles.skeletonPosters} />
              </div>
            ))
          : genreCardsData
              ?.filter(
                (card: GenreCard) => hasMatureConsent || card.name.toLowerCase() !== 'hentai'
              )
              .map((card: GenreCard) => (
                <div key={card.name} className={styles.genreCard}>
                  <div className={styles.rankBadge}>
                    <span className={styles.rankNumber}>{card.rank}</span>
                  </div>
                  <h3 className={styles.genreTitle}>{card.name}</h3>
                  <div className={styles.genreStats}>
                    <span>{card.count} episodes</span>
                    <span>
                      {card.meanScore > 0 ? `${card.meanScore.toFixed(1)} avg score` : '-'}
                    </span>
                    <span>{card.timeWatched}</span>
                  </div>
                  <div className={styles.posterRow}>
                    {card.topShows.map((show: TopShow) => (
                      <FadeImage
                        key={show.id}
                        src={fixThumbnailUrl(show.thumbnail)}
                        alt={getShowTitle(show)}
                        className={styles.miniPoster}
                        title={getShowTitle(show)}
                        loading="lazy"
                        decoding="async"
                      />
                    ))}
                  </div>
                </div>
              ))}
      </div>

      {(topRecs.length > 0 || loadingRecs || recsError || recsData) && (
        <div className={styles.recSection}>
          <div className={styles.recHeader}>
            <div>
              <h3>Recommended For You</h3>
              <p className={styles.recSubtext}>Based on your completed shows and genre taste</p>
            </div>
            <div className={styles.recControls}>
              {recCandidates.length > 6 && (
                <button
                  className={styles.recControlBtn}
                  onClick={() => setRecOffset((offset) => (offset + 6) % recCandidates.length)}
                >
                  Different picks
                </button>
              )}
              <button
                className={styles.recControlBtn}
                onClick={() => refreshRecs.mutate()}
                disabled={fetchingRecs || refreshRecs.isPending}
              >
                <Icon name="sync-alt" />
                {fetchingRecs || refreshRecs.isPending ? 'Refreshing…' : 'Refresh'}
              </button>
            </div>
          </div>
          {recsError || (!loadingRecs && topRecs.length === 0) ? (
            <p className={styles.recEmpty}>
              {recsError
                ? 'Recommendations could not load. Try refreshing.'
                : 'No new recommendations yet. Keep watching or try again later.'}
            </p>
          ) : (
            <div className={styles.recCarouselWrap}>
              {(recPrev || recNext) && (
                <div className={styles.recNav}>
                  <button
                    className={styles.recNavBtn}
                    type="button"
                    aria-label="Scroll left"
                    disabled={!recPrev}
                    onClick={() => recStepBy('left', lowEndMode)}
                  >
                    <Icon name="chevron-left" />
                  </button>
                  <button
                    className={styles.recNavBtn}
                    type="button"
                    aria-label="Scroll right"
                    disabled={!recNext}
                    onClick={() => recStepBy('right', lowEndMode)}
                  >
                    <Icon name="chevron-right" />
                  </button>
                </div>
              )}
              <div className={styles.recCarousel} ref={recEmblaRef}>
                <div className={styles.recTrack}>
                  {topRecs.map((c) => (
                    <div key={c.id} className={styles.recSlide}>
                      <div className={styles.recCard}>
                        {c.cover && (
                          <Link
                            to={`/anime/${c.id}`}
                            className={styles.recPosterButton}
                            aria-label={`View ${c.title}`}
                          >
                            <FadeImage
                              src={fixThumbnailUrl(c.cover)}
                              alt=""
                              className={styles.recCover}
                              loading="lazy"
                              decoding="async"
                            />
                          </Link>
                        )}
                        <div className={styles.recInfo}>
                          <Link to={`/anime/${c.id}`} className={styles.recTitle}>
                            {c.title}
                          </Link>
                          <span className={styles.recMatch}>{c.matchPct}% taste match</span>
                          <span className={styles.recMeta}>
                            {[c.year, c.format, c.episodes ? `${c.episodes}ep` : null]
                              .filter(Boolean)
                              .join(' · ')}
                          </span>
                          <button
                            className={styles.recAddBtn}
                            onClick={() => addToPlan.mutate(c)}
                            disabled={addToPlan.isPending}
                          >
                            <Icon name="plus" /> Plan to Watch
                          </button>
                        </div>
                      </div>
                    </div>
                  ))}
                </div>
              </div>
            </div>
          )}
        </div>
      )}

      {(cleanupLoading || cleanupItems.length > 0) && (
        <div className={styles.recSection}>
          <div className={styles.recHeader}>
            <div>
              <h3>Needs Cleanup</h3>
              <p className={styles.recSubtext}>
                Forgotten or inconsistent entries you can fix quickly
              </p>
            </div>
          </div>
          {cleanupLoading ? (
            <p className={styles.recEmpty}>Loading cleanup suggestions...</p>
          ) : (
            <div className={styles.recCarouselWrap}>
              {(cleanPrev || cleanNext) && (
                <div className={styles.recNav}>
                  <button
                    className={styles.recNavBtn}
                    type="button"
                    aria-label="Scroll left"
                    disabled={!cleanPrev}
                    onClick={() => cleanStepBy('left', lowEndMode)}
                  >
                    <Icon name="chevron-left" />
                  </button>
                  <button
                    className={styles.recNavBtn}
                    type="button"
                    aria-label="Scroll right"
                    disabled={!cleanNext}
                    onClick={() => cleanStepBy('right', lowEndMode)}
                  >
                    <Icon name="chevron-right" />
                  </button>
                </div>
              )}
              <div className={styles.recCarousel} ref={cleanEmblaRef}>
                <div className={styles.recTrack}>
                  {cleanupItems.map((c) => {
                    const reason =
                      c.reason === 'stale_watching'
                        ? 'Watching · inactive 90d+'
                        : c.reason === 'never_started'
                          ? `${c.status} · no episodes watched`
                          : 'Completed · no episodes watched'
                    const busy = cleanupAction.isPending && cleanupAction.variables?.id === c.id
                    return (
                      <div key={c.id} className={styles.recSlide}>
                        <div className={styles.recCard}>
                          {c.thumbnail && (
                            <Link
                              to={`/anime/${c.id}`}
                              className={styles.recPosterButton}
                              aria-label={`View ${getShowTitle(c)}`}
                            >
                              <FadeImage
                                src={fixThumbnailUrl(c.thumbnail)}
                                alt=""
                                className={styles.recCover}
                                loading="lazy"
                                decoding="async"
                              />
                            </Link>
                          )}
                          <div className={styles.recInfo}>
                            <Link to={`/anime/${c.id}`} className={styles.recTitle}>
                              {getShowTitle(c)}
                            </Link>
                            <span className={styles.cleanupReason}>{reason}</span>
                            <span className={styles.recMeta}>
                              {c.lastActivity
                                ? `Last watched ${new Date(c.lastActivity).toLocaleDateString()}`
                                : 'No watch activity'}
                              {typeof c.watchedCount === 'number'
                                ? ` · ${c.watchedCount} watched`
                                : ''}
                            </span>
                            <div className={styles.cleanupActions}>
                              {c.status === 'Watching' && (
                                <button
                                  className={styles.recAddBtn}
                                  disabled={busy}
                                  onClick={() => cleanupAction.mutate({ id: c.id, action: 'hold' })}
                                >
                                  On Hold
                                </button>
                              )}
                              {c.status !== 'Dropped' && (
                                <button
                                  className={styles.recAddBtn}
                                  disabled={busy}
                                  onClick={() =>
                                    cleanupAction.mutate({ id: c.id, action: 'dropped' })
                                  }
                                >
                                  Drop
                                </button>
                              )}
                              <button
                                className={styles.cleanupRemoveBtn}
                                disabled={busy}
                                onClick={() => cleanupAction.mutate({ id: c.id, action: 'remove' })}
                              >
                                Remove
                              </button>
                            </div>
                          </div>
                        </div>
                      </div>
                    )
                  })}
                </div>
              </div>
            </div>
          )}
        </div>
      )}

      {dayPopup && !showMatureModal && (
        <MediaPopupShell
          anchorRect={dayPopup.rect}
          onMouseEnter={cancelDayPopupClose}
          onMouseLeave={scheduleDayPopupClose}
          onRequestClose={() => setDayPopup(null)}
        >
          <div className={styles.dayPopup}>
            <div className={styles.dayPopupHeader}>
              <span>
                {new Date(`${dayPopup.date}T00:00:00`).toLocaleDateString(undefined, {
                  weekday: 'short',
                  month: 'short',
                  day: 'numeric',
                  year: 'numeric',
                })}
              </span>
              {!hasMatureConsent && (dayEpisodesQuery.data?.shows ?? []).some((s) => s.isAdult) && (
                <button
                  className={styles.dayPopupMatureBtn}
                  onClick={() => setShowMatureModal(true)}
                >
                  18+
                </button>
              )}
              <span className={styles.dayPopupCount}>
                {dayEpisodesQuery.data ? dayShows.reduce((n, s) => n + s.episodes.length, 0) : ''}
              </span>
            </div>
            {dayEpisodesQuery.isLoading ? (
              <div className={styles.dayPopupRow}>
                <div className={`${styles.dayPopupPoster} ${styles.dayPopupSkeleton}`} />
                <div className={styles.dayPopupLine} />
              </div>
            ) : dayShows.length === 0 ? (
              <div className={styles.dayPopupEmpty}>Nothing recorded.</div>
            ) : (
              <div className={styles.dayPopupList}>
                {dayShows.map((show) => (
                  <Link
                    key={show.id}
                    to={`/anime/${show.id}`}
                    className={styles.dayPopupRow}
                    onClick={() => setDayPopup(null)}
                  >
                    <FadeImage
                      src={fixThumbnailUrl(show.thumbnail)}
                      alt={show.name}
                      className={styles.dayPopupPoster}
                      loading="lazy"
                      decoding="async"
                    />
                    <div className={styles.dayPopupMeta}>
                      <span className={styles.dayPopupTitle}>{show.name}</span>
                      <span className={styles.dayPopupEps}>
                        {show.episodes
                          .slice(0, 12)
                          .map((e) => `Ep ${e}`)
                          .join(' · ')}
                        {show.episodes.length > 12 && ` · +${show.episodes.length - 12} more`}
                      </span>
                    </div>
                  </Link>
                ))}
              </div>
            )}
          </div>
        </MediaPopupShell>
      )}
      {showMatureModal && (
        <MatureConsentModal
          isOpen
          showResetHint
          onClose={() => setShowMatureModal(false)}
          onGrant={() => {
            grantMatureConsent()
            setShowMatureModal(false)
          }}
        />
      )}
    </div>
  )
}

export default Insights
