import { profileStorage } from '../lib/profileStorage'
import React, { useEffect, useMemo, useCallback, useRef, useState } from 'react'
import { useQueryClient, useMutation } from '@tanstack/react-query'
import Pagination from '../components/common/Pagination'
import AnimeSection from '../components/anime/AnimeSection'
import TrendingList from '../components/anime/TrendingList'
import LatestReleasesList from '../components/anime/LatestReleasesList'
import Schedule from '../components/anime/Schedule'
import AnimeCard from '../components/anime/AnimeCard'
import SkeletonGrid from '../components/common/SkeletonGrid'
import SpotlightBanner from '../components/anime/SpotlightBanner'
import { SpotlightSkeleton } from '../components/common/SpotlightBanner'
import HomeEmptyState from '../components/common/HomeEmptyState'
import ResetProgressModal from '../components/common/ResetProgressModal'
import SectionSelect from '../components/common/SectionSelect'
import QueueRail from '../components/player/QueueRail'
import {
  usePaginatedCurrentSeason,
  useAllContinueWatching,
  useRemoveFromWatchlist,
  useSpotlightBanners,
  useQueue,
  useRemoveFromQueue,
  useClearQueue,
  useReorderQueue,
  useThisWeekSchedule,
} from '../hooks/useAnimeData'
import type { SpotlightSource } from '../hooks/useAnimeData'
import { useTitlePreference } from '../contexts/TitlePreferenceContext'
import type { AnimeShow } from '../types/player'
import { useContentType, type ContentType } from '../contexts/ContentTypeContext'
import OptionTabs, { type TabOption } from '../components/common/OptionTabs'
import MangaHome from '../components/manga/MangaHome'
import TvHome from '../components/tv/TvHome'
import AsmrHome from '../components/asmr/AsmrHome'
import TvSpotlightBanner from '../components/tv/TvSpotlightBanner'
import MangaSpotlightBanner from '../components/manga/MangaSpotlightBanner'
import AsmrSpotlightBanner from '../components/asmr/AsmrSpotlightBanner'
import { useTvTrending } from '../hooks/useTv'
import { useMangaTrending, getMangaPreferredProvider } from '../hooks/useManga'
import { useAsmrSpotlight } from '../hooks/useAsmr'
import { useTRPC } from '../lib/trpc'
import styles from './Home.module.css'
import { qk } from '../lib/queryKeys'

type ActiveTab = 'latest' | 'season' | 'popular' | 'week'

const CONTENT_OPTIONS: TabOption<ContentType>[] = [
  { value: 'anime', label: 'Anime', icon: 'play' },
  { value: 'manga', label: 'Manga', icon: 'book' },
  { value: 'asmr', label: 'ASMR', icon: 'headphones' },
  { value: 'tv', label: 'TV & Movies', icon: 'tv' },
]

