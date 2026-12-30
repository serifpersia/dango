import assert from 'node:assert/strict'
import fs from 'node:fs'
import os from 'node:os'
import path from 'node:path'
import { test } from 'node:test'
import { INSTALL_CONFIG } from './config.js'
import { createTestDb } from './test-helpers.js'
import {
  computeTablesRevision,
  exportTables,
  importTables,
  mergeTables,
  readPayloadRevision,
  readPayloadVersion,
  type SyncPayload,
  type SyncRow,
} from './sync-payload.js'

test('content revisions ignore row and column order but change with data', () => {
  const names = ['watchlist', 'settings', 'sync_metadata'] as const
  const a = computeTablesRevision(
    {
      watchlist: [
        { name: 'B', id: '2' },
        { id: '1', name: 'A' },
      ],
      settings: [{ value: 'dark', key: 'theme' }],
      sync_metadata: [{ key: 'db_version', value: 1 }],
    },
    names
  )
  const b = computeTablesRevision(
    {
      watchlist: [
        { id: '1', name: 'A' },
        { id: '2', name: 'B' },
      ],
      settings: [{ key: 'theme', value: 'dark' }],
      sync_metadata: [{ key: 'db_version', value: 999 }],
    },
    names
  )
  const changed = computeTablesRevision(
    {
      watchlist: [{ id: '1', name: 'A' }],
      settings: [{ key: 'theme', value: 'dark' }],
      sync_metadata: [{ key: 'db_version', value: 1 }],
    },
    names
  )
  assert.match(a, /^sha256:[0-9a-f]{64}$/)
  assert.equal(a, b)
  assert.notEqual(a, changed)
})

test('legacy payloads get a revision computed from their sync tables', () => {
  const payload: SyncPayload = {
    version: 7,
    exportedAt: '2026-01-01T00:00:00.000Z',
    tables: {
      watchlist: [{ id: '1', name: 'A' }],
      sync_metadata: [{ key: 'db_version', value: 7 }],
    },
  }
  assert.equal(readPayloadVersion(payload), 7)
  assert.equal(
    readPayloadRevision(payload, ['watchlist', 'sync_metadata']),
    readPayloadRevision(
      {
        ...payload,
        revision: 'ignored',
      },
      ['watchlist', 'sync_metadata']
    )
  )
})

test('exports drop local sync state while keeping db_version and metadata', async () => {
  const { db, cleanup } = await createTestDb()
  const tables = ['watchlist', 'settings', 'sync_metadata'] as const
  try {
    db.run("INSERT INTO sync_metadata (key, value) VALUES ('local_sync_revision', 'sha256:abc')")
    db.run("INSERT INTO sync_metadata (key, value) VALUES ('local_sync_base', '{\"tables\":{}}')")
    db.run("INSERT INTO sync_metadata (key, value) VALUES ('local_dirty', 1)")
    db.run("UPDATE sync_metadata SET value = 42 WHERE key = 'db_version'")
    db.run("INSERT INTO settings (key, value) VALUES ('theme', 'dark')")
    db.run("INSERT INTO settings (key, value) VALUES ('tracker_mal_tokens', 'secret')")

    const payload = exportTables(db, tables)
    assert.equal(payload.version, 42)
    assert.equal(payload.tables.settings.length, 1)
    assert.equal(payload.tables.settings[0].key, 'theme')
    assert.deepEqual({ ...payload.tables.sync_metadata[0] }, { key: 'db_version', value: 42 })
    assert.equal(payload.revision, readPayloadRevision(payload, tables))
  } finally {
    cleanup()
  }
})

