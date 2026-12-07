import { profileStorage } from '../lib/profileStorage'
import { PlayerVideo } from '../components/player/PlayerMedia'
import React, { useState, useEffect, useCallback, useMemo, useRef } from 'react'
import { useParams, useNavigate, useSearchParams } from 'react-router'
import { useQueryClient } from '@tanstack/react-query'
import { trpcClient } from '../lib/trpc'
import { fetchApi } from '../lib/fetchApi'
import toast from 'react-hot-toast'
import Icon from '../components/common/Icon'
import FadeImage from '../components/common/FadeImage'
import TvPlayerControls from '../components/tv/TvPlayerControls'
import TvSourceSelector from '../components/tv/SourceSelector'
import { Button } from '../components/common/Button'
import MatureConsentModal from '../components/common/MatureConsentModal'
import CompletionModal from '../components/common/CompletionModal'
import ResumeModal from '../components/common/ResumeModal'
import { useMatureConsent } from '../hooks/useMatureConsent'
import { useTvPresence } from '../hooks/useTvPresence'
import { useProviders } from '../hooks/useProviders'
import {
  useAddTvBookmark,
  useSaveTvProgress,
  useRemoveTvProgress,
  useTvLatestProgress,
  useTvProgress,
  useToggleTvBookmark,
  useUpdateTvStatus,
} from '../hooks/useTvLibrary'
import { useTvLibraryCheck } from '../hooks/useTvLibrary'
import { buildTvId } from '../lib/tv'
import {
  hasResumableProgress,
  isProgressCompleted,
  isShowFinishedStatus,
  loadAutoplayEnabled,
  loadWatchedOverlayEnabled,
  storeAutoplayEnabled,
} from '../lib/playbackCompletion'
import { formatTime } from '../lib/utils'
import { bindHlsAudioTracks, type HlsAudioHost } from '../components/tv/hlsAudio'
import { pickSubtitleIndex, subtitleKey } from '../lib/subtitles'
import { isConstrainedDevice } from '../lib/deviceProfile'
import {
  buildOverlayCss,
  fitSubtitleSize,
  renderCueHtml,
  stripCueTags,
  subtitleBottomPx,
  type SubtitleStyleSettings,
} from '../lib/subtitleStyle'
import useDelayCanvas from '../hooks/useDelayCanvas'
import { useAvSync } from '../hooks/useAvSync'
import { useTheaterMode } from '../hooks/useTheaterMode'
import { useAmbientLight } from '../hooks/useAmbientLight'
import AmbientLightCanvas from '../components/player/AmbientLightCanvas'
import useIsMobile from '../hooks/useIsMobile'
import useVideoPlayer from '../hooks/useVideoPlayer'
import useAutoRotateFullscreen from '../hooks/useAutoRotateFullscreen'
import { usePlaybackEnd } from '../hooks/usePlaybackEnd'
import AvSyncCalibrator from '../components/player/AvSyncCalibrator'
import EpisodeList, { type EpisodeListItem } from '../components/player/EpisodeList'
import EpisodeListSkeleton from '../components/player/EpisodeListSkeleton'
import EpisodeDrawer from '../components/player/EpisodeDrawer'
import PlayerStatusArea from '../components/player/PlayerStatusArea'
import SynopsisText from '../components/anime/SynopsisText'
import type Hls from 'hls.js'
import type { SkipInterval } from '../types/player'
import styles from './Tv.module.css'
import layoutStyles from '../components/player/PlayerPageLayout.module.css'
import playerStyles from '../components/player/Player.module.css'
import shellStyles from '../components/player/UnifiedPlayer.module.css'
import { useWatchAlong } from '../contexts/WatchAlongContext'
import { useWatchAlongPlayer } from '../hooks/useWatchAlongPlayer'
import WatchAlongPanel from '../components/player/WatchAlongPanel'
import type { WatchSelection } from '../lib/watchAlong'

type MediaType = 'movie' | 'tv' | 'tvSeries' | 'tvMiniSeries'

interface TvAiringEpisode {
  episode_number: number
  season_number: number
  air_date?: string | null
  name?: string
  air_timestamp?: number | null
}

interface TvDetails {
  id: number
  title: string
  overview: string
  vote_average?: number
  vote_count?: number
  year: string
  poster: string
  backdrop: string
  imdb_id?: string
  adult?: boolean
  status?: string
  genres?: { id: number; name: string }[]
  in_production?: boolean
  seasons?: { season_number: number; episode_count: number; name?: string }[]
  number_of_seasons?: number
  number_of_episodes?: number
  first_air_date?: string
  last_air_date?: string
  next_episode_to_air?: TvAiringEpisode | null
  last_episode_to_air?: TvAiringEpisode | null
  networks?: { name: string }[]
  created_by?: { name: string }[]
  episode_run_time?: number[]
}

interface Episode {
  episode_number: number
  name: string
  vote_average?: number
  overview: string
  still_path: string
}

interface StreamSource {
  url: string
  quality: string
  type: 'hls' | 'mp4' | 'iframe'
  width?: number
  height?: number
  bandwidth?: number
  frameRate?: number
}

interface TvStreamResponse {
  server?: string
  valid?: boolean
  error?: string
  sources?: StreamSource[]
  referer?: string
  audioTracks?: AudioTrack[]
  subtitles?: SubtitleTrack[]
  servers?: string[]
  embedUrl?: string
}

interface AudioTrack {
  language: string
  label: string
}

interface SubtitleTrack {
  language: string
  label: string
  url: string
  source?: 'provider' | 'opensub'
  encoding?: string
}

interface OpenSubtitleLanguage {
  id: string
  language: string
  label: string
  count: number
}

interface OpenSubtitleFile {
  id: string
  language: string
  label: string
  url: string
  format?: string
  downloads?: number
  encoding?: string
}

interface TvProviderOption {
  id: string
  label: string
  tier: 'direct' | 'embed'
  servers?: string[]
}

const NO_TV_PROVIDERS: TvProviderOption[] = []

const NO_SKIP_INTERVALS: SkipInterval[] = []

function TvStreamError({ error, onRetry }: { error: string; onRetry: () => void }) {
  return (
    <div
      className={`${styles.statusMsg} ${styles.error}`}
      style={{ flexDirection: 'column', alignItems: 'stretch', gap: 8 }}
    >
      <div style={{ display: 'flex', alignItems: 'center', gap: 8, flexWrap: 'wrap' }}>
        <span style={{ flex: 1 }}>{error}</span>
        <button className={styles.retryButton} onClick={onRetry}>
          Retry
        </button>
      </div>
    </div>
  )
}

