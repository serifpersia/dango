import React, { useCallback, useEffect, useMemo, useRef, useState } from 'react'
import { useSearchParams } from 'react-router'
import { createPortal } from 'preact/compat'
import Icon from '../components/common/Icon'
import { trpcClient } from '../lib/trpc'
import { clearDiscordPresence } from '../lib/trpcBeacon'
import { sendDiscordPageStatus } from '../hooks/useDiscordRPC'
import { useTitlePreference, type TitlePreference } from '../contexts/TitlePreferenceContext'
import RadioPlayer from '../components/radio/RadioPlayer'
import {
  useListenMoe,
  useRadioSearch,
  useRadioStations,
  songArtist,
  type RadioStation,
} from '../hooks/useRadio'
import {
  useMusicBrowse,
  useMusicEpisodes,
  useMusicFilters,
  useMusicStreams,
  type MusicEpisodeDetail,
  type MusicEpisodes,
  type MusicFilterOption,
  type MusicFilters,
  type MusicShow,
  type MusicSource,
  type MusicSourceLink,
} from '../hooks/useMusic'
import MediaPlayerBar, { MediaPlayerButton } from '../components/player/MediaPlayerBar'
import playerBarStyles from '../components/player/MediaPlayerBar.module.css'
import asmrStyles from '../components/asmr/Asmr.module.css'
import pageStyles from '../components/common/page.module.css'
import styles from '../components/radio/Radio.module.css'
import musicStyles from './Music.module.css'

type Tab = 'radio' | 'anime'
type MusicMode = 'browse' | 'shuffle' | 'currentSeason'

const ENTITY_FALLBACK = [
  { value: 'anime', label: 'Anime' },
  { value: 'theme', label: 'Theme' },
  { value: 'artist', label: 'Artist' },
  { value: 'series', label: 'Series' },
  { value: 'studio', label: 'Studio' },
]

const FILTER_FALLBACKS: Record<string, string[]> = {
  anime: ['firstLetter', 'season', 'year', 'format', 'sort'],
  theme: ['firstLetter', 'type', 'sort'],
  artist: ['firstLetter', 'sort'],
  series: ['firstLetter', 'sort'],
  studio: ['firstLetter', 'sort'],
}

const EMPTY_FILTERS = { firstLetter: '', season: '', year: '', format: '', type: '', sort: '' }
type AnimeFilters = typeof EMPTY_FILTERS
type FilterKey = keyof AnimeFilters

function pickShowTitle(show: MusicShow, preference: TitlePreference): string {
  if (preference === 'englishName') return show.englishName || show.name
  if (preference === 'nativeName') return show.nativeName || show.name
  return show.name
}

function pickEpisodeSongTitle(item: MusicEpisodeDetail, preference: TitlePreference): string {
  if (preference === 'nativeName' && item.songNativeTitle) return item.songNativeTitle
  return item.songTitle || item.title || item.number
}

function pickEpisodeAnimeTitle(item: MusicEpisodeDetail, preference: TitlePreference): string {
  if (preference === 'englishName') return item.animeEnglishTitle || item.animeTitle || ''
  if (preference === 'nativeName') return item.animeNativeTitle || item.animeTitle || ''
  return item.animeTitle || ''
}

type MusicMediaType = 'video' | 'audio'

const MEDIA_TYPE_OPTIONS = [
  { value: 'video' as const, label: 'Video', icon: 'tv' as const },
  { value: 'audio' as const, label: 'Audio', icon: 'headphones' as const },
]

interface MusicLinkOption {
  sourceIndex: number
  linkIndex: number
  link: MusicSourceLink
}

function isAudioLink(link: MusicSourceLink): boolean {
  return /audio/i.test(link.resolutionStr)
}

function collectMediaLinks(sources: MusicSource[], audio: boolean): MusicLinkOption[] {
  return sources.flatMap((source, sourceIndex) =>
    (source.links ?? [])
      .map((link, linkIndex) => ({ sourceIndex, linkIndex, link }))
      .filter(({ link }) => isAudioLink(link) === audio)
  )
}

function versionLabel(sourceIndex: number, sourceName: string): string {
  const match = sourceName.match(/\bv(\d+)\b/i)
  return `Version ${match ? match[1] : sourceIndex + 1}`
}

interface SearchHeaderProps {
  queryInput: string
  onQueryInputChange: (value: string) => void
  onSubmit: (e: React.FormEvent) => void
  onClearQuery: () => void
  entities: MusicFilterOption[]
  entity: string
  onEntityChange: (value: string) => void
  anyActive: boolean
  onResetAll: () => void
  placeholder: string
}

const SearchHeader: React.FC<SearchHeaderProps> = ({
  queryInput,
  onQueryInputChange,
  onSubmit,
  onClearQuery,
  entities,
  entity,
  onEntityChange,
  anyActive,
  onResetAll,
  placeholder,
}) => (
  <div className={musicStyles.searchHeader}>
    <form className={musicStyles.searchPill} onSubmit={onSubmit}>
      <Icon name="search" size={18} />
      <input
        className={musicStyles.searchInput}
        value={queryInput}
        onChange={(e) => onQueryInputChange((e.target as HTMLInputElement).value)}
        placeholder={placeholder}
        aria-label="Search music"
      />
      {queryInput && (
        <button
          type="button"
          className={musicStyles.searchClear}
          onClick={onClearQuery}
          aria-label="Clear search"
        >
          <Icon name="times" size={14} />
        </button>
      )}
    </form>

    <div className={musicStyles.categoryPills} role="tablist" aria-label="Music categories">
      {anyActive && (
        <button
          type="button"
          className={musicStyles.resetPill}
          onClick={onResetAll}
          aria-label="Reset filters"
        >
          <Icon name="times" size={14} />
        </button>
      )}
      {entities.map((entry) => (
        <button
          key={entry.value}
          type="button"
          role="tab"
          aria-selected={entity === entry.value}
          className={`${musicStyles.categoryPill} ${entity === entry.value ? musicStyles.categoryPillActive : ''}`}
          onClick={() => onEntityChange(entry.value)}
        >
          {entry.label}
        </button>
      ))}
    </div>
  </div>
)

