import { profileService, profileEnv, profileScope } from './profile-scope.js'
import * as fs from 'fs/promises'
import { existsSync } from 'fs'
import path from 'path'
import logger from './logger.js'
import { getGoogleDriveService } from './google.js'
import { getRcloneService } from './rclone.js'
import { getGitHubSyncService } from './github-sync.js'
import { CONFIG } from './config.js'
import { DatabaseWrapper } from './db.js'
import { dbGet } from './utils/db-utils.js'
import { notifySyncStart, notifySyncEnd } from './lib/ipc.js'
import {
  createSyncPayload,
  emptyRevision,
  exportTables,
  importTables,
  mergeTables,
  normalizePayload,
  readPayloadRevision,
  readPayloadVersion,
  type SyncPayload,
  type SyncRow,
} from './sync-payload.js'
import {
  SYNC_KINDS,
  withLabel,
  type SyncBackend,
  type SyncKind,
  type SyncRemoteState,
} from './sync-backend.js'
import { isFrozen } from './frozen.js'

const log = logger.child({ module: 'Sync' })

export type MediaKind = SyncKind

export interface KindSyncDef {
  rcloneLabel: string
  manifestPath: string
  rcloneFile: string
}

export const KIND_SYNC: Record<MediaKind, KindSyncDef> = {
  anime: {
    rcloneLabel: 'rclone',
    get manifestPath() {
      return CONFIG.LOCAL_MANIFEST_PATH
    },
    rcloneFile: CONFIG.RCLONE_SYNC_FILENAME,
  },
  manga: {
    rcloneLabel: 'rclone manga',
    get manifestPath() {
      return CONFIG.MANGA_LOCAL_MANIFEST_PATH
    },
    rcloneFile: CONFIG.MANGA_RCLONE_SYNC_FILENAME,
  },
  tv: {
    rcloneLabel: 'rclone tv',
    get manifestPath() {
      return CONFIG.TV_LOCAL_MANIFEST_PATH
    },
    rcloneFile: CONFIG.TV_RCLONE_SYNC_FILENAME,
  },
  asmr: {
    rcloneLabel: 'rclone asmr',
    get manifestPath() {
      return CONFIG.ASMR_LOCAL_MANIFEST_PATH
    },
    rcloneFile: CONFIG.ASMR_RCLONE_SYNC_FILENAME,
  },
}

function cap(s: string): string {
  return s.length === 0 ? s : s[0].toUpperCase() + s.slice(1)
}

const LOCAL_DIRTY_KEY = 'local_dirty'
const LOCAL_BASE_REVISION_KEY = 'local_sync_revision'
const LOCAL_BASE_PAYLOAD_KEY = 'local_sync_base'

function readSyncMeta(db: DatabaseWrapper, key: string): string | null {
  const row = dbGet<{ value: unknown }>(db, 'SELECT value FROM sync_metadata WHERE key = ?', [key])
  if (row?.value === undefined || row.value === null) return null
  return String(row.value)
}

function writeSyncMeta(db: DatabaseWrapper, key: string, value: string | number): void {
  db.run(
    'INSERT INTO sync_metadata (key, value) VALUES (?, ?) ON CONFLICT(key) DO UPDATE SET value = excluded.value',
    [key, value]
  )
}

function readLocalBase(db: DatabaseWrapper): {
  revision: string | null
  payload: SyncPayload<string> | null
} {
  const revision = readSyncMeta(db, LOCAL_BASE_REVISION_KEY)
  if (!revision || !revision.startsWith('sha256:')) return { revision: null, payload: null }
  const raw = readSyncMeta(db, LOCAL_BASE_PAYLOAD_KEY)
  let payload: SyncPayload<string> | null = null
  if (raw) {
    try {
      const parsed = JSON.parse(raw) as {
        version?: unknown
        tables?: SyncPayload<string>['tables']
      }
      if (parsed && typeof parsed === 'object' && parsed.tables) {
        payload = { version: Number(parsed.version ?? 0), exportedAt: '', tables: parsed.tables }
      }
    } catch (err) {
      log.warn({ err }, 'Could not read local sync base snapshot')
    }
  }
  return { revision, payload }
}

