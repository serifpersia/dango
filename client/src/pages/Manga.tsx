import React, { useCallback, useEffect, useMemo, useState } from 'react'
import { useSearchParams, Navigate } from 'react-router'
import Icon from '../components/common/Icon'
import ErrorMessage from '../components/common/ErrorMessage'
import MediaCard from '../components/common/MediaCard'
import Pagination from '../components/common/Pagination'
import MangaPopup from '../components/manga/MangaPopup'
import { useMatureConsent } from '../hooks/useMatureConsent'
import { isMangaAdult, mangaNameVariants } from '../lib/manga'
import {
  useMangaBrowse,
  useMangaFilters,
  mangaCoverSrc,
  type MangaCard as MangaCardType,
  type MangaFilters,
  type MangaProviderName,
} from '../hooks/useManga'
import { useToggleMangaBookmark, mangaLibraryId } from '../hooks/useMangaLibrary'
import { useMangaPopup } from '../hooks/useMangaPopup'
import { useProviders } from '../hooks/useProviders'
import { hideVirtualKeyboard } from '../hooks/useVirtualKeyboard'
import { profileStorage } from '../lib/profileStorage'
import styles from '../components/manga/Manga.module.css'
import pageStyles from '../components/common/page.module.css'

const DEFAULT_FILTERS: MangaFilters = {
  sortOptions: [
    { value: 'popular', label: 'Popular' },
    { value: 'latest', label: 'Latest' },
    { value: 'rating', label: 'Top Rated' },
    { value: 'followed', label: 'Most Followed' },
  ],
  statusOptions: [
    { value: '', label: 'Any Status' },
    { value: 'ongoing', label: 'Ongoing' },
    { value: 'completed', label: 'Completed' },
    { value: 'hiatus', label: 'Hiatus' },
    { value: 'cancelled', label: 'Cancelled' },
  ],
  ratingOptions: [
    { value: 'safe', label: 'Safe' },
    { value: 'suggestive', label: 'Suggestive' },
    { value: 'erotica', label: 'Erotica' },
    { value: 'pornographic', label: 'Pornographic' },
  ],
  safeRatingOptions: [{ value: 'safe', label: 'Safe' }],
}