interface FilterPillProps {
  id: string
  label: string
  value: string
  options: MusicFilterOption[]
  onChange: (value: string) => void
}

const FilterPill: React.FC<FilterPillProps> = ({ id, label, value, options, onChange }) => {
  const withDefault = options.some((option) => option.value === '')
    ? options
    : [{ value: '', label: 'Any' }, ...options]
  return (
    <div className={musicStyles.filterField}>
      <label className={musicStyles.filterLabel} htmlFor={id}>
        {label}
      </label>
      <select
        id={id}
        className={musicStyles.filterSelect}
        value={value}
        onChange={(e) => onChange(e.currentTarget.value)}
      >
        {withDefault.map((option) => (
          <option key={option.value} value={option.value}>
            {option.label}
          </option>
        ))}
      </select>
    </div>
  )
}

interface FilterBarProps {
  filterKeys: string[]
  entity: string
  filters: AnimeFilters
  musicFilters?: MusicFilters
  onFilterChange: (key: FilterKey, value: string) => void
  onShuffle: () => void
  onCurrentSeason: () => void
}

const FilterBar: React.FC<FilterBarProps> = ({
  filterKeys,
  entity,
  filters,
  musicFilters,
  onFilterChange,
  onShuffle,
  onCurrentSeason,
}) => {
  const has = (key: string) => filterKeys.includes(key)
  const sortOptions: MusicFilterOption[] = [
    { value: '', label: 'Default' },
    ...(musicFilters?.sortOptions?.[entity] ?? []).filter((option) => option.value),
  ]
  const yearOptions = (musicFilters?.yearOptions ?? []).map((year) => ({
    value: String(year),
    label: String(year),
  }))
  const letters = (musicFilters?.firstLetterOptions ?? []).map((letter) => ({
    value: letter,
    label: letter,
  }))
  return (
    <div className={musicStyles.filterGrid}>
      {has('firstLetter') && (
        <FilterPill
          id="music-first-letter"
          label="First Letter"
          value={filters.firstLetter}
          options={letters}
          onChange={(value) => onFilterChange('firstLetter', value)}
        />
      )}
      {has('season') && (
        <FilterPill
          id="music-season"
          label="Season"
          value={filters.season}
          options={musicFilters?.seasonOptions ?? []}
          onChange={(value) => onFilterChange('season', value)}
        />
      )}
      {has('year') && (
        <FilterPill
          id="music-year"
          label="Year"
          value={filters.year}
          options={yearOptions}
          onChange={(value) => onFilterChange('year', value)}
        />
      )}
      {has('format') && (
        <FilterPill
          id="music-format"
          label="Format"
          value={filters.format}
          options={musicFilters?.formatOptions ?? []}
          onChange={(value) => onFilterChange('format', value)}
        />
      )}
      {has('type') && (
        <FilterPill
          id="music-type"
          label="Type"
          value={filters.type}
          options={musicFilters?.themeTypeOptions ?? []}
          onChange={(value) => onFilterChange('type', value)}
        />
      )}
      {has('sort') && (
        <FilterPill
          id="music-sort"
          label="Sort by"
          value={filters.sort}
          options={sortOptions}
          onChange={(value) => onFilterChange('sort', value)}
        />
      )}
      {(musicFilters?.supportsShuffle || musicFilters?.supportsCurrentSeason) && (
        <div className={musicStyles.filterField}>
          <span className={musicStyles.filterLabel}>Discover</span>
          <div className={musicStyles.discoverPills}>
            {musicFilters?.supportsShuffle && (
              <button type="button" className={musicStyles.actionPill} onClick={onShuffle}>
                Shuffle
              </button>
            )}
            {musicFilters?.supportsCurrentSeason && (
              <button type="button" className={musicStyles.actionPill} onClick={onCurrentSeason}>
                Current Season
              </button>
            )}
          </div>
        </div>
      )}
    </div>
  )
}

interface ResultCardProps {
  show: MusicShow
  title: string
  expanded: boolean
  count?: string
  onToggle: () => void
  children?: React.ReactNode
}

const ResultCard: React.FC<ResultCardProps> = ({
  show,
  title,
  expanded,
  count,
  onToggle,
  children,
}) => {
  const meta: { key: string; value: React.ReactNode; accent?: boolean }[] = []
  if (show.type) meta.push({ key: 'type', value: show.type })
  if (show.year) meta.push({ key: 'year', value: show.year, accent: true })
  if (count) meta.push({ key: 'count', value: count })
  return (
    <div className={musicStyles.resultCard}>
      <button
        type="button"
        className={musicStyles.resultHeader}
        onClick={onToggle}
        aria-expanded={expanded}
      >
        {show.thumbnail ? (
          <img
            src={show.thumbnail}
            alt=""
            className={musicStyles.resultThumb}
            loading="lazy"
            decoding="async"
            onError={(e) => {
              ;(e.target as HTMLImageElement).style.visibility = 'hidden'
            }}
          />
        ) : (
          <span className={musicStyles.resultThumbPlaceholder}>
            <Icon name="headphones" size={18} />
          </span>
        )}
        <span className={musicStyles.resultInfo}>
          <span className={musicStyles.resultTitle} title={title}>
            {title}
          </span>
          {meta.length > 0 && (
            <span className={musicStyles.resultMeta}>
              {meta.map((part, index) => (
                <React.Fragment key={part.key}>
                  {index > 0 && <span className={musicStyles.metaSep}>•</span>}
                  <span className={part.accent ? musicStyles.resultMetaAccent : undefined}>
                    {part.value}
                  </span>
                </React.Fragment>
              ))}
            </span>
          )}
        </span>
        <span className={musicStyles.resultChevron}>
          <Icon name={expanded ? 'chevron-up' : 'chevron-down'} size={16} />
        </span>
      </button>
      {expanded && <div className={musicStyles.resultDrawer}>{children}</div>}
    </div>
  )
}

