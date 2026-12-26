import fs from 'fs'
import path from 'path'
import crypto from 'crypto'
import { execFileSync } from 'node:child_process'
import { fileURLToPath, pathToFileURL } from 'url'
import * as cheerio from 'cheerio'
import { gotScraping } from 'got-scraping'
import { AppCache } from '../utils/cache.utils.js'
import logger from '../logger.js'
import { CONFIG, INSTALL_CONFIG } from '../config.js'
import { requestContext } from '../utils/request-context.js'
import { sanitizeCfClearance, buildCfClearanceCookie } from '../utils/cookie.utils.js'
import { decodeMaybeGzip, parseJsonBody } from '../utils/http.utils.js'
import { buildQueryVariants, pickBestMatch } from './title-matching.js'
import { anilistRequest, parseMalId, searchAnilistByTitle } from '../lib/anilist/index.js'
import type { AnilistResponse } from '../lib/anilist/index.js'
import { kitsuMetaByAnilistId } from '../lib/kitsu/index.js'
import type { Provider } from './provider.interface.js'
import type { MangaProvider } from './manga/manga.types.js'
import type { TvProvider } from './tv.types.js'
import { isJasmrApi, type JasmrApi } from './asmr/asmr.types.js'
import { isMusicApi, type MusicApi } from './music/music.types.js'
import { getTmdbKey, TMDB_BASE, TMDB_IMAGE } from '../lib/tmdb.js'
import {
  parseRegistry,
  meetsMinDango,
  resolveAuthSpec,
  type BrowseFacets,
  type ProviderCatalogItem,
  type RemoteProviderEntry,
  type RemoteProxyRule,
  type RemoteRegistry,
} from './remote-types.js'

export interface RemoteLoadResult {
  registryLoaded: boolean
  providers: Record<string, Provider>
  mangaProviders: Record<string, MangaProvider>
  tvProviders: Record<string, TvProvider>
  asmrProviders: Record<string, JasmrApi>
  musicProviders: Record<string, MusicApi>
  catalog: ProviderCatalogItem[]
  proxyRules: RemoteProxyRule[]
}

interface LoadOptions {
  cache: AppCache
  registryUrl?: string
  registryUrls?: string[]
  enabledProviders?: string[]
  allowUnsigned?: boolean
}

const FETCH_TIMEOUT_MS = 15000
const DANGO_VERSION: string = JSON.parse(
  fs.readFileSync(path.join(INSTALL_CONFIG.PACKAGE_ROOT, 'package.json'), 'utf8')
).version

async function writeAtomically(filePath: string, bytes: Buffer | string): Promise<void> {
  const temporary = `${filePath}.${crypto.randomUUID()}.tmp`
  try {
    await fs.promises.writeFile(temporary, bytes)
    await fs.promises.rename(temporary, filePath)
  } finally {
    await fs.promises.rm(temporary, { force: true })
  }
}

const GENERIC_UA =
  'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/124.0.0.0 Safari/537.36'

function withTimeout<T>(p: Promise<T>, ms: number, label: string): Promise<T> {
  let timer: ReturnType<typeof setTimeout>
  const timeout = new Promise<never>((_, reject) => {
    timer = setTimeout(() => reject(new Error(`${label} timed out after ${ms}ms`)), ms)
  })
  return Promise.race([p, timeout]).finally(() => clearTimeout(timer))
}

function isHttp(url: string): boolean {
  return /^https?:\/\//i.test(url)
}

function stripFilePrefix(p: string): string {
  if (p.startsWith('file://')) {
    return fileURLToPath(p)
  }
  return p
}

function looksLikePath(p: string): boolean {
  if (isHttp(p) || p.startsWith('file://')) return false
  return p.includes('/') || p.includes('\\') || p.endsWith('.json')
}

async function readManifestBytes(registryUrl: string): Promise<Buffer> {
  if (isHttp(registryUrl)) {
    const res = await withTimeout(
      fetch(registryUrl, { headers: { 'User-Agent': GENERIC_UA, Accept: 'application/json' } }),
      FETCH_TIMEOUT_MS,
      'registry fetch'
    )
    if (!res.ok) throw new Error(`registry HTTP ${res.status}: ${registryUrl}`)
    return decodeMaybeGzip(Buffer.from(await res.arrayBuffer()))
  }
  const filePath = path.resolve(stripFilePrefix(registryUrl))
  return await fs.promises.readFile(filePath)
}

