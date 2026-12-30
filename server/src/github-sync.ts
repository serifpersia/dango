import { createOAuthDeviceAuth } from '@octokit/auth-oauth-device'
import { Octokit } from '@octokit/rest'
import { profileService, profileEnv, profileScope } from './profile-scope.js'
import logger from './logger.js'
import { DatabaseWrapper } from './db.js'
import { updateEnvFile } from './utils/env.utils.js'
import { CONFIG } from './config.js'
import { SHIPPED_DEFAULTS } from './shipped-defaults.js'
import {
  emptyRevision,
  importTables,
  normalizePayload,
  readPayloadRevision,
  readPayloadVersion,
  shortRevision,
} from './sync-payload.js'
import type { SyncPayload } from './sync-payload.js'
import {
  SYNC_KINDS,
  withLabel,
  type SyncBackend,
  type SyncBackendOpts,
  type SyncKind,
  type SyncRemoteState,
} from './sync-backend.js'

const log = logger.child({ module: 'GitHubSync' })

const REPO_NAME = 'dango-sync-data'
const LEGACY_REPO_NAME = 'aniweb-sync-data'
const GITHUB_SCOPES = ['repo', 'delete_repo']
const GITHUB_API_HEADERS = {
  accept: 'application/vnd.github+json',
  'x-github-api-version': '2026-03-10',
}

const SYNC_FILENAMES: Record<SyncKind, string> = {
  anime: 'sync.json',
  manga: 'manga.sync.json',
  tv: 'tv.sync.json',
  asmr: 'asmr.sync.json',
}

type DeviceVerification = {
  user_code: string
  verification_uri: string
  expires_in: number
  interval: number
}

type DeviceFlowState = {
  status: 'idle' | 'pending' | 'success' | 'error'
  verification?: DeviceVerification
  error?: string
  user?: { login: string; name?: string | null; avatarUrl?: string | null }
}

type OctokitInstance = {
  rest: {
    users: {
      getAuthenticated: (params?: { headers?: typeof GITHUB_API_HEADERS }) => Promise<{
        data: { login: string; name?: string | null; avatar_url?: string | null }
      }>
    }
    repos: {
      get: (params: {
        owner: string
        repo: string
        headers?: typeof GITHUB_API_HEADERS
      }) => Promise<unknown>
      createForAuthenticatedUser: (params: {
        name: string
        private: boolean
        auto_init: boolean
        description: string
        headers?: typeof GITHUB_API_HEADERS
      }) => Promise<unknown>
      update: (params: {
        owner: string
        repo: string
        name?: string
        description?: string
        headers?: typeof GITHUB_API_HEADERS
      }) => Promise<unknown>
      delete: (params: {
        owner: string
        repo: string
        headers?: typeof GITHUB_API_HEADERS
      }) => Promise<unknown>
      createOrUpdateFileContents: (params: {
        owner: string
        repo: string
        path: string
        message: string
        content: string
        sha?: string
        headers?: typeof GITHUB_API_HEADERS
      }) => Promise<{ data?: { commit?: { sha?: string } } }>
      getContent: (params: {
        owner: string
        repo: string
        path: string
        mediaType?: { format: 'raw' }
        headers?: typeof GITHUB_API_HEADERS
      }) => Promise<{ data: unknown }>
      listCommits: (params: {
        owner: string
        repo: string
        path: string
        per_page: number
        headers?: typeof GITHUB_API_HEADERS
      }) => Promise<{ data: Array<{ sha?: string }> }>
    }
  }
}

function getGitHubClientId() {
  const id = profileEnv('GITHUB_CLIENT_ID') || SHIPPED_DEFAULTS.GITHUB_CLIENT_ID || ''
  if (!id) {
    throw new Error('GITHUB_CLIENT_ID is not configured')
  }
  return id
}

function getSyncFilename(kind: SyncKind): string {
  const base = SYNC_FILENAMES[kind]
  return CONFIG.IS_DEV ? base.replace(/\.json$/, '.dev.json') : base
}

