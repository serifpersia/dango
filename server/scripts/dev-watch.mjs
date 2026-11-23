import { spawn } from 'node:child_process'
import os from 'node:os'
import path from 'node:path'
import { fileURLToPath } from 'node:url'

function resolveDataRoot() {
  if (process.platform === 'win32' && process.env.APPDATA) {
    return path.join(process.env.APPDATA, 'dango')
  }
  if (process.platform === 'darwin') {
    return path.join(os.homedir(), 'Library', 'Application Support', 'dango')
  }
  if (process.env.XDG_DATA_HOME) {
    return path.join(process.env.XDG_DATA_HOME, 'dango')
  }
  return path.join(os.homedir(), '.local', 'share', 'dango')
}

const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..')
const remoteProviders = path.join(resolveDataRoot(), 'remote-providers').replaceAll('\\', '/')
const tsxBin = path.join(
  root,
  'node_modules',
  '.bin',
  process.platform === 'win32' ? 'tsx.cmd' : 'tsx'
)
const args = [
  'watch',
  '--exclude',
  '**/remote-providers/**',
  '--exclude',
  `${remoteProviders}/**`,
  'src/server.ts',
  '--dev',
  ...process.argv.slice(2),
]

const child =
  process.platform === 'win32'
    ? spawn('cmd.exe', ['/d', '/s', '/c', tsxBin, ...args], {
        cwd: root,
        stdio: 'inherit',
        env: process.env,
      })
    : spawn(tsxBin, args, { cwd: root, stdio: 'inherit', env: process.env })

child.on('exit', (code, signal) => {
  if (signal) process.kill(process.pid, signal)
  process.exit(code ?? 0)
})
