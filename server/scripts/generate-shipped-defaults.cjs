const fs = require('fs')
const path = require('path')

const DEFAULT_PROVIDER_REPO_URL =
  'https://raw.githubusercontent.com/serifpersia/dango-providers/main/registry.json'

const strict = process.argv.includes('--strict')
const localPath = path.join(__dirname, '..', 'shipped-defaults.local.json')
let local = {}
if (fs.existsSync(localPath)) {
  local = JSON.parse(fs.readFileSync(localPath, 'utf8').replace(/^\uFEFF/, ''))
}

const defaults = {
  GITHUB_CLIENT_ID: process.env.G_CLIENT_ID || local.GITHUB_CLIENT_ID || '',
  GOOGLE_AUTH_WORKER_URL: process.env.GOOGLE_AUTH_WORKER_URL || local.GOOGLE_AUTH_WORKER_URL || '',
  DISCORD_CLIENT_ID: process.env.DISCORD_CLIENT_ID || local.DISCORD_CLIENT_ID || '',
  ANILIST_CLIENT_ID: process.env.ANILIST_CLIENT_ID || local.ANILIST_CLIENT_ID || '',
  MAL_AUTH_WORKER_URL: process.env.MAL_AUTH_WORKER_URL || local.MAL_AUTH_WORKER_URL || '',
  WATCH_ALONG_WORKER_URL: process.env.WATCH_ALONG_WORKER_URL || local.WATCH_ALONG_WORKER_URL || '',
  PROVIDER_REPO_URL:
    process.env.PROVIDER_REPO_URL || local.PROVIDER_REPO_URL || DEFAULT_PROVIDER_REPO_URL,
}

if (strict) {
  const missing = Object.entries(defaults)
    .filter(([, v]) => !v)
    .map(([k]) => k)
  if (missing.length) {
    throw new Error(
      `Missing shipped defaults: ${missing.join(', ')}. Set env vars or create ${localPath}`
    )
  }
}

const out = `export const SHIPPED_DEFAULTS = ${JSON.stringify(defaults, null, 2)} as const\n`
fs.writeFileSync(path.join(__dirname, '..', 'src', 'shipped-defaults.ts'), out)
console.log('Wrote server/src/shipped-defaults.ts')