async function readModuleBytes(entryUrl: string): Promise<Buffer> {
  if (isHttp(entryUrl)) {
    const res = await withTimeout(
      fetch(entryUrl, { headers: { 'User-Agent': GENERIC_UA, Accept: 'text/javascript,*/*' } }),
      FETCH_TIMEOUT_MS,
      'provider fetch'
    )
    if (!res.ok) throw new Error(`provider HTTP ${res.status}: ${entryUrl}`)
    return decodeMaybeGzip(Buffer.from(await res.arrayBuffer()))
  }
  const filePath = path.resolve(stripFilePrefix(entryUrl))
  return await fs.promises.readFile(filePath)
}

function resolveEntryUrl(entry: string | undefined, registryUrl: string): string {
  const e = (entry ?? '').trim()
  if (isHttp(e) || e.startsWith('file://')) return e
  if (isHttp(registryUrl)) return new URL(e, registryUrl).href
  const baseDir = path.dirname(path.resolve(stripFilePrefix(registryUrl)))
  return path.resolve(baseDir, e)
}

function sha256Hex(data: Buffer): string {
  return crypto.createHash('sha256').update(data).digest('hex')
}

function aes256CbcDecryptJson(b64url: string, keyUtf8: string, ivUtf8: string): unknown | null {
  let encrypted: Buffer
  try {
    encrypted = Buffer.from(b64url, 'base64url')
  } catch {
    return null
  }
  if (!encrypted.length || encrypted.length % 16 !== 0) return null
  try {
    const key = Buffer.alloc(32)
    Buffer.from(keyUtf8).copy(key)
    const decipher = crypto.createDecipheriv('aes-256-cbc', key, Buffer.from(ivUtf8))
    const decrypted = Buffer.concat([decipher.update(encrypted), decipher.final()])
    return JSON.parse(decrypted.toString('utf8')) as unknown
  } catch {
    return null
  }
}

function curlRaw(
  url: string,
  headers?: Record<string, string>
): { status: number; body: string } | null {
  const args = [
    '-sSL',
    '-A',
    GENERIC_UA,
    ...Object.entries(headers ?? {}).flatMap(([k, v]) => ['-H', `${k}: ${v}`]),
    '--max-time',
    '15',
    '-w',
    '\n__HTTP_STATUS__%{http_code}',
    '--',
    url,
  ]
  let out: string
  try {
    out = execFileSync('curl', args, { encoding: 'utf-8', maxBuffer: 10 * 1024 * 1024 })
  } catch {
    return null
  }
  const m = out.match(/__HTTP_STATUS__(\d+)\s*$/)
  const status = m ? parseInt(m[1], 10) : 0
  return { status, body: m && m.index !== undefined ? out.slice(0, m.index) : out }
}

function headerGenOptionsForUa(headers: Record<string, unknown> | undefined) {
  if (!headers) return undefined
  const uaEntry = Object.entries(headers).find(([k]) => k.toLowerCase() === 'user-agent')
  const ua = uaEntry?.[1]
  if (typeof ua !== 'string' || !ua) return undefined
  const browser = /firefox\//i.test(ua)
    ? 'firefox'
    : /\bedg\//i.test(ua)
      ? 'edge'
      : /chrome|crios/i.test(ua)
        ? 'chrome'
        : /safari/i.test(ua)
          ? 'safari'
          : null
  if (!browser) return undefined
  const os = /windows/i.test(ua)
    ? 'windows'
    : /android/i.test(ua)
      ? 'android'
      : /iphone|ipad|ipod/i.test(ua)
        ? 'ios'
        : /mac os x|macintosh/i.test(ua)
          ? 'macos'
          : /linux/i.test(ua)
            ? 'linux'
            : undefined
  return { browsers: [browser], ...(os ? { operatingSystems: [os] } : {}) }
}

