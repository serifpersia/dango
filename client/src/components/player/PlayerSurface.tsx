import { useCallback, useEffect, useRef, useState } from 'react'
import type { MouseEvent, ReactNode } from 'react'
import type { PlayerEngine } from '../../lib/player/engine'
import { usePlayerState } from '../../lib/player/usePlayerCore'
import { usePlayerInput } from '../../lib/player/usePlayerInput'
import { sideAt, sideSeekStep } from '../../lib/player/sideSeek'
import useCoarsePointer from '../../hooks/useCoarsePointer'
import Icon from '../common/Icon'
import { PlayerProvider } from './PlayerProvider'
import { PlayerStatus } from './PlaybackControls'
import styles from './UnifiedPlayer.module.css'

interface PlayerSurfaceProps {
  engine: PlayerEngine
  topBar?: ReactNode
  bottomBar?: ReactNode
  settingsPanel?: ReactNode
  overlays?: ReactNode
  isInteracting?: boolean
  nativeControls?: boolean
  chromeDisabled?: boolean
  className?: string
  onStageClick?: () => void
  children: ReactNode
}

function isUiTarget(target: EventTarget | null) {
  return (
    target instanceof Element &&
    !!target.closest(
      'button, input, select, textarea, a, [role="button"], [role="slider"], [data-player-ui="true"]'
    )
  )
}