async function loadOctokit(token: string): Promise<OctokitInstance> {
  return new Octokit({
    auth: token,
    request: {
      headers: GITHUB_API_HEADERS,
    },
  }) as OctokitInstance
}

function getErrorStatus(error: unknown): number | undefined {
  if (typeof error === 'object' && error && 'status' in error) {
    return Number((error as { status: unknown }).status)
  }
  return undefined
}

class GitHubSyncService implements SyncBackend {
  readonly name = 'github' as const
  readonly label = 'GitHub'
  private deviceState: DeviceFlowState = { status: 'idle' }
  private remoteCache = new Map<SyncKind, SyncRemoteState>()

  isAuthenticated() {
    return !!profileEnv('GITHUB_TOKEN')
  }

  async migrateFromAniWebSync(): Promise<void> {
    if (!this.isAuthenticated()) return

    try {
      const octokit = await this.getOctokit()
      const { data: user } = await octokit.rest.users.getAuthenticated({
        headers: GITHUB_API_HEADERS,
      })

      try {
        await octokit.rest.repos.get({
          owner: user.login,
          repo: LEGACY_REPO_NAME,
          headers: GITHUB_API_HEADERS,
        })
      } catch (err) {
        if (getErrorStatus(err) === 404) {
          log.info('No legacy aniweb-sync-data repo found. Skipping migration.')
          return
        }
        throw err
      }

      log.info('Found legacy aniweb-sync-data repo. Renaming to dango-sync-data...')

      const existingNew = await octokit.rest.repos
        .get({
          owner: user.login,
          repo: REPO_NAME,
          headers: GITHUB_API_HEADERS,
        })
        .catch(() => null)

      if (existingNew) {
        log.info('dango-sync-data repo already exists. Deleting legacy repo.')
        await octokit.rest.repos.delete({
          owner: user.login,
          repo: LEGACY_REPO_NAME,
          headers: GITHUB_API_HEADERS,
        })
        log.info('Deleted legacy aniweb-sync-data repo.')
        return
      }

      await octokit.rest.repos.update({
        owner: user.login,
        repo: LEGACY_REPO_NAME,
        name: REPO_NAME,
        description: 'Private dango synchronization data.',
        headers: GITHUB_API_HEADERS,
      })

      log.info('Renamed aniweb-sync-data to dango-sync-data.')
    } catch (err) {
      log.error({ err }, 'GitHub sync migration failed')
    }
  }

  getDeviceState(): DeviceFlowState {
    return this.deviceState
  }

  async startDeviceAuth(
    db: DatabaseWrapper,
    runSyncSequence: (
      db: DatabaseWrapper,
      provider?: 'github' | 'google' | 'rclone' | 'none'
    ) => Promise<void>
  ): Promise<DeviceFlowState> {
    if (this.isAuthenticated()) {
      const user = await this.getUserProfile()
      if (user) {
        this.deviceState = {
          status: 'success',
          user: user,
        }
        const { updateEnvFile } = await import('./utils/env.utils.js')
        await updateEnvFile({ SYNC_PROVIDER: 'github' })
        await runSyncSequence(db, 'github')
        return this.deviceState
      } else {
        log.warn('Saved GitHub token is invalid or expired. Clearing for new auth.')
        await this.logout()
      }
    }

    if (this.deviceState.status === 'pending') {
      return this.deviceState
    }

    this.deviceState = { status: 'pending' }

    let resolveVerification: () => void
    const verificationReady = new Promise<void>((resolve) => {
      resolveVerification = resolve
    })

    void this.runDeviceAuth(db, runSyncSequence, resolveVerification!)
    await verificationReady

    return this.deviceState
  }

  async getUserProfile() {
    if (!profileEnv('GITHUB_TOKEN')) return null

    try {
      const octokit = await loadOctokit(profileEnv('GITHUB_TOKEN')!)
      const { data } = await octokit.rest.users.getAuthenticated({
        headers: GITHUB_API_HEADERS,
      })
      profileScope.getStore()?.setCloudAvatar?.(data.avatar_url ?? null)
      return {
        login: data.login,
        name: data.name,
        avatarUrl: data.avatar_url,
      }
    } catch (err) {
      if (getErrorStatus(err) === 401) {
        log.warn('GitHub token is invalid or expired. Logging out.')
        await this.logout()
      }
      return null
    }
  }

