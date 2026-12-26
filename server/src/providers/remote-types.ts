export type RemoteSubType = 'soft' | 'hard' | 'mixed'
export type RemoteTier = 'direct' | 'embed' | 'cookie'

export interface BrowseCaps {
  genre?: boolean
  order?: boolean
  studio?: boolean
  sort?: boolean
  pageSize?: number
}

export interface BrowseFacets {
  genres?: string[]
  orders?: string[]
  sorts?: string[]
}

export interface RemoteAuthSpec {
  type: 'cookie' | 'browser_verify'
  label?: string
  siteUrl?: string
  cookieName?: string
  needsUa?: boolean
  instructions?: string
}

export interface RemoteProxyRule {
  hosts?: string[]
  suffixes?: string[]
  referer?: string
  origin?: string
  originFromReferer?: boolean
  scrape?: boolean
  cfCookie?: boolean
  mirrors?: string[]
  embedPatch?: boolean
}

export interface RemoteImageRule {
  referer?: string
  ua?: boolean
}

export interface RemoteProviderEntry {
  id: string
  label: string
  version: string
  entry?: string
  embedBase?: string
  sha256?: string
  minDango?: string
  mature: boolean
  kind?: 'anime' | 'asmr' | 'music' | 'manga' | 'tv' | 'hentai' | 'adult'
  sub?: RemoteSubType
  tier?: RemoteTier
  modes?: ('sub' | 'dub')[]
  browse?: BrowseCaps
  proxy?: RemoteProxyRule
  image?: RemoteImageRule
  auth?: 'cookie' | 'none' | RemoteAuthSpec
  enabledByDefault?: boolean
}

export interface RemoteRegistry {
  version: number
  updatedAt?: string
  providers: RemoteProviderEntry[]
}

export interface ProviderCatalogItem {
  id: string
  label: string
  version: string
  mature: boolean
  kind: 'anime' | 'asmr' | 'music' | 'manga' | 'tv' | 'hentai' | 'adult'
  sub?: RemoteSubType
  tier?: RemoteTier
  modes: ('sub' | 'dub')[]
  browse?: BrowseCaps
  facets?: BrowseFacets
  servers?: string[]
  auth?: RemoteAuthSpec
  image?: RemoteImageRule
  enabledByDefault: boolean
  loaded: boolean
  remote: boolean
  error?: string
}

const ID_RE = /^[a-z0-9][a-z0-9-]*$/i
const SHA_RE = /^[0-9a-f]{64}$/i
const VERSION_RE = /^(0|[1-9]\d*)\.(0|[1-9]\d*)\.(0|[1-9]\d*)$/

export function meetsMinDango(version: string, minimum: string): boolean {
  const current = version.split('.').map(Number)
  const required = minimum.split('.').map(Number)
  for (let i = 0; i < 3; i++) {
    if (current[i] !== required[i]) return current[i] > required[i]
  }
  return true
}

export function parseRegistry(raw: unknown): RemoteRegistry {
  if (!raw || typeof raw !== 'object') throw new Error('registry: not an object')
  const r = raw as Record<string, unknown>
  if (!Number.isSafeInteger(r.version) || (r.version as number) < 0)
    throw new Error('registry.version must be a non-negative integer')
  if (!Array.isArray(r.providers)) throw new Error('registry.providers must be an array')
  const providers = (r.providers as unknown[]).map((p, i) => parseEntry(p, i))
  const seen = new Set<string>()
  for (const p of providers) {
    const key = p.id.toLowerCase()
    if (seen.has(key)) throw new Error(`registry: duplicate provider id "${p.id}"`)
    seen.add(key)
  }
  return {
    version: r.version as number,
    updatedAt: typeof r.updatedAt === 'string' ? r.updatedAt : undefined,
    providers,
  }
}

