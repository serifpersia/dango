#!/usr/bin/env node
const { spawn, execSync } = require('child_process')
const readline = require('readline')
const http = require('http')
const os = require('os')
const path = require('path')
const crypto = require('crypto')
const { parseArgs } = require('util')

async function fetchJson(url, timeoutMs) {
  const controller = new AbortController()
  const timer = setTimeout(() => controller.abort(), timeoutMs)
  try {
    const res = await fetch(url, {
      signal: controller.signal,
      headers: { 'User-Agent': 'dango-cli' },
    })
    if (!res.ok) throw new Error(`HTTP ${res.status}`)
    return await res.json()
  } finally {
    clearTimeout(timer)
  }
}

function detectGlobalInstall() {
  const normalized = __dirname.split(path.sep).join('/')
  if (normalized.includes('node_modules/@serifpersia/dango')) return true
  try {
    const npmGlobalPrefix = execSync(`${npmCmd} config get prefix`, {
      encoding: 'utf8',
      timeout: 10000,
    }).trim()
    return path.resolve(__dirname).includes(path.resolve(npmGlobalPrefix))
  } catch {
    return false
  }
}

const shutdownToken = crypto.randomBytes(32).toString('hex')
let options, mode
try {
  const { values, positionals } = parseArgs({
    allowPositionals: true,
    options: {
      port: { type: 'string' },
      'dev-port': { type: 'string' },
      'no-update': { type: 'boolean' },
      version: { type: 'boolean', short: 'v' },
      help: { type: 'boolean', short: 'h' },
    },
  })
  options = values
  mode = positionals[0] || 'prod'
  if (positionals.length > 1 || !['dev', 'prod'].includes(mode)) {
    throw new Error('Expected at most one mode: dev or prod')
  }
  for (const [flag, variable] of [
    ['port', 'PORT'],
    ['dev-port', 'DEV_PORT'],
  ]) {
    const value = options[flag]
    if (value === undefined) continue
    if (!/^\d+$/.test(value) || Number(value) < 1 || Number(value) > 65535) {
      throw new Error(`--${flag} must be an integer between 1 and 65535`)
    }
    process.env[variable] = String(Number(value))
  }
} catch (err) {
  console.error(`dango: ${err.message}`)
  process.exit(1)
}
const isWin = os.platform() === 'win32'
const npmCmd = isWin ? 'npm.cmd' : 'npm'

const colors = {
  reset: '\x1b[0m',
  server: '\x1b[36m',
  client: '\x1b[32m',
  system: '\x1b[33m',
}

if (options.version) {
  const pkg = require('./package.json')
  console.log(`dango version ${pkg.version}`)
  process.exit(0)
}

if (options.help) {
  console.log(
    'Usage: dango [dev|prod] [--port PORT] [--dev-port PORT] [--no-update] [--version] [--help]'
  )
  console.log('  dev          Run with hot-reload (server + client)')
  console.log('  prod         Run pre-built version (default)')
  console.log('  --port PORT      Backend port (overrides PORT; default: 3000)')
  console.log('  --dev-port PORT  Development frontend port (overrides DEV_PORT; default: 5173)')
  console.log('  --no-update  Skip update checks')
  console.log('  --version, -v  Print version and exit')
  console.log('  --help, -h     Show this help and exit')
  process.exit(0)
}

function satisfiesEngines(current, engines) {
  const range = String((engines && engines.node) || '').trim()
  const match = range.match(/^>=\s*(\d+)(?:\.(\d+))?(?:\.(\d+))?/)
  if (!match) return true
  const wanted = [match[1], match[2], match[3]].map((n) => parseInt(n || '0', 10))
  const currentParts = parseVersionParts(current)
  for (let i = 0; i < 3; i++) {
    const have = currentParts[i] || 0
    if (have !== wanted[i]) return have > wanted[i]
  }
  return true
}

if (!satisfiesEngines(process.versions.node, require('./package.json').engines)) {
  const wanted = require('./package.json').engines.node
  console.error(
    `${colors.system}[System]${colors.reset} Node.js ${wanted} or newer is required (found v${process.versions.node}).`
  )
  console.error(
    `${colors.system}[System]${colors.reset} Download it from ${colors.client}https://nodejs.org/${colors.reset} then restart dango.`
  )
  process.exit(1)
}

function parseVersionParts(v) {
  return String(v || '')
    .replace(/^v/, '')
    .split('.')
    .map((n) => parseInt(n, 10) || 0)
}

