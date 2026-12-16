import WebSocket from 'ws'
import logger from './logger.js'
import { CONFIG } from './config.js'
import { updateEnvFile } from './utils/env.utils.js'
import dotenv from 'dotenv'

const log = logger.child({ module: 'DiscordGateway' })

const WEB_CAPABILITIES = 1767421
const BUILD_FLOOR = 695694
const BROWSER_UA =
  'Mozilla/5.0 (Windows NT 10.0; Win64; x64; rv:162.0) Gecko/20100101 Firefox/162.0'

interface PresenceData {
  title: string
  episode: string
  totalEpisodes?: string
  currentTime: number
  duration: number
  thumbnail: string
  isPlaying: boolean
  providerName?: string
  sessionId?: string
  thumbnails?: string[]
  isAdult?: boolean
  stateLine?: string
}

class DiscordGatewayService {
  private gateway: WebSocket | null = null
  private heartbeat: NodeJS.Timeout | null = null
  private token: string | null = null
  private reconnectTimeout: NodeJS.Timeout | null = null
  private lastActivity: PresenceData | null = null
  private lastIdlePage: string | null = null
  private isEnabled = false
  private readonly RECONNECT_DELAY = 15000
  private readonly MAX_RECONNECT_DELAY = 300000
  private retryCount = 0
  private sessionId: string | null = null
  private resumeUrl: string | null = null
  private seq: number | null = null
  private sessionReady = false
  private readyAt = 0
  private unauthenticated = 0
  private clientBuildNumber = BUILD_FLOOR
  private buildLookupDone = false
  private lastSentPresence: string | null = null
  private externalAssetCache = new Map<string, string>()
  private logoAssetId: string | null = null
  private logoAssetChecked = false

  public setEnabled(enabled: boolean) {
    this.isEnabled = enabled
    if (enabled) {
      this.loadToken()
      void this.connect()
    } else {
      this.disconnect()
    }
  }

  public get serviceEnabled(): boolean {
    return this.isEnabled && !!this.token && this.token.length > 30
  }

  public hasToken(): boolean {
    return !!this.token && this.token.length > 30
  }

  private loadToken() {
    this.token = process.env.DISCORD_GATEWAY_TOKEN || null
    this.logoAssetId = null
    this.logoAssetChecked = false
  }

  private systemLocale(): string {
    return Intl.DateTimeFormat().resolvedOptions().locale || 'en-US'
  }

  private systemTimezone(): string {
    return Intl.DateTimeFormat().resolvedOptions().timeZone || 'UTC'
  }

  private webProperties() {
    return {
      os: 'Windows',
      browser: 'Firefox',
      device: '',
      device_model_name: '',
      system_locale: this.systemLocale(),
      browser_user_agent: BROWSER_UA,
      browser_version: '162.0',
      os_version: '10',
      referrer: '',
      referring_domain: '',
      referrer_current: '',
      referring_domain_current: '',
      release_channel: 'stable',
      client_build_number: this.clientBuildNumber,
      client_event_source: null,
    }
  }

  private webHeaders(): Record<string, string> {
    return {
      'User-Agent': BROWSER_UA,
      'X-Super-Properties': Buffer.from(JSON.stringify(this.webProperties())).toString('base64'),
      'X-Debug-Options': 'bugReporterEnabled',
      'X-Discord-Locale': this.systemLocale(),
      'X-Discord-Timezone': this.systemTimezone(),
      Origin: 'https://discord.com',
      Referer: 'https://discord.com/channels/@me',
    }
  }

