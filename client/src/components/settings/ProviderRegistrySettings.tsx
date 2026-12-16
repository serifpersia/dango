import React, { useEffect, useState } from 'react'
import { useQueryClient } from '@tanstack/react-query'
import { Button } from '../common/Button'
import ToggleSwitch from '../common/ToggleSwitch'
import { trpcClient } from '../../lib/trpc'
import { fetchApi } from '../../lib/fetchApi'
import { cx } from '../../lib/utils'
import { qk } from '../../lib/queryKeys'
import sharedStyles from './Settings.module.css'
import styles from './ProviderRegistrySettings.module.css'

interface RegistryRow {
  id: string
  name: string
  url: string
  enabled: boolean
  builtin: boolean
  locked: boolean
  fromEnv: boolean
}

const MATURE_REGISTRY_ID = 'mature'

const ProviderRegistrySettings: React.FC = () => {
  const [rows, setRows] = useState<RegistryRow[]>([])
  const [defaultFallbackUrl, setDefaultFallbackUrl] = useState('')
  const [isLoading, setIsLoading] = useState(true)
  const [isSubmitting, setIsSubmitting] = useState(false)
  const [isResolving, setIsResolving] = useState(false)
  const [status, setStatus] = useState('')
  const queryClient = useQueryClient()

  useEffect(() => {
    trpcClient.settings.providerRegistries
      .query()
      .then((data) => {
        const registries = data.registries as RegistryRow[]
        setDefaultFallbackUrl(data.defaultFallbackUrl ?? '')
        setRows(
          registries.map((row) =>
            row.id === 'default' ? { ...row, url: data.defaultUrl ?? '' } : row
          )
        )
      })
      .catch(() => setStatus('Failed to load provider registries'))
      .finally(() => setIsLoading(false))
  }, [])

  const updateRow = (id: string, patch: Partial<RegistryRow>) =>
    setRows((current) => current.map((row) => (row.id === id ? { ...row, ...patch } : row)))

  const removeRow = (id: string) => setRows((current) => current.filter((row) => row.id !== id))

  const addRow = () =>
    setRows((current) => [
      ...current,
      {
        id: `custom-${Date.now().toString(36)}`,
        name: '',
        url: '',
        enabled: true,
        builtin: false,
        locked: false,
        fromEnv: false,
      },
    ])

  const toggleRow = async (row: RegistryRow, enabled: boolean) => {
    if (row.id !== MATURE_REGISTRY_ID || !enabled || row.url.trim()) {
      updateRow(row.id, { enabled })
      return
    }
    updateRow(row.id, { enabled: true })
    setIsResolving(true)
    setStatus('Resolving mature registry URL...')
    try {
      const { url } = await trpcClient.settings.resolveMatureRegistry.mutate()
      updateRow(row.id, { url })
      setStatus('')
    } catch (err) {
      updateRow(row.id, { enabled: false })
      setStatus((err as Error).message || 'Failed to resolve mature registry URL')
    } finally {
      setIsResolving(false)
    }
  }

  const save = async () => {
    const editable = rows.filter((row) => !row.locked)
    if (!rows.some((row) => row.enabled)) {
      setStatus('At least one registry must stay enabled.')
      return
    }
    const invalid = editable.find((row) => !row.builtin && (!row.name.trim() || !row.url.trim()))
    if (invalid) {
      setStatus('Every custom registry needs a name and a URL or local path.')
      return
    }
    const missingMature = editable.find(
      (row) => row.id === MATURE_REGISTRY_ID && row.enabled && !row.url.trim()
    )
    if (missingMature) {
      setStatus('Mature registry needs a URL; wait for auto-resolution or enter one.')
      return
    }
    setIsSubmitting(true)
    setStatus('')
    try {
      await trpcClient.settings.setProviderRegistries.mutate({
        registries: editable.map((row) => ({
          id: row.id,
          name: row.builtin ? row.name : row.name.trim(),
          url: row.url.trim(),
          enabled: row.enabled,
        })),
      })
      await fetchApi('/api/providers/refresh', { method: 'POST' }).catch(() => {})
      await queryClient.invalidateQueries({ queryKey: [qk.providers] })
      setStatus('Saved and refreshed.')
    } catch (err) {
      setStatus((err as Error).message)
    } finally {
      setIsSubmitting(false)
    }
  }

  if (isLoading) {
    return (
      <div className={sharedStyles.sectionCard}>
        <p>Loading...</p>
      </div>
    )
  }

  return (
    <div className={sharedStyles.sectionCard}>
      <h3>Provider Registries</h3>
      <p>
        Load providers from several registries at once. Higher entries win when provider IDs
        collide. Registries added here are saved to <code>providers.json</code> in dango&apos;s data
        folder; set <code>PROVIDER_REGISTRY_&lt;NAME&gt;</code> in <code>.env</code> to manage one
        as a read-only env entry instead.
      </p>
      <div className={styles.list}>
        {rows.map((row) => {
          const nameReadOnly = row.locked || row.builtin
          const urlReadOnly = row.locked
          return (
            <div key={row.id} className={cx(styles.row, !row.enabled && styles.rowOff)}>
              <ToggleSwitch
                id={`registry-toggle-${row.id}`}
                isChecked={row.enabled}
                onChange={(e) => void toggleRow(row, e.currentTarget.checked)}
                disabled={row.locked || isResolving}
              />
              <div className={styles.main}>
                <div className={styles.titleLine}>
                  {nameReadOnly ? (
                    <span className={styles.name}>{row.name}</span>
                  ) : (
                    <input
                      className={styles.nameInput}
                      value={row.name}
                      onChange={(e) => updateRow(row.id, { name: e.currentTarget.value })}
                      placeholder="Name"
                      aria-label="Registry name"
                    />
                  )}
                  {row.builtin && <span className={styles.badge}>shipped</span>}
                  {row.fromEnv && <span className={cx(styles.badge, styles.badgeEnv)}>env</span>}
                  {row.locked && <span className={styles.badge}>read-only</span>}
                </div>
                <input
                  className={styles.urlInput}
                  value={row.url}
                  readOnly={urlReadOnly}
                  onChange={(e) => updateRow(row.id, { url: e.currentTarget.value })}
                  placeholder={
                    row.id === MATURE_REGISTRY_ID
                      ? isResolving
                        ? 'Resolving...'
                        : 'Resolved automatically when enabled'
                      : row.builtin
                        ? defaultFallbackUrl || 'Shipped default'
                        : 'https://.../registry.json or C:\\path'
                  }
                  aria-label="Registry URL or local path"
                />
              </div>
              {!row.builtin && !row.locked && (
                <Button
                  variant="ghost"
                  size="sm"
                  onClick={() => removeRow(row.id)}
                  disabled={isSubmitting}
                >
                  Remove
                </Button>
              )}
            </div>
          )
        })}
      </div>
      <div className={styles.footer}>
        <Button variant="secondary" onClick={addRow} disabled={isSubmitting}>
          + Add Registry
        </Button>
        <Button
          variant="primary"
          onClick={save}
          loading={isSubmitting}
          disabled={isSubmitting || isResolving}
        >
          Save & Refresh
        </Button>
      </div>
      {status && <p className={styles.status}>{status}</p>}
    </div>
  )
}

export default ProviderRegistrySettings
