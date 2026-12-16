import React from 'react'
import styles from './PlayerControls.module.css'
import Icon from '../common/Icon'
import PlayerBar from './PlayerBar'
import type { SkipInterval } from '../../types/player'
import type useVideoPlayer from '../../hooks/useVideoPlayer'
import type { useControlHandlers } from '../../hooks/useControlHandlers'

interface PlayerBottomBarProps {
  player: ReturnType<typeof useVideoPlayer>
  handlers: ReturnType<typeof useControlHandlers>
  visible: boolean
  skipIntervals: SkipInterval[]
  showNextEpisodeButton: boolean
  onNextEpisode: () => void
  isTheaterMode: boolean
  onTheaterModeToggle: () => void
  settingsBtnRef: React.RefObject<HTMLButtonElement | null>
  timeDisplayRef: React.RefObject<HTMLSpanElement | null>
}

const PlayerBottomBar: React.FC<PlayerBottomBarProps> = ({
  player,
  handlers,
  visible,
  skipIntervals,
  showNextEpisodeButton,
  onNextEpisode,
  isTheaterMode,
  onTheaterModeToggle,
  settingsBtnRef,
  timeDisplayRef,
}) => {
  const { state, actions } = player
  const { showSettings } = state

  const timelineChildren =
    state.duration > 0 ? (
      <>
        {player.state.currentSkipInterval && (
          <div
            className={`${styles.skipSegment} ${styles[player.state.currentSkipInterval.skip_type]} `}
            style={{
              left: `${(player.state.currentSkipInterval.start_time / state.duration) * 100}% `,
              width: `${((player.state.currentSkipInterval.end_time - player.state.currentSkipInterval.start_time) / state.duration) * 100}% `,
            }}
          ></div>
        )}
        {skipIntervals.map((interval) => {
          const startPercent = (interval.start_time / state.duration) * 100
          const widthPercent = ((interval.end_time - interval.start_time) / state.duration) * 100
          return (
            <div
              key={interval.skip_id}
              className={`${styles.skipSegment} ${styles[interval.skip_type]} `}
              style={{ left: `${startPercent}% `, width: `${widthPercent}% ` }}
              title={interval.skip_type.toUpperCase()}
            />
          )
        })}
      </>
    ) : null

  const leftExtra =
    state.currentSkipInterval && !state.isAutoSkipEnabled && !state.playbackLocked ? (
      <button
        className={styles.controlBtn}
        onClick={() => {
          if (state.currentSkipInterval) {
            player.engine.seek(state.currentSkipInterval.end_time)
            actions.setCurrentSkipInterval(null)
          }
        }}
      >
        Skip {state.currentSkipInterval.skip_type === 'op' ? 'Opening' : 'Ending'}
      </button>
    ) : null

  const rightExtra = (
    <>
      {showNextEpisodeButton && (
        <button className={styles.nextEpisodeBtn} onClick={onNextEpisode} title="Play next episode">
          Next EP
        </button>
      )}

      <button
        className={`${styles.controlBtn} ${handlers.isSubtitleActive ? styles.active : ''}`}
        onClick={handlers.handleCCToggle}
        title={handlers.isSubtitleActive ? 'Disable Subtitles' : 'Enable Subtitles'}
        aria-label="Toggle Subtitles"
      >
        <Icon name="closed-captioning" size={22} />
      </button>

      <button
        ref={settingsBtnRef}
        className={`${styles.controlBtn} ${showSettings ? styles.active : ''} `}
        onClick={() => actions.setShowSettings(!showSettings)}
        aria-label="Settings"
      >
        <Icon name="cog" />
      </button>

      <button
        className={`${styles.controlBtn} ${styles.theaterBtn} ${isTheaterMode ? styles.active : ''} `}
        onClick={(e) => {
          e.stopPropagation()
          onTheaterModeToggle()
        }}
        title={isTheaterMode ? 'Exit Theater Mode' : 'Theater Mode'}
        aria-label={isTheaterMode ? 'Exit Theater Mode' : 'Theater Mode'}
      >
        <Icon name="tv" />
      </button>
    </>
  )

  return (
    <PlayerBar
      visible={visible}
      timeLabelRef={timeDisplayRef}
      timelineChildren={timelineChildren}
      leftExtra={leftExtra}
      rightExtra={rightExtra}
      onVolumeExpandedChange={actions.setShowVolumeSlider}
    />
  )
}

export default PlayerBottomBar
