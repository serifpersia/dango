import { profileStorage } from '../lib/profileStorage'
import React, { useCallback, useEffect, useMemo, useState } from 'react'
import Icon from '../components/common/Icon'
import { useParams, useNavigate, useSearchParams } from 'react-router'
import ToggleSwitch from '../components/common/ToggleSwitch'
import MediaCard from '../components/common/MediaCard'
import Pagination from '../components/common/Pagination'
import AsmrDetail from '../components/asmr/AsmrDetail'
import AsmrPopup from '../components/asmr/AsmrPopup'
import { useAsmrPopup } from '../hooks/useAsmrPopup'
import { useMatureConsent } from '../hooks/useMatureConsent'
import AsmrPlayer from '../components/asmr/AsmrPlayer'
import { useAsmrBrowse, useAsmrFilters, useAsmrWork } from '../hooks/useAsmr'
import type { AsmrFilters } from '../hooks/useAsmr'
import { useToggleAsmrBookmark, asmrLibraryId, useAsmrLibraryCheck } from '../hooks/useAsmrLibrary'
import { asmrWorkId, isAsmrAdult } from '../lib/asmr'
import { useTranslate } from '../hooks/useTranslate'
import { useProviders } from '../hooks/useProviders'
import type { AsmrTrack, AsmrWork } from '../hooks/useAsmr'
import styles from '../components/asmr/Asmr.module.css'
import pageStyles from '../components/common/page.module.css'

const DEFAULT_FILTERS: AsmrFilters = {
  sortGroups: [{ label: 'Sort', options: [{ value: 'latest', label: 'Latest' }] }],
  ratingOptions: [
    { value: '', label: 'All' },
    { value: 'sfw', label: 'SFW' },
  ],
  safeRatingOptions: [{ value: 'sfw', label: 'SFW' }],
  ratingLabel: 'Type',
}

