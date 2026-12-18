import assert from 'node:assert/strict'
import { afterEach, beforeEach, test } from 'node:test'
import type { DatabaseWrapper } from '../db.js'
import { createTestDb } from '../test-helpers.js'
import { WatchedEpisodesRepository } from './watched-episodes.repository.js'

let db: DatabaseWrapper
let cleanup: () => void

beforeEach(async () => {
  const t = await createTestDb()
  db = t.db
  cleanup = t.cleanup
})

afterEach(() => cleanup())

test('markCompleted keeps an explicit null watchedAt but still defaults when omitted', async () => {
  await WatchedEpisodesRepository.markCompleted(db, {
    showId: 'imported',
    episodeNumber: '1',
    watchedAt: null,
  })
  await WatchedEpisodesRepository.markCompleted(db, { showId: 'local', episodeNumber: '1' })

  const imported = db.get<{ watchedAt: string | null }>(
    'SELECT watchedAt FROM watched_episodes WHERE showId=?',
    ['imported']
  )
  const local = db.get<{ watchedAt: string | null }>(
    'SELECT watchedAt FROM watched_episodes WHERE showId=?',
    ['local']
  )

  assert.equal(imported?.watchedAt, null)
  assert.match(local?.watchedAt ?? '', /^\d{4}-\d{2}-\d{2} \d{2}:\d{2}:\d{2}$/)
})
