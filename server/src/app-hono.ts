import { Hono, type Context, type Next } from 'hono'
import type { ContentfulStatusCode } from 'hono/utils/http-status'
import { compress } from 'hono/compress'
import { getConnInfo } from '@hono/node-server/conninfo'
import path from 'path'
import fs from 'fs'
import { XMLParser } from 'fast-xml-parser'
import { CONFIG } from './config.js'
import { isAllowedOrigin, requestOrigin } from './utils/security.utils.js'
import { requestContext } from './utils/request-context.js'
import logger from './logger.js'
import {
  LAN_AUTH_PUBLIC_PATHS,
  buildLanCookie,
  clearAllLanSessions,
  clearLanCookie,
  createLanSession,
  getTokenFromHeaders,
  hasAppPassword,
  isLoopbackIp,
  revokeLanSession,
  setAppPassword,
  validateLanSession,
  verifyAppPassword,
} from './app-auth.js'
import { importMangaFromMalXmlItems, type MalXmlMangaItem } from './lib/tracker/manga-sync/index.js'
import type { ProviderCatalogItem, RemoteProxyRule } from './providers/remote-types.js'
import type { DatabaseWrapper } from './db.js'
import { LibraryRepository } from './repositories/library.repository.js'
import {
  performAsmrWriteTransactionAsync,
  performMangaWriteTransactionAsync,
  performTvWriteTransactionAsync,
  performWriteTransactionAsync,
} from './db/transaction.js'
import { KIND_SYNC, setKindManifestVersion, type MediaKind } from './sync.js'
import { SYNC_KINDS } from './sync-backend.js'
import {
  ANIME_SYNC_TABLES,
  ASMR_SYNC_TABLES,
  MANGA_SYNC_TABLES,
  TV_SYNC_TABLES,
  exportTables,
  importTables,
  normalizePayload,
  readPayloadVersion,
  type SyncPayload,
} from './sync-payload.js'
import { getMalImportStatus, prepareMalImport, executeMalImport } from './lib/mal-import.js'
import { finishMalLogin } from './lib/tracker/mal-tracker.js'
import { registerAuth, type RunSyncSequence } from './hono/auth.js'
import { type JasmrApi } from './providers/asmr/asmr.types.js'
import { registerTv } from './hono/tv.js'
import { registerProxy } from './hono/proxy.js'
import { fetchRequestHandler } from '@trpc/server/adapters/fetch'
import { appRouter } from './trpc/router.js'
import { buildTrpcContext } from './trpc/context.js'
import type { AppCache } from './utils/cache.utils.js'
import type { Provider } from './providers/provider.interface.js'
import type { MangaProvider } from './providers/manga/manga.types.js'
import type { TvProvider } from './providers/tv.types.js'
import { discordRPCService } from './discord-rpc.js'
import { offlineDb } from './lib/offline-db/index.js'
import { malCacheStore } from './repositories/mal-cache.repository.js'
import { registerTrackerActivity } from './hono/tracker-activity.js'
import { registerProfiles, profileToken } from './hono/profiles.js'
import type { ProfileStore } from './profiles.js'
import { profileScope } from './profile-scope.js'
import { isFrozen } from './frozen.js'

export type HonoHealthState = {
  shuttingDown: boolean
  dbReady: boolean
}

export type HonoGuardState = {
  shuttingDown: boolean
  dbsReady: boolean
  bootSyncing: boolean
}

export type HonoDbs = {
  db: DatabaseWrapper
  mangaDb: DatabaseWrapper
  tvDb: DatabaseWrapper
  asmrDb: DatabaseWrapper
}

export type HonoDbAdmin = {
  initializeDatabase: (dbPath: string) => Promise<DatabaseWrapper>
  setDb: (db: DatabaseWrapper) => void
}

export type HonoProviderApi = {
  getCatalog: () => ProviderCatalogItem[]
  refresh: () => Promise<ProviderCatalogItem[]>
}

