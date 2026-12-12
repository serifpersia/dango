import { profileStorage } from '../lib/profileStorage'
import { useState, useEffect, useCallback, useRef } from 'react'
import type Hls from 'hls.js'
import type useVideoPlayer from './useVideoPlayer'
import { pickSubtitleIndex, subtitleKey } from '../lib/subtitles'
import {
  buildOverlayCss,
  fitSubtitleSize,
  renderCueHtml,
  stripCueTags,
  subtitleBottomPx,
  type SubtitleStyleSettings,
} from '../lib/subtitleStyle'

export interface SubtitleTrack {
  language: string
  label: string
  url: string
  source?: 'provider' | 'opensub'
  encoding?: string
}

interface UseTvSubtitlesOptions {
  videoRef: { current: HTMLVideoElement | null }
  hlsRef: { current: Hls | null }
  player: ReturnType<typeof useVideoPlayer>
  isEmbedProvider: boolean
  referer: string
  source: string
  selectedServer: string
  overlayActiveBase: boolean
  effectiveVideoDelayMs: number
  streamKeyRef: { current: string }
}

export function pickDefaultTvSubtitle(subs: SubtitleTrack[]): number {
  let lastKey: string | null = null
  let enabled = true
  try {
    lastKey = profileStorage.getItem('tvLastSubtitle')
    enabled = profileStorage.getItem('tvSubtitlesEnabled') !== 'false'
  } catch {
    // ignore
  }
  return pickSubtitleIndex(subs, { lastKey, enabled })
}

export function persistTvSubtitlePick(pick: number, subs?: SubtitleTrack[]) {
  if (pick < 0) return
  try {
    profileStorage.setItem('tvSubtitlesEnabled', 'true')
    profileStorage.setItem('tvSelectedSubtitle', String(pick))
    const chosen = subs?.[pick]
    if (chosen) profileStorage.setItem('tvLastSubtitle', subtitleKey(chosen))
  } catch {
    // ignore
  }
}

const openSubLabel = (label: string) =>
  label.startsWith('[Open Subs]') ? label : `[Open Subs] ${label}`

export function useTvSubtitles({
  videoRef,
  hlsRef,
  player,
  isEmbedProvider,
  referer,
  source,
  selectedServer,
  overlayActiveBase,
  effectiveVideoDelayMs,
  streamKeyRef,
}: UseTvSubtitlesOptions) {
  const [subtitles, setSubtitles] = useState<SubtitleTrack[]>([])
  const [selectedSubtitle, setSelectedSubtitle] = useState<number>(-1)
  const selectedSubtitleRef = useRef(selectedSubtitle)
  useEffect(() => {
    selectedSubtitleRef.current = selectedSubtitle
  }, [selectedSubtitle])
  const manualTrackElsRef = useRef<HTMLTrackElement[]>([])
  const subtitleOverlayRef = useRef<HTMLDivElement>(null)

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

  const subtitleOverlayActive = overlayActiveBase || subtitleDelayMs !== 0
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

  const pickDefaultSubtitle = useCallback((subs: SubtitleTrack[]): number => {
    return pickDefaultTvSubtitle(subs)
  }, [])
  const persistSubtitlePick = useCallback((pick: number, subs?: SubtitleTrack[]) => {
    persistTvSubtitlePick(pick, subs)
  }, [])
  const applyProviderSubtitles = useCallback(
    (subs: SubtitleTrack[]) => {
      setSubtitles(subs)
      if (subs.length > 0) {
        const pick = pickDefaultSubtitle(subs)
        setSelectedSubtitle(pick)
        if (pick >= 0) persistSubtitlePick(pick, subs)
      } else {
        setSelectedSubtitle(-1)
      }
    },
    [pickDefaultSubtitle, persistSubtitlePick]
  )
  const clearSubtitles = useCallback(() => {
    setSubtitles([])
  }, [])
  const hasManualTracks = useCallback(() => manualTrackElsRef.current.length > 0, [])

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
    [persistSubtitlePick, streamKeyRef]
  )

  const handleSubtitleChange = useCallback(
    (index: number) => {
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
    },
    [hlsRef, subtitleOverlayActive, subtitles, videoRef]
  )

  useEffect(() => {
    const hls = hlsRef.current
    if (!hls || typeof hls.subtitleTrack !== 'number') return
    if (!Array.isArray(hls.subtitleTracks) || hls.subtitleTracks.length === 0) return
    if (manualTrackElsRef.current.length > 0) return
    if (selectedSubtitle >= 0) hls.subtitleTrack = selectedSubtitle
    else hls.subtitleTrack = -1
  }, [hlsRef, selectedSubtitle])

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
  }, [hlsRef, subtitles, referer, isEmbedProvider, source, selectedServer, videoRef])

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
    hlsRef,
    player.state.subtitleFontSize,
    player.state.subtitlePosition,
    selectedSubtitle,
    subtitles,
    isEmbedProvider,
    source,
    videoRef,
    subtitleOverlayActive,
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
    hlsRef,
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

  return {
    subtitles,
    selectedSubtitle,
    setSelectedSubtitle,
    subtitleDelayMs,
    handleSubtitleDelayChange,
    subtitleOverlayActive,
    subtitleOverlayRef,
    suppressNativeSubtitles,
    hasManualTracks,
    applyProviderSubtitles,
    clearSubtitles,
    setOpenSubTrack,
    handleSubtitleChange,
  }
}