function saveBaseSnapshot(
  db: DatabaseWrapper,
  payload: SyncPayload<string>,
  tables: readonly string[]
): void {
  const revision = readPayloadRevision(payload, tables)
  writeSyncMeta(db, LOCAL_BASE_REVISION_KEY, revision)
  writeSyncMeta(
    db,
    LOCAL_BASE_PAYLOAD_KEY,
    JSON.stringify({ version: readPayloadVersion(payload), tables: payload.tables })
  )
  writeSyncMeta(db, LOCAL_DIRTY_KEY, 0)
}

function isLocalDirty(db: DatabaseWrapper): boolean {
  return readSyncMeta(db, LOCAL_DIRTY_KEY) === '1'
}

function getDbVersion(db: DatabaseWrapper): number {
  return (
    dbGet<{ value: number }>(db, "SELECT value FROM sync_metadata WHERE key = 'db_version'")
      ?.value ?? 0
  )
}

function getLocalLibraryRowCount(db: DatabaseWrapper, libraryTables: readonly string[]): number {
  if (libraryTables.length === 0) return 1
  return (
    dbGet<{ n: number }>(
      db,
      `SELECT ${libraryTables
        .map((t) => `(SELECT COUNT(*) FROM "${String(t).replace(/"/g, '""')}")`)
        .join(' + ')} AS n`
    )?.n ?? 0
  )
}

function payloadHasLibraryRows(
  payload: SyncPayload<string>,
  libraryTables: readonly string[]
): boolean {
  return libraryTables.some((table) => (payload.tables[table]?.length ?? 0) > 0)
}

function primaryKeyReader(db: DatabaseWrapper): (table: string) => string[] {
  const cache = new Map<string, string[]>()
  return (table) => {
    let keys = cache.get(table)
    if (!keys) {
      const info = db.all<{ name: string; pk: number }>(
        `PRAGMA table_info("${table.replace(/"/g, '""')}")`
      )
      keys = info
        .filter((column) => column.pk > 0)
        .sort((a, b) => a.pk - b.pk)
        .map((column) => column.name)
      cache.set(table, keys)
    }
    return keys
  }
}

async function migrateLegacyManifest(db: DatabaseWrapper, kind: MediaKind): Promise<void> {
  const manifestPath = KIND_SYNC[kind].manifestPath
  if (!existsSync(manifestPath)) return
  try {
    const parsed = JSON.parse(await fs.readFile(manifestPath, 'utf-8')) as { version?: unknown }
    const manifestVersion = Number(parsed?.version || 0)
    if (manifestVersion > getDbVersion(db)) {
      db.run("UPDATE sync_metadata SET value = ? WHERE key = 'db_version'", [manifestVersion])
    }
    await fs.unlink(manifestPath).catch(() => {})
  } catch (err) {
    log.warn({ err, kind }, 'Could not migrate legacy sync manifest')
  }
}

const rcloneSyncCache = profileService(() => new Map<string, SyncRemoteState>())

function rcloneCacheKey(kind: MediaKind, remoteFolder: string): string {
  return `${remoteFolder}:${kind}`
}

