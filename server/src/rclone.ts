import { profileService } from './profile-scope.js'
import { spawn, execFile } from 'child_process'
import logger from './logger.js'
import { CONFIG } from './config.js'

class RcloneService {
  private activeRemote: string | null = null

  private executeCommand(args: string[]): Promise<string> {
    return new Promise((resolve, reject) => {
      execFile('rclone', args, (err, stdout, stderr) => {
        if (err) {
          if (stderr) logger.warn({ stderr }, 'Rclone command warning')
          return reject(err)
        }
        resolve(stdout.trim())
      })
    })
  }

  private executeRcloneArgs(args: string[]): Promise<void> {
    return new Promise((resolve, reject) => {
      const process = spawn('rclone', args, { stdio: 'ignore' })
      process.on('close', (code) => {
        if (code === 0) resolve()
        else reject(new Error(`Rclone exited with code ${code}`))
      })
      process.on('error', (err) => reject(err))
    })
  }
  public async listRemotes(): Promise<string[]> {
    try {
      const remotesStr = await this.executeCommand(['listremotes'])
      return remotesStr
        .split('\n')
        .map((r) => r.trim())
        .filter((r) => r !== '')
        .map((r) => r.replace(/:$/, ''))
    } catch {
      return []
    }
  }

  public async init(): Promise<boolean> {
    this.activeRemote = null
    try {
      await this.executeCommand(['version'])

      const remotes = await this.listRemotes()

      if (CONFIG.RCLONE_REMOTE) {
        const found = remotes.find((r) => r.toLowerCase() === CONFIG.RCLONE_REMOTE?.toLowerCase())
        if (found) {
          this.activeRemote = found
          logger.info(`Rclone initialized with manual remote: ${this.activeRemote}`)
          return true
        } else {
          logger.warn(
            `Configured RCLONE_REMOTE '${CONFIG.RCLONE_REMOTE}' not found in rclone listremotes.`
          )
        }
      }

      if (remotes.length > 0 && !CONFIG.RCLONE_REMOTE) {
        logger.info({ remotes }, 'Rclone available but no manual remote is configured in settings.')
        return false
      }

      return false
    } catch (error) {
      if ((error as NodeJS.ErrnoException).code !== 'ENOENT')
        logger.warn({ err: error }, 'Rclone initialization failed')
      return false
    }
  }

  public isActive(): boolean {
    return this.activeRemote !== null
  }

  public getRemoteName(): string {
    return this.activeRemote || 'unknown'
  }

  public async downloadFile(
    remoteFolder: string,
    fileName: string,
    localPath: string
  ): Promise<void> {
    if (!this.activeRemote) throw new Error('Rclone not active')
    const remotePath = `${this.activeRemote}:${remoteFolder}/${fileName}`
    await this.executeRcloneArgs(['copyto', remotePath, localPath])
  }

  public async uploadFile(
    localPath: string,
    remoteFolder: string,
    fileName: string
  ): Promise<void> {
    if (!this.activeRemote) throw new Error('Rclone not active')
    const remotePath = `${this.activeRemote}:${remoteFolder}/${fileName}`
    await this.executeRcloneArgs(['copyto', localPath, remotePath])
  }

  private executeRcloneArgsWithOutput(args: string[]): Promise<string> {
    return new Promise((resolve, reject) => {
      const process = spawn('rclone', args, { stdio: 'pipe' })
      let stdout = ''
      let stderr = ''
      process.stdout?.on('data', (data) => (stdout += data))
      process.stderr?.on('data', (data) => (stderr += data))
      process.on('close', (code) => {
        if (code === 0) resolve(stdout.trim())
        else {
          if (stderr) logger.warn({ stderr }, 'Rclone command warning')
          const error = new Error(stderr || `Rclone exited with code ${code}`) as Error & {
            exitCode?: number
          }
          error.exitCode = code ?? undefined
          reject(error)
        }
      })
      process.on('error', (err) => reject(err))
    })
  }

  public async statFile(
    remoteFolder: string,
    fileName: string
  ): Promise<{ fingerprint: string } | null> {
    if (!this.activeRemote) return null
    try {
      const remotePath = `${this.activeRemote}:${remoteFolder}/${fileName}`
      const output = await this.executeRcloneArgsWithOutput(['lsjson', remotePath])
      const json = JSON.parse(output) as Array<{ ModTime?: string; Size?: number }>
      if (!Array.isArray(json) || json.length === 0) return null
      const entry = json[0]
      return { fingerprint: `${entry.ModTime ?? ''}:${entry.Size ?? 0}` }
    } catch (error) {
      const exitCode = (error as { exitCode?: number }).exitCode
      if (exitCode === 3 || exitCode === 4) return null
      throw error
    }
  }
}

export const getRcloneService = profileService(() => new RcloneService())
