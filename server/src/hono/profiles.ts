import type { Hono, Context } from 'hono'
import { bodyLimit } from 'hono/body-limit'
import { getCookie, setCookie, deleteCookie } from 'hono/cookie'
import { PROFILE_COOKIE, type ProfileStore } from '../profiles.js'
import { profileScope } from '../profile-scope.js'
import { getGoogleDriveService } from '../google.js'
import { getGitHubSyncService } from '../github-sync.js'
import { getActiveProvider } from '../sync.js'
import { closeTrackerActivityStreams } from './tracker-activity.js'

type JsonObject = Record<string, unknown>

export function profileToken(c: Context) {
  return getCookie(c, PROFILE_COOKIE)
}

export function registerProfiles(app: Hono, getStore: () => ProfileStore | undefined) {
  const failures = new Map<string, { attempts: number; until: number }>()
  app.use('/api/profiles/*', bodyLimit({ maxSize: 3 * 1024 * 1024 }))

  app.get('/api/profiles/status', (c) => {
    const store = getStore()
    if (!store) return c.json({ error: 'Profiles initializing' }, 503)
    c.header('Cache-Control', 'no-store')
    const current = store.resolve(profileToken(c))
    const profiles = store.list().map((p) => ({
      ...p,
      image: store.getAvatar(p.id) ?? p.cloudAvatar ?? null,
    }))
    return c.json({ profiles, current: current ?? null })
  })

  app.get('/api/profiles/avatar/:id', (c) => {
    const avatar = getStore()?.getAvatar(c.req.param('id'))
    if (!avatar) return c.notFound()
    const [header, encoded] = avatar.split(',')
    c.header('Content-Type', header.slice(5, header.indexOf(';')))
    c.header('Cache-Control', 'no-store')
    c.header('X-Content-Type-Options', 'nosniff')
    return c.body(Buffer.from(encoded, 'base64'))
  })

  app.post('/api/profiles/login', async (c) => {
    const store = getStore()
    if (!store) return c.json({ error: 'Profiles initializing' }, 503)
    const body = await c.req.json<JsonObject>().catch(() => null)
    if (
      !body ||
      typeof body.id !== 'string' ||
      typeof body.password !== 'string' ||
      body.password.length > 256
    )
      return c.json({ error: 'Invalid login' }, 400)
    for (const [key, value] of failures) if (value.until < Date.now()) failures.delete(key)
    const failure = failures.get(body.id)
    if (failure && failure.attempts >= 10)
      return c.json({ error: 'Too many attempts. Try again in 5 minutes.' }, 429)
    try {
      const token = store.login(body.id, body.password)
      failures.delete(body.id)
      const previous = profileToken(c)
      const oldProfile = store.resolve(previous)
      const oldDb = oldProfile && store.scope(oldProfile.id).dbs?.db
      if (oldDb) closeTrackerActivityStreams(oldDb)
      if (previous) store.logout(previous)
      setCookie(c, PROFILE_COOKIE, token, {
        httpOnly: true,
        sameSite: 'Lax',
        path: '/',
        maxAge: 30 * 86400,
        secure: new URL(c.req.url).protocol === 'https:',
      })
      return c.json({ success: true })
    } catch {
      if (store.get(body.id))
        failures.set(body.id, {
          attempts: (failure?.attempts ?? 0) + 1,
          until: failure?.until ?? Date.now() + 300000,
        })
      return c.json({ error: 'Invalid profile or password' }, 401)
    }
  })

  app.post('/api/profiles/logout', (c) => {
    const token = profileToken(c)
    const store = getStore()
    const profile = store?.resolve(token)
    const expected = c.req.header('x-dango-profile-id')
    if (expected && profile && expected !== profile.id)
      return c.json({ error: 'PROFILE_CHANGED' }, 409)
    const db = profile && store?.scope(profile.id).dbs?.db
    if (db) closeTrackerActivityStreams(db)
    if (token) getStore()?.logout(token)
    deleteCookie(c, PROFILE_COOKIE, { path: '/' })
    return c.json({ success: true })
  })

  app.post('/api/profiles/create', async (c) => {
    const store = getStore()
    if (!store) return c.json({ error: 'Profiles initializing' }, 503)
    const body = await c.req.json<JsonObject>().catch(() => null)
    if (!body || typeof body !== 'object') return c.json({ error: 'Invalid profile' }, 400)
    if (!store.resolve(profileToken(c))?.owner) {
      const owner = store.list().find((profile) => profile.owner)
      if (!owner) return c.json({ error: 'Owner profile not found' }, 403)
      for (const [key, value] of failures) if (value.until < Date.now()) failures.delete(key)
      const failure = failures.get(owner.id)
      if (failure && failure.attempts >= 10)
        return c.json({ error: 'Too many attempts. Try again in 5 minutes.' }, 429)
      if (typeof body.ownerPassword !== 'string' || body.ownerPassword.length > 256)
        return c.json({ error: 'Owner password required' }, 403)
      try {
        store.logout(store.login(owner.id, body.ownerPassword))
        failures.delete(owner.id)
      } catch {
        failures.set(owner.id, {
          attempts: (failure?.attempts ?? 0) + 1,
          until: failure?.until ?? Date.now() + 300000,
        })
        return c.json({ error: 'Incorrect owner password' }, 401)
      }
    }
    try {
      return c.json(store.create(body.name, body.password, body.hint))
    } catch (error) {
      return c.json({ error: error instanceof Error ? error.message : 'Invalid profile' }, 400)
    }
  })

  app.use('/api/*', async (c, next) => {
    const store = getStore()
    if (!store || c.req.path.startsWith('/api/internal/')) return next()
    if (c.req.path === '/api/tracker/anilist/callback') return next()
    let profile = store.resolve(profileToken(c))
    if (!profile) {
      let profileId: string | null | undefined
      if (c.req.path === '/api/auth/google/callback') {
        profileId = store.consumeOAuth(c.req.query('state') ?? '')
      } else if (c.req.path === '/api/tracker/mal/callback') {
        const m = /^mal:([^:]+):([0-9a-f]{64})$/.exec(c.req.query('state') ?? '')
        if (m && store.consumeOAuth(m[2]) === m[1]) profileId = m[1]
      }
      const oauthProfile = profileId ? store.get(profileId) : undefined
      if (oauthProfile) {
        const token = store.createSession(oauthProfile.id)
        setCookie(c, PROFILE_COOKIE, token, {
          httpOnly: true,
          sameSite: 'Lax',
          path: '/',
          expires: new Date(Date.now() + 30 * 24 * 60 * 60 * 1000),
        })
        profile = oauthProfile
      }
    }
    if (!profile) return c.json({ error: 'PROFILE_AUTH_REQUIRED' }, 401)
    const expected = c.req.header('x-dango-profile-id') ?? c.req.query('_profile')
    if (expected && expected !== profile.id) return c.json({ error: 'PROFILE_CHANGED' }, 409)
    if (c.req.path === '/api/auth/google/callback') {
      const state = c.req.query('state') ?? ''
      if (state && !store.resolve(profileToken(c))) {
        // OAuth state already consumed above when browser had no profile cookie.
      } else if (!store.finishOAuth(profile.id, state)) {
        return c.json({ error: 'Invalid or expired login. Start again from your profile.' }, 400)
      }
    }
    const dbs = await store.load(profile.id)
    if (!store.get(profile.id)) return c.json({ error: 'PROFILE_AUTH_REQUIRED' }, 401)
    const scope = store.scope(profile.id)
    scope.dbs = dbs
    scope.owner = profile.owner
    return profileScope.run(scope, next)
  })

  app.get('/api/profiles/current', async (c) => {
    const scope = profileScope.getStore()!
    const profile = getStore()!.get(scope.id)!
    let cloudAvatar: string | null = null
    const active = getActiveProvider()
    const provider =
      active === 'google' || active === 'github'
        ? active
        : getGitHubSyncService().isAuthenticated()
          ? 'github'
          : getGoogleDriveService().isAuthenticated()
            ? 'google'
            : 'none'
    if (!profile.avatar && provider === 'github')
      cloudAvatar = (await getGitHubSyncService().getUserProfile())?.avatarUrl ?? null
    if (!profile.avatar && provider === 'google')
      cloudAvatar = (await getGoogleDriveService().getUserProfile())?.picture ?? null
    if (!profile.avatar) scope.setCloudAvatar?.(cloudAvatar)
    c.header('Cache-Control', 'no-store')
    return c.json({ ...profile, image: profile.avatar ?? cloudAvatar })
  })

  app.post('/api/profiles/update', async (c) => {
    try {
      const body = await c.req.json<JsonObject>()
      const store = getStore()!
      const id = profileScope.getStore()!.id
      store.update(id, body)
      if (typeof body.password === 'string') {
        if (profileScope.getStore()?.dbs?.db)
          closeTrackerActivityStreams(profileScope.getStore()!.dbs!.db)
        const token = store.login(id, body.password)
        setCookie(c, PROFILE_COOKIE, token, {
          httpOnly: true,
          sameSite: 'Lax',
          path: '/',
          maxAge: 30 * 86400,
          secure: new URL(c.req.url).protocol === 'https:',
        })
      }
      return c.json({ success: true })
    } catch (error) {
      return c.json({ error: error instanceof Error ? error.message : 'Invalid profile' }, 400)
    }
  })

  app.post('/api/profiles/reset-password', async (c) => {
    if (!profileScope.getStore()?.owner) return c.json({ error: 'Owner access required' }, 403)
    const body = await c.req.json<JsonObject>().catch(() => null)
    if (!body || typeof body.id !== 'string')
      return c.json({ error: 'Profile ID is required' }, 400)
    try {
      const store = getStore()!
      const target = store.get(body.id)
      if (!target) return c.json({ error: 'Profile not found' }, 400)
      if (target.owner)
        return c.json({ error: 'Use your own profile settings to change the owner password' }, 400)
      store.resetPassword(body.id, body.password, body.hint)
      return c.json({ success: true })
    } catch (error) {
      return c.json(
        { error: error instanceof Error ? error.message : 'Could not reset password' },
        400
      )
    }
  })

  app.post('/api/profiles/delete', async (c) => {
    if (!profileScope.getStore()?.owner) return c.json({ error: 'Owner access required' }, 403)
    const body = await c.req.json<JsonObject>().catch(() => null)
    if (!body || body.confirm !== true) return c.json({ error: 'Confirmation required' }, 400)
    try {
      const store = getStore()!
      const target = typeof body.id === 'string' ? store.get(body.id) : undefined
      if (target?.owner) return c.json({ error: 'The owner profile cannot be deleted' }, 400)
      if (target) {
        const db = store.scope(target.id).dbs?.db
        if (db) closeTrackerActivityStreams(db)
      }
      store.remove(body.id)
      return c.json({ success: true })
    } catch (error) {
      return c.json(
        { error: error instanceof Error ? error.message : 'Could not delete profile' },
        400
      )
    }
  })
}