export type HonoMediaDeps = {
  getApiCache: () => AppCache
  getProviders: () => Record<string, Provider>
  getMangaProvider: (name: string) => MangaProvider | undefined
  getTvProvider: (name: string) => TvProvider | undefined
  getProxyRules: () => RemoteProxyRule[]
  getAsmrProvider: (name: string) => JasmrApi | undefined
}

type MangaXmlVal = string | string[] | undefined

const malMangaXmlParser = new XMLParser({
  isArray: (name) => name === 'manga',
  parseTagValue: false,
  trimValues: true,
})

function mangaXmlText(value: MangaXmlVal): string {
  if (Array.isArray(value)) return String(value[0] ?? '')
  return String(value ?? '')
}

function mapMalMangaXmlStatus(status: string): string {
  switch (status) {
    case 'Plan to Read':
      return 'Planned'
    case 'On Hold':
      return 'On-Hold'
    case 'Reading':
    case 'Completed':
    case 'Dropped':
      return status
    default:
      return 'Planned'
  }
}

export function getHonoClientIp(c: Context): string | undefined {
  try {
    return getConnInfo(c).remote.address
  } catch {
    return c.req.header('x-dango-client-ip') ?? undefined
  }
}

const NOT_READY_HEADER = 'x-dango-not-ready'

function notReady(c: Context, body: string): Response
function notReady(c: Context, body: Record<string, unknown>): Response
function notReady(c: Context, body: string | Record<string, unknown>): Response {
  c.header(NOT_READY_HEADER, '1')
  return typeof body === 'string' ? c.text(body, 503) : c.json(body, 503)
}

export async function honoRequestLogger(c: Context, next: Next) {
  const start = process.hrtime.bigint()
  const url = new URL(c.req.url)
  const loggedUrl = `${url.pathname}${url.search}`
  await next()
  const ms = Math.round((Number(process.hrtime.bigint() - start) / 1_000_000) * 10) / 10
  const status = c.res.status
  const payload = { method: c.req.method, url: loggedUrl, status, ms }
  if (status >= 500 && !c.res.headers.get(NOT_READY_HEADER)) {
    logger.warn(payload, 'request failed')
  } else if (!loggedUrl.startsWith('/api/proxy')) {
    logger.trace(`${c.req.method} ${loggedUrl} ${status} ${ms}ms`)
  }
}

export async function honoRequestContextMiddleware(c: Context, next: Next) {
  const store = new Map<string, string>()
  for (const [name, value] of c.req.raw.headers) {
    const scoped = /^x-provider-([a-z0-9-]+)-(cookie|ua)$/i.exec(name)
    if (scoped) {
      store.set(`${scoped[1].toLowerCase()}_${scoped[2].toLowerCase()}`, value)
      continue
    }
    const legacy = /^x-([a-z0-9-]+)-(cookie|ua)$/i.exec(name)
    if (legacy && legacy[1].toLowerCase() !== 'provider') {
      store.set(`${legacy[1].toLowerCase()}_${legacy[2].toLowerCase()}`, value)
    }
  }
  return requestContext.run(store, () => next())
}

