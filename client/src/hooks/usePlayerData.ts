import { useEffect, useCallback, useReducer, useMemo, useRef } from 'react'
import { useQuery, useMutation, useQueryClient } from '@tanstack/react-query'
import toast from 'react-hot-toast'
import type {
  DetailedShowMeta,
  VideoSource,
  VideoLink,
  SkipInterval,
  PlayerState,
} from '../types/player'
import {
  playerReducer,
  createInitialState,
  loadPreferredProvider,
  type Action,
} from '../reducers/playerReducer'
import { trpcClient, useTRPC } from '../lib/trpc'
import { normalizeScore } from '../lib/utils'
import { useShowMeta } from './useShowMeta'
import { useProviders } from './useProviders'
import { qk } from '../lib/queryKeys'
import { isProgressCompleted } from '../lib/playbackCompletion'
import type { WatchSelection } from '../lib/watchAlong'

interface UsePlayerDataReturn {
  state: PlayerState
  dispatch: React.Dispatch<Action>
  toggleWatchlist: () => Promise<void>
  moveToCompleted: () => Promise<void>
  setPreferredSource: (sourceName: string) => Promise<void>
  setPreferredLink: (resolutionStr: string) => Promise<void>
  handleToggleDetails: () => Promise<void>
  markEpisodeWatched: (episodeNumber: string, duration: number) => Promise<void>
  resetEpisodeProgress: (episodeNumber: string) => Promise<void>
  prefetchEpisodeSources: (episodeNumber: string, targetShowId?: string) => void
  isMarkingWatched: boolean
  isResettingProgress: boolean
  isUpdatingWatchlistStatus: boolean
}

interface RawSkipInterval {
  skip_id?: string
  skip_type?: string
  interval?: {
    start_time: number
    end_time: number
  }
  start_time?: number
  end_time?: number
}

function parseSkipIntervals(data: unknown): SkipInterval[] {
  const rawSkips = Array.isArray(data)
    ? data
    : (data as { results?: RawSkipInterval[] } | undefined)?.results || []
  return rawSkips
    .map((item: RawSkipInterval) => ({
      skip_id: item.skip_id || '',
      skip_type: item.skip_type || '',
      start_time: item.interval?.start_time ?? item.start_time ?? 0,
      end_time: item.interval?.end_time ?? item.end_time ?? 0,
    }))
    .filter((i) => i.end_time > 0) as SkipInterval[]
}

interface VideoFetchUiState {
  selectedProvider: PlayerState['selectedProvider']
  currentMode: 'sub' | 'dub'
}

export interface FetchedVideoData {
  videoSources: VideoSource[]
  selectedSource: VideoSource | null
  selectedLink: VideoLink | null
  resumeTime: number
  resumeDuration: number
  showResumeModal: boolean
  fetchedEpisodeNumber: string
}

