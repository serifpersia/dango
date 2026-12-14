import { profileStorage } from '../../lib/profileStorage'
import React, { useCallback, useEffect, useRef, useState } from 'react'
import Icon from '../common/Icon'
import { useQueryClient } from '@tanstack/react-query'
import type { MangaChapter } from '../../hooks/useManga'
import { mangaPageSrc, useMangaPages } from '../../hooks/useManga'
import type { MangaProviderName } from '../../hooks/useManga'
import styles from './Manga.module.css'
import { qk } from '../../lib/queryKeys'
import Modal from '../common/Modal'

interface MangaReaderProps {
  provider: MangaProviderName
  mangaTitle: string
  chapter: MangaChapter
  chapters: MangaChapter[]
  onBack: () => void
  onOpenChapter: (chapter: MangaChapter) => void
  initialPage?: number
  onProgress?: (page: number, pageCount: number) => void
}

type ReadMode = 'strip' | 'page'
type Direction = 'ltr' | 'rtl' | 'vertical'
type PageLayout = 'single' | 'double'
type ProgressPos = 'left' | 'top' | 'bottom' | 'right' | 'none'
type Panel = 'chapters' | 'settings' | null

const MODE_KEY = 'mangaReadMode'
const DIR_KEY = 'mangaDirection'
const LAYOUT_KEY = 'mangaPageLayout'
const POS_KEY = 'mangaProgressPos'
const DIM_KEY = 'mangaDimPages'
const GREY_KEY = 'mangaGreyscale'
const SLIDE_KEY = 'mangaSlideEffect'
const PRELOAD_KEY = 'mangaPreloadAll'

function loadPref<T extends string>(key: string, fallback: T): T {
  try {
    const v = profileStorage.getItem(key)
    return v ? (v as T) : fallback
  } catch {
    return fallback
  }
}

function loadBool(key: string): boolean {
  try {
    return profileStorage.getItem(key) === '1'
  } catch {
    return false
  }
}

function loadNum(key: string, fallback: number): number {
  try {
    const v = Number(profileStorage.getItem(key))
    return Number.isFinite(v) && v > 0 ? v : fallback
  } catch {
    return fallback
  }
}

function Seg({
  label,
  value,
  options,
  onChange,
}: {
  label: string
  value: string
  options: { value: string; label: string }[]
  onChange: (v: string) => void
}) {
  return (
    <div className={styles.panelSeg}>
      <span className={styles.panelLabel}>{label}</span>
      <div className={styles.readerSegment} role="group" aria-label={label}>
        {options.map((o) => (
          <button
            key={o.value}
            type="button"
            aria-pressed={value === o.value}
            className={value === o.value ? styles.readerSegmentActive : ''}
            onClick={() => onChange(o.value)}
          >
            {o.label}
          </button>
        ))}
      </div>
    </div>
  )
}

function DimSlider({ value, onCommit }: { value: number; onCommit: (v: number) => void }) {
  const [pending, setPending] = useState<number | null>(null)
  const pendingRef = useRef<number | null>(null)
  const shown = pending ?? value

  useEffect(() => {
    setPending(null)
  }, [value])

  const commit = () => {
    const p = pendingRef.current
    if (p !== null) {
      pendingRef.current = null
      onCommit(p)
      setPending(null)
    }
  }

  return (
    <div className={styles.panelSeg}>
      <span className={styles.panelLabel}>Dim pages — {shown}%</span>
      <input
        type="range"
        min={0}
        max={60}
        step={1}
        value={shown}
        onInput={(e) => {
          const next = Number((e.target as HTMLInputElement).value)
          pendingRef.current = next
          setPending(next)
        }}
        onMouseDown={(e) => e.stopPropagation()}
        onPointerDown={(e) => e.stopPropagation()}
        onTouchStart={(e) => e.stopPropagation()}
        onPointerUp={commit}
        onPointerCancel={commit}
        onTouchEnd={commit}
        onKeyUp={commit}
        onBlur={commit}
        className={styles.dimRange}
        style={{ '--slider-percent': `${(shown / 60) * 100}%` } as React.CSSProperties}
        aria-label="Dim pages"
      />
    </div>
  )
}

