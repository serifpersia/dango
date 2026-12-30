import type { DatabaseWrapper } from '../db.js'
import { runTx } from './drizzle.js'
import { isFrozen } from '../frozen.js'

let afterWriteHook: ((db: DatabaseWrapper) => void) | null = null

export function setAfterWriteHook(hook: ((db: DatabaseWrapper) => void) | null): void {
  afterWriteHook = hook
}

export async function performWriteTransactionAsync(
  db: DatabaseWrapper,
  runnable: (tx: DatabaseWrapper) => Promise<void>,
  opts?: { allowWhenFrozen?: boolean }
): Promise<boolean> {
  if (isFrozen() && !opts?.allowWhenFrozen) return false
  let changed = false
  await runTx(db, async (tx) => {
    const before = tx.get<{ n: number }>('SELECT total_changes() AS n')?.n ?? 0
    await runnable(tx)
    const after = tx.get<{ n: number }>('SELECT total_changes() AS n')?.n ?? 0
    if (after > before) {
      tx.run(
        "INSERT INTO sync_metadata (key, value) VALUES ('local_dirty', 1) ON CONFLICT(key) DO UPDATE SET value = 1"
      )
      changed = true
    }
  })
  if (changed) afterWriteHook?.(db)
  return changed
}

export async function performMangaWriteTransactionAsync(
  db: DatabaseWrapper,
  runnable: (tx: DatabaseWrapper) => Promise<void>,
  opts?: { allowWhenFrozen?: boolean }
): Promise<void> {
  await performWriteTransactionAsync(db, runnable, opts)
}

export async function performTvWriteTransactionAsync(
  db: DatabaseWrapper,
  runnable: (tx: DatabaseWrapper) => Promise<void>,
  opts?: { allowWhenFrozen?: boolean }
): Promise<void> {
  await performWriteTransactionAsync(db, runnable, opts)
}

export async function performAsmrWriteTransactionAsync(
  db: DatabaseWrapper,
  runnable: (tx: DatabaseWrapper) => Promise<void>,
  opts?: { allowWhenFrozen?: boolean }
): Promise<void> {
  await performWriteTransactionAsync(db, runnable, opts)
}