const Tv: React.FC = () => {
  const { id } = useParams<{ id: string }>()
  const [searchParams] = useSearchParams()
  const searchParamsRef = useRef(searchParams)
  searchParamsRef.current = searchParams
  const navigate = useNavigate()
  const queryClient = useQueryClient()
  const typeParam = searchParams.get('type') as MediaType | null
  const watchAlong = useWatchAlong()
  const inRoom = !!watchAlong.session
  const followingHost = inRoom && !watchAlong.session?.host
  const sharedSelection =
    followingHost && ['tv', 'movie'].includes(watchAlong.room?.selection.kind || '')
      ? watchAlong.room?.selection
      : null

  const [details, setDetails] = useState<TvDetails | null>(null)
  const [nextAiring, setNextAiring] = useState<TvAiringEpisode | null>(null)
  const [countdownNowMs, setCountdownNowMs] = useState(() => Date.now())
  const nextAiringTarget = (nextAiring ?? details?.next_episode_to_air ?? null)?.air_timestamp
  useEffect(() => {
    if (typeof nextAiringTarget !== 'number' || nextAiringTarget <= Date.now()) return
    const timer = setInterval(() => setCountdownNowMs(Date.now()), 1000)
    return () => clearInterval(timer)
  }, [nextAiringTarget])
  const [localSeason, setSeason] = useState(() => parseInt(searchParams.get('s') || '1', 10) || 1)
  const season = sharedSelection?.season ?? localSeason
  const [episodes, setEpisodes] = useState<Episode[]>([])
  const [localEpisode, setEpisode] = useState(() => parseInt(searchParams.get('e') || '1', 10) || 1)
  const episode = sharedSelection ? Number(sharedSelection.episode) : localEpisode
  const [localSource, setSource] = useState(() => {
    try {
      return profileStorage.getItem('tvProvider') || ''
    } catch {
      return ''
    }
  })
  const source = sharedSelection?.provider ?? localSource
  const [streams, setStreams] = useState<StreamSource[]>([])
  const [streamServer, setStreamServer] = useState('')
  const [streamsEpisodeKey, setStreamsEpisodeKey] = useState('')
  const {
    options: providerOptions,
    isFallback: providersFallback,
    isLoading: providersLoading,
  } = useProviders()
  const serverTvProviders: TvProviderOption[] = useMemo(
    () =>
      providerOptions
        .filter((o) => (o.kind ?? 'tv') === 'tv')
        .map((o) => ({
          id: o.id,
          label: o.label,
          tier: o.tier === 'embed' ? 'embed' : 'direct',
          servers: o.servers,
        })),
    [providerOptions]
  )
  const tvProviders =
    providersFallback || serverTvProviders.length === 0 ? NO_TV_PROVIDERS : serverTvProviders
  const directProviders = tvProviders.filter((p) => p.tier === 'direct')
  const embedProviders = tvProviders.filter((p) => p.tier === 'embed')
  const [streamLoading, setStreamLoading] = useState(false)
  const [streamError, setStreamError] = useState('')
  const [audioTracks, setAudioTracks] = useState<AudioTrack[]>([])
  const [selectedAudioTrack, setSelectedAudioTrack] = useState<number>(0)
  const [subtitles, setSubtitles] = useState<SubtitleTrack[]>([])
  const [selectedSubtitle, setSelectedSubtitle] = useState<number>(-1)
  const [openSubLanguages, setOpenSubLanguages] = useState<OpenSubtitleLanguage[]>([])
  const [openSubFiles, setOpenSubFiles] = useState<OpenSubtitleFile[]>([])
  const [openSubLoading, setOpenSubLoading] = useState(false)
  const [openSubError, setOpenSubError] = useState<string | null>(null)
  const [qualityIdx, setQualityIdx] = useState(0)
  const [referer, setReferer] = useState('')
  const [iframeUrl, setIframeUrl] = useState('')
  const [localServer, setSelectedServer] = useState<string>(() => {
    try {
      return profileStorage.getItem('tvServer') || ''
    } catch {
      return ''
    }
  })
  const selectedServer = sharedSelection?.source ?? localServer
  const activeProvider = useMemo(
    () => tvProviders.find((p) => p.id === source),
    [tvProviders, source]
  )
  const isEmbedProvider = activeProvider?.tier === 'embed'
  const [liveServers, setLiveServers] = useState<string[]>([])
  const [embedFallbackUrl, setEmbedFallbackUrl] = useState('')
  const [embedResolvedUrl, setEmbedResolvedUrl] = useState('')
  const [embedSelected, setEmbedSelected] = useState(false)
  const activeServers = useMemo(
    () => (liveServers.length > 0 ? liveServers : (activeProvider?.servers ?? [])),
    [liveServers, activeProvider]
  )
  const sourceButtons = useMemo(
    () => (embedFallbackUrl && !inRoom ? ['Embed', ...activeServers] : activeServers),
    [activeServers, embedFallbackUrl, inRoom]
  )
  const selectedIsIframe = embedSelected && !!embedFallbackUrl
  const iframeSourceUrl = selectedIsIframe ? embedResolvedUrl || embedFallbackUrl : ''

  useEffect(() => {
    if (!embedFallbackUrl) {
      setEmbedResolvedUrl('')
      return
    }
    let cancelled = false
    fetchApi(`/api/resolve?url=${encodeURIComponent(embedFallbackUrl)}`)
      .then((d: { finalUrl?: string }) => {
        if (!cancelled && d.finalUrl) setEmbedResolvedUrl(d.finalUrl)
      })
      .catch(() => {
        // ignore
      })
    return () => {
      cancelled = true
    }
  }, [embedFallbackUrl])

  const streamsRef = useRef<StreamSource[]>([])
  useEffect(() => {
    streamsRef.current = streams
  }, [streams])
  const selectedAudioTrackRef = useRef(selectedAudioTrack)
  useEffect(() => {
    selectedAudioTrackRef.current = selectedAudioTrack
  }, [selectedAudioTrack])
  const selectedSubtitleRef = useRef(selectedSubtitle)
  useEffect(() => {
    selectedSubtitleRef.current = selectedSubtitle
  }, [selectedSubtitle])
  const player = useVideoPlayer({ skipIntervals: NO_SKIP_INTERVALS })
  const videoRef = player.refs.videoRef
  const hlsRef = useRef<Hls | null>(null)
  const manualTrackElsRef = useRef<HTMLTrackElement[]>([])
  const delayCanvasRef = useRef<HTMLCanvasElement>(null)
  const subtitleOverlayRef = useRef<HTMLDivElement>(null)
  const {
    videoDelayMs,
    videoDelayEnabled,
    setDelayEnabled,
    handleVideoDelayChange,
    isCalibrating,
    testClipActive,
    stopCalibration,
    openAvSyncCalibrator,
    cancelAvSyncCalibrator,
    applyAvSyncCalibrator,
    toggleTestClip,
    calibReturnRef,
    effectiveVideoDelayMs,
  } = useAvSync(videoRef)
  const [subtitleDelayMs, setSubtitleDelayMs] = useState<number>(() => {
    try {
      const stored = Number(profileStorage.getItem('tvSubtitleDelayMs'))
      if (Number.isFinite(stored) && stored >= -60000 && stored <= 60000) return Math.round(stored)
    } catch {
      // ignore
    }
    return 0
  })
  const subtitleDelayMsRef = useRef(subtitleDelayMs)
  subtitleDelayMsRef.current = subtitleDelayMs
  const handleSubtitleDelayChange = useCallback((ms: number) => {
    const clamped = Math.max(-60000, Math.min(60000, Math.round(ms)))
    if (subtitleDelayMsRef.current === clamped) return
    subtitleDelayMsRef.current = clamped
    setSubtitleDelayMs(clamped)
    try {
      profileStorage.setItem('tvSubtitleDelayMs', String(clamped))
    } catch {
      // ignore
    }
  }, [])
  useDelayCanvas({
    videoRef,
    canvasRef: delayCanvasRef,
    delayMs: effectiveVideoDelayMs,
    enabled: videoDelayEnabled,
  })
  const delayCanvasActive = videoDelayEnabled
  const subtitleOverlayActive = delayCanvasActive || subtitleDelayMs !== 0
  const { settings: ambientSettings, update: updateAmbient } = useAmbientLight()
  const subtitleOverlayActiveRef = useRef(subtitleOverlayActive)
  subtitleOverlayActiveRef.current = subtitleOverlayActive
  const suppressNativeSubtitles = useCallback(() => {
    if (!subtitleOverlayActiveRef.current) return
    const video = videoRef.current
    if (!video) return
    Array.from(video.textTracks).forEach((track) => {
      if (track.mode !== 'hidden') track.mode = 'hidden'
    })
  }, [videoRef])
  const { hasConsent: hasMatureConsent, grant: grantMatureConsent } = useMatureConsent()

  const isMovie = typeParam === 'movie'

  useTvPresence({
    details,
    isMovie,
    season,
    episode,
    videoRef,
    active: !isEmbedProvider && !streamLoading && !streamError && streams.length > 0,
  })

  const libraryId = id ? buildTvId(typeParam || 'tv', id) : ''
  const mediaId = libraryId
  const currentStreamKey = `${mediaId}:${season}:${episode}:${source}:${selectedServer}`
  const roomSelection = useMemo<WatchSelection | null>(() => {
    if (
      !id ||
      !details ||
      isEmbedProvider ||
      selectedIsIframe ||
      streamLoading ||
      streamsEpisodeKey !== currentStreamKey ||
      streams[qualityIdx]?.type !== 'hls'
    )
      return null
    return {
      kind: isMovie ? 'movie' : 'tv',
      ...(isMovie ? {} : { season }),
      showId: id,
      episode: String(isMovie ? 1 : episode),
      provider: source,
      source: selectedServer,
      mode: 'sub',
      title: details.title,
    }
  }, [
    id,
    details,
    isEmbedProvider,
    selectedIsIframe,
    streamLoading,
    streamsEpisodeKey,
    currentStreamKey,
    streams,
    qualityIdx,
    isMovie,
    season,
    episode,
    source,
    selectedServer,
  ])
  const roomPlayer = useWatchAlongPlayer(player.engine, roomSelection, streamLoading || !details)
  const saveProgress = useSaveTvProgress()
  const resetProgress = useRemoveTvProgress()
  const updateTvStatus = useUpdateTvStatus()
  const addTvBookmark = useAddTvBookmark()
  const {
    toggle: toggleTvWatchlist,
    bookmarkedIds,
    pending: bookmarkPending,
  } = useToggleTvBookmark()
  const { data: libraryCheck } = useTvLibraryCheck(details ? libraryId : undefined)
  const inTvLibrary = libraryCheck
    ? !!libraryCheck.inLibrary
    : libraryId
      ? bookmarkedIds.has(libraryId)
      : false
  const handleToggleWatchlist = useCallback(() => {
    if (!details || !id) return
    toggleTvWatchlist({
      tmdbId: Number(id),
      mediaType: typeParam || 'tv',
      title: details.title,
      poster: details.poster,
      year: details.year,
      adult: details.adult,
    })
  }, [details, id, typeParam, toggleTvWatchlist])
  const {
    data: savedProgress,
    isFetched: resumeFetched,
    isFetching: resumeFetching,
  } = useTvLatestProgress(mediaId || undefined, season, episode)
  const sortedEpisodeNumbers = useMemo(
    () => episodes.map((ep) => ep.episode_number).sort((a, b) => a - b),
    [episodes]
  )
  const episodeIndex = sortedEpisodeNumbers.indexOf(episode)
  const prevEpisodeNumber = episodeIndex > 0 ? sortedEpisodeNumbers[episodeIndex - 1] : null
  const nextEpisodeNumber =
    episodeIndex >= 0 && episodeIndex < sortedEpisodeNumbers.length - 1
      ? sortedEpisodeNumbers[episodeIndex + 1]
      : null
  const sortedSeasons = useMemo(
    () =>
      (details?.seasons ?? [])
        .map((seasonInfo) => seasonInfo.season_number)
        .filter((number) => Number.isFinite(number))
        .sort((a, b) => a - b),
    [details]
  )
  const nextSeasonNumber = useMemo(() => {
    if (isMovie || nextEpisodeNumber != null) return null
    const index = sortedSeasons.indexOf(season)
    if (index >= 0 && index < sortedSeasons.length - 1) return sortedSeasons[index + 1]
    const totalSeasons = details?.number_of_seasons ?? 0
    return totalSeasons > season ? season + 1 : null
  }, [isMovie, nextEpisodeNumber, sortedSeasons, season, details?.number_of_seasons])
  const isShowFinished = isShowFinishedStatus(details?.status)
  const showCompletedState =
    isMovie || (nextEpisodeNumber == null && nextSeasonNumber == null && isShowFinished)
  const resumeIsPrimary =
    nextEpisodeNumber == null && nextSeasonNumber == null && !showCompletedState
  const savedCt = (savedProgress as { currentTime?: number } | undefined)?.currentTime ?? 0
  const resumeEvaluatedKeyRef = useRef<string | null>(null)

  const [showResumeModal, setShowResumeModal] = useState(false)
  const [resumeTime, setResumeTime] = useState(0)
  const [resumeChecked, setResumeChecked] = useState(false)
  const [showCompleteModal, setShowCompleteModal] = useState(false)
  const [showNextEpisodePrompt, setShowNextEpisodePrompt] = useState(false)
  const [completeTitle, setCompleteTitle] = useState('')
  const [showDetails, setShowDetails] = useState(false)
  const [isEpisodeDrawerOpen, setIsEpisodeDrawerOpen] = useState(false)
  const [replayRequested, setReplayRequested] = useState(false)
  const { isTheaterMode, toggleTheaterMode, handleLayoutClick } = useTheaterMode()

  const savedDuration = (savedProgress as { duration?: number } | undefined)?.duration ?? 0
  const savedCompleted = (savedProgress as { completed?: number } | undefined)?.completed === 1
  const episodeKey = `${mediaId}:${season}:${episode}`
  const [watchedAtEntry, setWatchedAtEntry] = useState<{ key: string; watched: boolean } | null>(
    null
  )
  useEffect(() => {
    if (!resumeFetched) return
    setWatchedAtEntry((prev) =>
      prev?.key === episodeKey
        ? prev
        : {
            key: episodeKey,
            watched: savedCompleted || isProgressCompleted(savedCt, savedDuration),
          }
    )
  }, [resumeFetched, episodeKey, savedCompleted, savedCt, savedDuration])
  const episodeWatched =
    resumeFetched && watchedAtEntry?.key === episodeKey && watchedAtEntry.watched
  const [watchedOverlayEnabled] = useState(loadWatchedOverlayEnabled)
  const [watchedPopupDismissed, setWatchedPopupDismissed] = useState(false)
  useEffect(() => {
    setWatchedPopupDismissed(false)
  }, [episodeKey])
  const watchedEpisodePrompt = !inRoom && !testClipActive && episodeWatched && !replayRequested
  const showWatchedOverlay = watchedEpisodePrompt && watchedOverlayEnabled
  const showWatchedPopup = watchedEpisodePrompt && !watchedOverlayEnabled && !watchedPopupDismissed
  const showCompleteOverlay = showCompleteModal && watchedOverlayEnabled
  const shouldShowCompleteModal = showCompleteModal && !watchedOverlayEnabled
  const shouldShowResumeModal =
    !inRoom &&
    showResumeModal &&
    !resumeFetching &&
    resumeEvaluatedKeyRef.current === `${mediaId}:${season}:${episode}` &&
    savedProgress?.completed !== 1 &&
    !isProgressCompleted(savedCt, savedProgress?.duration ?? 0)
  const showResumeOverlay = shouldShowResumeModal && watchedOverlayEnabled
  const handleReplayWatchedEpisode = useCallback(() => {
    setReplayRequested(true)
    setShowCompleteModal(false)
  }, [])

  useEffect(() => {
    const handleTheaterKey = (e: KeyboardEvent) => {
      if (e.defaultPrevented || e.ctrlKey || e.metaKey || e.altKey || e.repeat) return
      const target = e.target as HTMLElement
      if (
        target.closest(
          'input, textarea, button, select, a, [role="button"], [contenteditable="true"]'
        )
      )
        return
      if (e.key.toLowerCase() === 't') toggleTheaterMode()
    }
    document.addEventListener('keydown', handleTheaterKey)
    return () => {
      document.removeEventListener('keydown', handleTheaterKey)
    }
  }, [toggleTheaterMode])
  useAutoRotateFullscreen(
    player,
    (streams.length > 0 || iframeUrl !== '') &&
      !isTheaterMode &&
      !showResumeModal &&
      !showCompleteModal &&
      !showWatchedOverlay &&
      !showWatchedPopup
  )
  const isMobile = useIsMobile()
  const [isAutoplayEnabled, setIsAutoplayEnabled] = useState(loadAutoplayEnabled)
  const handleAutoplayChange = useCallback((checked: boolean) => {
    setIsAutoplayEnabled(checked)
    storeAutoplayEnabled(checked)
  }, [])
  const tvEpisodeNavControls = (className: string) => (
    <div className={className}>
      <button
        className={`${playerStyles.episodeNavBtn} ${playerStyles.secondary} ${
          isAutoplayEnabled ? styles.autoplayActive : ''
        }`}
        onClick={() => handleAutoplayChange(!isAutoplayEnabled)}
        type="button"
        aria-pressed={isAutoplayEnabled}
      >
        {isAutoplayEnabled ? 'AUTOPLAY: ON' : 'AUTOPLAY: OFF'}
      </button>
      <button
        className={`${playerStyles.episodeNavBtn} ${playerStyles.secondary}`}
        onClick={() => resetProgress.mutate({ mediaId: mediaId ?? '', season, episode })}
        disabled={resetProgress.isPending}
        type="button"
      >
        <Icon name="undo" size={14} />
        {resetProgress.isPending ? 'Resetting...' : 'Reset Progress'}
      </button>
      <button
        className={`${playerStyles.episodeNavBtn} ${playerStyles.secondary}`}
        onClick={() => prevEpisodeNumber != null && handleTvEpisodeClick(String(prevEpisodeNumber))}
        disabled={followingHost || prevEpisodeNumber == null}
        type="button"
      >
        <Icon name="chevron-left" size={12} />
        Prev EP
      </button>
      <button
        className={`${playerStyles.episodeNavBtn} ${playerStyles.primary}`}
        onClick={() => nextEpisodeNumber != null && handleTvEpisodeClick(String(nextEpisodeNumber))}
        disabled={followingHost || nextEpisodeNumber == null}
        type="button"
      >
        Next EP
        <Icon name="chevron-right" size={12} />
      </button>
      {isMobile && (
        <button
          className={`${playerStyles.episodeNavBtn} ${playerStyles.episodePickerBtn}`}
          onClick={() => setIsEpisodeDrawerOpen(true)}
          type="button"
        >
          <Icon name="list-ul" size={12} />
          Episodes
        </button>
      )}
    </div>
  )
  const hasResumedRef = useRef(false)
  const progressSaveTimerRef = useRef<ReturnType<typeof setTimeout> | null>(null)
  const lastSavedTimeRef = useRef(0)
  const pendingSeekRef = useRef<number | null>(null)
  const handleResumeWatchedEpisode = useCallback(() => {
    pendingSeekRef.current = savedCt
    setReplayRequested(true)
    setShowCompleteModal(false)
  }, [savedCt])
  const streamKeyRef = useRef('')
  const hasSavedResumableProgress = hasResumableProgress(savedCt)
  const playbackPromptBlocked =
    !inRoom &&
    !hasResumedRef.current &&
    !replayRequested &&
    (showResumeModal ||
      showCompleteModal ||
      hasSavedResumableProgress ||
      showWatchedOverlay ||
      showWatchedPopup)
  const playbackPromptBlockedRef = useRef(playbackPromptBlocked)
  playbackPromptBlockedRef.current = playbackPromptBlocked
  const resumeCheckedRef = useRef(false)
  useEffect(() => {
    resumeCheckedRef.current = resumeChecked
  }, [resumeChecked])

  const saveVideoProgress = useCallback(
    (currentTime: number, duration: number) => {
      if (!mediaId || !duration || duration < 30) return
      const isWatched = isProgressCompleted(currentTime, duration)
      if (Math.abs(currentTime - lastSavedTimeRef.current) < 10 && !isWatched) return
      lastSavedTimeRef.current = currentTime
      saveProgress.mutate({
        mediaId,
        season,
        episode,
        currentTime: Math.floor(currentTime),
        duration: Math.floor(duration),
        completed: isWatched,
        title: details?.title ?? null,
        poster: details?.poster ?? null,
        backdrop: details?.backdrop ?? null,
        year: details?.year ?? null,
        overview: details?.overview ?? null,
        tmdbId: details?.id ?? null,
        mediaType: typeParam || 'tv',
        adult: details?.adult ? 1 : 0,
      })
    },
    [mediaId, season, episode, saveProgress, details, typeParam]
  )

  const updateUrlEpisode = useCallback(
    (nextSeason: number, nextEpisode: number) => {
      stopCalibration()
      const params = new URLSearchParams(searchParams)
      params.set('type', searchParams.get('type') || 'tv')
      params.set('s', String(nextSeason))
      params.set('e', String(nextEpisode))
      navigate(`${window.location.pathname}?${params.toString()}`)
    },
    [searchParams, navigate, stopCalibration]
  )

  const updateNextEpisodePrompt = useCallback(() => {
    const video = videoRef.current
    if (!video || isMovie || nextEpisodeNumber == null) {
      setShowNextEpisodePrompt(false)
      return
    }
    const duration = video.duration || 0
    const currentTime = video.currentTime || 0
    setShowNextEpisodePrompt(duration > 0 && currentTime / duration >= 0.8)
  }, [isMovie, nextEpisodeNumber, videoRef])

  const tvStreamQueryKey = useCallback(
    (targetSeason: number, targetEpisode: number) => [
      'tv-sources',
      source,
      isMovie ? 'movie' : 'tv',
      id,
      targetSeason,
      targetEpisode,
      selectedServer,
    ],
    [source, isMovie, id, selectedServer]
  )

  const fetchTvStreams = useCallback(
    async (targetSeason: number, targetEpisode: number): Promise<TvStreamResponse> => {
      if (!details || !id || !source) return { valid: false, sources: [] }
      const type = isMovie ? 'movie' : 'tv'
      const data = await trpcClient.tv.sources.query({
        provider: source,
        type,
        tmdbId: String(id),
        season: targetSeason,
        episode: targetEpisode,
        title: details.title || '',
        year: details.year || '',
        totalSeasons: String(details.number_of_seasons || 1),
        imdbId: details.imdb_id || '',
        ...(selectedServer ? { server: selectedServer } : {}),
      })
      return {
        valid: 'valid' in data ? data.valid : false,
        error: 'error' in data ? data.error : undefined,
        sources: data.sources,
        referer: 'referer' in data ? data.referer : undefined,
        audioTracks: data.audioTracks,
        subtitles: 'subtitles' in data ? data.subtitles : undefined,
        servers: 'servers' in data ? data.servers : undefined,
        server: 'server' in data ? data.server : undefined,
        embedUrl: 'embedUrl' in data ? data.embedUrl : undefined,
      }
    },
    [details, id, source, isMovie, selectedServer]
  )

  const prefetchNextTvEpisode = useCallback(() => {
    if (isMovie || !details || !id || !source || isEmbedProvider || nextEpisodeNumber == null)
      return
    const queryKey = tvStreamQueryKey(season, nextEpisodeNumber)
    if (queryClient.getQueryState(queryKey)?.status === 'success') return
    void queryClient.prefetchQuery({
      queryKey,
      queryFn: () => fetchTvStreams(season, nextEpisodeNumber),
      staleTime: 5 * 60 * 1000,
      gcTime: 30 * 60 * 1000,
    })
  }, [
    isMovie,
    details,
    id,
    source,
    isEmbedProvider,
    nextEpisodeNumber,
    season,
    queryClient,
    tvStreamQueryKey,
    fetchTvStreams,
  ])

  const handleVideoTimeUpdate = useCallback(() => {
    if (testClipActive) return
    updateNextEpisodePrompt()
    const video = videoRef.current
    if (!video || video.paused || video.ended) return
    if (video.duration > 0 && video.duration - video.currentTime <= 60) {
      prefetchNextTvEpisode()
    }
    if (progressSaveTimerRef.current) return
    progressSaveTimerRef.current = setTimeout(() => {
      progressSaveTimerRef.current = null
      saveVideoProgress(video.currentTime, video.duration || 0)
    }, 5000)
  }, [saveVideoProgress, videoRef, testClipActive, updateNextEpisodePrompt, prefetchNextTvEpisode])

  const handleVideoEnded = useCallback(() => {
    const video = videoRef.current
    if (!video || !details) return
    if (progressSaveTimerRef.current) clearTimeout(progressSaveTimerRef.current)
    progressSaveTimerRef.current = null
    saveVideoProgress(video.currentTime, video.duration || 0)

    if (followingHost) return

    if (nextEpisodeNumber != null) {
      if (isAutoplayEnabled) {
        setEpisode(nextEpisodeNumber)
        updateUrlEpisode(season, nextEpisodeNumber)
      }
      return
    }

    if (!isMovie && nextSeasonNumber == null && !isShowFinished) return

    setCompleteTitle(isMovie ? details.title : `${details.title} - Season ${season}`)
    setShowCompleteModal(true)
    hasResumedRef.current = true
  }, [
    isMovie,
    details,
    season,
    nextEpisodeNumber,
    nextSeasonNumber,
    isShowFinished,
    isAutoplayEnabled,
    saveVideoProgress,
    updateUrlEpisode,
    videoRef,
    followingHost,
  ])

  const { checkEnd, logDuration } = usePlaybackEnd({
    videoRef,
    sourceType: isEmbedProvider ? 'iframe' : undefined,
    resetKey: `${mediaId}:${season}:${episode}:${replayRequested}`,
    onEnd: handleVideoEnded,
  })

  const handleVideoPlay = useCallback(() => {
    player.actions.onPlay()
  }, [player.actions])

  const handleVideoPause = useCallback(() => {
    player.actions.onPause()
    const video = videoRef.current
    if (video && !video.ended) {
      saveVideoProgress(video.currentTime, video.duration || 0)
    }
  }, [player.actions, saveVideoProgress, videoRef])

  const handleVideoLoadedMetadata = useCallback(() => {
    const video = videoRef.current
    if (!video) return
    try {
      const storedVolume = parseFloat(profileStorage.getItem('playerVolume') || '')
      if (!isNaN(storedVolume)) video.volume = Math.max(0, Math.min(1, storedVolume))
      video.muted = profileStorage.getItem('playerMuted') === 'true'
    } catch {
      // ignore
    }
    if (pendingSeekRef.current != null && pendingSeekRef.current > 0) {
      try {
        video.currentTime = pendingSeekRef.current
      } catch {
        // ignore
      }
      pendingSeekRef.current = null
    }
    updateNextEpisodePrompt()
  }, [videoRef, updateNextEpisodePrompt])

  const applyPendingSeek = useCallback(() => {
    const video = videoRef.current
    if (video && pendingSeekRef.current != null && pendingSeekRef.current > 0) {
      try {
        video.currentTime = pendingSeekRef.current
      } catch {
        // ignore
      }
      pendingSeekRef.current = null
    }
  }, [videoRef])

  const handleResume = useCallback(() => {
    if (resumeTime > 0) pendingSeekRef.current = resumeTime
    const video = videoRef.current
    if (video && resumeTime > 0) {
      try {
        video.currentTime = resumeTime
        pendingSeekRef.current = null
      } catch {
        // ignore
      }
      video.play().catch(() => {})
    }
    setShowResumeModal(false)
    hasResumedRef.current = true
  }, [resumeTime, videoRef])

  const handleSkipResume = useCallback(() => {
    pendingSeekRef.current = null
    const video = videoRef.current
    if (video) {
      video.currentTime = 0
      video.play().catch(() => {})
    }
    setShowResumeModal(false)
    hasResumedRef.current = true
  }, [videoRef])

  const handleWatchNextEpisode = useCallback(() => {
    if (nextEpisodeNumber == null) return
    hasResumedRef.current = true
    setEpisode(nextEpisodeNumber)
    updateUrlEpisode(season, nextEpisodeNumber)
  }, [nextEpisodeNumber, season, updateUrlEpisode])

  const handleStartNextSeason = useCallback(() => {
    if (nextSeasonNumber == null) return
    setShowCompleteModal(false)
    hasResumedRef.current = true
    setSeason(nextSeasonNumber)
    setEpisode(1)
    updateUrlEpisode(nextSeasonNumber, 1)
  }, [nextSeasonNumber, updateUrlEpisode])

  const handleMoveTvToCompletedAndHome = useCallback(async () => {
    if (!mediaId) return
    try {
      if (inTvLibrary) {
        await updateTvStatus.mutateAsync({ id: mediaId, status: 'Completed' })
      } else if (details && id) {
        await addTvBookmark.mutateAsync({
          tmdbId: Number(id),
          mediaType: typeParam || 'tv',
          title: details.title,
          poster: details.poster,
          backdrop: details.backdrop,
          year: details.year,
          overview: details.overview,
          adult: details.adult,
          status: 'Completed',
          silent: true,
        })
        toast.success('Moved to Completed')
      }
      setShowCompleteModal(false)
      navigate('/')
    } catch {
      // ignore
    }
  }, [mediaId, inTvLibrary, updateTvStatus, addTvBookmark, details, id, typeParam, navigate])

  useEffect(() => {
    hasResumedRef.current = false
    resumeEvaluatedKeyRef.current = null
    setShowResumeModal(false)
    setShowNextEpisodePrompt(false)
    setResumeTime(0)
    setResumeChecked(false)
    setReplayRequested(false)
    resumeCheckedRef.current = false
    pendingSeekRef.current = null
    lastSavedTimeRef.current = 0
  }, [mediaId, season, episode])

  useEffect(() => {
    streamKeyRef.current = currentStreamKey
  }, [currentStreamKey])

  useEffect(() => {
    if (resumeFetched) {
      setResumeChecked(true)
      resumeCheckedRef.current = true
    }
  }, [resumeFetched, mediaId, season, episode])

  useEffect(() => {
    if (inRoom) return
    if (resumeFetching || !savedProgress || hasResumedRef.current) return
    const epKey = `${mediaId}:${season}:${episode}`
    if (resumeEvaluatedKeyRef.current === epKey) return
    resumeEvaluatedKeyRef.current = epKey
    const c = savedProgress as { currentTime?: number; duration?: number; completed?: number }
    const ct = c.currentTime ?? 0
    if (
      hasResumableProgress(ct) &&
      c.completed !== 1 &&
      !isProgressCompleted(ct, c.duration ?? 0)
    ) {
      setResumeTime(ct)
      setShowResumeModal(true)
    }
  }, [savedProgress, resumeFetching, mediaId, season, episode, inRoom])

  useEffect(() => {
    if (!inRoom && showResumeModal && videoRef.current) {
      videoRef.current.pause()
    }
  }, [showResumeModal, videoRef, inRoom])

  useEffect(() => {
    if (!inRoom && showWatchedPopup && videoRef.current) {
      videoRef.current.pause()
    }
  }, [showWatchedPopup, videoRef, inRoom])

  useEffect(() => {
    if (
      (showWatchedOverlay || showWatchedPopup || showCompleteOverlay) &&
      player.state.isFullscreen
    ) {
      player.actions.toggleFullscreen()
    }
  }, [
    showWatchedOverlay,
    showWatchedPopup,
    showCompleteOverlay,
    player.state.isFullscreen,
    player.actions,
  ])

  useEffect(() => {
    const video = videoRef.current
    return () => {
      if (progressSaveTimerRef.current) clearTimeout(progressSaveTimerRef.current)
      progressSaveTimerRef.current = null
      if (!video?.ended && player.engine.getState().duration > 0) {
        saveVideoProgress(
          player.engine.getTimeline().currentTime,
          player.engine.getState().duration
        )
      }
    }
  }, [player.engine, saveVideoProgress, videoRef])

  const pickDefaultSubtitle = useCallback((subs: SubtitleTrack[]): number => {
    let lastKey: string | null = null
    let enabled = true
    try {
      lastKey = profileStorage.getItem('tvLastSubtitle')
      enabled = profileStorage.getItem('tvSubtitlesEnabled') !== 'false'
    } catch {
      // ignore
    }
    return pickSubtitleIndex(subs, { lastKey, enabled })
  }, [])

  const persistSubtitlePick = useCallback((pick: number, subs?: SubtitleTrack[]) => {
    if (pick < 0) return
    try {
      profileStorage.setItem('tvSubtitlesEnabled', 'true')
      profileStorage.setItem('tvSelectedSubtitle', String(pick))
      const chosen = subs?.[pick]
      if (chosen) profileStorage.setItem('tvLastSubtitle', subtitleKey(chosen))
    } catch {
      // ignore
    }
  }, [])

  const pickDefaultAudio = useCallback((tracks: AudioTrack[]): number => {
    if (tracks.length === 0) return 0
    let lastKey: string | null = null
    try {
      lastKey = profileStorage.getItem('tvLastAudio')
    } catch {
      // ignore
    }
    if (lastKey) {
      const exact = tracks.findIndex((t) => subtitleKey(t) === lastKey)
      if (exact >= 0) return exact
      const sep = lastKey.indexOf('|||')
      const lastLang = sep >= 0 ? lastKey.slice(0, sep) : lastKey
      const lastLabel = sep >= 0 ? lastKey.slice(sep + 3) : lastKey
      const fuzzy = tracks.findIndex((t) => t.language === lastLang || t.label === lastLabel)
      if (fuzzy >= 0) return fuzzy
    }
    return pickSubtitleIndex(tracks, { lastKey: null, enabled: true })
  }, [])

  const pickDefaultQuality = useCallback((streams: { quality?: string }[]): number => {
    let lastQuality: string | null = null
    try {
      lastQuality = profileStorage.getItem('tvLastQuality')
    } catch {
      // ignore
    }
    if (!lastQuality || streams.length === 0) return 0
    const exact = streams.findIndex((s) => (s.quality || '') === lastQuality)
    if (exact >= 0) return exact
    const pickHeight = (q?: string): number => {
      const m = /(\d{3,4})/.exec(q || '')
      return m ? parseInt(m[1], 10) : 0
    }
    const wanted = pickHeight(lastQuality)
    if (!wanted) return 0
    let best = 0
    let bestDiff = Infinity
    streams.forEach((s, i) => {
      const h = pickHeight(s.quality)
      const diff = Math.abs(h - wanted)
      if (h > 0 && diff < bestDiff) {
        bestDiff = diff
        best = i
      }
    })
    return best
  }, [])

  const { data: tvProgress } = useTvProgress(mediaId || undefined)
  const watchedEpisodeIds = useMemo(() => {
    const rows = tvProgress?.progress ?? []
    return rows
      .filter(
        (row) =>
          row.season === season &&
          (row.completed === 1 || isProgressCompleted(row.currentTime, row.duration))
      )
      .map((row) => String(row.episode))
  }, [tvProgress, season])

  const tvEpisodeItems = useMemo<EpisodeListItem[]>(
    () =>
      episodes.map((ep) => ({
        id: String(ep.episode_number),
        label: `Episode ${ep.episode_number}`,
        sublabel: ep.name || undefined,
        thumbnail: ep.still_path ? `https://image.tmdb.org/t/p/w185${ep.still_path}` : undefined,
      })),
    [episodes]
  )

  const genreNames = useMemo(
    () => (details?.genres ?? []).map((g) => g.name).slice(0, 5),
    [details]
  )
  const nextAiringText = useMemo(() => {
    const next = nextAiring ?? details?.next_episode_to_air ?? null
    if (!next || !next.air_date) return null
    const date = new Date(`${next.air_date}T00:00:00`)
    if (isNaN(date.getTime())) return null
    const label = date.toLocaleDateString('en-US', {
      month: 'short',
      day: 'numeric',
      year: 'numeric',
    })
    const base = `Next episode: S${next.season_number} E${next.episode_number} · ${label}`
    const target = next.air_timestamp
    if (typeof target !== 'number' || target <= 0) return base
    let diff = Math.floor((target - countdownNowMs) / 1000)
    if (diff <= 0) return null
    const days = Math.floor(diff / 86400)
    diff %= 86400
    const hours = Math.floor(diff / 3600)
    diff %= 3600
    const minutes = Math.floor(diff / 60)
    const seconds = diff % 60
    const tick = `${days}d ${hours}h ${String(minutes).padStart(2, '0')}m ${String(seconds).padStart(2, '0')}s`
    return `${base} · in ${tick}`
  }, [nextAiring, details, countdownNowMs])
  const metaRow = useMemo(
    () =>
      [
        details?.year,
        details?.status,
        details?.number_of_seasons
          ? `${details.number_of_seasons} Season${details.number_of_seasons > 1 ? 's' : ''}`
          : null,
        details?.number_of_episodes ? `${details.number_of_episodes} Episodes` : null,
        nextAiringText,
      ].filter(Boolean) as string[],
    [details, nextAiringText]
  )

  useEffect(() => {
    if (followingHost) return
    if (tvProviders.length === 0) return
    if (!tvProviders.some((p) => p.id === source)) {
      const next = tvProviders.find((p) => p.tier === 'direct')?.id ?? tvProviders[0].id
      setSource(next)
      try {
        profileStorage.setItem('tvProvider', next)
      } catch {
        // ignore
      }
    }
  }, [tvProviders, source, followingHost])

  useEffect(() => {
    setLiveServers([])
    setEmbedFallbackUrl('')
    setEmbedResolvedUrl('')
    setEmbedSelected(false)
  }, [source])

  useEffect(() => {
    if (followingHost) return
    if (activeServers.length === 0) return
    if (!activeServers.includes(selectedServer)) {
      setSelectedServer(activeServers[0])
      try {
        profileStorage.setItem('tvServer', activeServers[0])
      } catch {
        // ignore
      }
    }
  }, [activeServers, selectedServer, followingHost])

  useEffect(() => {
    if (!id) {
      setDetails(null)
      setStreams([])
      setStreamsEpisodeKey('')
      setStreamError('')
      setIframeUrl('')
      return
    }

    const itemId = Number(id)
    const mediaType = typeParam || 'tv'
    setDetails(null)
    setStreams([])
    setStreamsEpisodeKey('')
    setStreamError('')
    setIframeUrl('')
    const sParam = parseInt(searchParamsRef.current.get('s') || '', 10)
    const eParam = parseInt(searchParamsRef.current.get('e') || '', 10)
    setSeason(isNaN(sParam) ? 1 : sParam)
    setEpisode(isNaN(eParam) ? 1 : eParam)
    setQualityIdx(0)

    trpcClient.tv.details
      .query({ type: mediaType, id: String(itemId) })
      .then((d) => {
        const mapped: TvDetails = {
          id: d.id,
          title: d.title || '',
          overview: d.overview || '',
          vote_average: d.vote_average,
          year: d.year,
          poster: d.poster,
          backdrop: d.backdrop,
          imdb_id: d.imdb_id || undefined,
          adult: d.adult,
          status: d.status,
          in_production: d.in_production,
          seasons: d.seasons,
          number_of_seasons: d.number_of_seasons,
          number_of_episodes: d.number_of_episodes,
          first_air_date: d.first_air_date,
          last_air_date: d.last_air_date,
          next_episode_to_air: d.next_episode_to_air,
          last_episode_to_air: d.last_episode_to_air,
        }
        setDetails(mapped)
        setNextAiring(null)
        if (mapped.seasons && mapped.seasons.length > 0 && isNaN(sParam)) {
          const firstStorySeason =
            mapped.seasons.find((s) => s.season_number === 1)?.season_number ??
            mapped.seasons[0].season_number
          setSeason(firstStorySeason)
        }
      })
      .catch(() => {
        // ignore
      })
  }, [id, typeParam])

  useEffect(() => {
    if (!details || !id) return
    const isTV = details.seasons !== undefined || details.number_of_seasons !== undefined
    if (!isTV) {
      setEpisodes([])
      return
    }
    const eParam = parseInt(searchParams.get('e') || '', 10)
    setNextAiring(null)
    trpcClient.tv.episodes
      .query({ id: String(id), season: String(season) })
      .then((d) => {
        const eps: Episode[] = (d.episodes || []).map((ep) => ({
          episode_number: ep.episode_number,
          name: ep.name || '',
          vote_average: ep.vote_average,
          overview: ep.overview || '',
          still_path: ep.still_path || '',
        }))
        setEpisodes(eps)
        setNextAiring(d.nextAiring ?? null)
        if (eps.length === 0) return
        setEpisode((prev) => {
          if (!isNaN(eParam) && eps.some((ep) => ep.episode_number === eParam)) return eParam
          if (eps.some((ep) => ep.episode_number === prev)) return prev
          return eps[0].episode_number
        })
      })
      .catch(() => {
        // ignore
      })
  }, [details, id, season, searchParams])

  useEffect(() => {
    if (!isEmbedProvider || !details || !id) return
    const type = isMovie ? 'movie' : 'tv'
    fetchApi(`/api/tv/embed/${source}/${type}/${id}?season=${season}&episode=${episode}`)
      .then((data: { url?: string }) => {
        if (!data.url) return
        setIframeUrl(data.url)
        return fetchApi(`/api/resolve?url=${encodeURIComponent(data.url)}`).then((resolved) => {
          if (resolved.finalUrl) setIframeUrl(resolved.finalUrl)
        })
      })
      .catch(() => {})
  }, [source, details, id, season, episode, isMovie, isEmbedProvider])

  const loadStreams = useCallback(async () => {
    if (!details || !id || !source || isEmbedProvider) return
    if (details.adult && !hasMatureConsent) return
    const episodeKey = currentStreamKey
    setStreamLoading(true)
    setStreamError('')
    if (streamsRef.current.length === 0) {
      setStreams([])
      setQualityIdx(0)
      setAudioTracks([])
      setSubtitles([])
    }

    try {
      const data = await queryClient.fetchQuery({
        queryKey: tvStreamQueryKey(season, episode),
        queryFn: () => fetchTvStreams(season, episode),
        staleTime: 5 * 60 * 1000,
        gcTime: 30 * 60 * 1000,
      })
      if (streamKeyRef.current !== episodeKey) {
        return
      }
      setStreamLoading(false)
      if (!data.valid || !data.sources?.length) {
        setStreamError(
          data.error
            ? `${data.error}`
            : activeServers.length > 0
              ? `No streams from ${selectedServer}. Try another server.`
              : 'No streams available.'
        )
        return
      }
      if (inRoom && selectedServer && data.server && data.server !== selectedServer) {
        setStreams([])
        setStreamError(
          "The host's selected server is unavailable. Automatic source switching is disabled in watch-along rooms."
        )
        return
      }
      if (!followingHost && !selectedServer && data.server) setSelectedServer(data.server)
      const directSources = inRoom
        ? data.sources.filter((stream) => stream.type === 'hls')
        : data.sources
      if (inRoom && directSources.length === 0) {
        setStreams([])
        setStreamError(
          'The room requires a direct HLS source. No compatible stream is available here.'
        )
        return
      }
      setStreams(directSources)
      setStreamServer(data.server || selectedServer)
      setStreamsEpisodeKey(episodeKey)
      if (data.servers?.length) setLiveServers(data.servers)
      if (data.embedUrl) setEmbedFallbackUrl(data.embedUrl)
      setQualityIdx(pickDefaultQuality(directSources))
      if (data.referer) setReferer(data.referer)
      const tracks = data.audioTracks || []
      setAudioTracks(tracks)
      setSelectedAudioTrack(tracks.length > 0 ? pickDefaultAudio(tracks) : 0)
      const subs = (data.subtitles || []).map((s) => ({ ...s, source: 'provider' as const }))
      setSubtitles(subs)
      if (subs.length > 0) {
        const pick = pickDefaultSubtitle(subs)
        setSelectedSubtitle(pick)
        if (pick >= 0) persistSubtitlePick(pick, subs)
      } else {
        setSelectedSubtitle(-1)
      }
      const type = isMovie ? 'movie' : 'tv'
      const subId = id
      trpcClient.tv.subtitles
        .query({ type, tmdbId: String(subId), season: String(season), episode: String(episode) })
        .then((sd) => {
          if (streamKeyRef.current !== episodeKey) return
          const osSubs = (Array.isArray(sd.subtitles) ? sd.subtitles : []).map((s) => ({
            ...s,
            source: 'provider' as const,
          }))
          if (osSubs.length === 0) return
          setSubtitles((prev) => {
            const merged = [...prev, ...osSubs.filter((s) => !prev.some((p) => p.url === s.url))]
            if (prev.length === 0 && merged.length > 0) {
              Promise.resolve().then(() => {
                if (streamKeyRef.current !== episodeKey) return
                const pick = pickDefaultSubtitle(merged)
                if (pick >= 0) {
                  setSelectedSubtitle(pick)
                  persistSubtitlePick(pick, merged)
                }
              })
            }
            return merged
          })
        })
        .catch(() => {})
      setStreamError('')
    } catch (e) {
      if (streamKeyRef.current !== episodeKey) return
      setStreamLoading(false)
      setStreamError(e instanceof Error ? e.message : 'Failed to load streams.')
    }
  }, [
    details,
    id,
    source,
    season,
    episode,
    isMovie,
    isEmbedProvider,
    hasMatureConsent,
    activeServers,
    selectedServer,
    pickDefaultSubtitle,
    persistSubtitlePick,
    pickDefaultAudio,
    pickDefaultQuality,
    queryClient,
    tvStreamQueryKey,
    fetchTvStreams,
    currentStreamKey,
    inRoom,
    followingHost,
  ])

  const rememberPosition = useCallback(() => {
    const video = videoRef.current
    if (video && !isNaN(video.currentTime)) pendingSeekRef.current = video.currentTime
  }, [videoRef])

  const handleServerSelect = useCallback(
    (server: string) => {
      if (followingHost || (inRoom && server === 'Embed')) return
      if (server === 'Embed') {
        setEmbedSelected(true)
        return
      }
      rememberPosition()
      setEmbedSelected(false)
      setSelectedServer(server)
      try {
        profileStorage.setItem('tvServer', server)
      } catch {
        // ignore
      }
      setStreamError('')
    },
    [rememberPosition, followingHost, inRoom]
  )

  const handleSourceSelect = useCallback((newSource: string) => {
    setSource(newSource)
    try {
      profileStorage.setItem('tvProvider', newSource)
    } catch {
      // ignore
    }
  }, [])

  useEffect(() => {
    if (source && details && !isEmbedProvider) {
      loadStreams()
    }
  }, [source, details, loadStreams, isEmbedProvider])

  useEffect(() => {
    if (showWatchedOverlay) {
      player.engine.unload()
      return
    }
    if (!videoRef.current) return
    hlsRef.current = null
    if (isEmbedProvider || selectedIsIframe || (inRoom && streams[qualityIdx]?.type !== 'hls')) {
      player.engine.unload()
      return
    }
    if (testClipActive && !inRoom) {
      return player.engine.loadSource(
        { url: '/av-sync-test.mp4' },
        { autoPlay: !playbackPromptBlockedRef.current }
      )
    }
    if (calibReturnRef.current != null) {
      pendingSeekRef.current = calibReturnRef.current
      calibReturnRef.current = null
    }

    const sameEpisode = streamsEpisodeKey === currentStreamKey
    if (sameEpisode && pendingSeekRef.current == null && !playbackPromptBlockedRef.current) {
      try {
        const video = videoRef.current
        if (video && !video.ended && video.currentTime > 1)
          pendingSeekRef.current = video.currentTime
      } catch {
        // ignore
      }
    }

    const resumePosition = pendingSeekRef.current ?? 0

    const currentUrl =
      !streamLoading && streamsEpisodeKey === currentStreamKey
        ? selectedIsIframe
          ? ''
          : streams[qualityIdx]?.url || ''
        : ''
    if (!currentUrl) {
      try {
        videoRef.current?.pause()
        videoRef.current?.removeAttribute('src')
        videoRef.current?.load()
      } catch {
        // ignore
      }
      return
    }

    const video = videoRef.current
    video.pause()
    video.removeAttribute('src')
    video.load()
    player.actions.resetMediaState()

    const proxiedUrl = `/api/tv/stream-proxy?url=${encodeURIComponent(currentUrl)}&referer=${encodeURIComponent(referer)}&provider=${encodeURIComponent(source)}`

    const lowMemory = isConstrainedDevice() || document.body.classList.contains('low-end')
    const bufTarget = lowMemory ? 60 : 180
    const disposeSource = player.engine.loadSource(
      { url: proxiedUrl, hls: streams[qualityIdx]?.type === 'hls' },
      {
        hlsConfig: {
          enableWorker: true,
          lowLatencyMode: false,
          startPosition: resumePosition > 0 ? resumePosition : -1,
          maxBufferLength: bufTarget,
          maxMaxBufferLength: bufTarget + (lowMemory ? 30 : 60),
          backBufferLength: lowMemory ? 30 : 60,
          maxBufferSize: (lowMemory ? 120 : 360) * 1000 * 1000,
          fragLoadPolicy: {
            default: {
              maxTimeToFirstByteMs: 15000,
              maxLoadTimeMs: 45000,
              timeoutRetry: { maxNumRetry: 2, retryDelayMs: 0, maxRetryDelayMs: 0 },
              errorRetry: { maxNumRetry: 3, retryDelayMs: 800, maxRetryDelayMs: 6000 },
            },
          },
          manifestLoadPolicy: {
            default: {
              maxTimeToFirstByteMs: 10000,
              maxLoadTimeMs: 25000,
              timeoutRetry: { maxNumRetry: 1, retryDelayMs: 500, maxRetryDelayMs: 2000 },
              errorRetry: { maxNumRetry: 2, retryDelayMs: 800, maxRetryDelayMs: 4000 },
            },
          },
        },
        onHls: (hls, HlsClass) => {
          hlsRef.current = hls
          const readSubtitlePreference = (): { enabled: boolean; index: number } => {
            let enabled = false
            let index = 0
            try {
              enabled = profileStorage.getItem('tvSubtitlesEnabled') === 'true'
              const stored = parseInt(profileStorage.getItem('tvSelectedSubtitle') || '0', 10)
              if (!isNaN(stored) && stored >= 0) index = stored
            } catch {
              // ignore
            }
            return { enabled, index }
          }
          const applySubtitlePreference = () => {
            if (typeof hls.subtitleTrack !== 'number') return
            if (manualTrackElsRef.current.length > 0) {
              hls.subtitleTrack = -1
              return
            }
            const tracks = Array.isArray(hls.subtitleTracks) ? hls.subtitleTracks : []
            if (tracks.length === 0) {
              hls.subtitleTrack = -1
              return
            }
            const pref = readSubtitlePreference()
            if (pref.enabled) {
              const target = pref.index < tracks.length ? pref.index : 0
              hls.subtitleTrack = target
              setSelectedSubtitle(target)
              suppressNativeSubtitles()
            } else {
              hls.subtitleTrack = -1
            }
          }
          bindHlsAudioTracks(hls as unknown as HlsAudioHost, HlsClass.Events, {
            getWant: () => selectedAudioTrackRef.current,
            onResolve: (id) => setSelectedAudioTrack(id),
          })
          hls.on(HlsClass.Events.MANIFEST_PARSED, applySubtitlePreference)
          hls.on(HlsClass.Events.SUBTITLE_TRACKS_UPDATED, () => {
            applySubtitlePreference()
          })
          hls.on(HlsClass.Events.SUBTITLE_TRACK_SWITCH, (_e, data) => {
            if (manualTrackElsRef.current.length > 0) {
              if (data.id !== -1) {
                try {
                  hls.subtitleTrack = -1
                } catch {
                  // ignore
                }
              }
              return
            }
            const tracks = Array.isArray(hls.subtitleTracks) ? hls.subtitleTracks : []
            if (tracks.length === 0) return
            if (data.id === -1) {
              const pref = readSubtitlePreference()
              if (pref.enabled) {
                const target = pref.index < tracks.length ? pref.index : 0
                hls.subtitleTrack = target
                return
              }
            }
            setSelectedSubtitle(data.id)
            suppressNativeSubtitles()
          })
        },
        onReady: () => {
          if (resumePosition > 0 || (!playbackPromptBlockedRef.current && resumeCheckedRef.current))
            void player.engine.play()
        },
        onError: (error) => {
          setStreamError(error.message)
          setStreamLoading(false)
          hlsRef.current = null
        },
      }
    )
    const handleVideoError = () => {
      const err = video.error
      const code = err?.code
      const msg =
        code === 4 ? 'Video source not supported or not found' : 'Failed to load video stream'
      setStreamError(
        `${msg}. The source may be invalid or expired. Try switching source or reloading.`
      )
      setStreamLoading(false)
    }
    video.addEventListener('error', handleVideoError)
    return () => {
      disposeSource()
      hlsRef.current = null
      video.removeEventListener('error', handleVideoError)
    }
  }, [
    streams,
    streamsEpisodeKey,
    streamLoading,
    qualityIdx,
    source,
    referer,
    isEmbedProvider,
    selectedIsIframe,
    videoRef,
    calibReturnRef,
    testClipActive,
    mediaId,
    season,
    episode,
    applyPendingSeek,
    suppressNativeSubtitles,
    player.actions,
    player.engine,
    currentStreamKey,
    inRoom,
    showWatchedOverlay,
  ])

  useEffect(() => {
    if (
      followingHost ||
      !resumeChecked ||
      showResumeModal ||
      showCompleteModal ||
      playbackPromptBlocked ||
      isEmbedProvider ||
      testClipActive
    )
      return
    const video = videoRef.current
    if (!video || !video.paused || video.ended || video.readyState < 1) return
    applyPendingSeek()
    void player.engine.play()
  }, [
    resumeChecked,
    showResumeModal,
    showCompleteModal,
    playbackPromptBlocked,
    isEmbedProvider,
    testClipActive,
    applyPendingSeek,
    videoRef,
    followingHost,
    player.engine,
  ])

  useEffect(() => {
    const hls = hlsRef.current
    if (!hls || typeof hls.audioTrack !== 'number') return
    hls.audioTrack = selectedAudioTrack
  }, [selectedAudioTrack])

  useEffect(() => {
    const hls = hlsRef.current
    if (!hls || typeof hls.subtitleTrack !== 'number') return
    if (!Array.isArray(hls.subtitleTracks) || hls.subtitleTracks.length === 0) return
    if (manualTrackElsRef.current.length > 0) return
    if (selectedSubtitle >= 0) hls.subtitleTrack = selectedSubtitle
    else hls.subtitleTrack = -1
  }, [selectedSubtitle])

  useEffect(() => {
    const video = videoRef.current
    if (!video || isEmbedProvider) return
    video.querySelectorAll('track').forEach((el) => el.remove())
    manualTrackElsRef.current = []
    if (subtitles.length === 0) return
    subtitles.forEach((sub) => {
      const track = document.createElement('track')
      track.kind = 'subtitles'
      track.label = sub.label || sub.language || 'Unknown'
      track.srclang = sub.language || sub.label || 'en'
      const isOpenSub = sub.source === 'opensub'
      const ref = isOpenSub ? '' : referer
      const scrape = isOpenSub ? '&scrape=1' : ''
      const enc = sub.encoding ? `&enc=${encodeURIComponent(sub.encoding)}` : ''
      const subUrl = `/api/subtitle-proxy?url=${encodeURIComponent(sub.url)}&referer=${encodeURIComponent(ref)}${scrape}${enc}`
      track.src = subUrl
      track.addEventListener('load', () => {
        const idx = manualTrackElsRef.current.indexOf(track)
        const t = track.track as unknown as { mode?: string } | null
        if (t && idx >= 0) {
          const selected = idx === selectedSubtitleRef.current
          t.mode = selected && !subtitleOverlayActiveRef.current ? 'showing' : 'hidden'
        }
      })
      video.appendChild(track)
      manualTrackElsRef.current.push(track)
    })
    if (subtitles.length > 0) {
      try {
        const hls = hlsRef.current
        if (hls && typeof hls.subtitleTrack === 'number' && hls.subtitleTrack !== -1) {
          hls.subtitleTrack = -1
        }
      } catch {
        // ignore
      }
    }
  }, [subtitles, referer, isEmbedProvider, source, selectedServer, videoRef])

  useEffect(() => {
    const video = videoRef.current
    if (!video || isEmbedProvider) return
    const hls = hlsRef.current
    if (
      manualTrackElsRef.current.length > 0 &&
      hls &&
      typeof hls.subtitleTrack === 'number' &&
      Array.isArray(hls.subtitleTracks) &&
      hls.subtitleTracks.length > 0
    ) {
      hls.subtitleTrack = -1
    }
    const sync = () => {
      const fittedSize = fitSubtitleSize(player.state.subtitleFontSize, video.clientHeight || 720)
      const baseLine = Math.max(0, Math.min(100, 100 - player.state.subtitlePosition))
      const cueMetrics = () => {
        const px = fittedSize * 16
        const h = video.videoHeight || video.clientHeight || 720
        const w = video.videoWidth || video.clientWidth || 1280
        return {
          step: ((px * 1.3) / h) * 100,
          chars: Math.max(20, Math.floor(w / (px * 0.55))),
        }
      }
      const setCueLine = (cue: TextTrackCue, line: number) => {
        const vttCue = cue as VTTCue
        vttCue.snapToLines = false
        vttCue.line = line
      }
      const positionTrack = (track: TextTrack) => {
        if (!track.cues) return
        Array.from(track.cues).forEach((cue) => setCueLine(cue, baseLine))
        const active = Array.from(track.activeCues ?? [])
        if (active.length <= 1) {
          active.forEach((cue) => setCueLine(cue, baseLine))
          return
        }
        const { step, chars } = cueMetrics()
        let line = baseLine
        for (let i = active.length - 1; i >= 0; i--) {
          const text = String((active[i] as { text?: unknown }).text ?? '').replace(/<[^>]*>/g, '')
          const visual = text
            .split('\n')
            .reduce((count, segment) => count + Math.max(1, Math.ceil(segment.length / chars)), 0)
          line = Math.max(0, line - visual * step)
          setCueLine(active[i], line)
          line -= step * 0.4
        }
      }

      const els = manualTrackElsRef.current
      if (els.length > 0) {
        els.forEach((el, idx) => {
          const t = el.track as unknown as TextTrack | null
          if (!t) return
          const selected = idx === selectedSubtitle
          t.mode = selected && !subtitleOverlayActive ? 'showing' : 'hidden'
          if (selected && !subtitleOverlayActive) positionTrack(t)
        })
        return
      }
      const tracks = Array.from(video.textTracks)
      if (tracks.length === 0) return
      tracks.forEach((track, idx) => {
        const selected = idx === selectedSubtitle
        track.mode = selected && !subtitleOverlayActive ? 'showing' : 'hidden'
        if (selected && !subtitleOverlayActive) positionTrack(track)
      })
    }
    sync()
    const handleAddTrack = () => sync()
    video.textTracks.addEventListener('addtrack', handleAddTrack)
    video.addEventListener('loadedmetadata', sync, { once: true } as AddEventListenerOptions)
    const timeout = window.setTimeout(sync, 600)
    return () => {
      video.textTracks.removeEventListener('addtrack', handleAddTrack)
      video.removeEventListener('loadedmetadata', sync)
      window.clearTimeout(timeout)
    }
  }, [
    selectedSubtitle,
    subtitles,
    isEmbedProvider,
    source,
    videoRef,
    subtitleOverlayActive,
    player.state.subtitleFontSize,
    player.state.subtitlePosition,
  ])

  useEffect(() => {
    if (!subtitleOverlayActive) return
    const video = videoRef.current
    const overlay = subtitleOverlayRef.current
    if (!video || !overlay) return

    const subtitleOffsetSec = subtitleDelayMs / 1000
    const videoDelaySec = effectiveVideoDelayMs / 1000
    const attachedTracks = new Set<TextTrack>()
    let lastCues: TextTrackCue[] = []
    let lastWidth = -1
    let lastHeight = -1
    let lastIntrinsicWidth = -1
    let lastIntrinsicHeight = -1
    let frameHandle = 0
    let animationHandle = 0
    let stopped = false

    const getSelectedTrack = (): TextTrack | null => {
      const index = selectedSubtitleRef.current
      if (index < 0) return null
      const manualTracks = manualTrackElsRef.current
      if (manualTracks.length > 0) {
        return (manualTracks[index]?.track as unknown as TextTrack | null) ?? null
      }
      return Array.from(video.textTracks)[index] ?? null
    }

    const getCuesAtTime = (track: TextTrack, time: number): TextTrackCue[] => {
      const cueList = track.cues
      if (!cueList || cueList.length === 0) return Array.from(track.activeCues ?? [])

      let low = 0
      let high = cueList.length
      while (low < high) {
        const mid = (low + high) >>> 1
        if (cueList[mid].endTime + subtitleOffsetSec < time) low = mid + 1
        else high = mid
      }

      const active: TextTrackCue[] = []
      for (let i = low; i < cueList.length; i++) {
        const cue = cueList[i]
        if (cue.startTime + subtitleOffsetSec > time) break
        if (cue.endTime + subtitleOffsetSec >= time) active.push(cue)
      }
      return active
    }

    const renderCues = () => {
      const track = getSelectedTrack()
      const timelineTime = video.currentTime - videoDelaySec
      const cues = track ? getCuesAtTime(track, timelineTime) : []
      const width = video.clientWidth
      const height = video.clientHeight
      const intrinsicWidth = video.videoWidth
      const intrinsicHeight = video.videoHeight
      const cuesUnchanged =
        cues.length === lastCues.length && cues.every((cue, index) => cue === lastCues[index])
      if (
        cuesUnchanged &&
        width === lastWidth &&
        height === lastHeight &&
        intrinsicWidth === lastIntrinsicWidth &&
        intrinsicHeight === lastIntrinsicHeight
      ) {
        return
      }

      lastCues = cues
      lastWidth = width
      lastHeight = height
      lastIntrinsicWidth = intrinsicWidth
      lastIntrinsicHeight = intrinsicHeight
      overlay.textContent = ''
      if (cues.length === 0) return

      const subtitleStyle: SubtitleStyleSettings = {
        font: player.state.subtitleFont,
        fontSize: fitSubtitleSize(player.state.subtitleFontSize, height),
        position: player.state.subtitlePosition,
        bgOpacity: player.state.subtitleBgOpacity,
        bgColor: player.state.subtitleBgColor,
        textColor: player.state.subtitleTextColor,
        edge: player.state.subtitleEdge,
        outlineWidth: player.state.subtitleOutlineWidth,
        outlineColor: player.state.subtitleOutlineColor,
        bold: player.state.subtitleBold,
      }
      const baseCss = buildOverlayCss(subtitleStyle)
      const baseBottomPx = subtitleBottomPx(video, subtitleStyle.position)
      cues.forEach((cue, index) => {
        const raw = String((cue as { text?: unknown }).text ?? '')
        if (!stripCueTags(raw).trim()) return
        const div = document.createElement('div')
        const stackOffset = (cues.length - 1 - index) * 1.7
        div.style.cssText = `${baseCss}\nbottom: calc(${baseBottomPx}px + ${stackOffset}em);`
        div.innerHTML = renderCueHtml(raw)
        overlay.appendChild(div)
      })
    }

    const attachCueListeners = () => {
      Array.from(video.textTracks).forEach((track) => {
        if (attachedTracks.has(track)) return
        attachedTracks.add(track)
        track.addEventListener('cuechange', renderCues)
      })
    }

    const handleTrackChange = () => {
      attachCueListeners()
      renderCues()
    }

    const startAnimationLoop = () => {
      if (stopped || animationHandle) return
      const tick = () => {
        animationHandle = 0
        if (stopped || video.paused || video.ended) return
        renderCues()
        startAnimationLoop()
      }
      animationHandle = window.requestAnimationFrame(tick)
    }

    const frameVideo = video as HTMLVideoElement & {
      requestVideoFrameCallback?: (callback: (now: number) => void) => number
      cancelVideoFrameCallback?: (handle: number) => void
    }
    const onVideoFrame = () => {
      frameHandle = 0
      renderCues()
      if (!stopped && frameVideo.requestVideoFrameCallback) {
        frameHandle = frameVideo.requestVideoFrameCallback(onVideoFrame)
      }
    }
    const startPlaybackUpdates = () => {
      renderCues()
      if (frameVideo.requestVideoFrameCallback) {
        if (!frameHandle) frameHandle = frameVideo.requestVideoFrameCallback(onVideoFrame)
      } else {
        startAnimationLoop()
      }
    }

    attachCueListeners()
    video.textTracks.addEventListener('addtrack', handleTrackChange)
    video.textTracks.addEventListener('removetrack', handleTrackChange)
    video.addEventListener('timeupdate', renderCues)
    video.addEventListener('seeked', renderCues)
    video.addEventListener('loadedmetadata', renderCues)
    video.addEventListener('play', startPlaybackUpdates)
    const trackElements = Array.from(video.querySelectorAll('track'))
    trackElements.forEach((element) => element.addEventListener('load', renderCues))
    const resizeObserver =
      typeof ResizeObserver === 'undefined' ? null : new ResizeObserver(() => renderCues())
    resizeObserver?.observe(video)
    renderCues()
    startPlaybackUpdates()

    return () => {
      stopped = true
      attachedTracks.forEach((track) => track.removeEventListener('cuechange', renderCues))
      video.textTracks.removeEventListener('addtrack', handleTrackChange)
      video.textTracks.removeEventListener('removetrack', handleTrackChange)
      video.removeEventListener('timeupdate', renderCues)
      video.removeEventListener('seeked', renderCues)
      video.removeEventListener('loadedmetadata', renderCues)
      video.removeEventListener('play', startPlaybackUpdates)
      trackElements.forEach((element) => element.removeEventListener('load', renderCues))
      resizeObserver?.disconnect()
      if (animationHandle) window.cancelAnimationFrame(animationHandle)
      if (frameHandle && frameVideo.cancelVideoFrameCallback) {
        frameVideo.cancelVideoFrameCallback(frameHandle)
      }
      overlay.textContent = ''
    }
  }, [
    subtitleOverlayActive,
    subtitleDelayMs,
    selectedSubtitle,
    subtitles,
    effectiveVideoDelayMs,
    videoRef,
    player.state.subtitleFont,
    player.state.subtitleFontSize,
    player.state.subtitlePosition,
    player.state.subtitleBgOpacity,
    player.state.subtitleBgColor,
    player.state.subtitleTextColor,
    player.state.subtitleEdge,
    player.state.subtitleOutlineWidth,
    player.state.subtitleOutlineColor,
    player.state.subtitleBold,
  ])

  const handleBack = () => {
    setDetails(null)
    setStreams([])
    setIframeUrl('')
    navigate(-1)
  }

  const handleSeasonSelect = useCallback(
    (next: number) => {
      if (followingHost) return
      setSeason(next)
      setEpisode(1)
      updateUrlEpisode(next, 1)
    },
    [updateUrlEpisode, followingHost]
  )

  const seasonSelectNode =
    !isMovie && details?.seasons && details.seasons.length > 1 ? (
      <label className={styles.sidebarSeason}>
        <span>Season</span>
        <select
          disabled={followingHost}
          value={season}
          onChange={(e) => handleSeasonSelect(parseInt(e.currentTarget.value, 10) || 1)}
          className={styles.select}
        >
          {details.seasons.map((s) => (
            <option key={s.season_number} value={s.season_number}>
              {s.season_number === 0 ? 'Specials' : `Season ${s.season_number}`} ({s.episode_count}{' '}
              ep)
            </option>
          ))}
        </select>
      </label>
    ) : null

  const handleTvEpisodeClick = useCallback(
    (epId: string) => {
      if (followingHost) return
      const next = parseInt(epId, 10)
      if (!isNaN(next)) {
        try {
          videoRef.current?.pause()
        } catch {
          // ignore
        }
        setEpisode(next)
        updateUrlEpisode(season, next)
      }
      setIsEpisodeDrawerOpen(false)
    },
    [season, updateUrlEpisode, videoRef, followingHost]
  )

  useEffect(() => {
    if (isMovie) return
    const handleKeyDown = (e: KeyboardEvent) => {
      const target = e.target as HTMLElement
      if (
        target.closest(
          'input, textarea, button, select, a, [role="button"], [contenteditable="true"]'
        )
      )
        return
      if (e.key.toLowerCase() === 'n') {
        if (nextEpisodeNumber != null) {
          handleTvEpisodeClick(String(nextEpisodeNumber))
        } else {
          toast.error('No next episode available')
        }
      }
    }
    document.addEventListener('keydown', handleKeyDown)
    return () => {
      document.removeEventListener('keydown', handleKeyDown)
    }
  }, [isMovie, nextEpisodeNumber, handleTvEpisodeClick])

  const handleAudioTrackChange = (index: number) => {
    setSelectedAudioTrack(index)
    try {
      const chosen = audioTracks[index]
      if (chosen) profileStorage.setItem('tvLastAudio', subtitleKey(chosen))
    } catch {
      // ignore
    }
    const hls = hlsRef.current
    if (hls && hls.audioTrack !== undefined) {
      hls.audioTrack = index
    }
  }

  const openSubLabel = (label: string) =>
    label.startsWith('[Open Subs]') ? label : `[Open Subs] ${label}`
  const setOpenSubTrack = useCallback(
    (
      file: { id: string; language: string; label: string; url: string; encoding?: string },
      episodeKey: string
    ) => {
      const track: SubtitleTrack = {
        language: file.language || 'en',
        label: openSubLabel(file.label || file.language || 'Subtitles'),
        url: file.url,
        source: 'opensub',
        encoding: file.encoding,
      }
      setSubtitles((prev) => {
        const base = prev.filter((s) => s.source !== 'opensub')
        const next = [...base, track]
        const idx = next.length - 1
        if (streamKeyRef.current === episodeKey) {
          setSelectedSubtitle(idx)
          persistSubtitlePick(idx, next)
        }
        return next
      })
    },
    [persistSubtitlePick]
  )

  const handleOpenSubtitles = useCallback(async () => {
    setOpenSubError(null)
    setOpenSubLanguages([])
    setOpenSubFiles([])
    setOpenSubLoading(true)
    const payload = {
      provider: source,
      type: isMovie ? 'movie' : 'tv',
      tmdbId: String(id),
      season,
      episode,
      title: details?.title || '',
      year: details?.year || '',
      imdbId: details?.imdb_id || '',
      totalSeasons: String(details?.number_of_seasons || 1),
    }
    try {
      const res = await trpcClient.tv.openSubtitleLanguages.query(payload)
      setOpenSubLanguages(res.languages || [])
      if (!(res.languages || []).length) setOpenSubError('No languages found')
    } catch (e) {
      setOpenSubError(e instanceof Error ? e.message : 'Failed to load languages')
    } finally {
      setOpenSubLoading(false)
    }
  }, [id, isMovie, source, season, episode, details])

  const handleOpenSubLangSelect = useCallback(
    async (langId: string) => {
      setOpenSubError(null)
      setOpenSubFiles([])
      setOpenSubLoading(true)
      const payload = {
        provider: source,
        type: isMovie ? 'movie' : 'tv',
        tmdbId: String(id),
        season,
        episode,
        lang: langId,
        title: details?.title || '',
        year: details?.year || '',
        imdbId: details?.imdb_id || '',
        totalSeasons: String(details?.number_of_seasons || 1),
      }
      try {
        const res = await trpcClient.tv.openSubtitleFiles.query(payload)
        setOpenSubFiles(res.files || [])
        if (!(res.files || []).length) setOpenSubError('No files found')
      } catch (e) {
        setOpenSubError(e instanceof Error ? e.message : 'Failed to load files')
      } finally {
        setOpenSubLoading(false)
      }
    },
    [id, isMovie, source, season, episode, details]
  )

  const handleOpenSubFileSelect = useCallback(
    (file: { id: string; language: string; label: string; url: string; encoding?: string }) => {
      setOpenSubTrack(file, streamKeyRef.current)
    },
    [setOpenSubTrack]
  )

  const handleSubtitleChange = (index: number) => {
    setSelectedSubtitle(index)
    try {
      if (index === -1) {
        profileStorage.setItem('tvSubtitlesEnabled', 'false')
      } else {
        profileStorage.setItem('tvSubtitlesEnabled', 'true')
        profileStorage.setItem('tvSelectedSubtitle', String(index))
        const chosen = subtitles[index]
        if (chosen) profileStorage.setItem('tvLastSubtitle', subtitleKey(chosen))
      }
    } catch {
      // ignore
    }
    const video = videoRef.current
    const hls = hlsRef.current
    if (
      hls &&
      typeof hls.subtitleTrack === 'number' &&
      Array.isArray(hls.subtitleTracks) &&
      hls.subtitleTracks.length > 0
    ) {
      hls.subtitleTrack = manualTrackElsRef.current.length > 0 || index < 0 ? -1 : index
    }
    if (!video) return
    const manualTracks = manualTrackElsRef.current
    if (manualTracks.length > 0) {
      manualTracks.forEach((element, trackIndex) => {
        const track = element.track as unknown as { mode?: string } | null
        if (!track) return
        const selected = trackIndex === index
        track.mode = selected && !subtitleOverlayActive ? 'showing' : 'hidden'
      })
      return
    }
    Array.from(video.textTracks).forEach((track, trackIndex) => {
      const selected = trackIndex === index
      track.mode = selected && !subtitleOverlayActive ? 'showing' : 'hidden'
    })
  }

  useEffect(() => {
    if (!details) {
      document.title = 'TV & Movies - dango'
      return
    }
    document.title = isMovie
      ? `${details.title} - dango`
      : `${details.title} - Season ${season} Episode ${episode} - dango`
  }, [details, isMovie, season, episode])

  useEffect(() => {
    if (!details || isMovie) return
    const params = new URLSearchParams(searchParams)
    const sInUrl = params.get('s')
    const eInUrl = params.get('e')
    const expectedS = String(season)
    const expectedE = String(episode)
    if (sInUrl === expectedS && eInUrl === expectedE) return
    params.set('type', searchParams.get('type') || 'tv')
    params.set('s', expectedS)
    params.set('e', expectedE)
    navigate(`${window.location.pathname}?${params.toString()}`, { replace: true })
  }, [details, isMovie, season, episode, searchParams, navigate])

  return (
    <div
      className={`${layoutStyles.playerPageLayout} ${isTheaterMode ? layoutStyles.theaterMode : ''} ${isMovie ? layoutStyles.noSidebar : ''}`}
      onClick={handleLayoutClick}
    >
      {isTheaterMode && (
        <AmbientLightCanvas
          videoRef={videoRef}
          active={
            ambientSettings.enabled &&
            !isEmbedProvider &&
            streams.length > 0 &&
            !streamError &&
            !(details?.adult && !hasMatureConsent)
          }
          settings={ambientSettings}
        />
      )}
      {!isTheaterMode && !isMovie && (
        <aside className={layoutStyles.episodeSidebar}>
          {details ? (
            <EpisodeList
              episodes={tvEpisodeItems}
              currentEpisode={String(episode)}
              watchedEpisodes={watchedEpisodeIds}
              onEpisodeClick={handleTvEpisodeClick}
              header={seasonSelectNode}
            />
          ) : (
            <EpisodeListSkeleton variant="sidebar" />
          )}
        </aside>
      )}

      <div className={layoutStyles.playerMain}>
        {details && (
          <div
            className={styles.playerSection}
            onContextMenu={(e) => e.preventDefault()}
            style={
              details.adult && !hasMatureConsent
                ? { filter: 'blur(14px)', pointerEvents: 'none', userSelect: 'none' }
                : undefined
            }
          >
            {isEmbedProvider && iframeUrl && !inRoom ? (
              <iframe
                src={iframeUrl}
                className={styles.videoIframe}
                allow="autoplay; fullscreen"
                allowFullScreen
              />
            ) : !isEmbedProvider && iframeSourceUrl && !inRoom ? (
              <iframe
                src={iframeSourceUrl}
                className={styles.videoIframe}
                allow="autoplay; fullscreen"
                allowFullScreen
              />
            ) : !isEmbedProvider && (streams.length > 0 || streamLoading) ? (
              <div
                className={!player.state.isFullscreen ? layoutStyles.videoPlayerWrapper : ''}
                style={player.state.isFullscreen ? { height: '100%' } : undefined}
              >
                {streamError && <TvStreamError error={streamError} onRetry={loadStreams} />}
                <TvPlayerControls
                  player={player}
                  title={details.title}
                  episodeLabel={isMovie ? undefined : `S${season} E${episode}`}
                  server={streamServer || activeProvider?.label || source}
                  audioTracks={audioTracks}
                  selectedAudioTrack={selectedAudioTrack}
                  onAudioTrackChange={handleAudioTrackChange}
                  subtitles={subtitles}
                  selectedSubtitle={selectedSubtitle}
                  onSubtitleChange={handleSubtitleChange}
                  streams={streams}
                  resolutionIdx={qualityIdx}
                  onResolutionChange={(idx) => {
                    rememberPosition()
                    setQualityIdx(idx)
                    try {
                      const q = streams[idx]?.quality
                      if (q) profileStorage.setItem('tvLastQuality', q)
                    } catch {
                      // ignore
                    }
                  }}
                  onBack={handleBack}
                  videoDelayEnabled={videoDelayEnabled}
                  onVideoDelayToggle={setDelayEnabled}
                  videoDelayMs={videoDelayMs}
                  onVideoDelayChange={handleVideoDelayChange}
                  onCalibrateAvSync={inRoom ? undefined : openAvSyncCalibrator}
                  subtitleDelayMs={subtitleDelayMs}
                  onSubtitleDelayChange={handleSubtitleDelayChange}
                  showNextEpisodeButton={!followingHost && showNextEpisodePrompt}
                  onNextEpisode={
                    nextEpisodeNumber != null
                      ? () => handleTvEpisodeClick(String(nextEpisodeNumber))
                      : undefined
                  }
                  isTheaterMode={isTheaterMode}
                  onTheaterModeToggle={toggleTheaterMode}
                  ambientSettings={ambientSettings}
                  onAmbientChange={updateAmbient}
                  hideChrome={showWatchedOverlay || showCompleteOverlay || showResumeOverlay}
                  onOpenSubtitles={handleOpenSubtitles}
                  openSubLanguages={openSubLanguages}
                  openSubFiles={openSubFiles}
                  openSubLoading={openSubLoading}
                  openSubError={openSubError}
                  onOpenSubLangSelect={handleOpenSubLangSelect}
                  onOpenSubFileSelect={handleOpenSubFileSelect}
                  className={!player.state.isFullscreen ? shellStyles.shellFill : ''}
                >
                  <>
                    <PlayerVideo
                      autoPlay={!inRoom && resumeChecked && !playbackPromptBlocked}
                      playsInline
                      disablePictureInPicture
                      className={`${styles.video} ${delayCanvasActive ? styles.videoHidden : ''}`}
                      onTimeUpdate={() => {
                        if (testClipActive) return
                        handleVideoTimeUpdate()
                        checkEnd()
                      }}
                      onEnded={() => {
                        if (!testClipActive) checkEnd(true)
                      }}
                      onPlay={handleVideoPlay}
                      onPause={handleVideoPause}
                      onSeeked={() => {
                        if (testClipActive) return
                        updateNextEpisodePrompt()
                        checkEnd()
                      }}
                      onLoadedMetadata={() => {
                        handleVideoLoadedMetadata()
                        logDuration()
                        checkEnd()
                      }}
                      onDurationChange={() => {
                        logDuration()
                      }}
                      onContextMenu={(e) => e.preventDefault()}
                      onError={() => {
                        setStreamError('Video failed to load. Try another server or reload.')
                        setStreamLoading(false)
                      }}
                    />
                    <canvas
                      ref={delayCanvasRef}
                      className={`${styles.delayCanvas} ${delayCanvasActive ? styles.delayCanvasActive : ''}`}
                    />
                    {subtitleOverlayActive && (
                      <div ref={subtitleOverlayRef} className={styles.subtitleOverlay} />
                    )}
                    <AvSyncCalibrator
                      isOpen={isCalibrating}
                      ms={videoDelayMs}
                      onChange={handleVideoDelayChange}
                      onApply={applyAvSyncCalibrator}
                      onClose={cancelAvSyncCalibrator}
                      testClipActive={testClipActive}
                      onTestClip={toggleTestClip}
                    />
                    {showResumeOverlay && (
                      <div className={styles.watchedOverlay}>
                        <Icon
                          name="clock"
                          size={48}
                          style={{ color: 'var(--accent-lighter)' }}
                        />
                        <p className={styles.watchedTitle}>Resume Watching</p>
                        <p className={styles.watchedSubtext}>
                          You were at {formatTime(resumeTime)}. Continue where you left off or
                          start from the beginning?
                        </p>
                        <div className={`${styles.watchedActions} ${styles.watchedActionsCentered}`}>
                          <Button variant="secondary" onClick={handleSkipResume}>
                            Start from Beginning
                          </Button>
                          <Button onClick={handleResume}>Resume {formatTime(resumeTime)}</Button>
                        </div>
                      </div>
                    )}
                    {(showWatchedOverlay || showCompleteOverlay) && (
                      <div className={styles.watchedOverlay}>
                        <Icon
                          name="check-circle"
                          size={48}
                          style={{ color: 'var(--accent-lighter)' }}
                        />
                        <p className={styles.watchedTitle}>
                          {showCompleteOverlay || showCompletedState
                            ? nextSeasonNumber != null
                              ? 'Season Complete!'
                              : isMovie
                                ? 'Movie Completed!'
                                : 'Show Completed!'
                            : isMovie
                              ? 'Movie watched'
                              : `S${season} E${episode} watched`}
                        </p>
                        <p className={styles.watchedSubtext}>
                          {showCompleteOverlay || showCompletedState
                            ? nextSeasonNumber != null
                              ? `You finished Season ${season}.`
                              : isMovie
                                ? 'You finished this movie!'
                                : 'Congratulations! You finished all available episodes.'
                            : 'Resume where you left off, replay from the beginning, or continue with the next episode.'}
                        </p>
                        <div
                          className={`${styles.watchedActions} ${showCompleteOverlay ? styles.watchedActionsCentered : ''}`}
                        >
                          <div>
                            {savedCt > 5 && !showCompleteOverlay && (
                              <Button
                                variant={resumeIsPrimary ? undefined : 'secondary'}
                                onClick={handleResumeWatchedEpisode}
                              >
                                {`Resume ${formatTime(savedCt)}`}
                              </Button>
                            )}
                          </div>
                          <div>
                            {nextEpisodeNumber != null ? (
                              <Button onClick={handleWatchNextEpisode}>
                                {`Watch EP ${nextEpisodeNumber}`}
                              </Button>
                            ) : nextSeasonNumber != null ? (
                              <Button onClick={handleStartNextSeason}>
                                {`Start Season ${nextSeasonNumber}`}
                              </Button>
                            ) : null}
                          </div>
                          <div>
                            <Button variant="secondary" onClick={handleReplayWatchedEpisode}>
                              Replay
                            </Button>
                            {showCompletedState && (
                              <Button
                                onClick={handleMoveTvToCompletedAndHome}
                                disabled={updateTvStatus.isPending || addTvBookmark.isPending}
                              >
                                {updateTvStatus.isPending || addTvBookmark.isPending
                                  ? 'Saving...'
                                  : 'Move to Completed'}
                              </Button>
                            )}
                          </div>
                        </div>
                      </div>
                    )}
                  </>
                </TvPlayerControls>
              </div>
            ) : streamError && !isEmbedProvider ? (
              <TvStreamError error={streamError} onRetry={loadStreams} />
            ) : null}
          </div>
        )}

        <WatchAlongPanel
          playback={
            roomSelection
              ? {
                  selection: roomSelection,
                  position: videoRef.current?.currentTime || 0,
                  playing: false,
                  rate: player.engine.getState().playbackRate,
                }
              : null
          }
          onCreate={() => {
            stopCalibration()
            player.engine.pause()
          }}
          needsPlayback={roomPlayer.needsPlayback}
          onEnablePlayback={roomPlayer.enablePlayback}
        />
        {inRoom && !streamLoading && details && !roomSelection && (
          <p role="alert">
            The host's direct HLS source is unavailable here. Retry or leave the room to use another
            source.
          </p>
        )}

        {!isTheaterMode && details && <PlayerStatusArea />}

        {!isTheaterMode && seasonSelectNode && (
          <div className={styles.mobileSeasonRow}>{seasonSelectNode}</div>
        )}

        {!isTheaterMode && details && (
          <div className={playerStyles.streamPanel}>
            <div className={styles.providerRow}>
              <label className={styles.controlLabel}>
                Provider
                <select
                  value={source}
                  onChange={(e) => handleSourceSelect(e.currentTarget.value)}
                  className={styles.select}
                  disabled={followingHost || tvProviders.length === 0}
                >
                  {providersLoading ? (
                    <option value="">Loading...</option>
                  ) : tvProviders.length === 0 ? (
                    <option value="">No providers available</option>
                  ) : (
                    <>
                      {directProviders.length > 0 && (
                        <optgroup label="Direct HLS">
                          {directProviders.map((p) => (
                            <option key={p.id} value={p.id}>
                              {p.label}
                            </option>
                          ))}
                        </optgroup>
                      )}
                      {embedProviders.length > 0 && (
                        <optgroup label="Embeds">
                          {embedProviders.map((p) => (
                            <option key={p.id} value={p.id}>
                              {p.label}
                            </option>
                          ))}
                        </optgroup>
                      )}
                    </>
                  )}
                </select>
              </label>
              {!isMovie && tvEpisodeNavControls(styles.providerActions)}
            </div>

            {!followingHost &&
              !isEmbedProvider &&
              (streamLoading ? (
                <div className={styles.sourceLoader}>
                  <div className={styles.ringSpinner} />
                </div>
              ) : (
                <TvSourceSelector
                  servers={sourceButtons}
                  selectedServer={embedSelected ? 'Embed' : selectedServer}
                  onServerSelect={handleServerSelect}
                />
              ))}
          </div>
        )}

        {!isTheaterMode && details && (
          <div className={layoutStyles.playerInfoContainer}>
            <div className={layoutStyles.playerInfoHeader}>
              <div className={layoutStyles.playerAnimeCard}>
                {details.poster && (
                  <FadeImage
                    src={`https://image.tmdb.org/t/p/w342${details.poster}`}
                    alt={details.title}
                    loading="lazy"
                    decoding="async"
                  />
                )}
              </div>
              <div className={layoutStyles.videoTitleSection}>
                <div className={playerStyles.titleContainer}>
                  <h1>{details.title}</h1>
                  <div className={styles.meta}>
                    <span className={styles.year}>{details.year}</span>
                    {details.vote_average != null && details.vote_average > 0 && (
                      <span className={styles.rating}>
                        <Icon name="star" size={12} />
                        {Number(details.vote_average).toFixed(1)}
                      </span>
                    )}
                    <span className={`${styles.typeBadge} ${styles[isMovie ? 'movie' : 'tv']}`}>
                      {isMovie ? 'Movie' : 'TV Show'}
                    </span>
                  </div>
                  {genreNames.length > 0 && (
                    <div className={styles.genreRow}>
                      {genreNames.map((g) => (
                        <span key={g} className={styles.genreChip}>
                          {g}
                        </span>
                      ))}
                    </div>
                  )}
                  {metaRow.length > 0 && (
                    <div className={styles.metaRow}>
                      {metaRow.map((m, i) => (
                        <span key={`${m}-${i}`}>
                          {m}
                          {i < metaRow.length - 1 ? ' · ' : ''}
                        </span>
                      ))}
                    </div>
                  )}
                </div>
                <div className={playerStyles.controls}>
                  <button
                    className={`${playerStyles.watchlistBtn} ${inTvLibrary ? playerStyles.inList : ''}`}
                    onClick={handleToggleWatchlist}
                    disabled={bookmarkPending}
                    type="button"
                  >
                    {inTvLibrary ? <Icon name="check" size={14} /> : <Icon name="plus" size={14} />}
                    {inTvLibrary ? 'In Watchlist' : 'Add to Watchlist'}
                  </button>
                </div>
              </div>
            </div>

            <div className={layoutStyles.infoColumns}>
              <div className={`${playerStyles.descriptionSection} ${playerStyles.synopsisFlat}`}>
                <h3>Synopsis</h3>
                <SynopsisText text={details.overview} emptyText="No description available." />
                <button
                  className={playerStyles.detailsToggleBtn}
                  onClick={() => setShowDetails(!showDetails)}
                  type="button"
                >
                  {showDetails ? <Icon name="chevron-up" /> : <Icon name="chevron-down" />}
                  {showDetails ? 'Hide Details' : 'Show Details'}
                </button>
              </div>

              {showDetails && (
                <div className={styles.detailGrid}>
                  {details.first_air_date && (
                    <div className={styles.detailItem}>
                      <strong>{isMovie ? 'Release Date' : 'First Air Date'}</strong>
                      <span>{details.first_air_date}</span>
                    </div>
                  )}
                  {details.last_air_date && (
                    <div className={styles.detailItem}>
                      <strong>Last Air Date</strong>
                      <span>{details.last_air_date}</span>
                    </div>
                  )}
                  {details.networks && details.networks.length > 0 && (
                    <div className={styles.detailItem}>
                      <strong>Networks</strong>
                      <span>{details.networks.map((n) => n.name).join(', ')}</span>
                    </div>
                  )}
                  {details.created_by && details.created_by.length > 0 && (
                    <div className={styles.detailItem}>
                      <strong>Created By</strong>
                      <span>{details.created_by.map((c) => c.name).join(', ')}</span>
                    </div>
                  )}
                  {details.episode_run_time && details.episode_run_time.length > 0 && (
                    <div className={styles.detailItem}>
                      <strong>Episode Runtime</strong>
                      <span>{details.episode_run_time[0]} min</span>
                    </div>
                  )}
                  {details.imdb_id && (
                    <div className={styles.detailItem}>
                      <strong>IMDb</strong>
                      <a
                        href={`https://www.imdb.com/title/${details.imdb_id}`}
                        target="_blank"
                        rel="noopener noreferrer"
                        className={styles.imdbLink}
                      >
                        View on IMDb
                      </a>
                    </div>
                  )}
                </div>
              )}
            </div>
          </div>
        )}

        {!isMovie && (
          <EpisodeDrawer
            isOpen={isEpisodeDrawerOpen}
            onClose={() => setIsEpisodeDrawerOpen(false)}
            episodes={tvEpisodeItems}
            currentEpisode={String(episode)}
            watchedEpisodes={watchedEpisodeIds}
            onEpisodeClick={handleTvEpisodeClick}
            header={seasonSelectNode}
          />
        )}

        {details?.adult && !hasMatureConsent && (
          <MatureConsentModal isOpen onClose={handleBack} onGrant={grantMatureConsent} />
        )}

        <ResumeModal
          isOpen={shouldShowResumeModal && !watchedOverlayEnabled}
          onClose={handleSkipResume}
          title="Resume Watching"
          message={
            <>
              You were at <strong>{formatTime(resumeTime)}</strong>
            </>
          }
          restartLabel="Start from Beginning"
          onResume={handleResume}
          onRestart={handleSkipResume}
        />

        <CompletionModal
          isOpen={showWatchedPopup}
          onClose={() => setWatchedPopupDismissed(true)}
          title={
            showCompletedState
              ? isMovie
                ? 'Movie Completed!'
                : 'Show Completed!'
              : 'Episode Completed'
          }
          heading={isMovie ? (details?.title ?? 'Movie') : `S${season} E${episode}`}
          message={
            showCompletedState
              ? isMovie
                ? 'You finished this movie!'
                : 'Congratulations! You finished all available episodes.'
              : isMovie
                ? "You've already watched this movie. Resume where you left off or replay it."
                : "You've already watched this episode. Resume where you left off, replay it, or continue with the next episode."
          }
        >
          {savedCt > 5 && (
            <Button
              variant={resumeIsPrimary ? undefined : 'secondary'}
              onClick={handleResumeWatchedEpisode}
            >
              {`Resume ${formatTime(savedCt)}`}
            </Button>
          )}
          <Button variant="secondary" onClick={handleReplayWatchedEpisode}>
            Replay
          </Button>
          {nextEpisodeNumber != null ? (
            <Button onClick={handleWatchNextEpisode}>Watch EP {nextEpisodeNumber}</Button>
          ) : nextSeasonNumber != null ? (
            <Button onClick={handleStartNextSeason}>Start Season {nextSeasonNumber}</Button>
          ) : showCompletedState ? (
            <Button
              onClick={handleMoveTvToCompletedAndHome}
              disabled={updateTvStatus.isPending || addTvBookmark.isPending}
            >
              {updateTvStatus.isPending || addTvBookmark.isPending
                ? 'Saving...'
                : 'Move to Completed'}
            </Button>
          ) : null}
        </CompletionModal>

        <CompletionModal
          isOpen={shouldShowCompleteModal}
          onClose={() => setShowCompleteModal(false)}
          title={
            isMovie
              ? 'Movie Completed!'
              : nextSeasonNumber != null
                ? 'Season Complete!'
                : 'Show Completed!'
          }
          heading={completeTitle}
          message={
            isMovie
              ? 'You finished this movie!'
              : nextSeasonNumber != null
                ? `You finished Season ${season}.`
                : 'Congratulations! You finished all available episodes.'
          }
        >
          {nextSeasonNumber != null ? (
            <Button onClick={handleStartNextSeason}>Start Season {nextSeasonNumber}</Button>
          ) : (
            <>
              <Button
                onClick={() => {
                  setShowCompleteModal(false)
                  handleBack()
                }}
              >
                Back to Details
              </Button>
              <Button
                onClick={handleMoveTvToCompletedAndHome}
                disabled={updateTvStatus.isPending || addTvBookmark.isPending}
              >
                {updateTvStatus.isPending || addTvBookmark.isPending
                  ? 'Saving...'
                  : 'Move to Completed'}
              </Button>
            </>
          )}
        </CompletionModal>

        {!details && (
          <div className={styles.statusMsg}>
            <Icon name="spinner" className={styles.spinner} /> Loading...
          </div>
        )}
      </div>
    </div>
  )
}

export default Tv
