import React, { useState } from 'react'
import { Link, NavLink } from 'react-router'
import { useSidebar } from '../../contexts/SidebarContext'
import { useMatureConsent } from '../../hooks/useMatureConsent'
import { useContentType, type ContentType } from '../../contexts/ContentTypeContext'
import styles from './Sidebar.module.css'
import Icon, { type IconName } from '../common/Icon'
import Logo from '../common/Logo'
import packageJson from '../../../package.json'

const CONTENT_OPTIONS: { value: ContentType; label: string; icon: IconName }[] = [
  { value: 'anime', label: 'Anime', icon: 'play' },
  { value: 'manga', label: 'Manga', icon: 'book' },
  { value: 'tv', label: 'TV & Movies', icon: 'tv' },
  { value: 'asmr', label: 'ASMR', icon: 'headphones' },
]

const Sidebar: React.FC = () => {
  const { isOpen, setIsOpen } = useSidebar()
  const { contentType, setContentType } = useContentType()
  const { hasConsent: hasMatureConsent } = useMatureConsent()
  const [modeOpen, setModeOpen] = useState(false)
  const activeMode = CONTENT_OPTIONS.find((o) => o.value === contentType) ?? CONTENT_OPTIONS[0]

  const handleNavLinkClick = () => {
    setIsOpen(false)
  }

  const isManga = contentType === 'manga'
  const isTv = contentType === 'tv'
  const isAsmr = contentType === 'asmr'

  const navItems = [
    { to: '/', icon: <Icon name="home" />, label: 'Home' },
    isManga
      ? { to: '/manga', icon: <Icon name="book" />, label: 'Manga' }
      : isTv
        ? { to: '/tv-search', icon: <Icon name="tv" />, label: 'TV and Movies' }
        : isAsmr
          ? { to: '/asmr', icon: <Icon name="headphones" />, label: 'ASMR' }
          : { to: '/search', icon: <Icon name="search" />, label: 'Search' },
    isManga
      ? { to: '/reading-list', icon: <Icon name="bookmark" />, label: 'Reading List' }
      : isTv
        ? { to: '/tv-watchlist', icon: <Icon name="clock" />, label: 'TV Watchlist' }
        : isAsmr
          ? { to: '/listening-list', icon: <Icon name="history" />, label: 'Listening List' }
          : { to: '/watchlist', icon: <Icon name="clock" />, label: 'Watchlist' },
    ...(contentType === 'anime'
      ? [{ to: '/insights', icon: <Icon name="chart-pie" />, label: 'Insights' }]
      : []),
    { to: '/trackers', icon: <Icon name="sync-alt" />, label: 'Trackers' },
    { to: '/music', icon: <Icon name="headphones" />, label: 'Music' },
    ...(contentType === 'anime' || isTv
      ? [{ to: '/watch-along', icon: <Icon name="play" />, label: 'Watch along' }]
      : []),
    ...(hasMatureConsent
      ? [{ to: '/mature', icon: <Icon name="pepper-hot" />, label: 'Mature' }]
      : []),
    { to: '/settings', icon: <Icon name="cog" />, label: 'Settings' },
  ]

  return (
    <>
      <aside className={`${styles.sidebar} ${isOpen ? styles.open : ''} sidebar`}>
        <div className={styles.sidebarHeader}>
          <Link to="/" className={styles.logo} onClick={handleNavLinkClick}>
            <Logo />
          </Link>
        </div>

        <button
          className={styles.closeBtn}
          onClick={() => setIsOpen(false)}
          aria-label="Close menu"
        >
          <Icon name="chevron-left" size={18} />
        </button>

        <div className={styles.modeSection}>
          <div className={styles.modeTitle}>Browse</div>
          <button
            type="button"
            className={`${styles.modeTrigger} ${modeOpen ? styles.modeTriggerOpen : ''}`}
            onClick={() => setModeOpen((v) => !v)}
            aria-haspopup="listbox"
            aria-expanded={modeOpen}
          >
            <span className={styles.modeTriggerLabel}>{activeMode.label}</span>
            <Icon name="chevron-down" size={12} className={styles.modeTriggerChevron} />
          </button>
          {modeOpen && (
            <div className={styles.modeMenu} role="listbox" aria-label="Content type">
              {CONTENT_OPTIONS.map((opt) => (
                <button
                  key={opt.value}
                  type="button"
                  role="option"
                  aria-selected={opt.value === contentType}
                  className={`${styles.modeItem} ${contentType === opt.value ? styles.modeItemActive : ''}`}
                  onClick={() => {
                    setContentType(opt.value)
                    setModeOpen(false)
                  }}
                >
                  <span className={styles.modeItemLabel}>{opt.label}</span>
                  {contentType === opt.value && (
                    <Icon name="check" size={13} className={styles.modeItemCheck} />
                  )}
                </button>
              ))}
            </div>
          )}
        </div>

        <nav className={styles.navSection}>
          {navItems.map((item) => (
            <NavLink
              key={item.to}
              to={item.to}
              className={({ isActive }) => `${styles.navLink} ${isActive ? styles.active : ''}`}
              onClick={handleNavLinkClick}
              end={item.to === '/'}
            >
              {item.icon}
              <span>{item.label}</span>
            </NavLink>
          ))}
        </nav>

        <div className={styles.versionInfo}>v{packageJson.version}</div>
      </aside>
      {isOpen && (
        <div
          className={styles.overlay}
          onClick={() => setIsOpen(false)}
          aria-label="Close sidebar"
        />
      )}
    </>
  )
}

export default Sidebar