interface ExpandedItemsTableProps {
  isLoading: boolean
  episodes?: MusicEpisodes
  activeEpisode: string | null
  onSelect: (episode: string) => void
  titlePreference: TitlePreference
}

const ExpandedItemsTable: React.FC<ExpandedItemsTableProps> = ({
  isLoading,
  episodes,
  activeEpisode,
  onSelect,
  titlePreference,
}) => {
  if (isLoading) return <p className={musicStyles.drawerMsg}>Loading tracks...</p>
  const details: MusicEpisodeDetail[] = episodes?.availableEpisodesDetail?.length
    ? episodes.availableEpisodesDetail
    : (episodes?.episodes ?? []).map((number) => ({ number }))
  if (details.length === 0) return <p className={musicStyles.drawerMsg}>No tracks found.</p>
  return (
    <>
      {episodes?.description && (
        <p className={musicStyles.drawerDescription}>{episodes.description}</p>
      )}
      <div className={musicStyles.table} role="table">
        <div className={`${musicStyles.tableRow} ${musicStyles.tableHead}`} role="row">
          <span className={musicStyles.colType} role="columnheader">
            Type
          </span>
          <span className={musicStyles.colTitle} role="columnheader">
            Title
          </span>
          <span className={musicStyles.colCount} role="columnheader">
            Episodes
          </span>
          <span className={musicStyles.colWarn} role="columnheader">
            Warnings
          </span>
          <span className={musicStyles.colSpecs} role="columnheader">
            Specs
          </span>
        </div>
        {details.map((item) => {
          const active = activeEpisode === item.number
          const typeLabel = item.slug || (item.type ? `${item.type}${item.sequence ?? ''}` : '-')
          const warnings: string[] = []
          if (item.nsfw) warnings.push('NSFW')
          const badges: string[] = []
          if (item.nc) badges.push('NC')
          if (item.source) badges.push(String(item.source).toUpperCase())
          if (item.lyrics) badges.push('LYRICS')
          return (
            <div
              key={item.number}
              className={`${musicStyles.tableRow} ${active ? musicStyles.tableRowActive : ''}`}
              role="row"
            >
              <span className={musicStyles.colType} role="cell">
                {typeLabel}
              </span>
              <span className={musicStyles.colTitle} role="cell">
                <button
                  type="button"
                  className={musicStyles.rowTitleBtn}
                  onClick={() => onSelect(item.number)}
                >
                  {pickEpisodeSongTitle(item, titlePreference)}
                </button>
              </span>
              <span className={musicStyles.colCount} role="cell">
                {item.episodes ? (
                  <>
                    <Icon name="play" size={9} />
                    <span>{item.episodes}</span>
                  </>
                ) : (
                  <span className={musicStyles.mutedDash}>-</span>
                )}
              </span>
              <span className={musicStyles.colWarn} role="cell">
                {warnings.length > 0 ? (
                  warnings.map((warning) => (
                    <span key={warning} className={musicStyles.warnPill}>
                      <span className={musicStyles.warnBadge}>!</span>
                      {warning}
                    </span>
                  ))
                ) : (
                  <span className={musicStyles.mutedDash}>-</span>
                )}
              </span>
              <span className={musicStyles.colSpecs} role="cell">
                {item.resolution ? (
                  <span className={musicStyles.resText}>{item.resolution}p</span>
                ) : null}
                {badges.map((badge) => (
                  <span key={badge} className={musicStyles.microBadge}>
                    {badge}
                  </span>
                ))}
                {!item.resolution && badges.length === 0 && (
                  <span className={musicStyles.mutedDash}>-</span>
                )}
              </span>
            </div>
          )
        })}
      </div>
    </>
  )
}

