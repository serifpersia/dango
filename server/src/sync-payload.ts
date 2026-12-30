import crypto from 'crypto'
import path from 'path'
import logger from './logger.js'
import { CONFIG } from './config.js'
import type { DatabaseWrapper } from './db.js'
import { dbAll, dbGet } from './utils/db-utils.js'
import { isTempSyncRow } from './lib/temp-ids.js'
import { isLocalTrackerSetting } from './lib/tracker/local-settings.js'

const log = logger.child({ module: 'SyncPayload' })

export type SyncRow = Record<string, string | number | null>
export type SyncPayload<TTable extends string = string> = {
  version: number
  revision?: string
  savedAt?: string
  exportedAt: string
  tables: Record<TTable, SyncRow[]>
}

export const ANIME_SYNC_TABLES = [
  'watchlist',
  'watched_episodes',
  'queue',
  'settings',
  'shows_meta',
  'sync_metadata',
  'dismissed_notifications',
  'discovered_notifications',
] as const

export const MANGA_SYNC_TABLES = ['manga_library', 'manga_progress', 'sync_metadata'] as const

export const TV_SYNC_TABLES = ['tv_library', 'tv_progress', 'sync_metadata'] as const

export const ASMR_SYNC_TABLES = ['asmr_library', 'asmr_progress', 'sync_metadata'] as const

function shouldExportRow(table: string, row: SyncRow): boolean {
  if (isTempSyncRow(row)) return false
  if (table === 'settings' && isLocalTrackerSetting(row.key)) return false
  if (table === 'sync_metadata' && row.key !== 'db_version') return false
  return true
}

function canonicalCell(value: SyncRow[string] | undefined): string | number | null {
  return value === undefined || value === null ? null : value
}

export function canonicalRow(row: SyncRow): string {
  return JSON.stringify(
    Object.keys(row)
      .sort()
      .map((key) => [key, canonicalCell(row[key])])
  )
}

export function computeTablesRevision(
  tables: Record<string, SyncRow[] | undefined>,
  tableNames: readonly string[]
): string {
  const canonical = tableNames
    .filter((table) => table !== 'sync_metadata')
    .map((table) => [
      table,
      (tables[table] ?? [])
        .filter((row) => shouldExportRow(table, row))
        .map(canonicalRow)
        .sort(),
    ])
  return `sha256:${crypto.createHash('sha256').update(JSON.stringify(canonical)).digest('hex')}`
}

export function readPayloadRevision<TTable extends string>(
  payload: SyncPayload<TTable>,
  tableNames?: readonly TTable[]
): string {
  const names = tableNames ?? (Object.keys(payload.tables) as TTable[])
  return computeTablesRevision(payload.tables as Record<string, SyncRow[] | undefined>, names)
}

export function emptyTables<TTable extends string>(
  tableNames: readonly TTable[]
): Record<TTable, SyncRow[]> {
  const out = {} as Record<TTable, SyncRow[]>
  for (const table of tableNames) out[table] = []
  return out
}

export function emptyRevision(tableNames: readonly string[]): string {
  return computeTablesRevision({}, tableNames)
}

export function shortRevision(revision: string): string {
  return revision.replace(/^sha256:/, '').slice(0, 12)
}

export function createSyncPayload<TTable extends string>(
  tables: Record<TTable, SyncRow[]>,
  tableNames: readonly TTable[],
  version: number,
  savedAt = new Date().toISOString()
): SyncPayload<TTable> {
  return {
    version,
    revision: computeTablesRevision(tables, tableNames),
    savedAt,
    exportedAt: savedAt,
    tables,
  }
}

export function readPayloadVersion<TTable extends string>(payload: SyncPayload<TTable>): number {
  const meta = (payload.tables as Record<string, SyncRow[] | undefined>)['sync_metadata']
  const row = meta?.find((r) => r.key === 'db_version')
  const v = row?.value
  return typeof v === 'number' ? v : Number(v || payload.version || 0)
}

