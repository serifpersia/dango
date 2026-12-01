import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path_provider/path_provider.dart';

import 'dart:io';

const updateReleasePage =
    'https://github.com/serifpersia/dango/releases/latest';
const _updateApi =
    'https://api.github.com/repos/serifpersia/dango/releases/latest';
const _updateChannel = MethodChannel('dango/updater');

class UpdateInfo {
  final String version;
  final String currentVersion;
  final List<String> apkUrls;

  const UpdateInfo({
    required this.version,
    required this.currentVersion,
    required this.apkUrls,
  });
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
      for (final asset in nativeAssets) {
        final name = (asset['name'] ?? '').toString();
        final abis = const ['arm64-v8a', 'armeabi-v7a'];
        if (!abis.any(
          (abi) => name == 'dango-native-android+$version+$abi.apk',
        )) {
          continue;
        }
        final url = (asset['browser_download_url'] ?? '').toString();
        if (url.isNotEmpty) apks.add(url);
      }
      return UpdateInfo(
        version: version,
        currentVersion: current,
        apkUrls: apks,
      );
    } catch (_) {
      return null;
    }
  }

  static Future<String?> downloadApk(
    UpdateInfo info,
    void Function(double progress) onProgress,
  ) async {
    try {
      final dir = await getTemporaryDirectory();
      final file = File('${dir.path}/dango-update-${info.version}.apk');
      final client = http.Client();
      try {
        for (final url in info.apkUrls) {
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
}
