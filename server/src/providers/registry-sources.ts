import { CONFIG } from '../config.js'

export interface RegistrySource {
  id: string
  name: string
  url: string
  enabled: boolean
  builtin: boolean
  locked: boolean
  fromEnv: boolean
}

export interface StoredRegistry {
  id: string
  name: string
  url: string
  enabled: boolean
}

export interface StoredRegistries {
  defaultEnabled: boolean
  defaultUrl: string
  matureEnabled: boolean
  matureUrl: string
  custom: StoredRegistry[]
}

export const DEFAULT_REGISTRY_ID = 'default'
export const MATURE_REGISTRY_ID = 'mature'
export const REGISTRY_ENV_PREFIX = 'PROVIDER_REGISTRY_'

const DEFAULT_MATURE_DISCOVERY_URL =
  'https://dango-users-badge.ramiserifpersia.workers.dev/mature-registry.json'
const MATURE_DISCOVERY_TIMEOUT_MS = 10000
const ENV_RE = /^PROVIDER_REGISTRY_([A-Z0-9_]+)$/i

function humanize(slug: string): string {
  return slug
    .split('_')
    .filter(Boolean)
    .map((word) => word.charAt(0).toUpperCase() + word.slice(1).toLowerCase())
    .join(' ')
}

function shippedDefaultUrl(): string {
  return (CONFIG.PROVIDER_REPO_URL || '').trim()
}

export function matureDiscoveryUrl(env: NodeJS.ProcessEnv = process.env): string {
  return (env.MATURE_REGISTRY_DISCOVERY_URL || '').trim() || DEFAULT_MATURE_DISCOVERY_URL
}

export async function fetchMatureRegistryUrl(
  env: NodeJS.ProcessEnv = process.env,
  fetchImpl: typeof fetch = fetch
): Promise<string> {
  let res: Response
  try {
    res = await fetchImpl(matureDiscoveryUrl(env), {
      headers: { Accept: 'application/json' },
      signal: AbortSignal.timeout(MATURE_DISCOVERY_TIMEOUT_MS),
    })
  } catch (err) {
    throw new Error(
      `mature registry discovery failed: ${err instanceof Error ? err.message : 'network error'}`,
      { cause: err }
    )
  }
  if (!res.ok) throw new Error(`mature registry discovery failed: HTTP ${res.status}`)
  let data: unknown
  try {
    data = await res.json()
  } catch {
    throw new Error('mature registry discovery returned invalid JSON')
  }
  const raw = data && typeof data === 'object' ? (data as Record<string, unknown>).url : undefined
  if (typeof raw !== 'string' || !raw.trim()) {
    throw new Error('mature registry discovery returned no URL')
  }
  let url: URL
  try {
    url = new URL(raw.trim())
  } catch {
    throw new Error('mature registry discovery returned an invalid URL')
  }
  if (url.protocol !== 'https:' && url.protocol !== 'http:') {
    throw new Error('mature registry URL must be http(s)')
  }
  return url.toString()
}

export function readEnvRegistries(env: NodeJS.ProcessEnv = process.env): RegistrySource[] {
  const sources: RegistrySource[] = []
  for (const [key, raw] of Object.entries(env)) {
    const match = ENV_RE.exec(key)
    if (!match) continue
    const slug = match[1].toLowerCase()
    if (slug === DEFAULT_REGISTRY_ID) continue
    const url = String(raw ?? '').trim()
    if (!url) continue
    sources.push({
      id: `env:${slug}`,
      name: humanize(match[1]),
      url,
      enabled: true,
      builtin: false,
      locked: true,
      fromEnv: true,
    })
  }
  return sources.sort((a, b) => a.name.localeCompare(b.name))
}

export function parseStoredRegistries(
  registriesJson?: string | null,
  legacyUrl?: string | null
): StoredRegistries {
  if (registriesJson) {
    try {
      const raw = JSON.parse(registriesJson) as Record<string, unknown>
      const custom = Array.isArray(raw.custom)
        ? raw.custom
            .filter((item): item is Record<string, unknown> => !!item && typeof item === 'object')
            .map((item, index) => ({
              id: typeof item.id === 'string' && item.id ? item.id : `custom-${index}`,
              name: typeof item.name === 'string' ? item.name.trim() : '',
              url: typeof item.url === 'string' ? item.url.trim() : '',
              enabled: item.enabled !== false,
            }))
            .filter((item) => item.url)
        : []
      return {
        defaultEnabled: raw.defaultEnabled !== false,
        defaultUrl: typeof raw.defaultUrl === 'string' ? raw.defaultUrl.trim() : '',
        matureEnabled: raw.matureEnabled === true,
        matureUrl: typeof raw.matureUrl === 'string' ? raw.matureUrl.trim() : '',
        custom,
      }
    } catch {
      // fall through to the legacy single-URL setting
    }
  }
  return {
    defaultEnabled: true,
    defaultUrl: (legacyUrl ?? '').trim(),
    matureEnabled: false,
    matureUrl: '',
    custom: [],
  }
}

export function resolveRegistrySources(
  stored: StoredRegistries,
  env: NodeJS.ProcessEnv = process.env
): { sources: RegistrySource[]; enabled: RegistrySource[] } {
  const envSources = readEnvRegistries(env)
  const hasEnvMature = envSources.some((source) => source.id === `env:${MATURE_REGISTRY_ID}`)
  const sources: RegistrySource[] = [
    {
      id: DEFAULT_REGISTRY_ID,
      name: 'Default',
      url: (env.PROVIDER_REGISTRY_DEFAULT || stored.defaultUrl || shippedDefaultUrl()).trim(),
      enabled: stored.defaultEnabled,
      builtin: true,
      locked: false,
      fromEnv: Boolean(env.PROVIDER_REGISTRY_DEFAULT || env.PROVIDER_REPO_URL),
    },
    ...(hasEnvMature
      ? []
      : [
          {
            id: MATURE_REGISTRY_ID,
            name: 'Mature',
            url: stored.matureUrl,
            enabled: stored.matureEnabled,
            builtin: true,
            locked: false,
            fromEnv: false,
          },
        ]),
    ...envSources,
    ...stored.custom.map((item) => ({
      id: item.id,
      name: item.name || item.id,
      url: item.url,
      enabled: item.enabled,
      builtin: false,
      locked: false,
      fromEnv: false,
    })),
  ]
  return { sources, enabled: sources.filter((source) => source.enabled && source.url) }
}