async function restoreJsonBackup(c: Context, dbs: HonoDbs, buffer: Buffer) {
  let parsed: unknown
  try {
    parsed = JSON.parse(buffer.toString('utf-8'))
  } catch {
    return c.json({ error: 'Invalid backup file.' }, 400)
  }

  const databases = (parsed as { databases?: Record<string, unknown> })?.databases
  if (!databases || typeof databases !== 'object') {
    return c.json({ error: 'Invalid backup file: missing databases.' }, 400)
  }

  const kindDbs: Record<MediaKind, DatabaseWrapper> = {
    anime: dbs.db,
    manga: dbs.mangaDb,
    tv: dbs.tvDb,
    asmr: dbs.asmrDb,
  }

  const targets: Array<{
    key: string
    db: DatabaseWrapper
    tables: readonly string[]
    libraryTables: readonly string[]
    backupName: string
    setVersion: (version: number) => Promise<void>
  }> = (Object.keys(KIND_SYNC) as MediaKind[]).map((kind) => ({
    key: kind,
    db: kindDbs[kind],
    tables: SYNC_KINDS[kind].tables,
    libraryTables: SYNC_KINDS[kind].libraryTables,
    backupName: SYNC_KINDS[kind].backupName,
    setVersion: (version: number) => setKindManifestVersion(kind, version),
  }))

  const present = targets.filter((t) => databases[t.key] !== undefined)
  if (present.length === 0) {
    return c.json({ error: 'Invalid backup file: no databases found.' }, 400)
  }

  const sections = new Map<string, SyncPayload<string>>()
  try {
    for (const target of present) {
      sections.set(
        target.key,
        normalizePayload(databases[target.key], target.tables, `backup ${target.key}`)
      )
    }
  } catch (err) {
    logger.warn({ err }, 'Multi-database restore rejected: invalid payload')
    return c.json({ error: 'Invalid backup file.' }, 400)
  }

  const restored: string[] = []
  try {
    for (const target of present) {
      const section = sections.get(target.key)
      if (!section) continue
      importTables(target.db, target.tables, section, {
        libraryTables: target.libraryTables,
        backupName: target.backupName,
      })
      await target.setVersion(readPayloadVersion(section))
      restored.push(target.key)
    }
  } catch (err) {
    logger.error({ err, restored }, 'Multi-database restore failed partway')
    return c.json({ error: 'Restore failed partway.', restored }, 500)
  }

  logger.warn({ restored }, 'Databases restored from backup file by user request')
  return c.json({ success: true, message: 'Databases restored.', restored })
}

function restoreLegacyDatabase(
  c: Context,
  dbs: HonoDbs,
  buffer: Buffer,
  dbAdmin: HonoDbAdmin
): Promise<Response> {
  const dbName = CONFIG.IS_DEV ? CONFIG.DB_NAME_DEV : CONFIG.DB_NAME_PROD
  const tempPath = path.join(CONFIG.ROOT, 'restore_temp.db')
  const dbPath = path.join(CONFIG.ROOT, dbName)

  try {
    fs.writeFileSync(tempPath, buffer)
  } catch (err) {
    logger.error({ err }, 'Failed to stage legacy database restore file')
    return Promise.resolve(c.json({ error: 'Failed to stage restore file.' }, 500))
  }

  const db = dbs.db
  return new Promise((resolve) => {
    db.close((closeErr: Error | null) => {
      if (closeErr) {
        resolve(c.json({ error: 'Failed to close database.' }, 500))
        return
      }

      try {
        db.checkpoint()
      } catch (checkpointErr) {
        logger.warn({ err: checkpointErr }, 'WAL checkpoint failed')
      }

      try {
        if (fs.existsSync(`${dbPath}-wal`)) fs.unlinkSync(`${dbPath}-wal`)
        if (fs.existsSync(`${dbPath}-shm`)) fs.unlinkSync(`${dbPath}-shm`)
      } catch (cleanupErr) {
        logger.warn({ err: cleanupErr }, 'Failed to clean up WAL files')
      }

      fs.rename(tempPath, dbPath, async (renameErr) => {
        if (renameErr) {
          try {
            dbAdmin.setDb(await dbAdmin.initializeDatabase(dbPath))
          } catch (e) {
            logger.error({ err: e }, 'Failed to reopen DB after rename failure')
          }
          resolve(c.json({ error: 'Failed to replace database file.' }, 500))
          return
        }
        try {
          dbAdmin.setDb(await dbAdmin.initializeDatabase(dbPath))
          resolve(c.json({ success: true, message: 'Database restored.' }))
        } catch (e) {
          logger.error({ err: e }, 'Failed to initialize restored database')
          resolve(c.json({ error: 'Failed to initialize restored database.' }, 500))
        }
      })
    })
  })
}

