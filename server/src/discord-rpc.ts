import { Client, StatusDisplayType } from '@xhayper/discord-rpc'
import logger from './logger.js'
import { CONFIG } from './config.js'
import { discordGatewayService } from './discord-gateway.js'

const log = logger.child({ module: 'DiscordRPC' })

interface DiscordActivityData {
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

class DiscordRPCService {
  private client: Client | null = null
  private isEnabled: boolean = false
  private hideMature: boolean = true
  private reconnectTimeout: NodeJS.Timeout | null = null
  private lastActivity: DiscordActivityData | null = null
  private currentSessionId: string | null = null
  private hasPagePresence: boolean = false
  private hasEverConnected: boolean = false
  private permanentlyDisabled: boolean = false
  private heartbeats: Map<string, number> = new Map()
  private heartbeatTimer: NodeJS.Timeout | null = null
  private retryCount: number = 0
  private readonly MAX_RETRIES = 5
  private readonly INITIAL_RECONNECT_DELAY = 15000
  private readonly MAX_RECONNECT_DELAY = 300000
  private readonly HEARTBEAT_TIMEOUT = 40000
  private readonly HEARTBEAT_CHECK_INTERVAL = 10000

  public async setEnabled(enabled: boolean) {
    if (this.isEnabled === enabled) return
    this.isEnabled = enabled
    if (enabled) {
      if (this.permanentlyDisabled) {
        log.debug('Discord Rich Presence is unavailable on this device/session. Not retrying.')
        this.isEnabled = false
        return
      }
      this.retryCount = 0
      discordGatewayService.setEnabled(true)
      if (!discordGatewayService.serviceEnabled) {
        this.connect()
      }
    } else {
      await this.disconnect()
      discordGatewayService.setEnabled(false)
    }
  }

  public get isServiceEnabled(): boolean {
    return this.isEnabled && (this.client !== null || discordGatewayService.serviceEnabled)
  }

  public setHideMature(hide: boolean) {
    this.hideMature = hide
  }

  public heartbeat(sessionId: string) {
    this.heartbeats.set(sessionId, Date.now())
    if (!this.heartbeatTimer && this.isEnabled) {
      this.heartbeatTimer = setInterval(() => {
        void this.checkHeartbeats()
      }, this.HEARTBEAT_CHECK_INTERVAL)
    }
  }

  public removeHeartbeat(sessionId: string) {
    const hadSession = this.heartbeats.has(sessionId)
    this.heartbeats.delete(sessionId)
    if (hadSession && this.heartbeats.size === 0) {
      void this.setIdleStatus('idle')
    }
    void this.checkHeartbeats()
  }

  private isLocked(sessionId?: string): boolean {
    if (!sessionId || !this.currentSessionId || sessionId === this.currentSessionId) return false
    const lastSeen = this.heartbeats.get(this.currentSessionId)
    return lastSeen !== undefined && Date.now() - lastSeen <= this.HEARTBEAT_TIMEOUT
  }

  private async checkHeartbeats() {
    if (!this.isEnabled) {
      if (this.heartbeatTimer) {
        clearInterval(this.heartbeatTimer)
        this.heartbeatTimer = null
      }
      return
    }

    const hadActivity = !!(
      this.heartbeats.size > 0 ||
      this.hasPagePresence ||
      this.lastActivity ||
      this.currentSessionId
    )

    const now = Date.now()
    for (const [sessionId, lastSeen] of this.heartbeats) {
      if (now - lastSeen > this.HEARTBEAT_TIMEOUT) {
        this.heartbeats.delete(sessionId)
      }
    }

    if (this.currentSessionId && !this.heartbeats.has(this.currentSessionId)) {
      this.lastActivity = null
      this.currentSessionId = null
      this.hasPagePresence = false
    }

    if (this.heartbeats.size === 0) {
      if (this.heartbeatTimer) {
        clearInterval(this.heartbeatTimer)
        this.heartbeatTimer = null
      }
      if (hadActivity) {
        this.lastActivity = null
        this.currentSessionId = null
        this.hasPagePresence = false
        await this.setIdleStatus('idle')
      }
    }
  }