function createCtx(cache: AppCache) {
  const fetchWithTimeout = async (url: string, init?: RequestInit, ms = FETCH_TIMEOUT_MS) => {
    return withTimeout(
      fetch(url, {
        ...init,
        headers: { 'User-Agent': GENERIC_UA, ...(init?.headers as Record<string, string>) },
      }),
      ms,
      `fetch ${url}`
    )
  }
  return {
    cache: {
      get: <T>(key: string): T | undefined => cache.get<T>(key),
      set: (key: string, value: unknown, ttlSeconds?: number): void => {
        cache.set(key, value, ttlSeconds)
      },
    },
    logger: {
      info: (obj: unknown, msg?: string): void => {
        logger.info(obj as Record<string, unknown>, msg)
      },
      warn: (obj: unknown, msg?: string): void => {
        logger.warn(obj as Record<string, unknown>, msg)
      },
      error: (obj: unknown, msg?: string): void => {
        logger.error(obj as Record<string, unknown>, msg)
      },
      debug: (obj: unknown, msg?: string): void => {
        logger.debug(obj as Record<string, unknown>, msg)
      },
    },
    fetchText: async (url: string, init?: RequestInit): Promise<string | null> => {
      try {
        const res = await fetchWithTimeout(url, init)
        if (!res.ok) return null
        return await res.text()
      } catch {
        return null
      }
    },
    fetchJson: async <T>(url: string, init?: RequestInit): Promise<T> => {
      const res = await fetchWithTimeout(url, init)
      if (!res.ok) throw new Error(`HTTP ${res.status}: ${url}`)
      return parseJsonBody<T>(res)
    },
    proxyUrl: (rawUrl: string, referer: string): string => {
      return `/api/proxy?url=${encodeURIComponent(rawUrl)}&referer=${encodeURIComponent(referer)}`
    },
    userAgent: GENERIC_UA,
    titleMatch: {
      buildQueryVariants,
      pickBestMatch,
    },
    resolveBestShowId: async (
      title: string,
      romaji: string | undefined,
      searchFn: (variant: string) => Promise<Array<{ title: string; id: string }>>
    ): Promise<string | null> => {
      const targets = [title, romaji].filter(
        (t): t is string => typeof t === 'string' && t.trim().length > 0
      )
      if (targets.length === 0) return null
      for (const variant of buildQueryVariants(title, romaji)) {
        let results
        try {
          results = await searchFn(variant)
        } catch (e) {
          if ((e as Error).message === 'AUTH_REQUIRED') throw e
          continue
        }
        if (!results || results.length === 0) continue
        const match = pickBestMatch(
          results.filter((r) => r && typeof r.id === 'string' && r.id.length > 0),
          targets
        )
        if (match) return match.item.id
      }
      return null
    },
    anilist: {
      request: <T>(query: string, vars?: Record<string, unknown>): Promise<AnilistResponse<T>> =>
        anilistRequest<T>(query, vars),
      parseMalId,
      searchByTitle: searchAnilistByTitle,
    },
    kitsu: {
      metaByAnilistId: kitsuMetaByAnilistId,
    },
    tmdb: {
      base: TMDB_BASE,
      image: TMDB_IMAGE,
      get: async <T>(path: string): Promise<T | null> => {
        try {
          const key = await getTmdbKey()
          const sep = path.includes('?') ? '&' : '?'
          const res = await fetchWithTimeout(`${TMDB_BASE}${path}${sep}api_key=${key}`)
          if (!res.ok) return null
          return parseJsonBody<T>(res)
        } catch {
          return null
        }
      },
    },
    request: {
      get: (key: string): string | undefined => requestContext.getStore()?.get(key),
    },
    cookies: {
      sanitizeCfClearance,
      buildCfClearanceCookie,
    },
    crypto: {
      aes256CbcDecryptJson,
      hmacSha256Base64Url: (key: string, message: string): string =>
        crypto.createHmac('sha256', key).update(message).digest('base64url'),
    },
    scraping: {
      fetch: async (
        urlOrOptions: string | Record<string, unknown>,
        maybeOptions?: Record<string, unknown>
      ): Promise<{ statusCode: number; body: string; headers: unknown }> => {
        const opts = (
          typeof urlOrOptions === 'string'
            ? { url: urlOrOptions, ...(maybeOptions ?? {}) }
            : urlOrOptions
        ) as Record<string, unknown>
        const { url, ...rest } = opts
        const headerGen = headerGenOptionsForUa(rest.headers as Record<string, unknown> | undefined)
        const res = await gotScraping({
          url: url as string,
          method: 'GET',
          responseType: 'text',
          throwHttpErrors: false,
          ...(headerGen ? { headerGeneratorOptions: headerGen } : {}),
          ...rest,
        })
        return { statusCode: res.statusCode, body: String(res.body ?? ''), headers: res.headers }
      },
    },
    curl: {
      getJson: async <T>(url: string, headers?: Record<string, string>): Promise<T | null> => {
        try {
          const r = curlRaw(url, headers)
          if (!r || r.status !== 200) return null
          return JSON.parse(r.body) as T
        } catch {
          return null
        }
      },
      getText: async (url: string, headers?: Record<string, string>): Promise<string | null> => {
        const r = curlRaw(url, headers)
        if (!r || r.status !== 200) return null
        return r.body
      },
    },
    cheerio: {
      load: (html: string): ReturnType<typeof cheerio.load> => cheerio.load(html),
    },
  }
}

