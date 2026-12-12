import { profileStorage } from '../../lib/profileStorage'
import { usePlayerState } from '../../lib/player/usePlayerCore'
import React, { useCallback, useEffect, useMemo, useRef, useState, Suspense, lazy } from 'react'
import CenterControls from './CenterControls'
import ControlTopBar from './ControlTopBar'
import PlayerBottomBar from './PlayerBottomBar'
import PlayerSurface from './PlayerSurface'
import Icon from '../common/Icon'
import TvBottomBar from '../tv/TvBottomBar'
import TvSettings, { type TvSettingsView } from '../tv/TvSettings'
import styles from './PlayerControls.module.css'
import tvStyles from '../tv/TvPlayerControls.module.css'
import type { VideoSource, VideoLink, SkipInterval } from '../../types/player'
import type useVideoPlayer from '../../hooks/useVideoPlayer'
import type { Anime4KProfile } from '../../hooks/useAnime4K'
import { useControlHandlers } from '../../hooks/useControlHandlers'
import { useSubtitleCueLayout } from '../../hooks/useSubtitleCueLayout'
import type { FallbackChoice } from '../../lib/fallbackChoice'
import type { AmbientLightSettings } from '../../hooks/useAmbientLight'
import type { SubtitleStyleSettings } from '../../lib/subtitleStyle'

const PlayerSettings = lazy(() => import('./PlayerSettings'))

type AudioTrackInfo = { id: number; language?: string; label: string }

function pickAudioForMode(tracks: AudioTrackInfo[], mode: 'sub' | 'dub'): number | null {
  const isEn = (t: AudioTrackInfo) => {
    const l = (t.language || '').toLowerCase()
    const n = t.label.toLowerCase()
    return l.startsWith('en') || n.includes('english') || n.includes('eng')
  }
  const isJa = (t: AudioTrackInfo) => {
    const l = (t.language || '').toLowerCase()
    const n = t.label.toLowerCase()
    return l.startsWith('ja') || n.includes('japanese') || n.includes('jpn')
  }
  if (mode === 'dub') return tracks.find(isEn)?.id ?? null
  return tracks.find(isJa)?.id ?? tracks.find((t) => !isEn(t))?.id ?? null
}

export interface TvControlsConfig {
  title: string
  episodeLabel?: string
  server?: string
  onBack: () => void
  isLoading?: boolean
  audioTracks: { language: string; label: string }[]
  selectedAudioTrack: number
  onAudioTrackChange: (index: number) => void
  subtitles: { language: string; label: string; url: string }[]
  selectedSubtitle: number
  onSubtitleChange: (index: number) => void
  streams: { quality: string; type: string }[]
  resolutionIdx: number
  onResolutionChange: (idx: number) => void
  subtitleDelayMs?: number
  onSubtitleDelayChange?: (ms: number) => void
  onOpenSubtitles?: () => void
  openSubLanguages?: { id: string; language?: string; label?: string; count?: number }[]
  openSubFiles?: { id: string; language: string; label: string; url: string }[]
  openSubLoading?: boolean
  openSubError?: string | null
  onOpenSubLangSelect?: (langId: string) => void
  onOpenSubFileSelect?: (file: { id: string; language: string; label: string; url: string }) => void
}

interface PlayerControlsProps {
  player: ReturnType<typeof useVideoPlayer>
  isAutoplayEnabled?: boolean
  onAutoplayChange?: (checked: boolean) => void
  showNextEpisodeButton: boolean
  onNextEpisode?: () => void
  videoSources?: VideoSource[]
  selectedSource?: VideoSource | null
  selectedLink?: VideoLink | null
  onSourceChange?: (source: VideoSource, link: VideoLink) => void
  loadingVideo?: boolean
  skipIntervals?: SkipInterval[]
  animeTitle?: string
  episodeNumber?: string | undefined
  mode?: 'sub' | 'dub'
  isTheaterMode: boolean
  onTheaterModeToggle: () => void
  anime4kEnabled?: boolean
  onAnime4kToggle?: (value: boolean) => void
  anime4kSupported?: boolean
  anime4kProfile?: Anime4KProfile
  onAnime4kProfileChange?: (profile: Anime4KProfile) => void
  anime4kInitializing?: boolean
  anime4kError?: string | null
  videoDelayEnabled: boolean
  onVideoDelayToggle?: (value: boolean) => void
  videoDelayMs: number
  onVideoDelayChange: (ms: number) => void
  onCalibrateAvSync?: () => void
  fallbackChoice?: FallbackChoice
  onFallbackChoiceChange?: (value: FallbackChoice) => void
  ambientSettings: AmbientLightSettings
  onAmbientChange: (patch: Partial<AmbientLightSettings>) => void
  tv?: TvControlsConfig
  children?: React.ReactNode
  overlays?: React.ReactNode
  isInteractingExtra?: boolean
  className?: string
  hideChrome?: boolean
}

