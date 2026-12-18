const fs = require('fs')
const path = require('path')

const args = process.argv.slice(2)
const nativeOnly = args.includes('--native')
const newVersion = args.find((a) => !a.startsWith('--'))

const semver = /^\d+\.\d+\.\d+(-[a-zA-Z0-9.]+)?$/
const bareSemver = /^\d+\.\d+\.\d+$/

function fail(message) {
  console.error(message)
  process.exit(1)
}

function bumpPatch(version) {
  const parts = version.split('.')
  parts[2] = String(Number.parseInt(parts[2], 10) + 1)
  return parts.join('.')
}

if (nativeOnly) {
  if (newVersion && !bareSemver.test(newVersion)) {
    fail('❌ --native version must be like: 1.2.3')
  }
} else if (!newVersion || !semver.test(newVersion)) {
  console.error('❌ Provide valid semantic version like: 1.2.3 or 1.2.3-beta.1')
  console.error('   Or bump only the native app: node update-version.js --native')
  process.exit(1)
}

const root = process.cwd()

if (nativeOnly) {
  const pubspecPath = path.join(root, 'native-app', 'pubspec.yaml')
  if (!fs.existsSync(pubspecPath)) fail('❌ Missing native-app/pubspec.yaml')
  const content = fs.readFileSync(pubspecPath, 'utf8')
  const match = content.match(/^version:\s*(\d+\.\d+\.\d+)(?:\+(\d+))?/m)
  if (!match) fail('❌ Could not parse version in native-app/pubspec.yaml')
  const build = Number.parseInt(match[2] ?? '0', 10) + 1
  const name = newVersion ?? bumpPatch(match[1])
  fs.writeFileSync(pubspecPath, content.replace(/^version:.*$/m, `version: ${name}+${build}`))
  console.log(`✅ Native version bumped to ${name}+${build}`)
}

if (nativeOnly) process.exit(0)

const targets = [
  path.join(root, 'package.json'),
  path.join(root, 'client', 'package.json'),
  path.join(root, 'server', 'package.json'),

  path.join(root, 'README.md'),
]

function updateFile(filePath) {
  if (!fs.existsSync(filePath)) {
    console.warn(`Skipping missing file: ${filePath}`)
    return
  }

  const content = fs.readFileSync(filePath, 'utf8')

  if (filePath.endsWith('.json')) {
    const json = JSON.parse(content)
    let updated = false

    if (json.version) {
      json.version = newVersion
      updated = true
    }

    if (filePath.endsWith('package.json') && filePath === path.join(root, 'package.json')) {
      json.versionDate = new Date().toISOString()
      updated = true
    }

    if (updated) {
      fs.writeFileSync(filePath, JSON.stringify(json, null, 2) + '\n')
      console.log(`✅ Updated ${filePath}`)
    }
  } else if (filePath.endsWith('.md')) {
    const badgeRegex = /img\.shields\.io\/badge\/dango-([0-9a-zA-Z.-]+)-/
    const newContent = content.replace(badgeRegex, `img.shields.io/badge/dango-${newVersion}-`)

    if (content !== newContent) {
      fs.writeFileSync(filePath, newContent)
      console.log(`✅ Updated ${filePath}`)
    }
  }
}

targets.forEach(updateFile)

console.log(`🎉 Version bumped to ${newVersion}`)