  private async connect() {
    if (!this.isEnabled || this.client || this.permanentlyDisabled) return

    if (discordGatewayService.serviceEnabled) {
      log.debug('Using Discord Gateway for presence (token configured). Skipping local RPC.')
      return
    }

    const isTermux = !!process.env.TERMUX_VERSION
    const isAndroid = process.platform === 'android'
    if (isTermux || isAndroid) {
      log.debug('Discord Rich Presence is not supported on Android/Termux. Skipping connection.')
      this.isEnabled = false
      this.permanentlyDisabled = true
      return
    }

    const clientId = CONFIG.DISCORD_CLIENT_ID
    if (!clientId) {
      log.debug('DISCORD_CLIENT_ID is not configured. Discord Rich Presence is disabled.')
      this.isEnabled = false
      this.permanentlyDisabled = true
      return
    }

    try {
      this.client = new Client({ clientId })

      this.client.on('ready', () => {
        log.info('Connected to Discord client successfully')
        this.hasEverConnected = true
        this.retryCount = 0
        if (this.lastActivity) {
          this.updatePresence(this.lastActivity)
        } else {
          this.setIdleStatus('idle')
        }
      })

      this.client.on('disconnected', () => {
        log.warn('Disconnected from Discord client, scheduling reconnect...')
        this.cleanup()
        this.scheduleReconnect()
      })

      this.client.on('ERROR', (err: unknown) => {
        const errMsg = err instanceof Error ? err.message : String(err)
        if (errMsg.includes('ENOENT') || errMsg.includes('ECONNREFUSED')) {
          this.cleanup()
          if (!this.hasEverConnected) {
            log.debug('Discord client not detected. Rich Presence disabled for this session.')
            this.isEnabled = false
            this.permanentlyDisabled = true
            return
          }
          log.debug('Discord client not running or connection refused.')
          this.scheduleReconnect()
        } else {
          log.error({ err }, 'Discord RPC client error')
          this.cleanup()
          this.scheduleReconnect()
        }
      })

      const loginPromise = this.client.login()
      const timeoutPromise = new Promise((_, reject) =>
        setTimeout(() => reject(new Error('Login timeout')), 5000)
      )

      await Promise.race([loginPromise, timeoutPromise])
      this.hasEverConnected = true
    } catch (err) {
      this.cleanup()
      if (!this.hasEverConnected) {
        log.debug(
          'Discord client not available at startup. Rich Presence disabled for the rest of this session.'
        )
        this.isEnabled = false
        this.permanentlyDisabled = true
        return
      }
      this.scheduleReconnect()
    }
  }

  private scheduleReconnect() {
    if (!this.isEnabled || this.reconnectTimeout || this.permanentlyDisabled) return

    const delay = Math.min(
      this.INITIAL_RECONNECT_DELAY * Math.pow(1.5, this.retryCount),
      this.MAX_RECONNECT_DELAY
    )

    this.retryCount++

    if (this.retryCount > this.MAX_RETRIES) {
      log.debug(
        `Discord RPC login failed ${this.retryCount} times. Retrying in ${Math.round(delay / 1000)}s...`
      )
    } else {
      log.info(`Discord RPC login failed. Retrying in ${Math.round(delay / 1000)}s...`)
    }

    this.reconnectTimeout = setTimeout(() => {
      this.reconnectTimeout = null
      this.connect()
    }, delay)
  }

  private cleanup() {
    if (this.client) {
      try {
        this.client.removeAllListeners()
        this.client.destroy()
      } catch (err) {
        // ignore
      }
      this.client = null
    }
  }

  public async disconnect() {
    if (this.reconnectTimeout) {
      clearTimeout(this.reconnectTimeout)
      this.reconnectTimeout = null
    }

    if (this.client?.user) {
      try {
        await this.client.user.clearActivity()
      } catch {
        // ignore
      }
    }

    this.cleanup()
    this.lastActivity = null
    this.currentSessionId = null
    this.heartbeats.clear()
    if (this.heartbeatTimer) {
      clearInterval(this.heartbeatTimer)
      this.heartbeatTimer = null
    }
    discordGatewayService.disconnect()
  }