  async logout() {
    profileScope.getStore()?.setCloudAvatar?.(null)
    profileScope.getStore()?.claimCloud?.('github', null)
    await updateEnvFile({ GITHUB_TOKEN: '' })
    this.deviceState = { status: 'idle' }
  }

  async fetchState(kind: SyncKind, _opts: SyncBackendOpts): Promise<SyncRemoteState> {
    const config = SYNC_KINDS[kind]
    if (!this.isAuthenticated()) {
      return {
        fingerprint: null,
        revision: emptyRevision(config.tables),
        version: 0,
        legacy: false,
        payload: null,
      }
    }
    return this.loadRemoteState(kind)
  }

  async up(kind: SyncKind, payload: SyncPayload<string>, _opts: SyncBackendOpts): Promise<void> {
    const config = SYNC_KINDS[kind]
    const filename = getSyncFilename(kind)
    const octokit = await this.getOctokit()
    const owner = await this.ensureRepo(octokit)
    const existingSha = await this.getSyncFileSha(octokit, owner, filename)
    const content = Buffer.from(JSON.stringify(payload, null, 2), 'utf8').toString('base64')
    const revision = readPayloadRevision(payload, config.tables)

    const result = await octokit.rest.repos.createOrUpdateFileContents({
      owner,
      repo: REPO_NAME,
      path: filename,
      message: `Sync dango ${withLabel(config.label, 'data')} (${shortRevision(revision)})`,
      content,
      sha: existingSha,
      headers: GITHUB_API_HEADERS,
    })
    const fingerprint = result.data?.commit?.sha ?? null
    if (fingerprint) {
      this.remoteCache.set(kind, {
        fingerprint,
        revision,
        version: readPayloadVersion(payload),
        legacy: typeof payload.revision !== 'string',
        payload,
      })
    } else {
      this.remoteCache.delete(kind)
    }
  }

  async down(kind: SyncKind, db: DatabaseWrapper, _opts: SyncBackendOpts): Promise<void> {
    const config = SYNC_KINDS[kind]
    const state = await this.loadRemoteState(kind)
    if (!state.payload) return
    importTables(db, config.tables, state.payload, {
      libraryTables: config.libraryTables,
      backupName: config.backupName,
    })
  }

  private async runDeviceAuth(
    db: DatabaseWrapper,
    runSyncSequence: (
      db: DatabaseWrapper,
      provider?: 'github' | 'google' | 'rclone' | 'none'
    ) => Promise<void>,
    resolveVerification: () => void
  ) {
    try {
      const auth = createOAuthDeviceAuth({
        clientId: getGitHubClientId(),
        scopes: GITHUB_SCOPES,
        onVerification: (verification) => {
          this.deviceState = {
            status: 'pending',
            verification: {
              user_code: verification.user_code,
              verification_uri: verification.verification_uri,
              expires_in: verification.expires_in,
              interval: verification.interval,
            },
          }
          resolveVerification()
        },
      })

      const authentication = await auth({ type: 'oauth' })
      await updateEnvFile({ GITHUB_TOKEN: authentication.token, SYNC_PROVIDER: 'github' })

      const user = await this.getUserProfile()
      await runSyncSequence(db, 'github')
      this.deviceState = { status: 'success', user: user || undefined }
    } catch (err) {
      this.deviceState = {
        status: 'error',
        error: err instanceof Error ? err.message : 'GitHub device authentication failed.',
      }
      resolveVerification()
      log.error({ err }, 'GitHub device authentication failed')
    }
  }

  private async getOctokit(): Promise<OctokitInstance> {
    if (!profileEnv('GITHUB_TOKEN')) {
      throw new Error('GitHub token is not configured.')
    }

    return loadOctokit(profileEnv('GITHUB_TOKEN')!)
  }

