import { profileStorage } from '../../lib/profileStorage'
import React from 'react'
import Icon from '../common/Icon'
import tvStyles from './TvPlayerControls.module.css'
import PlayerBar from '../player/PlayerBar'
import { pickSubtitleIndex } from '../../lib/subtitles'
import type useVideoPlayer from '../../hooks/useVideoPlayer'

interface TvBottomBarProps {
  player: ReturnType<typeof useVideoPlayer>
  visible: boolean
  settingsOpen: boolean
  onOpenSettings: () => void
  onCloseSettings: () => void
  hasSubtitles: boolean
  isSubtitleActive: boolean
  subtitles: { language: string; label: string; url: string }[]
  onSubtitleChange: (index: number) => void
  showNextEpisodeButton: boolean
  onNextEpisode?: () => void
  isTheaterMode: boolean
  onTheaterModeToggle: () => void
  timeLabelRef: React.RefObject<HTMLSpanElement | null>
}

const TvBottomBar: React.FC<TvBottomBarProps> = ({
  player,
  visible,
  settingsOpen,
  onOpenSettings,
  onCloseSettings,
  hasSubtitles,
  isSubtitleActive,
  subtitles,
  onSubtitleChange,
  showNextEpisodeButton,
  onNextEpisode,
  isTheaterMode,
  onTheaterModeToggle,
  timeLabelRef,
}) => {
  const { actions } = player
  const toggleSubtitles = () => {
    if (isSubtitleActive) {
      onSubtitleChange(-1)
      return
    }
    let lastKey: string | null = null
    try {
      lastKey = profileStorage.getItem('tvLastSubtitle')
    } catch {
      // ignore
    }
    onSubtitleChange(pickSubtitleIndex(subtitles, { lastKey, enabled: true }))
  }

  const rightExtra = (
    <>
      {showNextEpisodeButton && (
        <button
          className={tvStyles.nextEpisodeBtn}
          onClick={onNextEpisode}
          title="Play next episode"
        >
          Next EP
        </button>
      )}
      {hasSubtitles && (
        <button
          className={`${tvStyles.controlBtn} ${isSubtitleActive ? tvStyles.active : ''}`}
          onClick={toggleSubtitles}
          aria-label={isSubtitleActive ? 'Turn subtitles off' : 'Turn subtitles on'}
        >
          <Icon name="closed-captioning" />
        </button>
      )}
      <button
        className={`${tvStyles.controlBtn} ${settingsOpen ? tvStyles.active : ''}`}
        onClick={() => (settingsOpen ? onCloseSettings() : onOpenSettings())}
        aria-label="Settings"
      >
        <Icon name="cog" />
      </button>
      <button
        className={`${tvStyles.controlBtn} ${isTheaterMode ? tvStyles.active : ''}`}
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
      classes={tvStyles}
      visible={visible}
      timeLabelRef={timeLabelRef}
      rightExtra={rightExtra}
      onVolumeExpandedChange={actions.setShowVolumeSlider}
    />
  )
}

export default TvBottomBar
