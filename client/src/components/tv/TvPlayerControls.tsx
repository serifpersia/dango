import React, { useState, useEffect, useRef } from 'react'
import Icon from '../common/Icon'
import styles from './TvPlayerControls.module.css'
import CenterControls from '../player/CenterControls'
import ControlTopBar from '../player/ControlTopBar'
import TvBottomBar from './TvBottomBar'
import TvSettings, { type TvSettingsView } from './TvSettings'
import PlayerSurface from '../player/PlayerSurface'
import type { AmbientLightSettings } from '../../hooks/useAmbientLight'
import type useVideoPlayer from '../../hooks/useVideoPlayer'
import { usePlayerState } from '../../lib/player/usePlayerCore'
import { buildCueCss, fitSubtitleSize, type SubtitleStyleSettings } from '../../lib/subtitleStyle'

interface TvPlayerControlsProps {
  player: ReturnType<typeof useVideoPlayer>
  title: string
  episodeLabel?: string
  server?: string
  audioTracks: { language: string; label: string }[]
  selectedAudioTrack: number
  onAudioTrackChange: (index: number) => void
  subtitles: { language: string; label: string; url: string }[]
  selectedSubtitle: number
  onSubtitleChange: (index: number) => void
  streams: { quality: string; type: string }[]
  resolutionIdx: number
  onResolutionChange: (idx: number) => void
  onBack: () => void
  children?: React.ReactNode
  videoDelayEnabled?: boolean
  onVideoDelayToggle?: (value: boolean) => void
  videoDelayMs?: number
  onVideoDelayChange?: (ms: number) => void
  onCalibrateAvSync?: () => void
  subtitleDelayMs?: number
  onSubtitleDelayChange?: (ms: number) => void
  showNextEpisodeButton?: boolean
  onNextEpisode?: () => void
  isLoading?: boolean
  isTheaterMode: boolean
  onTheaterModeToggle: () => void
  ambientSettings?: AmbientLightSettings
  onAmbientChange?: (patch: Partial<AmbientLightSettings>) => void
  hideChrome?: boolean
  className?: string
  onOpenSubtitles?: () => void
  openSubLanguages?: { id: string; language?: string; label?: string; count?: number }[]
  openSubFiles?: { id: string; language?: string; label: string; url: string }[]
  openSubLoading?: boolean
  openSubError?: string | null
  onOpenSubLangSelect?: (langId: string) => void
  onOpenSubFileSelect?: (file: { id: string; language: string; label: string; url: string }) => void
}

