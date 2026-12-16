import fs from 'fs'
import path from 'path'
import { INSTALL_CONFIG } from '../config.js'
import type { DatabaseWrapper } from '../db.js'
import { SettingsRepository } from '../repositories/settings.repository.js'
import { parseStoredRegistries, type StoredRegistries } from './registry-sources.js'

const FILE_NAME = INSTALL_CONFIG.IS_DEV ? 'providers.dev.json' : 'providers.json'

export function providersConfigPath(): string {
  return path.join(INSTALL_CONFIG.ROOT, FILE_NAME)
}

function defaults(): StoredRegistries {
  return {
    defaultEnabled: true,
    defaultUrl: '',
    matureEnabled: false,
    matureUrl: '',
    custom: [],
  }
}

async function readFile(filePath: string): Promise<StoredRegistries | null> {
  let text: string
  try {
    text = await fs.promises.readFile(filePath, 'utf8')
  } catch {
    return null
  }
  try {
    const raw: unknown = JSON.parse(text)
    if (!raw || typeof raw !== 'object') return null
  } catch {
    return null
  }
  return parseStoredRegistries(text)
}

async function writeAtomically(filePath: string, data: string): Promise<void> {
  const temporary = `${filePath}.${process.pid}.${Date.now()}.tmp`
  await fs.promises.mkdir(path.dirname(filePath), { recursive: true })
  try {
    await fs.promises.writeFile(temporary, data)
    await fs.promises.rename(temporary, filePath)
  } finally {
    await fs.promises.rm(temporary, { force: true })
  }
}

export async function writeStoredRegistries(stored: StoredRegistries): Promise<void> {
  await writeAtomically(providersConfigPath(), `${JSON.stringify(stored, null, 2)}\n`)
}

export async function loadStoredRegistries(db?: DatabaseWrapper | null): Promise<StoredRegistries> {
  const filePath = providersConfigPath()
  const fromFile = await readFile(filePath)
  if (fromFile) return fromFile
  if (db && !db.isClosedCheck()) {
    try {
      const [registriesRow, legacyRow] = await Promise.all([
        SettingsRepository.getByKey(db, 'providerRegistries'),
        SettingsRepository.getByKey(db, 'providerRegistryUrl'),
      ])
      if (registriesRow || legacyRow) {
        const migrated = parseStoredRegistries(
          registriesRow?.value as string | undefined,
          legacyRow?.value as string | undefined
        )
        await writeStoredRegistries(migrated)
        return migrated
      }
    } catch {
      // ignore and start from defaults
    }
  }
  return defaults()
}
