import assert from 'node:assert/strict'
import { test } from 'node:test'
import childProcess from 'node:child_process'
import { EventEmitter } from 'node:events'
import { syncBuiltinESMExports } from 'node:module'
import { getRcloneService } from './rclone.js'
import logger from './logger.js'

test('missing Rclone is quietly unavailable, while other failures still warn', async (t) => {
  let error = Object.assign(new Error('spawn rclone ENOENT'), { code: 'ENOENT' })
  const exec = t.mock.method(childProcess, 'execFile', ((...args: unknown[]) => {
    const callback = args.at(-1) as (error: Error, stdout: string, stderr: string) => void
    queueMicrotask(() => callback(error, '', ''))
  }) as unknown as typeof childProcess.execFile)
  syncBuiltinESMExports()
  const warn = t.mock.method(logger, 'warn', () => {})
  try {
    const service = getRcloneService()
    assert.equal(await service.init(), false)
    assert.equal(service.isActive(), false)
    assert.deepEqual(await service.listRemotes(), [])
    assert.equal(warn.mock.callCount(), 0)

    error = Object.assign(new Error('permission denied'), { code: 'EACCES' })
    assert.equal(await service.init(), false)
    assert.equal(warn.mock.callCount(), 1)
    assert.equal((warn.mock.calls[0].arguments[0] as { err: Error }).err, error)
  } finally {
    exec.mock.restore()
    syncBuiltinESMExports()
  }
})

test('statFile treats not-found as missing and propagates probe failures', async (t) => {
  const service = getRcloneService()
  const internal = service as unknown as { activeRemote: string | null }
  const previousRemote = internal.activeRemote
  internal.activeRemote = 'test'
  let exitCode = 3
  let stdoutText = ''
  let stderrText = 'directory not found'
  const spawn = t.mock.method(childProcess, 'spawn', (() => {
    const proc = new EventEmitter() as EventEmitter & {
      stdout: EventEmitter
      stderr: EventEmitter
    }
    proc.stdout = new EventEmitter()
    proc.stderr = new EventEmitter()
    queueMicrotask(() => {
      if (stdoutText) proc.stdout.emit('data', stdoutText)
      if (stderrText) proc.stderr.emit('data', stderrText)
      proc.emit('close', exitCode)
    })
    return proc
  }) as unknown as typeof childProcess.spawn)
  syncBuiltinESMExports()
  try {
    assert.equal(await service.statFile('folder', 'sync.json'), null)

    exitCode = 5
    stderrText = 'temporary error'
    await assert.rejects(service.statFile('folder', 'sync.json'), /temporary error/)

    exitCode = 0
    stderrText = ''
    stdoutText = JSON.stringify([{ ModTime: '2026-01-01T00:00:00Z', Size: 42 }])
    assert.deepEqual(await service.statFile('folder', 'sync.json'), {
      fingerprint: '2026-01-01T00:00:00Z:42',
    })
  } finally {
    internal.activeRemote = previousRemote
    spawn.mock.restore()
    syncBuiltinESMExports()
  }
})