function loadDirection(): Direction {
  try {
    const dir = profileStorage.getItem(DIR_KEY)
    if (dir === 'ltr' || dir === 'rtl' || dir === 'vertical') return dir
    return profileStorage.getItem(MODE_KEY) === 'page' ? 'ltr' : 'vertical'
  } catch {
    return 'vertical'
  }
}

const MangaReader: React.FC<MangaReaderProps> = ({
  provider,
  mangaTitle,
  chapter,
  chapters,
  onBack,
  onOpenChapter,
  initialPage = 0,
  onProgress,
}) => {
  const [direction, setDirection] = useState<Direction>(loadDirection)
  const [layout, setLayout] = useState<PageLayout>(() =>
    loadPref(LAYOUT_KEY, 'single' as PageLayout)
  )
  const mode: ReadMode = direction === 'vertical' ? 'strip' : 'page'
  const rtl = direction === 'rtl'
  const [progressPos, setProgressPos] = useState<ProgressPos>(() =>
    loadPref(POS_KEY, 'left' as ProgressPos)
  )
  const [dim, setDim] = useState(() => loadNum(DIM_KEY, 0) || 0)
  const [greyscale, setGreyscale] = useState(() => loadBool(GREY_KEY))
  const [slide, setSlide] = useState(() => loadBool(SLIDE_KEY))
  const [preloadAll, setPreloadAll] = useState(() => loadBool(PRELOAD_KEY))
  const [isFs, setIsFs] = useState(false)
  const [mobileChrome, setMobileChrome] = useState(true)
  const [navDir, setNavDir] = useState<1 | -1>(1)
  const [panel, setPanel] = useState<Panel>(null)
  const closePanel = useCallback(() => setPanel(null), [])
  const [chapterQuery, setChapterQuery] = useState('')
  const [chapterAsc, setChapterAsc] = useState(true)
  const [groupFilter, setGroupFilter] = useState('all')
  const activeChapterRowRef = useRef<HTMLButtonElement | null>(null)
  const [pageIndex, setPageIndex] = useState(0)
  const [deadPages, setDeadPages] = useState<Set<number>>(new Set())
  const [retryNonce, setRetryNonce] = useState(0)
  const touchX = useRef<number | null>(null)
  const stripRefs = useRef<Array<HTMLDivElement | null>>([])
  const queryClient = useQueryClient()

  const { data, isLoading, isError } = useMangaPages(provider, chapter.id, true)
  const pages = data?.pages ?? []
  const proxied = pages.map((src) => mangaPageSrc(provider, src))

  const pageIndexRef = useRef(0)
  const pageCountRef = useRef(0)
  const userMovedRef = useRef(false)
  pageCountRef.current = pages.length

  const idx = chapters.findIndex((c) => c.id === chapter.id)
  const prev =
    idx > 0 ? ([...chapters.slice(0, idx)].reverse().find((c) => !c.externalUrl) ?? null) : null
  const next = idx >= 0 ? (chapters.slice(idx + 1).find((c) => !c.externalUrl) ?? null) : null

  const step = mode === 'page' && layout === 'double' ? 2 : 1
  const lastSpreadStart =
    pages.length <= 1 ? 0 : pages.length % 2 === 0 ? pages.length - 2 : pages.length - 1

  const goPage = useCallback(
    (dir: 1 | -1) => {
      setNavDir(dir)
      userMovedRef.current = true
      setPageIndex((i) => {
        const n = i + dir * step
        if (n < 0) {
          if (prev) onOpenChapter(prev)
          return 0
        }
        const maxStart = step === 2 ? lastSpreadStart : pages.length - 1
        if (n > maxStart) {
          if (i >= maxStart && next) onOpenChapter(next)
          return i
        }
        return n
      })
    },
    [step, lastSpreadStart, pages.length, prev, next, onOpenChapter]
  )

  useEffect(() => {
    userMovedRef.current = false
    pageIndexRef.current = Math.max(0, initialPage)
    setPageIndex(Math.max(0, initialPage))
    setDeadPages(new Set())
    stripRefs.current = []
    if (initialPage <= 0) window.scrollTo(0, 0)
  }, [chapter.id, initialPage])

  useEffect(() => {
    if (mode === 'page' && layout === 'double') setPageIndex((i) => (i % 2 === 0 ? i : i - 1))
  }, [mode, layout])

  const onProgressRef = useRef(onProgress)
  onProgressRef.current = onProgress
  const scrolledToInitial = useRef('')
  const spyTickRef = useRef<(() => void) | null>(null)

  useEffect(() => {
    pageIndexRef.current = pageIndex
    if (pages.length === 0) return
    onProgressRef.current?.(Math.min(pageIndex + 1, pages.length), pages.length)
  }, [pageIndex, pages.length])

  useEffect(() => {
    if (initialPage <= 0 || userMovedRef.current) return
    if (pageIndexRef.current !== 0) return
    userMovedRef.current = false
    pageIndexRef.current = initialPage
    setPageIndex(initialPage)
  }, [initialPage])

  useEffect(() => {
    if (mode !== 'strip' || pages.length === 0 || initialPage <= 0) return
    const key = `${chapter.id}:${initialPage}`
    if (scrolledToInitial.current === key) return
    scrolledToInitial.current = key
    const t = window.setTimeout(() => {
      stripRefs.current[Math.min(initialPage, pages.length - 1)]?.scrollIntoView({
        block: 'start',
      })
    }, 150)
    return () => window.clearTimeout(t)
  }, [mode, pages.length, initialPage, chapter.id])

  useEffect(() => {
    document.title = `${mangaTitle} Ch. ${chapter.number} - dango`
  }, [mangaTitle, chapter.number])

  useEffect(() => {
    try {
      profileStorage.setItem(DIR_KEY, direction)
      profileStorage.setItem(LAYOUT_KEY, layout)
    } catch {
      // ignore
    }
  }, [direction, layout])

  useEffect(() => {
    try {
      profileStorage.setItem(POS_KEY, progressPos)
      profileStorage.setItem(DIM_KEY, String(dim))
      profileStorage.setItem(GREY_KEY, greyscale ? '1' : '0')
      profileStorage.setItem(SLIDE_KEY, slide ? '1' : '0')
      profileStorage.setItem(PRELOAD_KEY, preloadAll ? '1' : '0')
    } catch {
      // ignore
    }
  }, [progressPos, dim, greyscale, slide, preloadAll])

  useEffect(() => {
    const onFs = () => setIsFs(!!document.fullscreenElement)
    document.addEventListener('fullscreenchange', onFs)
    return () => document.removeEventListener('fullscreenchange', onFs)
  }, [])

  useEffect(() => {
    if (!mobileChrome) return
    const onScroll = () => {
      if (window.scrollY > 8) setMobileChrome(false)
    }
    window.addEventListener('scroll', onScroll, { passive: true })
    return () => window.removeEventListener('scroll', onScroll)
  }, [mobileChrome])

  useEffect(() => {
    if (userMovedRef.current) setMobileChrome(false)
  }, [pageIndex])

  useEffect(() => {
    if (!mobileChrome || panel) return
    if (!window.matchMedia('(hover: none)').matches) return
    const t = window.setTimeout(() => setMobileChrome(false), 3000)
    return () => window.clearTimeout(t)
  }, [mobileChrome, panel])

  const longPressTimer = useRef<number | null>(null)
  const longPressStart = useRef({ x: 0, y: 0 })
  const longPressAt = useRef(0)

  const clearLongPress = useCallback(() => {
    if (longPressTimer.current !== null) {
      window.clearTimeout(longPressTimer.current)
      longPressTimer.current = null
    }
  }, [])

  useEffect(() => clearLongPress, [clearLongPress])

  const onShellPointerDown = (e: React.PointerEvent<HTMLDivElement>) => {
    if (e.pointerType !== 'touch') return
    clearLongPress()
    longPressStart.current = { x: e.clientX, y: e.clientY }
    longPressTimer.current = window.setTimeout(() => {
      longPressTimer.current = null
      longPressAt.current = Date.now()
      setMobileChrome(true)
      navigator.vibrate?.(10)
    }, 450)
  }

  const onShellPointerMove = (e: React.PointerEvent<HTMLDivElement>) => {
    if (longPressTimer.current === null) return
    const dx = e.clientX - longPressStart.current.x
    const dy = e.clientY - longPressStart.current.y
    if (dx * dx + dy * dy > 144) clearLongPress()
  }

  const onShellContextMenu = (e: React.MouseEvent<HTMLDivElement>) => {
    if (Date.now() - longPressAt.current < 1500) e.preventDefault()
  }

  useEffect(() => {
    if (panel !== 'chapters') return
    const t = window.setTimeout(
      () => activeChapterRowRef.current?.scrollIntoView({ block: 'center' }),
      60
    )
    return () => window.clearTimeout(t)
  }, [panel, chapterAsc, groupFilter, chapterQuery])

  const toggleFullscreen = () => {
    if (document.fullscreenElement) void document.exitFullscreen().catch(() => {})
    else void document.documentElement.requestFullscreen().catch(() => {})
  }

  useEffect(() => {
    if (mode === 'page') window.scrollTo(0, 0)
  }, [mode])

  useEffect(() => {
    if (mode !== 'page' || pages.length === 0) return
    const onKey = (e: KeyboardEvent) => {
      if (panel) return
      if (e.key === ' ') {
        e.preventDefault()
        goPage(1)
      } else if (e.key === 'ArrowRight') {
        e.preventDefault()
        goPage(rtl ? -1 : 1)
      } else if (e.key === 'ArrowLeft') {
        e.preventDefault()
        goPage(rtl ? 1 : -1)
      }
    }
    window.addEventListener('keydown', onKey)
    return () => window.removeEventListener('keydown', onKey)
  }, [mode, pages.length, goPage, panel, rtl])

  useEffect(() => {
    if (mode !== 'strip' || pages.length === 0) return
    let raf = 0
    const update = () => {
      raf = 0
      const line = window.innerHeight * 0.3
      const refs = stripRefs.current
      let cur = -1
      let measurable = 0
      for (let i = 0; i < refs.length; i++) {
        const el = refs[i]
        if (!el) continue
        const rect = el.getBoundingClientRect()
        if (rect.height > 4) measurable++
        if (rect.top <= line) cur = i
        else break
      }
      if (cur < 0 || measurable < Math.min(3, refs.length)) return
      if (cur !== pageIndexRef.current) {
        userMovedRef.current = true
        pageIndexRef.current = cur
        setPageIndex(cur)
      }
    }
    const tick = () => {
      if (!raf) raf = requestAnimationFrame(update)
    }
    spyTickRef.current = tick
    tick()
    window.addEventListener('scroll', tick, { passive: true })
    window.addEventListener('resize', tick)
    return () => {
      window.removeEventListener('scroll', tick)
      window.removeEventListener('resize', tick)
      if (raf) cancelAnimationFrame(raf)
      spyTickRef.current = null
    }
  }, [mode, pages.length, data])

  const onTouchStart = (e: React.TouchEvent<HTMLElement>) => {
    touchX.current = e.touches[0].clientX
  }
  const onTouchEnd = (e: React.TouchEvent<HTMLElement>) => {
    if (touchX.current === null) return
    const dx = e.changedTouches[0].clientX - touchX.current
    touchX.current = null
    if (Math.abs(dx) < 50) return
    const logical = dx < 0 ? 1 : -1
    goPage(rtl ? (-logical as 1 | -1) : logical)
  }

  const openChapter = (ch: MangaChapter | null) => {
    if (ch) onOpenChapter(ch)
  }

  const handleImgError = (i: number) =>
    setDeadPages((prev) => {
      if (prev.has(i)) return prev
      const nextSet = new Set(prev)
      nextSet.add(i)
      return nextSet
    })

  const handleRetryPage = (i: number) => {
    setDeadPages((prev) => {
      const nextSet = new Set(prev)
      nextSet.delete(i)
      return nextSet
    })
    setRetryNonce((n) => n + 1)
  }

  const handleRetryPages = () => {
    setDeadPages(new Set())
    setRetryNonce((n) => n + 1)
    queryClient.invalidateQueries({ queryKey: [qk.mangaPages, provider, chapter.id] })
  }

  const allFailed = pages.length > 0 && deadPages.size >= pages.length
  const withNonce = (src: string) => (retryNonce > 0 ? `${src}&n=${retryNonce}` : src)

  const renderDeadPage = (i: number) => (
    <div className={styles.deadPage} role="alert">
      <span>Page {i + 1} failed to load</span>
      <button className={styles.pageBtn} onClick={() => handleRetryPage(i)}>
        <Icon name="sync-alt" size={12} /> Retry
      </button>
    </div>
  )

  const seekToPage = useCallback(
    (target: number) => {
      if (pages.length === 0) return
      let t = Math.min(pages.length - 1, Math.max(0, Math.round(target)))
      if (step === 2) t -= t % 2
      if (t !== pageIndexRef.current) setNavDir(t > pageIndexRef.current ? 1 : -1)
      userMovedRef.current = true
      pageIndexRef.current = t
      setPageIndex(t)
      if (mode === 'strip') stripRefs.current[t]?.scrollIntoView({ block: 'start' })
    },
    [mode, pages.length, step]
  )

  const seekFromRail = (e: React.MouseEvent<HTMLDivElement>) => {
    const rect = e.currentTarget.getBoundingClientRect()
    const vertical = progressPos === 'left' || progressPos === 'right'
    const f = vertical ? (e.clientY - rect.top) / rect.height : (e.clientX - rect.left) / rect.width
    seekToPage(f * (pages.length - 1))
  }

  const seekKey = (e: React.KeyboardEvent<HTMLDivElement>) => {
    const vertical = progressPos === 'left' || progressPos === 'right'
    if (e.key === 'Home') seekToPage(0)
    else if (e.key === 'End') seekToPage(pages.length - 1)
    else if (
      e.key === (vertical ? 'ArrowDown' : 'ArrowRight') ||
      e.key === (vertical ? 'ArrowRight' : 'ArrowDown')
    )
      seekToPage(pageIndexRef.current + step)
    else if (
      e.key === (vertical ? 'ArrowUp' : 'ArrowLeft') ||
      e.key === (vertical ? 'ArrowLeft' : 'ArrowUp')
    )
      seekToPage(pageIndexRef.current - step)
    else return
    e.preventDefault()
  }

  const displayPage =
    mode === 'page' && layout === 'double'
      ? Math.min(pages.length, pageIndex + 2)
      : Math.min(pageIndex + 1, pages.length)
  const progressPct = pages.length <= 1 ? 100 : (displayPage / pages.length) * 100
  const visiblePages =
    mode === 'page' && layout === 'double'
      ? [pageIndex, pageIndex + 1].filter((i) => i < pages.length)
      : [pageIndex]
  const spreadOrder = rtl ? [...visiblePages].reverse() : visiblePages
  const atLastSpread =
    mode === 'page' && layout === 'double'
      ? pageIndex >= lastSpreadStart
      : pageIndex >= pages.length - 1
  const slideClass = !slide
    ? ''
    : rtl
      ? navDir === 1
        ? styles.pageSlideRtl
        : styles.pageSlide
      : navDir === 1
        ? styles.pageSlide
        : styles.pageSlideRtl
  const imgFilter = `${greyscale ? 'grayscale(1) ' : ''}brightness(${1 - dim / 100})`
  const groups = [...new Set(chapters.map((c) => c.group).filter((g): g is string => !!g))]
  const filteredChapters = chapters.filter(
    (c) =>
      (groupFilter === 'all' || c.group === groupFilter) &&
      `${c.number} ${c.title ?? ''} ${c.group ?? ''}`
        .toLowerCase()
        .includes(chapterQuery.toLowerCase())
  )
  if (!chapterAsc) filteredChapters.reverse()

  const panelHeader = (title: string) => (
    <div className={styles.panelHeader}>
      <h2 className={styles.panelTitle}>{title}</h2>
      <button
        type="button"
        className={styles.panelClose}
        onClick={() => setPanel(null)}
        aria-label={`Close ${title}`}
      >
        <Icon name="times" size={14} />
      </button>
    </div>
  )

  return (
    <div
      className={styles.readerShell}
      onPointerDown={onShellPointerDown}
      onPointerMove={onShellPointerMove}
      onPointerUp={clearLongPress}
      onPointerCancel={clearLongPress}
      onContextMenu={onShellContextMenu}
    >
      {pages.length > 0 && progressPos !== 'none' && (
        <div
          className={`${styles.progressRail} ${styles[`progressPos_${progressPos}`]}`}
          role="slider"
          tabIndex={0}
          aria-label="Page progress"
          aria-valuemin={1}
          aria-valuemax={pages.length}
          aria-valuenow={displayPage}
          aria-valuetext={`Page ${displayPage} of ${pages.length}`}
          title="Jump to page"
          onClick={seekFromRail}
          onKeyDown={seekKey}
        >
          <div
            className={styles.progressFill}
            style={
              progressPos === 'left' || progressPos === 'right'
                ? { height: `${progressPct}%` }
                : { width: `${progressPct}%` }
            }
          />
        </div>
      )}
      {pages.length > 0 && (
        <div className={styles.pageCounterPill} aria-live="polite">
          <span className={styles.pageCounterNow}>{displayPage}</span>
          <span className={styles.pageCounterTotal}>/ {pages.length}</span>
        </div>
      )}
      <div className={styles.chapterChip}>
        <button
          type="button"
          disabled={!prev}
          onClick={() => openChapter(prev)}
          aria-label="Previous chapter"
          title="Previous chapter"
        >
          <Icon name="chevron-left" size={12} />
        </button>
        <button
          type="button"
          className={styles.chapterChipLabel}
          onClick={() => setPanel('chapters')}
          aria-label={`Chapter ${chapter.number} of ${chapters.length}. Open chapter list`}
        >
          Ch.{chapter.number} <span className={styles.chapterChipTotal}>/ {chapters.length}</span>
        </button>
        <button
          type="button"
          disabled={!next}
          onClick={() => openChapter(next)}
          aria-label="Next chapter"
          title="Next chapter"
        >
          <Icon name="chevron-right" size={12} />
        </button>
      </div>
      <div
        className={`${styles.sideToolbar} ${mobileChrome ? styles.sideToolbarVisible : ''}`}
        role="toolbar"
        aria-label="Reader tools"
      >
        <button
          type="button"
          className={styles.railBtn}
          onClick={onBack}
          title="Back to title"
          aria-label="Back to title"
        >
          <Icon name="home" size={16} />
        </button>
        <button
          type="button"
          className={`${styles.railBtn} ${panel === 'chapters' ? styles.railBtnActive : ''}`}
          onClick={() => setPanel(panel === 'chapters' ? null : 'chapters')}
          title="Chapters"
          aria-label="Open chapter list"
          aria-pressed={panel === 'chapters'}
        >
          <Icon name="list" size={16} />
        </button>
        <button
          type="button"
          className={styles.railBtn}
          onClick={toggleFullscreen}
          title={isFs ? 'Exit fullscreen' : 'Fullscreen'}
          aria-label={isFs ? 'Exit fullscreen' : 'Enter fullscreen'}
        >
          <Icon name={isFs ? 'compress' : 'expand'} size={16} />
        </button>
        <button
          type="button"
          className={`${styles.railBtn} ${panel === 'settings' ? styles.railBtnActive : ''}`}
          onClick={() => setPanel(panel === 'settings' ? null : 'settings')}
          title="Reader settings"
          aria-label="Open reader settings"
          aria-pressed={panel === 'settings'}
        >
          <Icon name="cog" size={16} />
        </button>
      </div>

      {isError ? (
        <p className={styles.statusMsg}>Failed to load pages. Please try again.</p>
      ) : isLoading ? (
        <div className={styles.readerPages} aria-hidden>
          {Array.from({ length: 3 }).map((_, i) => (
            <div
              key={i}
              className={`${styles.skeletonThumb} ${styles.shimmer}`}
              style={{ width: '100%', maxWidth: '56rem', aspectRatio: '3 / 4' }}
            />
          ))}
        </div>
      ) : pages.length === 0 ? (
        <p className={styles.statusMsg}>No pages found for this chapter.</p>
      ) : allFailed ? (
        <div className={styles.failedBox}>
          <p className={styles.statusMsg}>Page images failed to load (expired or blocked links).</p>
          <button className={styles.pageBtn} onClick={handleRetryPages}>
            <Icon name="sync-alt" size={12} /> Reload pages
          </button>
        </div>
      ) : mode === 'strip' ? (
        <div className={styles.readerPages} style={{ filter: imgFilter }}>
          {proxied.map((src, i) => (
            <div
              key={`${i}-${pages[i].slice(-32)}`}
              ref={(el) => {
                stripRefs.current[i] = el
              }}
              className={styles.readerPageWrap}
            >
              {deadPages.has(i) ? (
                renderDeadPage(i)
              ) : (
                <img
                  className={styles.readerPage}
                  src={withNonce(src)}
                  alt={`Page ${i + 1}`}
                  loading={preloadAll || i < 3 ? 'eager' : 'lazy'}
                  decoding="async"
                  draggable={false}
                  onLoad={() => spyTickRef.current?.()}
                  onError={() => handleImgError(i)}
                />
              )}
            </div>
          ))}
        </div>
      ) : (
        <>
          <div
            className={`${styles.pageView} ${mobileChrome ? styles.readerChromeVisible : ''}`}
            style={{ filter: imgFilter }}
            onTouchStart={onTouchStart}
            onTouchEnd={onTouchEnd}
          >
            <button
              className={`${styles.tapZone} ${styles.tapZoneLeft}`}
              onClick={() => goPage(rtl ? 1 : -1)}
              aria-label={rtl ? 'Next page' : 'Previous page'}
            >
              <span className={styles.tapChevron}>
                <Icon name={rtl ? 'chevron-right' : 'chevron-left'} size={16} />
              </span>
            </button>
            {layout === 'double' ? (
              <div key={pageIndex} className={`${styles.spread} ${slideClass}`}>
                {spreadOrder.map((i) =>
                  deadPages.has(i) ? (
                    renderDeadPage(i)
                  ) : (
                    <img
                      key={`${i}-${pages[i].slice(-32)}`}
                      className={`${styles.pageImage} ${styles.spreadPage}`}
                      src={withNonce(proxied[i])}
                      alt={`Page ${i + 1} of ${pages.length}`}
                      decoding="async"
                      draggable={false}
                      onError={() => handleImgError(i)}
                    />
                  )
                )}
              </div>
            ) : deadPages.has(pageIndex) ? (
              renderDeadPage(pageIndex)
            ) : (
              <img
                key={`${pageIndex}-${pages[pageIndex].slice(-32)}`}
                className={`${styles.pageImage} ${slideClass}`}
                src={withNonce(proxied[pageIndex])}
                alt={`Page ${pageIndex + 1} of ${pages.length}`}
                decoding="async"
                draggable={false}
                onError={() => handleImgError(pageIndex)}
              />
            )}
            <button
              className={`${styles.tapZone} ${styles.tapZoneRight}`}
              onClick={() => goPage(rtl ? -1 : 1)}
              aria-label={rtl ? 'Previous page' : 'Next page'}
            >
              <span className={styles.tapChevron}>
                <Icon name={rtl ? 'chevron-left' : 'chevron-right'} size={16} />
              </span>
            </button>
          </div>
          <nav className={styles.pagination} aria-label="Page navigation">
            <button className={styles.pageBtn} disabled={pageIndex <= 0} onClick={() => goPage(-1)}>
              Previous page
            </button>
            <span className={styles.pageIndicator}>
              {pageIndex + 1}
              {visiblePages.length > 1 ? `–${pageIndex + 2}` : ''} / {pages.length}
            </span>
            <button className={styles.pageBtn} disabled={atLastSpread} onClick={() => goPage(1)}>
              Next page
            </button>
          </nav>
        </>
      )}

      {(prev || next) && (
        <nav className={styles.pagination}>
          <button className={styles.pageBtn} disabled={!prev} onClick={() => openChapter(prev)}>
            Previous chapter
          </button>
          <button className={styles.pageBtn} disabled={!next} onClick={() => openChapter(next)}>
            Next chapter
          </button>
        </nav>
      )}

      <Modal isOpen={panel === 'chapters'} onClose={closePanel} width="md">
        {panelHeader('Chapters')}
        <div className={styles.chapterTools}>
          <label className={styles.panelSearch}>
            <Icon name="search" size={13} />
            <input
              value={chapterQuery}
              onChange={(e) => setChapterQuery(e.currentTarget.value)}
              placeholder="Search chapter…"
              aria-label="Search chapters"
            />
          </label>
          {groups.length > 1 && (
            <select
              className={styles.select}
              value={groupFilter}
              onChange={(e) => setGroupFilter(e.currentTarget.value)}
              aria-label="Chapter group"
            >
              <option value="all">All groups</option>
              {groups.map((g) => (
                <option key={g} value={g}>
                  {g}
                </option>
              ))}
            </select>
          )}
          <button
            type="button"
            className={styles.pageBtn}
            onClick={() => setChapterAsc((v) => !v)}
            title="Toggle chapter order"
          >
            {chapterAsc ? '↑ Oldest' : '↓ Newest'}
          </button>
        </div>
        <div className={styles.chapterScroll} role="listbox" aria-label="Chapters">
          {filteredChapters.length === 0 ? (
            <p className={styles.statusMsg}>No chapters match.</p>
          ) : (
            filteredChapters.map((c) => {
              const active = c.id === chapter.id
              return (
                <button
                  key={c.id}
                  type="button"
                  role="option"
                  aria-selected={active}
                  ref={(el) => {
                    if (active) activeChapterRowRef.current = el
                  }}
                  className={`${styles.chapterRow} ${active ? styles.chapterRowActive : ''}`}
                  onClick={() => {
                    setPanel(null)
                    openChapter(c)
                  }}
                >
                  <span className={styles.chapterRowMain}>
                    <span className={styles.chapterRowNum}>Ch.{c.number}</span>
                    <span className={styles.chapterRowSub}>
                      {[c.title, c.group, c.externalUrl ? 'External' : null]
                        .filter(Boolean)
                        .join(' · ') || (c.publishedAt ? c.publishedAt.slice(0, 10) : '')}
                    </span>
                  </span>
                  {c.publishedAt && (
                    <span className={styles.chapterMeta}>{c.publishedAt.slice(0, 10)}</span>
                  )}
                </button>
              )
            })
          )}
        </div>
      </Modal>

      <Modal isOpen={panel === 'settings'} onClose={closePanel} width="md">
        {panelHeader('Reader settings')}
        <div className={styles.settingsPanel}>
          <Seg
            label="Reading direction"
            value={direction}
            options={[
              { value: 'ltr', label: '→ Left to right' },
              { value: 'rtl', label: '← Right to left' },
              { value: 'vertical', label: '↓ Top to bottom' },
            ]}
            onChange={(v) => setDirection(v as Direction)}
          />
          <Seg
            label="Page layout"
            value={layout}
            options={[
              { value: 'single', label: '▭ Single' },
              { value: 'double', label: '▭▭ Double' },
            ]}
            onChange={(v) => setLayout(v as PageLayout)}
          />
          <Seg
            label="Progress bar"
            value={progressPos}
            options={[
              { value: 'left', label: '← Left' },
              { value: 'top', label: '↑ Top' },
              { value: 'bottom', label: '↓ Bottom' },
              { value: 'right', label: 'Right →' },
              { value: 'none', label: 'Off' },
            ]}
            onChange={(v) => setProgressPos(v as ProgressPos)}
          />
          <Seg
            label="Slide effect (Page mode)"
            value={slide ? 'on' : 'off'}
            options={[
              { value: 'on', label: 'On' },
              { value: 'off', label: 'Off' },
            ]}
            onChange={(v) => setSlide(v === 'on')}
          />
          <Seg
            label="Preload images (Strip mode)"
            value={preloadAll ? 'all' : 'some'}
            options={[
              { value: 'some', label: 'Next few' },
              { value: 'all', label: 'All pages' },
            ]}
            onChange={(v) => setPreloadAll(v === 'all')}
          />
          <Seg
            label="Greyscale pages"
            value={greyscale ? 'on' : 'off'}
            options={[
              { value: 'on', label: 'On' },
              { value: 'off', label: 'Off' },
            ]}
            onChange={(v) => setGreyscale(v === 'on')}
          />
          <DimSlider value={dim} onCommit={setDim} />
        </div>
      </Modal>
    </div>
  )
}

export default MangaReader
