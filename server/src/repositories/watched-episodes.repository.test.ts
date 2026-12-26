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

test('getContinueWatching prefers fresh shows_meta titles over watchlist', async () => {
  db.run(
    `INSERT INTO watchlist (id,name,thumbnail,status,nativeName,englishName,type) VALUES ('a','Stale','Old Thumb','Watching','Old Native','Old English','TV')`
  )
  db.run(
    `INSERT INTO shows_meta (id,name,thumbnail,nativeName,englishName,type) VALUES ('a','Fresh','Fresh Thumb','Fresh Native','Fresh English','TV')`
  )
  await WatchedEpisodesRepository.markCompleted(db, { showId: 'a', episodeNumber: '1' })

  const rows = await WatchedEpisodesRepository.getContinueWatching(db)

  assert.equal(rows[0]?.name, 'Fresh')
  assert.equal(rows[0]?.thumbnail, 'Fresh Thumb')
  assert.equal(rows[0]?.nativeName, 'Fresh Native')
  assert.equal(rows[0]?.englishName, 'Fresh English')
  assert.equal(rows[0]?.type, 'TV')
})
