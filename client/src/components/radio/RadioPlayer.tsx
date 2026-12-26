import React, { useCallback, useEffect, useRef, useState } from 'react'
import { createPortal } from 'preact/compat'
import Icon from '../common/Icon'
import MediaPlayerBar, { MediaPlayerButton } from '../player/MediaPlayerBar'
import { trpcClient } from '../../lib/trpc'
import { clearDiscordPresence } from '../../lib/trpcBeacon'
import type { RadioStation, ListenMoeNowPlaying } from '../../hooks/useRadio'
import { songArt, songArtist } from '../../hooks/useRadio'
import styles from '../asmr/Asmr.module.css'
import radioStyles from './Radio.module.css'

interface RadioPlayerProps {
  station: RadioStation
  nowPlaying: ListenMoeNowPlaying
  connected: boolean
  expanded: boolean
  onStationStep: (delta: number) => void
  onExpandedChange: (expanded: boolean) => void
  onClose: () => void
}

function formatElapsed(startTime: string | null): string {
  if (!startTime) return ''
  const delta = Math.max(0, Math.floor((Date.now() - new Date(startTime).getTime()) / 1000))
  const m = Math.floor(delta / 60)
  const s = delta % 60
  return `${m}:${String(s).padStart(2, '0')}`
}

function elapsedSeconds(startTime: string | null): number {
  if (!startTime) return 0
  return Math.max(0, Math.floor((Date.now() - new Date(startTime).getTime()) / 1000))
}