test('import preserves local sync state only when asked', async () => {
  const { db, cleanup } = await createTestDb()
  const tables = ['watchlist', 'settings', 'sync_metadata'] as const
  const originalRoot = INSTALL_CONFIG.ROOT
  const tempRoot = fs.mkdtempSync(path.join(os.tmpdir(), 'dango-sync-import-'))
  INSTALL_CONFIG.ROOT = tempRoot
  try {
    db.run("INSERT INTO sync_metadata (key, value) VALUES ('local_sync_revision', 'sha256:keep')")
    const payload = exportTables(db, tables)
    importTables(db, tables, payload, {
      libraryTables: ['watchlist'],
      backupName: 'test-preserve-backup.db',
      preserveLocalState: true,
    })
    assert.equal(
      db.get<{ value: string }>("SELECT value FROM sync_metadata WHERE key = 'local_sync_revision'")
        ?.value,
      'sha256:keep'
    )
    importTables(db, tables, payload, {
      libraryTables: ['watchlist'],
      backupName: 'test-clear-backup.db',
    })
    assert.equal(
      db.get("SELECT value FROM sync_metadata WHERE key = 'local_sync_revision'"),
      undefined
    )
  } finally {
    INSTALL_CONFIG.ROOT = originalRoot
    fs.rmSync(tempRoot, { recursive: true, force: true })
    cleanup()
  }
})

test('three-way merge keeps one-sided edits, adds and deletes', () => {
  const base: Record<string, SyncRow[]> = {
    watchlist: [
      { id: 'a', status: 'Watching' },
      { id: 'b', status: 'Watching' },
      { id: 'c', status: 'Watching' },
    ],
  }
  const local: Record<string, SyncRow[]> = {
    watchlist: [
      { id: 'a', status: 'Completed' },
      { id: 'c', status: 'Watching' },
      { id: 'd', status: 'Watching' },
    ],
  }
  const remote: Record<string, SyncRow[]> = {
    watchlist: [
      { id: 'a', status: 'Watching' },
      { id: 'b', status: 'Watching' },
      { id: 'c', status: 'On Hold' },
    ],
  }
  const { tables, conflicts } = mergeTables(
    ['watchlist', 'sync_metadata'] as const,
    base,
    local,
    remote,
    () => ['id']
  )
  assert.equal(conflicts, 0)
  assert.deepEqual(tables.watchlist, [
    { id: 'a', status: 'Completed' },
    { id: 'c', status: 'On Hold' },
    { id: 'd', status: 'Watching' },
  ])
})

test('conflict resolution is deterministic and prefers the newer row timestamp', () => {
  const base: Record<string, SyncRow[]> = {
    watched_episodes: [
      { showId: 's', episodeNumber: '1', currentTime: 10, watchedAt: '2026-01-01T00:00:00Z' },
    ],
  }
  const left: Record<string, SyncRow[]> = {
    watched_episodes: [
      { showId: 's', episodeNumber: '1', currentTime: 20, watchedAt: '2026-01-02T00:00:00Z' },
    ],
  }
  const right: Record<string, SyncRow[]> = {
    watched_episodes: [
      { showId: 's', episodeNumber: '1', currentTime: 30, watchedAt: '2026-01-03T00:00:00Z' },
    ],
  }
  const keys = () => ['showId', 'episodeNumber']
  const a = mergeTables(['watched_episodes'] as const, base, left, right, keys)
  const b = mergeTables(['watched_episodes'] as const, base, right, left, keys)
  assert.equal(a.conflicts, 1)
  assert.equal(b.conflicts, 1)
  assert.deepEqual(a.tables.watched_episodes, b.tables.watched_episodes)
  assert.equal(a.tables.watched_episodes[0].currentTime, 30)
})

test('a conflict between a delete and an edit keeps the edited row on both sides', () => {
  const base: Record<string, SyncRow[]> = {
    watchlist: [{ id: 'a', name: 'Show' }],
  }
  const deleted: Record<string, SyncRow[]> = { watchlist: [] }
  const edited: Record<string, SyncRow[]> = { watchlist: [{ id: 'a', name: 'Renamed' }] }
  const keys = () => ['id']
  const one = mergeTables(['watchlist'] as const, base, deleted, edited, keys)
  const two = mergeTables(['watchlist'] as const, base, edited, deleted, keys)
  assert.deepEqual(one.tables.watchlist, [{ id: 'a', name: 'Renamed' }])
  assert.deepEqual(two.tables.watchlist, [{ id: 'a', name: 'Renamed' }])
})
