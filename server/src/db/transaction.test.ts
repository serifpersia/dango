import assert from 'node:assert/strict'
import { afterEach, beforeEach, test } from 'node:test'
import type { DatabaseWrapper } from '../db.js'
import {
  performAsmrWriteTransactionAsync,
  performWriteTransactionAsync,
  setAfterWriteHook,
} from './transaction.js'
import { createTestDb } from '../test-helpers.js'
import { setFrozen } from '../frozen.js'

let db: DatabaseWrapper
let cleanup: () => void

function localDirty(): number | string | undefined {
  return db.get<{ value: number | string }>(
    `SELECT value FROM sync_metadata WHERE key='local_dirty'`
  )?.value
}

function dbVersion(): number | undefined {
  return db.get<{ value: number }>(`SELECT value FROM sync_metadata WHERE key='db_version'`)?.value
}

beforeEach(async () => {
  const t = await createTestDb()
  db = t.db
  cleanup = t.cleanup
})

afterEach(() => {
  setFrozen(false)
  setAfterWriteHook(null)
  cleanup()
})

test('performWriteTransactionAsync commits the work and marks local_dirty', async () => {
  const versionBefore = dbVersion()

  await performWriteTransactionAsync(db, async (tx) => {
    tx.run(`INSERT INTO settings (key,value) VALUES ('k','v')`)
  })

  assert.equal(Number(localDirty()), 1)
  assert.equal(dbVersion(), versionBefore)
  assert.equal(db.get<{ value: string }>(`SELECT value FROM settings WHERE key='k'`)?.value, 'v')
})

test('performWriteTransactionAsync rolls back when the work throws', async () => {
  const versionBefore = dbVersion()

  await assert.rejects(
    performWriteTransactionAsync(db, async (tx) => {
      tx.run(`INSERT INTO settings (key,value) VALUES ('k','v')`)
      throw new Error('boom')
    })
  )

  assert.equal(db.get(`SELECT value FROM settings WHERE key='k'`), undefined)
  assert.equal(dbVersion(), versionBefore)
  assert.equal(localDirty(), undefined)
})

test('no-op transactions do not mark local_dirty or run the write hook', async () => {
  const versionBefore = dbVersion()
  let hookCalls = 0
  setAfterWriteHook(() => {
    hookCalls += 1
  })

  assert.equal(
    await performWriteTransactionAsync(db, async (tx) => {
      tx.run(`INSERT OR IGNORE INTO settings (key,value) VALUES ('existing','v')`)
    }),
    true
  )
  assert.equal(hookCalls, 1)
  assert.equal(
    await performWriteTransactionAsync(db, async (tx) => {
      tx.run(`INSERT OR IGNORE INTO settings (key,value) VALUES ('existing','v')`)
    }),
    false
  )
  assert.equal(hookCalls, 1)
  assert.equal(Number(localDirty()), 1)
  assert.equal(dbVersion(), versionBefore)
})

test('frozen mode skips writes, dirty marking and the write hook', async () => {
  const versionBefore = dbVersion()
  let hookCalls = 0
  setAfterWriteHook(() => {
    hookCalls += 1
  })
  setFrozen(true)
  await performWriteTransactionAsync(db, async (tx) => {
    tx.run(`INSERT INTO settings (key,value) VALUES ('k','v')`)
  })
  assert.equal(db.get(`SELECT value FROM settings WHERE key='k'`), undefined)
  assert.equal(dbVersion(), versionBefore)
  assert.equal(localDirty(), undefined)
  assert.equal(hookCalls, 0)
  await performWriteTransactionAsync(
    db,
    async (tx) => {
      tx.run(`INSERT INTO settings (key,value) VALUES ('k','v')`)
    },
    { allowWhenFrozen: true }
  )
  assert.equal(db.get<{ value: string }>(`SELECT value FROM settings WHERE key='k'`)?.value, 'v')
  assert.equal(Number(localDirty()), 1)
  assert.equal(hookCalls, 1)
})

test('the per-kind wrapper marks local_dirty like the generic one', async () => {
  const versionBefore = dbVersion()

  await performAsmrWriteTransactionAsync(db, async (tx) => {
    tx.run(`INSERT INTO settings (key,value) VALUES ('k','v')`)
  })

  assert.equal(Number(localDirty()), 1)
  assert.equal(dbVersion(), versionBefore)
})
