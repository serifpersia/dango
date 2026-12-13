import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

const updateReleasePage =
    'https://github.com/serifpersia/dango/releases/latest';
const _updateApi =
    'https://api.github.com/repos/serifpersia/dango/releases/latest';
const _updateChannel = MethodChannel('dango/updater');

class UpdateInfo {
  final String version;
  final String currentVersion;
  final List<String> apkUrls;
  final String? desktopUrl;
  final String? desktopName;
  final Map<String, String> digests;

  const UpdateInfo({
    required this.version,
    required this.currentVersion,
    required this.apkUrls,
    this.desktopUrl,
    this.desktopName,
    this.digests = const {},
  });
}

class StagedUpdate {
  final Directory stagingDir;
  final Directory bundleDir;
  final File manifest;
  final File script;
  final String appDir;
  final String exePath;
  final int fileCount;

  const StagedUpdate({
    required this.stagingDir,
    required this.bundleDir,
    required this.manifest,
    required this.script,
    required this.appDir,
    required this.exePath,
    required this.fileCount,
  });
}

class DesktopUpdateResult {
  final StagedUpdate? staged;
  final String? error;

  const DesktopUpdateResult({this.staged, this.error});
}

class UpdateService {
  static Future<String>? _currentVersion;

  static Future<String> currentVersion() {
    return _currentVersion ??= _loadCurrentVersion();
  }

  static Future<String> _loadCurrentVersion() async {
    try {
      return (await PackageInfo.fromPlatform()).version;
    } catch (_) {
      return '0.0.0';
    }
  }

  static int _versionValue(String version) {
    final clean = version.replaceFirst(RegExp(r'^v'), '');
    final parts = clean
        .split(RegExp(r'[^0-9]+'))
        .where((p) => p.isNotEmpty)
        .map((p) => int.tryParse(p) ?? 0)
        .toList();
    int at(int i) => i < parts.length ? parts[i] : 0;
    return at(0) * 1000000 + at(1) * 10000 + at(2) * 100 + at(3);
  }

  static int compareVersions(String a, String b) =>
      _versionValue(a).compareTo(_versionValue(b));

  static Future<UpdateInfo?> check() async {
    try {
      final response = await http
          .get(
            Uri.parse(_updateApi),
            headers: {
              'Accept': 'application/vnd.github+json',
              'User-Agent': 'dango-native',
            },
          )
          .timeout(const Duration(seconds: 8));
      if (response.statusCode != 200) return null;
      final json = jsonDecode(response.body);
      if (json is! Map) return null;
      final assetPattern = RegExp(
        r'dango-native-(?:android|windows-x64|linux-x64)[+-]([0-9]+\.[0-9]+\.[0-9]+)',
      );
      final nativeAssets = <Map<dynamic, dynamic>>[];
      String? version;
      final assets = json['assets'];
      if (assets is List) {
        for (final asset in assets) {
          if (asset is! Map) continue;
          final name = (asset['name'] ?? '').toString();
          final match = assetPattern.firstMatch(name);
          if (match == null) continue;
          nativeAssets.add(asset);
          final found = match.group(1)!;
          if (version == null || compareVersions(found, version) > 0) {
            version = found;
          }
        }
      }
      final current = await currentVersion();
      if (version == null || compareVersions(version, current) <= 0) {
        return null;
      }
      final apks = <String>[];
      final digests = <String, String>{};
      String? desktopUrl;
      String? desktopName;
      final desktopSuffix = Platform.isWindows
          ? 'windows-x64'
          : Platform.isLinux
          ? 'linux-x64'
          : null;
      for (final asset in nativeAssets) {
        final name = (asset['name'] ?? '').toString();
        final url = (asset['browser_download_url'] ?? '').toString();
        if (url.isEmpty) continue;
        final digest = (asset['digest'] ?? '').toString();
        if (digest.startsWith('sha256:')) {
          digests[url] = digest.substring(7).toLowerCase();
        }
        final abis = const ['arm64-v8a', 'armeabi-v7a'];
        if (abis.any(
          (abi) => name == 'dango-native-android+$version+$abi.apk',
        )) {
          apks.add(url);
          continue;
        }
        if (desktopSuffix == null) continue;
        final isDesktop =
            name == 'dango-native-$desktopSuffix-$version.zip' ||
            name == 'dango-native-$desktopSuffix-$version.tar.gz';
        if (isDesktop) {
          desktopUrl = url;
          desktopName = name;
        }
      }
      return UpdateInfo(
        version: version,
        currentVersion: current,
        apkUrls: apks,
        desktopUrl: desktopUrl,
        desktopName: desktopName,
        digests: digests,
      );
    } catch (_) {
      return null;
    }
  }

