import React, { useCallback, useEffect, useMemo } from 'react'
import MediaSection from '../common/MediaSection'
import OptionTabs from '../common/OptionTabs'
import sectionStyles from '../common/MediaSection.module.css'
import MediaCard from '../common/MediaCard'
import MangaPopup from './MangaPopup'
import {
  useInfiniteMangaBrowse,
  useMangaFilters,
  mangaCoverSrc,
  getMangaPreferredProvider,
} from '../../hooks/useManga'
import { useToggleMangaBookmark, mangaLibraryId } from '../../hooks/useMangaLibrary'
import { useMangaPopup } from '../../hooks/useMangaPopup'
import { useProviders } from '../../hooks/useProviders'
import { useMatureConsent } from '../../hooks/useMatureConsent'
import { useLocalStorage } from '../../hooks/useLocalStorage'
import { isMangaAdult, mangaNameVariants } from '../../lib/manga'

const DEFAULT_SORT_OPTIONS = [
  { value: 'latest', label: 'Latest' },
  { value: 'popular', label: 'Popular' },
  { value: 'followed', label: 'Most Followed' },
  { value: 'rating', label: 'Top Rated' },
]

const MangaDiscoverRail: React.FC<{
  title: string
  eyebrow: string
  sort: string
  mature: boolean
  headerActions?: React.ReactNode
}> = ({ title, eyebrow, sort, mature, headerActions }) => {
  const { toggle, bookmarkedIds } = useToggleMangaBookmark()
  const { popup, openPopup, scheduleClose, cancelClose, closePopup } = useMangaPopup()

  const { data, isLoading, fetchNextPage, hasNextPage, isFetchingNextPage } =
    useInfiniteMangaBrowse({
      provider: getMangaPreferredProvider(),
      query: '',
      sort,
      status: '',
      type: '',
      rating: mature ? 'safe,suggestive,erotica,pornographic' : 'safe',
      mature,
    })
  const items = useMemo(() => data?.pages.flatMap((page) => page.items) ?? [], [data])

  const handleReachThreshold = useCallback(() => {
    if (hasNextPage && !isFetchingNextPage && !isLoading) {
      fetchNextPage()
    }
  }, [hasNextPage, isFetchingNextPage, isLoading, fetchNextPage])

  return (
    <>
      <MediaSection
        title={title}
        eyebrow={eyebrow}
        loading={isLoading}
        carousel
        itemCount={items.length}
        headerActions={headerActions}
        onReachThreshold={handleReachThreshold}
        isFetchingNextPage={isFetchingNextPage}
        loadingSkeleton={<div className="skeleton" style={{ aspectRatio: '3 / 4' }} />}
        skeletonCount={7}
      >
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
              linkTo={`/manga/${item.provider}/${encodeURIComponent(item.id)}`}
              hoverIcon="info"
              showInfoButton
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
                  readTarget: `/manga/${item.provider}/${encodeURIComponent(item.id)}`,
                  mature,
                })
              }
              onPopupHoverIntent={(inside) => (inside ? cancelClose() : scheduleClose())}
              rawThumbnail
            />
          )
        })}
      </MediaSection>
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
    </>
  )
}

const MangaDiscover: React.FC = () => {
  const { options } = useProviders()
  const hasProviders = useMemo(() => options.some((o) => o.kind === 'manga'), [options])
  const { hasConsent } = useMatureConsent()
  const [discoverTab, setDiscoverTab] = useLocalStorage<'latest' | 'trending'>(
    'manga_discover_tab',
    'latest'
  )
  const [trendingSort, setTrendingSort] = useLocalStorage<string>('manga_trending_sort', 'popular')
  const preferred = getMangaPreferredProvider()
  const { data: filtersData } = useMangaFilters(preferred)
  const sortOptions = useMemo(() => filtersData?.sortOptions ?? DEFAULT_SORT_OPTIONS, [filtersData])
  const trendingTabs = useMemo(() => sortOptions.filter((o) => o.value !== 'latest'), [sortOptions])
  const showLatest = sortOptions.some((o) => o.value === 'latest')

  useEffect(() => {
    if (
      filtersData &&
      trendingTabs.length > 0 &&
      !trendingTabs.some((o) => o.value === trendingSort)
    )
      setTrendingSort(trendingTabs[0].value)
  }, [filtersData, trendingTabs, trendingSort, setTrendingSort])

  if (!hasProviders) return null

  const effectiveTab =
    discoverTab === 'trending' && trendingTabs.length === 0 ? 'latest' : discoverTab
  const tabs = [
    ...(showLatest ? [{ value: 'latest' as const, label: 'Latest Releases' }] : []),
    ...(trendingTabs.length > 0 ? [{ value: 'trending' as const, label: 'Trending' }] : []),
  ]

  return (
    <>
      <OptionTabs
        ariaLabel="Discover manga"
        options={tabs}
        value={effectiveTab}
        onChange={setDiscoverTab}
      />
      {effectiveTab === 'latest' ? (
        <MangaDiscoverRail
          title="Latest Releases"
          eyebrow="Fresh chapters"
          sort="latest"
          mature={hasConsent}
        />
      ) : (
        <MangaDiscoverRail
          title="Trending"
          eyebrow="Discover"
          sort={trendingSort}
          mature={hasConsent}
          headerActions={
            trendingTabs.length > 1 ? (
              <select
                className={sectionStyles['header-select']}
                value={trendingSort}
                onChange={(e) => setTrendingSort(e.currentTarget.value)}
                aria-label="Trending sort"
              >
                {trendingTabs.map((opt) => (
                  <option key={opt.value} value={opt.value}>
                    {opt.label}
                  </option>
                ))}
              </select>
            ) : undefined
          }
        />
      )}
    </>
  )
}

export default MangaDiscover
