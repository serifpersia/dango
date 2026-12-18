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

test('performWriteTransactionAsync commits the work and bumps db_version', async () => {
  const before = db.get<{ value: number }>(
    `SELECT value FROM sync_metadata WHERE key='db_version'`
  )?.value

  await performWriteTransactionAsync(db, async (tx) => {
    tx.run(`INSERT INTO settings (key,value) VALUES ('k','v')`)
  })

  assert.equal(
    db.get<{ value: number }>(`SELECT value FROM sync_metadata WHERE key='db_version'`)?.value,
    (before ?? 0) + 1
  )
  assert.equal(db.get<{ value: string }>(`SELECT value FROM settings WHERE key='k'`)?.value, 'v')
})

test('performWriteTransactionAsync rolls back when the work throws', async () => {
  const before = db.get<{ value: number }>(
    `SELECT value FROM sync_metadata WHERE key='db_version'`
  )?.value

  await assert.rejects(
    performWriteTransactionAsync(db, async (tx) => {
      tx.run(`INSERT INTO settings (key,value) VALUES ('k','v')`)
      throw new Error('boom')
    })
  )

  assert.equal(db.get(`SELECT value FROM settings WHERE key='k'`), undefined)
  assert.equal(
    db.get<{ value: number }>(`SELECT value FROM sync_metadata WHERE key='db_version'`)?.value,
    before
  )
})

test('no-op transactions do not bump db_version or run the write hook', async () => {
  const before = db.get<{ value: number }>(
    `SELECT value FROM sync_metadata WHERE key='db_version'`
  )?.value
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
  assert.equal(
    db.get<{ value: number }>(`SELECT value FROM sync_metadata WHERE key='db_version'`)?.value,
    (before ?? 0) + 1
  )
})

test('frozen mode skips writes, version bump and the write hook', async () => {
  const before = db.get<{ value: number }>(
    `SELECT value FROM sync_metadata WHERE key='db_version'`
  )?.value
  let hookCalls = 0
  setAfterWriteHook(() => {
    hookCalls += 1
  })
  setFrozen(true)
  await performWriteTransactionAsync(db, async (tx) => {
    tx.run(`INSERT INTO settings (key,value) VALUES ('k','v')`)
  })
  assert.equal(db.get(`SELECT value FROM settings WHERE key='k'`), undefined)
  assert.equal(
    db.get<{ value: number }>(`SELECT value FROM sync_metadata WHERE key='db_version'`)?.value,
    before
  )
  assert.equal(hookCalls, 0)
  await performWriteTransactionAsync(
    db,
    async (tx) => {
      tx.run(`INSERT INTO settings (key,value) VALUES ('k','v')`)
    },
    { allowWhenFrozen: true }
  )
  assert.equal(db.get<{ value: string }>(`SELECT value FROM settings WHERE key='k'`)?.value, 'v')
  assert.equal(hookCalls, 1)
})

test('the per-kind wrapper bumps db_version like the generic one', async () => {
  const before = db.get<{ value: number }>(
    `SELECT value FROM sync_metadata WHERE key='db_version'`
  )?.value

  await performAsmrWriteTransactionAsync(db, async (tx) => {
    tx.run(`INSERT INTO settings (key,value) VALUES ('k','v')`)
  })

  assert.equal(
    db.get<{ value: number }>(`SELECT value FROM sync_metadata WHERE key='db_version'`)?.value,
    (before ?? 0) + 1
  )
})
