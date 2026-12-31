import { protectedProcedure, router } from '../index.js'
import { fetchWithRetry, parseJsonBody } from '../../utils/http.utils.js'
import { cached } from '../cache.js'
import { authRequiredError } from '../errors.js'
import { ShowsMetaRepository } from '../../repositories/shows-meta.repository.js'
import { WatchlistRepository } from '../../repositories/watchlist.repository.js'
import { LegacyIdMappingRepository } from '../../repositories/legacy-id-mapping.repository.js'
import { TempShowIdsRepository } from '../../repositories/temp-show-ids.repository.js'
import { getMigratedId } from '../../lib/migration.js'
import { isTempShowId } from '../../lib/temp-ids.js'
import { pickBestMatch } from '../../providers/title-matching.js'
import { malAnimeDetail } from '../../lib/mal/index.js'
import { offlineDb } from '../../lib/offline-db/index.js'
import type { Show, VideoSource } from '../../providers/provider.interface.js'
import logger from '../../logger.js'
import {
  getShowMetaById,
  getAnilistEpisodes,
  getEpisodeMeta,
  parseMalId,
  getShowMetaByMalId,
} from '../../lib/anilist/index.js'
import {
  dataSkipTimesInput,
  dataEpisodesInput,
  dataEpisodeMetaInput,
  dataShowMetaInput,
  dataVideoInput,
} from '../schemas/data.js'
import {
  getProvider,
  isMatureStreamingProvider,
  resolveMatureStreamingId,
} from '../../lib/resolve-show.js'

const episodesValidate = (d: unknown) => {
  if (!d || typeof d !== 'object') return false
  const episodes = (d as { episodes?: unknown }).episodes
  return Array.isArray(episodes) && episodes.length > 0
}

interface ResolvedShowId {
  id: string
  malId: number | null
  usedOffline: boolean
}

async function resolveAnilistShowId(showId: string): Promise<ResolvedShowId> {
  const malId = parseMalId(showId)
  if (!malId) return { id: showId, malId: null, usedOffline: false }
  const mapped = offlineDb.getByMalId(malId)?.anilistId
  if (mapped) return { id: String(mapped), malId, usedOffline: true }
  try {
    const malMeta = await getShowMetaByMalId(malId)
    if (malMeta?.anilistId && malMeta.anilistId > 0) {
      return { id: String(malMeta.anilistId), malId, usedOffline: false }
    }
  } catch {
    // ignore
  }
  return { id: showId, malId, usedOffline: false }
}