  public async updatePresence(data: DiscordActivityData) {
    if (this.isLocked(data.sessionId)) return
    this.lastActivity = data
    if (data.sessionId) {
      this.currentSessionId = data.sessionId
      this.heartbeat(data.sessionId)
    }
    if (!this.isEnabled) return

    if (this.hideMature && data.isAdult) {
      if (discordGatewayService.serviceEnabled) {
        discordGatewayService.clearPresence()
      } else if (this.client?.user) {
        try {
          await this.client.user.clearActivity()
        } catch {
          // ignore
        }
      }
      return
    }

    if (discordGatewayService.serviceEnabled) {
      discordGatewayService.updatePresence(data)
      return
    }

    if (!this.client || !this.client.user) return

    const isSafeUrl = (url: string): boolean => {
      if (!url.startsWith('https://')) {
        return false
      }
      if (url.includes('localhost') || url.includes('127.0.0.1')) {
        return false
      }
      if (url.includes('s4.anilist.co') || url.includes('anilistcdn')) {
        return true
      }
      const blockedDomains = ['youtube-anime.com', 'animepahe', 'animeya.cc', 'gogocdn.net']
      return !blockedDomains.some((domain) => url.includes(domain))
    }

    let imageKey = 'logo'
    if (data.thumbnail && data.providerName !== 'AnimePahe') {
      let thumbUrl = data.thumbnail
      if (thumbUrl.includes('/api/image-proxy')) {
        const match = thumbUrl.match(/url=([^&]+)/)
        if (match) {
          thumbUrl = decodeURIComponent(match[1])
        }
      }

      if (isSafeUrl(thumbUrl)) {
        imageKey = thumbUrl
      } else if (data.thumbnails) {
        const safeThumb = data.thumbnails.find(
          (t) => t && (t.includes('s4.anilist.co') || t.includes('anilistcdn'))
        )
        if (safeThumb) imageKey = safeThumb
      }
    }

    try {
      if (!data.isPlaying) {
        await this.client.user.clearActivity()
        await this.client.user.setActivity({
          details: data.title,
          state: data.stateLine
            ? `${data.stateLine} (Paused)`
            : `Episode ${data.episode}${data.totalEpisodes ? `/${data.totalEpisodes}` : ''} (Paused)`,
          largeImageKey: imageKey,
          largeImageText: data.title,
          type: data.providerName === 'ASMR' ? 2 : 3,
          statusDisplayType: StatusDisplayType.DETAILS,
          buttons: [
            {
              label: 'Learn More',
              url: 'https://github.com/serifpersia/dango',
            },
          ],
        })
        this.hasPagePresence = false
        return
      }

      const nowSeconds = Math.round(Date.now() / 1000)

      const activity: {
        details: string
        state: string
        startTimestamp?: number
        endTimestamp?: number
        largeImageKey: string
        largeImageText: string
        type: number
        statusDisplayType?: number
        buttons: { label: string; url: string }[]
      } = {
        details: data.title,
        state: data.stateLine
          ? data.stateLine
          : `Episode ${data.episode}${data.totalEpisodes ? `/${data.totalEpisodes}` : ''}`,
        largeImageKey: imageKey,
        largeImageText: data.title,
        type: data.providerName === 'ASMR' ? 2 : 3,
        statusDisplayType: StatusDisplayType.DETAILS,
        buttons: [
          {
            label: 'Learn More',
            url: 'https://github.com/serifpersia/dango',
          },
        ],
      }

      if (data.currentTime && data.currentTime > 0) {
        activity.startTimestamp = Math.round(nowSeconds - data.currentTime)
      }

      if (data.duration && data.duration > data.currentTime) {
        activity.endTimestamp = Math.round(nowSeconds + (data.duration - data.currentTime))
      }

      await this.client.user.setActivity(activity)
      this.hasPagePresence = false
    } catch (err) {
      log.error({ err }, 'Failed to set Discord activity')
    }
  }

  public async setIdleStatus(page: string, sessionId?: string) {
    if (this.isLocked(sessionId)) return
    if (!this.isEnabled) return

    if (discordGatewayService.serviceEnabled) {
      void discordGatewayService.setIdleStatus(page)
      return
    }

    if (!this.client || !this.client.user) {
      log.debug('Discord client not connected, skipping idle status update')
      return
    }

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
      mal: { details: 'MAL Sync', state: 'Syncing with MyAnimeList' },
      map: { details: 'Map', state: 'Exploring the global user map' },
      asmr: { details: 'ASMR Info', state: 'Reading details' },
      tv: { details: 'TV Info', state: 'Reading show details' },
      manga: { details: 'Manga Info', state: 'Reading manga details' },
    }

    const label = pageLabels[page] ?? { details: 'dango', state: 'Idle' }
    const isListening = page === 'asmr' || page === 'home-asmr' || page === 'search-asmr'

    try {
      if (!this.client || !this.client.user) {
        log.debug('Discord client not connected, skipping idle status update')
        return
      }
      await this.client.user.setActivity({
        details: label.details,
        state: label.state,
        largeImageKey: 'logo',
        largeImageText: isListening ? undefined : 'dango',
        type: isListening ? 2 : 3,
        statusDisplayType: StatusDisplayType.DETAILS,
        buttons: [
          {
            label: 'Learn More',
            url: 'https://github.com/serifpersia/dango',
          },
        ],
      })
      this.hasPagePresence = page in pageLabels
    } catch (err) {
      if ((err as Error).message === 'Closed by Discord') {
        log.debug('Discord connection ended, skipping idle status update')
      } else {
        log.error({ err }, 'Failed to set Discord idle status')
      }
    }
  }

  public async clearPresence(sessionId?: string) {
    if (sessionId && this.currentSessionId && sessionId !== this.currentSessionId) {
      return
    }

    this.lastActivity = null
    this.currentSessionId = null

    if (discordGatewayService.serviceEnabled) {
      discordGatewayService.clearPresence()
      return
    }

    await this.setIdleStatus('idle')
  }
}

export const discordRPCService = new DiscordRPCService()
