import { profileStorage } from '../../lib/profileStorage'
import { usePlayerState } from '../../lib/player/usePlayerCore'
import React, { useCallback, useEffect, useRef, Suspense, lazy } from 'react'
import CenterControls from './CenterControls'
import ControlTopBar from './ControlTopBar'
import PlayerBottomBar from './PlayerBottomBar'
import PlayerSurface from './PlayerSurface'
import styles from './PlayerControls.module.css'
import type { VideoSource, VideoLink, SkipInterval } from '../../types/player'
import type useVideoPlayer from '../../hooks/useVideoPlayer'
import type { Anime4KProfile } from '../../hooks/useAnime4K'
import { useControlHandlers } from '../../hooks/useControlHandlers'
import type { FallbackChoice } from '../../lib/fallbackChoice'
import type { AmbientLightSettings } from '../../hooks/useAmbientLight'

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

interface PlayerControlsProps {
  player: ReturnType<typeof useVideoPlayer>
  isAutoplayEnabled: boolean
  onAutoplayChange: (checked: boolean) => void
  showNextEpisodeButton: boolean
  onNextEpisode: () => void
  videoSources: VideoSource[]
  selectedSource: VideoSource | null
  selectedLink: VideoLink | null
  onSourceChange: (source: VideoSource, link: VideoLink) => void
  loadingVideo: boolean
  skipIntervals: SkipInterval[]
  animeTitle: string
  episodeNumber: string | undefined
  mode: 'sub' | 'dub'
  isTheaterMode: boolean
  onTheaterModeToggle: () => void
  anime4kEnabled: boolean
  onAnime4kToggle: (value: boolean) => void
  anime4kSupported: boolean
  anime4kProfile: Anime4KProfile
  onAnime4kProfileChange: (profile: Anime4KProfile) => void
  anime4kInitializing: boolean
  anime4kError: string | null
  videoDelayEnabled: boolean
  onVideoDelayToggle: (value: boolean) => void
  videoDelayMs: number
  onVideoDelayChange: (ms: number) => void
  onCalibrateAvSync: () => void
  fallbackChoice: FallbackChoice
  onFallbackChoiceChange: (value: FallbackChoice) => void
  ambientSettings: AmbientLightSettings
  onAmbientChange: (patch: Partial<AmbientLightSettings>) => void
  children?: React.ReactNode
  overlays?: React.ReactNode
  isInteractingExtra?: boolean
  className?: string
  hideChrome?: boolean
}

const PlayerControls: React.FC<PlayerControlsProps> = ({
  player,
  isAutoplayEnabled,
  onAutoplayChange,
  showNextEpisodeButton,
  onNextEpisode,
  videoSources,
  selectedSource,
  selectedLink,
  onSourceChange,
  loadingVideo,
  skipIntervals,
  animeTitle,
  episodeNumber,
  mode,
  isTheaterMode,
  onTheaterModeToggle,
  anime4kEnabled,
  onAnime4kToggle,
  anime4kSupported,
  anime4kProfile,
  onAnime4kProfileChange,
  anime4kInitializing,
  anime4kError,
  videoDelayEnabled,
  onVideoDelayToggle,
  videoDelayMs,
  onVideoDelayChange,
  onCalibrateAvSync,
  fallbackChoice,
  onFallbackChoiceChange,
  ambientSettings,
  onAmbientChange,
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

  const onAudioTrackChange = useCallback(
    (id: number) => {
      manualAudioRef.current = true
      player.engine.setAudioTrack(id)
    },
    [player.engine]
  )

  useEffect(() => {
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
  }, [engineState.audioTracks, engineState.activeAudioTrack, mode, player.engine])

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

  const controlsVisible = state.showControls || showSettings || state.isScrubbing
  const selectedSubtitle =
    state.activeSubtitleTrack !== 'off'
      ? state.availableSubtitles.find(
          (track) =>
            track.lang === state.activeSubtitleTrack || track.label === state.activeSubtitleTrack
        )
      : undefined

  const topBar = (
    <ControlTopBar
      visible={controlsVisible}
      title={animeTitle}
      episode={episodeNumber ? `Episode ${episodeNumber}` : undefined}
      mode={mode}
      server={loadingVideo ? undefined : selectedSource?.sourceName}
      subtitles={loadingVideo ? undefined : selectedSubtitle?.label || selectedSubtitle?.lang}
      onBack={() => window.history.back()}
      classes={{
        overlay: styles.controlsOverlay,
        hidden: styles.hidden,
        top: styles.topControls,
        backBtn: styles.backBtn,
        titleInfo: styles.videoTitleInfo,
        title: styles.animeTitle,
        episode: styles.episodeNumber,
      }}
    />
  )

  const center =
    !loadingVideo && !state.isBuffering && state.duration > 0 ? <CenterControls /> : null

  const bottomBar = (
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

  const settingsNode = (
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
        subtitleSettings={{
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
        }}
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

  const settingsNodeWithGuard = showSettings ? (
    <div data-speed-boost-ignore="true" onClick={(e) => e.stopPropagation()}>
      {settingsNode}
    </div>
  ) : null

  return (
    <PlayerSurface
      engine={player.engine}
      topBar={topBar}
      centerControls={center}
      bottomBar={!loadingVideo && state.duration > 0 ? bottomBar : null}
      settingsPanel={settingsNodeWithGuard}
      overlays={overlays}
      isInteracting={isInteractingExtra || state.showSettings || state.showVolumeSlider}
      nativeControls={!state.playbackLocked && state.useNativeControls}
      className={className}
      chromeDisabled={hideChrome}
    >
      {children}
    </PlayerSurface>
  )
}

export default PlayerControls