function parseEntry(raw: unknown, index: number): RemoteProviderEntry {
  if (!raw || typeof raw !== 'object')
    throw new Error(`registry.providers[${index}]: not an object`)
  const p = raw as Record<string, unknown>
  const id = p.id
  const entry = p.entry
  const label = p.label
  const version = p.version
  if (typeof id !== 'string' || !ID_RE.test(id.trim())) {
    throw new Error(`registry.providers[${index}].id must match ${ID_RE}`)
  }
  if (typeof label !== 'string' || !label.trim()) {
    throw new Error(`registry.providers[${index}].label must be a non-empty string`)
  }
  if (typeof version !== 'string' || !VERSION_RE.test(version.trim())) {
    throw new Error(`registry.providers[${index}].version must be major.minor.patch`)
  }
  if (
    p.minDango !== undefined &&
    (typeof p.minDango !== 'string' || !VERSION_RE.test(p.minDango))
  ) {
    throw new Error(`registry.providers[${index}].minDango must be major.minor.patch`)
  }
  const embedBase = p.embedBase
  if (embedBase !== undefined) {
    if (typeof embedBase !== 'string' || !/^https:\/\/[^/]+/i.test(embedBase.trim())) {
      throw new Error(`registry.providers[${index}].embedBase must be an https URL`)
    }
  }
  if ((typeof entry !== 'string' || !entry.trim()) && embedBase === undefined) {
    throw new Error(`registry.providers[${index}].entry must be a non-empty string`)
  }
  if (p.sha256 !== undefined && (typeof p.sha256 !== 'string' || !SHA_RE.test(p.sha256.trim()))) {
    throw new Error(`registry.providers[${index}].sha256 must be 64 hex chars`)
  }
  if (p.mature !== undefined && typeof p.mature !== 'boolean') {
    throw new Error(`registry.providers[${index}].mature must be boolean`)
  }
  if (
    p.kind !== undefined &&
    p.kind !== 'anime' &&
    p.kind !== 'asmr' &&
    p.kind !== 'music' &&
    p.kind !== 'manga' &&
    p.kind !== 'tv' &&
    p.kind !== 'hentai' &&
    p.kind !== 'adult'
  ) {
    throw new Error(
      `registry.providers[${index}].kind must be anime|asmr|music|manga|tv|hentai|adult`
    )
  }
  if (p.sub !== undefined && p.sub !== 'soft' && p.sub !== 'hard' && p.sub !== 'mixed') {
    throw new Error(`registry.providers[${index}].sub must be soft|hard|mixed`)
  }
  if (p.tier !== undefined && p.tier !== 'direct' && p.tier !== 'embed' && p.tier !== 'cookie') {
    throw new Error(`registry.providers[${index}].tier must be direct|embed|cookie`)
  }
  let modes: ('sub' | 'dub')[] | undefined
  if (p.modes !== undefined) {
    if (!Array.isArray(p.modes))
      throw new Error(`registry.providers[${index}].modes must be an array`)
    modes = []
    for (const m of p.modes as unknown[]) {
      if (m !== 'sub' && m !== 'dub') {
        throw new Error(`registry.providers[${index}].modes must contain only sub|dub`)
      }
      if (!modes.includes(m)) modes.push(m)
    }
  }
  return {
    id: id.trim(),
    label: (label as string).trim(),
    version: (version as string).trim(),
    entry: typeof entry === 'string' ? entry.trim() : undefined,
    embedBase: typeof embedBase === 'string' ? embedBase.trim().replace(/\/+$/, '') : undefined,
    sha256: typeof p.sha256 === 'string' ? p.sha256.trim().toLowerCase() : undefined,
    minDango: typeof p.minDango === 'string' ? p.minDango : undefined,
    mature: typeof p.mature === 'boolean' ? p.mature : false,
    kind:
      embedBase !== undefined
        ? 'tv'
        : p.kind === 'asmr' ||
            p.kind === 'music' ||
            p.kind === 'manga' ||
            p.kind === 'tv' ||
            p.kind === 'hentai' ||
            p.kind === 'adult'
          ? p.kind
          : 'anime',
    sub: p.sub as RemoteSubType | undefined,
    tier: p.tier as RemoteTier | undefined,
    modes,
    browse: parseBrowseCaps(p.browse, index),
    proxy: parseProxyRule(p.proxy, index),
    image: parseImageRule(p.image, index),
    auth: parseAuthSpec(p.auth, index),
    enabledByDefault: p.enabledByDefault === false ? false : true,
  }
}

function parseImageRule(raw: unknown, index: number): RemoteImageRule | undefined {
  if (raw === undefined) return undefined
  if (!raw || typeof raw !== 'object' || Array.isArray(raw)) {
    throw new Error(`registry.providers[${index}].image must be an object`)
  }
  const p = raw as Record<string, unknown>
  const rule: RemoteImageRule = {}
  if (p.referer !== undefined) {
    if (typeof p.referer !== 'string' || !/^https:\/\//i.test(p.referer.trim())) {
      throw new Error(`registry.providers[${index}].image.referer must be an https URL`)
    }
    rule.referer = p.referer.trim()
  }
  if (p.ua !== undefined) {
    if (typeof p.ua !== 'boolean') {
      throw new Error(`registry.providers[${index}].image.ua must be boolean`)
    }
    rule.ua = p.ua
  }
  return rule
}