async function loadRcloneRemotePayload(
  kind: MediaKind,
  remoteFolder: string
): Promise<SyncRemoteState> {
  const config = SYNC_KINDS[kind]
  const service = getRcloneService()
  const info = await service.statFile(remoteFolder, KIND_SYNC[kind].rcloneFile)
  const fingerprint = info?.fingerprint ?? null
  const caches = rcloneSyncCache()
  const cacheKey = rcloneCacheKey(kind, remoteFolder)
  const cached = caches.get(cacheKey)
  if (cached && cached.fingerprint === fingerprint) return cached
  if (!fingerprint) {
    const empty: SyncRemoteState = {
      fingerprint: null,
      revision: emptyRevision(config.tables),
      version: 0,
      legacy: false,
      payload: null,
    }
    caches.set(cacheKey, empty)
    return empty
  }
  const tempPath = path.join(CONFIG.ROOT, `temp_${Date.now()}_rclone_sync.json`)
  try {
    await service.downloadFile(remoteFolder, KIND_SYNC[kind].rcloneFile, tempPath)
    const content = await fs.readFile(tempPath, 'utf-8')
    const payload = normalizePayload(
      JSON.parse(content),
      config.tables,
      KIND_SYNC[kind].rcloneLabel
    )
    const state: SyncRemoteState = {
      fingerprint,
      revision: readPayloadRevision(payload, config.tables),
      version: readPayloadVersion(payload),
      legacy: typeof payload.revision !== 'string',
      payload,
    }
    caches.set(cacheKey, state)
    return state
  } finally {
    if (existsSync(tempPath)) await fs.unlink(tempPath).catch(() => {})
  }
}

async function rcloneSyncUp(
  kind: MediaKind,
  payload: SyncPayload<string>,
  remoteFolder: string
): Promise<void> {
  const config = SYNC_KINDS[kind]
  const tempPath = path.join(CONFIG.ROOT, `temp_${Date.now()}_rclone_${kind}_up.json`)
  const service = getRcloneService()
  try {
    await fs.writeFile(tempPath, JSON.stringify(payload, null, 2))
    await service.uploadFile(tempPath, remoteFolder, KIND_SYNC[kind].rcloneFile)
  } finally {
    if (existsSync(tempPath)) await fs.unlink(tempPath).catch(() => {})
  }
  const caches = rcloneSyncCache()
  const cacheKey = rcloneCacheKey(kind, remoteFolder)
  const info = await service.statFile(remoteFolder, KIND_SYNC[kind].rcloneFile).catch(() => null)
  if (info)
    caches.set(cacheKey, {
      fingerprint: info.fingerprint,
      revision: readPayloadRevision(payload, config.tables),
      version: readPayloadVersion(payload),
      legacy: typeof payload.revision !== 'string',
      payload,
    })
  else caches.delete(cacheKey)
}

async function rcloneSyncDown(
  kind: MediaKind,
  db: DatabaseWrapper,
  remoteFolder: string
): Promise<void> {
  const config = SYNC_KINDS[kind]
  const state = await loadRcloneRemotePayload(kind, remoteFolder)
  if (!state.payload) return
  importTables(db, config.tables, state.payload, {
    libraryTables: config.libraryTables,
    backupName: config.backupName,
  })
}

const rcloneBackend: SyncBackend = {
  name: 'rclone',
  label: 'Rclone',
  isAuthenticated: () => getRcloneService().isActive(),
  fetchState: (kind, { remoteFolder }) => loadRcloneRemotePayload(kind, remoteFolder),
  up: (kind, payload, { remoteFolder }) => rcloneSyncUp(kind, payload, remoteFolder),
  down: (kind, db, { remoteFolder }) => rcloneSyncDown(kind, db, remoteFolder),
}

class Mutex {
  private _locked = false
  private _waiting: (() => void)[] = []

  async lock() {
    return new Promise<void>((resolve) => {
      if (!this._locked) {
        this._locked = true
        resolve()
      } else {
        this._waiting.push(resolve)
      }
    })
  }

  unlock() {
    const resolve = this._waiting.shift()
    if (resolve) resolve()
    else this._locked = false
  }
}

const syncState = profileService(() => ({
  syncMutexes: Object.fromEntries(
    Object.keys(KIND_SYNC).map((kind) => [kind, new Mutex()])
  ) as Record<MediaKind, Mutex>,
  isSyncingMap: {} as Record<MediaKind, boolean>,
  idleLogged: {} as Record<MediaKind, boolean>,
  activeProvider: 'none' as 'github' | 'google' | 'rclone' | 'none',
}))