  static Future<String?> _download(
    List<String> urls,
    String fileName,
    void Function(double progress) onProgress, {
    Map<String, String> digests = const {},
  }) async {
    try {
      final dir = await getTemporaryDirectory();
      final file = File(p.join(dir.path, fileName));
      final client = http.Client();
      try {
        for (final url in urls) {
          try {
            final request = http.Request('GET', Uri.parse(url));
            final response = await client.send(request);
            if (response.statusCode != 200) {
              await response.stream.drain<void>();
              continue;
            }
            final total = response.contentLength;
            var received = 0;
            final sink = file.openWrite();
            await for (final chunk in response.stream) {
              sink.add(chunk);
              received += chunk.length;
              if (total != null && total > 0) {
                onProgress(received / total);
              }
            }
            await sink.close();
            if (total != null && total > 0 && received != total) {
              try {
                file.deleteSync();
              } catch (_) {}
              continue;
            }
            final expected = digests[url];
            if (expected != null && expected.isNotEmpty) {
              final actual = sha256
                  .convert(await file.readAsBytes())
                  .toString();
              if (actual != expected) {
                try {
                  file.deleteSync();
                } catch (_) {}
                continue;
              }
            }
            if (received > 0) return file.path;
          } catch (_) {
            try {
              if (file.existsSync()) file.deleteSync();
            } catch (_) {}
          }
        }
      } finally {
        client.close();
      }
    } catch (_) {}
    return null;
  }

  static Future<String?> downloadApk(
    UpdateInfo info,
    void Function(double progress) onProgress,
  ) => _download(
    info.apkUrls,
    'dango-update-${info.version}.apk',
    onProgress,
    digests: info.digests,
  );

  static Future<void> cleanApkDownloads() async {
    try {
      final dir = await getTemporaryDirectory();
      for (final entity in dir.listSync()) {
        final name = entity.path.split(RegExp(r'[\\/]')).last;
        if (entity is File &&
            name.startsWith('dango-update-') &&
            name.endsWith('.apk')) {
          entity.deleteSync();
        }
      }
    } catch (_) {}
  }

  static Future<bool> canInstallApk() async {
    if (!Platform.isAndroid) return true;
    try {
      return (await _updateChannel.invokeMethod<bool>('canInstall')) ?? false;
    } catch (_) {
      return false;
    }
  }

  static Future<void> openInstallSettings() async {
    try {
      await _updateChannel.invokeMethod<void>('openInstallSettings');
    } catch (_) {}
  }

  static Future<bool> installApk(String path) async {
    try {
      return (await _updateChannel.invokeMethod<bool>('install', {
            'path': path,
          })) ??
          false;
    } catch (_) {
      return false;
    }
  }

  static String get _exeName => Platform.isWindows ? 'dango.exe' : 'dango';

  static String get _appDir => p.dirname(Platform.resolvedExecutable);

  static bool _isWritable(String dir) {
    try {
      final probe = File(p.join(dir, '.dango-write-test'));
      probe.writeAsStringSync('test');
      probe.deleteSync();
      return true;
    } catch (_) {
      return false;
    }
  }

  static bool _sameContent(File a, File b) {
    final ra = a.openSync();
    final rb = b.openSync();
    try {
      const chunk = 1 << 16;
      while (true) {
        final ba = ra.readSync(chunk);
        final bb = rb.readSync(chunk);
        if (ba.length != bb.length) return false;
        if (ba.isEmpty) return true;
        for (var i = 0; i < ba.length; i++) {
          if (ba[i] != bb[i]) return false;
        }
      }
    } finally {
      ra.closeSync();
      rb.closeSync();
    }
  }

  static void extractArchive(String archivePath, Directory dest) {
    final bytes = File(archivePath).readAsBytesSync();
    final Archive archive;
    if (archivePath.toLowerCase().endsWith('.zip')) {
      archive = ZipDecoder().decodeBytes(bytes);
    } else {
      archive = TarDecoder().decodeBytes(GZipDecoder().decodeBytes(bytes));
    }
    for (final entry in archive) {
      if (!entry.isFile) continue;
      final name = entry.name.replaceAll('\\', '/');
      if (name.startsWith('/') || name.split('/').contains('..')) continue;
      final out = File(p.join(dest.path, name));
      out.parent.createSync(recursive: true);
      out.writeAsBytesSync(entry.content as List<int>);
    }
  }

