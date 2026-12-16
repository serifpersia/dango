import { build } from 'esbuild'
import { existsSync, readFileSync, rmSync, writeFileSync } from 'node:fs'
import { execFileSync } from 'node:child_process'
import { join } from 'node:path'
import { fileURLToPath } from 'node:url'

const root = fileURLToPath(new URL('.', import.meta.url))
const shippedDefaultsPath = join(root, 'src', 'shipped-defaults.ts')
const previousShippedDefaults = existsSync(shippedDefaultsPath)
  ? readFileSync(shippedDefaultsPath, 'utf8')
  : null

try {
  execFileSync(process.execPath, [join(root, 'scripts', 'generate-shipped-defaults.cjs')], {
    stdio: 'inherit',
  })
  rmSync(join(root, 'dist'), { recursive: true, force: true })

  await build({
    entryPoints: [join(root, 'src', 'server.ts')],
    outfile: join(root, 'dist', 'server.js'),
    platform: 'node',
    format: 'esm',
    target: 'node22',
    bundle: true,
    minify: true,
    external: ['got-scraping'],
    banner: {
      js: "import { createRequire as __createRequire } from 'node:module'; const require = __createRequire(import.meta.url);",
    },
  })

  await build({
    entryPoints: [
      shippedDefaultsPath,
      join(root, 'src', 'config.ts'),
      join(root, 'src', 'profile-scope.ts'),
    ],
    outdir: join(root, 'dist'),
    outbase: join(root, 'src'),
    platform: 'node',
    format: 'esm',
    target: 'node22',
    bundle: false,
    minify: true,
  })

  console.log('esbuild: bundled server.js + emitted shipped-defaults & config → dist/')
} finally {
  if (previousShippedDefaults !== null) {
    writeFileSync(shippedDefaultsPath, previousShippedDefaults)
  }
}