function activeBackend(): SyncBackend | null {
  if (profileScope.getStore()?.deleted) return null
  if (syncState().activeProvider === 'github') return getGitHubSyncService()
  if (syncState().activeProvider === 'google') return getGoogleDriveService()
  if (syncState().activeProvider === 'rclone') return rcloneBackend
  return null
}

export async function waitForSync(): Promise<void> {
  await Promise.all(
    (Object.values(syncState().syncMutexes) as Mutex[]).map(async (m) => {
      await m.lock()
      m.unlock()
    })
  )
}

export function getActiveProvider() {
  return syncState().activeProvider
}

async function selectProvider(provider: 'github' | 'google' | 'rclone' | 'none') {
  syncState().activeProvider = 'none'
  if (provider === 'github' || provider === 'google') {
    const account =
      provider === 'github'
        ? (await getGitHubSyncService().getUserProfile())?.login
        : (await getGoogleDriveService().getUserProfile())?.id
    if (!account) throw new Error('Could not verify cloud account. Reconnect and try again.')
    try {
      profileScope.getStore()?.claimCloud?.(provider, account)
    } catch (error) {
      if (provider === 'github') await getGitHubSyncService().logout()
      else await getGoogleDriveService().logout()
      throw error
    }
  }
  syncState().activeProvider = provider
}

export async function initSyncProvider(
  preferred?: 'github' | 'google' | 'rclone' | 'none'
): Promise<void> {
  if (profileScope.getStore()?.deleted) return
  const provider =
    preferred ||
    (profileEnv('SYNC_PROVIDER') as 'github' | 'google' | 'rclone' | 'none' | undefined)

  if (provider === 'github' && getGitHubSyncService().isAuthenticated()) {
    await selectProvider('github')
    log.info('Sync Provider: GitHub (Selected)')
    return
  }

  if (provider === 'google' && getGoogleDriveService().isAuthenticated()) {
    await selectProvider('google')
    log.info('Sync Provider: Google Drive API (Selected)')
    return
  }

  if (provider === 'rclone') {
    const rcloneAvailable = await getRcloneService().init()
    if (rcloneAvailable) {
      await selectProvider('rclone')
      log.info(`Sync Provider: Rclone (${getRcloneService().getRemoteName()}) (Selected)`)
      return
    }
  }

  if (provider === 'none') {
    await selectProvider('none')
    log.info('Sync Provider: None (Forced)')
    return
  }

  if (getGitHubSyncService().isAuthenticated()) {
    await selectProvider('github')
    log.info('Sync Provider: GitHub (Fallback)')
    return
  }

  if (getGoogleDriveService().isAuthenticated()) {
    await selectProvider('google')
    log.info('Sync Provider: Google Drive API (Fallback)')
    return
  }

  const rcloneAvailable = await getRcloneService().init()
  if (rcloneAvailable) {
    await selectProvider('rclone')
    log.info(`Sync Provider: Rclone (${getRcloneService().getRemoteName()}) (Fallback)`)
    return
  }

  await selectProvider('none')
  log.info('No sync provider available.')
}

async function notifyOperation(message: string, task: () => Promise<void>): Promise<void> {
  notifySyncStart(message)
  try {
    await task()
  } finally {
    notifySyncEnd()
  }
}

async function pullRemote(
  backend: SyncBackend,
  kind: MediaKind,
  db: DatabaseWrapper,
  remoteState: SyncRemoteState,
  remoteFolder: string
): Promise<void> {
  const config = SYNC_KINDS[kind]
  const label = config.label
  await notifyOperation(`Pulling ${withLabel(label, 'sync data')}`, () =>
    backend.down(kind, db, { remoteFolder })
  )
  if (remoteState.payload) saveBaseSnapshot(db, remoteState.payload, config.tables)
  log.debug(`${cap(withLabel(label, 'sync down complete.'))}`)
  syncState().idleLogged[kind] = false
}