const TvPlayerControls: React.FC<TvPlayerControlsProps> = ({
  player,
  title,
  episodeLabel,
  server,
  audioTracks,
  selectedAudioTrack,
  onAudioTrackChange,
  subtitles,
  selectedSubtitle,
  onSubtitleChange,
  streams,
  resolutionIdx,
  onResolutionChange,
  onBack,
  children,
  videoDelayEnabled = false,
  onVideoDelayToggle,
  videoDelayMs = 0,
  onVideoDelayChange,
  onCalibrateAvSync,
  subtitleDelayMs = 0,
  onSubtitleDelayChange,
  showNextEpisodeButton = false,
  onNextEpisode,
  isLoading = false,
  isTheaterMode,
  onTheaterModeToggle,
  ambientSettings,
  onAmbientChange,
  hideChrome = false,
  className,
  onOpenSubtitles,
  openSubLanguages,
  openSubFiles,
  openSubLoading,
  openSubError,
  onOpenSubLangSelect,
  onOpenSubFileSelect,
}) => {
  const { state, refs, actions } = player
  const videoRef = refs.videoRef
  const {
    subtitleFont,
    subtitleFontSize,
    subtitlePosition,
    subtitleBgOpacity,
    subtitleBgColor,
    subtitleTextColor,
    subtitleEdge,
    subtitleOutlineWidth,
    subtitleOutlineColor,
    subtitleBold,
  } = state
  const [settingsView, setSettingsView] = useState<TvSettingsView>(null)
  const timeLabelRef = useRef<HTMLSpanElement>(null)
  const [videoBoxH, setVideoBoxH] = useState(0)

  useEffect(() => {
    const video = videoRef.current
    if (!video) return
    const update = () => setVideoBoxH(video.clientHeight || 0)
    update()
    const observer = new ResizeObserver(update)
    observer.observe(video)
    return () => observer.disconnect()
  }, [videoRef])
  const handleSubtitleStyleChange = actions.setSubtitleStyle

  useEffect(() => {
    const styleId = 'tv-player-subtitle-style'
    let styleTag = document.getElementById(styleId)
    if (!styleTag) {
      styleTag = document.createElement('style')
      styleTag.id = styleId
      document.head.appendChild(styleTag)
    }

    const subtitleStyle: SubtitleStyleSettings = {
      font: subtitleFont,
      fontSize: subtitleFontSize,
      position: subtitlePosition,
      bgOpacity: subtitleBgOpacity,
      bgColor: subtitleBgColor,
      textColor: subtitleTextColor,
      edge: subtitleEdge,
      outlineWidth: subtitleOutlineWidth,
      outlineColor: subtitleOutlineColor,
      bold: subtitleBold,
    }
    const video = videoRef.current
    const fittedSize = fitSubtitleSize(subtitleFontSize, videoBoxH || video?.clientHeight || 720)
    styleTag.textContent = buildCueCss({ ...subtitleStyle, fontSize: fittedSize })

    if (video) {
      const getLift = () => {
        const raw = Number(subtitlePosition)
        return isNaN(raw) ? 0 : Math.max(0, Math.min(100, raw))
      }

      const setCueLine = (cue: unknown, line: number) => {
        try {
          const vttCue = cue as { snapToLines?: boolean; line?: number }
          vttCue.snapToLines = false
          vttCue.line = line
        } catch {
          // ignore
        }
      }

      const cueMetrics = () => {
        const px = fittedSize * 16
        const h = video.videoHeight || video.clientHeight || 720
        const w = video.videoWidth || video.clientWidth || 1280
        return { step: ((px * 1.3) / h) * 100, chars: Math.max(20, Math.floor(w / (px * 0.55))) }
      }

      const restackTrack = (track: TextTrack) => {
        const pos = Math.max(0, Math.min(100, 100 - getLift()))
        const active = Array.from(track.activeCues ?? [])
        if (active.length <= 1) {
          active.forEach((cue) => setCueLine(cue, pos))
          return
        }
        const { step, chars } = cueMetrics()
        let bottom = pos
        for (let i = active.length - 1; i >= 0; i--) {
          const text = String((active[i] as { text?: unknown }).text ?? '').replace(/<[^>]*>/g, '')
          const visual = text
            .split('\n')
            .reduce((n, seg) => n + Math.max(1, Math.ceil(seg.length / chars)), 0)
          const top = bottom - visual * step
          setCueLine(active[i], Math.max(0, top))
          bottom = top - step * 0.4
        }
      }

      const updateCuePosition = () => {
        const pos = Math.max(0, Math.min(100, 100 - getLift()))
        Array.from(video.textTracks).forEach((track) => {
          if (!track.cues) return
          Array.from(track.cues).forEach((cue: unknown) => setCueLine(cue, pos))
          if (track.mode === 'showing') restackTrack(track)
        })
      }

      updateCuePosition()
      const handleCueChange = (e: Event) => {
        const track = e.target as TextTrack
        if (track.mode === 'showing') restackTrack(track)
      }
      const handleAddTrack = () => {
        Array.from(video.textTracks).forEach((t) => {
          t.removeEventListener('cuechange', handleCueChange)
          t.addEventListener('cuechange', handleCueChange)
        })
        updateCuePosition()
      }
      Array.from(video.textTracks).forEach((t) => {
        t.addEventListener('cuechange', handleCueChange)
      })
      video.textTracks.addEventListener('addtrack', handleAddTrack)
      const trackElements = Array.from(video.querySelectorAll('track'))
      const handleTrackLoad = () => updateCuePosition()
      trackElements.forEach((el) => el.addEventListener('load', handleTrackLoad))
      return () => {
        Array.from(video.textTracks).forEach((t) => {
          t.removeEventListener('cuechange', handleCueChange)
        })
        video.textTracks.removeEventListener('addtrack', handleAddTrack)
        trackElements.forEach((el) => el.removeEventListener('load', handleTrackLoad))
      }
    }
  }, [
    subtitleFont,
    subtitleFontSize,
    subtitlePosition,
    subtitleBgOpacity,
    subtitleBgColor,
    subtitleTextColor,
    subtitleEdge,
    subtitleOutlineWidth,
    subtitleOutlineColor,
    subtitleBold,
    selectedSubtitle,
    subtitles,
    videoRef,
    videoBoxH,
  ])

  const hasSubtitles = subtitles.length > 0 || !!onOpenSubtitles
  const isSubtitleActive = selectedSubtitle >= 0

  const openSettings = () => {
    setSettingsView('main')
    actions.setShowControls(true)
  }

  const closeSettings = () => {
    setSettingsView(null)
  }

  const controlsVisible = state.showControls || !!settingsView
  const mediaState = usePlayerState(player.engine)
  const audio =
    mediaState.audioTracks.find((track) => track.id === mediaState.activeAudioTrack) ??
    audioTracks[selectedAudioTrack]
  const subtitle =
    selectedSubtitle >= 0
      ? (subtitles[selectedSubtitle] ??
        mediaState.subtitleTracks.find((track) => track.id === selectedSubtitle))
      : undefined

  const topBar = (
    <ControlTopBar
      visible={controlsVisible}
      title={title}
      episode={episodeLabel}
      server={isLoading ? undefined : server}
      audio={isLoading ? undefined : audio?.label || audio?.language}
      subtitles={isLoading ? undefined : subtitle?.label || subtitle?.language}
      onBack={onBack}
      classes={{
        overlay: styles.controlsOverlay,
        hidden: styles.hidden,
        top: styles.topControls,
        backBtn: styles.backBtn,
        titleInfo: styles.videoTitleInfo,
        title: styles.animeTitle,
        episode: styles.episodeLabel,
      }}
    />
  )

  const center = !isLoading && !state.isBuffering && state.duration > 0 ? <CenterControls /> : null

  const bottomBar = (
    <TvBottomBar
      player={player}
      visible={controlsVisible}
      settingsOpen={!!settingsView}
      onOpenSettings={openSettings}
      onCloseSettings={closeSettings}
      hasSubtitles={hasSubtitles}
      isSubtitleActive={isSubtitleActive}
      subtitles={subtitles}
      onSubtitleChange={onSubtitleChange}
      showNextEpisodeButton={showNextEpisodeButton}
      onNextEpisode={onNextEpisode}
      isTheaterMode={isTheaterMode}
      onTheaterModeToggle={onTheaterModeToggle}
      timeLabelRef={timeLabelRef}
    />
  )

  const settingsNode = settingsView ? (
    <TvSettings
      view={settingsView}
      onSelectView={setSettingsView}
      onClose={closeSettings}
      player={player}
      onSubtitleStyleChange={handleSubtitleStyleChange}
      streams={streams}
      resolutionIdx={resolutionIdx}
      onResolutionChange={onResolutionChange}
      hasSubtitles={hasSubtitles}
      subtitles={subtitles}
      selectedSubtitle={selectedSubtitle}
      isSubtitleActive={isSubtitleActive}
      onSubtitleChange={onSubtitleChange}
      audioTracks={audioTracks}
      selectedAudioTrack={selectedAudioTrack}
      onAudioTrackChange={onAudioTrackChange}
      videoDelayEnabled={videoDelayEnabled}
      onVideoDelayToggle={onVideoDelayToggle}
      videoDelayMs={videoDelayMs}
      onVideoDelayChange={onVideoDelayChange}
      onCalibrate={() => {
        setSettingsView(null)
        onCalibrateAvSync?.()
      }}
      subtitleDelayMs={subtitleDelayMs}
      onSubtitleDelayChange={onSubtitleDelayChange}
      ambientSettings={ambientSettings}
      onAmbientChange={onAmbientChange}
      onOpenSubtitles={() => {
        onOpenSubtitles?.()
        setSettingsView('opensub-langs')
      }}
      openSubLanguages={openSubLanguages}
      openSubFiles={openSubFiles}
      openSubLoading={openSubLoading}
      openSubError={openSubError}
      onOpenSubLangSelect={(langId) => {
        onOpenSubLangSelect?.(langId)
        setSettingsView('opensub-files')
      }}
      onOpenSubFileSelect={(file) => {
        onOpenSubFileSelect?.(file)
        closeSettings()
      }}
    />
  ) : null

  const overlays = (
    <>
      {!hideChrome && isLoading && (
        <div className={styles.loadingOverlay} aria-hidden="true">
          <div className={styles.loadingDots}>
            <div className={styles.dot}></div>
            <div className={styles.dot}></div>
            <div className={styles.dot}></div>
          </div>
        </div>
      )}
      {!hideChrome && state.isBuffering && !isLoading && (
        <div className={styles.bufferingOverlay} aria-hidden="true">
          <div className={styles.bufferingSpinner}></div>
        </div>
      )}
      {state.isSpeedBoostActive && (
        <div className={styles.speedBoostBadge} aria-hidden="true">
          <span>{state.speedBoostRate}x</span>
          <Icon name="forward" size={12} />
        </div>
      )}
    </>
  )

  return (
    <PlayerSurface
      engine={player.engine}
      topBar={topBar}
      centerControls={center}
      bottomBar={!isLoading && state.duration > 0 ? bottomBar : null}
      settingsPanel={settingsNode}
      overlays={overlays}
      isInteracting={!!settingsView || state.showVolumeSlider}
      nativeControls={state.useNativeControls}
      onStageClick={closeSettings}
      className={`${state.isFullscreen ? styles.fullscreenFlat : ''} ${className ?? ''}`}
      chromeDisabled={hideChrome}
    >
      {children}
    </PlayerSurface>
  )
}

export default TvPlayerControls
