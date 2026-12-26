import { protectedProcedure, router } from '../index.js'
import { defineSchema, optNum, optStr, reqObj } from '../validation.js'
import type { TrpcContext } from '../context.js'
import { getDlsitePoster, getMangadexCover } from '../../lib/posters.js'

function cleanProxyThumb(value: unknown): string {
  let thumb = String(value || '')
  if (thumb.includes('/api/proxy') || thumb.includes('/api/image-proxy')) {
    const match = thumb.match(/url=([^&]+)/)
    if (match) {
      try {
        thumb = decodeURIComponent(match[1])
      } catch {
        return ''
      }
    }
  }
  if (!thumb.startsWith('https://')) return ''
  if (thumb.includes('localhost') || thumb.includes('127.0.0.1')) return ''
  return thumb
}

export type PresenceInput = {
  sessionId?: string
  title?: string
  thumbnail?: string
  thumbnails?: string[]
  isPlaying?: boolean
  isAdult?: boolean
  currentTime?: number
  duration?: number
  trackLabel?: string
  chapterLabel?: string
  episodeLabel?: string
  rjCode?: string
}

export const presenceInput = () =>
  defineSchema<PresenceInput, PresenceInput>((value) => {
    if (value === undefined || value === null) return {}
    const obj = reqObj(value)
    const out: PresenceInput = {}
    for (const key of [
      'sessionId',
      'title',
      'thumbnail',
      'trackLabel',
      'chapterLabel',
      'episodeLabel',
      'rjCode',
    ] as const) {
      const v = optStr(obj, key)
      if (v !== undefined) out[key] = v
    }
    const thumbs = obj.thumbnails
    if (Array.isArray(thumbs)) out.thumbnails = thumbs.map(String).filter(Boolean)
    if (typeof obj.isPlaying === 'boolean') out.isPlaying = obj.isPlaying
    if (typeof obj.isAdult === 'boolean') out.isAdult = obj.isAdult
    const currentTime = optNum(obj, 'currentTime')
    if (currentTime !== undefined) out.currentTime = currentTime
    const duration = optNum(obj, 'duration')
    if (duration !== undefined) out.duration = duration
    return out
  })

const pageStatusInput = () =>
  defineSchema<{ page?: string; sessionId?: string }, { page?: string; sessionId?: string }>(
    (value) => {
      if (value === undefined || value === null) return {}
      const obj = reqObj(value)
      const out: { page?: string; sessionId?: string } = {}
      const page = optStr(obj, 'page')
      if (page !== undefined) out.page = page
      const sessionId = optStr(obj, 'sessionId')
      if (sessionId !== undefined) out.sessionId = sessionId
      return out
    }
  )

const heartbeatInput = () =>
  defineSchema<{ sessionId?: string; bye?: boolean }, { sessionId?: string; bye?: boolean }>(
    (value) => {
      if (value === undefined || value === null) return {}
      const obj = reqObj(value)
      const out: { sessionId?: string; bye?: boolean } = {}
      const sessionId = optStr(obj, 'sessionId')
      if (sessionId !== undefined) out.sessionId = sessionId
      if (typeof obj.bye === 'boolean') out.bye = obj.bye
      return out
    }
  )

type PresenceKind = 'anime' | 'asmr' | 'manga' | 'tv' | 'music' | 'radio'

const PRESENCE_KIND: Record<
  PresenceKind,
  {
    provider: string
    labelField: 'trackLabel' | 'chapterLabel' | 'episodeLabel'
    fallbackTitle: string
    playingByDefault: boolean
    state: (label: string) => string
  }