  static String? findBundleRoot(Directory dir, String exeName) {
    final queue = <Directory>[dir];
    while (queue.isNotEmpty) {
      final current = queue.removeAt(0);
      if (File(p.join(current.path, exeName)).existsSync()) {
        return current.path;
      }
      for (final entity in current.listSync()) {
        if (entity is Directory) queue.add(entity);
      }
    }
    return null;
  }

  static List<String> diffFiles(Directory source, String targetDir) {
    final changed = <String>[];
    for (final entity in source.listSync(recursive: true, followLinks: false)) {
      if (entity is! File) continue;
      final rel = p
          .relative(entity.path, from: source.path)
          .replaceAll('\\', '/');
      final target = File(p.join(targetDir, rel));
      if (!target.existsSync()) {
        changed.add(rel);
        continue;
      }
      if (target.lengthSync() != entity.lengthSync()) {
        changed.add(rel);
        continue;
      }
      if (!_sameContent(entity, target)) changed.add(rel);
    }
    changed.sort();
    return changed;
  }

  static Future<DesktopUpdateResult> stageDesktopUpdate(
    UpdateInfo info,
    void Function(double progress) onProgress,
  ) async {
    try {
      return await _stageDesktopUpdate(info, onProgress);
    } catch (_) {
      return const DesktopUpdateResult(
        error: 'Could not stage the update package.',
      );
    }
  }

  static Future<DesktopUpdateResult> _stageDesktopUpdate(
    UpdateInfo info,
    void Function(double progress) onProgress,
  ) async {
    if (!Platform.isWindows && !Platform.isLinux) {
      return const DesktopUpdateResult(
        error: 'Updates are not supported on this platform.',
      );
    }
    final url = info.desktopUrl;
    if (url == null) {
      return const DesktopUpdateResult(
        error: 'No update package was found for this platform.',
      );
    }
    final appDir = _appDir;
    if (!_isWritable(appDir)) {
      return DesktopUpdateResult(
        error: 'The app folder is not writable:\n$appDir',
      );
    }

    final ext = Platform.isWindows ? '.zip' : '.tar.gz';
    final archivePath = await _download(
      [url],
      'dango-update-${info.version}$ext',
      (v) => onProgress(v * 0.8),
      digests: info.digests,
    );
    if (archivePath == null) {
      return const DesktopUpdateResult(error: 'Download failed. Try again.');
    }

    final temp = await getTemporaryDirectory();
    final staging = Directory(
      p.join(temp.path, 'dango-update-${info.version}'),
    );
    try {
      if (staging.existsSync()) staging.deleteSync(recursive: true);
    } catch (_) {}
    staging.createSync(recursive: true);
    final extracted = Directory(p.join(staging.path, 'bundle'));
    extracted.createSync(recursive: true);

    try {
      extractArchive(archivePath, extracted);
    } catch (_) {
      return const DesktopUpdateResult(
        error: 'Could not extract the update package.',
      );
    } finally {
      try {
        File(archivePath).deleteSync();
      } catch (_) {}
    }
    onProgress(0.85);

    final rootPath = findBundleRoot(extracted, _exeName);
    if (rootPath == null) {
      return const DesktopUpdateResult(
        error: 'The update package is missing the app binary.',
      );
    }
    final root = Directory(rootPath);

    final changed = diffFiles(root, appDir);
    if (changed.isEmpty) {
      return const DesktopUpdateResult(error: 'Already up to date.');
    }
    onProgress(0.95);

    final manifest = File(p.join(staging.path, 'manifest.txt'));
    manifest.writeAsStringSync(changed.map((e) => '$e\n').join());

    final script = File(
      p.join(
        staging.path,
        Platform.isWindows ? 'apply-update.ps1' : 'apply-update.sh',
      ),
    );
    script.writeAsStringSync(
      Platform.isWindows ? _windowsScript : _linuxScript,
    );

    onProgress(1);

    return DesktopUpdateResult(
      staged: StagedUpdate(
        stagingDir: staging,
        bundleDir: root,
        manifest: manifest,
        script: script,
        appDir: appDir,
        exePath: Platform.resolvedExecutable,
        fileCount: changed.length,
      ),
    );
  }