async function pushLocal(
  backend: SyncBackend,
  kind: MediaKind,
  db: DatabaseWrapper,
  payload: SyncPayload<string>,
  remoteFolder: string
): Promise<void> {
  const config = SYNC_KINDS[kind]
  const label = config.label
  await notifyOperation(`Syncing ${withLabel(label, 'up')}`, () =>
    backend.up(kind, payload, { remoteFolder })
  )
  saveBaseSnapshot(db, payload, config.tables)
  log.debug(`${cap(withLabel(label, 'sync up complete.'))}`)
  syncState().idleLogged[kind] = false
}

async function reconcileKind(
  db: DatabaseWrapper,
  kind: MediaKind,
  remoteFolderName: string
): Promise<void> {
  if (isFrozen()) return
  const config = SYNC_KINDS[kind]
  const label = config.label
  const backend = activeBackend()
  if (!backend || !backend.isAuthenticated()) return

  const mutex = syncState().syncMutexes[kind]
  await mutex.lock()
  if (profileScope.getStore()?.deleted || syncState().isSyncingMap[kind]) {
    mutex.unlock()
    return
  }
  syncState().isSyncingMap[kind] = true

  try {
    await migrateLegacyManifest(db, kind)
    const base = readLocalBase(db)
    const needsLocalExport = isLocalDirty(db) || !base.revision
    let localPayload: SyncPayload<string> | null = needsLocalExport
      ? exportTables(db, config.tables)
      : null
    const localRevision = localPayload?.revision ?? base.revision!
    const remote = await backend.fetchState(kind, { remoteFolder: remoteFolderName })
    const remotePayload = remote.payload
    const remoteHasLibrary = remotePayload
      ? payloadHasLibraryRows(remotePayload, config.libraryTables)
      : false
    const localHasLibrary = getLocalLibraryRowCount(db, config.libraryTables) > 0

    if (!remotePayload || (!remoteHasLibrary && localHasLibrary)) {
      if (localRevision === emptyRevision(config.tables)) {
        localPayload ??= exportTables(db, config.tables)
        saveBaseSnapshot(db, localPayload, config.tables)
        if (!syncState().idleLogged[kind]) {
          syncState().idleLogged[kind] = true
          log.debug(`No ${withLabel(label, 'changes to sync.')}`)
        }
        return
      }
      localPayload ??= exportTables(db, config.tables)
      log.debug(`Remote ${withLabel(label, 'sync file')} missing or empty; pushing local data.`)
      await pushLocal(backend, kind, db, localPayload, remoteFolderName)
      return
    }

    if (!base.revision) {
      if (localRevision === remote.revision) {
        saveBaseSnapshot(db, remotePayload, config.tables)
        if (!syncState().idleLogged[kind]) {
          syncState().idleLogged[kind] = true
          log.debug(`No ${withLabel(label, 'changes to sync.')}`)
        }
        return
      }
      const localVersion = getDbVersion(db)
      const shouldPull = remote.legacy
        ? remote.version > localVersion
        : remote.version >= localVersion
      log.info(
        `Initial ${withLabel(label, 'sync')}: migrating existing data (${shouldPull ? 'pull' : 'push'}).`
      )
      if (shouldPull) {
        await pullRemote(backend, kind, db, remote, remoteFolderName)
        return
      }
      localPayload ??= exportTables(db, config.tables)
      await pushLocal(backend, kind, db, localPayload, remoteFolderName)
      return
    }

    if (localRevision === remote.revision) {
      saveBaseSnapshot(db, remotePayload, config.tables)
      if (!syncState().idleLogged[kind]) {
        syncState().idleLogged[kind] = true
        log.debug(`No ${withLabel(label, 'changes to sync.')}`)
      }
      return
    }

    if (localRevision === base.revision) {
      await pullRemote(backend, kind, db, remote, remoteFolderName)
      return
    }

    if (remote.revision === base.revision) {
      localPayload ??= exportTables(db, config.tables)
      await pushLocal(backend, kind, db, localPayload, remoteFolderName)
      return
    }

    localPayload ??= exportTables(db, config.tables)
    if (!base.payload) {
      log.warn(`No local base snapshot for ${withLabel(label, 'sync')}; keeping local changes.`)
      await pushLocal(backend, kind, db, localPayload, remoteFolderName)
      return
    }

    await notifyOperation(`Merging ${withLabel(label, 'sync changes')}`, async () => {
      const merged = mergeTables(
        config.tables,
        base.payload!.tables,
        localPayload!.tables,
        remotePayload.tables,
        primaryKeyReader(db)
      )
      const version = Math.max(readPayloadVersion(localPayload!), readPayloadVersion(remotePayload))
      merged.tables['sync_metadata' as string] = [{ key: 'db_version', value: version }]
      const mergedPayload = createSyncPayload(
        merged.tables as Record<string, SyncRow[]>,
        config.tables,
        version
      )
      importTables(db, config.tables, mergedPayload, {
        libraryTables: config.libraryTables,
        backupName: config.backupName,
        preserveLocalState: true,
      })
      writeSyncMeta(db, LOCAL_DIRTY_KEY, 1)
      await backend.up(kind, mergedPayload, { remoteFolder: remoteFolderName })
      saveBaseSnapshot(db, mergedPayload, config.tables)
      log.info(
        `${withLabel(label, 'sync merge complete.')}${
          merged.conflicts > 0 ? ` (${merged.conflicts} conflicts)` : ''
        }`
      )
      syncState().idleLogged[kind] = false
    })
  } catch (err) {
    log.error({ err }, `${cap(withLabel(label, 'sync'))} failed.`)
  } finally {
    syncState().isSyncingMap[kind] = false
    mutex.unlock()
  }
}