> = {
  anime: {
    provider: 'Anime',
    labelField: 'episodeLabel',
    fallbackTitle: 'Anime',
    playingByDefault: true,
    state: (label) => label || 'Watching',
  },
  asmr: {
    provider: 'ASMR',
    labelField: 'trackLabel',
    fallbackTitle: 'ASMR',
    playingByDefault: false,
    state: () => '',
  },
  manga: {
    provider: 'Manga',
    labelField: 'chapterLabel',
    fallbackTitle: 'Manga',
    playingByDefault: true,
    state: (label) => (label ? `Reading ${label}` : 'Reading'),
  },
  tv: {
    provider: 'TV',
    labelField: 'episodeLabel',
    fallbackTitle: 'TV',
    playingByDefault: false,
    state: (label) => label || 'Movie',
  },
  music: {
    provider: 'Music',
    labelField: 'trackLabel',
    fallbackTitle: 'Music',
    playingByDefault: false,
    state: (label) => label || 'Music',
  },
  radio: {
    provider: 'Radio',
    labelField: 'trackLabel',
    fallbackTitle: 'Radio',
    playingByDefault: false,
    state: (label) => label || 'Radio',
  },
}

async function presenceThumbnails(
  input: PresenceInput,
  kind: PresenceKind
): Promise<{ thumb: string; thumbs?: string[] }> {
  const raw = input.thumbnail || ''
  if (kind === 'asmr') {
    let thumb = ''
    if (input.rjCode) {
      const dlsiteThumb = await getDlsitePoster(input.rjCode)
      if (dlsiteThumb) thumb = dlsiteThumb
    }
    if (!thumb) thumb = cleanProxyThumb(raw)
    return { thumb, thumbs: input.thumbnails?.filter(Boolean) }
  }
  if (kind === 'manga') {
    const thumb = cleanProxyThumb(raw)
    const thumbs = input.thumbnails?.map(cleanProxyThumb).filter(Boolean)
    if (!thumb && input.title) {
      const fallback = await getMangadexCover(input.title)
      if (fallback) return { thumb: fallback, thumbs: [fallback, ...(thumbs || [])] }
    }
    return { thumb, thumbs }
  }
  return { thumb: cleanProxyThumb(raw) }
}

type BridgedPresence = {
  sessionId: string | null
  title: string
  state: string
  isListening: boolean
  isPlaying: boolean
  isAdult: boolean
  currentTime: number
  duration: number
  image: string
  thumbnails: string[]
  updatedAt: number
}

type BridgedPage = {
  sessionId: string | null
  page: string
  updatedAt: number
}

const BRIDGE_TTL_MS = 40000
let bridgedPresence: BridgedPresence | null = null
let bridgedPage: BridgedPage | null = null

const isFresh = <T extends { updatedAt: number }>(p: T | null, now: number): T | null =>
  p && now - p.updatedAt < BRIDGE_TTL_MS ? p : null

export function recordBridgedPresence(p: Omit<BridgedPresence, 'updatedAt'>): void {
  bridgedPresence = { ...p, updatedAt: Date.now() }
  bridgedPage = null
}

export function recordBridgedPage(sessionId: string | undefined, page: string): void {
  bridgedPage = { sessionId: sessionId ?? null, page, updatedAt: Date.now() }
}

export function touchBridgedPresence(sessionId: string, bye = false): void {
  const now = Date.now()
  if (bridgedPresence?.sessionId === sessionId) {
    if (bye) bridgedPresence = null
    else bridgedPresence.updatedAt = now
  }
  if (bridgedPage?.sessionId === sessionId) {
    if (bye) bridgedPage = null
    else bridgedPage.updatedAt = now
  }
}

export function clearBridgedPresence(sessionId?: string): void {
  const matches = (s: string | null) => !sessionId || !s || s === sessionId
  if (bridgedPresence && matches(bridgedPresence.sessionId)) bridgedPresence = null
  if (bridgedPage && matches(bridgedPage.sessionId)) bridgedPage = null
}

export function getBridgedPresence(now = Date.now()): BridgedPresence | BridgedPage | null {
  return isFresh(bridgedPresence, now) ?? isFresh(bridgedPage, now)
}