  static Future<bool> applyStagedUpdate(StagedUpdate staged) async {
    try {
      final currentPid = '$pid';
      if (Platform.isWindows) {
        // `powershell.exe` with ProcessStartMode.detached does not actually
        // run on Windows. Launch it through `cmd /c start` instead, which
        // creates an independent process that survives our exit.
        await Process.start('cmd.exe', [
          '/c',
          'start',
          '',
          'powershell.exe',
          '-NoProfile',
          '-NonInteractive',
          '-ExecutionPolicy',
          'Bypass',
          '-WindowStyle',
          'Hidden',
          '-File',
          staged.script.path,
          '-TargetPid',
          currentPid,
          '-AppDir',
          staged.appDir,
          '-SourceDir',
          staged.bundleDir.path,
          '-Manifest',
          staged.manifest.path,
          '-ExePath',
          staged.exePath,
        ], mode: ProcessStartMode.detached);
      } else if (Platform.isLinux) {
        await Process.start('/bin/sh', [
          staged.script.path,
          currentPid,
          staged.appDir,
          staged.bundleDir.path,
          staged.manifest.path,
          staged.exePath,
        ], mode: ProcessStartMode.detached);
      } else {
        return false;
      }
      // The helper writes update.log as its first action. If it never
      // appears, the helper did not start; abort instead of quitting so the
      // user sees an error rather than a silent no-op.
      final log = File(p.join(staged.stagingDir.path, 'update.log'));
      for (var i = 0; i < 30; i++) {
        if (log.existsSync()) return true;
        await Future<void>.delayed(const Duration(milliseconds: 100));
      }
      return false;
    } catch (_) {
      return false;
    }
  }

  static const _windowsScript = r'''
param(
  [int]$TargetPid,
  [string]$AppDir,
  [string]$SourceDir,
  [string]$Manifest,
  [string]$ExePath
)
$ErrorActionPreference = 'Stop'
$Base = Split-Path -Parent $Manifest
$Log = Join-Path $Base 'update.log'
function Log([string]$m) {
  try { Add-Content -LiteralPath $Log -Value ("[{0}] {1}" -f (Get-Date -Format o), $m) } catch {}
}
function Test-Running {
  return [bool](Get-Process -Id $TargetPid -ErrorAction SilentlyContinue)
}
function Move-Retry([string]$From, [string]$To) {
  for ($i = 0; $i -lt 15; $i++) {
    try { Move-Item -LiteralPath $From -Destination $To -Force; return }
    catch { if ($i -eq 14) { throw }; Start-Sleep -Milliseconds 800 }
  }
}
$Staged = @()
$Applied = @()
try {
  Log "helper started for pid $TargetPid"
  $Deadline = (Get-Date).AddSeconds(120)
  while ((Test-Running) -and ((Get-Date) -lt $Deadline)) { Start-Sleep -Milliseconds 500 }
  if (Test-Running) { Log 'app did not exit in time'; exit 2 }
  Start-Sleep -Milliseconds 800

  $Paths = @(Get-Content -LiteralPath $Manifest | Where-Object { $_.Trim().Length -gt 0 })
  if ($Paths.Count -eq 0) { Log 'manifest empty'; exit 3 }

  foreach ($Rel in $Paths) {
    $Src = Join-Path $SourceDir ($Rel -replace '/', '\')
    $Dst = Join-Path $AppDir ($Rel -replace '/', '\')
    if (-not (Test-Path -LiteralPath $Src -PathType Leaf)) { throw "missing source: $Src" }
    $Parent = Split-Path -Parent $Dst
    if (-not (Test-Path -LiteralPath $Parent)) { New-Item -ItemType Directory -Force -Path $Parent | Out-Null }
    $Tmp = "$Dst.new"
    Copy-Item -LiteralPath $Src -Destination $Tmp -Force
    $H1 = (Get-FileHash -LiteralPath $Src -Algorithm SHA256).Hash
    $H2 = (Get-FileHash -LiteralPath $Tmp -Algorithm SHA256).Hash
    if ($H1 -ne $H2) { throw "verification failed: $Rel" }
    $Staged += [pscustomobject]@{ Tmp = $Tmp; Dst = $Dst }
  }
  Log "verified $($Staged.Count) files"

  foreach ($Item in $Staged) {
    $HadBackup = $false
    if (Test-Path -LiteralPath $Item.Dst) {
      $Bak = "$($Item.Dst).bak"
      if (Test-Path -LiteralPath $Bak) { Remove-Item -LiteralPath $Bak -Force -ErrorAction SilentlyContinue }
      Move-Retry $Item.Dst $Bak
      $HadBackup = $true
    }
    Move-Retry $Item.Tmp $Item.Dst
    $Applied += [pscustomobject]@{ Dst = $Item.Dst; Bak = "$($Item.Dst).bak"; HadBackup = $HadBackup }
  }
  Log 'all files applied'
}
catch {
  Log "update failed: $_"
  foreach ($Item in $Applied) {
    if ($Item.HadBackup) {
      if (Test-Path -LiteralPath $Item.Bak) {
        try { Move-Item -LiteralPath $Item.Bak -Destination $Item.Dst -Force } catch { Log "rollback failed: $($Item.Dst)" }
      }
    } else {
      try { Remove-Item -LiteralPath $Item.Dst -Force -ErrorAction SilentlyContinue } catch {}
    }
  }
  foreach ($Item in $Staged) {
    if (Test-Path -LiteralPath $Item.Tmp) { Remove-Item -LiteralPath $Item.Tmp -Force -ErrorAction SilentlyContinue }
  }
  Log 'rollback complete'
  exit 1
}

# Update applied. Relaunch and cleanup are best-effort and must never roll back.
try {
  Start-Process -FilePath $ExePath -WorkingDirectory $AppDir | Out-Null
  Log 'relaunched'
} catch {
  Log "relaunch failed: $_"
}
foreach ($Item in $Applied) {
  if ($Item.HadBackup) { Remove-Item -LiteralPath $Item.Bak -Recurse -Force -ErrorAction SilentlyContinue }
}
Remove-Item -LiteralPath $Base -Recurse -Force -ErrorAction SilentlyContinue
exit 0
''';

