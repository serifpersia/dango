import React from 'react'
import Icon from '../common/Icon'
import styles from './MediaPlayerBar.module.css'

interface MediaPlayerButtonProps {
  label: string
  title?: string
  active?: boolean
  disabled?: boolean
  className?: string
  onClick?: (event: React.MouseEvent<HTMLButtonElement>) => void
  children: React.ReactNode
}

export const MediaPlayerButton: React.FC<MediaPlayerButtonProps> = ({
  label,
  title,
  active,
  disabled,
  className,
  onClick,
  children,
}) => (
  <button
    type="button"
    className={`${styles.playerBtn} ${active ? styles.playerBtnActive : ''} ${className ?? ''}`}
    onClick={onClick}
    disabled={disabled}
    aria-label={label}
    title={title ?? label}
    aria-pressed={active === undefined ? undefined : active}
  >
    {children}
  </button>
)

interface MediaPlayerVolume {
  value: number
  muted: boolean
  onChange: (value: number) => void
  onToggleMute: () => void
}

export interface MediaPlayerBarProps {
  label: string
  docked?: boolean
  hidden?: boolean
  leading?: React.ReactNode
  status?: React.ReactNode
  title: string
  meta?: React.ReactNode
  series?: React.ReactNode
  subtitle?: React.ReactNode
  progress?: number | null
  onSeek?: (ratio: number) => void
  onSeekStart?: () => void
  onSeekEnd?: () => void
  seekDisabled?: boolean
  isPlaying: boolean
  onTogglePlay: () => void
  playDisabled?: boolean
  canPrev?: boolean
  canNext?: boolean
  onPrev?: () => void
  onNext?: () => void
  onSeekBy?: (seconds: number) => void
  seekByDisabled?: boolean
  volume?: MediaPlayerVolume
  actions?: React.ReactNode
  containerRef?: React.Ref<HTMLDivElement>
  children?: React.ReactNode
}

const MediaPlayerBar: React.FC<MediaPlayerBarProps> = ({
  label,
  docked,
  hidden,
  leading,
  status,
  title,
  meta,
  series,
  subtitle,
  progress,
  onSeek,
  onSeekStart,
  onSeekEnd,
  seekDisabled,
  isPlaying,
  onTogglePlay,
  playDisabled,
  canPrev = true,
  canNext = true,
  onPrev,
  onNext,
  onSeekBy,
  seekByDisabled,
  volume,
  actions,
  containerRef,
  children,
}) => {
  const clampedProgress = Math.min(1, Math.max(0, progress ?? 0))
  const volumeLevel = volume ? (volume.muted ? 0 : volume.value) : 0
  const volumeIcon =
    volumeLevel === 0 ? 'volume-mute' : volumeLevel < 0.5 ? 'volume-down' : 'volume-up'
  const barClass = [
    styles.playerBar,
    docked ? styles.playerBarDocked : '',
    hidden ? styles.playerBarDockedHidden : '',
  ]
    .filter(Boolean)
    .join(' ')

  return (
    <div
      ref={containerRef}
      data-player-root="true"
      className={barClass}
      role="region"
      aria-label={label}
    >
      {onSeek && progress != null && (
        <input
          type="range"
          className={styles.playerSeek}
          min={0}
          max={1}
          step={0.001}
          value={clampedProgress}
          onChange={(e) => onSeek(Number(e.currentTarget.value))}
          onPointerDown={onSeekStart}
          onPointerUp={onSeekEnd}
          onPointerCancel={onSeekEnd}
          onLostPointerCapture={onSeekEnd}
          disabled={seekDisabled}
          style={{ '--progress-percent': `${clampedProgress * 100}%` } as React.CSSProperties}
          aria-label="Seek"
        />
      )}

      <div className={styles.playerLeft}>
        {leading}
        <div className={styles.playerInfo}>
          {status && <div className={styles.playerStatus}>{status}</div>}
          <div className={styles.playerLineOne}>
            <span className={styles.playerTrackName} title={title}>
              {title}
            </span>
            {meta && <span className={styles.playerMetaSep}>{meta}</span>}
            {series && (
              <span className={styles.playerSeriesTitle} title={String(series)}>
                {series}
              </span>
            )}
          </div>
          {subtitle && <div className={styles.playerLineTwo}>{subtitle}</div>}
        </div>
      </div>

      <div className={styles.playerCenter}>
        <div className={styles.transport}>
          {onPrev && (
            <button
              type="button"
              className={styles.transportBtn}
              onClick={onPrev}
              disabled={!canPrev}
              aria-label="Previous"
            >
              <Icon name="step-backward" />
            </button>
          )}
          {onSeekBy && (
            <button
              type="button"
              className={styles.transportBtn}
              onClick={() => onSeekBy(-10)}
              disabled={seekByDisabled}
              aria-label="Rewind 10 seconds"
              title="Rewind 10 seconds"
            >
              <Icon name="replay-10" />
            </button>
          )}
          <button
            type="button"
            className={`${styles.transportBtn} ${styles.playPauseBtn}`}
            onClick={onTogglePlay}
            disabled={playDisabled}
            aria-label={isPlaying ? 'Pause' : 'Play'}
          >
            <Icon name={isPlaying ? 'pause' : 'play'} />
          </button>
          {onSeekBy && (
            <button
              type="button"
              className={styles.transportBtn}
              onClick={() => onSeekBy(10)}
              disabled={seekByDisabled}
              aria-label="Forward 10 seconds"
              title="Forward 10 seconds"
            >
              <Icon name="forward-10" />
            </button>
          )}
          {onNext && (
            <button
              type="button"
              className={styles.transportBtn}
              onClick={onNext}
              disabled={!canNext}
              aria-label="Next"
            >
              <Icon name="step-forward" />
            </button>
          )}
        </div>

        {volume && (
          <div className={styles.volumeWrap}>
            <button
              type="button"
              className={styles.transportBtn}
              onClick={volume.onToggleMute}
              aria-label={volume.muted ? 'Unmute' : 'Mute'}
              aria-pressed={volume.muted}
            >
              <Icon name={volumeIcon} />
            </button>
            <div className={styles.volumePanel}>
              <input
                type="range"
                className={styles.volumeSlider}
                min={0}
                max={1}
                step={0.01}
                value={volumeLevel}
                onChange={(e) => volume.onChange(Number(e.currentTarget.value))}
                style={{ '--volume-percent': `${volumeLevel * 100}%` } as React.CSSProperties}
                aria-label="Volume"
              />
            </div>
          </div>
        )}
      </div>

      {actions && <div className={styles.playerRight}>{actions}</div>}

      {children}
    </div>
  )
}

export default MediaPlayerBar
