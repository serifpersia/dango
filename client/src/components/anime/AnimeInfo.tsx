import { useParams, useNavigate, useLocation } from 'react-router'
import Icon from '../common/Icon'
import FadeImage from '../common/FadeImage'
import { useState, useMemo, useEffect } from 'react'
import { useAnimeInfoData } from '../../hooks/useAnimeInfoData'
import { fixThumbnailUrl, sanitizeText } from '../../lib/utils'
import { useTitlePreference } from '../../contexts/TitlePreferenceContext'
import { Modal } from '../common/Modal'
import { Button } from '../common/Button'
import { useMatureConsent } from '../../hooks/useMatureConsent'
import styles from './AnimeInfo.module.css'
import AnimeMetaDetails from './AnimeMetaDetails'
import SynopsisText from './SynopsisText'
import QueueOptionsButton from './QueueOptionsButton'

export default function AnimeInfo() {
  const { id: showId } = useParams<{ id: string }>()
  const navigate = useNavigate()
  const location = useLocation()
  const { titlePreference } = useTitlePreference()
  const [showDetails, setShowDetails] = useState(false)

  const { showMeta, loadingMeta, toggleWatchlist, inWatchlist } = useAnimeInfoData(showId)
  const { hasConsent: hasMatureConsent, grant: grantMatureConsent } = useMatureConsent()

  useEffect(() => {
    if (showId && showMeta?.id && showMeta.id !== showId) {
      navigate(`/anime/${showMeta.id}`, { replace: true, state: location.state })
    }
  }, [showId, showMeta, navigate, location.state])

  useEffect(() => {
    document.title = showMeta?.name ? `${showMeta.name} - dango` : 'Anime - dango'
  }, [showMeta?.name])

  const getDisplayTitle = () => {
    if (!showMeta?.name) return ''
    if (titlePreference === 'name') return showMeta.name
    if (titlePreference === 'nativeName') return showMeta.names?.native || showMeta.name
    if (titlePreference === 'englishName') return showMeta.names?.english || showMeta.name
    return showMeta.name
  }

  const handleStartWatching = () => {
    if (!showId) return
    const rp = (location.state as { requestedProvider?: string } | null)?.requestedProvider
    const state =
      showMeta?.isAdult !== undefined
        ? { ...(location.state as Record<string, unknown> | null), isAdult: showMeta.isAdult }
        : location.state
    navigate(
      rp ? `/watch/${showId}?requestedProvider=${encodeURIComponent(rp)}` : `/watch/${showId}`,
      { state }
    )
  }

  const handleMusicSearch = () => {
    const query = getDisplayTitle() || showMeta?.name || ''
    if (!query) return
    navigate(`/music?tab=anime&q=${encodeURIComponent(query)}`)
  }

  const bannerUrl = useMemo(() => {
    if (showMeta?.bannerImage) return fixThumbnailUrl(showMeta.bannerImage)
    if (!showMeta?.thumbnail) return ''
    return fixThumbnailUrl(showMeta.thumbnail, 1200, 450)
  }, [showMeta?.bannerImage, showMeta?.thumbnail])

  if (loadingMeta || !showMeta?.name) {
    return (
      <div className={styles.container}>
        <div className={styles.heroSkeleton}>
          <div className={styles.skeletonBanner} />
          <div className={styles.skeletonContent}>
            <div className={styles.skeletonPoster} />
            <div className={styles.skeletonInfo}>
              <div className={styles.skeletonTitle} />
              <div className={styles.skeletonMeta} />
              <div className={styles.skeletonDesc} />
              <div className={styles.skeletonActions} />
            </div>
          </div>
        </div>
      </div>
    )
  }

  const matureBlocked = showMeta.isAdult === true && !hasMatureConsent

  return (
    <div
      className={styles.container}
      style={
        matureBlocked
          ? { filter: 'blur(14px)', pointerEvents: 'none', userSelect: 'none' }
          : undefined
      }
    >
      <div className={styles.heroSection}>
        <div className={styles.bannerContainer}>
          {bannerUrl && (
            <FadeImage
              className={styles.banner}
              src={bannerUrl}
              alt=""
              aria-hidden="true"
              decoding="async"
            />
          )}
          <div className={styles.bannerOverlay} />
        </div>

        <div className={styles.heroContent}>
          <div className={styles.posterContainer}>
            <FadeImage
              src={fixThumbnailUrl(showMeta.thumbnail || '', 320, 480)}
              alt={showMeta.name}
              className={styles.poster}
              decoding="async"
            />
          </div>

          <div className={styles.infoGlass}>
            <div>
              <h1 className={styles.title}>{getDisplayTitle()}</h1>

              <div className={styles.quickMeta}>
                {showMeta.score && (
                  <div className={styles.metaItem}>
                    <Icon name="star" className={styles.iconStar} />
                    <span>{showMeta.score}</span>
                  </div>
                )}
                {showMeta.status && (
                  <div className={styles.metaItem}>
                    <Icon name="tv" className={styles.iconTv} />
                    <span>{showMeta.status}</span>
                  </div>
                )}
                {showMeta.type && (
                  <div className={styles.metaItem}>
                    <Icon name="layer-group" className={styles.iconType} />
                    <span>{showMeta.type}</span>
                  </div>
                )}
              </div>

              {Array.isArray(showMeta.genres) && showMeta.genres.length > 0 && (
                <div className={styles.genres}>
                  {showMeta.genres
                    .filter(Boolean)
                    .slice(0, 5)
                    .map((g) => {
                      const genreName = typeof g === 'string' ? g : g?.name
                      return (
                        <span key={genreName} className={styles.genre}>
                          {genreName}
                        </span>
                      )
                    })}
                </div>
              )}
            </div>

            <div className={styles.infoColumns}>
              <div className={styles.synopsisSection}>
                <h2 className={styles.sectionTitleSmall}>Synopsis</h2>
                <SynopsisText
                  text={sanitizeText(showMeta.description)}
                  emptyText="No description available."
                />
                <button
                  className={styles.detailsToggleBtn}
                  onClick={() => {
                    setShowDetails(!showDetails)
                  }}
                >
                  {showDetails ? <Icon name="chevron-up" /> : <Icon name="chevron-down" />}
                  {showDetails ? 'Hide Details' : 'Show Details'}
                </button>
              </div>

              {showDetails && (
                <div className={styles.expandedContent}>
                  <AnimeMetaDetails showMeta={showMeta} styles={styles} />
                </div>
              )}
            </div>

            <div className={styles.actions}>
              <button className={styles.watchBtn} onClick={handleStartWatching}>
                <Icon name="play" size={14} />
                Start Watching
              </button>
              <button
                className={`${styles.watchlistBtn} ${inWatchlist ? styles.active : ''}`}
                onClick={toggleWatchlist}
              >
                {inWatchlist ? <Icon name="check" size={14} /> : <Icon name="plus" size={14} />}
                {inWatchlist ? 'In Watchlist' : 'Add to Watchlist'}
              </button>
              <QueueOptionsButton
                showId={showId}
                showName={showMeta.name || showMeta.names?.romaji}
                showThumbnail={showMeta.thumbnail}
                nativeName={showMeta.names?.native}
                englishName={showMeta.names?.english}
                showType={showMeta.type}
                className={styles.watchlistBtn}
                activeClassName={styles.active}
              />
              <button
                type="button"
                className={styles.watchlistBtn}
                onClick={handleMusicSearch}
                title="Find music for this anime"
              >
                <Icon name="music" size={14} />
                Music
              </button>
            </div>
          </div>
        </div>
      </div>

      {matureBlocked && (
        <Modal isOpen title="Content Warning" onClose={() => navigate('/')}>
          <div style={{ padding: '1rem', textAlign: 'center' }}>
            <p>This title contains mature content intended for adult audiences.</p>
            <p>
              By proceeding, you confirm that you are <strong>18 years of age or older</strong> (or
              the age of majority in your jurisdiction) and wish to view this content.
            </p>
            <div
              style={{
                marginTop: '1rem',
                display: 'flex',
                gap: '10px',
                justifyContent: 'center',
              }}
            >
              <Button variant="secondary" onClick={() => navigate('/')}>
                Go Back
              </Button>
              <Button onClick={grantMatureConsent}>I'm 18+, Continue</Button>
            </div>
          </div>
        </Modal>
      )}
    </div>
  )
}
