import { profileStorage } from '../../lib/profileStorage'
import React, { useMemo, useState } from 'react'
import styles from './PlayerSettings.module.css'
import type { VideoSource, VideoLink, SubtitleTrack } from '../../types/player'
import type { PlayerTrack } from '../../lib/player/types'
import type { Anime4KProfile } from '../../hooks/useAnime4K'
import { type SubtitleStyleKey, type SubtitleStyleSettings } from '../../lib/subtitleStyle'
import SettingsShell from './SettingsShell'
import SubtitleStyleMenu from './SubtitleStyleMenu'
import SubtitleFontMenu from './SubtitleFontMenu'
import AvSyncMenu from './AvSyncMenu'
import AmbientLightMenu from './AmbientLightMenu'
import OptionListMenu from './OptionListMenu'
import { SettingsNavItem, SettingsToggleItem } from './SettingsMenu'
import type { FallbackChoice } from '../../lib/fallbackChoice'
import type { AmbientLightSettings } from '../../hooks/useAmbientLight'
import { useLowEndMode } from '../../contexts/LowEndModeContext'

interface PlayerSettingsProps {
  isOpen: boolean
  onClose: () => void
  videoSources: VideoSource[]
  currentSource: VideoSource | null
  currentLink: VideoLink | null
  onSourceChange: (source: VideoSource, link: VideoLink) => void
  subtitles: SubtitleTrack[]
  activeSubtitleTrack: string | null
  onSubtitleChange: (trackLabel: string | null) => void
  audioTracks: PlayerTrack[]
  activeAudioTrack: number
  onAudioTrackChange: (id: number) => void
  subtitleSettings: SubtitleStyleSettings
  onSubtitleSettingsChange: (key: SubtitleStyleKey, value: number | string | boolean) => void
  useNativeControls: boolean
  onNativeControlsToggle: (value: boolean) => void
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
  isAutoSkipEnabled: boolean
  onAutoSkipChange: (value: boolean) => void
  isAutoplayEnabled: boolean
  onAutoplayChange: (value: boolean) => void
  speedBoostRate: number
  onSpeedBoostRateChange: (rate: number) => void
  fallbackChoice: FallbackChoice
  onFallbackChoiceChange: (value: FallbackChoice) => void
  isTheaterMode?: boolean
  ambientSettings?: AmbientLightSettings
  onAmbientChange?: (patch: Partial<AmbientLightSettings>) => void
}

type SettingsView =
  | 'main'
  | 'quality'
  | 'audio'
  | 'subtitles'
  | 'subtitle-style'
  | 'subtitle-font'
  | 'upscaler'
  | 'av-sync'
  | 'playback'
  | 'ambient'