  private async lookupBuildNumber() {
    if (this.buildLookupDone) return
    this.buildLookupDone = true
    try {
      const htmlRes = await fetch('https://discord.com/app', {
        headers: { 'User-Agent': BROWSER_UA },
        signal: AbortSignal.timeout(10000),
      })
      if (!htmlRes.ok) return
      const html = await htmlRes.text()
      const asset = html.match(/\/assets\/sentry\.[^"]+\.js/)
      if (!asset) return
      const jsRes = await fetch(`https://discord.com${asset[0]}`, {
        headers: { 'User-Agent': BROWSER_UA },
        signal: AbortSignal.timeout(10000),
      })
      if (!jsRes.ok) return
      const js = await jsRes.text()
      const build = Number(js.match(/"buildNumber","(\d+)"/)?.[1])
      if (Number.isFinite(build) && build >= BUILD_FLOOR && build < BUILD_FLOOR + 1000000) {
        this.clientBuildNumber = build
      }
    } catch {}
  }

  public reloadToken() {
    dotenv.config({ path: CONFIG.ENV_PATH, override: true })
    this.loadToken()
    if (this.serviceEnabled) {
      this.disconnect()
      void this.connect()
    }
  }

  private async getExternalAsset(url: string): Promise<string | null> {
    if (!CONFIG.DISCORD_CLIENT_ID || !this.token) return null
    const cached = this.externalAssetCache.get(url)
    if (cached) return cached

    try {
      const res = await fetch(
        `https://discord.com/api/v9/applications/${CONFIG.DISCORD_CLIENT_ID}/external-assets`,
        {
          method: 'POST',
          headers: {
            ...this.webHeaders(),
            Authorization: this.token,
            'Content-Type': 'application/json',
          },
          body: JSON.stringify({ urls: [url] }),
        }
      )
      const text = await res.text()
      if (!res.ok) {
        log.warn(`external-assets proxy failed ${res.status}: ${text.slice(0, 200)}`)
        return null
      }
      const data = JSON.parse(text) as Array<{ external_asset_path: string }>
      if (!data[0]?.external_asset_path) return null
      const mp = `mp:${data[0].external_asset_path}`
      this.externalAssetCache.set(url, mp)
      return mp
    } catch (err) {
      log.warn({ err }, 'external-assets proxy error')
      return null
    }
  }

  private async getLogoAssetId(): Promise<string | null> {
    if (!CONFIG.DISCORD_CLIENT_ID || !this.token) return null
    if (this.logoAssetChecked) return this.logoAssetId

    try {
      const res = await fetch(
        `https://discord.com/api/v9/oauth2/applications/${CONFIG.DISCORD_CLIENT_ID}/assets`,
        { headers: { ...this.webHeaders(), Authorization: this.token } }
      )
      const text = await res.text()
      if (!res.ok) {
        log.warn(`application assets fetch failed ${res.status}: ${text.slice(0, 200)}`)
        this.logoAssetChecked = true
        return null
      }
      const assets = JSON.parse(text) as Array<{ id?: string; name?: string }>
      this.logoAssetId = assets.find((asset) => asset.name === 'logo')?.id ?? null
      this.logoAssetChecked = true
      return this.logoAssetId
    } catch (err) {
      log.warn({ err }, 'application assets fetch error')
      this.logoAssetChecked = true
      return null
    }
  }

  private resolveImageUrl(data: PresenceData): string | null {
    const isSafeUrl = (url: string): boolean => {
      if (!url.startsWith('https://')) return false
      if (url.includes('localhost') || url.includes('127.0.0.1')) return false
      if (url.includes('s4.anilist.co') || url.includes('anilistcdn')) return true
      const blocked = ['youtube-anime.com', 'animepahe', 'animeya.cc', 'gogocdn.net']
      return !blocked.some((d) => url.includes(d))
    }

    let thumb = data.thumbnail
    if (thumb && thumb.includes('/api/image-proxy')) {
      const m = thumb.match(/url=([^&]+)/)
      if (m) {
        try {
          thumb = decodeURIComponent(m[1])
        } catch (_e) {
          void _e
        }
      }
    }
    if (thumb && data.providerName !== 'AnimePahe' && isSafeUrl(thumb)) return thumb
    if (data.thumbnails) {
      const safe = data.thumbnails.find(
        (t) => t && (t.includes('s4.anilist.co') || t.includes('anilistcdn'))
      )
      if (safe) return safe
    }
    if (thumb && isSafeUrl(thumb)) return thumb
    return null
  }

  public async updatePresence(data: PresenceData) {
    this.lastActivity = data
    this.lastIdlePage = null
    if (
      !this.isEnabled ||
      !this.sessionReady ||
      !this.gateway ||
      this.gateway.readyState !== WebSocket.OPEN
    )
      return

    const name = 'dango'
    const details = data.title
    const state = data.stateLine
      ? data.stateLine
      : `Episode ${data.episode}${data.totalEpisodes ? `/${data.totalEpisodes}` : ''}`
    const type = data.providerName === 'ASMR' ? 2 : 3

    const imageUrl = this.resolveImageUrl(data)
    let assets: { large_image?: string; large_text?: string } | undefined

    if (CONFIG.DISCORD_CLIENT_ID) {
      const image = imageUrl ? await this.getExternalAsset(imageUrl) : null
      const logo = image ?? (await this.getLogoAssetId())
      if (logo) {
        assets = { large_image: logo, large_text: data.title.slice(0, 128) }
      }
    }

    const presence: {
      status: string
      since: number | null
      activities: Array<{
        name: string
        type: number
        state: string
        details?: string
        timestamps?: { start: number; end: number }
        application_id?: string
        assets?: {
          large_image?: string
          large_text?: string
        }
        buttons?: string[]
        metadata?: { button_urls?: string[] }
        status_display_type?: number
      }>
      afk: boolean
    } = {
      status: 'online',
      since: null,
      activities: [
        {
          name,
          type,
          state: data.isPlaying ? state : `${state} (Paused)`,
          details,
          ...(CONFIG.DISCORD_CLIENT_ID ? { application_id: CONFIG.DISCORD_CLIENT_ID } : {}),
          ...(assets ? { assets } : {}),
          buttons: ['Learn More'],
          metadata: { button_urls: ['https://github.com/serifpersia/dango'] },
          status_display_type: 2,
        },
      ],
      afk: false,
    }

    const nowMs = Date.now()
    if (data.isPlaying) {
      if (data.currentTime && data.currentTime > 0) {
        presence.since = nowMs - Math.round(data.currentTime * 1000)
      }
      if (data.duration && data.duration > data.currentTime) {
        presence.activities[0].timestamps = {
          start: nowMs - Math.round(data.currentTime * 1000),
          end: nowMs + Math.round((data.duration - data.currentTime) * 1000),
        }
      }
    }

    if (!this.sessionReady || !this.gateway || this.gateway.readyState !== WebSocket.OPEN) return

    const text = JSON.stringify({ op: 3, d: presence })
    if (text === this.lastSentPresence) return
    if (Buffer.byteLength(text) > 4096) {
      log.warn(`presence payload ${Buffer.byteLength(text)} bytes over 4096 limit, skipping`)
      return
    }
    try {
      this.gateway.send(text)
      this.lastSentPresence = text
    } catch (err) {
      log.error({ err }, 'Failed to send gateway presence update')
    }
  }

  public async setIdleStatus(page: string) {
    this.lastIdlePage = page
    this.lastActivity = null
    if (
      !this.isEnabled ||
      !this.sessionReady ||
      !this.gateway ||
      this.gateway.readyState !== WebSocket.OPEN
    )
      return

    const pageLabels: Record<string, { details: string; state: string }> = {
      home: { details: 'Home', state: 'Browsing anime' },
      'home-anime': { details: 'Home', state: 'Browsing anime' },
      'home-manga': { details: 'Home', state: 'Browsing manga' },
      'home-tv': { details: 'Home', state: 'Browsing movies & shows' },
      'home-asmr': { details: 'Home', state: 'Browsing ASMR works' },
      search: { details: 'Search', state: 'Exploring titles...' },
      'search-anime': { details: 'Anime Search', state: 'Browsing titles' },
      'search-manga': { details: 'Manga Search', state: 'Browsing titles' },
      'search-tv': { details: 'TV Search', state: 'Browsing titles' },
      'search-asmr': { details: 'ASMR Search', state: 'Browsing titles' },
      watchlist: { details: 'Watchlist', state: 'Reviewing the watchlist' },
      'tv-watchlist': { details: 'TV Watchlist', state: 'Reviewing the watchlist' },
      'reading-list': { details: 'Reading List', state: 'Reviewing the reading list' },
      'listening-list': { details: 'Listening List', state: 'Reviewing the listening list' },
      anime: { details: 'Anime Info', state: 'Reading show details' },
      insights: { details: 'Insights', state: 'Reviewing stats' },
      settings: { details: 'Settings', state: 'Tweaking preferences' },
      trackers: { details: 'Trackers', state: 'Syncing watchlists' },
      map: { details: 'Map', state: 'Exploring the global user map' },
      asmr: { details: 'ASMR Info', state: 'Reading details' },
      tv: { details: 'TV Info', state: 'Reading show details' },
      manga: { details: 'Manga Info', state: 'Reading manga details' },
    }

    const label = pageLabels[page] ?? { details: 'dango', state: 'Idle' }
    const isListening = page === 'asmr' || page === 'home-asmr' || page === 'search-asmr'

    const logo = await this.getLogoAssetId()

    const text = JSON.stringify({
      op: 3,
      d: {
        status: 'online',
        since: null,
        activities: [
          {
            name: 'dango',
            type: isListening ? 2 : 3,
            state: label.state,
            details: label.details,
            ...(CONFIG.DISCORD_CLIENT_ID ? { application_id: CONFIG.DISCORD_CLIENT_ID } : {}),
            ...(logo
              ? {
                  assets: {
                    large_image: logo,
                    ...(isListening ? {} : { large_text: 'dango' }),
                  },
                }
              : {}),
            buttons: ['Learn More'],
            metadata: { button_urls: ['https://github.com/serifpersia/dango'] },
            status_display_type: 2,
          },
        ],
        afk: false,
      },
    })

    if (text === this.lastSentPresence) return
    if (!this.sessionReady || !this.gateway || this.gateway.readyState !== WebSocket.OPEN) return

    try {
      this.gateway.send(text)
      this.lastSentPresence = text
    } catch (err) {
      log.error({ err }, 'Failed to send gateway idle status')
    }
  }

  public clearPresence() {
    if (!this.isEnabled) return
    if (this.sessionReady && this.gateway && this.gateway.readyState === WebSocket.OPEN) {
      try {
        this.gateway.send(
          JSON.stringify({
            op: 3,
            d: { status: 'online', since: null, activities: [], afk: false },
          })
        )
        this.lastSentPresence = null
      } catch {}
    }
    this.lastActivity = null
    this.lastIdlePage = null
  }

  public shutdown() {
    this.isEnabled = false
    this.token = null
    this.disconnect()
  }

  public disconnect() {
    const wasReady = this.sessionReady
    this.retryCount = 0
    this.sessionId = null
    this.resumeUrl = null
    this.seq = null
    this.sessionReady = false
    this.lastSentPresence = null
    if (this.reconnectTimeout) {
      clearTimeout(this.reconnectTimeout)
      this.reconnectTimeout = null
    }
    if (this.gateway) {
      try {
        if (wasReady && this.gateway.readyState === WebSocket.OPEN) {
          this.gateway.send(
            JSON.stringify({
              op: 3,
              d: { status: 'online', since: null, activities: [], afk: false },
            })
          )
        }
        this.gateway.close()
      } catch {}
      this.gateway = null
    }
    if (this.heartbeat) {
      clearInterval(this.heartbeat)
      this.heartbeat = null
    }
  }

  private restorePresence() {
    if (this.lastActivity) {
      void this.updatePresence(this.lastActivity).catch((err) =>
        log.warn({ err }, 'failed to restore presence after READY')
      )
    } else if (this.lastIdlePage) {
      void this.setIdleStatus(this.lastIdlePage).catch((err) =>
        log.warn({ err }, 'failed to restore idle presence after READY')
      )
    } else {
      void this.setIdleStatus('idle').catch((err) =>
        log.warn({ err }, 'failed to restore idle presence after READY')
      )
    }
  }

  private async connect() {
    if (!this.isEnabled || !this.token || this.gateway) return
    await this.lookupBuildNumber()
    if (!this.isEnabled || !this.token || this.gateway) return

    const properties = this.webProperties()
    const resuming = !!(this.sessionId && this.resumeUrl && this.seq !== null)
    const baseUrl = resuming ? this.resumeUrl : 'wss://gateway.discord.gg'
    const wsUrl = `${baseUrl}/?encoding=json&v=10`
    log.debug('Connecting Discord gateway')
    this.sessionReady = false

    const locale = this.systemLocale()
    this.gateway = new WebSocket(wsUrl, {
      headers: {
        ...this.webHeaders(),
        Pragma: 'no-cache',
        'Cache-Control': 'no-cache',
        'Accept-Encoding': 'gzip, deflate, br, zstd',
        'Accept-Language': `${locale},${locale.split('-')[0]};q=0.9`,
      },
    })
    let heartbeatInterval = 41250
    let acked = true

    this.gateway.on('open', () => {
      if (!this.gateway || this.gateway.readyState !== WebSocket.OPEN) return
      if (resuming) {
        this.gateway.send(
          JSON.stringify({
            op: 6,
            d: { token: this.token, session_id: this.sessionId, seq: this.seq },
          })
        )
      } else {
        this.gateway.send(
          JSON.stringify({
            op: 2,
            d: {
              token: this.token,
              capabilities: WEB_CAPABILITIES,
              properties,
              compress: false,
              client_state: { guild_versions: {} },
            },
          })
        )
      }
    })

    this.gateway.on('message', (data) => {
      try {
        const msg = JSON.parse(data.toString())
        if (typeof msg.s === 'number') this.seq = msg.s
        if (msg.op === 10) {
          heartbeatInterval = msg.d.heartbeat_interval

          if (this.heartbeat) clearInterval(this.heartbeat)
          this.heartbeat = setInterval(() => {
            try {
              if (!this.gateway || this.gateway.readyState !== WebSocket.OPEN) return
              if (!acked) {
                this.handleDisconnect()
                return
              }
              acked = false
              this.gateway.send(JSON.stringify({ op: 1, d: this.seq }))
            } catch {}
          }, heartbeatInterval)
        } else if (msg.op === 11) {
          acked = true
        } else if (msg.op === 0) {
          if (msg.t === 'READY') {
            this.sessionReady = true
            this.readyAt = Date.now()
            this.retryCount = 0
            this.sessionId = msg.d.session_id ?? this.sessionId
            this.resumeUrl = msg.d.resume_gateway_url || this.resumeUrl
            const rotated = msg.d.auth_token
            if (typeof rotated === 'string' && rotated && rotated !== this.token) {
              this.token = rotated
              void updateEnvFile({ DISCORD_GATEWAY_TOKEN: rotated }).catch(() => {})
              log.debug('consumed rotated auth_token from READY')
            }
            log.info(`Gateway READY as ${msg.d.user?.username || 'unknown'}`)
            this.lastSentPresence = null
            this.logoAssetChecked = false
            this.restorePresence()
          } else if (msg.t === 'RESUMED') {
            this.sessionReady = true
            this.readyAt = Date.now()
            this.retryCount = 0
            this.lastSentPresence = null
            log.info('Gateway RESUMED')
            this.restorePresence()
          }
        } else if (msg.op === 7) {
          log.warn('Gateway reconnect requested by Discord')
          this.handleDisconnect()
        } else if (msg.op === 9) {
          log.warn('Gateway invalid session, reconnecting...')
          this.sessionId = null
          this.resumeUrl = null
          this.seq = null
          this.handleDisconnect()
        }
      } catch (err) {
        log.debug({ err }, 'Gateway message parse error')
      }
    })

    this.gateway.on('close', (code, reason) => {
      const line = `Gateway closed ${code} ${reason.toString().slice(0, 100)}`
      if (this.retryCount === 0) log.warn(line)
      else log.debug(line)
      if (code === 4007 || code === 4009) {
        this.sessionId = null
        this.seq = null
      }
      this.handleDisconnect(code)
    })

    this.gateway.on('error', (err) => {
      if (this.retryCount === 0) log.error(err, 'Gateway WebSocket error')
      else log.debug({ err }, 'Gateway WebSocket error')
      this.handleDisconnect()
    })
  }

  private handleDisconnect(code?: number) {
    const wasReady = this.sessionReady
    if (this.heartbeat) {
      clearInterval(this.heartbeat)
      this.heartbeat = null
    }
    const old = this.gateway
    this.gateway = null
    this.sessionReady = false
    try {
      old?.close()
    } catch {}

    if (code === 4004) {
      if (this.reconnectTimeout) {
        clearTimeout(this.reconnectTimeout)
        this.reconnectTimeout = null
      }
      log.warn('Discord token rejected. Save a fresh token in Settings > Presence.')
      return
    }

    if (this.isEnabled && this.token) {
      let delay: number
      if (code === 4003) {
        this.sessionId = null
        this.resumeUrl = null
        this.seq = null
        if (wasReady && this.readyAt && Date.now() - this.readyAt >= 60000) {
          this.unauthenticated = 0
        }
        delay = Math.min(60000, 5000 * Math.pow(2, Math.min(this.unauthenticated, 4)))
        this.unauthenticated++
      } else {
        delay = Math.min(
          this.RECONNECT_DELAY * Math.pow(2, Math.min(this.retryCount, 5)),
          this.MAX_RECONNECT_DELAY
        )
        this.retryCount++
      }
      if (this.reconnectTimeout) clearTimeout(this.reconnectTimeout)
      this.reconnectTimeout = setTimeout(() => {
        this.reconnectTimeout = null
        void this.connect()
      }, delay)
    }
  }
}

export const discordGatewayService = new DiscordGatewayService()