export type RemoteCtx = ReturnType<typeof createCtx>

function shapeOf(p: unknown): Record<string, unknown> | null {
  if (!p || typeof p !== 'object') return null
  const o = p as Record<string, unknown>
  return typeof o.name === 'string' ? o : null
}

function hasFns(o: Record<string, unknown>, fns: string[]): boolean {
  return fns.every((f) => typeof o[f] === 'function')
}

function isValidVideoProvider(p: unknown): p is Provider {
  const o = shapeOf(p)
  return !!o && hasFns(o, ['search', 'getEpisodes', 'getStreamUrls'])
}

function isValidMangaProvider(p: unknown): p is MangaProvider {
  const o = shapeOf(p)
  return !!o && hasFns(o, ['search', 'getDetail', 'getChapters', 'getPages'])
}

function isValidTvProvider(p: unknown): p is TvProvider {
  const o = shapeOf(p)
  return !!o && (typeof o.getSources === 'function' || typeof o.getEmbedUrl === 'function')
}

function validateProviderShape(kind: RemoteProviderEntry['kind'], p: unknown): boolean {
  if (kind === 'manga') return isValidMangaProvider(p)
  if (kind === 'tv') return isValidTvProvider(p)
  if (kind === 'asmr') return isJasmrApi(p)
  if (kind === 'music') return isMusicApi(p)
  return isValidVideoProvider(p)
}

const wrappedProviders = new WeakMap<object, Map<string, object>>()

function withProviderAuth<T extends object>(id: string, provider: T): T {
  let byId = wrappedProviders.get(provider)
  if (!byId) {
    byId = new Map()
    wrappedProviders.set(provider, byId)
  }
  const existing = byId.get(id)
  if (existing) return existing as T
  const proxy = new Proxy(provider, {
    get(target, prop) {
      const value = Reflect.get(target, prop)
      if (typeof value !== 'function') return value
      return (...args: unknown[]) => {
        const parent = requestContext.getStore()
        if (!parent) return value.apply(target, args)
        const cookie = parent.get(`${id}_cookie`)
        const ua = parent.get(`${id}_ua`)
        if (!cookie && !ua) return value.apply(target, args)
        const store = new Map(parent)
        if (cookie) store.set('cookie', cookie)
        if (ua) store.set('ua', ua)
        return requestContext.run(store, () => value.apply(target, args))
      }
    },
  })
  byId.set(id, proxy)
  return proxy as T
}

