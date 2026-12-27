import React, { useEffect, useRef, useState } from 'react'
import { useNavigate } from 'react-router'
import Icon from '../common/Icon'
import Modal from '../common/Modal'
import NotificationItem, {
  InfoNotificationItem,
  TvInfoNotificationItem,
  TvNotificationItem,
} from './NotificationItem'
import NotificationSkeleton from './NotificationSkeleton'
import {
  useNotifications,
  useDiscoveryStatus,
  useClearAllNotifications,
  useClearAllInfoNotifications,
  useInfoNotifications,
  useSystemNotifications,
  useDismissRecap,
} from '../../hooks/useAnimeData'
import {
  useClearAllTvInfoNotifications,
  useClearAllTvNotifications,
  useTvInfoNotifications,
  useTvNotifications,
} from '../../hooks/useTv'
import { useContentType } from '../../contexts/ContentTypeContext'
import { useQueryClient } from '@tanstack/react-query'
import styles from './Notification.module.css'
import { qk } from '../../lib/queryKeys'
import { truncate } from '../../lib/utils'

interface NotificationDropdownProps {
  onClose: () => void
}

const NotificationDropdown: React.FC<NotificationDropdownProps> = ({ onClose }) => {
  const { contentType } = useContentType()
  const isTv = contentType === 'tv'
  const { data: animeNotifications = [], isLoading: animeLoading } = useNotifications(!isTv)
  const { data: tvNotifications = [], isLoading: tvLoading } = useTvNotifications(isTv)
  const { data: animeInfo = [], isLoading: animeInfoLoading } = useInfoNotifications(!isTv)
  const { data: tvInfo = [], isLoading: tvInfoLoading } = useTvInfoNotifications(isTv)
  const notifications = isTv ? tvNotifications : animeNotifications
  const infoNotifications = isTv ? tvInfo : animeInfo
  const isLoading = isTv ? tvLoading : animeLoading
  const infoLoading = isTv ? tvInfoLoading : animeInfoLoading
  const { data: systemNotifications = [] } = useSystemNotifications()
  const { data: status } = useDiscoveryStatus()
  const clearAllMutation = useClearAllNotifications()
  const clearInfoMutation = useClearAllInfoNotifications()
  const clearAllTvMutation = useClearAllTvNotifications()
  const clearInfoTvMutation = useClearAllTvInfoNotifications()
  const dismissRecapMutation = useDismissRecap()
  const navigate = useNavigate()
  const queryClient = useQueryClient()
  const [activeTab, setActiveTab] = useState<'releases' | 'info'>('releases')
  const [fullMessageId, setFullMessageId] = useState<string | null>(null)
  const dropdownRef = useRef<HTMLDivElement>(null)

  useEffect(() => {
    dropdownRef.current?.focus()
    const handleKeyDown = (event: KeyboardEvent) => {
      if (event.key === 'Escape') onClose()
    }
    document.addEventListener('keydown', handleKeyDown)
    return () => document.removeEventListener('keydown', handleKeyDown)
  }, [onClose])

  useEffect(() => {
    void queryClient.invalidateQueries({ queryKey: [qk.notifications] })
  }, [queryClient])

  const fullNotification = systemNotifications.find((sn) => sn.id === fullMessageId) ?? null
  const updateCount = notifications.length + systemNotifications.length
  const releaseTab = activeTab === 'releases'
  const statusMessage = status?.running
    ? status.total > 0
      ? `Checking ${Math.min(status.done, status.total)}/${status.total} shows...`
      : 'Checking for new episodes...'
    : status?.state === 'complete'
      ? `Discovery complete · checked ${status.total} ${status.total === 1 ? 'show' : 'shows'}`
      : status?.state === 'empty'
        ? 'No shows set to Watching'
        : status?.state === 'error'
          ? 'Last check failed · will retry automatically'
          : status?.lastRunAt
            ? `Last checked ${Math.max(1, Math.round((Date.now() - status.lastRunAt) / 1000))}s ago`
            : 'Auto-checks every few minutes'

  return (
    <div
      id="notification-panel"
      ref={dropdownRef}
      className={styles.dropdown}
      role="dialog"
      aria-label="Notifications"
      tabIndex={-1}
    >
      <div className={styles.dropdownHeader}>
        <div>
          <h4>Notifications</h4>
          <span className={styles.headerSubtitle}>{updateCount} updates</span>
        </div>
        <div className={styles.headerActions}>
          {releaseTab && notifications.length > 0 && (
            <button
              className={styles.clearAllBtn}
              onClick={() =>
                isTv ? clearAllTvMutation.mutate(undefined) : clearAllMutation.mutate(undefined)
              }
            >
              Clear all
            </button>
          )}
          {!releaseTab && infoNotifications.length > 0 && (
            <button
              className={styles.clearAllBtn}
              onClick={() =>
                isTv ? clearInfoTvMutation.mutate(undefined) : clearInfoMutation.mutate(undefined)
              }
            >
              Clear all
            </button>
          )}
          <button
            type="button"
            className={styles.closeBtn}
            onClick={onClose}
            title="Close"
            aria-label="Close notifications"
          >
            <Icon name="times" />
          </button>
        </div>
      </div>

      <div className={styles.tabs} role="tablist" aria-label="Notification types">
        <button
          type="button"
          role="tab"
          aria-selected={releaseTab}
          className={`${styles.tab} ${releaseTab ? styles.tabActive : ''}`}
          onClick={() => setActiveTab('releases')}
        >
          Releases{updateCount > 0 ? ` (${updateCount})` : ''}
        </button>
        <button
          type="button"
          role="tab"
          aria-selected={!releaseTab}
          className={`${styles.tab} ${!releaseTab ? styles.tabActive : ''}`}
          onClick={() => setActiveTab('info')}
        >
          Info{infoNotifications.length > 0 ? ` (${infoNotifications.length})` : ''}
        </button>
      </div>

      {releaseTab && !isTv && (
        <div className={styles.discoveryStatusRow}>
          <span
            className={`${styles.statusDot} ${status?.running ? styles.statusDotRunning : status?.state === 'complete' ? styles.statusDotOk : status?.state === 'error' ? styles.statusDotError : styles.statusDotIdle}`}
            aria-hidden="true"
          />
          <span>{statusMessage}</span>
        </div>
      )}

      <div className={styles.list}>
        {!releaseTab ? (
          infoLoading && infoNotifications.length === 0 ? (
            <NotificationSkeleton count={3} />
          ) : infoNotifications.length > 0 ? (
            <section aria-labelledby="info-notifications-heading">
              <h5 id="info-notifications-heading" className={styles.sectionHeading}>
                Upcoming episodes
              </h5>
              {isTv
                ? tvInfo.map((notification) => (
                    <TvInfoNotificationItem key={notification.id} notification={notification} />
                  ))
                : animeInfo.map((notification) => (
                    <InfoNotificationItem key={notification.id} notification={notification} />
                  ))}
            </section>
          ) : (
            <div className={styles.emptyState}>
              <span className={styles.emptyIcon}>
                <Icon name="clock" size={22} />
              </span>
              <strong>No upcoming episodes</strong>
              <span>Next air times for shows you’re watching will appear here.</span>
            </div>
          )
        ) : isLoading && updateCount === 0 ? (
          <NotificationSkeleton count={4} />
        ) : (
          <>
            {systemNotifications.length > 0 && (
              <section aria-labelledby="system-notifications-heading">
                <h5 id="system-notifications-heading" className={styles.sectionHeading}>
                  App updates
                </h5>
                {systemNotifications.map((notification) => {
                  if (notification.type === 'recap' && notification.year) {
                    const year = notification.year
                    const season = notification.season ?? undefined
                    const handleOpenRecap = () => {
                      dismissRecapMutation.mutate({ year, season })
                      onClose()
                      navigate(`/insights/recap?year=${year}${season ? `&season=${season}` : ''}`)
                    }
                    return (
                      <button
                        key={notification.id}
                        type="button"
                        className={`${styles.item} ${styles.systemItem} ${styles.recapItem}`}
                        onClick={handleOpenRecap}
                      >
                        <span className={styles.systemIcon}>
                          <Icon name="star" size={20} />
                        </span>
                        <span className={styles.itemInfo}>
                          <span className={styles.itemTitle}>{notification.title}</span>
                          <span className={styles.systemItemMeta}>
                            {truncate(notification.message, 72, '...')} <span>Open recap</span>
                          </span>
                        </span>
                      </button>
                    )
                  }
                  return (
                    <div key={notification.id} className={`${styles.item} ${styles.systemItem}`}>
                      <div className={styles.systemIcon}>
                        <Icon name="info-circle" size={20} />
                      </div>
                      <div className={styles.itemInfo}>
                        <span className={styles.itemTitle}>{notification.title}</span>
                        <button
                          type="button"
                          className={styles.systemItemMeta}
                          onClick={() => setFullMessageId(notification.id)}
                          title="View full message"
                        >
                          {truncate(notification.message, 72, '...')} <span>Read more</span>
                        </button>
                      </div>
                    </div>
                  )
                })}
              </section>
            )}

            {notifications.length > 0 && (
              <section aria-labelledby="new-episodes-heading">
                <h5 id="new-episodes-heading" className={styles.sectionHeading}>
                  New episodes
                </h5>
                {isTv
                  ? tvNotifications.map((notification) => (
                      <TvNotificationItem key={notification.id} notification={notification} />
                    ))
                  : animeNotifications.map((notification) => (
                      <NotificationItem key={notification.id} notification={notification} />
                    ))}
              </section>
            )}

            {!isLoading && updateCount === 0 && (
              <div className={styles.emptyState}>
                <span className={styles.emptyIcon}>
                  <Icon name="bell" size={22} />
                </span>
                <strong>You’re all caught up</strong>
                <span>New episode alerts and app updates will show up here.</span>
              </div>
            )}
          </>
        )}
      </div>

      <Modal
        isOpen={!!fullNotification}
        onClose={() => setFullMessageId(null)}
        title={fullNotification?.title}
        width="sm"
        footer={
          <button
            type="button"
            className={styles.modalButton}
            onClick={() => setFullMessageId(null)}
          >
            OK
          </button>
        }
      >
        {fullNotification && <p className={styles.fullMessage}>{fullNotification.message}</p>}
      </Modal>
    </div>
  )
}

export default NotificationDropdown
