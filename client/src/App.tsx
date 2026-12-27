import { useEffect, useRef, useState, Suspense, lazy } from 'react'
import { Routes, Route, Navigate, useLocation, useNavigationType } from 'react-router'
import toast from 'react-hot-toast'
import Header from './components/layout/Header'
import Sidebar from './components/layout/Sidebar'
import Footer from './components/layout/Footer'
import { useDiscordPageStatus } from './hooks/useDiscordRPC'
import { useDangoAnimation } from './hooks/useDangoAnimation'
import { useLocalStorage } from './hooks/useLocalStorage'
import { useVirtualKeyboard } from './hooks/useVirtualKeyboard'
import { fetchApi } from './lib/fetchApi'
import ProviderAuthModal from './components/modals/ProviderAuthModal'
const Home = lazy(() => import('./pages/Home'))
const Watchlist = lazy(() => import('./pages/Watchlist'))
const Settings = lazy(() => import('./pages/Settings'))
const Player = lazy(() => import('./pages/Player'))
const WatchAlong = lazy(() => import('./pages/WatchAlong'))
const Search = lazy(() => import('./pages/Search'))
const Mature = lazy(() => import('./pages/Mature'))
const Asmr = lazy(() => import('./pages/Asmr'))
const Manga = lazy(() => import('./pages/Manga'))
const MangaInfoPage = lazy(() => import('./pages/MangaInfoPage'))
const MangaReadPage = lazy(() => import('./pages/MangaReadPage'))
const ReadingList = lazy(() => import('./pages/ReadingList'))
const TvSearch = lazy(() => import('./pages/TvSearch'))
const TvInfo = lazy(() => import('./pages/TvInfo'))
const Tv = lazy(() => import('./pages/Tv'))
const TvWatchlist = lazy(() => import('./pages/TvWatchlist'))
const ListeningList = lazy(() => import('./pages/ListeningList'))
const Music = lazy(() => import('./pages/Music'))
const Trackers = lazy(() => import('./pages/Trackers'))
const Insights = lazy(() => import('./pages/Insights'))
const InsightsRecap = lazy(() => import('./pages/InsightsRecap'))
const AnimeInfoPage = lazy(() => import('./pages/AnimeInfoPage'))
const PlayerRedirect = lazy(() => import('./pages/PlayerRedirect'))
const NotFound = lazy(() => import('./pages/NotFound'))
const VirtualKeyboard = lazy(() => import('./components/common/VirtualKeyboard'))

import { useSidebar } from './contexts/SidebarContext'
import { Toaster } from 'react-hot-toast'
import TopProgressBar from './components/common/TopProgressBar'
import RouteFallback from './components/common/RouteFallback'
import ErrorBoundary from './components/common/ErrorBoundary'
import { LanAuthProvider } from './contexts/LanAuthProvider'
import { useLanAuth } from './contexts/LanAuthContext'
import LanAuthModal from './components/modals/LanAuthModal'
import TrackerSyncNotice from './components/common/TrackerSyncNotice'
import { useSetting } from './hooks/useSettings'