function assignProvider(
  out: RemoteLoadResult,
  item: RemoteProviderEntry,
  key: string,
  provider: unknown
): boolean {
  if (item.kind === 'manga') {
    if (!isValidMangaProvider(provider)) return false
    out.mangaProviders[key] = withProviderAuth(key, provider)
    return true
  }
  if (item.kind === 'tv') {
    if (!isValidTvProvider(provider)) return false
    out.tvProviders[key] = withProviderAuth(key, provider)
    return true
  }
  if (item.kind === 'asmr') {
    if (!isJasmrApi(provider)) return false
    out.asmrProviders[key] = withProviderAuth(key, provider)
    return true
  }
  if (item.kind === 'music') {
    if (!isMusicApi(provider)) return false
    out.musicProviders[key] = withProviderAuth(key, provider)
    return true
  }
  if (!isValidVideoProvider(provider)) return false
  out.providers[key] = withProviderAuth(key, provider)
  return true
}

function makeEmbedProvider(id: string, base: string): TvProvider {
  const root = base.trim().replace(/\/+$/, '')
  return {
    name: id,
    getEmbedUrl: async (media) => {
      const tmdbId = Number(media.tmdbId)
      if (!tmdbId) return null
      if (media.type === 'movie') return `${root}/movie/${tmdbId}`
      return `${root}/tv/${tmdbId}/${media.season || 1}/${media.episode || 1}`
    },
  }
}

async function loadEntry(
  item: RemoteProviderEntry,
  registryUrl: string,
  cacheDir: string,
  ctx: RemoteCtx,
  allowUnsigned: boolean
): Promise<{ provider: unknown; facets?: BrowseFacets; error?: string }> {
  if (item.minDango && !meetsMinDango(DANGO_VERSION, item.minDango)) {
    return { provider: null, error: `requires dango ${item.minDango}, running ${DANGO_VERSION}` }
  }
  if (item.embedBase) {
    return { provider: makeEmbedProvider(item.id, item.embedBase) }
  }
  const entryUrl = resolveEntryUrl(item.entry, registryUrl)
  await fs.promises.mkdir(cacheDir, { recursive: true })
  const fileName = moduleFileName(item)
  const filePath = path.join(cacheDir, fileName)
  const instanceKey = `${filePath}:${item.kind ?? 'anime'}`
  let bytes: Buffer | null = null
  try {
    const cached = await fs.promises.readFile(filePath)
    if (item.sha256 && sha256Hex(cached) === item.sha256) {
      bytes = cached
    } else if (!item.sha256 && allowUnsigned) {
      bytes = cached
    }
  } catch {
    // ignore
  }
  if (bytes) {
    const hit = instanceCache.get(instanceKey)
    if (hit) {
      logger.debug(
        { provider: item.id, version: item.version },
        'remote provider reused cached instance'
      )
      return { provider: hit.provider, facets: hit.facets }
    }
  } else {
    try {
      bytes = await readModuleBytes(entryUrl)
    } catch (err) {
      return {
        provider: null,
        error: `download failed: ${(err as Error).message}`,
      }
    }
    if (item.sha256) {
      const actual = sha256Hex(bytes)
      if (actual !== item.sha256) {
        return { provider: null, error: `sha256 mismatch for ${item.id}` }
      }
    } else if (!allowUnsigned) {
      return { provider: null, error: `missing sha256 for ${item.id}` }
    }
    await writeAtomically(filePath, bytes)
  }
  const cacheBuster = `${item.version}-${item.sha256 ?? 'nosha'}`
  const result = await instantiateModule(filePath, cacheBuster, ctx, item)
  if (result.provider && !result.error) {
    instanceCache.set(instanceKey, { provider: result.provider, facets: result.facets })
  }
  return result
}

const instanceCache = new Map<string, { provider: unknown; facets?: BrowseFacets }>()

function moduleFileName(item: RemoteProviderEntry): string {
  return `${item.id}-${item.version}-${item.sha256 ?? 'nosha'}.mjs`
}