function parseProxyRule(raw: unknown, index: number): RemoteProxyRule | undefined {
  if (raw === undefined) return undefined
  if (!raw || typeof raw !== 'object' || Array.isArray(raw)) {
    throw new Error(`registry.providers[${index}].proxy must be an object`)
  }
  const p = raw as Record<string, unknown>
  const rule: RemoteProxyRule = {}
  for (const key of ['hosts', 'suffixes', 'mirrors'] as const) {
    if (p[key] === undefined) continue
    if (!Array.isArray(p[key]) || !(p[key] as unknown[]).every((v) => typeof v === 'string' && v)) {
      throw new Error(`registry.providers[${index}].proxy.${key} must be a non-empty string array`)
    }
    rule[key] = (p[key] as string[]).map((v) => v.trim().toLowerCase())
  }
  for (const key of ['referer', 'origin'] as const) {
    if (p[key] === undefined) continue
    if (typeof p[key] !== 'string' || !/^https:\/\//i.test(p[key].trim())) {
      throw new Error(`registry.providers[${index}].proxy.${key} must be an https URL`)
    }
    rule[key] = p[key].trim()
  }
  for (const key of ['originFromReferer', 'scrape', 'cfCookie', 'embedPatch'] as const) {
    if (p[key] === undefined) continue
    if (typeof p[key] !== 'boolean') {
      throw new Error(`registry.providers[${index}].proxy.${key} must be boolean`)
    }
    rule[key] = p[key]
  }
  return rule
}

function parseAuthSpec(raw: unknown, index: number): RemoteAuthSpec | undefined {
  if (raw === undefined || raw === 'none') return undefined
  if (raw === 'cookie') return { type: 'cookie' }
  if (!raw || typeof raw !== 'object' || Array.isArray(raw)) {
    throw new Error(`registry.providers[${index}].auth must be an object`)
  }
  const a = raw as Record<string, unknown>
  if (a.type !== 'cookie' && a.type !== 'browser_verify') {
    throw new Error(`registry.providers[${index}].auth.type must be cookie|browser_verify`)
  }
  for (const key of ['label', 'siteUrl', 'cookieName', 'instructions'] as const) {
    if (a[key] === undefined) continue
    if (typeof a[key] !== 'string' || !a[key].trim()) {
      throw new Error(`registry.providers[${index}].auth.${key} must be a non-empty string`)
    }
  }
  if (a.siteUrl !== undefined && !/^https:\/\//i.test((a.siteUrl as string).trim())) {
    throw new Error(`registry.providers[${index}].auth.siteUrl must be an https URL`)
  }
  if (a.cookieName !== undefined && !/^[a-z0-9_.-]+$/i.test((a.cookieName as string).trim())) {
    throw new Error(`registry.providers[${index}].auth.cookieName must be a cookie name`)
  }
  if (a.needsUa !== undefined && typeof a.needsUa !== 'boolean') {
    throw new Error(`registry.providers[${index}].auth.needsUa must be boolean`)
  }
  return {
    type: a.type,
    label: typeof a.label === 'string' ? a.label.trim() : undefined,
    siteUrl: typeof a.siteUrl === 'string' ? a.siteUrl.trim() : undefined,
    cookieName: typeof a.cookieName === 'string' ? a.cookieName.trim() : undefined,
    needsUa: typeof a.needsUa === 'boolean' ? a.needsUa : undefined,
    instructions: typeof a.instructions === 'string' ? a.instructions.trim() : undefined,
  }
}

export function resolveAuthSpec(item: RemoteProviderEntry): RemoteAuthSpec | undefined {
  if (item.auth && typeof item.auth === 'object') {
    return {
      ...item.auth,
      siteUrl: item.auth.siteUrl ?? item.proxy?.referer ?? item.proxy?.origin,
      cookieName: item.auth.cookieName ?? 'cf_clearance',
      needsUa: item.auth.needsUa ?? true,
    }
  }
  if (item.auth === 'cookie' || item.proxy?.cfCookie || item.tier === 'cookie') {
    return {
      type: 'cookie',
      siteUrl: item.proxy?.referer ?? item.proxy?.origin,
      cookieName: 'cf_clearance',
      needsUa: true,
    }
  }
  return undefined
}

function parseBrowseCaps(raw: unknown, index: number): BrowseCaps | undefined {
  if (raw === undefined) return undefined
  if (!raw || typeof raw !== 'object' || Array.isArray(raw)) {
    throw new Error(`registry.providers[${index}].browse must be an object`)
  }
  const b = raw as Record<string, unknown>
  const caps: BrowseCaps = {}
  for (const key of ['genre', 'order', 'studio', 'sort'] as const) {
    if (b[key] === undefined) continue
    if (typeof b[key] !== 'boolean') {
      throw new Error(`registry.providers[${index}].browse.${key} must be boolean`)
    }
    caps[key] = b[key]
  }
  if (b.pageSize !== undefined) {
    if (typeof b.pageSize !== 'number' || !Number.isInteger(b.pageSize) || b.pageSize < 1) {
      throw new Error(`registry.providers[${index}].browse.pageSize must be a positive integer`)
    }
    caps.pageSize = b.pageSize
  }
  return caps
}