export function createHonoApp(
  getState: () => HonoHealthState,
  getGuardState: () => HonoGuardState,
  getDefaultDbs: () => HonoDbs,
  dbAdmin: HonoDbAdmin,
  providerApi: HonoProviderApi,
  runSync: RunSyncSequence,
  media: HonoMediaDeps,
  getProfiles?: () => ProfileStore | undefined
): Hono {
  const app = new Hono()
  const getDbs = () => profileScope.getStore()?.dbs ?? getDefaultDbs()
  const requestUrlForOrigin = (c: Context) =>
    requestOrigin(c.req.url, c.req.header('x-forwarded-proto'), c.req.header('x-forwarded-host'))
  const isAllowedOriginsRequest = (c: Context) => {
    if (!c.req.path.startsWith('/api/trpc/')) return false
    const procedures = c.req.path.slice('/api/trpc/'.length).split(',')
    return (
      procedures.includes('auth.setAllowedOrigins') || procedures.includes('auth.allowedOrigins')
    )
  }

  app.use(honoRequestLogger)
  app.use(honoRequestContextMiddleware)

  app.get('/api/health', (c) => {
    const state = getState()
    if (state.shuttingDown) {
      return notReady(c, { status: 'shutting-down', ready: false })
    }
    if (!state.dbReady) {
      return notReady(c, { status: 'starting', ready: false })
    }
    return c.json({ status: 'ok', ready: true })
  })

  app.post('/api/internal/client-error', async (c) => {
    const body = (await c.req.json().catch(() => ({}))) as Record<string, unknown>
    logger.warn(
      { clientError: body, url: c.req.path, method: c.req.method },
      'Client error reported'
    )
    return c.json({ ok: true })
  })

  app.use(async (c: Context, next: () => Promise<void>) => {
    const guard = getGuardState()
    if (guard.shuttingDown) {
      return notReady(c, 'Server is shutting down...')
    }
    if (!guard.dbsReady) {
      return notReady(c, 'Database initializing...')
    }
    if (
      guard.bootSyncing &&
      c.req.method !== 'GET' &&
      c.req.method !== 'HEAD' &&
      c.req.method !== 'OPTIONS'
    ) {
      return notReady(c, 'Sync in progress...')
    }
    await next()
  })

  const honoCompress = compress({ threshold: 1024 })
  app.use(async (c, next) => {
    if (c.req.header('x-no-compression')) {
      await next()
      return
    }
    await honoCompress(c, next)
  })

  app.use(async (c, next) => {
    const origin = c.req.header('origin')
    if (c.req.method === 'OPTIONS') {
      if (
        !origin ||
        (!isAllowedOrigin(origin, requestUrlForOrigin(c)) && !isAllowedOriginsRequest(c))
      ) {
        await next()
        return
      }
      const reqHeaders = c.req.header('access-control-request-headers')
      return new Response(null, {
        status: 204,
        headers: {
          'Access-Control-Allow-Origin': origin,
          'Access-Control-Allow-Credentials': 'true',
          'Access-Control-Allow-Methods': 'GET,HEAD,PUT,PATCH,POST,DELETE',
          ...(reqHeaders ? { 'Access-Control-Allow-Headers': reqHeaders } : {}),
          Vary: 'Origin',
        },
      })
    }
    if (!origin || isAllowedOrigin(origin, requestUrlForOrigin(c)) || isAllowedOriginsRequest(c)) {
      if (origin) c.header('Access-Control-Allow-Origin', origin)
      c.header('Access-Control-Allow-Credentials', 'true')
      c.header('Vary', 'Origin')
    }
    await next()
  })

  app.use(async (c, next) => {
    const method = c.req.method.toUpperCase()
    if (!['POST', 'PUT', 'DELETE', 'PATCH'].includes(method)) {
      await next()
      return
    }
    const secFetchSite = c.req.header('sec-fetch-site')
    if (secFetchSite === 'cross-site') {
      const origin = c.req.header('origin')
      if (!origin || !isAllowedOrigin(origin, requestUrlForOrigin(c))) {
        return c.json({ error: 'Forbidden: cross-site request rejected' }, 403)
      }
    }
    const origin = c.req.header('origin')
    if (origin && !isAllowedOrigin(origin, requestUrlForOrigin(c)) && !isAllowedOriginsRequest(c)) {
      return c.json({ error: 'Forbidden: cross-origin request rejected' }, 403)
    }
    await next()
  })

  app.get('/api/auth/app-status', (c) => {
    const authed =
      !hasAppPassword() ||
      validateLanSession(getTokenFromHeaders(c.req.header('authorization'), c.req.header('cookie')))
    return c.json({ hasPassword: hasAppPassword(), isAuthenticated: authed, port: CONFIG.PORT })
  })

  app.post('/api/auth/app-login', async (c) => {
    const body = (await c.req.json().catch(() => undefined)) as { password?: unknown } | undefined
    const password = String(body?.password || '')
    if (!hasAppPassword()) {
      return c.json({ success: true })
    }
    if (!password) {
      return c.json({ error: 'Password required' }, 400)
    }
    if (!verifyAppPassword(password)) {
      return c.json({ error: 'Invalid password' }, 401)
    }
    const session = createLanSession()
    c.header('Set-Cookie', buildLanCookie(session.token, session.expiry))
    return c.json({ success: true })
  })

  app.post('/api/auth/app-logout', (c) => {
    revokeLanSession(getTokenFromHeaders(c.req.header('authorization'), c.req.header('cookie')))
    c.header('Set-Cookie', clearLanCookie())
    return c.json({ success: true })
  })

  app.post('/api/auth/app-setup', async (c) => {
    if (getProfiles && !getProfiles()?.resolve(profileToken(c))?.owner)
      return c.json({ error: 'Owner access required' }, 403)
    if (!isLoopbackIp(getHonoClientIp(c))) {
      return c.json({ error: 'Forbidden' }, 403)
    }
    const body = (await c.req.json().catch(() => undefined)) as { password?: unknown } | undefined
    const password = String(body?.password || '')
    try {
      await setAppPassword(password)
      clearAllLanSessions()
      return c.json({ success: true, hasPassword: hasAppPassword() })
    } catch {
      return c.json({ error: 'Failed to update password' }, 500)
    }
  })

  app.use(async (c: Context, next: Next) => {
    const path = c.req.path
    if (!path.startsWith('/api/')) {
      await next()
      return
    }
    if (LAN_AUTH_PUBLIC_PATHS.has(path)) {
      await next()
      return
    }
    if (path.startsWith('/api/internal/') && isLoopbackIp(getHonoClientIp(c))) {
      await next()
      return
    }
    if (!hasAppPassword()) {
      await next()
      return
    }
    if (
      validateLanSession(getTokenFromHeaders(c.req.header('authorization'), c.req.header('cookie')))
    ) {
      await next()
      return
    }
    return c.json({ error: 'LAN_AUTH_REQUIRED' }, 401)
  })

  if (getProfiles) registerProfiles(app, getProfiles)

  registerTrackerActivity(app, () => getDbs().db)

  app.all('/api/trpc/*', (c) =>
    fetchRequestHandler({
      endpoint: '/api/trpc',
      req: c.req.raw,
      router: appRouter,
      createContext: () =>
        buildTrpcContext(
          {
            ...getDbs(),
            apiCache: media.getApiCache(),
            getTvProvider: media.getTvProvider,
            getMangaProvider: media.getMangaProvider,
            getAsmrProvider: media.getAsmrProvider,
            getProviders: media.getProviders,
            getCatalog: providerApi.getCatalog,
            discordRPC: discordRPCService,
            offlineDb,
            malCacheStore,
          },
          c.req.header('authorization'),
          c.req.header('cookie')
        ),
    })
  )

  app.post('/api/import/mal-xml', async (c) => {
    if (isFrozen()) return c.json({ error: 'Frozen mode is on' }, 403)
    const dbs = getDbs()
    const fields = (await c.req.parseBody().catch(() => ({}))) as Record<
      string,
      string | File | undefined
    >
    const file = fields['xmlfile']
    const buffer = file instanceof File ? Buffer.from(await file.arrayBuffer()) : undefined
    const prepared = prepareMalImport(buffer, {
      erase: fields['erase'],
      useOfflineDb: fields['useOfflineDb'],
      skipFallback: fields['skipFallback'],
    })
    if (!prepared.ok) return c.json(prepared.body, prepared.status)
    const stream = new TransformStream<Uint8Array, Uint8Array>()
    const writer = stream.writable.getWriter()
    const encoder = new TextEncoder()
    let disconnected = false
    c.req.raw.signal.addEventListener(
      'abort',
      () => {
        disconnected = true
      },
      { once: true }
    )
    const sendEvent = (event: string, data: unknown) => {
      if (disconnected) return
      void writer
        .write(encoder.encode(`event: ${event}\ndata: ${JSON.stringify(data)}\n\n`))
        .catch(() => {})
    }
    void executeMalImport(dbs.db, prepared.import, sendEvent).finally(() => {
      void writer.close().catch(() => {})
    })
    return new Response(stream.readable, {
      headers: {
        'Content-Type': 'text/event-stream',
        'Cache-Control': 'no-cache',
        Connection: 'keep-alive',
      },
    })
  })

  app.get('/api/providers', (c) => {
    c.header('Cache-Control', 'no-store')
    return c.json(providerApi.getCatalog())
  })

  app.post('/api/providers/refresh', async (c) => {
    if (profileScope.getStore()?.owner === false)
      return c.json({ error: 'Owner access required' }, 403)
    try {
      return c.json(await providerApi.refresh())
    } catch (err) {
      return c.json({ error: (err as Error).message || 'refresh failed' }, 500)
    }
  })

  app.get('/api/tracker/mal/callback', async (c) => {
    const fail = (reason: string) =>
      c.redirect(`/trackers?mal=error&reason=${encodeURIComponent(reason)}`)
    const error = c.req.query('error')
    if (error) return fail(error)
    const code = c.req.query('code')
    const state = c.req.query('state')
    if (!code || !state) return fail('missing_code')
    try {
      const user = await finishMalLogin(getDbs().db, code, state)
      return c.redirect(`/trackers?mal=success&user=${encodeURIComponent(user.name)}`)
    } catch (err) {
      return fail(err instanceof Error ? err.message : 'MyAnimeList authentication failed')
    }
  })

  app.get('/api/tracker/anilist/callback', (c) => {
    return c.html(`<!doctype html>
<html><head><meta charset="utf-8"><title>AniList - completing login</title></head>
<body style="font-family:system-ui;padding:24px;background:#0b1426;color:#e5eefc"><p>Completing AniList login...</p>
<script>
(function(){
  var qs = new URLSearchParams(location.search);
  var state = qs.get('state');
  var hash = location.hash || '';
  var hp = new URLSearchParams(hash.slice(1));
  if (!state) state = hp.get('state');
  var token = hp.get('access_token');
  var error = hp.get('error') || qs.get('error');
  var frontend = location.origin + '/trackers';
  var nativeFlow = false;
  if (state) {
    try {
      var candidate = decodeURIComponent(state);
      if (candidate.startsWith('/') && !candidate.startsWith('//')) {
        frontend = location.origin + candidate;
      } else {
        var parsed = new URL(candidate, location.origin);
        if (parsed.origin === location.origin) {
          frontend = parsed.href;
        }
      }
    } catch(e) {}
  }
  if (frontend.indexOf('/api/tracker/anilist/callback') !== -1) {
    frontend = location.origin + '/trackers';
    nativeFlow = true;
  }
  if (error) {
    location.replace(frontend + (frontend.indexOf('?') !== -1 ? '&' : '?') + 'anilist=error&reason=' + encodeURIComponent(error));
    return;
  }
  if (token) {
    if (nativeFlow) {
      document.body.innerHTML = '<h3>AniList connected</h3><p>Tap Copy, then return to the app and paste the token:</p><textarea readonly style="width:100%;height:120px">' + token + '</textarea><p><button id="copy" type="button">Copy token</button></p>';
      document.getElementById('copy').onclick = function(){
        var ta = document.querySelector('textarea');
        ta.focus(); ta.select(); ta.setSelectionRange(0, ta.value.length);
        try { document.execCommand('copy'); } catch(e) {}
        if (navigator.clipboard) navigator.clipboard.writeText(token).catch(function(){});
        this.textContent = 'Copied';
      };
      return;
    }
    document.body.innerHTML = '<h3>AniList connected</h3><p>Copy this token back to the app if needed:</p><textarea style="width:100%;height:120px">' + token + '</textarea><p><a id="c" href="#">Continue</a></p>';
    document.getElementById('c').onclick = function(e){ e.preventDefault(); location.replace(frontend + hash); };
    if (frontend.indexOf('/trackers') !== -1) setTimeout(function(){ location.replace(frontend + hash); }, 1200);
    return;
  }
  var code = qs.get('code');
  if (code) {
    location.replace(frontend + (frontend.indexOf('?') !== -1 ? '&' : '?') + 'anilist=error&reason=code_flow_removed');
    return;
  }
  location.replace(frontend + (frontend.indexOf('?') !== -1 ? '&' : '?') + 'anilist=error&reason=no_token');
})();
</script></body></html>`)
  })

  app.post('/api/import/mal-xml-manga', async (c) => {
    if (isFrozen()) return c.json({ error: 'Frozen mode is on' }, 403)
    const fields = (await c.req.parseBody().catch(() => ({}))) as Record<
      string,
      string | File | undefined
    >
    const file = fields['xmlfile']
    if (!(file instanceof File)) return c.json({ error: 'No file' }, 400)
    const eraseRaw: unknown = fields['erase']
    const erase = eraseRaw === true || eraseRaw === 'true' || eraseRaw === '1'
    try {
      const dbs = getDbs()
      if (!dbs.mangaDb || dbs.mangaDb.isClosedCheck()) {
        return notReady(c, { error: 'Manga database is not ready' })
      }
      let result: { myanimelist?: { manga?: Record<string, MangaXmlVal>[] } }
      try {
        result = malMangaXmlParser.parse(Buffer.from(await file.arrayBuffer()).toString()) as {
          myanimelist?: { manga?: Record<string, MangaXmlVal>[] }
        }
      } catch {
        return c.json({ error: 'Invalid XML' }, 400)
      }
      const mangaList = result?.myanimelist?.manga || []
      if (mangaList.length === 0) {
        return c.json({ error: 'No manga found in XML' }, 400)
      }
      const items: MalXmlMangaItem[] = mangaList.map((item) => ({
        malId: parseInt(mangaXmlText(item.series_mangadb_id), 10) || 0,
        title: mangaXmlText(item.series_title),
        status: mapMalMangaXmlStatus(mangaXmlText(item.my_status)),
        chapters: Math.max(parseInt(mangaXmlText(item.my_read_chapters), 10) || 0, 0),
      }))
      const { imported, skipped } = await importMangaFromMalXmlItems(
        dbs.db,
        dbs.mangaDb,
        items,
        erase
      )
      return c.json({ success: true, imported, skipped })
    } catch (err) {
      const message = err instanceof Error ? err.message : 'Import failed'
      return c.json({ error: message }, 500)
    }
  })

  app.get('/api/backup-db', (c) => {
    try {
      const dbs = getDbs()
      const payload = {
        version: 1,
        exportedAt: new Date().toISOString(),
        databases: {
          anime: exportTables(dbs.db, ANIME_SYNC_TABLES),
          manga: exportTables(dbs.mangaDb, MANGA_SYNC_TABLES),
          tv: exportTables(dbs.tvDb, TV_SYNC_TABLES),
          asmr: exportTables(dbs.asmrDb, ASMR_SYNC_TABLES),
        },
      }
      c.header('Content-Disposition', 'attachment; filename="dango-backup.json"')
      return c.json(payload)
    } catch (err) {
      logger.error({ err }, 'Multi-database backup failed')
      return c.json({ error: 'Backup failed' }, 500)
    }
  })

  app.post('/api/database/clear', async (c) => {
    if (isFrozen()) return c.json({ error: 'Frozen mode is on' }, 403)
    const body = (await c.req.json().catch(() => undefined)) as { confirm?: unknown } | undefined
    if (body?.confirm !== true) {
      return c.json({ error: 'Confirmation required' }, 400)
    }
    if (getMalImportStatus().running) {
      return c.json({ error: 'An import is in progress' }, 409)
    }
    try {
      const dbs = getDbs()
      const before = await LibraryRepository.countAll(dbs.db)
      const beforeManga = await LibraryRepository.countManga(dbs.mangaDb)
      const beforeTv = await LibraryRepository.countTv(dbs.tvDb)
      const beforeAsmr = await LibraryRepository.countAsmr(dbs.asmrDb)
      await performWriteTransactionAsync(dbs.db, async (tx) => {
        await LibraryRepository.clearAll(tx)
      })
      await performMangaWriteTransactionAsync(dbs.mangaDb, async (tx) => {
        await LibraryRepository.clearManga(tx)
      })
      await performTvWriteTransactionAsync(dbs.tvDb, async (tx) => {
        await LibraryRepository.clearTv(tx)
      })
      await performAsmrWriteTransactionAsync(dbs.asmrDb, async (tx) => {
        await LibraryRepository.clearAsmr(tx)
      })
      logger.warn(
        { before, beforeManga, beforeTv, beforeAsmr },
        'Library database cleared by user request'
      )
      return c.json({
        success: true,
        deleted: before,
        deletedManga: beforeManga,
        deletedTv: beforeTv,
        deletedAsmr: beforeAsmr,
      })
    } catch {
      return c.json({ error: 'DB error' }, 500)
    }
  })

  app.post('/api/restore-db', async (c) => {
    if (isFrozen()) return c.json({ error: 'Frozen mode is on' }, 403)
    const dbs = getDbs()
    let buffer: Buffer | undefined
    let originalName = ''
    try {
      const body = await c.req.parseBody()
      const file = body['dbfile']
      if (file instanceof File) {
        buffer = Buffer.from(await file.arrayBuffer())
        originalName = file.name || ''
      }
    } catch {
      return c.json({ error: 'No file uploaded.' }, 400)
    }
    if (!buffer) return c.json({ error: 'No file uploaded.' }, 400)
    const head = buffer.slice(0, 16).toString('utf-8').trimStart()
    if (originalName.endsWith('.json') || head.startsWith('{')) {
      return restoreJsonBackup(c, dbs, buffer)
    }
    return restoreLegacyDatabase(c, dbs, buffer, dbAdmin)
  })

  registerAuth(app, getDbs, runSync)
  registerTv(app, media.getTvProvider, media.getProxyRules)
  registerProxy(app, media.getProxyRules)

  app.onError((err: Error & { status?: number }, c) => {
    logger.error({ err, url: c.req.path, method: c.req.method }, 'Unhandled error')
    const status = err.status || 500
    return c.json(
      { error: err.message || 'Internal Server Error', status },
      status as ContentfulStatusCode
    )
  })

  return app
}