function extractBrowseFacets(mod: Record<string, unknown>): BrowseFacets | undefined {
  let genres: string[] | undefined
  let orders: string[] | undefined
  let sorts: string[] | undefined
  for (const [key, value] of Object.entries(mod)) {
    if (key === 'default' || !Array.isArray(value) || value.length === 0) continue
    if (!value.every((v): v is string => typeof v === 'string' && v.length > 0)) continue
    const list = (value as string[]).filter((v) => v.length <= 64).slice(0, 500)
    if (list.length === 0) continue
    const name = key.toUpperCase()
    if (name.includes('GENRE') || name.includes('TAG')) {
      genres ??= list
    } else if (name.includes('ORDER')) {
      orders ??= list
    } else if (name.includes('SORT')) {
      sorts ??= list
    }
  }
  if (!genres && !orders && !sorts) return undefined
  return {
    ...(genres ? { genres } : {}),
    ...(orders ? { orders } : {}),
    ...(sorts ? { sorts } : {}),
  }
}

async function instantiateModule(
  filePath: string,
  cacheBuster: string,
  ctx: RemoteCtx,
  item: RemoteProviderEntry
): Promise<{ provider: unknown; facets?: BrowseFacets; error?: string }> {
  const id = item.id
  let mod: Record<string, unknown>
  try {
    const importUrl = `${pathToFileURL(filePath).href}?v=${encodeURIComponent(cacheBuster)}`
    mod = (await withTimeout(import(importUrl), FETCH_TIMEOUT_MS, `import ${id}`)) as Record<
      string,
      unknown
    >
  } catch (err) {
    return {
      provider: null,
      error: `import failed: ${(err as Error).message}`,
    }
  }
  const factory = mod.default
  if (typeof factory !== 'function') {
    return { provider: null, error: 'missing default factory export' }
  }
  let provider: unknown
  try {
    provider = await withTimeout(
      Promise.resolve((factory as (ctx: RemoteCtx) => unknown)(ctx)),
      10000,
      `factory ${id}`
    )
  } catch (err) {
    return {
      provider: null,
      error: `factory failed: ${(err as Error).message}`,
    }
  }
  if (!validateProviderShape(item.kind, provider)) {
    return { provider: null, error: 'invalid provider shape' }
  }
  return { provider, facets: extractBrowseFacets(mod) }
}

async function loadCachedFallback(
  prev: RemoteProviderEntry,
  cacheDir: string,
  ctx: RemoteCtx
): Promise<{ provider: unknown; facets?: BrowseFacets; error?: string }> {
  if (prev.embedBase) return loadEntry(prev, '', cacheDir, ctx, false)
  if (!prev.sha256) return { provider: null, error: 'no verified fallback' }
  const filePath = path.join(cacheDir, moduleFileName(prev))
  let bytes: Buffer
  try {
    bytes = await fs.promises.readFile(filePath)
  } catch {
    return { provider: null, error: 'no cached fallback file' }
  }
  if (sha256Hex(bytes) !== prev.sha256) {
    return { provider: null, error: 'cached fallback failed verification' }
  }
  return loadEntry(prev, '', cacheDir, ctx, false)
}

let pendingLoad: Promise<RemoteLoadResult> | undefined

export function loadRemoteProviders(opts: LoadOptions): Promise<RemoteLoadResult> {
  return (pendingLoad ??= loadProviders(opts).finally(() => {
    pendingLoad = undefined
  }))
}

function registryCachePath(cacheDir: string, registryUrl: string, index: number): string {
  if (index === 0) return path.join(cacheDir, 'registry.json')
  return path.join(cacheDir, `registry-${sha256Hex(Buffer.from(registryUrl)).slice(0, 12)}.json`)
}

async function readPrevRegistry(cacheDir: string): Promise<RemoteRegistry | null> {
  const activeManifestPath = path.join(cacheDir, 'active.json')
  const cachedManifestPath = path.join(cacheDir, 'registry.json')
  try {
    return parseRegistry(JSON.parse(await fs.promises.readFile(activeManifestPath, 'utf8')))
  } catch {
    try {
      const registry = parseRegistry(
        JSON.parse(await fs.promises.readFile(cachedManifestPath, 'utf8'))
      )
      for (const item of registry.providers) {
        if (item.embedBase || !item.sha256) continue
        const legacy = path.join(cacheDir, `${item.id}-${item.version}.mjs`)
        try {
          const bytes = await fs.promises.readFile(legacy)
          if (sha256Hex(bytes) === item.sha256) {
            await writeAtomically(path.join(cacheDir, moduleFileName(item)), bytes)
          }
        } catch {
          // ignore
        }
      }
      return registry
    } catch {
      return null
    }
  }
}