const isNewerVersion = (remote, current) => {
  const r = parseVersionParts(remote)
  const c = parseVersionParts(current)
  for (let i = 0; i < 3; i++) {
    if ((r[i] || 0) !== (c[i] || 0)) return (r[i] || 0) > (c[i] || 0)
  }
  return false
}

async function checkForUpdates() {
  if (options['no-update'] || mode === 'dev') return

  try {
    const isGlobalInstall = detectGlobalInstall()

    const pkg = require('./package.json')
    const current = pkg.version

    if (isGlobalInstall) {
      const data = await fetchJson('https://registry.npmjs.org/@serifpersia/dango/latest', 3000)
      const latest = data.version

      if (isNewerVersion(latest, current)) {
        console.log(
          `\n${colors.system}[Update]${colors.reset} ` +
            `New version ${colors.client}${latest}${colors.reset} available (current: ${current})`
        )

        if (process.stdin.isTTY) {
          const rl = readline.createInterface({ input: process.stdin, output: process.stdout })
          const answer = await new Promise((resolve) => {
            rl.question(
              `${colors.system}[Update]${colors.reset} Would you like to perform a clean install now? (y/N) `,
              (ans) => {
                rl.close()
                resolve(ans.toLowerCase())
              }
            )
          })

          if (answer === 'y' || answer === 'yes') {
            console.log(`${colors.system}[Update]${colors.reset} Updating dango...`)
            try {
              terminateProcess(serverProcess)
              terminateProcess(clientProcess)
              execSync(`${npmCmd} install -g @serifpersia/dango@latest`, {
                stdio: 'inherit',
              })
              console.log(
                `\n${colors.system}[Update]${colors.reset} Update successful! Please restart dango to apply changes.`
              )
              process.exit(0)
            } catch (err) {
              console.error(
                `\n${colors.system}[Update]${colors.reset} Update failed: ${err.message}`
              )
              if (!isWin) {
                console.log(
                  `${colors.system}[Update]${colors.reset} Hint: If you encounter EACCES permission errors, configure npm global directory without root:`
                )
                console.log(
                  `${colors.system}[Update]${colors.reset} ${colors.client}npm config set prefix ~/.npm-global${colors.reset}\n`
                )
              }
              console.log(
                `${colors.system}[Update]${colors.reset} Continuing with current version...\n`
              )
            }
          } else {
            console.log(
              `${colors.system}[Update]${colors.reset} Continuing with version ${current}...\n`
            )
          }
          if (process.stdin.isTTY) process.stdin.resume()
        } else {
          console.log(
            `${colors.system}[Update]${colors.reset} Run: npm install -g @serifpersia/dango to update.\n`
          )
        }
      }
    } else {
      const data = await fetchJson(
        'https://api.github.com/repos/serifpersia/dango/releases/latest',
        3000
      )
      const remoteVersion = (data.name && data.name.match(/v(\d+\.\d+\.\d+)/)?.[1]) || null
      if (remoteVersion) {
        if (isNewerVersion(remoteVersion, current)) {
          console.log(`\n${colors.system}====================================================`)
          console.log(
            `${colors.system}[Update Available]${colors.reset} New version ${remoteVersion} found (current: ${current})!`
          )
          console.log(
            `Please download the latest release: ${colors.client}${data.html_url}${colors.reset}`
          )
          console.log(`Replace your current files with the new ones from the zip.`)
          console.log(
            `${colors.system}====================================================\n${colors.reset}`
          )
        }
        return
      }
      if (!pkg.versionDate) return

      const latestDate = new Date(data.published_at)
      const pkgDate = new Date(pkg.versionDate)

      if (latestDate > pkgDate) {
        console.log(`\n${colors.system}====================================================`)
        console.log(`${colors.system}[Update Available]${colors.reset} New version found!`)
        console.log(
          `Please download the latest release: ${colors.client}${data.html_url}${colors.reset}`
        )
        console.log(`Replace your current files with the new ones from the zip.`)
        console.log(
          `${colors.system}====================================================\n${colors.reset}`
        )
      }
    }
  } catch (error) {
    // Silently ignore network/registry errors
  }
}

const SERVER_DIR = path.join(__dirname, 'server')
const CLIENT_DIR = path.join(__dirname, 'client')

let syncSpinner = null
let syncMessage = ''
let syncDots = 0
let providerLineActive = false
let providerPhase = false
let providerFields = {}
let pendingProviderSummary = false
let accessPrinted = false

