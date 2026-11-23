import { test } from 'node:test'
import assert from 'node:assert/strict'
import { mkdtempSync, mkdirSync, rmSync, writeFileSync } from 'node:fs'
import { tmpdir } from 'node:os'
import path from 'node:path'
import { spawn } from 'node:child_process'
import { fileURLToPath } from 'node:url'

const serverRoot = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..', '..')
const tsxBin = path.join(
  serverRoot,
  'node_modules',
  '.bin',
  process.platform === 'win32' ? 'tsx.cmd' : 'tsx'
)

test('tsx watch ignores remote provider cache outside project', { timeout: 15000 }, async () => {
  const dir = mkdtempSync(path.join(tmpdir(), 'dango-rp-watch-'))
  const remote = path.join(dir, 'remote-providers')
  mkdirSync(remote, { recursive: true })
  writeFileSync(path.join(dir, 'entry.ts'), 'setInterval(() => {}, 1000)\n')

  const args = [
    'watch',
    '--exclude',
    '**/remote-providers/**',
    '--exclude',
    `${remote.replaceAll('\\', '/')}/**`,
    'entry.ts',
  ]
  const child =
    process.platform === 'win32'
      ? spawn('cmd.exe', ['/d', '/s', '/c', tsxBin, ...args], {
          cwd: dir,
          stdio: ['ignore', 'pipe', 'pipe'],
        })
      : spawn(tsxBin, args, { cwd: dir, stdio: ['ignore', 'pipe', 'pipe'] })

  let out = ''
  let spawnErr: unknown
  child.on('error', (e) => (spawnErr = e))
  child.stdout.on('data', (d) => (out += String(d)))
  child.stderr.on('data', (d) => (out += String(d)))
  const exit = new Promise<void>((r) => child.on('exit', () => r()))

  try {
    await new Promise((r) => setTimeout(r, 2000))
    assert.ifError(spawnErr)
    writeFileSync(path.join(remote, 'x-1.0.0-abc.mjs'), 'export default {}\n')
    await new Promise((r) => setTimeout(r, 2000))
    assert.equal(/Restarting/.test(out), false, out)
  } finally {
    if (process.platform === 'win32' && child.pid)
      spawn('taskkill', ['/pid', String(child.pid), '/T', '/F'])
    else child.kill()
    await Promise.race([exit, new Promise((r) => setTimeout(r, 2000))])
    try {
      rmSync(dir, { recursive: true, force: true })
    } catch {
      // ignore cleanup
    }
  }
})