const Asmr: React.FC = () => {
  const { rj: rjParam } = useParams<{ rj: string }>()
  const navigate = useNavigate()
  const [searchParams, setSearchParams] = useSearchParams()
  const { hasConsent } = useMatureConsent()
  const { options: serverProviders } = useProviders()
  const asmrProviders = useMemo(
    () => [
      { value: '', label: 'Auto' },
      ...serverProviders
        .filter((o) => o.kind === 'asmr')
        .map((o) => ({ value: o.id, label: o.label })),
    ],
    [serverProviders]
  )
  const [provider, setProvider] = useState(
    () =>
      searchParams.get('provider') ?? profileStorage.getItem('asmrPreferredProvider') ?? 'jasmrnet'
  )
  const [queryInput, setQueryInput] = useState(() => searchParams.get('q') || '')
  const [query, setQuery] = useState(() => searchParams.get('q') || '')
  const [sort, setSort] = useState('latest')
  const [rating, setRating] = useState('sfw')
  const [page, setPage] = useState(1)
  const [selectedWork, setSelectedWork] = useState<AsmrWork | null>(null)
  const [player, setPlayer] = useState<{
    work: AsmrWork
    tracks: AsmrTrack[]
    index: number
  } | null>(null)
  const [playerExpanded, setPlayerExpanded] = useState(true)
  const [translateEN, setTranslateEN] = useState(
    () => profileStorage.getItem('asmrTranslateEN') === 'true'
  )
  const { toggle: toggleBookmark, bookmarkedIds } = useToggleAsmrBookmark()
  const { popup, openPopup, scheduleClose, cancelClose, closePopup } = useAsmrPopup()

  useEffect(() => {
    profileStorage.setItem('asmrTranslateEN', String(translateEN))
  }, [translateEN])

  const showMature = hasConsent

  const activeRating = showMature ? rating : 'sfw'
  const { data, isLoading, isError, isFetching } = useAsmrBrowse(
    query,
    page,
    sort,
    activeRating,
    provider
  )
  const effectiveProvider = provider || data?.provider || ''
  const { data: filtersData } = useAsmrFilters(effectiveProvider)
  const ui = filtersData || DEFAULT_FILTERS
  const typeOptions = showMature ? ui.ratingOptions : ui.safeRatingOptions

  useEffect(() => {
    const sortOk = ui.sortGroups.some((g) => g.options.some((o) => o.value === sort))
    if (!sortOk) setSort(ui.sortGroups[0]?.options[0]?.value || 'latest')
    const ratingOk = typeOptions.some((o) => o.value === rating)
    if (!ratingOk) setRating(showMature ? '' : ui.safeRatingOptions[0]?.value || 'sfw')
  }, [ui, showMature, sort, rating, typeOptions])
  const shows = React.useMemo(() => data?.shows ?? [], [data?.shows])
  const hasNext = data?.hasNext ?? false
  const { data: paramLibrary } = useAsmrLibraryCheck(
    rjParam ? asmrLibraryId(rjParam.toUpperCase()) : undefined
  )

  useEffect(() => {
    if (!rjParam) {
      if (selectedWork && !player) setSelectedWork(null)
      return
    }
    const rjUpper = rjParam.toUpperCase()
    if (
      player &&
      (player.work.id?.toUpperCase() === rjUpper || player.work._id?.toUpperCase() === rjUpper)
    ) {
      if (selectedWork) setSelectedWork(null)
      return
    }
    const found = shows.find((w) => (w.id || w._id)?.toUpperCase() === rjUpper)
    if (found) {
      if (!selectedWork || (selectedWork.id || selectedWork._id) !== (found.id || found._id)) {
        setSelectedWork(found)
      }
    } else {
      const name = paramLibrary?.title || rjUpper
      const thumbnail = paramLibrary?.thumbnail || undefined
      if (
        !selectedWork ||
        (selectedWork.id || selectedWork._id)?.toUpperCase() !== rjUpper ||
        selectedWork.name !== name ||
        selectedWork.thumbnail !== thumbnail
      ) {
        setSelectedWork({ _id: rjUpper, id: rjUpper, name, thumbnail } as AsmrWork)
      }
    }
  }, [rjParam, shows, player, selectedWork, paramLibrary])

  const handleCloseDetail = useCallback(() => {
    navigate('/asmr')
  }, [navigate])

  useEffect(() => {
    if (!rjParam && player) setPlayer(null)
  }, [rjParam, player])

  const { data: playerDetail } = useAsmrWork(
    player ? player.work.id || null : null,
    provider || data?.provider || ''
  )
  const playerImages = player
    ? [player.work.thumbnail, ...(playerDetail?.images || [])].filter(Boolean)
    : []

  const translateTexts = [
    ...shows.map((w) => w.name),
    selectedWork?.name || '',
    player?.work.name || '',
    ...(playerDetail?.chapters?.map((c) => c.label) || []),
  ].filter(Boolean) as string[]
  const { t: tAsmr } = useTranslate(translateTexts, translateEN)

  useEffect(() => {
    const raw = player
      ? player.work.name
      : selectedWork
        ? selectedWork.name
        : rjParam
          ? rjParam.toUpperCase()
          : ''
    const display = raw ? (translateEN ? tAsmr(raw) : raw) : ''
    const title = display ? `${display} - dango` : 'dango'
    document.title = title
    try {
      window.history.replaceState(window.history.state, title, window.location.href)
    } catch {
      // ignore
    }
  }, [selectedWork, player, rjParam, translateEN, tAsmr])

  const handleSearch = (e: React.FormEvent) => {
    e.preventDefault()
    setQuery(queryInput)
    setPage(1)
    const next = new URLSearchParams(searchParams)
    if (queryInput.trim()) next.set('q', queryInput.trim())
    else next.delete('q')
    next.delete('page')
    setSearchParams(next, { replace: true })
  }

  useEffect(() => {
    const q = searchParams.get('q') || ''
    setQueryInput((prev) => (prev === q ? prev : q))
    setQuery((prev) => (prev === q ? prev : q))
    setPage(1)
  }, [searchParams])

  const handlePlay = useCallback((work: AsmrWork, tracks: AsmrTrack[], index: number) => {
    setSelectedWork(null)
    setPlayerExpanded(true)
    setPlayer({ work, tracks, index })
  }, [])

  return (
    <div className={`${pageStyles.page} ${player ? pageStyles.pageWithPlayer : ''}`}>
      {!(player && playerExpanded) && (
        <>
          <header className={pageStyles.header}>
            <h1 className={pageStyles.pageTitle}>
              <Icon name="headphones" /> ASMR
            </h1>

            <form className={pageStyles.searchForm} onSubmit={handleSearch}>
              <input
                className={pageStyles.searchInput}
                type="text"
                value={queryInput}
                onChange={(e) => setQueryInput(e.currentTarget.value)}
                placeholder="Search works, circles, CV… (-word excludes)"
                aria-label="Search ASMR works"
              />
              <button className={pageStyles.searchBtn} type="submit" aria-label="Search">
                <Icon name="search" />
              </button>
            </form>
          </header>

          <div className={styles.filterBar}>
            <label className={styles.filterLabel} htmlFor="asmr-provider">
              Provider
            </label>
            <select
              id="asmr-provider"
              className={styles.sortSelect}
              value={provider}
              onChange={(e) => {
                const next = e.currentTarget.value
                setProvider(next)
                profileStorage.setItem('asmrPreferredProvider', next)
                setPage(1)
              }}
            >
              {asmrProviders.map((p) => (
                <option key={p.value || 'auto'} value={p.value}>
                  {p.label}
                </option>
              ))}
            </select>

            <label className={styles.filterLabel} htmlFor="asmr-sort">
              Sort
            </label>
            <select
              id="asmr-sort"
              className={styles.sortSelect}
              value={sort}
              onChange={(e) => {
                setSort(e.currentTarget.value)
                setPage(1)
              }}
            >
              {ui.sortGroups.map((group) => (
                <optgroup key={group.label} label={group.label}>
                  {group.options.map((opt) => (
                    <option key={opt.value} value={opt.value}>
                      {opt.label}
                    </option>
                  ))}
                </optgroup>
              ))}
            </select>

            <label className={styles.filterLabel} htmlFor="asmr-rating">
              {ui.ratingLabel || 'Type'}
            </label>
            <select
              id="asmr-rating"
              className={styles.sortSelect}
              value={rating}
              onChange={(e) => {
                setRating(e.currentTarget.value)
                setPage(1)
              }}
            >
              {typeOptions.map((opt) => (
                <option key={opt.value} value={opt.value}>
                  {opt.label}
                </option>
              ))}
            </select>

            <div className={styles.filterTogglesGroup}>
              <div className={styles.translateToggleWrap}>
                <span className={styles.filterLabel}>JP</span>
                <ToggleSwitch
                  id="asmr-translate-toggle"
                  isChecked={translateEN}
                  onChange={(e) => setTranslateEN(e.currentTarget.checked)}
                />
                <span className={styles.filterLabel}>EN</span>
              </div>
            </div>
          </div>

          {isError ? (
            <p className={styles.statusMsg}>Failed to load works. Please try again.</p>
          ) : isLoading && shows.length === 0 ? (
            <div className={styles.grid} aria-hidden>
              {Array.from({ length: 12 }).map((_, i) => (
                <div key={i} className={styles.skeletonCard}>
                  <div className={`${styles.skeletonThumb} ${styles.shimmer}`} />
                  <div
                    className={`${styles.skeletonLine} ${styles.shimmer}`}
                    style={{ width: '88%' }}
                  />
                  <div
                    className={`${styles.skeletonLine} ${styles.shimmer}`}
                    style={{ width: '55%' }}
                  />
                </div>
              ))}
            </div>
          ) : shows.length === 0 ? (
            <p className={styles.statusMsg}>No works found.</p>
          ) : (
            <>
              <div className={`${styles.grid} ${isFetching ? styles.fetching : ''}`}>
                {shows.map((work) => {
                  const displayWork = translateEN ? { ...work, name: tAsmr(work.name) } : work
                  const rj = asmrWorkId(work)
                  const libId = asmrLibraryId(rj)
                  const bookmarked = bookmarkedIds.has(libId)
                  const listenTarget = `/asmr/${encodeURIComponent(rj)}`
                  return (
                    <div key={work._id || work.id} className={styles.asmrCardWrap}>
                      <MediaCard
                        item={{
                          id: libId,
                          title: displayWork.name,
                          thumbnail: work.thumbnail || '',
                          typeBadge: rj || undefined,
                          isAdult: isAsmrAdult(work),
                        }}
                        linkTo={listenTarget}
                        hoverIcon="info"
                        layout="horizontal"
                        showInfoButton
                        display={{
                          elements: {
                            poster: { typeBadge: true, chapterBadge: false, adultBadge: true },
                            info: { title: true, mobileBadges: true, progress: false, meta: false },
                          },
                        }}
                        onOpenDetails={(rect) =>
                          openPopup(rect, {
                            rjCode: rj,
                            title: displayWork.name,
                            thumbnail: work.thumbnail || '',
                            isAdult: isAsmrAdult(work),
                            rating: work.rating,
                            listenTarget,
                          })
                        }
                        onPopupHoverIntent={(inside) => (inside ? cancelClose() : scheduleClose())}
                        rawThumbnail
                      />
                      <button
                        className={`${styles.bookmarkBtn} ${bookmarked ? styles.bookmarked : ''}`}
                        onClick={(e) => {
                          e.preventDefault()
                          e.stopPropagation()
                          toggleBookmark({
                            rjCode: rj,
                            title: work.name,
                            thumbnail: work.thumbnail || '',
                            isAdult: isAsmrAdult(work),
                          })
                        }}
                        title={bookmarked ? 'Remove from listening list' : 'Add to listening list'}
                        aria-label={
                          bookmarked ? 'Remove from listening list' : 'Add to listening list'
                        }
                        aria-pressed={bookmarked}
                      >
                        <Icon name={bookmarked ? 'check' : 'plus'} size={12} />
                      </button>
                    </div>
                  )
                })}
              </div>

              <div className={styles.pagination}>
                <Pagination
                  page={page}
                  canGoNext={hasNext}
                  onChange={(next) => setPage(next)}
                  variant="labeled"
                />
              </div>
            </>
          )}
        </>
      )}

      {selectedWork && (
        <AsmrDetail
          work={selectedWork}
          onClose={handleCloseDetail}
          onPlay={handlePlay}
          t={tAsmr}
          provider={provider || data?.provider || ''}
        />
      )}

      {popup && (
        <AsmrPopup
          data={popup.data}
          anchorRect={popup.rect}
          provider={provider || data?.provider || ''}
          bookmarked={bookmarkedIds.has(asmrLibraryId(popup.data.rjCode))}
          onToggleBookmark={() =>
            toggleBookmark({
              rjCode: popup.data.rjCode,
              title: popup.data.title,
              thumbnail: popup.data.thumbnail || '',
              isAdult: popup.data.isAdult,
            })
          }
          onMouseEnter={cancelClose}
          onMouseLeave={scheduleClose}
          onRequestClose={closePopup}
        />
      )}

      {player && (
        <AsmrPlayer
          title={player.work.name}
          images={playerImages as string[]}
          chapters={playerDetail?.chapters || []}
          tracks={player.tracks}
          trackIndex={player.index}
          expanded={playerExpanded}
          isAdult={!!player.work.isAdult}
          rjCode={player.work.id || player.work._id}
          t={tAsmr}
          onTrackChange={(index) => setPlayer((p) => (p ? { ...p, index } : p))}
          onExpandedChange={setPlayerExpanded}
          onClose={() => {
            setPlayer(null)
            setPlayerExpanded(true)
            if (rjParam) navigate('/asmr')
          }}
        />
      )}
    </div>
  )
}

export default Asmr
