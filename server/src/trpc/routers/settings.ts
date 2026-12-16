import { profileScope } from '../../profile-scope.js'
import { CONFIG } from '../../config.js'
import { TRPCError } from '@trpc/server'
import { protectedProcedure, ownerProcedure, router } from '../index.js'
import { SettingsRepository } from '../../repositories/settings.repository.js'
import { performWriteTransactionAsync } from '../../db/transaction.js'
import logger from '../../logger.js'
import { translateTexts } from '../../lib/translate.js'
import { requestMalImportCancel } from '../../lib/mal-import.js'
import { defineSchema, reqObj } from '../validation.js'
import { badRequest, conflict } from '../errors.js'
import { keyInput, setSettingInput } from '../validation.js'
import { isPrivateTrackerSetting } from '../../lib/tracker/local-settings.js'
import { FROZEN_MODE_KEY, isFrozen, setFrozen } from '../../frozen.js'
import {
  DEFAULT_REGISTRY_ID,
  MATURE_REGISTRY_ID,
  fetchMatureRegistryUrl,
  resolveRegistrySources,
  type StoredRegistry,
  type StoredRegistries,
} from '../../providers/registry-sources.js'
import { loadStoredRegistries, writeStoredRegistries } from '../../providers/registry-store.js'

export const SETTING_DEFAULTS: Record<string, string> = {
  discordRPCEnabled: 'true',
  discordRPCHideMature: 'true',
  dangoGaze: 'true',
  ignoreAdultContent: 'true',
  mangaIgnoreAdultContent: 'true',
  tvIgnoreAdultContent: 'true',
  asmrIgnoreAdultContent: 'true',
  frozenMode: 'false',
}

const autoUpdateInput = () =>
  defineSchema<{ enabled: boolean }, { enabled: boolean }>((value) => {
    const obj = reqObj(value)
    if (typeof obj.enabled !== 'boolean') throw badRequest('enabled must be a boolean')
    return { enabled: obj.enabled }
  })

type TranslateInput = { texts?: unknown; source?: unknown; target?: unknown }

const translateInput = () =>
  defineSchema<TranslateInput, TranslateInput>((value) => {
    if (value === undefined || value === null) return {}
    const obj = reqObj(value)
    return { texts: obj.texts, source: obj.source, target: obj.target }
  })