async function readSourceRegistry(
  registryUrl: string,
  cachedManifestPath: string
): Promise<RemoteRegistry | null> {
  try {
    const bytes = await readManifestBytes(registryUrl)
    return parseRegistry(JSON.parse(bytes.toString('utf8')))
  } catch (err) {
    logger.error({ err, registryUrl }, 'remote providers: manifest fetch failed, trying disk cache')
    try {
      return parseRegistry(JSON.parse(await fs.promises.readFile(cachedManifestPath, 'utf8')))
    } catch {
      return null
    }
  }
}

async function loadProviders(opts: LoadOptions): Promise<RemoteLoadResult> {
  const registryUrls = (
    opts.registryUrls ?? (opts.registryUrl ? [opts.registryUrl] : [CONFIG.PROVIDER_REPO_URL])
  )
    .map((url) => (url ?? '').trim())
    .filter(Boolean)
  const out: RemoteLoadResult = {
    registryLoaded: false,
    providers: {},
    mangaProviders: {},
    tvProviders: {},
    asmrProviders: {},
    musicProviders: {},
    catalog: [],
    proxyRules: [],
  }
  if (registryUrls.length === 0) return out
  const cacheDir = path.join(INSTALL_CONFIG.ROOT, 'remote-providers')
  const activeManifestPath = path.join(cacheDir, 'active.json')

  const prevRegistry = await readPrevRegistry(cacheDir)
  const prevById = new Map((prevRegistry?.providers ?? []).map((p) => [p.id.toLowerCase(), p]))
  const enabledSet = new Set((opts.enabledProviders ?? []).map((s) => s.toLowerCase()))
  const explicitFilter = enabledSet.size > 0
  const ctx = createCtx(opts.cache)
  const activeEntries: RemoteProviderEntry[] = []
  const registryEntries: RemoteProviderEntry[] = []
  const claimedIds = new Set<string>()
  let anyLoaded = false

  for (let index = 0; index < registryUrls.length; index++) {
    const registryUrl = registryUrls[index]
    const cachedManifestPath = registryCachePath(cacheDir, registryUrl, index)
    const registry = await readSourceRegistry(registryUrl, cachedManifestPath)
    if (!registry) continue
    anyLoaded = true
    registryEntries.push(...registry.providers)
    const allowUnsigned =
      opts.allowUnsigned ??
      (process.env.DANGO_ALLOW_UNSIGNED_PROVIDERS === '1' || looksLikePath(registryUrl))
    for (const item of registry.providers) {
      const key = item.id.toLowerCase()
      if (claimedIds.has(key)) {
        logger.debug(
          { provider: item.id, registryUrl },
          'remote provider shadowed by a higher-priority registry'
        )
        continue
      }
      claimedIds.add(key)
      if (item.enabledByDefault === false && (!explicitFilter || !enabledSet.has(key))) {
        out.catalog.push(toCatalog(item, false, 'disabled by default'))
        continue
      }
      if (explicitFilter && !enabledSet.has(key)) {
        out.catalog.push(toCatalog(item, false, 'not in enabledProviders'))
        continue
      }
      const { provider, facets, error } = await loadEntry(
        item,
        registryUrl,
        cacheDir,
        ctx,
        allowUnsigned
      )
      if (provider && !error) {
        if (!assignProvider(out, item, key, provider)) {
          out.catalog.push(toCatalog(item, false, 'invalid provider shape for kind'))
          logger.warn({ provider: item.id }, 'remote provider kind mismatch, skipped')
          continue
        }
        out.catalog.push(withFacets(facets, withServers(item, provider, toCatalog(item, true))))
        activeEntries.push(item)
        if (item.proxy) out.proxyRules.push(item.proxy)
        logger.info({ provider: item.id, version: item.version }, 'remote provider loaded')
        continue
      }
      const prev = prevById.get(key)
      if (prev) {
        const fb = await loadCachedFallback(prev, cacheDir, ctx)
        if (fb.provider && !fb.error) {
          if (!assignProvider(out, prev, key, fb.provider)) {
            fb.error = 'cached fallback failed validation'
          }
        }
        if (fb.provider && !fb.error) {
          out.catalog.push({
            ...withFacets(fb.facets, withServers(prev, fb.provider, toCatalog(prev, true))),
            error: `serving cached ${prev.version}: ${error}`,
          })
          activeEntries.push(prev)
          if (prev.proxy) out.proxyRules.push(prev.proxy)
          logger.warn(
            { provider: item.id, error, fallback: prev.version },
            'remote provider update failed, serving cached version'
          )
          continue
        }
      }
      out.catalog.push(toCatalog(item, false, error))
      if (prev) activeEntries.push(prev)
      if (item.proxy) out.proxyRules.push(item.proxy)
      logger.warn({ provider: item.id, error }, 'remote provider skipped')
    }
    await fs.promises.mkdir(cacheDir, { recursive: true })
    await writeAtomically(cachedManifestPath, JSON.stringify(registry))
  }

  if (!anyLoaded) return out
  out.registryLoaded = true
  await fs.promises.mkdir(cacheDir, { recursive: true })
  await writeAtomically(
    activeManifestPath,
    JSON.stringify({ version: 0, providers: activeEntries })
  )
  try {
    const expected = new Set(
      [...registryEntries, ...activeEntries].map((item) => moduleFileName(item))
    )
    const expectedInstances = new Set(
      [...registryEntries, ...activeEntries].map((item) => {
        const kind = item.embedBase ? 'tv' : (item.kind ?? 'anime')
        return `${path.join(cacheDir, moduleFileName(item))}:${kind}`
      })
    )
    for (const key of instanceCache.keys()) {
      if (!expectedInstances.has(key)) instanceCache.delete(key)
    }
    const files = await fs.promises.readdir(cacheDir)
    for (const file of files) {
      if (!file.toLowerCase().endsWith('.mjs')) continue
      if (!expected.has(file)) {
        await fs.promises.unlink(path.join(cacheDir, file))
        logger.info({ file }, 'remote providers: removed superseded module')
      }
    }
  } catch (err) {
    logger.warn({ err }, 'remote providers: superseded module cleanup failed')
  }
  return out
}

