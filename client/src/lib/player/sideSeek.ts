export type Side = -1 | 0 | 1

export function sideAt(x: number, width: number): Side {
  if (width <= 0) return 0
  if (x < width * 0.35) return -1
  if (x > width * 0.65) return 1
  return 0
}

export function sideSeekStep(
  streak: number,
  total: number,
  side: -1 | 1,
  base: number,
  duration: number
) {
  const amount = Math.min(15, 5 * (1 + Math.floor((streak - 2) / 2)))
  const nextTotal = Math.min(60, Math.max(-60, total + side * amount))
  const step = Math.abs(nextTotal - total)
  const raw = base + side * step
  const target = duration > 0 ? Math.min(duration, Math.max(0, raw)) : Math.max(0, raw)
  return { total: nextTotal, target, step }
}