const PlayerControls: React.FC<PlayerControlsProps> = ({
  player,
  isAutoplayEnabled = false,
  onAutoplayChange = () => {},
  showNextEpisodeButton,
  onNextEpisode = () => {},
  videoSources = [],
  selectedSource = null,
  selectedLink = null,
  onSourceChange = () => {},
  loadingVideo = false,
  skipIntervals = [],
  animeTitle = '',
  episodeNumber,
  mode = 'sub',
  isTheaterMode,
  onTheaterModeToggle,
  anime4kEnabled = false,
  onAnime4kToggle = () => {},
  anime4kSupported = false,
  anime4kProfile = 'balanced',
  onAnime4kProfileChange = () => {},
  anime4kInitializing = false,
  anime4kError = null,
  videoDelayEnabled,
  onVideoDelayToggle = () => {},
  videoDelayMs,
  onVideoDelayChange,
  onCalibrateAvSync = () => {},
  fallbackChoice = 'ask',
  onFallbackChoiceChange = () => {},
  ambientSettings,
  onAmbientChange,
  tv,
  children,
  overlays,
  isInteractingExtra = false,
  className,
  hideChrome = false,
}) => {
  const { state, actions } = player
  const { showSettings } = state
  const { setShowSettings } = actions
  const engineState = usePlayerState(player.engine)
  const handlers = useControlHandlers(player)
  const manualAudioRef = useRef(false)
  const lastAudioSigRef = useRef('')
  const prevModeRef = useRef(mode)
  const [tvSettingsView, setTvSettingsView] = useState<TvSettingsView>(null)
  const timeLabelRef = useRef<HTMLSpanElement>(null)
  const [videoBoxH, setVideoBoxH] = useState(0)

  useEffect(() => {
    const video = player.refs.videoRef.current
    if (!video) return
    const update = () => setVideoBoxH(video.clientHeight || 0)
    update()
    const observer = new ResizeObserver(update)
    observer.observe(video)
    return () => observer.disconnect()
  }, [player.refs.videoRef])

  const subtitleStyle = useMemo<SubtitleStyleSettings>(
    () => ({
      font: state.subtitleFont,
      fontSize: state.subtitleFontSize,
      position: state.subtitlePosition,
      bgOpacity: state.subtitleBgOpacity,
      bgColor: state.subtitleBgColor,
      textColor: state.subtitleTextColor,
      edge: state.subtitleEdge,
      outlineWidth: state.subtitleOutlineWidth,
      outlineColor: state.subtitleOutlineColor,
      bold: state.subtitleBold,
    }),
    [
      state.subtitleFont,
      state.subtitleFontSize,
      state.subtitlePosition,
      state.subtitleBgOpacity,
      state.subtitleBgColor,
      state.subtitleTextColor,
      state.subtitleEdge,
      state.subtitleOutlineWidth,
      state.subtitleOutlineColor,
      state.subtitleBold,
    ]
  )

  useSubtitleCueLayout({
    videoRef: player.refs.videoRef,
    videoBoxH,
    style: subtitleStyle,
    sourceKey: tv ? `${tv.server ?? ''}:${tv.selectedSubtitle}` : '',
    activeSubtitleTrack: tv ? String(tv.selectedSubtitle) : null,
    availableSubtitles: tv?.subtitles ?? [],
    enabled: !!tv,
  })

  const onAudioTrackChange = useCallback(
    (id: number) => {
      manualAudioRef.current = true
      player.engine.setAudioTrack(id)
    },
    [player.engine]
  )

  useEffect(() => {
    if (tv) return
    const tracks = engineState.audioTracks
    const sig = tracks.map((t) => `${t.id}:${t.language ?? ''}:${t.label}`).join('|')
    const modeChanged = prevModeRef.current !== mode
    prevModeRef.current = mode
    if (!tracks.length) {
      lastAudioSigRef.current = ''
      manualAudioRef.current = false
      return
    }
    const newTracks = sig !== lastAudioSigRef.current
    if (newTracks) {
      lastAudioSigRef.current = sig
      manualAudioRef.current = false
    }
    if (manualAudioRef.current && !modeChanged && !newTracks) return
    const want = pickAudioForMode(tracks, mode)
    if (want != null && want !== engineState.activeAudioTrack) {
      player.engine.setAudioTrack(want)
    }
  }, [engineState.audioTracks, engineState.activeAudioTrack, mode, player.engine, tv])

  const settingsRef = React.useRef<HTMLDivElement>(null)
  const settingsBtnRef = React.useRef<HTMLButtonElement>(null)
  const timeDisplayRef = React.useRef<HTMLSpanElement>(null)

  useEffect(() => {
    const handleClickOutside = (event: MouseEvent) => {
      if (
        settingsRef.current &&
        !settingsRef.current.contains(event.target as Node) &&
        settingsBtnRef.current &&
        !settingsBtnRef.current.contains(event.target as Node) &&
        showSettings
      ) {
        setShowSettings(false)
      }
    }

    if (showSettings) {
      document.addEventListener('mousedown', handleClickOutside)
    }

    return () => {
      document.removeEventListener('mousedown', handleClickOutside)
    }
  }, [showSettings, setShowSettings])

  const controlsVisible =
    state.showControls || showSettings || state.isScrubbing || !!tvSettingsView
  const selectedSubtitle =
    state.activeSubtitleTrack !== 'off'
      ? state.availableSubtitles.find(
          (track) =>
            track.lang === state.activeSubtitleTrack || track.label === state.activeSubtitleTrack
        )
      : undefined

  const tvAudio = tv
    ? (engineState.audioTracks.find((track) => track.id === engineState.activeAudioTrack) ??
      tv.audioTracks[tv.selectedAudioTrack])
    : undefined
  const tvSubtitle = tv
    ? tv.selectedSubtitle >= 0
      ? (tv.subtitles[tv.selectedSubtitle] ??
        engineState.subtitleTracks.find((track) => track.id === tv.selectedSubtitle))
      : undefined
    : undefined
  const tvHasSubtitles = tv ? tv.subtitles.length > 0 || !!tv.onOpenSubtitles : false
  const tvSubtitleActive = tv ? tv.selectedSubtitle >= 0 : false
  const tvLoading = tv?.isLoading ?? false
  const isLoading = tv ? tvLoading : loadingVideo

  const openTvSettings = () => {
    setTvSettingsView('main')
    actions.setShowControls(true)
  }
  const closeTvSettings = () => {
    setTvSettingsView(null)
  }

  const topBar = (
    <ControlTopBar
      visible={controlsVisible}
      title={tv ? tv.title : animeTitle}
      episode={tv ? tv.episodeLabel : episodeNumber ? `Episode ${episodeNumber}` : undefined}
      mode={tv ? undefined : mode}
      server={isLoading ? undefined : tv ? tv.server : selectedSource?.sourceName}
      audio={tv && !isLoading ? tvAudio?.label || tvAudio?.language : undefined}
      subtitles={
        isLoading
          ? undefined
          : tv
            ? tvSubtitle?.label || tvSubtitle?.language
            : selectedSubtitle?.label || selectedSubtitle?.lang
      }
      onBack={tv ? tv.onBack : () => window.history.back()}
      classes={
        tv
          ? {
              overlay: tvStyles.controlsOverlay,
              hidden: tvStyles.hidden,
              top: tvStyles.topControls,
              backBtn: tvStyles.backBtn,
              titleInfo: tvStyles.videoTitleInfo,
              title: tvStyles.animeTitle,
              episode: tvStyles.episodeLabel,
            }
          : {
              overlay: styles.controlsOverlay,
              hidden: styles.hidden,
              top: styles.topControls,
              backBtn: styles.backBtn,
              titleInfo: styles.videoTitleInfo,
              title: styles.animeTitle,
              episode: styles.episodeNumber,
            }
      }
    />
  )

  const center = !isLoading && !state.isBuffering && state.duration > 0 ? <CenterControls /> : null

  const bottomBar = tv ? (
    <TvBottomBar
      player={player}
      visible={controlsVisible}
      settingsOpen={!!tvSettingsView}
      onOpenSettings={openTvSettings}
      onCloseSettings={closeTvSettings}
      hasSubtitles={tvHasSubtitles}
      isSubtitleActive={tvSubtitleActive}
      subtitles={tv.subtitles}
      onSubtitleChange={tv.onSubtitleChange}
      showNextEpisodeButton={showNextEpisodeButton}
      onNextEpisode={onNextEpisode}
      isTheaterMode={isTheaterMode}
      onTheaterModeToggle={onTheaterModeToggle}
      timeLabelRef={timeLabelRef}
    />
  ) : (
    <PlayerBottomBar
      player={player}
      handlers={handlers}
      visible={controlsVisible}
      skipIntervals={skipIntervals}
      showNextEpisodeButton={showNextEpisodeButton}
      onNextEpisode={onNextEpisode}
      isTheaterMode={isTheaterMode}
      onTheaterModeToggle={onTheaterModeToggle}
      settingsBtnRef={settingsBtnRef}
      timeDisplayRef={timeDisplayRef}
    />
  )

  const animeSettingsNode = (
    <Suspense fallback={null}>
      <PlayerSettings
        ref={settingsRef}
        isOpen={showSettings}
        onClose={() => setShowSettings(false)}
        videoSources={videoSources}
        currentSource={selectedSource}
        currentLink={selectedLink}
        onSourceChange={onSourceChange}
        subtitles={state.availableSubtitles}
        activeSubtitleTrack={state.activeSubtitleTrack}
        onSubtitleChange={handlers.handleSubtitleSelection}
        audioTracks={engineState.audioTracks}
        activeAudioTrack={engineState.activeAudioTrack}
        onAudioTrackChange={onAudioTrackChange}
        subtitleSettings={subtitleStyle}
        onSubtitleSettingsChange={actions.setSubtitleStyle}
        useNativeControls={!state.playbackLocked && state.useNativeControls}
        onNativeControlsToggle={actions.setUseNativeControls}
        anime4kEnabled={anime4kEnabled}
        onAnime4kToggle={onAnime4kToggle}
        anime4kSupported={anime4kSupported}
        anime4kProfile={anime4kProfile}
        onAnime4kProfileChange={onAnime4kProfileChange}
        anime4kInitializing={anime4kInitializing}
        anime4kError={anime4kError}
        videoDelayEnabled={videoDelayEnabled}
        onVideoDelayToggle={onVideoDelayToggle}
        videoDelayMs={videoDelayMs}
        onVideoDelayChange={onVideoDelayChange}
        onCalibrateAvSync={onCalibrateAvSync}
        isAutoSkipEnabled={state.isAutoSkipEnabled}
        onAutoSkipChange={(value) => {
          actions.setIsAutoSkipEnabled(value)
          try {
            profileStorage.setItem('autoSkipEnabled', value.toString())
          } catch {
            // ignore
          }
        }}
        isAutoplayEnabled={isAutoplayEnabled}
        onAutoplayChange={onAutoplayChange}
        speedBoostRate={state.speedBoostRate}
        onSpeedBoostRateChange={player.engine.setSpeedBoostRate}
        fallbackChoice={fallbackChoice}
        onFallbackChoiceChange={onFallbackChoiceChange}
        isTheaterMode={isTheaterMode}
        ambientSettings={ambientSettings}
        onAmbientChange={onAmbientChange}
      />
    </Suspense>
  )

  const animeSettingsNodeWithGuard = showSettings ? (
    <div data-speed-boost-ignore="true" onClick={(e) => e.stopPropagation()}>
      {animeSettingsNode}
    </div>
  ) : null

  const tvSettingsNode = tv ? (
    tvSettingsView ? (
      <TvSettings
        view={tvSettingsView}
        onSelectView={setTvSettingsView}
        onClose={closeTvSettings}
        player={player}
        onSubtitleStyleChange={actions.setSubtitleStyle}
        streams={tv.streams}
        resolutionIdx={tv.resolutionIdx}
        onResolutionChange={tv.onResolutionChange}
        hasSubtitles={tvHasSubtitles}
        subtitles={tv.subtitles}
        selectedSubtitle={tv.selectedSubtitle}
        isSubtitleActive={tvSubtitleActive}
        onSubtitleChange={tv.onSubtitleChange}
        audioTracks={tv.audioTracks}
        selectedAudioTrack={tv.selectedAudioTrack}
        onAudioTrackChange={tv.onAudioTrackChange}
        videoDelayEnabled={videoDelayEnabled}
        onVideoDelayToggle={onVideoDelayToggle}
        videoDelayMs={videoDelayMs}
        onVideoDelayChange={onVideoDelayChange}
        onCalibrate={() => {
          setTvSettingsView(null)
          onCalibrateAvSync()
        }}
        subtitleDelayMs={tv.subtitleDelayMs ?? 0}
        onSubtitleDelayChange={tv.onSubtitleDelayChange}
        ambientSettings={ambientSettings}
        onAmbientChange={onAmbientChange}
        onOpenSubtitles={() => {
          tv.onOpenSubtitles?.()
          setTvSettingsView('opensub-langs')
        }}
        openSubLanguages={tv.openSubLanguages}
        openSubFiles={tv.openSubFiles}
        openSubLoading={tv.openSubLoading}
        openSubError={tv.openSubError}
        onOpenSubLangSelect={(langId) => {
          tv.onOpenSubLangSelect?.(langId)
          setTvSettingsView('opensub-files')
        }}
        onOpenSubFileSelect={(file) => {
          tv.onOpenSubFileSelect?.(file)
          closeTvSettings()
        }}
      />
    ) : null
  ) : null

  const tvOverlays = tv ? (
    <>
      {!hideChrome && tvLoading && (
        <div className={tvStyles.loadingOverlay} aria-hidden="true">
          <div className={tvStyles.loadingDots}>
            <div className={tvStyles.dot}></div>
            <div className={tvStyles.dot}></div>
            <div className={tvStyles.dot}></div>
          </div>
        </div>
      )}
      {!hideChrome && state.isBuffering && !tvLoading && (
        <div className={tvStyles.bufferingOverlay} aria-hidden="true">
          <div className={tvStyles.bufferingSpinner}></div>
        </div>
      )}
      {state.isSpeedBoostActive && (
        <div className={tvStyles.speedBoostBadge} aria-hidden="true">
          <span>{state.speedBoostRate}x</span>
          <Icon name="forward" size={12} />
        </div>
      )}
    </>
  ) : null

  const mergedOverlays = tv ? (
    <>
      {tvOverlays}
      {overlays}
    </>
  ) : (
    overlays
  )

  return (
    <PlayerSurface
      engine={player.engine}
      topBar={topBar}
      centerControls={center}
      bottomBar={!isLoading && state.duration > 0 ? bottomBar : null}
      settingsPanel={tv ? tvSettingsNode : animeSettingsNodeWithGuard}
      overlays={mergedOverlays}
      isInteracting={
        isInteractingExtra || state.showSettings || state.showVolumeSlider || !!tvSettingsView
      }
      nativeControls={
        tv ? state.useNativeControls : !state.playbackLocked && state.useNativeControls
      }
      onStageClick={tv ? closeTvSettings : undefined}
      className={
        tv ? `${state.isFullscreen ? tvStyles.fullscreenFlat : ''} ${className ?? ''}` : className
      }
      chromeDisabled={hideChrome}
    >
      {children}
    </PlayerSurface>
  )
}

export default PlayerControls