export default function PlayerSurface({
  engine,
  topBar,
  bottomBar,
  settingsPanel,
  overlays,
  isInteracting = false,
  nativeControls = false,
  chromeDisabled = false,
  className,
  onStageClick,
  children,
}: PlayerSurfaceProps) {
  const state = usePlayerState(engine)
  const isCoarse = useCoarsePointer()
  const hideTimer = useRef<ReturnType<typeof setTimeout> | undefined>(undefined)
  const tapTimer = useRef<ReturnType<typeof setTimeout> | undefined>(undefined)
  const lastTap = useRef(0)
  const [nearCenter, setNearCenter] = useState(false)
  const [seekFlash, setSeekFlash] = useState({ side: 0, total: 0, on: false })
  const seekChain = useRef({
    side: 0,
    streak: 0,
    total: 0,
    pending: null as number | null,
    chainTimer: undefined as ReturnType<typeof setTimeout> | undefined,
    toggleTimer: undefined as ReturnType<typeof setTimeout> | undefined,
    flashTimer: undefined as ReturnType<typeof setTimeout> | undefined,
  })
  const interaction = useRef(isInteracting)
  interaction.current = isInteracting
  const clearHideTimer = useCallback(() => {
    clearTimeout(hideTimer.current)
    hideTimer.current = undefined
  }, [])
  const scheduleHide = useCallback(() => {
    clearHideTimer()
    const current = engine.getState()
    if (!current.isPlaying || current.isScrubbing || interaction.current || nativeControls) return
    hideTimer.current = setTimeout(
      () => {
        const current = engine.getState()
        if (interaction.current || current.isScrubbing || !current.isPlaying) return
        engine.setShowControls(false)
      },
      isCoarse ? 5000 : 3000
    )
  }, [engine, isCoarse, nativeControls, clearHideTimer])
  const wake = useCallback(() => {
    engine.setShowControls(true)
    scheduleHide()
  }, [engine, scheduleHide])
  const boostClick = usePlayerInput(engine, wake, !nativeControls && !chromeDisabled)
  const consumeBoostClick = () => {
    if (!boostClick.current) return false
    boostClick.current = false
    return true
  }

  useEffect(() => {
    if (isInteracting || state.isScrubbing || !state.isPlaying) {
      engine.setShowControls(true)
      clearHideTimer()
    } else scheduleHide()
    return clearHideTimer
  }, [
    engine,
    isInteracting,
    state.isPlaying,
    state.isScrubbing,
    state.showControls,
    clearHideTimer,
    scheduleHide,
  ])

  useEffect(
    () => () => {
      clearTimeout(tapTimer.current)
      const chain = seekChain.current
      clearTimeout(chain.chainTimer)
      clearTimeout(chain.toggleTimer)
      clearTimeout(chain.flashTimer)
    },
    []
  )

  const resetSeekChain = useCallback(() => {
    const chain = seekChain.current
    clearTimeout(chain.chainTimer)
    clearTimeout(chain.toggleTimer)
    clearTimeout(chain.flashTimer)
    chain.chainTimer = undefined
    chain.toggleTimer = undefined
    chain.flashTimer = undefined
    chain.side = 0
    chain.streak = 0
    chain.total = 0
    chain.pending = null
    setSeekFlash({ side: 0, total: 0, on: false })
  }, [])

  const handleSideClick = (side: -1 | 1) => {
    const chain = seekChain.current
    clearTimeout(chain.toggleTimer)
    chain.toggleTimer = undefined
    if (side !== chain.side) {
      chain.streak = 0
      chain.total = 0
      chain.pending = null
      chain.side = side
    }
    chain.streak++
    clearTimeout(chain.chainTimer)
    chain.chainTimer = setTimeout(resetSeekChain, 650)
    if (chain.streak === 1) {
      chain.toggleTimer = setTimeout(() => {
        chain.toggleTimer = undefined
        engine.setShowControls(!engine.getState().showControls)
        scheduleHide()
      }, 300)
      return
    }
    const state = engine.getState()
    const base = chain.pending ?? engine.getTimeline().currentTime
    const { total, target, step } = sideSeekStep(
      chain.streak,
      chain.total,
      side,
      base,
      state.duration
    )
    chain.total = total
    if (step > 0) {
      chain.pending = target
      engine.seek(target)
    }
    setSeekFlash({ side, total, on: true })
    clearTimeout(chain.flashTimer)
    chain.flashTimer = setTimeout(() => {
      chain.flashTimer = undefined
      setSeekFlash((current) => ({ ...current, on: false }))
    }, 400)
  }

  const stageClick = (event: MouseEvent<HTMLDivElement>) => {
    if (isUiTarget(event.target) || nativeControls || chromeDisabled) return
    if (consumeBoostClick()) return
    onStageClick?.()
    const rect = event.currentTarget.getBoundingClientRect()
    const side = event.detail === 0 ? 0 : sideAt(event.clientX - rect.left, rect.width)
    if (side !== 0) {
      clearTimeout(tapTimer.current)
      tapTimer.current = undefined
      lastTap.current = 0
      handleSideClick(side)
      return
    }
    const now = Date.now()
    if (now - lastTap.current < 280) {
      clearTimeout(tapTimer.current)
      tapTimer.current = undefined
      lastTap.current = 0
      engine.toggleFullscreen()
      return
    }
    lastTap.current = now
    clearTimeout(tapTimer.current)
    tapTimer.current = setTimeout(() => {
      tapTimer.current = undefined
      engine.setShowControls(!engine.getState().showControls)
      scheduleHide()
    }, 280)
  }

  const visible = state.showControls || state.isScrubbing || isInteracting || !state.isPlaying
  const showCenterPlay =
    visible &&
    (isCoarse || nearCenter) &&
    !state.isBuffering &&
    state.duration > 0 &&
    !nativeControls &&
    !chromeDisabled
  return (
    <PlayerProvider engine={engine}>
      <div
        ref={engine.containerRef}
        data-player-root="true"
        className={`${styles.shell} ${state.isFullscreen ? styles.shellFullscreen : ''} ${className ?? ''}`}
        style={{ cursor: !visible && state.isFullscreen ? 'none' : 'default' }}
        onContextMenu={(event) => event.preventDefault()}
        onPointerMove={(event) => {
          if (event.pointerType !== 'mouse') return
          wake()
          const rect = event.currentTarget.getBoundingClientRect()
          if (rect.width <= 0 || rect.height <= 0) return
          const x = (event.clientX - rect.left) / rect.width
          const y = (event.clientY - rect.top) / rect.height
          const near = x >= 0.35 && x <= 0.65 && y >= 0.25 && y <= 0.75
          if (near !== nearCenter) setNearCenter(near)
        }}
        onFocusIn={wake}
        onMouseLeave={() => {
          if (nearCenter) setNearCenter(false)
          if (
            window.matchMedia?.('(hover: hover) and (pointer: fine)').matches &&
            engine.getState().isPlaying &&
            !interaction.current
          )
            engine.setShowControls(false)
        }}
      >
        <div className={styles.stage} onClick={stageClick}>
          {children}
        </div>
        <button
          type="button"
          className={`${styles.centerPlayPause} ${showCenterPlay ? styles.centerPlayPauseVisible : ''}`}
          data-player-ui="true"
          data-speed-boost-allow="true"
          aria-label={state.isPlaying ? 'Pause' : 'Play'}
          aria-hidden={!showCenterPlay}
          tabIndex={showCenterPlay ? 0 : -1}
          onClick={(event) => {
            event.stopPropagation()
            if (consumeBoostClick()) return
            engine.togglePlay()
            scheduleHide()
          }}
        >
          <Icon name={state.isPlaying ? 'pause' : 'play'} />
        </button>
        {seekFlash.total !== 0 && (
          <>
            <div
              className={`${styles.seekFlash} ${styles.seekFlashLeft} ${
                seekFlash.side < 0 && seekFlash.on ? styles.seekFlashVisible : ''
              }`}
            >
              <div key={`${seekFlash.side}-${seekFlash.total}`} className={styles.seekFlashContent}>
                <Icon name="backward" size={48} />
                <span className={styles.seekFlashLabel}>
                  {seekFlash.total > 0 ? `+${seekFlash.total}s` : `${seekFlash.total}s`}
                </span>
              </div>
            </div>
            <div
              className={`${styles.seekFlash} ${styles.seekFlashRight} ${
                seekFlash.side > 0 && seekFlash.on ? styles.seekFlashVisible : ''
              }`}
            >
              <div key={`${seekFlash.side}-${seekFlash.total}`} className={styles.seekFlashContent}>
                <Icon name="forward" size={48} />
                <span className={styles.seekFlashLabel}>
                  {seekFlash.total > 0 ? `+${seekFlash.total}s` : `${seekFlash.total}s`}
                </span>
              </div>
            </div>
          </>
        )}
        {overlays}
        {(state.error || state.playBlocked) && (
          <div className={styles.engineStatus} data-player-ui="true">
            <PlayerStatus />
          </div>
        )}
        {!chromeDisabled && !nativeControls && (
          <div className={styles.uiLayer}>
            <div data-player-ui="true">{topBar}</div>
            <div data-player-ui="true">{bottomBar}</div>
            {settingsPanel && <div data-player-ui="true">{settingsPanel}</div>}
          </div>
        )}
      </div>
    </PlayerProvider>
  )
}