const Music: React.FC = () => {
  useEffect(() => {
    document.title = 'Music - dango'
  }, [])

  const [searchParams] = useSearchParams()
  const initialMusicQuery =
    searchParams.get('tab') === 'anime' ? (searchParams.get('q') ?? '').trim() : ''
  const [tab, setTab] = useState<Tab>(() =>
    searchParams.get('tab') === 'anime' ? 'anime' : 'radio'
  )
  const [queryInput, setQueryInput] = useState('')
  const [query, setQuery] = useState('')
  const [selected, setSelected] = useState<RadioStation | null>(null)
  const [playerExpanded, setPlayerExpanded] = useState(true)

  const { data: featuredData, isLoading: featuredLoading } = useRadioStations()
  const { data: searchData, isLoading: searchLoading } = useRadioSearch(query)
  const featured = useMemo(() => featuredData?.stations || [], [featuredData])
  const results = useMemo(() => searchData?.stations || [], [searchData])
  const queue = query ? results : featured
  const { nowPlaying, connected } = useListenMoe(selected?.gateway)

  const { data: musicFilters } = useMusicFilters()
  const { titlePreference } = useTitlePreference()
  const [entity, setEntity] = useState('anime')
  const [animeQueryInput, setAnimeQueryInput] = useState(initialMusicQuery)
  const [animeQuery, setAnimeQuery] = useState(initialMusicQuery)
  const [animePage, setAnimePage] = useState(1)
  const [filters, setFilters] = useState<AnimeFilters>(EMPTY_FILTERS)
  const [mode, setMode] = useState<MusicMode>('browse')
  const [nonce, setNonce] = useState(0)
  const [selectedShow, setSelectedShow] = useState<MusicShow | null>(null)
  const [episode, setEpisode] = useState<string | null>(null)
  const [playback, setPlayback] = useState<{ title: string; link: string } | null>(null)
  const [mediaType, setMediaType] = useState<MusicMediaType>(() => {
    const saved = localStorage.getItem('musicMediaType')
    return saved === 'audio' ? 'audio' : 'video'
  })
  const [selectedLink, setSelectedLink] = useState<{
    sourceIndex: number
    linkIndex: number
  } | null>(null)
  const [settingsOpen, setSettingsOpen] = useState(false)
  const [isPlaying, setIsPlaying] = useState(false)
  const [progress, setProgress] = useState(0)
  const [volume, setVolume] = useState(() => {
    const saved = parseFloat(localStorage.getItem('musicVolume') || '')
    return Number.isFinite(saved) ? Math.min(1, Math.max(0, saved)) : 1
  })
  const lastVolumeRef = useRef(1)
  const audioRef = useRef<HTMLVideoElement | null>(null)
  const upNextCurrentRef = useRef<HTMLButtonElement | null>(null)
  const musicSessionIdRef = useRef(Math.random().toString(36).substring(2))

  const year = filters.year ? Number(filters.year) : undefined
  const browse = useMusicBrowse({
    q: animeQuery || undefined,
    page: animePage,
    entity,
    firstLetter: filters.firstLetter || undefined,
    season: filters.season || undefined,
    year: mode === 'shuffle' ? undefined : year,
    format: filters.format || undefined,
    type: filters.type || undefined,
    sort: filters.sort || undefined,
    shuffle: mode === 'shuffle',
    currentSeason: mode === 'currentSeason',
    yearFrom: mode === 'shuffle' ? year : undefined,
    yearTo: mode === 'shuffle' ? year : undefined,
    nonce,
  })
  const episodesQuery = useMusicEpisodes(selectedShow?.id || null)
  const streamsQuery = useMusicStreams(selectedShow?.id || null, episode)

  const entities = musicFilters?.entities?.length ? musicFilters.entities : ENTITY_FALLBACK
  const filterKeys = musicFilters?.filters?.[entity] ?? FILTER_FALLBACKS[entity] ?? []
  const shows = browse.data?.shows ?? []
  const hasNext = browse.data?.hasNext ?? false
  const filtersActive = Object.values(filters).some(Boolean)
  const anyActive = Boolean(animeQueryInput || animeQuery || filtersActive || mode !== 'browse')
  const episodeDetails = episodesQuery.data?.availableEpisodesDetail ?? []
  const currentEpisodeIndex = episode
    ? episodeDetails.findIndex((item) => item.number === episode)
    : -1
  const currentDetail = currentEpisodeIndex >= 0 ? episodeDetails[currentEpisodeIndex] : undefined
  const streamSources = useMemo(() => streamsQuery.data?.sources ?? [], [streamsQuery.data])
  const hasVideoLinks = streamSources.some((source) =>
    (source.links ?? []).some((link) => !isAudioLink(link))
  )
  const hasAudioLinks = streamSources.some((source) =>
    (source.links ?? []).some((link) => isAudioLink(link))
  )
  const effectiveMediaType: MusicMediaType =
    mediaType === 'video' && !hasVideoLinks && hasAudioLinks
      ? 'audio'
      : mediaType === 'audio' && !hasAudioLinks && hasVideoLinks
        ? 'video'
        : mediaType
  const mediaLinks = useMemo(
    () => collectMediaLinks(streamSources, effectiveMediaType === 'audio'),
    [streamSources, effectiveMediaType]
  )
  const chosenLink =
    mediaLinks.find(
      (item) =>
        item.sourceIndex === selectedLink?.sourceIndex && item.linkIndex === selectedLink?.linkIndex
    ) ??
    mediaLinks.find((item) => !item.link.hls) ??
    mediaLinks[0]
  const playerEpisodes = episodeDetails
  const showVideo = effectiveMediaType === 'video' && Boolean(chosenLink)
  const currentTrackTitle =
    (currentDetail && titlePreference === 'nativeName' && currentDetail.songNativeTitle
      ? currentDetail.songNativeTitle
      : currentDetail?.songTitle) ||
    currentDetail?.title ||
    playback?.title ||
    ''
  const currentTypeLabel =
    currentDetail?.slug ||
    (currentDetail?.type ? `${currentDetail.type}${currentDetail.sequence ?? ''}` : '')
  const currentSeriesTitle =
    (currentDetail ? pickEpisodeAnimeTitle(currentDetail, titlePreference) : '') ||
    (selectedShow ? pickShowTitle(selectedShow, titlePreference) : '')
  const currentPresenceState =
    currentTypeLabel && currentSeriesTitle
      ? `${currentTypeLabel} from ${currentSeriesTitle}`
      : currentTypeLabel || currentSeriesTitle
  const currentMetaText =
    currentTypeLabel && currentSeriesTitle
      ? `- ${currentTypeLabel} from`
      : currentTypeLabel
        ? `- ${currentTypeLabel}`
        : currentSeriesTitle
          ? 'from'
          : ''
  const currentArtists = currentDetail?.artists ?? []

  const sendMusicPresence = useCallback(
    (playing: boolean) => {
      if (!playback || !currentTrackTitle) return
      const audio = audioRef.current
      const sessionId = musicSessionIdRef.current
      trpcClient.discord.musicPresence
        .mutate({
          title: currentTrackTitle,
          trackLabel: currentPresenceState || 'Music',
          isPlaying: playing,
          thumbnail: selectedShow?.thumbnail || '',
          currentTime: audio?.currentTime ?? 0,
          duration: audio && Number.isFinite(audio.duration) ? audio.duration : 0,
          sessionId,
        })
        .catch(() => {})
      trpcClient.discord.heartbeat.mutate({ sessionId }).catch(() => {})
    },
    [playback, currentTrackTitle, currentPresenceState, selectedShow?.thumbnail]
  )

  useEffect(() => {
    if (tab !== 'anime' || !playback) return
    sendMusicPresence(isPlaying)
  }, [sendMusicPresence, isPlaying, playback, tab])

  useEffect(() => {
    if (tab !== 'anime' || !isPlaying || !playback) return
    const id = window.setInterval(() => sendMusicPresence(true), 15000)
    return () => window.clearInterval(id)
  }, [sendMusicPresence, isPlaying, playback, tab])

  useEffect(() => {
    if (tab === 'anime' && !playback) {
      sendDiscordPageStatus('music-anime')
    } else if (tab === 'radio' && !selected) {
      sendDiscordPageStatus('music-radio')
    }
  }, [tab, playback, selected])

  useEffect(() => {
    if (tab === 'anime' && playback) return
    clearDiscordPresence(musicSessionIdRef.current)
  }, [tab, playback])

  useEffect(() => {
    const sid = musicSessionIdRef.current
    const clearPresence = () => clearDiscordPresence(sid)
    const handlePageHide = () => clearPresence()
    const handleVisibility = () => {
      if (document.visibilityState === 'hidden') clearPresence()
    }
    window.addEventListener('pagehide', handlePageHide)
    window.addEventListener('beforeunload', handlePageHide)
    document.addEventListener('visibilitychange', handleVisibility)
    return () => {
      window.removeEventListener('pagehide', handlePageHide)
      window.removeEventListener('beforeunload', handlePageHide)
      document.removeEventListener('visibilitychange', handleVisibility)
      clearPresence()
    }
  }, [])

  useEffect(() => {
    if (!selectedShow || episode || !episodesQuery.data) return
    const list = episodesQuery.data.episodes ?? []
    if (list.length === 1) {
      setEpisode(list[0])
      setPlayerExpanded(true)
    }
  }, [episodesQuery.data, selectedShow, episode])

  useEffect(() => {
    setSelectedLink(null)
    setSettingsOpen(false)
  }, [episode, selectedShow?.id, selectedShow?._id, selectedShow?.name])

  useEffect(() => {
    localStorage.setItem('musicMediaType', mediaType)
  }, [mediaType])

  useEffect(() => {
    if (tab === 'anime' && playback && playerExpanded) {
      document.body.classList.add('music-player-open')
      return () => document.body.classList.remove('music-player-open')
    }
  }, [tab, playback, playerExpanded])

  useEffect(() => {
    if (!playback || !playerExpanded) return
    upNextCurrentRef.current?.scrollIntoView({ block: 'nearest' })
  }, [episode, playback, playerExpanded])

  useEffect(() => {
    if (!episode || !streamsQuery.data) return
    if (!chosenLink) {
      setPlayback(null)
      return
    }
    const detail = episodesQuery.data?.availableEpisodesDetail?.find(
      (item) => item.number === episode
    )
    setPlayback({
      title: detail?.title || selectedShow?.name || episode,
      link: chosenLink.link.link,
    })
  }, [streamsQuery.data, episodesQuery.data, episode, selectedShow, chosenLink])

  useEffect(() => {
    const audio = audioRef.current
    if (!audio) return
    if (tab !== 'anime') {
      audio.pause()
      return
    }
    if (!playback?.link) {
      audio.pause()
      audio.removeAttribute('src')
      setIsPlaying(false)
      return
    }
    setProgress(0)
    audio.src = playback.link
    audio.load()
    audio
      .play()
      .then(() => setIsPlaying(true))
      .catch(() => setIsPlaying(false))
  }, [playback?.link, tab])

  useEffect(() => {
    if (volume > 0) lastVolumeRef.current = volume
    localStorage.setItem('musicVolume', String(volume))
    const audio = audioRef.current
    if (audio) audio.volume = volume
  }, [volume, tab])

  useEffect(() => {
    if (tab !== 'anime') audioRef.current?.pause()
  }, [tab])

  useEffect(
    () => () => {
      audioRef.current?.pause()
    },
    []
  )

  const playStation = (station: RadioStation) => {
    setSelected(station)
    setPlayerExpanded(true)
  }

  const stepStation = (delta: number) => {
    const list = queue.length > 0 ? queue : featured
    if (list.length === 0 || !selected) return
    const idx = list.findIndex((s) => s.id === selected.id)
    setSelected(nextFrom(list, idx, delta))
  }

  const renderRow = (station: RadioStation) => {
    const isActive = selected?.id === station.id
    const liveSong =
      isActive && nowPlaying.song
        ? `${songArtist(nowPlaying.song)} - ${nowPlaying.song.title}`
        : null
    const sub = [station.codec, station.bitrate ? `${station.bitrate}k` : '', station.tags]
      .filter(Boolean)
      .join(' - ')
    return (
      <button
        key={station.id}
        className={`${styles.stationRow} ${isActive ? styles.stationRowActive : ''}`}
        onClick={() => playStation(station)}
      >
        {station.favicon ? (
          <img
            src={station.favicon}
            alt=""
            className={styles.stationThumb}
            loading="lazy"
            decoding="async"
            onError={(e) => {
              ;(e.target as HTMLImageElement).style.display = 'none'
            }}
          />
        ) : (
          <span className={styles.stationThumbPlaceholder}>
            <Icon name="broadcast-tower" />
          </span>
        )}
        <span className={styles.stationMeta}>
          <span className={styles.stationName}>{station.name}</span>
          {sub && <span className={styles.stationSub}>{sub}</span>}
        </span>
        {liveSong && <span className={styles.stationNowPlaying}>{liveSong}</span>}
      </button>
    )
  }

  const changeEntity = (next: string) => {
    setEntity(next)
    setFilters(EMPTY_FILTERS)
    setAnimePage(1)
    setMode('browse')
    setSelectedShow(null)
    setEpisode(null)
  }

  const updateFilter = (key: FilterKey, value: string) => {
    setFilters((prev) => ({ ...prev, [key]: value }))
    setAnimePage(1)
    setMode('browse')
  }

  const submitAnimeSearch = (e: React.FormEvent) => {
    e.preventDefault()
    setAnimeQuery(animeQueryInput.trim())
    setAnimePage(1)
    setMode('browse')
  }

  const clearAnimeSearch = () => {
    setAnimeQueryInput('')
    setAnimeQuery('')
    setAnimePage(1)
    setMode('browse')
  }

  const resetAll = () => {
    setAnimeQueryInput('')
    setAnimeQuery('')
    setFilters(EMPTY_FILTERS)
    setAnimePage(1)
    setMode('browse')
    setSelectedShow(null)
    setEpisode(null)
  }

  const shuffle = () => {
    setMode('shuffle')
    setAnimePage(1)
    setNonce((n) => n + 1)
    setSelectedShow(null)
    setEpisode(null)
  }

  const currentSeason = () => {
    setEntity('anime')
    setFilters(EMPTY_FILTERS)
    setMode('currentSeason')
    setAnimePage(1)
    setNonce((n) => n + 1)
    setSelectedShow(null)
    setEpisode(null)
  }

  const toggleShow = (show: MusicShow) => {
    const id = show.id || show._id || show.name
    const selectedId = selectedShow?.id || selectedShow?._id || selectedShow?.name
    if (id === selectedId) {
      setSelectedShow(null)
      setEpisode(null)
      return
    }
    setSelectedShow(show)
    setEpisode(null)
  }

  const togglePlayback = () => {
    const audio = audioRef.current
    if (!audio || !playback) return
    if (audio.paused) {
      audio
        .play()
        .then(() => setIsPlaying(true))
        .catch(() => setIsPlaying(false))
    } else {
      audio.pause()
    }
  }

  const seekTo = (ratio: number) => {
    const audio = audioRef.current
    if (!audio || !Number.isFinite(audio.duration) || audio.duration <= 0) return
    const clamped = Math.min(1, Math.max(0, ratio))
    audio.currentTime = clamped * audio.duration
    setProgress(clamped)
    if (tab === 'anime' && !audio.paused) sendMusicPresence(true)
  }

  const seekBy = (seconds: number) => {
    const audio = audioRef.current
    if (!audio || !Number.isFinite(audio.duration) || audio.duration <= 0) return
    const next = Math.min(audio.duration, Math.max(0, audio.currentTime + seconds))
    audio.currentTime = next
    setProgress(next / audio.duration)
    if (tab === 'anime' && !audio.paused) sendMusicPresence(true)
  }

  const changeVolume = (value: number) => {
    setVolume(Math.min(1, Math.max(0, value)))
  }

  const toggleMute = () => {
    if (volume > 0) setVolume(0)
    else setVolume(lastVolumeRef.current || 1)
  }

  const selectEpisode = (number: string) => {
    setEpisode(number)
    setPlayerExpanded(true)
  }

  const stepEpisode = (delta: number) => {
    if (currentEpisodeIndex < 0) return
    const next = episodeDetails[currentEpisodeIndex + delta]
    if (next) setEpisode(next.number)
  }

  const closePlayer = () => {
    clearDiscordPresence(musicSessionIdRef.current)
    setPlayback(null)
    setProgress(0)
    setSettingsOpen(false)
    setSelectedLink(null)
    setEpisode(null)
    setSelectedShow(null)
  }

  return (
    <div
      className={`${pageStyles.page} ${selected || (tab === 'anime' && playback) ? pageStyles.pageWithPlayer : ''}`}
    >
      <div className={pageStyles.header}>
        <h1 className={pageStyles.pageTitle}>
          <Icon name="headphones" /> Music
        </h1>
        <div className={musicStyles.tabs}>
          <button
            type="button"
            className={`${musicStyles.tab} ${tab === 'radio' ? musicStyles.tabActive : ''}`}
            onClick={() => setTab('radio')}
          >
            Radio
          </button>
          <button
            type="button"
            className={`${musicStyles.tab} ${tab === 'anime' ? musicStyles.tabActive : ''}`}
            onClick={() => setTab('anime')}
          >
            Anime OP/EDs
          </button>
        </div>
      </div>

      {tab === 'anime' ? (
        <>
          <h2 className={musicStyles.searchTitle}>Search</h2>

          <SearchHeader
            queryInput={animeQueryInput}
            onQueryInputChange={setAnimeQueryInput}
            onSubmit={submitAnimeSearch}
            onClearQuery={clearAnimeSearch}
            entities={entities}
            entity={entity}
            onEntityChange={changeEntity}
            anyActive={anyActive}
            onResetAll={resetAll}
            placeholder={`Search ${entity}...`}
          />

          <FilterBar
            filterKeys={filterKeys}
            entity={entity}
            filters={filters}
            musicFilters={musicFilters}
            onFilterChange={updateFilter}
            onShuffle={shuffle}
            onCurrentSeason={currentSeason}
          />

          {browse.isError ? (
            <p className={asmrStyles.statusMsg}>Failed to load music.</p>
          ) : browse.isLoading ? (
            <p className={asmrStyles.statusMsg}>Searching...</p>
          ) : shows.length === 0 ? (
            <p className={asmrStyles.statusMsg}>No results found.</p>
          ) : (
            <div className={musicStyles.results}>
              {shows.map((show) => {
                const id = show.id || show._id || show.name
                const selectedId = selectedShow?.id || selectedShow?._id || selectedShow?.name
                const expanded = selectedId === id
                const details = expanded ? episodesQuery.data?.availableEpisodesDetail : undefined
                const count = details ? `${details.length} tracks` : undefined
                return (
                  <ResultCard
                    key={id}
                    show={show}
                    title={pickShowTitle(show, titlePreference)}
                    expanded={expanded}
                    count={count}
                    onToggle={() => toggleShow(show)}
                  >
                    <ExpandedItemsTable
                      titlePreference={titlePreference}
                      isLoading={
                        expanded &&
                        (episodesQuery.isLoading ||
                          (episodesQuery.isFetching && !episodesQuery.data))
                      }
                      episodes={expanded ? episodesQuery.data : undefined}
                      activeEpisode={expanded ? episode : null}
                      onSelect={selectEpisode}
                    />
                  </ResultCard>
                )
              })}
            </div>
          )}

          {(animePage > 1 || hasNext) && (
            <div className={musicStyles.pagination}>
              <button
                type="button"
                className={musicStyles.pagerBtn}
                disabled={animePage <= 1}
                onClick={() => setAnimePage((page) => Math.max(1, page - 1))}
              >
                Previous
              </button>
              <span className={musicStyles.pagerInfo}>Page {animePage}</span>
              <button
                type="button"
                className={musicStyles.pagerBtn}
                disabled={!hasNext}
                onClick={() => setAnimePage((page) => page + 1)}
              >
                Next
              </button>
            </div>
          )}

          {playback &&
            createPortal(
              <>
                <div
                  className={`${musicStyles.playerOverlay} ${playerExpanded ? '' : musicStyles.playerOverlayHidden}`}
                  aria-hidden={!playerExpanded}
                >
                  <div className={musicStyles.playerStage}>
                    {!showVideo && (
                      <>
                        {selectedShow?.thumbnail && (
                          <div
                            className={musicStyles.stageBackdrop}
                            style={{ backgroundImage: `url(${selectedShow.thumbnail})` }}
                          />
                        )}
                        <div className={musicStyles.stageArt}>
                          {selectedShow?.thumbnail ? (
                            <img
                              className={musicStyles.stageArtImage}
                              src={selectedShow.thumbnail}
                              alt=""
                            />
                          ) : (
                            <span className={musicStyles.stageArtPlaceholder}>
                              <Icon name="headphones" size={64} />
                            </span>
                          )}
                        </div>
                      </>
                    )}
                    <video
                      ref={audioRef}
                      className={`${musicStyles.stageVideo} ${showVideo ? musicStyles.stageVideoVisible : ''}`}
                      playsInline
                      onPlay={() => setIsPlaying(true)}
                      onPause={() => setIsPlaying(false)}
                      onEnded={() => setIsPlaying(false)}
                      onTimeUpdate={(e) => {
                        const video = e.currentTarget as HTMLVideoElement
                        if (Number.isFinite(video.duration) && video.duration > 0) {
                          setProgress(video.currentTime / video.duration)
                        }
                      }}
                    />
                    <button
                      type="button"
                      className={musicStyles.stageSettingsBtn}
                      onClick={() => setSettingsOpen((open) => !open)}
                      aria-label="Player settings"
                      aria-expanded={settingsOpen}
                    >
                      <Icon name="cog" />
                    </button>
                    {settingsOpen && (
                      <>
                        <div
                          className={musicStyles.settingsBackdrop}
                          onClick={() => setSettingsOpen(false)}
                        />
                        <div
                          className={musicStyles.settingsPanel}
                          role="dialog"
                          aria-label="Player settings"
                        >
                          <div className={musicStyles.settingsGroup}>
                            <div className={musicStyles.settingsGroupTitle}>Media type</div>
                            {MEDIA_TYPE_OPTIONS.map((option) => {
                              const active = effectiveMediaType === option.value
                              const disabled =
                                option.value === 'video' ? !hasVideoLinks : !hasAudioLinks
                              return (
                                <button
                                  key={option.value}
                                  type="button"
                                  className={`${musicStyles.settingsOption} ${active ? musicStyles.settingsOptionActive : ''}`}
                                  disabled={disabled}
                                  onClick={() => {
                                    setMediaType(option.value)
                                    setSelectedLink(null)
                                  }}
                                >
                                  <span className={musicStyles.settingsCheck}>
                                    {active && <Icon name="check" size={14} />}
                                  </span>
                                  <Icon name={option.icon} size={16} />
                                  <span>{option.label}</span>
                                </button>
                              )
                            })}
                          </div>
                          {mediaLinks.length === 0 ? (
                            <div className={musicStyles.settingsEmpty}>
                              {streamsQuery.isLoading
                                ? 'Loading sources...'
                                : 'No sources available.'}
                            </div>
                          ) : (
                            Array.from(new Set(mediaLinks.map((item) => item.sourceIndex))).map(
                              (sourceIndex) => {
                                const sourceName = streamSources[sourceIndex]?.sourceName || ''
                                return (
                                  <div key={sourceIndex} className={musicStyles.settingsGroup}>
                                    <div className={musicStyles.settingsGroupTitle}>
                                      {versionLabel(sourceIndex, sourceName)}
                                    </div>
                                    {mediaLinks
                                      .filter((item) => item.sourceIndex === sourceIndex)
                                      .map((item) => {
                                        const active =
                                          chosenLink?.sourceIndex === item.sourceIndex &&
                                          chosenLink?.linkIndex === item.linkIndex
                                        return (
                                          <button
                                            key={`${item.sourceIndex}-${item.linkIndex}`}
                                            type="button"
                                            className={`${musicStyles.settingsOption} ${active ? musicStyles.settingsOptionActive : ''}`}
                                            onClick={() =>
                                              setSelectedLink({
                                                sourceIndex: item.sourceIndex,
                                                linkIndex: item.linkIndex,
                                              })
                                            }
                                          >
                                            <span className={musicStyles.settingsCheck}>
                                              {active && <Icon name="check" size={14} />}
                                            </span>
                                            <span>{item.link.resolutionStr || 'Default'}</span>
                                          </button>
                                        )
                                      })}
                                  </div>
                                )
                              }
                            )
                          )}
                        </div>
                      </>
                    )}
                  </div>

                  <aside className={musicStyles.upNextPanel} aria-label="Up next">
                    <h2 className={musicStyles.upNextHeader}>Next Up</h2>
                    {playerEpisodes.length === 0 ? (
                      <p className={musicStyles.upNextEmpty}>No tracks.</p>
                    ) : (
                      <div className={musicStyles.upNextList}>
                        {playerEpisodes.map((item) => {
                          const typeLabel =
                            item.slug || (item.type ? `${item.type}${item.sequence ?? ''}` : '')
                          const meta =
                            [typeLabel, item.artists?.join(', ')].filter(Boolean).join(' - ') ||
                            item.number
                          const active = item.number === episode
                          return (
                            <button
                              key={item.number}
                              ref={active ? upNextCurrentRef : undefined}
                              type="button"
                              className={`${musicStyles.upNextItem} ${active ? musicStyles.upNextItemActive : ''}`}
                              aria-current={active ? 'true' : undefined}
                              onClick={() => selectEpisode(item.number)}
                            >
                              {selectedShow?.thumbnail ? (
                                <img
                                  className={musicStyles.upNextThumb}
                                  src={selectedShow.thumbnail}
                                  alt=""
                                  loading="lazy"
                                />
                              ) : (
                                <span className={musicStyles.upNextThumbPlaceholder}>
                                  <Icon name="headphones" />
                                </span>
                              )}
                              <span className={musicStyles.upNextText}>
                                <span className={musicStyles.upNextTitle}>
                                  {pickEpisodeSongTitle(item, titlePreference)}
                                </span>
                                <span className={musicStyles.upNextMeta}>{meta}</span>
                              </span>
                            </button>
                          )
                        })}
                      </div>
                    )}
                  </aside>
                </div>

                <MediaPlayerBar
                  label="Music player"
                  leading={
                    <MediaPlayerButton
                      label={playerExpanded ? 'Collapse player' : 'Expand player'}
                      onClick={() => setPlayerExpanded((expanded) => !expanded)}
                    >
                      <Icon name={playerExpanded ? 'chevron-down' : 'chevron-up'} />
                    </MediaPlayerButton>
                  }
                  title={currentTrackTitle}
                  meta={currentMetaText || undefined}
                  series={currentSeriesTitle || undefined}
                  subtitle={
                    currentArtists.length > 0 ? (
                      <>
                        Performed by{' '}
                        <span className={playerBarStyles.playerArtist}>
                          {currentArtists.join(', ')}
                        </span>
                      </>
                    ) : undefined
                  }
                  progress={progress}
                  onSeek={seekTo}
                  isPlaying={isPlaying}
                  onTogglePlay={togglePlayback}
                  canPrev={currentEpisodeIndex > 0}
                  canNext={
                    currentEpisodeIndex >= 0 && currentEpisodeIndex < episodeDetails.length - 1
                  }
                  onPrev={() => stepEpisode(-1)}
                  onNext={() => stepEpisode(1)}
                  onSeekBy={seekBy}
                  volume={{
                    value: volume,
                    muted: volume === 0,
                    onChange: changeVolume,
                    onToggleMute: toggleMute,
                  }}
                  actions={
                    <MediaPlayerButton label="Close player" onClick={closePlayer}>
                      <Icon name="times" />
                    </MediaPlayerButton>
                  }
                />
              </>,
              document.body
            )}
        </>
      ) : (
        <>
          <form
            className={pageStyles.searchForm}
            onSubmit={(e) => {
              e.preventDefault()
              setQuery(queryInput)
            }}
          >
            <input
              className={pageStyles.searchInput}
              value={queryInput}
              onChange={(e) => setQueryInput((e.target as HTMLInputElement).value)}
              placeholder="Search stations (anime, j-pop, k-pop...)"
              aria-label="Search radio stations"
            />
            <button className={pageStyles.searchBtn} type="submit" aria-label="Search">
              <Icon name="search" />
            </button>
          </form>

          {query ? (
            <>
              <h2 className={styles.sectionTitle}>Results for "{query}"</h2>
              {searchLoading ? (
                <p className={asmrStyles.statusMsg}>Searching...</p>
              ) : results.length === 0 ? (
                <p className={asmrStyles.statusMsg}>No stations found.</p>
              ) : (
                <div className={styles.stationList}>{results.map(renderRow)}</div>
              )}
            </>
          ) : (
            <>
              <h2 className={styles.sectionTitle}>Featured</h2>
              {featuredLoading ? (
                <p className={asmrStyles.statusMsg}>Loading...</p>
              ) : (
                <div className={styles.stationList}>{featured.map(renderRow)}</div>
              )}
            </>
          )}

          {selected && (
            <RadioPlayer
              station={selected}
              nowPlaying={nowPlaying}
              connected={connected}
              expanded={playerExpanded}
              onStationStep={stepStation}
              onExpandedChange={setPlayerExpanded}
              onClose={() => setSelected(null)}
            />
          )}
        </>
      )}
    </div>
  )
}

function nextFrom<T>(list: T[], idx: number, delta: number): T {
  return list[(idx < 0 ? 0 : idx + delta + list.length) % list.length]
}

export default Music