export function normalizePayload<TTable extends string>(
  input: unknown,
  tables: readonly TTable[],
  label: string
): SyncPayload<TTable> {
  if (!input || typeof input !== 'object' || !('tables' in input)) {
    throw new Error(`Invalid ${label} sync payload.`)
  }
  const payload = input as SyncPayload<TTable>
  for (const table of tables) {
    if (!Array.isArray((payload.tables as Record<string, unknown>)?.[table as string])) {
      throw new Error(`Invalid ${label} sync payload: missing ${String(table)}.`)
    }
  }
  return payload
}

export function exportTables<TTable extends string>(
  db: DatabaseWrapper,
  tables: readonly TTable[]
): SyncPayload<TTable> {
  const out = {} as Record<TTable, SyncRow[]>
  for (const table of tables) {
    const rows = dbAll<SyncRow>(db, `SELECT * FROM "${String(table).replace(/"/g, '""')}"`)
    out[table] = rows.filter((row) => shouldExportRow(String(table), row))
  }
  const exportedAt = new Date().toISOString()
  return createSyncPayload(
    out,
    tables,
    readPayloadVersion({ version: 0, exportedAt, tables: out }),
    exportedAt
  )
}

export function importTables<TTable extends string>(
  db: DatabaseWrapper,
  tables: readonly TTable[],
  payload: SyncPayload<TTable>,
  opts: { libraryTables: readonly TTable[]; backupName: string; preserveLocalState?: boolean }
): void {
  const asRec = payload.tables as Record<string, SyncRow[] | undefined>
  const remoteLibraryRows = opts.libraryTables.reduce(
    (n, t) => n + (asRec[t as string]?.length ?? 0),
    0
  )
  const localLibraryRows =
    opts.libraryTables.length === 0
      ? 1
      : (dbGet<{ n: number }>(
          db,
          `SELECT ${opts.libraryTables
            .map((t) => `(SELECT COUNT(*) FROM "${String(t).replace(/"/g, '""')}")`)
            .join(' + ')} AS n`
        )?.n ?? 0)
  if (remoteLibraryRows === 0 && localLibraryRows > 0) {
    throw new Error('Sync down refused: remote library is empty while local library has data')
  }
  try {
    db.backup(path.join(CONFIG.ROOT, opts.backupName))
  } catch (err) {
    log.warn({ err }, 'Pre-sync backup failed, continuing without backup')
  }
  const localColumns = new Map<string, Set<string>>()
  for (const table of tables) {
    const cols = db.all<{ name: string }>(`PRAGMA table_info("${String(table)}")`)
    localColumns.set(String(table), new Set(cols.map((c) => c.name)))
  }
  db.serialize(() => {
    const localTrackerSettings = tables.some((t) => String(t) === 'settings')
      ? dbAll<SyncRow>(db, 'SELECT * FROM settings').filter((row) => isLocalTrackerSetting(row.key))
      : []
    const localSyncState = opts.preserveLocalState
      ? dbAll<SyncRow>(db, 'SELECT * FROM sync_metadata').filter(
          (row) => typeof row.key === 'string' && row.key.startsWith('local_')
        )
      : []
    for (const table of tables) {
      db.run(`DELETE FROM "${String(table).replace(/"/g, '""')}"`)
    }
    for (const table of tables) {
      const known = localColumns.get(String(table))
      for (const row of asRec[String(table)] || []) {
        if (isTempSyncRow(row)) continue
        if (String(table) === 'settings' && isLocalTrackerSetting(row.key)) continue
        if (
          String(table) === 'sync_metadata' &&
          typeof row.key === 'string' &&
          row.key.startsWith('local_')
        )
          continue
        const columns = Object.keys(row).filter((c) => known?.has(c))
        if (columns.length === 0) continue
        const columnSql = columns.map((c) => `"${c.replace(/"/g, '""')}"`).join(', ')
        const placeholders = columns.map(() => '?').join(', ')
        const values = columns.map((c) => row[c])
        db.run(
          `INSERT INTO "${String(table).replace(/"/g, '""')}" (${columnSql}) VALUES (${placeholders})`,
          values
        )
      }
    }
    for (const row of localTrackerSettings) {
      db.run('INSERT INTO settings (key, value) VALUES (?, ?)', [row.key, row.value])
    }
    for (const row of localSyncState) {
      db.run('INSERT OR REPLACE INTO sync_metadata (key, value) VALUES (?, ?)', [
        row.key,
        row.value,
      ])
    }
    if (tables.includes('sync_metadata' as TTable)) {
      const versionRow = dbGet<{ value: number }>(
        db,
        "SELECT value FROM sync_metadata WHERE key = 'db_version'"
      )
      if (!versionRow) {
        db.run("INSERT INTO sync_metadata (key, value) VALUES ('db_version', ?)", [
          readPayloadVersion(payload),
        ])
      }
    }
  })
}