function App() {
  const { isOpen: sidebarOpen, setIsOpen } = useSidebar()
  const {
    isOpen: lanAuthOpen,
    openModal: openLanAuthModal,
    closeModal: closeLanAuthModal,
  } = useLanAuth()
  const location = useLocation()
  const navigationType = useNavigationType()
  const scrollPositions = useRef(new Map<string, number>())
  const prevPathname = useRef(location.pathname)
  const prevLocationKey = useRef(location.key)
  const navigationProgressTimer = useRef<number | null>(null)
  const [navigationPending, setNavigationPending] = useState(false)
  const virtualKeyboard = useVirtualKeyboard()
  useDiscordPageStatus()
  useDangoAnimation()
  const { data: frozenSetting } = useSetting('frozenMode')
  const frozen = frozenSetting === 'true' || frozenSetting === true

  const [lanLocked, setLanLocked] = useState(false)

  useEffect(() => {
    const controller = new AbortController()
    fetchApi('/api/auth/app-status', { signal: controller.signal })
      .then((data: { hasPassword: boolean; isAuthenticated: boolean }) => {
        if (data.hasPassword && !data.isAuthenticated) {
          setLanLocked(true)
          openLanAuthModal()
        }
      })
      .catch(() => {
        if (!controller.signal.aborted) {
          toast.error(
            'Could not check server access. The server may still be starting; reload to retry.'
          )
        }
      })
    return () => controller.abort()
  }, [openLanAuthModal])

  const [lanNoticeShown, setLanNoticeShown] = useLocalStorage<string>(
    'lan_auth_notice_shown',
    'false'
  )
  const lanNoticeScheduled = useRef(false)

  useEffect(() => {
    if (lanNoticeShown === 'true' || lanNoticeScheduled.current) return
    lanNoticeScheduled.current = true
    setLanNoticeShown('true')
    const timer = setTimeout(() => {
      toast(
        'Optional LAN lock is available. Set a password in Settings to protect access from other devices on your network.',
        { duration: 10000, icon: '🔒' }
      )
    }, 3000)
    return () => clearTimeout(timer)
  }, [lanNoticeShown, setLanNoticeShown])

  useEffect(() => {
    try {
      window.history.scrollRestoration = 'manual'
    } catch {
      // ignore
    }
  }, [])

  useEffect(() => {
    const key = location.key
    const positions = scrollPositions.current
    if (navigationType === 'POP') {
      const y = positions.get(key) ?? 0
      window.scrollTo({ top: y, behavior: 'instant' })
    } else if (location.pathname !== prevPathname.current) {
      window.scrollTo({ top: 0, behavior: 'instant' })
    }
    prevPathname.current = location.pathname
    return () => {
      positions.set(key, window.scrollY)
    }
  }, [location.key, location.pathname, navigationType])

  useEffect(() => {
    const startProgress = () => {
      setNavigationPending(true)
      if (navigationProgressTimer.current !== null) {
        window.clearTimeout(navigationProgressTimer.current)
      }
      navigationProgressTimer.current = window.setTimeout(() => {
        setNavigationPending(false)
        navigationProgressTimer.current = null
      }, 10000)
    }

    const handleLinkClick = (event: MouseEvent) => {
      if (
        event.defaultPrevented ||
        event.button !== 0 ||
        event.metaKey ||
        event.ctrlKey ||
        event.shiftKey ||
        event.altKey
      ) {
        return
      }
      const target = event.target
      if (!(target instanceof Element)) return
      const link = target.closest<HTMLAnchorElement>('a[href]')
      if (!link || link.hasAttribute('download') || link.getAttribute('target') === '_blank') return

      const url = new URL(link.href, window.location.href)
      if (
        url.origin === window.location.origin &&
        `${url.pathname}${url.search}${url.hash}` !==
          `${window.location.pathname}${window.location.search}${window.location.hash}`
      ) {
        startProgress()
      }
    }

    const handlePopState = () => startProgress()
    document.addEventListener('click', handleLinkClick, true)
    window.addEventListener('popstate', handlePopState)
    return () => {
      document.removeEventListener('click', handleLinkClick, true)
      window.removeEventListener('popstate', handlePopState)
      if (navigationProgressTimer.current !== null) {
        window.clearTimeout(navigationProgressTimer.current)
        navigationProgressTimer.current = null
      }
    }
  }, [])

  useEffect(() => {
    if (prevLocationKey.current === location.key) return
    prevLocationKey.current = location.key
    if (navigationProgressTimer.current !== null) {
      window.clearTimeout(navigationProgressTimer.current)
    }
    navigationProgressTimer.current = window.setTimeout(() => {
      setNavigationPending(false)
      navigationProgressTimer.current = null
    }, 500)
  }, [location.key])

  useEffect(() => {
    const handleKeydown = (event: KeyboardEvent) => {
      if (sidebarOpen && event.key === 'Escape') {
        setIsOpen(false)
      }
    }

    if (sidebarOpen) {
      document.body.classList.add('sidebar-open')
    } else {
      document.body.classList.remove('sidebar-open')
    }

    window.addEventListener('keydown', handleKeydown)

    return () => {
      window.removeEventListener('keydown', handleKeydown)
      document.body.classList.remove('sidebar-open')
    }
  }, [sidebarOpen, setIsOpen])

  const isMangaReader = /^\/manga\/[^/]+\/[^/]+\/read\/?$/.test(location.pathname)

  return (
    <div className="app-container">
      <ProviderAuthModal />
      <LanAuthModal
        isOpen={lanAuthOpen}
        onClose={lanLocked ? () => {} : closeLanAuthModal}
        onSuccess={() => {
          setLanLocked(false)
          closeLanAuthModal()
        }}
      />
      <Toaster
        position="bottom-right"
        containerStyle={{ bottom: 24, right: 24 }}
        gutter={8}
        toastOptions={{
          duration: 2600,
          style: {
            background: 'var(--bg-elevated)',
            color: 'var(--text-primary)',
            border: '1px solid var(--border-primary)',
            maxWidth: 'min(360px, calc(100vw - 32px))',
          },
          success: {
            style: {
              background: 'var(--accent)',
              color: 'var(--accent-text)',
            },
            iconTheme: {
              primary: 'var(--accent-text)',
              secondary: 'var(--accent)',
            },
          },
          error: {
            style: {
              background: 'rgba(153, 42, 42, 0.95)',
              color: '#fff',
            },
          },
        }}
      />
      {navigationPending && <TopProgressBar />}
      {frozen && (
        <div
          style={{
            padding: '0.5rem 1rem',
            background: 'var(--bg-tertiary)',
            borderBottom: '1px solid var(--border-color)',
            fontSize: '0.85rem',
            textAlign: 'center',
          }}
        >
          <strong>Frozen Mode:</strong> nothing is being saved or synced.
        </div>
      )}
      <TrackerSyncNotice enabled={!lanLocked && !lanAuthOpen} />
      {!isMangaReader && <Header />}
      <Sidebar />
      <main className={`main-content${isMangaReader ? ' main-content-no-header' : ''}`}>
        <ErrorBoundary>
          <Suspense fallback={<RouteFallback />}>
            <Routes>
              <Route path="/" element={<Home />} />
              <Route path="/watchlist/:filter?" element={<Watchlist />} />
              <Route path="/reading-list/:filter?" element={<ReadingList />} />
              <Route path="/search" element={<Search />} />
              <Route path="/mature" element={<Mature />} />
              <Route path="/asmr" element={<Asmr />} />
              <Route path="/asmr/:rj" element={<Asmr />} />
              <Route path="/manga" element={<Manga />} />
              <Route path="/manga/:provider/:id" element={<MangaInfoPage />} />
              <Route path="/manga/:provider/:id/read" element={<MangaReadPage />} />
              <Route path="/tv" element={<TvSearch />} />
              <Route path="/tv/:id" element={<TvInfo />} />
              <Route path="/tv/:id/watch" element={<Tv />} />
              <Route path="/tv-search" element={<TvSearch />} />
              <Route path="/tv-watchlist/:filter?" element={<TvWatchlist />} />
              <Route path="/listening-list/:filter?" element={<ListeningList />} />
              <Route path="/music" element={<Music />} />
              <Route path="/settings" element={<Settings />} />
              <Route path="/trackers" element={<Trackers />} />
              <Route path="/mal" element={<Navigate to="/trackers" replace />} />
              <Route path="/insights" element={<Insights />} />
              <Route path="/insights/recap" element={<InsightsRecap />} />
              <Route path="/anime/:id" element={<AnimeInfoPage />} />
              <Route path="/watch/:id" element={<Player />} />
              <Route path="/watch-along" element={<WatchAlong />} />
              <Route path="/watch/:id/:episodeNumber" element={<Player />} />
              <Route path="/player/:id/:episodeNumber?" element={<PlayerRedirect />} />
              <Route path="*" element={<NotFound />} />
            </Routes>
          </Suspense>
        </ErrorBoundary>
      </main>
      {!isMangaReader && <Footer />}
      {virtualKeyboard.isVisible && (
        <Suspense fallback={null}>
          <VirtualKeyboard
            activeInputRef={virtualKeyboard.activeInputRef}
            isVisible={virtualKeyboard.isVisible}
            onClose={virtualKeyboard.hide}
          />
        </Suspense>
      )}
    </div>
  )
}

export default function AppWithProviders() {
  return (
    <LanAuthProvider>
      <App />
    </LanAuthProvider>
  )
}
