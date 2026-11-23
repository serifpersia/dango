import React from 'react'
import styles from './TvPlayerControls.module.css'
import SettingsShell from '../player/SettingsShell'
import SubtitleStyleMenu, { type SubtitleStyleKey } from '../player/SubtitleStyleMenu'
import SubtitleFontMenu from '../player/SubtitleFontMenu'
import SubtitleDelayMenu from '../player/SubtitleDelayMenu'
import AvSyncMenu from '../player/AvSyncMenu'
import AmbientLightMenu from '../player/AmbientLightMenu'
import OptionListMenu from '../player/OptionListMenu'
import { SettingsNavItem } from '../player/SettingsMenu'
import { formatSubtitleDelay } from '../../lib/subtitleStyle'
import type { AmbientLightSettings } from '../../hooks/useAmbientLight'
import type useVideoPlayer from '../../hooks/useVideoPlayer'

export type TvSettingsView =
  | 'main'
  | 'resolution'
  | 'subtitles'
  | 'subtitle-style'
  | 'subtitle-font'
  | 'subtitle-timing'
  | 'audio'
  | 'speed-boost'
  | 'av-sync'
  | 'ambient'
  | 'opensub-langs'
  | 'opensub-files'
  | null

interface TvSettingsProps {
  view: Exclude<TvSettingsView, null>
  onSelectView: (view: TvSettingsView) => void
  onClose: () => void
  player: ReturnType<typeof useVideoPlayer>
  onSubtitleStyleChange: (key: SubtitleStyleKey, value: number | string | boolean) => void
  streams: { quality: string; type: string }[]
  resolutionIdx: number
  onResolutionChange: (idx: number) => void
  hasSubtitles: boolean
  subtitles: { language: string; label: string; url: string }[]
  selectedSubtitle: number
  isSubtitleActive: boolean
  onSubtitleChange: (index: number) => void
  audioTracks: { language: string; label: string }[]
  selectedAudioTrack: number
  onAudioTrackChange: (index: number) => void
  videoDelayEnabled: boolean
  onVideoDelayToggle?: (value: boolean) => void
  videoDelayMs: number
  onVideoDelayChange?: (ms: number) => void
  onCalibrate: () => void
  subtitleDelayMs: number
  onSubtitleDelayChange?: (ms: number) => void
  ambientSettings?: AmbientLightSettings
  onAmbientChange?: (patch: Partial<AmbientLightSettings>) => void
  onOpenSubtitles?: () => void
  openSubLanguages?: { id: string; language?: string; label?: string; count?: number }[]
  openSubFiles?: { id: string; language?: string; label: string; url: string }[]
  openSubLoading?: boolean
  openSubError?: string | null
  onOpenSubLangSelect?: (langId: string) => void
  onOpenSubFileSelect?: (file: { id: string; language: string; label: string; url: string }) => void
}

