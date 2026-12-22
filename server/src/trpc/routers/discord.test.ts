import assert from 'node:assert/strict'
import { test } from 'node:test'
import {
  clearBridgedPresence,
  getBridgedPresence,
  presenceInput,
  recordBridgedPage,
  recordBridgedPresence,
  touchBridgedPresence,
} from './discord.js'

const parse = async (value: unknown) => {
  const result = await presenceInput()['~standard'].validate(value)
  assert.ok('value' in result)
  return result.value
}

test('the presence input keeps the known fields and drops the rest', async () => {
  const parsed = await parse({
    title: 'Show',
    episodeLabel: 'S01E02',
    isPlaying: true,
    isAdult: false,
    currentTime: 12.5,
    duration: '90',
    thumbnails: ['a', '', 'b'],
    sessionId: 'abc',
    somethingElse: 'dropped',
  })
  assert.deepEqual(parsed, {
    title: 'Show',
    episodeLabel: 'S01E02',
    isPlaying: true,
    isAdult: false,
    currentTime: 12.5,
    duration: 90,
    thumbnails: ['a', 'b'],
    sessionId: 'abc',
  })
})

test('the presence input takes an empty object and never a number', async () => {
  assert.deepEqual(await parse({}), {})
  assert.deepEqual(await parse(undefined), {})
  const bad = await presenceInput()['~standard'].validate(42)
  assert.ok('issues' in bad)
})

test('bridged presence follows heartbeats, expires, and clears by session', () => {
  recordBridgedPresence({
    sessionId: 'web-1',
    title: 'Show',
    state: 'Episode 3',
    isListening: false,
    isPlaying: true,
    isAdult: false,
    currentTime: 10,
    duration: 100,
    image: '',
    thumbnails: [],
  })
  const bridged = getBridgedPresence() as { title?: string } | null
  assert.equal(bridged?.title, 'Show')
  assert.equal(getBridgedPresence(Date.now() + 41000), null)
  touchBridgedPresence('web-1')
  assert.ok(getBridgedPresence())
  clearBridgedPresence('other')
  assert.ok(getBridgedPresence())
  clearBridgedPresence('web-1')
  assert.equal(getBridgedPresence(), null)
})

test('bridged page yields to playback presence and follows its session', () => {
  clearBridgedPresence()
  recordBridgedPage('web-2', 'home-anime')
  const page = getBridgedPresence() as { page?: string } | null
  assert.equal(page?.page, 'home-anime')
  recordBridgedPresence({
    sessionId: 'web-2',
    title: 'Show',
    state: 'S01E02',
    isListening: false,
    isPlaying: true,
    isAdult: false,
    currentTime: 1,
    duration: 2,
    image: '',
    thumbnails: [],
  })
  const activity = getBridgedPresence() as { title?: string } | null
  assert.equal(activity?.title, 'Show')
  touchBridgedPresence('web-2', true)
  assert.equal(getBridgedPresence(), null)
})