const ansiPattern = /\x1b\[[0-9;]*m/g
const readPrettyField = (line) => {
  const match = /^\s+([\w-]+):\s*(.*)$/.exec(line.replace(ansiPattern, ''))
  return match ? [match[1], match[2].trim().replace(/^"|"$/g, '')] : null
}

const showProvider = (color, prefix, fields) => {
  process.stdout.write(
    `\r\x1b[K${color}[${prefix}]${colors.reset} ${colors.system}Loading providers${colors.reset} ` +
      `${colors.client}${fields.provider || ''}${fields.version ? ` v${fields.version}` : ''}${colors.reset}`
  )
  providerLineActive = true
}

const flushProviderSummary = (color, prefix) => {
  if (providerLineActive) {
    process.stdout.write('\n')
    providerLineActive = false
  }
  if (!pendingProviderSummary) return
  pendingProviderSummary = false
  const parts = [
    [providerFields.count, 'anime'],
    [providerFields.hentaiCount, 'hentai'],
    [providerFields.mangaCount, 'manga'],
    [providerFields.tvCount, 'tv'],
    [providerFields.asmrCount, 'asmr'],
    [providerFields.musicCount, 'music'],
    [providerFields.adultCount, 'adult'],
  ]
    .filter(([n]) => Number(n) > 0)
    .map(([n, label]) => `${n} ${label}`)
  if (parts.length === 0) return
  console.log(
    `${color}[${prefix}]${colors.reset} ${colors.system}Providers ready${colors.reset} ` +
      `${colors.client}${parts.join(', ')}${colors.reset}`
  )
}

const printAccessSummary = () => {
  if (accessPrinted) return
  accessPrinted = true
  const uiPort = mode === 'dev' ? Number(process.env.DEV_PORT) || 5173 : boundServerPort
  const ips = Object.values(os.networkInterfaces())
    .flat()
    .filter((a) => a && a.family === 'IPv4' && !a.internal && !a.address.startsWith('169.254.'))
    .map((a) => a.address)
  console.log(
    `${colors.system}[System]${colors.reset} ${colors.server}Access dango locally on this device via http://localhost:${uiPort}${colors.reset}`
  )
  for (const ip of ips) {
    console.log(
      `${colors.system}[System]${colors.reset} ${colors.server}Access dango on your local network via http://${ip}:${uiPort}${colors.reset}`
    )
  }
}

const startSpinner = (msg) => {
  stopSpinner()
  syncMessage = msg
  syncDots = 0
  process.stdout.write(`${colors.system}[System]${colors.reset} ${msg}`)
  syncSpinner = setInterval(() => {
    syncDots = (syncDots + 1) % 4
    process.stdout.write(
      `\r${colors.system}[System]${colors.reset} ${msg}${'.'.repeat(syncDots)}${' '.repeat(3 - syncDots)}`
    )
  }, 400)
}

const stopSpinner = () => {
  if (syncSpinner) {
    clearInterval(syncSpinner)
    syncSpinner = null
    process.stdout.write('\n')
  }
}

const levelNames = { 10: 'TRACE', 20: 'DEBUG', 30: 'INFO', 40: 'WARN', 50: 'ERROR', 60: 'FATAL' }
const levelColors = {
  10: '\x1b[90m',
  20: '\x1b[34m',
  30: '\x1b[32m',
  40: '\x1b[33m',
  50: '\x1b[31m',
  60: '\x1b[41m',
}
const messageColor = '\x1b[36m'
const propertyColor = '\x1b[35m'

const formatChildLine = (line) => {
  let obj
  try {
    obj = JSON.parse(line)
  } catch {
    return { text: line }
  }
  if (!obj || typeof obj !== 'object' || typeof obj.msg !== 'string') {
    return { text: line }
  }
  const time = obj.time ? new Date(obj.time).toLocaleTimeString('en-GB', { hour12: false }) : ''
  const levelName = levelNames[obj.level] || 'INFO'
  const levelColor = levelColors[obj.level] || colors.reset
  const extras = []
  for (const [key, value] of Object.entries(obj)) {
    if (key === 'level' || key === 'time' || key === 'pid' || key === 'hostname' || key === 'msg') {
      continue
    }
    extras.push(`${key}=${typeof value === 'object' ? JSON.stringify(value) : value}`)
  }
  const text =
    `${time ? `[${time}] ` : ''}${levelColor}${levelName}${colors.reset} ${messageColor}${obj.msg}${colors.reset}` +
    (extras.length ? ` (${propertyColor}${extras.join(' ')}${colors.reset})` : '')
  return { text, msg: obj.msg, obj }
}

const log = (prefix, color, data) => {
  const lines = data
    .toString()
    .split('\n')
    .filter((line) => line.trim() !== '')
  if (lines.length === 0) return

  const display = []
  for (const line of lines) {
    if (providerPhase) {
      const field = readPrettyField(line)
      if (field) {
        providerFields[field[0]] = field[1]
        if (providerLineActive && field[0] !== 'module') {
          showProvider(color, prefix, providerFields)
        }
        continue
      }
    }

    const { text, msg, obj } = formatChildLine(line)
    const content = msg !== undefined ? msg : text

    const boundMatch = content.match(/Server running on http:\/\/localhost:(\d+)/)
    if (boundMatch) {
      boundServerPort = Number(boundMatch[1])
      continue
    }

    if (content.includes('[SERVER_EXIT]')) {
      isShuttingDown = true
      stopSpinner()
      console.log(
        `${colors.system}[System]${colors.reset} Server sync complete. Shutting down cleanly.`
      )
      terminateProcess(serverProcess)
      terminateProcess(clientProcess)
      setTimeout(() => process.exit(0), 2000)
      return
    }

    if (content.includes('remote provider loaded')) {
      if (pendingProviderSummary) flushProviderSummary(color, prefix)
      providerPhase = true
      providerFields = { ...(obj || {}) }
      showProvider(color, prefix, providerFields)
      continue
    }
    if (content.includes('remote providers refreshed')) {
      providerPhase = true
      Object.assign(providerFields, obj)
      pendingProviderSummary = true
      continue
    }
    flushProviderSummary(color, prefix)
    providerPhase = false
    providerFields = {}

    if (content.includes('[SYNC_START]')) {
      startSpinner(content.split('[SYNC_START]')[1].trim())
      continue
    }
    if (content.includes('[SYNC_END]')) {
      stopSpinner()
    }
    if (content.includes('[BOOT_SYNC_DONE]')) {
      stopSpinner()
      setTimeout(printAccessSummary, 1000)
      continue
    }

    const withoutTags = content.replace('[SYNC_END]', '').trim()
    if (withoutTags) display.push(text)
  }

  if (display.length === 0) return

  if (syncSpinner) {
    process.stdout.write('\r\x1b[K')
    for (const line of display) {
      console.log(`${color}[${prefix}]${colors.reset} ${line}`)
    }

    process.stdout.write(
      `${colors.system}[System]${colors.reset} ${syncMessage}${'.'.repeat(syncDots)}${' '.repeat(3 - syncDots)}`
    )
  } else {
    for (const line of display) {
      console.log(`${color}[${prefix}]${colors.reset} ${line}`)
    }
  }
}

const spawnOpts = (cwd, extraEnv, withIpc = false) => ({
  // It only works for directly spawned node processes (prod); under a
  // package-manager runner (dev) there is no IPC forwarding, so stdout tags remain the fallback signal.
  stdio: withIpc ? ['ignore', 'pipe', 'pipe', 'ipc'] : ['ignore', 'pipe', 'pipe'],
  shell: false,
  cwd,
  detached: !isWin,
  windowsHide: true,
  env: { ...process.env, ...(extraEnv || {}) },
})

const rootPkg = require('./package.json')
const usePnpm =
  typeof rootPkg.packageManager === 'string' && rootPkg.packageManager.startsWith('pnpm')
const pmShellCmd = isWin ? `${usePnpm ? 'pnpm' : 'npm'}.cmd` : usePnpm ? 'pnpm' : 'npm'

const pmRun = (script, filter) =>
  usePnpm ? ['--filter', filter, 'run', script] : ['run', script, `--workspace=${filter}`]

const spawnPm = (script, filter, cwd, env) => {
  const args = pmRun(script, filter)
  if (isWin) {
    return spawn('cmd.exe', ['/c', pmShellCmd, ...args], spawnOpts(cwd, env))
  }
  return spawn(pmShellCmd, args, spawnOpts(cwd, env))
}

const terminateProcess = (proc, signal = 'SIGTERM') => {
  if (!proc || !proc.pid) return
  if (isWin) {
    try {
      spawn('taskkill', ['/pid', String(proc.pid), '/f', '/t'], {
        stdio: 'ignore',
        windowsHide: true,
      })
    } catch (err) {
      console.error(
        `${colors.system}[System]${colors.reset} Failed to kill pid ${proc.pid}: ${err.message}`
      )
    }
    return
  }
  try {
    process.kill(-proc.pid, signal)
  } catch (err) {
    if (err.code !== 'ESRCH') {
      console.error(
        `${colors.system}[System]${colors.reset} Failed to signal ${proc.pid} (${signal}): ${err.message}`
      )
    }
  }
}
let serverProcess, clientProcess
let isShuttingDown = false
let boundServerPort = Number(process.env.PORT) || 3000

async function main() {
  console.log(
    `${colors.system}[System]${colors.reset} Starting dango in ${mode.toUpperCase()} mode...`
  )
  console.log(
    `${colors.system}[System]${colors.reset} Press 'q' or 'Ctrl+C' to cleanly exit and sync data.\n`
  )

  if (mode === 'dev') {
    serverProcess = spawnPm('dev', 'dango-server', __dirname, {
      NODE_ENV: 'development',
      INTERNAL_SHUTDOWN_TOKEN: shutdownToken,
    })
    clientProcess = spawnPm('dev', 'dango-client', __dirname, {
      NODE_ENV: 'development',
    })
  } else {
    const serverPath = path.join(SERVER_DIR, 'dist', 'server.js')
    serverProcess = spawn(
      'node',
      ['--max-old-space-size=512', serverPath],
      spawnOpts(SERVER_DIR, {
        NODE_ENV: 'production',
        INTERNAL_SHUTDOWN_TOKEN: shutdownToken,
      })
    )
  }

  if (serverProcess) {
    serverProcess.stdout.on('data', (data) => log('Server', colors.server, data))
    serverProcess.stderr.on('data', (data) => log('Server', colors.server, data))
    serverProcess.on('exit', (code) => {
      if (!isShuttingDown) {
        log('System', colors.system, `Server crashed or exited prematurely.`)
        terminateProcess(clientProcess)
        setTimeout(() => process.exit(code || 0), 500)
      }
    })
  }

  if (clientProcess) {
    clientProcess.stdout.on('data', (data) => log('Client', colors.client, data))
    clientProcess.stderr.on('data', (data) => log('Client', colors.client, data))
  }

  if (process.stdin.isTTY) {
    process.stdin.resume()
    readline.emitKeypressEvents(process.stdin)
    process.stdin.setRawMode(true)
  }

  process.stdin.on('keypress', (str, key) => {
    if (key && (key.name === 'q' || (key.ctrl && key.name === 'c'))) {
      shutdown()
    }
  })
}

const shutdown = () => {
  if (isShuttingDown) return
  isShuttingDown = true
  console.log(`\n${colors.system}[System]${colors.reset} Initiating clean shutdown...`)

  if (clientProcess) {
    terminateProcess(clientProcess, 'SIGTERM')
    setTimeout(() => {
      if (clientProcess.exitCode === null && !clientProcess.killed) {
        terminateProcess(clientProcess, 'SIGKILL')
      }
    }, 5000)
  }

  const serverPort = boundServerPort
  const req = http.request(
    {
      hostname: '127.0.0.1',
      port: serverPort,
      path: '/api/internal/shutdown',
      method: 'POST',
      headers: {
        'x-internal-token': shutdownToken,
      },
    },
    (res) => {
      if (res.statusCode !== 200) {
        console.log(
          `${colors.system}[System]${colors.reset} Server rejected shutdown request (${res.statusCode}), forcing exit.`
        )
        terminateProcess(serverProcess, 'SIGKILL')
        terminateProcess(clientProcess, 'SIGKILL')
        setTimeout(() => process.exit(0), 1000)
      }
    }
  )

  req.on('error', () => {
    console.log(`${colors.system}[System]${colors.reset} Server unreachable, forcing exit.`)
    terminateProcess(serverProcess, 'SIGKILL')
    terminateProcess(clientProcess, 'SIGKILL')
    setTimeout(() => process.exit(0), 1000)
  })

  req.end()

  setTimeout(() => {
    console.log(`${colors.system}[System]${colors.reset} Force exiting after timeout.`)
    terminateProcess(serverProcess, 'SIGKILL')
    terminateProcess(clientProcess, 'SIGKILL')
    setTimeout(() => process.exit(1), 1000)
  }, 15000)
}

const restoreTerminal = () => {
  try {
    if (process.stdin.isTTY && typeof process.stdin.setRawMode === 'function') {
      process.stdin.setRawMode(false)
      process.stdin.pause()
    }
  } catch {
    // ignore terminal restore errors
  }
}

process.on('SIGINT', () => {
  shutdown()
})
process.on('SIGTERM', () => {
  shutdown()
})
process.on('SIGHUP', () => {
  shutdown()
})
process.on('exit', restoreTerminal)
;(async () => {
  await checkForUpdates().catch(() => {})
  await main()
})()