async function fetchVideoSources(
  showId: string | undefined,
  episodeNumber: string | undefined,
  ui: VideoFetchUiState,
  _dispatch: React.Dispatch<Action>,
  silentToast: boolean = false
): Promise<FetchedVideoData> {
  if (!showId || !episodeNumber) throw new Error('Missing params')

  try {
    const [sources, progress, preferredSourceData, preferredLinkData] = await Promise.all([
      trpcClient.data.video
        .query({
          showId,
          episodeNumber,
          mode: ui.currentMode,
          provider: ui.selectedProvider,
        })
        .catch(() => null),
      trpcClient.progress.getEpisode.query({ showId, episodeNumber }).catch(() => null),
      trpcClient.settings.getByKey.query({ key: 'preferredSource' }).catch(() => null),
      trpcClient.settings.getByKey.query({ key: 'preferredLink' }).catch(() => null),
    ])

    const preferredSourceName = preferredSourceData?.value

    const modeMatchedSources =
      (sources as VideoSource[] | null)?.filter((s) => {
        const name = s.sourceName.toLowerCase()
        if (ui.currentMode === 'dub') {
          return name.includes('eng') || name.includes('dub')
        } else {
          return (
            name.includes('jpn') ||
            name.includes('sub') ||
            (!name.includes('eng') && !name.includes('dub'))
          )
        }
      }) ?? []

    const pool =
      modeMatchedSources.length > 0 ? modeMatchedSources : ((sources as VideoSource[] | null) ?? [])
    let sourceToSelect: VideoSource | null = pool.length > 0 ? pool[0] : null

    if (preferredSourceName) {
      const found = pool.find((s: VideoSource) => s.sourceName === preferredSourceName)
      if (found) sourceToSelect = found
    }

    const preferredLinkStr = preferredLinkData?.value
    const pickHeight = (label?: string): number => {
      const match = /(\d{3,4})/.exec(label || '')
      return match ? parseInt(match[1], 10) : 0
    }
    const selectedLink =
      sourceToSelect && sourceToSelect.links.length > 0
        ? ((preferredLinkStr
            ? sourceToSelect.links.find((l) => l.resolutionStr === preferredLinkStr)
            : null) ??
          (() => {
            const wanted = pickHeight(preferredLinkStr)
            if (!wanted) return null
            let best: VideoLink | null = null
            let bestDiff = Infinity
            for (const link of sourceToSelect.links) {
              const height = pickHeight(link.resolutionStr)
              const diff = Math.abs(height - wanted)
              if (height > 0 && diff < bestDiff) {
                bestDiff = diff
                best = link
              }
            }
            return best
          })() ??
          [...sourceToSelect.links].sort(
            (a: VideoLink, b: VideoLink) =>
              (parseInt(b.resolutionStr) || 0) - (parseInt(a.resolutionStr) || 0)
          )[0])
        : null

    const savedResumeTime = progress?.currentTime || 0
    const resumeDuration = progress?.duration || 0
    const resumeTime = savedResumeTime

    if (!sources || sources.length === 0) {
      if (!silentToast) {
        toast.error(`No video sources found for ${ui.selectedProvider}`)
      }
    }

    return {
      videoSources: sources as VideoSource[],
      selectedSource: sourceToSelect,
      selectedLink,
      resumeTime,
      resumeDuration,
      showResumeModal:
        resumeTime > 5 &&
        !isProgressCompleted(resumeTime, resumeDuration) &&
        sourceToSelect?.type !== 'iframe',
      fetchedEpisodeNumber: episodeNumber,
    }
  } catch (e) {
    const error = e as Error & { provider?: string }
    if (error.message === 'AUTH_REQUIRED') {
      return {
        videoSources: [],
        selectedSource: null,
        selectedLink: null,
        resumeTime: 0,
        resumeDuration: 0,
        showResumeModal: false,
        fetchedEpisodeNumber: episodeNumber,
      }
    }
    throw e
  }
}