async function sendPresence(
  service: TrpcContext['discordRPC'],
  input: PresenceInput,
  kind: PresenceKind
): Promise<void> {
  const conf = PRESENCE_KIND[kind]
  const label = input[conf.labelField] || ''
  const { thumb, thumbs } = await presenceThumbnails(input, kind)
  const timed = kind !== 'manga'
  const activity = {
    title: (input.title || conf.fallbackTitle).slice(0, 128),
    episode: label.slice(0, 64),
    totalEpisodes: '',
    stateLine: conf.state(label).slice(0, 118),
    currentTime: timed ? input.currentTime || 0 : 0,
    duration: timed ? input.duration || 0 : 0,
    thumbnail: thumb,
    thumbnails: thumbs,
    isPlaying: input.isPlaying === undefined ? conf.playingByDefault : input.isPlaying,
    providerName: conf.provider,
    sessionId: input.sessionId,
    isAdult: input.isAdult === true,
  }
  recordBridgedPresence({
    sessionId: input.sessionId ?? null,
    title: activity.title,
    state: activity.stateLine || (activity.episode ? `Episode ${activity.episode}` : ''),
    isListening: kind === 'asmr' || kind === 'music' || kind === 'radio',
    isPlaying: activity.isPlaying,
    isAdult: activity.isAdult,
    currentTime: activity.currentTime,
    duration: activity.duration,
    image: activity.thumbnail || thumbs?.[0] || '',
    thumbnails: thumbs ?? [],
  })
  if (!service.isServiceEnabled) return
  if (input.sessionId) service.heartbeat(input.sessionId)
  service.updatePresence(activity)
}

export const discordRouter = router({
  pageStatus: protectedProcedure.input(pageStatusInput()).mutation(async ({ ctx, input }) => {
    if (input.page) recordBridgedPage(input.sessionId, input.page)
    if (!input.page || !ctx.discordRPC.isServiceEnabled) {
      return { success: true }
    }
    ctx.discordRPC.setIdleStatus(input.page, input.sessionId)
    return { success: true }
  }),

  heartbeat: protectedProcedure.input(heartbeatInput()).mutation(async ({ ctx, input }) => {
    if (input.sessionId) touchBridgedPresence(input.sessionId, input.bye === true)
    if (!input.sessionId || !ctx.discordRPC.isServiceEnabled) {
      return { success: true }
    }
    if (input.bye) {
      ctx.discordRPC.removeHeartbeat(input.sessionId)
    } else {
      ctx.discordRPC.heartbeat(input.sessionId)
    }
    return { success: true }
  }),

  clear: protectedProcedure.input(heartbeatInput()).mutation(async ({ ctx, input }) => {
    clearBridgedPresence(input.sessionId)
    if (!ctx.discordRPC.isServiceEnabled) {
      return { success: true }
    }
    ctx.discordRPC.clearPresence(input.sessionId)
    return { success: true }
  }),

  presenceState: protectedProcedure.query(() => getBridgedPresence()),

  animePresence: protectedProcedure.input(presenceInput()).mutation(async ({ ctx, input }) => {
    await sendPresence(ctx.discordRPC, input, 'anime')
    return { success: true }
  }),

  asmrPresence: protectedProcedure.input(presenceInput()).mutation(async ({ ctx, input }) => {
    await sendPresence(ctx.discordRPC, input, 'asmr')
    return { success: true }
  }),

  mangaPresence: protectedProcedure.input(presenceInput()).mutation(async ({ ctx, input }) => {
    await sendPresence(ctx.discordRPC, input, 'manga')
    return { success: true }
  }),

  tvPresence: protectedProcedure.input(presenceInput()).mutation(async ({ ctx, input }) => {
    await sendPresence(ctx.discordRPC, input, 'tv')
    return { success: true }
  }),

  musicPresence: protectedProcedure.input(presenceInput()).mutation(async ({ ctx, input }) => {
    await sendPresence(ctx.discordRPC, input, 'music')
    return { success: true }
  }),

  radioPresence: protectedProcedure.input(presenceInput()).mutation(async ({ ctx, input }) => {
    await sendPresence(ctx.discordRPC, input, 'radio')
    return { success: true }
  }),
})
