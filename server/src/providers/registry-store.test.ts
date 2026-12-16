import assert from 'node:assert/strict'
import { test, type TestContext } from 'node:test'
import fs from 'node:fs/promises'
import os from 'node:os'
import path from 'node:path'
import { INSTALL_CONFIG } from '../config.js'
import { DatabaseWrapper } from '../db.js'
import { SettingsRepository } from '../repositories/settings.repository.js'
import {
  loadStoredRegistries,
  providersConfigPath,
  writeStoredRegistries,
} from './registry-store.js'

async function withRoot(t: TestContext) {
  const root = await fs.mkdtemp(path.join(os.tmpdir(), 'dango-provider-config-'))
  const originalRoot = INSTALL_CONFIG.ROOT
  INSTALL_CONFIG.ROOT = root
  t.after(async () => {
    INSTALL_CONFIG.ROOT = originalRoot
    await fs.rm(root, { recursive: true, force: true })
  })
  return root
}

test('registry config defaults, round-trips, and is stored as JSON', async (t) => {
  const root = await withRoot(t)
  assert.deepEqual(await loadStoredRegistries(), {
    defaultEnabled: true,
    defaultUrl: '',
    matureEnabled: false,
    matureUrl: '',
    custom: [],
  })
  const stored = {
    defaultEnabled: false,
    defaultUrl: '',
    matureEnabled: true,
    matureUrl: 'https://mature.test/registry.json',
    custom: [
      { id: 'custom-1', name: 'Worker', url: 'https://w.test/registry.json', enabled: true },
    ],
  }
  await writeStoredRegistries(stored)
  assert.equal(providersConfigPath(), path.join(root, 'providers.json'))
  const text = await fs.readFile(providersConfigPath(), 'utf8')
  assert.equal(JSON.parse(text).custom[0].name, 'Worker')
  assert.equal(JSON.parse(text).matureEnabled, true)
  assert.deepEqual(await loadStoredRegistries(), stored)
})

test('legacy database settings migrate into the JSON file once', async (t) => {
  const root = await fs.mkdtemp(path.join(os.tmpdir(), 'dango-provider-config-'))
  const originalRoot = INSTALL_CONFIG.ROOT
  INSTALL_CONFIG.ROOT = root
  const db = await DatabaseWrapper.create(path.join(root, 'anime.db'))
  db.run(`CREATE TABLE IF NOT EXISTS settings (key TEXT NOT NULL, value TEXT, PRIMARY KEY (key))`)
  t.after(async () => {
    db.close()
    INSTALL_CONFIG.ROOT = originalRoot
    await fs.rm(root, { recursive: true, force: true })
  })
  await SettingsRepository.upsert(
    db,
    'providerRegistries',
    JSON.stringify({
      defaultEnabled: false,
      custom: [{ id: 'c', name: 'Private', url: 'C:\\private\\registry.json', enabled: true }],
    })
  )
  const migrated = await loadStoredRegistries(db)
  assert.equal(migrated.defaultEnabled, false)
  assert.equal(migrated.custom[0].name, 'Private')
  assert.equal(migrated.custom[0].url, 'C:\\private\\registry.json')
  assert.equal(await fs.stat(providersConfigPath()).then(() => true), true)
  assert.deepEqual(await loadStoredRegistries(), migrated)
})

test('a corrupt file falls back to defaults without throwing', async (t) => {
  await withRoot(t)
  await fs.writeFile(providersConfigPath(), '{ not json')
  assert.deepEqual(await loadStoredRegistries(), {
    defaultEnabled: true,
    defaultUrl: '',
    matureEnabled: false,
    matureUrl: '',
    custom: [],
  })
})