  private async ensureRepo(octokit: OctokitInstance): Promise<string> {
    const { data: user } = await octokit.rest.users.getAuthenticated({
      headers: GITHUB_API_HEADERS,
    })

    try {
      await octokit.rest.repos.get({
        owner: user.login,
        repo: REPO_NAME,
        headers: GITHUB_API_HEADERS,
      })
    } catch (err) {
      if (getErrorStatus(err) !== 404) {
        throw err
      }

      await octokit.rest.repos.createForAuthenticatedUser({
        name: REPO_NAME,
        private: true,
        auto_init: true,
        description: 'Private dango synchronization data.',
        headers: GITHUB_API_HEADERS,
      })
    }

    return user.login
  }

  private async probeFingerprint(
    octokit: OctokitInstance,
    owner: string,
    filePath: string
  ): Promise<string | null> {
    try {
      const { data } = await octokit.rest.repos.listCommits({
        owner,
        repo: REPO_NAME,
        path: filePath,
        per_page: 1,
        headers: GITHUB_API_HEADERS,
      })
      return data[0]?.sha ?? null
    } catch (err) {
      const status = getErrorStatus(err)
      if (status === 404 || status === 409) return null
      throw err
    }
  }

  private async getSyncFileSha(
    octokit: OctokitInstance,
    owner: string,
    filePath: string
  ): Promise<string | undefined> {
    try {
      const response = await octokit.rest.repos.getContent({
        owner,
        repo: REPO_NAME,
        path: filePath,
        headers: GITHUB_API_HEADERS,
      })
      const data = response.data as { type?: string; sha?: string }
      return data?.type === 'file' ? data.sha : undefined
    } catch (err) {
      if (getErrorStatus(err) === 404) return undefined
      throw err
    }
  }

  private async getSyncFileContent(
    octokit: OctokitInstance,
    owner: string,
    filePath: string
  ): Promise<string | null> {
    try {
      const response = await octokit.rest.repos.getContent({
        owner,
        repo: REPO_NAME,
        path: filePath,
        mediaType: { format: 'raw' },
        headers: GITHUB_API_HEADERS,
      })
      const data = response.data
      if (typeof data === 'string') return data
      if (data instanceof ArrayBuffer) return Buffer.from(new Uint8Array(data)).toString('utf8')
      if (ArrayBuffer.isView(data)) {
        return Buffer.from(data.buffer, data.byteOffset, data.byteLength).toString('utf8')
      }
      if (data && typeof data === 'object') {
        const obj = data as { content?: string; encoding?: string; type?: string }
        if (typeof obj.content === 'string') {
          return Buffer.from(obj.content, 'base64').toString('utf8')
        }
        return JSON.stringify(data)
      }
      return null
    } catch (err) {
      if (getErrorStatus(err) === 404) return null
      throw err
    }
  }

  private async loadRemoteState(kind: SyncKind): Promise<SyncRemoteState> {
    const config = SYNC_KINDS[kind]
    const octokit = await this.getOctokit()
    const owner = await this.ensureRepo(octokit)
    const filename = getSyncFilename(kind)
    const fingerprint = await this.probeFingerprint(octokit, owner, filename)
    const cached = this.remoteCache.get(kind)
    if (cached && cached.fingerprint === fingerprint) {
      return cached
    }
    if (!fingerprint) {
      const empty: SyncRemoteState = {
        fingerprint: null,
        revision: emptyRevision(config.tables),
        version: 0,
        legacy: false,
        payload: null,
      }
      this.remoteCache.set(kind, empty)
      return empty
    }
    const content = await this.getSyncFileContent(octokit, owner, filename)
    if (content === null) {
      return {
        fingerprint: null,
        revision: emptyRevision(config.tables),
        version: 0,
        legacy: false,
        payload: null,
      }
    }
    const payload = normalizePayload(
      JSON.parse(content),
      config.tables,
      `GitHub ${withLabel(config.label, 'sync')}`
    )
    const state: SyncRemoteState = {
      fingerprint,
      revision: readPayloadRevision(payload, config.tables),
      version: readPayloadVersion(payload),
      legacy: typeof payload.revision !== 'string',
      payload,
    }
    this.remoteCache.set(kind, state)
    return state
  }
}

export const getGitHubSyncService = profileService(() => new GitHubSyncService())