export default function Manga() {
  const [searchParams, setSearchParams] = useSearchParams()
  const { hasConsent } = useMatureConsent()
  const [queryInput, setQueryInput] = useState(searchParams.get('q') || '')

  const {
    options: serverProviders,
    isLoading: providersLoading,
    refetch: refetchProviders,
  } = useProviders()
  const mangaProviders = useMemo(
    () =>
      serverProviders
        .filter((o) => o.kind === 'manga')
        .map((o) => ({ value: o.id, label: o.label })),
    [serverProviders]
  )
  const urlProvider = (searchParams.get('provider') as MangaProviderName) || ''
  const storedProvider = profileStorage.getItem('mangaPreferredProvider') || ''
  const provider =
    urlProvider && mangaProviders.some((p) => p.value === urlProvider)
      ? urlProvider
      : storedProvider && mangaProviders.some((p) => p.value === storedProvider)
        ? storedProvider
        : ''
  const query = searchParams.get('q') || ''
  const page = parseInt(searchParams.get('page') || '1')
  const sort = searchParams.get('sort') || 'popular'
  const status = searchParams.get('status') || ''
  const type = searchParams.get('type') || ''
  const rating = searchParams.get('rating') || 'safe'
  const legacyId = searchParams.get('id') || ''

  useEffect(() => {
    document.title = 'Manga - dango'
  }, [])

  const showMature = hasConsent
  const activeRating = showMature ? rating : 'safe'

  const update = useCallback(
    (patch: Record<string, string>, resetPage = false) => {
      const next = new URLSearchParams(searchParams)
      for (const [k, v] of Object.entries(patch)) {
        if (v) next.set(k, v)
        else next.delete(k)
      }
      if (resetPage) next.delete('page')
      setSearchParams(next)
    },
    [searchParams, setSearchParams]
  )

  const browse = useMangaBrowse({
    provider,
    query,
    page,
    sort,
    status,
    type,
    rating: activeRating,
    mature: showMature,
  })
  const items = (browse.data?.items ?? []) as MangaCardType[]
  const hasNext = browse.data?.hasNext ?? false
  const effectiveProvider = provider || items[0]?.provider || ''
  const { data: filtersData } = useMangaFilters(effectiveProvider)
  const ui = filtersData || DEFAULT_FILTERS
  const ratingOptions = useMemo(
    () => (showMature ? (ui.ratingOptions ?? []) : (ui.safeRatingOptions ?? [])),
    [showMature, ui]
  )

  const { toggle, bookmarkedIds } = useToggleMangaBookmark()
  const { popup, openPopup, scheduleClose, cancelClose, closePopup } = useMangaPopup()

  useEffect(() => {
    setQueryInput(query)
  }, [query])

  useEffect(() => {
    if (!filtersData) return
    if (sort && !ui.sortOptions.some((o) => o.value === sort))
      update({ sort: ui.sortOptions[0]?.value || 'popular' }, true)
    if (status && !ui.statusOptions.some((o) => o.value === status)) update({ status: '' }, true)
    if (type && ui.typeOptions && !ui.typeOptions.some((o) => o.value === type))
      update({ type: '' }, true)
    if (activeRating && !ratingOptions.some((o) => o.value === activeRating))
      update({ rating: ratingOptions[0]?.value || 'safe' }, true)
  }, [filtersData, ui, sort, status, type, activeRating, ratingOptions, update])

  if (legacyId && effectiveProvider) {
    const params = new URLSearchParams()
    if (showMature && rating !== 'safe') params.set('rating', rating)
    const legacyChapter = searchParams.get('chapter') || ''
    if (legacyChapter) params.set('chapter', legacyChapter)
    const querySuffix = params.toString() ? `?${params.toString()}` : ''
    const target = `/manga/${effectiveProvider}/${encodeURIComponent(legacyId)}${legacyChapter ? `/read${querySuffix}` : querySuffix}`
    return <Navigate to={target} replace />
  }

  const handleSearch = (e: React.FormEvent) => {
    e.preventDefault()
    hideVirtualKeyboard()
    update({ q: queryInput }, true)
  }

  const handleSelect = (item: MangaCardType) => {
    const params = new URLSearchParams()
    if (showMature && rating !== 'safe') params.set('rating', rating)
    const suffix = params.toString() ? `?${params.toString()}` : ''
    return `/manga/${item.provider}/${encodeURIComponent(item.id)}${suffix}`
  }

  const statusOptions = ui.statusOptions
  const showTypeSelect = !!ui.typeOptions?.length
  const showRatingSelect = ratingOptions.length > 0

  return (
    <div className={pageStyles.page}>
      <div className={pageStyles.header}>
        <h1 className={pageStyles.pageTitle}>
          <Icon name="book" /> Manga
        </h1>
        <form className={pageStyles.searchForm} onSubmit={handleSearch}>
          <input
            className={pageStyles.searchInput}
            value={queryInput}
            onChange={(e) => setQueryInput(e.currentTarget.value)}
            placeholder="Search manga titles..."
            aria-label="Search manga"
          />
          <button className={pageStyles.searchBtn} type="submit" aria-label="Search">
            <Icon name="search" size={14} />
          </button>
        </form>
        <select
          className={styles.select}
          value={provider}
          disabled={mangaProviders.length === 0}
          onChange={(e) => {
            profileStorage.setItem('mangaPreferredProvider', e.currentTarget.value)
            const next = new URLSearchParams(searchParams)
            next.set('provider', e.currentTarget.value)
            next.delete('page')
            next.delete('id')
            next.delete('chapter')
            next.delete('status')
            next.delete('type')
            setSearchParams(next)
          }}
          aria-label="Manga provider"
        >
          {mangaProviders.length === 0 ? (
            <option value="">
              {providersLoading ? 'Loading providers…' : 'No providers available'}
            </option>
          ) : (
            <>
              <option value="">Auto</option>
              {mangaProviders.map((p) => (
                <option key={p.value} value={p.value}>
                  {p.label}
                </option>
              ))}
            </>
          )}
        </select>
        {mangaProviders.length === 0 && !providersLoading && (
          <button
            className={pageStyles.searchBtn}
            type="button"
            onClick={() => refetchProviders()}
            aria-label="Retry loading providers"
          >
            <Icon name="redo" size={14} />
          </button>
        )}
      </div>

      <div className={styles.filterRow}>
        {ui.sortOptions.length > 0 && (
          <select
            className={styles.select}
            value={sort}
            onChange={(e) => update({ sort: e.currentTarget.value }, true)}
            aria-label="Sort manga"
          >
            {ui.sortOptions.map((o) => (
              <option key={o.value} value={o.value}>
                {o.label}
              </option>
            ))}
          </select>
        )}
        <select
          className={styles.select}
          value={status}
          onChange={(e) => update({ status: e.currentTarget.value }, true)}
          aria-label="Filter by status"
        >
          {statusOptions.map((o) => (
            <option key={o.label} value={o.value}>
              {o.label}
            </option>
          ))}
        </select>
        {showTypeSelect && (
          <select
            className={styles.select}
            value={type}
            onChange={(e) => update({ type: e.currentTarget.value }, true)}
            aria-label="Filter by type"
          >
            {(ui.typeOptions ?? []).map((o) => (
              <option key={o.value} value={o.value}>
                {o.label}
              </option>
            ))}
          </select>
        )}
        {showRatingSelect && (
          <select
            className={styles.select}
            value={activeRating}
            onChange={(e) => update({ rating: e.currentTarget.value }, true)}
            aria-label="Content rating"
          >
            {ratingOptions.map((o) => (
              <option key={o.value} value={o.value}>
                {o.label}
              </option>
            ))}
          </select>
        )}
      </div>

      {browse.isError ? (
        <ErrorMessage message="Failed to load manga. Please try again." />
      ) : browse.isLoading && items.length === 0 ? (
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
      ) : items.length === 0 ? (
        <p className={styles.statusMsg}>No titles found. Try another search or provider.</p>
      ) : (
        <>
          <div className={`${styles.grid} ${browse.isFetching ? styles.fetching : ''}`}>
            {items.map((item) => {
              const libId = mangaLibraryId(item.provider, item.id)
              return (
                <MediaCard
                  key={`${item.provider}-${item.id}`}
                  item={{
                    id: libId,
                    title: item.title,
                    ...mangaNameVariants(item),
                    thumbnail: mangaCoverSrc(item.provider, item.cover),
                    typeBadge: item.type || undefined,
                    chapterBadge: item.latestChapter ? `Ch. ${item.latestChapter}` : null,
                    isAdult: isMangaAdult(item),
                  }}
                  linkTo={handleSelect(item)}
                  hoverIcon="info"
                  display={{
                    elements: {
                      poster: { typeBadge: true, chapterBadge: true, adultBadge: true },
                      info: { title: true, mobileBadges: true, progress: false, meta: false },
                    },
                  }}
                  onOpenDetails={(rect) =>
                    openPopup(rect, {
                      provider: item.provider,
                      mangaId: item.id,
                      title: item.title,
                      altTitle: item.altTitle,
                      cover: item.cover,
                      contentRating: item.contentRating,
                      readTarget: handleSelect(item),
                      rating: activeRating,
                      mature: showMature,
                    })
                  }
                  onPopupHoverIntent={(inside) => (inside ? cancelClose() : scheduleClose())}
                  rawThumbnail
                />
              )
            })}
          </div>
          <Pagination
            page={page}
            canGoNext={hasNext}
            onChange={(next) => update({ page: String(next) })}
            variant="labeled"
          />
        </>
      )}

      {popup && (
        <MangaPopup
          data={popup.data}
          anchorRect={popup.rect}
          bookmarked={bookmarkedIds.has(mangaLibraryId(popup.data.provider, popup.data.mangaId))}
          onToggleBookmark={() =>
            toggle({
              id: popup.data.mangaId,
              provider: popup.data.provider,
              title: popup.data.title,
              cover: popup.data.cover,
              altTitle: popup.data.altTitle ?? undefined,
              contentRating: popup.data.contentRating,
            })
          }
          onMouseEnter={cancelClose}
          onMouseLeave={scheduleClose}
          onRequestClose={closePopup}
        />
      )}
    </div>
  )
}