const PlayerSettings = (props: PlayerSettingsProps, ref: React.ForwardedRef<HTMLDivElement>) => {
  const {
    isOpen,
    onClose: _onClose,
    videoSources: _videoSources,
    currentSource,
    currentLink,
    onSourceChange,
    subtitles,
    activeSubtitleTrack,
    onSubtitleChange,
    audioTracks,
    activeAudioTrack,
    onAudioTrackChange,
    subtitleSettings,
    onSubtitleSettingsChange,
    useNativeControls,
    onNativeControlsToggle,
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
    isAutoSkipEnabled,
    onAutoSkipChange,
    isAutoplayEnabled,
    onAutoplayChange,
    speedBoostRate,
    onSpeedBoostRateChange,
    fallbackChoice,
    onFallbackChoiceChange,
    isTheaterMode,
    ambientSettings,
    onAmbientChange,
  } = props
  const { lowEndMode } = useLowEndMode()
  const [view, setView] = useState<SettingsView>('main')

  React.useEffect(() => {
    if (!isOpen) {
      const timer = setTimeout(() => setView('main'), 300)
      return () => clearTimeout(timer)
    }
  }, [isOpen])

  const menuClasses = {
    item: styles.menuItem,
    active: styles.selected,
    value: styles.currentValue,
  }

  const renderMain = () => (
    <div className={styles.menuContent}>
      <SettingsNavItem
        classes={menuClasses}
        label="Quality"
        value={currentLink?.resolutionStr || 'Auto'}
        onClick={() => setView('quality')}
      />
      <SettingsNavItem
        classes={menuClasses}
        label="Subtitles"
        value={activeSubtitleTrack || 'Off'}
        onClick={() => setView('subtitles')}
      />
      {audioTracks.length > 0 && (
        <SettingsNavItem
          classes={menuClasses}
          label="Audio"
          value={
            audioTracks.find((track) => track.id === activeAudioTrack)?.label ??
            (audioTracks.length === 1 ? audioTracks[0].label : 'Auto')
          }
          onClick={() => setView('audio')}
        />
      )}
      <SettingsNavItem
        classes={menuClasses}
        label="Subtitle Style"
        onClick={() => setView('subtitle-style')}
      />
      {lowEndMode && (
        <SettingsToggleItem
          classes={menuClasses}
          label="Native Controls"
          checked={useNativeControls}
          onToggle={() => {
            const newValue = !useNativeControls
            onNativeControlsToggle(newValue)
            profileStorage.setItem('playerUseNativeControls', newValue.toString())
          }}
        />
      )}
      {anime4kSupported && (
        <SettingsToggleItem
          classes={menuClasses}
          label="Anime4K Upscaler"
          checked={anime4kEnabled}
          onToggle={() => onAnime4kToggle(!anime4kEnabled)}
        />
      )}
      {anime4kSupported && anime4kEnabled && (
        <SettingsNavItem
          classes={menuClasses}
          label="Upscaler Settings"
          onClick={() => setView('upscaler')}
        />
      )}
      <SettingsNavItem
        classes={menuClasses}
        label="A/V Sync"
        value={videoDelayEnabled ? `${videoDelayMs}ms` : 'Off'}
        onClick={() => setView('av-sync')}
      />
      <SettingsNavItem
        classes={menuClasses}
        label="Playback"
        value={
          [isAutoSkipEnabled ? 'Auto-skip On' : null, isAutoplayEnabled ? 'Autoplay On' : null]
            .filter(Boolean)
            .join(' • ') || 'Off'
        }
        onClick={() => setView('playback')}
      />
      {isTheaterMode && ambientSettings && onAmbientChange && (
        <SettingsNavItem
          classes={menuClasses}
          label="Ambient Light"
          value={ambientSettings.enabled ? 'On' : 'Off'}
          onClick={() => setView('ambient')}
        />
      )}
    </div>
  )

  const renderQuality = () => {
    const links = [...(currentSource?.links ?? [])].sort(
      (a, b) => (parseInt(b.resolutionStr) || 0) - (parseInt(a.resolutionStr) || 0)
    )
    return (
      <div className={styles.menuContent}>
        <OptionListMenu
          classes={{ item: styles.menuItem, active: styles.selected }}
          options={links.map((link) => ({
            key: link.link,
            label: link.resolutionStr,
            selected: currentLink?.link === link.link,
          }))}
          onSelect={(key) => {
            const link = links.find((l) => l.link === key)
            if (link) onSourceChange(currentSource!, link)
          }}
        />
      </div>
    )
  }

  const renderSubtitles = () => (
    <div className={styles.menuContent}>
      <OptionListMenu
        classes={{ item: styles.menuItem, active: styles.selected }}
        options={[
          { key: 'off', label: 'Off', selected: activeSubtitleTrack === 'off' },
          ...subtitles.map((sub) => ({
            key: sub.label || sub.lang,
            label: sub.label,
            selected: activeSubtitleTrack === (sub.label || sub.lang),
          })),
        ]}
        onSelect={(key) => onSubtitleChange(key)}
      />
    </div>
  )

  const renderAudio = () => (
    <div className={styles.menuContent}>
      <OptionListMenu
        classes={{ item: styles.menuItem, active: styles.selected }}
        options={audioTracks.map((track) => ({
          key: String(track.id),
          label: track.label,
          selected: track.id === activeAudioTrack,
        }))}
        onSelect={(key) => onAudioTrackChange(Number(key))}
      />
    </div>
  )

  const renderSubtitleStyle = () => (
    <div className={styles.menuContent}>
      <SubtitleStyleMenu
        classes={{ item: styles.menuItem, active: styles.selected }}
        values={subtitleSettings}
        onChange={onSubtitleSettingsChange}
        onFontMenu={() => setView('subtitle-font')}
      />
    </div>
  )

  const renderSubtitleFont = () => (
    <div className={styles.menuContent}>
      <SubtitleFontMenu
        classes={{ item: styles.menuItem, active: styles.selected }}
        value={subtitleSettings.font}
        onChange={(font) => onSubtitleSettingsChange('font', font)}
      />
    </div>
  )

  const isChromiumBased = useMemo(() => {
    try {
      const nav = navigator as Navigator & { userAgentData?: { brands?: { brand: string }[] } }
      const brands = nav.userAgentData?.brands?.map((b) => b.brand.toLowerCase()) ?? []
      if (brands.length > 0) {
        return brands.some(
          (b) =>
            b.includes('chromium') ||
            b.includes('chrome') ||
            b.includes('edge') ||
            b.includes('opera') ||
            b.includes('brave') ||
            b.includes('vivaldi')
        )
      }
      const ua = navigator.userAgent.toLowerCase()
      return ua.includes('chrome') || ua.includes('chromium') || ua.includes('edg')
    } catch {
      return true
    }
  }, [])

  const renderUpscaler = () => (
    <div className={styles.menuContent}>
      {anime4kInitializing && (
        <div className={styles.menuNote} role="status">
          Preparing GPU, this can take a few seconds…
        </div>
      )}
      {anime4kError && (
        <div className={styles.menuError} role="alert">
          Upscaler failed: {anime4kError}
        </div>
      )}
      {!isChromiumBased && (
        <div className={styles.menuNote}>Upscaling performs best in Chrome-based browsers.</div>
      )}
      {(
        [
          { id: 'low', desc: 'Lightest, best for weaker GPUs' },
          { id: 'balanced', desc: 'Source + display aware' },
          { id: 'high', desc: 'Aggressive, needs strong GPU' },
          { id: 'denoise', desc: 'Denoise + upscale noisy, compressed sources' },
        ] as { id: Anime4KProfile; desc: string }[]
      ).map((profile) => (
        <SettingsToggleItem
          key={profile.id}
          classes={menuClasses}
          label={
            <div>
              <div>{profile.id.charAt(0).toUpperCase() + profile.id.slice(1)}</div>
              <div style={{ fontSize: '0.75rem', color: 'var(--text-tertiary)' }}>
                {profile.desc}
              </div>
            </div>
          }
          checked={anime4kProfile === profile.id}
          onToggle={() => onAnime4kProfileChange(profile.id)}
        />
      ))}
    </div>
  )

  const renderPlayback = () => (
    <div className={styles.menuContent}>
      <div className={styles.menuNote}>Speed boost multiplier (hold Space or press and hold)</div>
      <OptionListMenu
        classes={{ item: styles.menuItem, active: styles.selected }}
        options={[2, 4, 8].map((rate) => ({
          key: String(rate),
          label: `${rate}x`,
          selected: speedBoostRate === rate,
        }))}
        onSelect={(key) => onSpeedBoostRateChange(Number(key))}
      />
      <SettingsToggleItem
        classes={menuClasses}
        label="Auto-skip openings and endings"
        checked={isAutoSkipEnabled}
        value={isAutoSkipEnabled ? 'On' : 'Off'}
        onToggle={() => onAutoSkipChange(!isAutoSkipEnabled)}
      />
      <div className={styles.menuNote}>
        Automatically jump past opening, ending and recap segments when detected.
      </div>
      <SettingsToggleItem
        classes={menuClasses}
        label="Autoplay next episode"
        checked={isAutoplayEnabled}
        value={isAutoplayEnabled ? 'On' : 'Off'}
        onToggle={() => onAutoplayChange(!isAutoplayEnabled)}
      />
      <div className={styles.menuNote}>
        Automatically start the next episode when this one ends.
      </div>
      <SettingsNavItem
        classes={menuClasses}
        label="Failed direct stream"
        value={
          fallbackChoice === 'iframe'
            ? 'Use iframe'
            : fallbackChoice === 'retry'
              ? 'Try provider'
              : 'Ask me'
        }
        onClick={() =>
          onFallbackChoiceChange(
            fallbackChoice === 'ask' ? 'iframe' : fallbackChoice === 'iframe' ? 'retry' : 'ask'
          )
        }
      />
      <div className={styles.menuNote}>
        When a direct stream fails: ask each time, go straight to the embedded player (may show
        ads), or automatically try another provider.
      </div>
    </div>
  )

  const renderAvSync = () => (
    <div className={styles.menuContent}>
      <AvSyncMenu
        classes={{ item: styles.menuItem, active: styles.selected, note: styles.menuNote }}
        enabled={videoDelayEnabled}
        delayMs={videoDelayMs}
        onToggle={onVideoDelayToggle}
        onDelayChange={onVideoDelayChange}
        onCalibrate={onCalibrateAvSync}
      />
    </div>
  )

  const renderAmbient = () =>
    ambientSettings && onAmbientChange ? (
      <div className={styles.menuContent}>
        <AmbientLightMenu
          classes={{ item: styles.menuItem, active: styles.selected, note: styles.menuNote }}
          values={ambientSettings}
          onChange={onAmbientChange}
        />
      </div>
    ) : null

  if (!isOpen) return null

  return (
    <SettingsShell
      classes={{
        panel: styles.settingsPanel,
        header: styles.header,
        backBtn: styles.backBtn,
        title: '',
        content: styles.contentWrapper,
      }}
      title={
        view === 'main'
          ? 'Settings'
          : view === 'subtitle-font'
            ? 'Subtitle Font'
            : view === 'ambient'
              ? 'Ambient Light'
              : view.charAt(0).toUpperCase() + view.slice(1).replace('-', ' ')
      }
      titleTag="h3"
      showBack={view !== 'main'}
      onBack={() => setView(view === 'subtitle-font' ? 'subtitle-style' : 'main')}
      panelRef={ref}
      onPanelClick={(e) => e.stopPropagation()}
    >
      {view === 'main' && renderMain()}
      {view === 'quality' && renderQuality()}
      {view === 'subtitles' && renderSubtitles()}
      {view === 'audio' && renderAudio()}
      {view === 'subtitle-style' && renderSubtitleStyle()}
      {view === 'subtitle-font' && renderSubtitleFont()}
      {view === 'upscaler' && renderUpscaler()}
      {view === 'av-sync' && renderAvSync()}
      {view === 'playback' && renderPlayback()}
      {view === 'ambient' && renderAmbient()}
    </SettingsShell>
  )
}

export default React.forwardRef(PlayerSettings)