const RadioPlayer: React.FC<RadioPlayerProps> = ({
  station,
  nowPlaying,
  connected,
  expanded,
  onStationStep,
  onExpandedChange,
  onClose,
}) => {
  const audioRef = useRef<HTMLAudioElement | null>(null)
  const radioSessionIdRef = useRef(Math.random().toString(36).substring(2))
  const [isPlaying, setIsPlaying] = useState(false)
  const [showArt, setShowArt] = useState(true)
  const [showHistoryPanel, setShowHistoryPanel] = useState(false)
  const [showControls, setShowControls] = useState(true)
  const [elapsed, setElapsed] = useState('')
  const [volume, setVolume] = useState(() => {
    const saved = parseFloat(localStorage.getItem('radioVolume') || '')
    return Number.isFinite(saved) ? Math.min(1, Math.max(0, saved)) : 1
  })
  const lastVolumeRef = useRef(volume > 0 ? volume : 1)
  const volumeRef = useRef(volume)
  volumeRef.current = volume

  const song = nowPlaying.song
  const cover = songArt(song) || station.favicon || null
  const [artFailed, setArtFailed] = useState(false)
  useEffect(() => {
    setArtFailed(false)
  }, [cover])
  const effectiveCover = artFailed ? null : cover
  const hasImages = !!effectiveCover
  const headline = song ? `${songArtist(song)} — ${song.title}` : station.name

  const sendRadioPresence = useCallback(
    (playing: boolean) => {
      const sessionId = radioSessionIdRef.current
      trpcClient.discord.radioPresence
        .mutate({
          title: headline,
          trackLabel: station.name,
          isPlaying: playing,
          thumbnail: effectiveCover || '',
          currentTime: elapsedSeconds(nowPlaying.startTime),
          sessionId,
        })
        .catch(() => {})
      trpcClient.discord.heartbeat.mutate({ sessionId }).catch(() => {})
    },
    [station.name, headline, effectiveCover, nowPlaying.startTime]
  )

  useEffect(() => {
    sendRadioPresence(isPlaying)
  }, [sendRadioPresence, isPlaying, station.id, expanded])

  useEffect(() => {
    if (!isPlaying) return
    const id = window.setInterval(() => sendRadioPresence(true), 15000)
    return () => window.clearInterval(id)
  }, [isPlaying, sendRadioPresence])

  useEffect(() => {
    const sid = radioSessionIdRef.current
    const clearPresence = () => clearDiscordPresence(sid)
    const handlePageHide = () => clearPresence()
    const handleVisibility = () => {
      if (document.visibilityState === 'hidden') clearPresence()
    }
    window.addEventListener('pagehide', handlePageHide)
    window.addEventListener('beforeunload', handlePageHide)
    document.addEventListener('visibilitychange', handleVisibility)
    return () => {
      window.removeEventListener('pagehide', handlePageHide)
      window.removeEventListener('beforeunload', handlePageHide)
      document.removeEventListener('visibilitychange', handleVisibility)
      clearPresence()
    }
  }, [])

  useEffect(() => {
    const audio = audioRef.current
    if (!audio) return
    setIsPlaying(false)
    audio.src = station.streamUrl
    audio.load()
    audio.volume = volumeRef.current
    audio.play().catch(() => setIsPlaying(false))
    return () => {
      audio.removeAttribute('src')
    }
  }, [station.id, station.streamUrl])

  useEffect(() => {
    const audio = audioRef.current
    if (audio) audio.volume = volume
  }, [volume])

  useEffect(() => {
    if (!expanded) return
    document.body.classList.add('asmr-player-open')
    return () => document.body.classList.remove('asmr-player-open')
  }, [expanded])

  useEffect(() => {
    if (!expanded) return
    setShowControls(true)
  }, [expanded])

  useEffect(() => {
    if (!nowPlaying.startTime) {
      setElapsed('')
      return
    }
    setElapsed(formatElapsed(nowPlaying.startTime))
    const id = window.setInterval(() => setElapsed(formatElapsed(nowPlaying.startTime)), 1000)
    return () => window.clearInterval(id)
  }, [nowPlaying.startTime, nowPlaying.song?.id])

  useEffect(() => {
    if (!expanded) return
    const onKey = (e: KeyboardEvent) => {
      if (e.key === 'Escape') {
        if (showHistoryPanel) setShowHistoryPanel(false)
        else onExpandedChange(false)
      }
    }
    window.addEventListener('keydown', onKey)
    return () => window.removeEventListener('keydown', onKey)
  }, [expanded, showHistoryPanel, onExpandedChange])

  const togglePlay = () => {
    const audio = audioRef.current
    if (!audio) return
    if (audio.paused) {
      audio.load()
      audio.play().catch(() => {})
    } else {
      audio.pause()
    }
  }

  const changeVolume = (value: number) => {
    const next = Math.min(1, Math.max(0, value))
    if (next > 0) lastVolumeRef.current = next
    setVolume(next)
    localStorage.setItem('radioVolume', String(next))
  }

  const toggleMute = () => {
    changeVolume(volume > 0 ? 0 : lastVolumeRef.current || 1)
  }

  const bar = (
    <MediaPlayerBar
      label="Radio player"
      docked={expanded}
      hidden={expanded && !showControls}
      leading={
        <MediaPlayerButton
          label={expanded ? 'Minimize player' : 'Expand player'}
          title={expanded ? 'Minimize to browse' : 'Expand'}
          onClick={() => onExpandedChange(!expanded)}
        >
          {expanded ? <Icon name="chevron-down" /> : <Icon name="chevron-up" />}
        </MediaPlayerButton>
      }
      title={headline}
      meta={
        <>
          <span className={radioStyles.liveBadge}>
            <Icon name="broadcast-tower" size={10} /> LIVE
          </span>
          {elapsed && <span>{elapsed}</span>}
          {connected && nowPlaying.listeners > 0 && (
            <span>{nowPlaying.listeners} listening</span>
          )}
          {!connected && station.source === 'listen.moe' && <span>connecting…</span>}
        </>
      }
      subtitle={station.name}
      isPlaying={isPlaying}
      onTogglePlay={togglePlay}
      onPrev={() => onStationStep(-1)}
      onNext={() => onStationStep(1)}
      volume={{
        value: volume,
        muted: volume === 0,
        onChange: changeVolume,
        onToggleMute: toggleMute,
      }}
      actions={
        <>
          {expanded && hasImages && (
            <MediaPlayerButton
              label={showArt ? 'Hide art' : 'Show art'}
              title={showArt ? 'Hide art' : 'Show art'}
              onClick={() => setShowArt((v) => !v)}
            >
              {showArt ? <Icon name="eye-slash" /> : <Icon name="image" />}
            </MediaPlayerButton>
          )}
          {expanded && nowPlaying.lastPlayed.length > 0 && (
            <MediaPlayerButton
              label={showHistoryPanel ? 'Hide history' : 'Show history'}
              title="Recently played"
              active={showHistoryPanel}
              onClick={() => setShowHistoryPanel((v) => !v)}
            >
              <Icon name="list-ol" />
            </MediaPlayerButton>
          )}
          <MediaPlayerButton label="Close player" onClick={onClose}>
            <Icon name="times" />
          </MediaPlayerButton>
        </>
      }
    >
      {expanded && showHistoryPanel && (
        <>
          <div className={styles.npBackdrop} onClick={() => setShowHistoryPanel(false)} />
          <div className={styles.chapterPanel}>
            {nowPlaying.lastPlayed.map((s) => (
              <div key={s.id} className={styles.chapterRow}>
                <span
                  className={styles.chapterRowLabel}
                  title={`${songArtist(s)} — ${s.title}`}
                >
                  {songArtist(s)} — {s.title}
                </span>
              </div>
            ))}
          </div>
        </>
      )}
    </MediaPlayerBar>
  )

  const audioEl = (
    <audio
      ref={audioRef}
      preload="none"
      onPlay={() => setIsPlaying(true)}
      onPause={() => setIsPlaying(false)}
    />
  )

  if (!expanded) {
    return createPortal(
      <>
        {audioEl}
        {bar}
      </>,
      document.body
    )
  }

  return createPortal(
    <>
      {audioEl}
      <div className={`${styles.npOverlay} ${!showControls ? styles.npOverlayControlsHidden : ''}`}>
        <div
          className={`${styles.npStage} ${!showArt || !hasImages ? styles.npStageBlank : ''}`}
          onClick={() => setShowControls((v) => !v)}
        >
          {showArt && hasImages && effectiveCover && (
            <div className={radioStyles.coverWrap}>
              <img
                src={effectiveCover}
                alt={headline}
                loading="lazy"
                decoding="async"
                draggable={false}
                className={radioStyles.cover}
                onError={() => setArtFailed(true)}
              />
            </div>
          )}
        </div>
        {bar}
      </div>
    </>,
    document.body
  )
}

export default RadioPlayer