function withServers(
  item: RemoteProviderEntry,
  provider: unknown,
  cat: ProviderCatalogItem
): ProviderCatalogItem {
  if (item.kind !== 'tv' || !provider || typeof provider !== 'object') return cat
  const servers = (provider as { servers?: unknown }).servers
  if (Array.isArray(servers) && servers.every((s) => typeof s === 'string') && servers.length > 0) {
    return { ...cat, servers: [...servers] }
  }
  return cat
}

function withFacets(
  facets: BrowseFacets | undefined,
  cat: ProviderCatalogItem
): ProviderCatalogItem {
  const genres = (facets?.genres ?? []).length > 0 ? facets?.genres : undefined
  const orders = (facets?.orders ?? []).length > 0 ? facets?.orders : undefined
  const sorts = (facets?.sorts ?? []).length > 0 ? facets?.sorts : undefined
  if (!genres && !orders && !sorts) return cat
  return {
    ...cat,
    facets: {
      ...(genres ? { genres } : {}),
      ...(orders ? { orders } : {}),
      ...(sorts ? { sorts } : {}),
    },
  }
}

function toCatalog(
  item: RemoteProviderEntry,
  loaded: boolean,
  error?: string
): ProviderCatalogItem {
  return {
    id: item.id.toLowerCase(),
    label: item.label,
    version: item.version,
    mature: item.mature,
    kind: item.kind ?? 'anime',
    sub: item.sub,
    tier: item.tier,
    modes: item.modes ?? (item.kind === 'tv' || item.kind === 'music' ? [] : ['sub', 'dub']),
    browse: item.browse,
    image: item.image,
    auth: resolveAuthSpec(item),
    enabledByDefault: item.enabledByDefault !== false,
    loaded,
    remote: true,
    error,
  }
}
