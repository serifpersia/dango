import assert from 'node:assert/strict'
import { afterEach, beforeEach, test } from 'node:test'
import type { DatabaseWrapper } from '../db.js'
import { createTestDb } from '../test-helpers.js'
import { repairBulkImportDates } from './import-date-repair.js'

let db: DatabaseWrapper
let cleanup: () => void

beforeEach(async () => {
  const t = await createTestDb()
  db = t.db
  cleanup = t.cleanup
})

afterEach(() => cleanup())

function seed(prefix: string, shows: number, episodes: number, watchedAt: string): void {
  for (let show = 1; show <= shows; show++) {
    for (let ep = 1; ep <= episodes; ep++) {
      db.run('INSERT INTO watched_episodes (showId,episodeNumber,watchedAt) VALUES (?,?,?)', [
        `${prefix}-${show}`,
        String(ep),
        watchedAt,
      ])
    }
  }
}

test('repairBulkImportDates clears only large zero-playback same-second clusters', () => {
  seed('bulk', 12, 10, '2026-08-31 12:50:12')
  seed('small', 5, 10, '2026-08-31 12:32:27')
  seed('played', 12, 10, '2026-08-31 11:28:04')
  db.run(
    "UPDATE watched_episodes SET currentTime = 60, duration = 1440 WHERE showId = 'played-1' AND episodeNumber = '1'"
  )

  assert.equal(repairBulkImportDates(db), 120)

  assert.equal(
    db.get<{ n: number }>(
      "SELECT COUNT(*) AS n FROM watched_episodes WHERE showId LIKE 'bulk-%' AND watchedAt IS NULL"
    )?.n,
    120
  )
  assert.equal(
    db.get<{ n: number }>(
      "SELECT COUNT(*) AS n FROM watched_episodes WHERE showId LIKE 'small-%' AND watchedAt IS NOT NULL"
    )?.n,
    50
  )
  assert.equal(
    db.get<{ n: number }>(
      "SELECT COUNT(*) AS n FROM watched_episodes WHERE showId LIKE 'played-%' AND watchedAt IS NOT NULL"
    )?.n,
    120
  )
})
