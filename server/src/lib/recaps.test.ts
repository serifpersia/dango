import assert from 'node:assert/strict'
import test from 'node:test'
import { createTestDb } from '../test-helpers.js'
import { getRecapNotifications, getRecapPeriod, getWatchRecap } from './recaps.js'
import { SettingsRepository } from '../repositories/settings.repository.js'

function insertShow(
  db: Awaited<ReturnType<typeof createTestDb>>['db'],
  show: {
    id: string
    name: string
    englishName?: string
    genres: string
    popularityScore: number
    type: string
    isAdult?: number
    status?: string
  }
) {
  db.run(
    `INSERT INTO shows_meta
      (id, name, englishName, thumbnail, episodeCount, genres, popularityScore, type, isAdult)
     VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)`,
    [
      show.id,
      show.name,
      show.englishName ?? show.name,
      '',
      12,
      show.genres,
      show.popularityScore,
      show.type,
      show.isAdult ?? 0,
    ]
  )
  if (show.status) {
    db.run('INSERT INTO watchlist (id, name, thumbnail, status) VALUES (?, ?, ?, ?)', [
      show.id,
      show.name,
      '',
      show.status,
    ])
  }
}

function insertWatch(
  db: Awaited<ReturnType<typeof createTestDb>>['db'],
  showId: string,
  episodeNumber: string,
  watchedAt: string,
  currentTime: number,
  duration = 0
) {
  db.run(
    `INSERT INTO watched_episodes (showId, episodeNumber, watchedAt, currentTime, duration)
     VALUES (?, ?, ?, ?, ?)`,
    [showId, episodeNumber, watchedAt, currentTime, duration]
  )
}

test('recap periods use correct date ranges and trigger windows', () => {
  const winter = getRecapPeriod(2026, 'winter')!
  assert.equal(winter.start, '2026-01-01 00:00:00')
  assert.equal(winter.end, '2026-04-01 00:00:00')
  assert.equal(winter.triggerStartDate, '2026-04-01')
  assert.equal(winter.triggerEndDate, '2026-04-08')

  const fall = getRecapPeriod(2026, 'fall')!
  assert.equal(fall.start, '2026-10-01 00:00:00')
  assert.equal(fall.end, '2027-01-01 00:00:00')
  assert.equal(fall.triggerStartDate, '2026-12-25')
  assert.equal(fall.triggerEndDate, '2027-01-01')

  const year = getRecapPeriod(2026, null)!
  assert.equal(year.start, '2026-01-01 00:00:00')
  assert.equal(year.end, '2027-01-01 00:00:00')
  assert.deepEqual(year.months, [1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12])
  assert.equal(getRecapPeriod(2026, 'winter')!.months.length, 3)
  assert.equal(getRecapPeriod(1969, 'fall'), null)
})

test('recap aggregates only watches in the requested period', async () => {
  const { db, cleanup } = await createTestDb('recap.db')
  try {
    insertShow(db, {
      id: 'show1',
      name: 'Show One',
      genres: '["Action","Fantasy"]',
      popularityScore: 80,
      type: 'TV',
      status: 'Watching',
    })
    insertShow(db, {
      id: 'show2',
      name: 'Show Two',
      genres: '["Romance"]',
      popularityScore: 40,
      type: 'MOVIE',
      status: 'Completed',
    })
    insertWatch(db, 'show1', '1', '2026-01-10 20:00:00', 1200, 1440)
    insertWatch(db, 'show1', '2', '2026-01-11 20:00:00', 1200, 1440)
    insertWatch(db, 'show2', '1', '2026-03-31 23:00:00', 0, 0)
    insertWatch(db, 'show1', '3', '2027-01-01 00:00:00', 1200, 1440)

    const recap = await getWatchRecap(db, 2026, 'winter')
    assert.equal(recap.hasData, true)
    assert.equal(recap.totalEpisodes, 3)
    assert.equal(recap.totalShows, 2)
    assert.equal(recap.totalSeconds, 8400)
    assert.equal(recap.activeDays, 2)
    assert.equal(recap.longestStreak, 2)
    assert.equal(recap.avgSessionMinutes, 47)
    assert.equal(recap.completedShows, 1)
    assert.equal(recap.persona, 'Romance Anime Fan')
    assert.equal(recap.popularityScore, 6)
    assert.deepEqual(recap.busiestDay, { day: '2026-01-10', count: 1 })
    assert.equal(recap.favoriteHour, 20)
    assert.equal(recap.topShows[0].id, 'show2')
    assert.equal(recap.topShows[0].seconds, 6000)
    assert.equal(recap.topGenres[0].name, 'Romance')
    assert.equal(recap.topGenres[0].episodes, 1)
    assert.equal(recap.formats[0].type, 'TV')
    assert.deepEqual(recap.monthly, [
      { month: '01', seconds: 2400 },
      { month: '02', seconds: 0 },
      { month: '03', seconds: 6000 },
    ])
    assert.equal(recap.availableYears.includes(2026), true)

    const fall = await getWatchRecap(db, 2026, 'fall')
    assert.equal(fall.hasData, false)
    assert.equal(fall.totalEpisodes, 0)

    const nextWinter = await getWatchRecap(db, 2027, 'winter')
    assert.equal(nextWinter.totalEpisodes, 1)
    assert.equal(nextWinter.topShows[0].id, 'show1')
  } finally {
    cleanup()
  }
})

test('recap notifications appear only inside trigger windows with activity and respect dismissal', async () => {
  const { db, cleanup } = await createTestDb('recap-notify.db')
  try {
    insertShow(db, {
      id: 'show1',
      name: 'Show One',
      genres: '["Action"]',
      popularityScore: 80,
      type: 'TV',
    })
    insertWatch(db, 'show1', '1', '2026-02-01 12:00:00', 1200, 1440)

    const winter = await getRecapNotifications(db, new Date(2026, 3, 2, 12))
    assert.equal(winter.length, 1)
    assert.equal(winter[0].id, 'recap-2026-winter')
    assert.equal(winter[0].type, 'recap')
    assert.equal(winter[0].title, 'Winter 2026 recap is ready')

    assert.equal((await getRecapNotifications(db, new Date(2026, 3, 8, 0))).length, 0)
    assert.equal((await getRecapNotifications(db, new Date(2026, 0, 1, 12))).length, 0)

    insertWatch(db, 'show1', '2', '2026-10-15 12:00:00', 1200, 1440)
    const december = await getRecapNotifications(db, new Date(2026, 11, 25, 12))
    assert.deepEqual(
      december.map((n) => n.id),
      ['recap-2026-fall', 'recap-2026-year']
    )

    await SettingsRepository.upsert(db, 'recapDismissed:recap-2026-fall', 'dismissed')
    const afterDismiss = await getRecapNotifications(db, new Date(2026, 11, 25, 12))
    assert.deepEqual(
      afterDismiss.map((n) => n.id),
      ['recap-2026-year']
    )

    await SettingsRepository.upsert(db, 'recapDismissed:recap-2026-year', 'dismissed')
    assert.equal((await getRecapNotifications(db, new Date(2026, 11, 25, 12))).length, 0)
  } finally {
    cleanup()
  }
})

test('recap notifications skip periods with no watch activity', async () => {
  const { db, cleanup } = await createTestDb('recap-empty.db')
  try {
    const notifications = await getRecapNotifications(db, new Date(2026, 11, 25, 12))
    assert.equal(notifications.length, 0)
  } finally {
    cleanup()
  }
})