function rowKey(row: SyncRow, columns: string[]): string {
  const keys = columns.length > 0 ? columns : Object.keys(row).sort()
  return JSON.stringify(keys.map((column) => [column, canonicalCell(row[column])]))
}

function indexRows(rows: SyncRow[], columns: string[]): Map<string, SyncRow> {
  const out = new Map<string, SyncRow>()
  for (const row of rows) out.set(rowKey(row, columns), row)
  return out
}

function rowTimestamp(row: SyncRow): number {
  let latest = -Infinity
  for (const [key, value] of Object.entries(row)) {
    if (!/(?:At|timestamp)$/i.test(key)) continue
    let parsed = NaN
    if (typeof value === 'number') parsed = value
    else if (typeof value === 'string') {
      const normalized = /^\d{4}-\d{2}-\d{2} \d{2}:\d{2}:\d{2}/.test(value)
        ? `${value.replace(' ', 'T')}Z`
        : value
      parsed = Date.parse(normalized)
    }
    if (Number.isFinite(parsed)) latest = Math.max(latest, parsed)
  }
  return latest
}

function pickConflict(local: SyncRow, remote: SyncRow): SyncRow {
  const localTime = rowTimestamp(local)
  const remoteTime = rowTimestamp(remote)
  if (localTime !== remoteTime) return localTime > remoteTime ? local : remote
  return canonicalRow(local) >= canonicalRow(remote) ? local : remote
}

export function mergeTables<TTable extends string>(
  tableNames: readonly TTable[],
  base: Record<string, SyncRow[]> | null,
  local: Record<string, SyncRow[]>,
  remote: Record<string, SyncRow[]>,
  primaryKeys: (table: string) => string[]
): { tables: Record<TTable, SyncRow[]>; conflicts: number } {
  const tables = emptyTables(tableNames)
  let conflicts = 0
  for (const table of tableNames) {
    if (String(table) === 'sync_metadata') {
      tables[table] = local[table] ?? []
      continue
    }
    const columns = primaryKeys(String(table))
    const baseRows = indexRows(base?.[table] ?? [], columns)
    const localRows = indexRows(local[table] ?? [], columns)
    const remoteRows = indexRows(remote[table] ?? [], columns)
    const keys = new Set([...baseRows.keys(), ...localRows.keys(), ...remoteRows.keys()])
    const merged: SyncRow[] = []
    for (const key of keys) {
      const b = baseRows.get(key)
      const l = localRows.get(key)
      const r = remoteRows.get(key)
      const be = b ? canonicalRow(b) : undefined
      const le = l ? canonicalRow(l) : undefined
      const re = r ? canonicalRow(r) : undefined
      let row: SyncRow | undefined
      if (le === re) row = l
      else if (le === be) row = r
      else if (re === be) row = l
      else {
        conflicts++
        if (!l) row = r
        else if (!r) row = l
        else row = pickConflict(l, r)
      }
      if (row) merged.push(row)
    }
    merged.sort((a, b) => rowKey(a, columns).localeCompare(rowKey(b, columns)))
    tables[table] = merged
  }
  return { tables, conflicts }
}