export const dataPlayerRouter = router({
  skipTimes: protectedProcedure.input(dataSkipTimesInput()).query(async ({ input }) => {
    const showId = input.showId || ''
    const episodeNumber = input.episodeNumber || ''
    try {
      if (/^\d+$/.test(showId)) {
        const skipRes = await fetchWithRetry(
          `https://api.aniskip.com/v1/skip-times/${showId}/${episodeNumber}?types=op&types=ed`,
          {},
          { timeoutMs: 10000 }
        )
        if (skipRes.ok) {
          return await parseJsonBody(skipRes)
        }
      }
      return { found: false, results: [] }
    } catch (e) {
      logger.warn({ err: e, showId, episodeNumber }, 'Skip-times fetch failed')
      return { found: false, results: [] }
    }
  }),

  episodes: protectedProcedure.input(dataEpisodesInput()).query(async ({ ctx, input }) => {
    const showIdParam = input.showId
    return cached(
      ctx,
      `episodes-${showIdParam || ''}-${input.mode || ''}-${(input.provider || '').toLowerCase()}`,
      3600,
      async () => {
        const showIdRaw = showIdParam
        if (!showIdRaw) return { episodes: [] }
        const db = ctx.db
        const providers = ctx.getProviders()
        const resolvedShow = await resolveAnilistShowId(await getMigratedId(db, showIdRaw))
        let showId = resolvedShow.id
        const loadNumericEpisodes = async (id: string): Promise<string[]> => {
          const localMeta = (await ShowsMetaRepository.getById(db, id)) as {
            status?: string | null
            episodeCount?: number | null
          } | null
          const localCount = Number(localMeta?.episodeCount)
          if (
            localMeta?.status === 'FINISHED' &&
            Number.isFinite(localCount) &&
            localCount > 0 &&
            localCount <= 2000
          ) {
            return Array.from({ length: localCount }, (_, i) => (i + 1).toString())
          }
          let episodes: string[] = []
          try {
            episodes = await getAnilistEpisodes(id)
          } catch (e) {
            logger.error({ err: e, showId: id }, 'Episodes fetch failed')
          }
          if (episodes.length === 0) {
            const absId = Math.abs(parseInt(id, 10))
            if (!Number.isFinite(absId)) return episodes
            try {
              const d = await malAnimeDetail(ctx.malCacheStore(), absId)
              const total = d.detail?.episodes
              if (total && total > 0 && total <= 500) {
                episodes = Array.from({ length: total }, (_, i) => (i + 1).toString())
              }
            } catch {
              // ignore
            }
          }
          return episodes
        }
        if (isTempShowId(showId)) {
          try {
            const row = await TempShowIdsRepository.getById(db, showId)
            if (!row || !isMatureStreamingProvider(ctx, row.provider)) return { episodes: [] }
            const wanted = String(input.provider || '').toLowerCase()
            const own = providers[row.provider]
            if (own && (!wanted || wanted === row.provider)) {
              const data = await own.getEpisodes(row.nativeId, input.mode)
              if (data?.episodes?.length) return data
              return { episodes: [] }
            }
            const hit = await resolveMatureStreamingId(ctx, row.title, wanted)
            if (hit) {
              const data = await hit.provider.getEpisodes(hit.nativeId, input.mode)
              if (data?.episodes?.length) return data
            }
          } catch (e) {
            if ((e as Error).message === 'AUTH_REQUIRED') {
              throw authRequiredError(String(input.provider || 'animepahe'))
            }
            logger.warn({ err: e, showId }, 'Temp show episodes fetch failed')
          }
          return { episodes: [] }
        }
        if (/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(showId)) {
          try {
            if (providers['animepahe']) {
              const data = await providers['animepahe'].getEpisodes(showId, input.mode)
              return data || { episodes: [] }
            }
          } catch (e) {
            if ((e as Error).message === 'AUTH_REQUIRED') throw authRequiredError('animepahe')
            logger.warn({ err: e, showId }, 'Animepahe episodes fetch failed')
            return { episodes: [] }
          }
        }
        const isNumeric = /^(mal-\d+|-?\d+)$/i.test(showId)
        if (isNumeric) {
          let episodes = await loadNumericEpisodes(showId)
          if (episodes.length === 0 && resolvedShow.usedOffline && resolvedShow.malId) {
            try {
              const malMeta = await getShowMetaByMalId(resolvedShow.malId)
              if (malMeta?.anilistId && malMeta.anilistId > 0) {
                const authoritativeId = String(malMeta.anilistId)
                if (authoritativeId !== showId) {
                  showId = authoritativeId
                  episodes = await loadNumericEpisodes(showId)
                }
              }
            } catch {
              // ignore
            }
          }
          if (episodes.length === 0) {
            const providerName = input.provider?.toLowerCase()
            const provider = providerName ? providers[providerName] : undefined
            if (provider?.isDirectId?.(showId)) {
              try {
                const data = await provider.getEpisodes(showId, input.mode)
                if (data?.episodes?.length) return data
              } catch (e) {
                if ((e as Error).message === 'AUTH_REQUIRED') {
                  throw authRequiredError(providerName || 'animepahe')
                }
                logger.warn({ err: e, showId, provider: providerName }, 'Episodes fetch failed')
              }
            }
          }
          return { episodes }
        }
        const providerName = input.provider?.toLowerCase()
        const provider = providerName ? providers[providerName] : undefined
        if (provider) {
          try {
            const data = await provider.getEpisodes(showId, input.mode)
            if (data?.episodes?.length) return data
          } catch (e) {
            if ((e as Error).message === 'AUTH_REQUIRED') {
              throw authRequiredError(providerName || 'animepahe')
            }
            logger.warn({ err: e, showId, provider: providerName }, 'Episodes fetch failed')
          }
        }
        return { episodes: [] }
      },
      episodesValidate
    )
  }),

  episodeMeta: protectedProcedure.input(dataEpisodeMetaInput()).query(async ({ input }) => {
    const showId = input.showId
    try {
      return await getEpisodeMeta(showId, input.start, input.end)
    } catch (e) {
      logger.warn({ err: e, showId }, 'Episode metadata fetch failed')
      return {}
    }
  }),

  showMeta: protectedProcedure.input(dataShowMetaInput()).query(async ({ ctx, input }) => {
    const showIdRaw = input.id
    return cached(
      ctx,
      `meta-${showIdRaw}`,
      3600,
      async () => {
        const db = ctx.db
        const id = await getMigratedId(db, showIdRaw)
        if (isTempShowId(id)) {
          const row = await TempShowIdsRepository.getById(db, id)
          if (!row || !isMatureStreamingProvider(ctx, row.provider)) return {}
          return {
            _id: row.id,
            id: row.id,
            name: row.title,
            englishName: row.title,
            thumbnail: row.thumbnail || '',
            type: 'TV',
            isAdult: true,
            status: 'UNKNOWN',
            provider: row.provider,
            nativeId: row.nativeId,
          }
        }
        const isNumeric = /^(mal-\d+|-?\d+)$/i.test(id)
        if (isNumeric) {
          let meta: Show | null = null
          try {
            meta = await getShowMetaById(id)
          } catch (e) {
            logger.warn({ err: e, id }, 'AniList show-meta fetch failed, trying local cache')
          }
          const localMeta = (await ShowsMetaRepository.getById(db, id)) as Record<
            string,
            unknown
          > | null
          if (!meta) {
            if (!localMeta) return {}
            if (typeof localMeta.genres === 'string') {
              try {
                const parsed = JSON.parse(localMeta.genres as string)
                localMeta.genres = Array.isArray(parsed)
                  ? parsed.map((g) => ({ name: typeof g === 'string' ? g : String(g?.name ?? '') }))
                  : []
              } catch {
                localMeta.genres = []
              }
            }
            return localMeta
          }
          if (!meta.status && localMeta?.status) meta.status = String(localMeta.status)
          if (!meta.episodeCount && localMeta?.episodeCount) {
            meta.episodeCount = Number(localMeta.episodeCount)
          }
          const poster = meta.thumbnail?.trim() ? meta.thumbnail : undefined
          try {
            await ShowsMetaRepository.upsert(db, {
              id,
              name: meta.name,
              thumbnail: poster,
              nativeName: meta.nativeName,
              englishName: meta.englishName,
              popularityScore:
                meta.score ?? (meta.averageScore != null ? meta.averageScore / 10 : undefined),
              genres: meta.genres
                ? JSON.stringify(
                    meta.genres.map((g) => (typeof g === 'string' ? g : g?.name)).filter(Boolean)
                  )
                : undefined,
              status: meta.status,
              episodeCount: meta.episodeCount != null ? Number(meta.episodeCount) : undefined,
              type: meta.type,
              anilistId: meta.anilistId,
            })
          } catch {
            // ignore
          }
          try {
            await WatchlistRepository.updateMetadata(db, id, {
              name: meta.name,
              thumbnail: poster,
              nativeName: meta.nativeName,
              englishName: meta.englishName,
              type: meta.type,
            })
          } catch {
            // ignore
          }
          if (/^(mal-\d+|-\d+)$/i.test(id) && meta.anilistId && meta.anilistId > 0) {
            try {
              LegacyIdMappingRepository.set(db, id, String(meta.anilistId))
            } catch {
              // ignore
            }
          }
          return meta || {}
        }
        return {}
      },
      (d) => !!d && Object.keys(d).length > 0
    )
  }),

  video: protectedProcedure.input(dataVideoInput()).query(async ({ ctx, input }) => {
    const db = ctx.db
    const providers = ctx.getProviders()
    try {
      const loadVideo = async (initialShowId: string): Promise<VideoSource[]> => {
        let showId = initialShowId
        if (isTempShowId(showId)) {
          try {
            const row = await TempShowIdsRepository.getById(db, showId)
            if (!row || !isMatureStreamingProvider(ctx, row.provider)) return []
            const wanted = String(input.provider || '').toLowerCase()
            const own = providers[row.provider]
            if (own && (!wanted || wanted === row.provider)) {
              const urls = await own.getStreamUrls(
                row.nativeId,
                input.episodeNumber as string,
                input.mode
              )
              return urls || []
            }
            const hit = await resolveMatureStreamingId(ctx, row.title, wanted)
            if (hit) {
              const urls = await hit.provider.getStreamUrls(
                hit.nativeId,
                input.episodeNumber as string,
                input.mode
              )
              return urls || []
            }
          } catch (e) {
            logger.error({ err: e, showId }, 'Temp show video fetch failed')
          }
          return []
        }
        const providerName = input.provider as string
        const providerKey = providerName?.toLowerCase()
        const stillMal = parseMalId(showId) !== null
        const isNativeId = !!(providerKey && providers[providerKey]?.isDirectId?.(showId))
        const needsResolution = !isNativeId && (/^\d+$/.test(showId) || stillMal)
        if (providerKey && needsResolution) {
          const meta = (await ShowsMetaRepository.getById(db, showId)) as {
            name?: string
            englishName?: string
            nativeName?: string
          } | null
          let targetTitle = meta?.englishName || meta?.name
          let romaji = meta?.name
          let nativeName = meta?.nativeName
          let synonyms: string[] | undefined
          let anilistLoaded = false

          const fetchAnilistMeta = async () => {
            if (anilistLoaded) return
            anilistLoaded = true
            try {
              const anilistShow = await getShowMetaById(showId)
              if (!anilistShow) return
              targetTitle = targetTitle || anilistShow.englishName || anilistShow.name
              romaji = romaji || anilistShow.names?.romaji
              nativeName = nativeName || anilistShow.names?.native
              synonyms = anilistShow.names?.synonyms
              if (!targetTitle) return
              await ShowsMetaRepository.upsert(db, {
                id: showId,
                name: anilistShow.name,
                thumbnail: anilistShow.thumbnail,
                nativeName: anilistShow.nativeName,
                englishName: anilistShow.englishName,
                genres: anilistShow.genres
                  ? JSON.stringify(anilistShow.genres.map((genre) => genre.name))
                  : undefined,
                status: anilistShow.status,
                episodeCount:
                  anilistShow.episodeCount != null ? Number(anilistShow.episodeCount) : undefined,
                type: anilistShow.type,
                anilistId: anilistShow.anilistId,
              })
            } catch (err) {
              logger.warn(
                { err, provider: providerKey, showId },
                '[Video] AniList metadata lookup failed while resolving numeric showId'
              )
            }
          }

          const buildTargets = () => {
            const titles = [targetTitle, romaji, nativeName, ...(synonyms ?? []).slice(0, 2)]
              .filter((t): t is string => !!t && t.trim().length > 0)
              .map((t) => t.trim())
            return titles.filter(
              (t, i, a) => a.findIndex((x) => x.toLowerCase() === t.toLowerCase()) === i
            )
          }

          const resolveProviderId = async (targets: string[]): Promise<string | null> => {
            for (const variant of targets) {
              try {
                const resolved =
                  (await providers[providerKey]?.resolveShowId?.(variant, romaji, input.mode)) ??
                  null
                if (resolved) return resolved
              } catch (err) {
                if ((err as Error).message === 'AUTH_REQUIRED') throw err
              }
            }
            logger.warn(
              { provider: providerKey, showId, title: targetTitle, romaji },
              '[Video] resolveShowId failed, attempting fallback provider search'
            )
            try {
              const fallbackResults = await providers[providerKey]?.search?.({
                query: targetTitle ?? '',
              })
              const fallbackMatch = pickBestMatch(
                (fallbackResults || []).map((r) => ({
                  title: r.name || r.englishName || '',
                  id: r.id || r._id || '',
                })),
                targets
              )
              return fallbackMatch?.item.id ?? null
            } catch (fallbackErr) {
              if ((fallbackErr as Error).message === 'AUTH_REQUIRED') throw fallbackErr
              logger.error(
                { err: fallbackErr, provider: providerKey, showId, title: targetTitle },
                '[Video] fallback provider search failed'
              )
              return null
            }
          }

          if (!targetTitle) await fetchAnilistMeta()
          if (!targetTitle) {
            logger.warn(
              { provider: providerKey, showId },
              '[Video] numeric showId passed to provider but local meta missing title'
            )
            return []
          }

          let targets = buildTargets()
          let resolved = await resolveProviderId(targets)
          if (!resolved && !anilistLoaded) {
            await fetchAnilistMeta()
            const expanded = buildTargets()
            if (expanded.length > targets.length) {
              targets = expanded
              resolved = await resolveProviderId(targets)
            }
          }
          if (resolved) {
            showId = resolved
          } else {
            logger.warn(
              { provider: providerKey, showId, title: targetTitle },
              '[Video] fallback provider search returned no results'
            )
            return []
          }
        }
        const provider = getProvider(ctx, input.provider)
        if (!provider) return []
        const urls = await provider.getStreamUrls(showId, input.episodeNumber as string, input.mode)
        return urls || []
      }
      const resolvedShow = await resolveAnilistShowId(input.showId as string)
      let urls = await loadVideo(resolvedShow.id)
      if (urls.length === 0 && resolvedShow.usedOffline && resolvedShow.malId) {
        try {
          const malMeta = await getShowMetaByMalId(resolvedShow.malId)
          if (malMeta?.anilistId && malMeta.anilistId > 0) {
            const authoritativeId = String(malMeta.anilistId)
            if (authoritativeId !== resolvedShow.id) {
              urls = await loadVideo(authoritativeId)
            }
          }
        } catch {
          // ignore
        }
      }
      return urls
    } catch (e) {
      if ((e as Error).message === 'AUTH_REQUIRED') {
        throw authRequiredError(
          (e as Error & { provider?: string }).provider || input.provider || 'animepahe'
        )
      }
      logger.error({ err: e, provider: input.provider }, 'Provider video fetch failed')
      return []
    }
  }),
})