const TvSettings: React.FC<TvSettingsProps> = ({
  view,
  onSelectView,
  onClose,
  player,
  onSubtitleStyleChange,
  streams,
  resolutionIdx,
  onResolutionChange,
  hasSubtitles,
  subtitles,
  selectedSubtitle,
  isSubtitleActive,
  onSubtitleChange,
  audioTracks,
  selectedAudioTrack,
  onAudioTrackChange,
  videoDelayEnabled,
  onVideoDelayToggle,
  videoDelayMs,
  onVideoDelayChange,
  onCalibrate,
  subtitleDelayMs,
  onSubtitleDelayChange,
  ambientSettings,
  onAmbientChange,
  onOpenSubtitles,
  openSubLanguages,
  openSubFiles,
  openSubLoading,
  openSubError,
  onOpenSubLangSelect,
  onOpenSubFileSelect,
}) => {
  const { state } = player

  const menuClasses = {
    item: styles.menuItem,
    active: styles.active,
    value: styles.currentValue,
  }

  const renderMainSettings = () => (
    <>
      {streams.length > 1 && (
        <SettingsNavItem
          classes={menuClasses}
          label="Resolution"
          value={streams[resolutionIdx]?.quality || 'Auto'}
          onClick={() => onSelectView('resolution')}
        />
      )}
      {(hasSubtitles || onOpenSubtitles) && (
        <SettingsNavItem
          classes={menuClasses}
          label="Subtitles"
          value={
            isSubtitleActive
              ? subtitles[selectedSubtitle]?.label || subtitles[selectedSubtitle]?.language
              : 'Off'
          }
          onClick={() => onSelectView('subtitles')}
        />
      )}
      {hasSubtitles && (
        <SettingsNavItem
          classes={menuClasses}
          label="Subtitle Style"
          value={`${state.subtitleFontSize.toFixed(1)}x · ${state.subtitlePosition}`}
          onClick={() => onSelectView('subtitle-style')}
        />
      )}
      {hasSubtitles && (
        <SettingsNavItem
          classes={menuClasses}
          label="Subtitle Timing"
          value={formatSubtitleDelay(subtitleDelayMs)}
          onClick={() => onSelectView('subtitle-timing')}
        />
      )}
      {audioTracks.length > 0 && (
        <SettingsNavItem
          classes={menuClasses}
          label="Audio Track"
          value={
            audioTracks[selectedAudioTrack]?.label || audioTracks[selectedAudioTrack]?.language
          }
          onClick={() => onSelectView('audio')}
        />
      )}
      <SettingsNavItem
        classes={menuClasses}
        label="Speed Boost"
        value={`${state.speedBoostRate}x`}
        onClick={() => onSelectView('speed-boost')}
      />
      <SettingsNavItem
        classes={menuClasses}
        label="A/V Sync"
        value={videoDelayEnabled ? `${videoDelayMs}ms` : 'Off'}
        onClick={() => onSelectView('av-sync')}
      />
      {ambientSettings && onAmbientChange && (
        <SettingsNavItem
          classes={menuClasses}
          label="Ambient Light"
          value={ambientSettings.enabled ? 'On' : 'Off'}
          onClick={() => onSelectView('ambient')}
        />
      )}
    </>
  )

  const renderResolutionSettings = () => (
    <OptionListMenu
      classes={{ item: styles.menuItem, active: styles.active }}
      options={streams.map((s, i) => ({
        key: String(i),
        label: s.quality,
        selected: i === resolutionIdx,
      }))}
      onSelect={(key) => onResolutionChange(Number(key))}
    />
  )

  const renderSubtitleSettings = () => (
    <OptionListMenu
      classes={{ item: styles.menuItem, active: styles.active }}
      options={[
        { key: 'off', label: 'Off', selected: !isSubtitleActive },
        ...(onOpenSubtitles
          ? [{ key: '__open__', label: 'Open Subtitles...', selected: false }]
          : []),
        ...subtitles.map((track, i) => ({
          key: String(i),
          label: track.label || track.language,
          selected: i === selectedSubtitle,
        })),
      ]}
      onSelect={(key) => {
        if (key === 'off') onSubtitleChange(-1)
        else if (key === '__open__') onOpenSubtitles?.()
        else onSubtitleChange(Number(key))
      }}
    />
  )

  const renderOpenSubLangs = () => (
    <>
      {openSubLoading && <div className={styles.menuNote}>Loading languages...</div>}
      {!openSubLoading && openSubError && <div className={styles.menuNote}>{openSubError}</div>}
      {!openSubLoading && !openSubError && (openSubLanguages?.length ?? 0) === 0 && (
        <div className={styles.menuNote}>No languages found</div>
      )}
      {!openSubLoading && (openSubLanguages?.length ?? 0) > 0 && (
        <OptionListMenu
          classes={{ item: styles.menuItem, active: styles.active }}
          options={(openSubLanguages || []).map((l, i) => ({
            key: String(l.id || l.language || i),
            label: `${l.label || l.language || l.id}${l.count ? ` (${l.count})` : ''}`,
            selected: false,
          }))}
          onSelect={(key) => onOpenSubLangSelect?.(key)}
        />
      )}
    </>
  )

  const renderOpenSubFiles = () => (
    <>
      {openSubLoading && <div className={styles.menuNote}>Loading files...</div>}
      {!openSubLoading && openSubError && <div className={styles.menuNote}>{openSubError}</div>}
      {!openSubLoading && !openSubError && (openSubFiles?.length ?? 0) === 0 && (
        <div className={styles.menuNote}>No files found</div>
      )}
      {!openSubLoading && (openSubFiles?.length ?? 0) > 0 && (
        <OptionListMenu
          classes={{ item: styles.menuItem, active: styles.active }}
          options={(openSubFiles || []).map((f) => ({
            key: f.id,
            label: f.label,
            selected: false,
          }))}
          onSelect={(key) => {
            const f = (openSubFiles || []).find((x) => String(x.id) === key)
            if (f) onOpenSubFileSelect?.({ ...f, language: f.language || 'en' })
          }}
        />
      )}
    </>
  )

  const renderSubtitleStyleSettings = () => (
    <SubtitleStyleMenu
      classes={{ item: styles.menuItem, active: styles.active }}
      values={{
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
      onChange={onSubtitleStyleChange}
      onFontMenu={() => onSelectView('subtitle-font')}
    />
  )

  const renderSubtitleFontSettings = () => (
    <SubtitleFontMenu
      classes={{ item: styles.menuItem, active: styles.active }}
      value={state.subtitleFont}
      onChange={(font) => onSubtitleStyleChange('font', font)}
    />
  )

  const renderSubtitleTimingSettings = () => (
    <SubtitleDelayMenu
      classes={{ item: styles.menuItem, active: styles.active, note: styles.menuNote }}
      delayMs={subtitleDelayMs}
      onDelayChange={(ms) => onSubtitleDelayChange?.(ms)}
    />
  )

  const renderAudioSettings = () => (
    <OptionListMenu
      classes={{ item: styles.menuItem, active: styles.active }}
      options={audioTracks.map((track, i) => ({
        key: String(i),
        label: track.label || track.language,
        selected: i === selectedAudioTrack,
      }))}
      onSelect={(key) => onAudioTrackChange(Number(key))}
    />
  )

  const renderSpeedBoostSettings = () => (
    <>
      <div className={styles.menuNote}>Speed boost multiplier (press and hold to boost)</div>
      <OptionListMenu
        classes={{ item: styles.menuItem, active: styles.active }}
        options={[2, 4, 8].map((rate) => ({
          key: String(rate),
          label: `${rate}x`,
          selected: state.speedBoostRate === rate,
        }))}
        onSelect={(key) => player.engine.setSpeedBoostRate(Number(key))}
      />
    </>
  )

  const renderAvSyncSettings = () => (
    <AvSyncMenu
      classes={{ item: styles.menuItem, active: styles.active, note: styles.menuNote }}
      enabled={videoDelayEnabled}
      delayMs={videoDelayMs}
      onToggle={(v) => onVideoDelayToggle?.(v)}
      onDelayChange={(ms) => onVideoDelayChange?.(ms)}
      onCalibrate={onCalibrate}
    />
  )

  const renderAmbientSettings = () =>
    ambientSettings && onAmbientChange ? (
      <AmbientLightMenu
        classes={{ item: styles.menuItem, active: styles.active, note: styles.menuNote }}
        values={ambientSettings}
        onChange={onAmbientChange}
      />
    ) : null

  return (
    <div data-speed-boost-ignore="true" onClick={(e) => e.stopPropagation()}>
      <SettingsShell
        classes={{
          panel: styles.settingsPanel,
          header: styles.settingsHeader,
          backBtn: styles.settingsBackBtn,
          title: styles.settingsTitle,
          content: styles.settingsContent,
        }}
        title={
          view === 'main'
            ? 'Settings'
            : view === 'subtitle-font'
              ? 'Subtitle Font'
              : view === 'subtitle-style'
                ? 'Subtitle Style'
                : view === 'subtitle-timing'
                  ? 'Subtitle Timing'
                  : view === 'audio'
                    ? 'Audio Track'
                    : view === 'resolution'
                      ? 'Resolution'
                      : view === 'av-sync'
                        ? 'A/V Sync'
                        : view === 'speed-boost'
                          ? 'Speed Boost'
                          : view === 'ambient'
                            ? 'Ambient Light'
                            : view === 'opensub-langs'
                              ? 'Open Subtitles'
                              : view === 'opensub-files'
                                ? 'Select File'
                                : view.charAt(0).toUpperCase() + view.slice(1)
        }
        onBack={() => {
          if (view === 'main') return onClose()
          if (view === 'subtitle-font') return onSelectView('subtitle-style')
          if (view === 'opensub-files') return onSelectView('opensub-langs')
          onSelectView('main')
        }}
      >
        {view === 'main' && renderMainSettings()}
        {view === 'resolution' && renderResolutionSettings()}
        {view === 'subtitles' && renderSubtitleSettings()}
        {view === 'subtitle-style' && renderSubtitleStyleSettings()}
        {view === 'subtitle-font' && renderSubtitleFontSettings()}
        {view === 'subtitle-timing' && renderSubtitleTimingSettings()}
        {view === 'audio' && renderAudioSettings()}
        {view === 'speed-boost' && renderSpeedBoostSettings()}
        {view === 'av-sync' && renderAvSyncSettings()}
        {view === 'ambient' && renderAmbientSettings()}
        {view === 'opensub-langs' && renderOpenSubLangs()}
        {view === 'opensub-files' && renderOpenSubFiles()}
      </SettingsShell>
    </div>
  )
}

export default TvSettings
