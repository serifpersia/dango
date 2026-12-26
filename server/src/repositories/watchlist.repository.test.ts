import assert from 'node:assert/strict'
import { afterEach, beforeEach, test } from 'node:test'
import type { DatabaseWrapper } from '../db.js'
import { WatchlistRepository } from './watchlist.repository.js'
import { createTestDb } from '../test-helpers.js'

let db: DatabaseWrapper
let cleanup: () => void

beforeEach(async () => {
  const t = await createTestDb()
  db = t.db
  cleanup = t.cleanup
})

afterEach(() => cleanup())

test('getAll prefers fresh shows_meta titles over stale watchlist fields', async () => {
  db.run(
    `INSERT INTO watchlist (id,name,thumbnail,status,nativeName,englishName,type) VALUES ('a','Stale','Old Thumb','Watching','Old Native','Old English','TV')`
  )
  db.run(
    `INSERT INTO shows_meta (id,name,thumbnail,nativeName,englishName,type) VALUES ('a','Fresh','Fresh Thumb','Fresh Native','Fresh English','TV')`
  )

  const rows = await WatchlistRepository.getAll(db)

  assert.equal(rows[0]?.name, 'Fresh')
  assert.equal(rows[0]?.thumbnail, 'Fresh Thumb')
  assert.equal(rows[0]?.nativeName, 'Fresh Native')
  assert.equal(rows[0]?.englishName, 'Fresh English')
  assert.equal(rows[0]?.type, 'TV')
  assert.equal(rows[0]?.status, 'Watching')
})

test('getWatchingShows prefers fresh shows_meta titles for notifications', async () => {
  db.run(
    `INSERT INTO watchlist (id,name,thumbnail,status,nativeName,englishName) VALUES ('a','Stale','Old Thumb','Watching','Old Native','Old English')`
  )
  db.run(
    `INSERT INTO shows_meta (id,name,thumbnail,nativeName,englishName) VALUES ('a','Fresh','Fresh Thumb','Fresh Native','Fresh English')`
  )

  const rows = await WatchlistRepository.getWatchingShows(db)

  assert.equal(rows[0]?.name, 'Fresh')
  assert.equal(rows[0]?.thumbnail, 'Fresh Thumb')
  assert.equal(rows[0]?.nativeName, 'Fresh Native')
  assert.equal(rows[0]?.englishName, 'Fresh English')
})

test('updateMetadata overwrites stale fields but keeps them when fresh values are empty', async () => {
  db.run(
    `INSERT INTO watchlist (id,name,thumbnail,status,nativeName,englishName,type) VALUES ('a','Stale','Old Thumb','Watching','Old Native','Old English','TV')`
  )

  await WatchlistRepository.updateMetadata(db, 'a', {
    name: 'Fresh',
    thumbnail: 'Fresh Thumb',
    nativeName: '',
    englishName: undefined,
    type: 'Movie',
  })

  const row = db.get<{
    name: string
    thumbnail: string
    nativeName: string
    englishName: string
    type: string
  }>('SELECT name,thumbnail,nativeName,englishName,type FROM watchlist WHERE id=?', ['a'])

  assert.equal(row?.name, 'Fresh')
  assert.equal(row?.thumbnail, 'Fresh Thumb')
  assert.equal(row?.nativeName, 'Old Native')
  assert.equal(row?.englishName, 'Old English')
  assert.equal(row?.type, 'Movie')
})