const Home: React.FC = () => {
  const queryClient = useQueryClient()
  const trpc = useTRPC()
  const [page, setPage] = React.useState(1)
  const [activeTab, setActiveTab] = useState<ActiveTab>(() => {
    return (profileStorage.getItem('home_activeTab') as ActiveTab) || 'latest'
  })
  const [seasonFormat, setSeasonFormat] = useState(() => {
    return profileStorage.getItem('season_format') || 'TV'
  })
  const [spotlightSource, setSpotlightSource] = useState<SpotlightSource>(() => {
    return (profileStorage.getItem('spotlight_source') as SpotlightSource) || 'trending'
  })
  const seasonalRef = useRef<HTMLDivElement>(null)

  const { data: nextPageData } = usePaginatedCurrentSeason(
    page + 1,
    seasonFormat,
    activeTab === 'season'
  )

  const { titlePreference } = useTitlePreference()
  const { contentType, setContentType } = useContentType()
  const [itemToRemove, setItemToRemove] = React.useState<{ id: string; name: string } | null>(null)
  const removeWatchlistMutation = useRemoveFromWatchlist()
  const { data: queueData = [] } = useQueue()

  const removeQueue = useRemoveFromQueue()
  const clearQueue = useClearQueue()
  const reorderQueue = useReorderQueue()

  useEffect(() => {
    document.title = 'Home - dango'
  }, [])

  const { data: thisWeekList, isLoading: loadingThisWeek } = useThisWeekSchedule()

  useEffect(() => {
    profileStorage.setItem('home_activeTab', activeTab)
  }, [activeTab])

  useEffect(() => {
    profileStorage.setItem('season_format', seasonFormat)
    setPage(1)
  }, [seasonFormat])

  useEffect(() => {
    profileStorage.setItem('spotlight_source', spotlightSource)
  }, [spotlightSource])

  useEffect(() => {
    if (thisWeekList !== undefined && thisWeekList.length === 0 && activeTab === 'week') {
      setActiveTab('latest')
    }
  }, [thisWeekList, activeTab])

  const {
    data: continueWatchingInfinite,
    isLoading: loadingContinueWatching,
    fetchNextPage: fetchMoreContinueWatching,
    hasNextPage: hasMoreContinueWatching,
    isFetchingNextPage: fetchingMoreContinueWatching,
  } = useAllContinueWatching()

  const handleReachContinueWatchingThreshold = useCallback(() => {
    if (hasMoreContinueWatching && !fetchingMoreContinueWatching && !loadingContinueWatching) {
      fetchMoreContinueWatching()
    }
  }, [
    hasMoreContinueWatching,
    fetchingMoreContinueWatching,
    loadingContinueWatching,
    fetchMoreContinueWatching,
  ])

  const { data: spotlightAnime, isLoading: loadingSpotlight } = useSpotlightBanners(
    spotlightSource,
    contentType === 'anime'
  )
  const { data: tvTrending, isLoading: loadingTvSpotlight } = useTvTrending(
    'all',
    'week',
    1,
    contentType === 'tv'
  )
  const { data: asmrSpotlight, isLoading: loadingAsmrSpotlight } = useAsmrSpotlight(
    contentType === 'asmr',
    profileStorage.getItem('asmrPreferredProvider') ?? 'jasmrnet'
  )
  const { data: mangaTrending, isLoading: loadingMangaSpotlight } = useMangaTrending(
    getMangaPreferredProvider()
  )
  const cwList = useMemo(() => continueWatchingInfinite?.pages || [], [continueWatchingInfinite])

  const { data: currentSeason, isLoading: loadingSeason } = usePaginatedCurrentSeason(
    page,
    seasonFormat,
    activeTab === 'season'
  )
  const seasonLimit = 14

  const canGoNext =
    currentSeason && currentSeason.length >= seasonLimit && nextPageData && nextPageData.length > 0

  const removeCw = useMutation(
    trpc.continueWatching.remove.mutationOptions({
      onSuccess: async () => {
        void queryClient.invalidateQueries(trpc.continueWatching.pathFilter())
        await queryClient.invalidateQueries({ queryKey: [qk.continueWatching] })
        if (hasMoreContinueWatching && cwList.length - 1 < 14) {
          fetchMoreContinueWatching()
        }
      },
    })
  )

  const handleRemove = useCallback(
    (id: string) => {
      const show = cwList?.find((s) => String(s.id) === String(id))
      if (show) {
        const displayTitle = (show[titlePreference as keyof typeof show] as string) || show.name
        setItemToRemove({ id, name: displayTitle })
      }
    },
    [cwList, titlePreference]
  )

  const tabs: { key: ActiveTab; label: string }[] = [
    { key: 'latest', label: 'Latest Releases' },
    { key: 'season', label: 'Current Season' },
    { key: 'popular', label: 'Trending' },
  ]

  const hasThisWeek = thisWeekList !== undefined && thisWeekList.length > 0
  const tabsWithWeek = hasThisWeek
    ? [{ key: 'week' as ActiveTab, label: 'This Week' }, ...tabs]
    : tabs

  const displayTab = activeTab === 'week' && !hasThisWeek ? 'latest' : activeTab

  const renderTabContent = () => {
    switch (displayTab) {
      case 'latest':
        return <LatestReleasesList eyebrow="Fresh episodes" />
      case 'season':
        return (
          <section className={styles.seasonSection}>
            <div className={styles['section-header']} ref={seasonalRef}>
              <div className={styles['title-wrapper']}>
                <div className="title-stack">
                  <div className="section-eyebrow">This season</div>
                  <div className="section-title" style={{ marginBottom: 0 }}>
                    Current Season
                  </div>
                </div>
              </div>
              <div style={{ display: 'flex', gap: '8px', alignItems: 'center' }}>
                <SectionSelect
                  ariaLabel="Season format"
                  width={90}
                  value={seasonFormat}
                  onChange={setSeasonFormat}
                  options={[
                    { value: 'TV', label: 'TV' },
                    { value: 'ONA', label: 'ONA' },
                    { value: 'OVA', label: 'OVA' },
                    { value: 'MOVIE', label: 'Movie' },
                    { value: 'ALL', label: 'All' },
                    { value: 'ADULT', label: 'Mature' },
                  ]}
                />
                <div className={styles['pagination-controls']}>
                  <Pagination
                    page={page}
                    canGoNext={canGoNext}
                    onChange={(p) => {
                      setPage(p)
                      if (seasonalRef.current) {
                        const y =
                          seasonalRef.current.getBoundingClientRect().top + window.scrollY - 120
                        window.scrollTo({ top: y, behavior: 'smooth' })
                      }
                    }}
                    isLoading={loadingSeason}
                  />
                </div>
              </div>
            </div>

            <div
              className={`grid-container ${styles.seasonGrid}`}
              style={{
                minHeight: '300px',
                alignContent: 'start',
              }}
            >
              {loadingSeason ? (
                <SkeletonGrid count={seasonLimit} />
              ) : (
                currentSeason
                  ?.slice(0, seasonLimit)
                  .map((anime) => <AnimeCard key={anime._id} anime={anime} />)
              )}
            </div>
          </section>
        )
      case 'popular':
        return <TrendingList title="Trending" eyebrow="Discover" />
      case 'week':
        return (
          <AnimeSection
            title="This Week"
            eyebrow="Aired this week"
            animeList={(thisWeekList || []) as AnimeShow[]}
            continueWatching={false}
            episodeBadge
            carousel
            loading={loadingThisWeek}
          />
        )
      default:
        return null
    }
  }

  return (
    <div style={{ paddingBottom: '2rem' }}>
      {contentType === 'anime' &&
        (loadingSpotlight && !spotlightAnime?.length ? (
          <SpotlightSkeleton />
        ) : (
          spotlightAnime &&
          spotlightAnime.length > 0 && (
            <SpotlightBanner
              animeList={spotlightAnime}
              source={spotlightSource}
              onSourceChange={setSpotlightSource}
            />
          )
        ))}

      {contentType === 'tv' &&
        (loadingTvSpotlight && !tvTrending?.results?.length ? (
          <SpotlightSkeleton />
        ) : (
          tvTrending?.results &&
          tvTrending.results.length > 0 && <TvSpotlightBanner items={tvTrending.results} />
        ))}

      {contentType === 'manga' &&
        (loadingMangaSpotlight && !mangaTrending?.length ? (
          <SpotlightSkeleton />
        ) : (
          mangaTrending &&
          mangaTrending.length > 0 && <MangaSpotlightBanner mangaList={mangaTrending} />
        ))}

      {contentType === 'asmr' &&
        (loadingAsmrSpotlight && !asmrSpotlight?.length ? (
          <SpotlightSkeleton />
        ) : (
          asmrSpotlight && asmrSpotlight.length > 0 && <AsmrSpotlightBanner works={asmrSpotlight} />
        ))}

      <nav className={styles['content-type-nav']} aria-label="Browse content">
        <OptionTabs
          ariaLabel="Content type"
          variant="underline"
          options={CONTENT_OPTIONS}
          value={contentType}
          onChange={setContentType}
        />
      </nav>

      {contentType === 'manga' ? (
        <MangaHome />
      ) : contentType === 'tv' ? (
        <TvHome />
      ) : contentType === 'asmr' ? (
        <AsmrHome />
      ) : (
        <>
          <AnimeSection
            title="Continue Watching"
            eyebrow="Pick up where you left off"
            titleLink="/watchlist/Continue Watching"
            animeList={cwList}
            continueWatching
            carousel
            collapsible
            defaultExpanded={cwList.length > 0}
            onRemove={handleRemove}
            loading={loadingContinueWatching}
            onReachThreshold={handleReachContinueWatchingThreshold}
            scrollThreshold={0.7}
            isFetchingNextPage={fetchingMoreContinueWatching}
            emptyState={
              <HomeEmptyState
                icon="history"
                text="You haven't watched anything yet. Start exploring and watch something first!"
                actionLabel="Explore Trending"
                onAction={() => setActiveTab('popular')}
              />
            }
          />

          <QueueRail
            title="Queue"
            eyebrow="Up next"
            items={queueData}
            onRemove={(item) =>
              removeQueue.mutate({ showId: item.showId, episodeNumber: item.episodeNumber })
            }
            showClearAll
            onClear={() => clearQueue.mutate()}
            onReorder={(items) =>
              reorderQueue.mutate(
                items.map((item) => ({
                  id: item.id,
                  showId: item.showId,
                  episodeNumber: item.episodeNumber,
                }))
              )
            }
          />

          <OptionTabs
            ariaLabel="Browse anime"
            variant="dango"
            options={tabsWithWeek.map((tab) => ({ value: tab.key, label: tab.label }))}
            value={displayTab}
            onChange={setActiveTab}
          />

          <div>{renderTabContent()}</div>

          <Schedule eyebrow="Never miss an episode" />

          <ResetProgressModal
            isOpen={!!itemToRemove}
            itemName={itemToRemove?.name}
            progressKind="watch"
            listLabel="my watchlist"
            onClose={() => {
              setItemToRemove(null)
            }}
            onConfirm={(alsoRemove) => {
              if (!itemToRemove) return
              removeCw.mutate({ showId: itemToRemove.id })
              if (alsoRemove) removeWatchlistMutation.mutate({ id: itemToRemove.id })
            }}
          />
        </>
      )}
    </div>
  )
}

export default Home
