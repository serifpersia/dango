import assert from 'node:assert/strict'
import { test } from 'node:test'
import { pickNextEpisode } from './watchlist.js'

test('pickNextEpisode resumes the started episode instead of the next one', () => {
  const episodes = ['1', '2', '3', '4', '5']
  const watched = [
    { episodeNumber: '1', currentTime: 100, duration: 100, watchedAt: '2026-01-01 10:00:00' },
    { episodeNumber: '5', currentTime: 3, duration: 100, watchedAt: '2026-01-01 11:00:00' },
  ]
  assert.equal(pickNextEpisode(episodes, watched), '5')
})

test('pickNextEpisode advances only after every watched episode is finished', () => {
  const watched = [
    { episodeNumber: '1', currentTime: 100, duration: 100 },
    { episodeNumber: '2', currentTime: 95, duration: 100 },
  ]
  assert.equal(pickNextEpisode(['1', '2', '3'], watched), '3')
})
