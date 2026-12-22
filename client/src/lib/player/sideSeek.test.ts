import { expect, it } from 'vitest'
import { sideAt, sideSeekStep } from './sideSeek'

it('maps clicks to left, center, and right zones', () => {
  expect(sideAt(10, 100)).toBe(-1)
  expect(sideAt(50, 100)).toBe(0)
  expect(sideAt(90, 100)).toBe(1)
  expect(sideAt(10, 0)).toBe(0)
})

it('grows the seek chain like the native player and clamps to the media', () => {
  expect(sideSeekStep(2, 0, 1, 30, 120)).toEqual({ total: 5, target: 35, step: 5 })
  expect(sideSeekStep(3, 5, 1, 35, 120)).toEqual({ total: 10, target: 40, step: 5 })
  expect(sideSeekStep(4, 10, 1, 40, 120)).toEqual({ total: 20, target: 50, step: 10 })
  expect(sideSeekStep(2, 0, -1, 2, 120)).toEqual({ total: -5, target: 0, step: 5 })
  expect(sideSeekStep(2, 0, 1, 118, 120)).toEqual({ total: 5, target: 120, step: 5 })
  expect(sideSeekStep(20, 60, 1, 100, 120)).toEqual({ total: 60, target: 100, step: 0 })
})
