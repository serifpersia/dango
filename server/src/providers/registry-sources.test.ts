import assert from 'node:assert/strict'
import { test } from 'node:test'
import {
  DEFAULT_REGISTRY_ID,
  parseStoredRegistries,
  readEnvRegistries,
  resolveRegistrySources,
} from './registry-sources.js'

test('env registries are discovered, named, and locked read-only', () => {
  const env = {
    PROVIDER_REGISTRY_MATURE: 'C:\\data\\mature\\registry.json',
    PROVIDER_REGISTRY_MY_TEST: './dev/registry.json',
    PROVIDER_REGISTRY_DEFAULT: 'https://default.test/registry.json',
    PROVIDER_REGISTRY_EMPTY: '   ',
    PROVIDER_REPO_REFRESH_MS: '1000',
    PROVIDER_REPO_URL: 'https://legacy.test/registry.json',
  } as NodeJS.ProcessEnv
  const sources = readEnvRegistries(env)
  assert.deepEqual(
    sources.map((source) => source.name),
    ['Mature', 'My Test']
  )
  assert.equal(sources[0].url, 'C:\\data\\mature\\registry.json')
  assert.equal(sources[0].enabled, true)
  assert.equal(sources[0].locked, true)
  assert.equal(sources[0].fromEnv, true)
})

test('default is first, uses PROVIDER_REGISTRY_DEFAULT, and is togglable', () => {
  const env = {
    PROVIDER_REGISTRY_DEFAULT: 'https://default.test/registry.json',
    PROVIDER_REGISTRY_MATURE: 'https://mature.test/registry.json',
  } as NodeJS.ProcessEnv
  const stored = parseStoredRegistries(
    JSON.stringify({
      defaultEnabled: true,
      custom: [{ id: 'custom-1', name: 'Local', url: 'C:\\local\\registry.json', enabled: true }],
    })
  )
  const { sources, enabled } = resolveRegistrySources(stored, env)
  assert.equal(sources[0].id, DEFAULT_REGISTRY_ID)
  assert.equal(sources[0].name, 'Default')
  assert.equal(sources[0].url, 'https://default.test/registry.json')
  assert.equal(sources[0].builtin, true)
  assert.equal(sources[0].locked, false)
  assert.deepEqual(
    enabled.map((source) => source.name),
    ['Default', 'Mature', 'Local']
  )
})

test('legacy single URL migrates into the default slot', () => {
  const stored = parseStoredRegistries(null, 'C:\\legacy\\registry.json')
  assert.equal(stored.defaultUrl, 'C:\\legacy\\registry.json')
  assert.deepEqual(stored.custom, [])
})

test('disabling the default leaves other enabled registries', () => {
  const stored = parseStoredRegistries(
    JSON.stringify({
      defaultEnabled: false,
      custom: [{ id: 'c', name: 'C', url: 'https://c.test/registry.json', enabled: true }],
    })
  )
  const { enabled } = resolveRegistrySources(stored, {} as NodeJS.ProcessEnv)
  assert.deepEqual(
    enabled.map((source) => source.name),
    ['C']
  )
})

test('an env-only setup works without any stored entries', () => {
  const stored = parseStoredRegistries(null, null)
  const { enabled } = resolveRegistrySources(stored, {
    PROVIDER_REGISTRY_PRIVATE: 'C:\\private\\registry.json',
  } as NodeJS.ProcessEnv)
  assert.equal(
    enabled.some((source) => source.name === 'Private'),
    true
  )
  assert.equal(
    enabled.every((source) => source.url),
    true
  )
})