export const usePlayerData = (
  showId: string | undefined,
  episodeNumber: string | undefined,
  initialMeta?: Record<string, unknown> | null,
  options?: {
    hasMatureConsent?: boolean
    watchSelection?: WatchSelection | null
    episodeRange?: { start: number; end: number } | null
  }
): UsePlayerDataReturn => {
  const requestedProviderInit =
    typeof initialMeta?.requestedProvider === 'string' ? initialMeta.requestedProvider : null
  const [localUiState, dispatch] = useReducer(playerReducer, initialMeta, (meta): PlayerState => ({
    ...createInitialState(),
    ...(requestedProviderInit ? { selectedProvider: requestedProviderInit } : {}),
    showMeta: meta?.name
      ? {
          name: meta.name as string,
          thumbnail: meta.thumbnail as string,
          nativeName: meta.nativeName as string,
          englishName: meta.englishName as string,
          ...(typeof meta.isAdult === 'boolean' ? { isAdult: meta.isAdult } : {}),
          names: {
            romaji: (meta.name as string) || (meta.englishName as string),
            english: (meta.englishName as string) || (meta.name as string),
            native: meta.nativeName as string,
          },
        }
      : {},
  }))
  const watchSelection = options?.watchSelection
  const requestedProvider =
    typeof initialMeta?.requestedProvider === 'string' ? initialMeta.requestedProvider : null
  const uiState = useMemo(
    () =>
      watchSelection
        ? {
            ...localUiState,
            selectedProvider: watchSelection.provider,
            currentMode: watchSelection.mode,
          }
        : localUiState,
    [localUiState, watchSelection]
  )
  const queryClient = useQueryClient()
  const trpc = useTRPC()
  const hasForcedProvider = useRef<string | null>(null)
  const hasForcedAdultProvider = useRef<string | null>(null)
  const hasAppliedRequestedProvider = useRef<string | null>(null)
  const { options: providerOptions } = useProviders()
  const animeOptions = useMemo(
    () => providerOptions.filter((o) => (o.kind ?? 'anime') === 'anime' || o.kind === 'hentai'),
    [providerOptions]
  )

  const currentEpisode = episodeNumber || uiState.initialEpisode

  const episodeKey = `${showId}:${currentEpisode}`
  const previousEpisodeRef = useRef(episodeKey)

  useEffect(() => {
    if (previousEpisodeRef.current !== episodeKey) {
      previousEpisodeRef.current = episodeKey
      dispatch({ type: 'SET_STATE', payload: { selectedSource: null, selectedLink: null } })
    }
  }, [episodeKey, dispatch])

  useEffect(() => {
    const UUID_RE = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i
    if (
      !watchSelection &&
      showId &&
      UUID_RE.test(showId) &&
      uiState.selectedProvider !== 'animepahe' &&
      hasForcedProvider.current !== showId
    ) {
      hasForcedProvider.current = showId
      dispatch({ type: 'SET_PROVIDER', payload: 'animepahe' })
    }
  }, [showId, uiState.selectedProvider, watchSelection])

  const { data: showMeta, isLoading: loadingShowData, error: showDataError } = useShowMeta(showId)

  const { data: playerData, isLoading: loadingEpisodes } = useQuery({
    queryKey: [qk.playerData, showId, uiState.currentMode, uiState.selectedProvider],
    queryFn: async () => {
      if (!showId) throw new Error('No showId')

      const fetchEpisodes = async (): Promise<{
        episodes: string[]
        description?: string
        availableEpisodesDetail?: { number: string; title?: string }[]
      } | null> => {
        try {
          const data = await trpcClient.data.episodes
            .query({
              showId,
              mode: uiState.currentMode,
              provider: uiState.selectedProvider,
            })
            .catch(() => null)
          if (data?.episodes?.length) return data
        } catch {
          // ignore
        }
        return null
      }

      const [episodeData, watchlistStatus, progressRows] = await Promise.all([
        fetchEpisodes(),
        trpcClient.watchlist.check
          .query({ showId })
          .catch(() => ({ inWatchlist: false, status: null })),
        trpcClient.progress.getShowProgress.query({ showId }).catch(() => []),
      ])

      const episodes = episodeData?.episodes
        ? episodeData.episodes.sort((a: string, b: string) => parseFloat(a) - parseFloat(b))
        : []

      const watchedEpisodes = progressRows.map((row) => row.episodeNumber)
      const episodeTitles: Record<string, string> = {}
      for (const detail of episodeData?.availableEpisodesDetail ?? []) {
        if (detail?.number != null && detail.title) {
          episodeTitles[String(detail.number)] = detail.title
        }
      }

      return {
        description: episodeData?.description || '',
        episodes,
        inWatchlist: watchlistStatus.inWatchlist,
        watchlistStatus: watchlistStatus.status ?? null,
        watchedEpisodes,
        episodeTitles,
      }
    },
    enabled: !!showId,
  })

  const episodeRange = options?.episodeRange
  const { data: episodeMetaData } = useQuery({
    queryKey: [qk.episodeMeta, showId, episodeRange?.start, episodeRange?.end],
    queryFn: () =>
      trpcClient.data.episodeMeta.query({
        showId: showId ?? '',
        start: episodeRange?.start ?? 1,
        end: episodeRange?.end ?? 100,
      }),
    enabled: !!showId && !!episodeRange && episodeRange.end >= episodeRange.start,
    staleTime: 60 * 60 * 1000,
  })

  useEffect(() => {
    if (
      !episodeNumber &&
      playerData?.episodes &&
      playerData.episodes.length > 0 &&
      !episodeNumber
    ) {
      dispatch({ type: 'SET_STATE', payload: { initialEpisode: playerData.episodes[0] } })
    }
  }, [playerData, episodeNumber])

  useEffect(() => {
    if (watchSelection || !showId || !requestedProvider) return
    if (hasAppliedRequestedProvider.current === showId) return
    hasAppliedRequestedProvider.current = showId
    hasForcedAdultProvider.current = showId
    if (uiState.selectedProvider !== requestedProvider) {
      dispatch({ type: 'SET_PROVIDER', payload: requestedProvider })
    }
  }, [watchSelection, showId, requestedProvider, uiState.selectedProvider])

  useEffect(() => {
    if (watchSelection) return
    if (showMeta?.isAdult === undefined) return
    if (hasForcedAdultProvider.current === showId) return
    const isMatureShow = showMeta.isAdult === true
    const isMatureProvider = (o: (typeof animeOptions)[number]) => o.mature || o.kind === 'hentai'
    const candidates = animeOptions.filter((o) => isMatureProvider(o) === isMatureShow)
    if (candidates.length === 0) return
    const selected = animeOptions.find((o) => o.id === uiState.selectedProvider)
    if (selected && isMatureProvider(selected) === isMatureShow) return
    const stored = loadPreferredProvider(isMatureShow)
    hasForcedAdultProvider.current = showId ?? null
    dispatch({
      type: 'SET_PROVIDER',
      payload: candidates.find((o) => o.id === stored)?.id ?? candidates[0].id,
    })
  }, [showMeta?.isAdult, uiState.selectedProvider, showId, animeOptions, watchSelection])

  useEffect(() => {
    if (watchSelection) return
    if (!showId || !/^dango-mt-\d+$/.test(showId)) return
    if (hasForcedAdultProvider.current === `temp:${showId}`) return
    const origin = (showMeta as { provider?: string } | undefined)?.provider
    if (!origin) return
    hasForcedAdultProvider.current = `temp:${showId}`
    if (origin !== uiState.selectedProvider) {
      dispatch({ type: 'SET_PROVIDER', payload: origin })
    }
  }, [showId, showMeta, uiState.selectedProvider, watchSelection])

  const {
    data: videoData,
    isLoading: loadingVideo,
    isFetching: fetchingVideo,
    error: videoError,
  } = useQuery({
    queryKey: [
      qk.videoSources,
      showId,
      currentEpisode,
      uiState.selectedProvider,
      uiState.currentMode,
    ],
    queryFn: () => fetchVideoSources(showId, currentEpisode, uiState, dispatch),
    enabled:
      !!showId &&
      !!currentEpisode &&
      !(uiState.showMeta?.isAdult === true && !options?.hasMatureConsent),
  })

  const { data: skipTimesData } = useQuery({
    queryKey: [qk.skipTimes, showId, currentEpisode],
    queryFn: () =>
      trpcClient.data.skipTimes
        .query({ showId: showId ?? '', episodeNumber: currentEpisode ?? '' })
        .catch(() => []),
    enabled: !!showId && !!currentEpisode,
    staleTime: 60 * 60 * 1000,
  })
  const skipIntervals = useMemo(() => parseSkipIntervals(skipTimesData), [skipTimesData])

  const { mutateAsync: toggleWatchlistMutation } = useMutation({
    mutationFn: async ({ wasIn, showMeta }: { wasIn: boolean; showMeta: DetailedShowMeta }) => {
      if (!showId) throw new Error('Missing showId')
      if (wasIn) {
        await trpcClient.watchlist.remove.mutate({ id: showId })
      } else {
        const name = showMeta.name || showMeta.names?.romaji
        if (!name) throw new Error('Missing show name')
        await trpcClient.watchlist.add.mutate({
          id: showId,
          name,
          thumbnail: showMeta.thumbnail,
          nativeName: showMeta.names?.native,
          englishName: showMeta.names?.english,
          type: showMeta.type,
          isAdult: showMeta.isAdult,
        })
      }
      return !wasIn
    },
    onSuccess: (newInWatchlist) => {
      toast.success(newInWatchlist ? 'Added to watchlist' : 'Removed from watchlist')
      queryClient.invalidateQueries({ queryKey: [qk.playerData, showId] })
      queryClient.invalidateQueries({ queryKey: [qk.showData, showId] })
      queryClient.invalidateQueries({ queryKey: [qk.watchlist] })
    },
    onError: (err) =>
      toast.error(err instanceof Error ? err.message : 'Failed to update watchlist'),
  })

  const toggleWatchlist = useCallback(async () => {
    if (!showId || !showMeta) return
    await toggleWatchlistMutation({
      wasIn: !!playerData?.inWatchlist,
      showMeta: showMeta as unknown as DetailedShowMeta,
    })
  }, [showId, showMeta, playerData?.inWatchlist, toggleWatchlistMutation])

  const setPreferredSource = useCallback(async (sourceName: string) => {
    try {
      await trpcClient.settings.set.mutate({ key: 'preferredSource', value: sourceName })
    } catch (e) {
      console.error(e)
    }
  }, [])

  const setPreferredLink = useCallback(async (resolutionStr: string) => {
    try {
      await trpcClient.settings.set.mutate({ key: 'preferredLink', value: resolutionStr })
    } catch (e) {
      console.error(e)
    }
  }, [])

  const { mutateAsync: updateWatchlistStatusMutation, isPending: isUpdatingWatchlistStatus } =
    useMutation({
      mutationFn: async ({ status }: { status: string }) => {
        if (!showId) throw new Error('Missing showId')
        if (playerData?.inWatchlist) {
          await trpcClient.watchlist.setStatus.mutate({ id: showId, status })
          return status
        }
        const meta = showMeta as unknown as DetailedShowMeta | undefined
        const name = meta?.name || meta?.names?.romaji
        if (!meta || !name) throw new Error('Missing show name')
        await trpcClient.watchlist.add.mutate({
          id: showId,
          name,
          thumbnail: meta.thumbnail,
          nativeName: meta.names?.native,
          englishName: meta.names?.english,
          type: meta.type,
          isAdult: meta.isAdult,
          status,
        })
        return status
      },
      onSuccess: (status) => {
        dispatch({ type: 'SET_STATE', payload: { inWatchlist: true, watchlistStatus: status } })
        toast.success(`Moved to ${status}`)
        queryClient.invalidateQueries({ queryKey: [qk.showData, showId] })
        queryClient.invalidateQueries({ queryKey: [qk.watchlist] })
        queryClient.invalidateQueries({ queryKey: [qk.continueWatching] })
      },
      onError: () => toast.error('Failed to update watchlist status'),
    })

  const moveToCompleted = useCallback(async () => {
    await updateWatchlistStatusMutation({ status: 'Completed' })
  }, [updateWatchlistStatusMutation])

  const { mutateAsync: markEpisodeWatchedMutation, isPending: isMarkingWatched } = useMutation({
    mutationFn: async ({
      episodeNumber,
      duration,
      showMeta,
      episodes,
    }: {
      episodeNumber: string
      duration: number
      showMeta: DetailedShowMeta
      episodes: string[]
    }) => {
      await trpcClient.progress.updateProgress.mutate({
        showId: showId ?? '',
        episodeNumber,
        currentTime: duration,
        duration: duration,
        showName: showMeta.name,
        showThumbnail: showMeta.thumbnail,
        nativeName: showMeta.names?.native,
        englishName: showMeta.names?.english,
        genres: showMeta.genres?.map((genre) => genre.name),
        popularityScore: normalizeScore(showMeta.score) ?? undefined,
        type: showMeta.type,
        status: showMeta.status,
        episodeCount: episodes.length,
        isAdult: showMeta.isAdult,
      })
    },
    onSuccess: (_data, variables) => {
      toast.success(`Episode ${variables.episodeNumber} marked as watched`)
      queryClient.invalidateQueries({ queryKey: [qk.playerData, showId] })
      queryClient.invalidateQueries({ queryKey: [qk.showMeta, showId] })
      queryClient.invalidateQueries({
        queryKey: [qk.videoSources, showId, variables.episodeNumber],
      })
      queryClient.invalidateQueries({ queryKey: [qk.continueWatching] })
      queryClient.invalidateQueries({ queryKey: [qk.thisWeekSchedule] })
      void queryClient.invalidateQueries(trpc.continueWatching.pathFilter())
    },
    onError: () => toast.error('Failed to mark episode as watched'),
  })

  const markEpisodeWatched = useCallback(
    async (episodeNumber: string, duration: number) => {
      if (!showId || !showMeta) return
      await markEpisodeWatchedMutation({
        episodeNumber,
        duration,
        showMeta: showMeta as unknown as DetailedShowMeta,
        episodes: playerData?.episodes || [],
      })
    },
    [showId, showMeta, playerData?.episodes, markEpisodeWatchedMutation]
  )

  const { mutateAsync: resetEpisodeProgressMutation, isPending: isResettingProgress } = useMutation(
    {
      mutationFn: async ({ episodeNumber }: { episodeNumber: string }) => {
        await trpcClient.progress.resetProgress.mutate({ showId: showId ?? '', episodeNumber })
      },
      onSuccess: () => {
        toast.success('Episode progress reset')
        queryClient.invalidateQueries({ queryKey: [qk.playerData, showId] })
        queryClient.invalidateQueries({ queryKey: [qk.showMeta, showId] })
        queryClient.invalidateQueries({ queryKey: [qk.continueWatching] })
      },
      onError: () => toast.error('Failed to reset progress'),
    }
  )

  const resetEpisodeProgress = useCallback(
    async (episodeNumber: string) => {
      if (!showId) return
      await resetEpisodeProgressMutation({ episodeNumber })
    },
    [showId, resetEpisodeProgressMutation]
  )

  const handleToggleDetails = useCallback(async () => {
    dispatch({ type: 'SET_STATE', payload: { showCombinedDetails: !uiState.showCombinedDetails } })
  }, [uiState.showCombinedDetails])

  const state = useMemo(() => {
    const error = showDataError || videoError
    const errorMessage = error ? (error as Error).message : null
    const finalError = errorMessage === 'AUTH_REQUIRED' ? null : errorMessage

    const videoDataForEpisode =
      videoData && videoData.fetchedEpisodeNumber === currentEpisode ? videoData : null
    const videoDataMismatched = !!videoData && !videoDataForEpisode
    const roomSource = watchSelection
      ? (videoDataForEpisode?.videoSources?.find(
          (source) =>
            source.sourceName === watchSelection.source &&
            source.type !== 'iframe' &&
            source.links.some((link) => link.hls)
        ) ?? null)
      : null
    const preferredRoomLink =
      uiState.selectedSource?.sourceName === roomSource?.sourceName
        ? roomSource?.links.find((link) => link.hls && link.link === uiState.selectedLink?.link)
        : null
    const roomLink =
      preferredRoomLink ??
      roomSource?.links
        .filter((link) => link.hls)
        .slice()
        .sort((a, b) => (parseInt(b.resolutionStr) || 0) - (parseInt(a.resolutionStr) || 0))[0] ??
      null

    const episodeTitles = { ...(playerData?.episodeTitles || {}) }
    const episodeThumbnails: Record<string, string> = {}
    for (const [number, meta] of Object.entries(episodeMetaData ?? {})) {
      if (meta?.title) episodeTitles[number] = meta.title
      if (meta?.thumbnail) episodeThumbnails[number] = meta.thumbnail
    }

    return {
      ...uiState,
      currentEpisode,
      showMeta: {
        ...(uiState.showMeta || {}),
        ...(showMeta || {}),
      },
      episodes: playerData?.episodes || [],
      watchedEpisodes: playerData?.watchedEpisodes || [],
      episodeTitles,
      episodeThumbnails,
      inWatchlist: !!playerData?.inWatchlist,
      watchlistStatus: playerData?.watchlistStatus ?? uiState.watchlistStatus ?? null,
      videoSources: videoDataForEpisode?.videoSources || [],
      selectedSource: watchSelection
        ? roomSource
        : uiState.selectedSource || videoDataForEpisode?.selectedSource || null,
      selectedLink: watchSelection
        ? roomLink
        : uiState.selectedLink || videoDataForEpisode?.selectedLink || null,
      resumeTime: watchSelection ? 0 : videoDataForEpisode?.resumeTime || 0,
      resumeDuration: videoDataForEpisode?.resumeDuration || 0,
      resumeProgressPending: fetchingVideo,
      showResumeModal:
        !watchSelection &&
        uiState.showResumeModal &&
        (videoDataForEpisode?.showResumeModal ?? false),
      skipIntervals,
      loadingShowData,
      loadingEpisodes,
      loadingVideo: loadingVideo || videoDataMismatched,
      error: finalError,
      fetchedEpisodeNumber: videoDataForEpisode?.fetchedEpisodeNumber,
    }
  }, [
    uiState,
    showMeta,
    playerData,
    episodeMetaData,
    videoData,
    skipIntervals,
    loadingShowData,
    loadingEpisodes,
    loadingVideo,
    fetchingVideo,
    showDataError,
    videoError,
    currentEpisode,
    watchSelection,
  ])

  const prefetchEpisodeSources = useCallback(
    (episodeNumber: string, targetShowId?: string) => {
      const id = targetShowId || showId
      if (!id || !episodeNumber) return
      if (id === showId && episodeNumber === currentEpisode) return

      const UUID_RE = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i
      const provider =
        UUID_RE.test(id) && uiState.selectedProvider !== 'animepahe'
          ? 'animepahe'
          : uiState.selectedProvider

      const queryKey = ['video-sources', id, episodeNumber, provider, uiState.currentMode] as const

      if (queryClient.getQueryState(queryKey)?.status === 'success') return

      void queryClient.prefetchQuery({
        queryKey,
        queryFn: () =>
          fetchVideoSources(
            id,
            episodeNumber,
            { selectedProvider: provider, currentMode: uiState.currentMode },
            dispatch,
            true
          ),
        staleTime: 5 * 60 * 1000,
        gcTime: 30 * 60 * 1000,
      })
    },
    [showId, currentEpisode, queryClient, uiState, dispatch]
  )

  return {
    state: state as PlayerState,
    dispatch,
    toggleWatchlist,
    moveToCompleted,
    setPreferredSource,
    setPreferredLink,
    handleToggleDetails,
    markEpisodeWatched,
    resetEpisodeProgress,
    prefetchEpisodeSources,
    isMarkingWatched,
    isResettingProgress,
    isUpdatingWatchlistStatus,
  }
}
