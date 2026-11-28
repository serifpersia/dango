const fs = require('fs')
const path = require('path')

const defaults = {
  GITHUB_CLIENT_ID: process.env.G_CLIENT_ID || '',
  GOOGLE_AUTH_WORKER_URL: process.env.GOOGLE_AUTH_WORKER_URL || '',
  DISCORD_CLIENT_ID: process.env.DISCORD_CLIENT_ID || '',
  ANILIST_CLIENT_ID: process.env.ANILIST_CLIENT_ID || '',
  MAL_AUTH_WORKER_URL: process.env.MAL_AUTH_WORKER_URL || '',
  WATCH_ALONG_WORKER_URL: process.env.WATCH_ALONG_WORKER_URL || '',
  PROVIDER_REPO_URL:
    process.env.PROVIDER_REPO_URL ||
    'https://raw.githubusercontent.com/serifpersia/dango-providers/main/registry.json',
}

const out = `export const SHIPPED_DEFAULTS = ${JSON.stringify(defaults, null, 2)} as const
`

fs.writeFileSync(path.join(__dirname, '..', 'src', 'shipped-defaults.ts'), out)
console.log('Wrote server/src/shipped-defaults.ts')
