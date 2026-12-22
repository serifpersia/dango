import React from 'react'
import defaultStyles from './PlayerControls.module.css'
import {
  PlayerTimeline,
  PlayPauseButton,
  PlayerVolume,
  FullscreenButton,
  SeekButton,
} from './PlaybackControls'
import { usePlayer } from './PlayerContext'
import { usePlayerState } from '../../lib/player/usePlayerCore'
import { formatTime } from '../../lib/utils'

type PlayerBarClasses = typeof defaultStyles

interface PlayerBarProps {
  visible: boolean
  timeLabelRef?: React.RefObject<HTMLSpanElement | null>
  timelineChildren?: React.ReactNode
  leftExtra?: React.ReactNode
  rightExtra?: React.ReactNode
  onVolumeExpandedChange?: (expanded: boolean) => void
  classes?: PlayerBarClasses
  className?: string
}

const PlayerBar: React.FC<PlayerBarProps> = ({
  visible,
  timeLabelRef,
  timelineChildren,
  leftExtra,
  rightExtra,
  onVolumeExpandedChange,
  classes,
  className,
}) => {
  const styles = classes ?? defaultStyles
  const player = usePlayer()
  const { duration } = usePlayerState(player)

  return (
    <div
      className={`${styles.controlsOverlay} ${!visible ? styles.hidden : ''} ${className ?? ''}`}
      style={{ pointerEvents: 'none', background: 'none', justifyContent: 'flex-end' }}
      data-speed-boost-ignore="true"
    >
      <div
        className={styles.bottomControls}
        data-speed-boost-ignore="true"
        onClick={(e) => e.stopPropagation()}
      >
        <PlayerTimeline
          classes={{
            container: styles.progressBarContainer,
            scrubbing: styles.scrubbing,
            timeBubble: styles.timeBubble,
            bar: styles.progressBar,
            buffered: styles.bufferedBar,
            watched: styles.watchedBar,
            thumb: styles.thumb,
          }}
          timeLabelRef={timeLabelRef}
        >
          {timelineChildren}
        </PlayerTimeline>

        <div className={styles.bottomControlsRow}>
          <div className={styles.leftControls}>
            <PlayPauseButton className={styles.controlBtn} />
            <PlayerVolume
              buttonClassName={styles.controlBtn}
              onExpandedChange={onVolumeExpandedChange}
            />
            <span className={styles.timeDisplay} ref={timeLabelRef}>
              {formatTime(0)} / {formatTime(duration)}
            </span>
            {leftExtra}
          </div>

          <div className={styles.rightControls}>
            <SeekButton seconds={-10} className={styles.controlBtn} />
            <SeekButton seconds={10} className={styles.controlBtn} />
            {rightExtra}
            <FullscreenButton className={styles.controlBtn} />
          </div>
        </div>
      </div>
    </div>
  )
}

export default PlayerBar
