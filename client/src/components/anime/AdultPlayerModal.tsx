import { createPortal } from 'preact/compat'
import { useEffect, useMemo, useRef, useState } from 'react'
import { useQuery } from '@tanstack/react-query'
import { useTRPC } from '../../lib/trpc'
import { usePlayerCore, usePlayerState } from '../../lib/player/usePlayerCore'
import PlayerSurface from '../player/PlayerSurface'
import CenterControls from '../player/CenterControls'
import { PlayerVideo } from '../player/PlayerMedia'
import PlayerBar from '../player/PlayerBar'
import SettingsShell from '../player/SettingsShell'
import OptionListMenu from '../player/OptionListMenu'
import Icon from '../common/Icon'
import modalStyles from './AdultPlayerModal.module.css'
import styles from '../player/PlayerControls.module.css'

type Props = {
  item: { id: string; name: string; provider: string } | null
  onClose: () => void
}

export default function AdultPlayerModal({ item, onClose }: Props) {
  const trpc = useTRPC()
  const { engine } = usePlayerCore()
  const { showControls, isScrubbing, isPlaying } = usePlayerState(engine)
  const [quality, setQuality] = useState(0)
  const [showSettings, setShowSettings] = useState(false)
  const timeLabelRef = useRef<HTMLSpanElement>(null)
  const controlsVisible = showControls || isScrubbing || showSettings || !isPlaying

  const {
    data: streams,
    isLoading,
    error,
  } = useQuery({
    ...trpc.data.matureStream.queryOptions({
      provider: item?.provider || '',
      nativeId: item?.id || '',
      episode: '1',
    }),
    enabled: !!item,
  })

  const links = useMemo(
    () =>
      (streams ?? []).flatMap(
        (s: { links?: { resolutionStr: string; link: string; hls: boolean }[] }) => s.links || []
      ),
    [streams]
  )

  useEffect(() => {
    setQuality(0)
    setShowSettings(false)
  }, [item?.id, item?.provider, links.length])

  const selected = links[quality] || links[0]
  const source = selected?.link ? { url: selected.link, hls: !!selected.hls } : undefined

  useEffect(() => {
    if (!item) return
    const onKey = (e: KeyboardEvent) => {
      if (e.key === 'Escape') onClose()
    }
    window.addEventListener('keydown', onKey)
    return () => window.removeEventListener('keydown', onKey)
  }, [item, onClose])

  useEffect(() => {
    if (!item) return
    const prevBody = document.body.style.overflow
    const prevHtml = document.documentElement.style.overflow
    document.body.style.overflow = 'hidden'
    document.documentElement.style.overflow = 'hidden'
    return () => {
      document.body.style.overflow = prevBody
      document.documentElement.style.overflow = prevHtml
    }
  }, [item])

  if (!item) return null

  const bottomBar = (
    <PlayerBar
      visible={controlsVisible}
      timeLabelRef={timeLabelRef}
      rightExtra={
        <button
          className={`${styles.controlBtn} ${showSettings ? styles.active : ''}`}
          onClick={() => setShowSettings((v) => !v)}
          aria-label="Settings"
        >
          <Icon name="cog" />
        </button>
      }
    />
  )

  const settingsPanel = showSettings ? (
    <div
      data-player-ui="true"
      data-speed-boost-ignore="true"
      onClick={(e) => e.stopPropagation()}
      style={{ position: 'absolute', right: 12, bottom: 64, zIndex: 60 }}
    >
      <SettingsShell
        classes={{
          panel: modalStyles.settingsPanel,
          header: modalStyles.settingsHeader,
          backBtn: modalStyles.settingsBack,
          title: modalStyles.settingsTitle,
          content: modalStyles.settingsContent,
        }}
        title="Quality"
        showBack={false}
        onBack={() => setShowSettings(false)}
      >
        {links.length === 0 ? (
          <div className={modalStyles.settingsEmpty}>No qualities</div>
        ) : (
          <OptionListMenu
            classes={{ item: modalStyles.qualityOption, active: modalStyles.qualityActive }}
            options={links.map((l, i) => ({
              key: String(i),
              label: l.resolutionStr,
              selected: i === quality,
            }))}
            onSelect={(key) => {
              setQuality(Number(key))
              setShowSettings(false)
            }}
          />
        )}
      </SettingsShell>
    </div>
  ) : null

  return createPortal(
    <div className={modalStyles.backdrop} onClick={onClose} role="presentation">
      <div className={modalStyles.modal} onClick={(e) => e.stopPropagation()}>
        <div className={modalStyles.header}>
          <div className={modalStyles.title} title={item.name}>
            {item.name}
          </div>
          <div className={modalStyles.actions}>
            <button
              type="button"
              className={modalStyles.close}
              onClick={onClose}
              aria-label="Close"
            >
              ×
            </button>
          </div>
        </div>
        <div className={modalStyles.playerWrap}>
          {isLoading && <div className={modalStyles.status}>Loading stream...</div>}
          {!isLoading && (error || links.length === 0) && (
            <div className={modalStyles.status}>
              {error ? 'Failed to load stream' : 'No stream available'}
            </div>
          )}
          <PlayerSurface
            engine={engine}
            centerControls={!isLoading && source ? <CenterControls /> : null}
            bottomBar={!isLoading && source ? bottomBar : null}
            settingsPanel={settingsPanel}
            isInteracting={showSettings}
            onStageClick={() => setShowSettings(false)}
            className={modalStyles.surface}
          >
            {source ? (
              <PlayerVideo source={source} className={modalStyles.video} playsInline />
            ) : (
              <video className={modalStyles.video} disablePictureInPicture />
            )}
          </PlayerSurface>
        </div>
      </div>
    </div>,
    document.body
  )
}
