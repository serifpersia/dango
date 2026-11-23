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
  custom: StoredRegistry[]
}

export const DEFAULT_REGISTRY_ID = 'default'
export const REGISTRY_ENV_PREFIX = 'PROVIDER_REGISTRY_'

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
        custom,
      }
    } catch {
      // fall through to the legacy single-URL setting
    }
  }
  return {
    defaultEnabled: true,
    defaultUrl: (legacyUrl ?? '').trim(),
    custom: [],
  }
}

export function resolveRegistrySources(
  stored: StoredRegistries,
  env: NodeJS.ProcessEnv = process.env
): { sources: RegistrySource[]; enabled: RegistrySource[] } {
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
    ...readEnvRegistries(env),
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