export const settingsRouter = router({
  frozenStatus: protectedProcedure.query(() => ({ frozen: isFrozen() })),
  watchAlong: protectedProcedure.query(() => ({ workerUrl: CONFIG.WATCH_ALONG_WORKER_URL })),
  getByKey: protectedProcedure.input(keyInput()).query(async ({ ctx, input }) => {
    if (isPrivateTrackerSetting(input.key))
      throw new TRPCError({ code: 'FORBIDDEN', message: 'Tracker credentials are private.' })
    const row = await SettingsRepository.getByKey(ctx.db, input.key)
    const value = row ? row.value : (SETTING_DEFAULTS[input.key] ?? null)
    return { value }
  }),

  set: protectedProcedure.input(setSettingInput()).mutation(async ({ ctx, input }) => {
    const key = input.key
    if (key === FROZEN_MODE_KEY) {
      const enabled = input.value === 'true' || input.value === true
      await performWriteTransactionAsync(
        ctx.db,
        async (tx) => {
          await SettingsRepository.upsert(tx, key, String(enabled))
        },
        undefined,
        { allowWhenFrozen: true }
      )
      setFrozen(enabled)
      return { success: true }
    }
    if (isFrozen()) return { success: true, frozen: true }
    if (key.startsWith('discord') && profileScope.getStore()?.owner === false)
      throw new TRPCError({ code: 'FORBIDDEN', message: 'Owner access required' })
    if (isPrivateTrackerSetting(key))
      throw new TRPCError({
        code: 'FORBIDDEN',
        message: 'Use the tracker account settings to manage credentials.',
      })
    const value = String(input.value ?? '')
    const shouldDelete = value === '' && key === 'tracker_anilist_client_id'
    await performWriteTransactionAsync(ctx.db, async (tx) => {
      if (shouldDelete) await SettingsRepository.deleteByKey(tx, key)
      else await SettingsRepository.upsert(tx, key, value)
    })
    if (key === 'discordRPCEnabled') {
      ctx.discordRPC.setEnabled(input.value === 'true' || input.value === true)
    }
    if (key === 'discordRPCHideMature') {
      ctx.discordRPC.setHideMature(input.value === 'true' || input.value === true)
    }
    return { success: true }
  }),

  offlineDbInfo: protectedProcedure.query(async ({ ctx }) => {
    return await ctx.offlineDb.getOfflineDbInfo(ctx.db)
  }),

  setOfflineDbAutoUpdate: ownerProcedure
    .input(autoUpdateInput())
    .mutation(async ({ ctx, input }) => {
      await SettingsRepository.upsert(ctx.db, 'offlineDbAutoUpdateEnabled', String(input.enabled))
      return { success: true, enabled: input.enabled }
    }),

  triggerOfflineDbUpdate: ownerProcedure.mutation(async ({ ctx }) => {
    const info = await ctx.offlineDb.getOfflineDbInfo(ctx.db)
    if (info.isRefreshing) {
      throw conflict('Offline database refresh already in progress')
    }
    ctx.offlineDb.refreshDatabase(ctx.db).catch((err) => {
      logger.warn({ err: err?.message }, 'Manual offline database update failed')
    })
    return { message: 'Offline database refresh started' }
  }),

  translate: protectedProcedure.input(translateInput()).mutation(async ({ input }) => {
    const texts = input.texts
    const source = input.source ?? 'ja'
    const target = input.target ?? 'en'
    if (!Array.isArray(texts) || texts.length === 0) {
      return { translations: {} }
    }
    return {
      translations: await translateTexts(texts, String(source), String(target)),
    }
  }),

  malImportCancel: protectedProcedure.mutation(() => {
    return requestMalImportCancel()
  }),

  providerRegistries: protectedProcedure.query(async ({ ctx }) => {
    const stored = await loadStoredRegistries(ctx.db)
    const fallbackUrl = resolveRegistrySources({ ...stored, defaultUrl: '' }).sources[0]?.url ?? ''
    return {
      registries: resolveRegistrySources(stored).sources,
      defaultUrl: stored.defaultUrl,
      defaultFallbackUrl: fallbackUrl,
    }
  }),

  resolveMatureRegistry: ownerProcedure.mutation(async () => {
    return { url: await fetchMatureRegistryUrl() }
  }),

  setProviderRegistries: ownerProcedure
    .input(
      defineSchema<{ registries?: unknown }, { registries: unknown }>((value) => ({
        registries: reqObj(value).registries,
      }))
    )
    .mutation(async ({ ctx, input }) => {
      if (!Array.isArray(input.registries)) throw badRequest('registries must be an array')
      const prev = await loadStoredRegistries(ctx.db)
      let defaultEnabled = prev.defaultEnabled
      let defaultUrl = prev.defaultUrl
      let matureEnabled = prev.matureEnabled
      let matureUrl = prev.matureUrl
      const custom: StoredRegistry[] = []
      const seenIds = new Set<string>()
      for (const raw of input.registries) {
        if (!raw || typeof raw !== 'object') throw badRequest('invalid registry entry')
        const entry = raw as Record<string, unknown>
        const id = String(entry.id ?? '').trim()
        const name = String(entry.name ?? '').trim()
        const url = String(entry.url ?? '').trim()
        const enabled = entry.enabled !== false
        if (id.startsWith('env:')) continue
        if (!id) throw badRequest('every registry needs an id')
        if (seenIds.has(id)) throw badRequest(`duplicate registry id "${id}"`)
        seenIds.add(id)
        if (id === DEFAULT_REGISTRY_ID) {
          defaultEnabled = enabled
          defaultUrl = url
          continue
        }
        if (id === MATURE_REGISTRY_ID) {
          matureEnabled = enabled
          matureUrl = url
          continue
        }
        if (!url) throw badRequest(`registry "${name || id}" needs a URL or local path`)
        custom.push({ id, name: name || id, url, enabled })
      }
      const stored: StoredRegistries = {
        defaultEnabled,
        defaultUrl,
        matureEnabled,
        matureUrl,
        custom,
      }
      const { sources } = resolveRegistrySources(stored)
      const matureSource = sources.find((source) => source.id === MATURE_REGISTRY_ID)
      if (matureSource?.enabled && !matureSource.url) {
        throw badRequest('registry "Mature" needs a URL or local path')
      }
      const seenUrls = new Set<string>()
      for (const source of sources) {
        if (!source.url) continue
        const key = source.url.toLowerCase()
        if (seenUrls.has(key)) throw badRequest(`duplicate registry URL "${source.url}"`)
        seenUrls.add(key)
      }
      if (!sources.some((source) => source.enabled && source.url)) {
        throw badRequest('at least one registry must stay enabled')
      }
      await writeStoredRegistries(stored)
      return { success: true }
    }),
})