  static const _linuxScript = r'''
#!/bin/sh
set -u

PID="$1"
APPDIR="$2"
SRCDIR="$3"
MANIFEST="$4"
EXE="$5"
BASE=$(dirname "$MANIFEST")
LOG="$BASE/update.log"

log() { printf '[%s] %s\n' "$(date '+%Y-%m-%dT%H:%M:%S')" "$*" >> "$LOG" 2>/dev/null; }

i=0
while kill -0 "$PID" 2>/dev/null; do
  i=$((i + 1))
  if [ "$i" -gt 120 ]; then log "app did not exit in time"; exit 2; fi
  sleep 1
done
sleep 1

if [ ! -s "$MANIFEST" ]; then log "manifest empty"; exit 3; fi

cleanup_new() {
  while IFS= read -r rel; do
    [ -n "$rel" ] || continue
    rm -f "$APPDIR/$rel.new"
  done < "$MANIFEST"
}

while IFS= read -r rel; do
  [ -n "$rel" ] || continue
  src="$SRCDIR/$rel"
  dst="$APPDIR/$rel"
  if [ ! -f "$src" ]; then log "missing source: $src"; cleanup_new; exit 4; fi
  mkdir -p "$(dirname "$dst")"
  if ! cp -f "$src" "$dst.new"; then log "copy failed: $rel"; cleanup_new; exit 5; fi
  if ! cmp -s "$src" "$dst.new"; then log "verification failed: $rel"; cleanup_new; exit 6; fi
done < "$MANIFEST"
log "verified all files"

BACKUP="$BASE/backup"
mkdir -p "$BACKUP"
APPLIED=""

rollback() {
  log "rolling back"
  printf '%s' "$APPLIED" | while IFS= read -r rel; do
    [ -n "$rel" ] || continue
    if [ -f "$BACKUP/$rel" ]; then
      cp -a "$BACKUP/$rel" "$APPDIR/$rel"
    else
      rm -f "$APPDIR/$rel"
    fi
  done
}

while IFS= read -r rel; do
  [ -n "$rel" ] || continue
  dst="$APPDIR/$rel"
  if [ -f "$dst" ]; then
    mkdir -p "$BACKUP/$(dirname "$rel")"
    if ! cp -a "$dst" "$BACKUP/$rel"; then log "backup failed: $rel"; rollback; exit 7; fi
  fi
  if ! mv -f "$dst.new" "$dst"; then log "apply failed: $rel"; rollback; exit 8; fi
  APPLIED="$APPLIED$rel
"
done < "$MANIFEST"

chmod +x "$APPDIR/dango" 2>/dev/null || true
chmod +x "$APPDIR/server_runtime/linux/x64/bin/node" 2>/dev/null || true

log "applied, relaunching"
cd "$APPDIR" || exit 9
nohup "$EXE" >/dev/null 2>&1 &
log "relaunched"
rm -rf "$BASE"
exit 0
''';
}