export async function syncDownOnBoot(
  db: DatabaseWrapper,
  kind: MediaKind,
  remoteFolderName: string
): Promise<number> {
  await reconcileKind(db, kind, remoteFolderName)
  return getDbVersion(db)
}

export async function syncUp(
  db: DatabaseWrapper,
  kind: MediaKind,
  remoteFolderName: string,
  _knownRemoteVersion?: number
): Promise<void> {
  await reconcileKind(db, kind, remoteFolderName)
}

export async function runFullSyncSequence(
  dbs: {
    db: DatabaseWrapper
    mangaDb: DatabaseWrapper
    tvDb: DatabaseWrapper
    asmrDb: DatabaseWrapper
  },
  opts: {
    remoteFolder: string
    preferredProvider?: 'github' | 'google' | 'rclone' | 'none'
  }
): Promise<void> {
  if (isFrozen()) return
  await initSyncProvider(opts.preferredProvider)

  if (getActiveProvider() === 'github' && getGitHubSyncService().isAuthenticated()) {
    try {
      await getGitHubSyncService().migrateFromAniWebSync()
    } catch (err) {
      logger.error({ err }, 'GitHub sync migration from ani-web failed')
    }
  }

  await reconcileKind(dbs.db, 'anime', opts.remoteFolder).catch((err) => {
    logger.error({ err }, 'Sync anime failed')
  })

  const secondary: { kind: MediaKind; db: DatabaseWrapper }[] = [
    { kind: 'manga', db: dbs.mangaDb },
    { kind: 'tv', db: dbs.tvDb },
    { kind: 'asmr', db: dbs.asmrDb },
  ]
  await Promise.allSettled(
    secondary.map(({ kind, db }) =>
      reconcileKind(db, kind, opts.remoteFolder).catch((err) => {
        logger.error({ err }, `${withLabel(SYNC_KINDS[kind].label, 'sync failed')}`)
      })
    )
  )
}
