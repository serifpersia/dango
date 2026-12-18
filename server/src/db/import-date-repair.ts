import type { DatabaseWrapper } from '../db.js'

const MIN_ROWS = 100
const MIN_SHOWS = 10

export function repairBulkImportDates(db: DatabaseWrapper): number {
  const clusters = db.all<{ watchedAt: string; rows: number }>(`
    SELECT watchedAt, COUNT(*) AS rows
    FROM watched_episodes
    WHERE watchedAt IS NOT NULL
    GROUP BY watchedAt
    HAVING COUNT(*) >= ${MIN_ROWS}
       AND COUNT(DISTINCT showId) >= ${MIN_SHOWS}
       AND SUM(CASE WHEN currentTime = 0 AND duration = 0 THEN 1 ELSE 0 END) = COUNT(*)
  `)

  const total = clusters.reduce((sum, cluster) => sum + cluster.rows, 0)
  if (total === 0) return 0

  db.serialize(() => {
    for (const cluster of clusters) {
      db.run('UPDATE watched_episodes SET watchedAt = NULL WHERE watchedAt = ?', [
        cluster.watchedAt,
      ])
    }
  })

  return total
}
