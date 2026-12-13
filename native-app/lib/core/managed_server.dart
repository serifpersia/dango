import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

class ManagedServer {
  static const managed = bool.fromEnvironment(
    'DANGO_MANAGED_SERVER',
    defaultValue: false,
  );
  static const mode = String.fromEnvironment(
    'DANGO_SERVER_MODE',
    defaultValue: 'dev',
  );
  static Process? _proc;
  static Future<String?>? _starting;
  static String? baseUrl;
  static String? lastError;
  static void Function(String)? _status;

  static Future<String?> ensureStarted() {
    if (!managed || mode != 'prod') return Future.value(null);
    return _starting ??= _guardedStart().whenComplete(() => _starting = null);
  }

  static Future<String?> _guardedStart() async {
    try {
      return await _startInternal();
    } catch (e) {
      lastError = 'Failed to start server: $e';
      return null;
    }
  }

  static Future<String?> _startInternal() async {
    if (baseUrl != null) {
      if (await _healthy(baseUrl!)) return baseUrl;
      baseUrl = null;
      _proc?.kill();
      _proc = null;
    }
    final exe = Platform.resolvedExecutable;
    final dir = p.dirname(exe);
    final candidates = <String>[
      p.join(dir, 'server_runtime', _platform(), 'x64', _nodeName()),
      p.join(dir, 'data', 'server_runtime', _platform(), 'x64', _nodeName()),
      p.join(
        dir,
        '..',
        '..',
        '..',
        'native-app',
        'server_runtime',
        _platform(),
        'x64',
        _nodeName(),
      ),
    ];
    String? node;
    for (final c in candidates) {
      if (File(c).existsSync()) {
        node = c;
        break;
      }
    }
    final bundleCandidates = <String>[
      p.join(dir, 'server_bundle', 'dist', 'server.js'),
      p.join(dir, 'data', 'server_bundle', 'dist', 'server.js'),
      p.join(
        dir,
        '..',
        '..',
        '..',
        'native-app',
        'server_bundle',
        'dist',
        'server.js',
      ),
    ];
    String? entry;
    for (final c in bundleCandidates) {
      if (File(c).existsSync()) {
        entry = c;
        break;
      }
    }
    if (node == null || entry == null) {
      lastError = 'Bundled server missing. node=$node entry=$entry exeDir=$dir';
      return null;
    }
    final port = 3000;
    final dataRoot = _persistentDataRoot();
    _migrateLegacyData(dataRoot);
    final logFile = File(p.join(dataRoot, 'server.log'));
    final logSink = logFile.openWrite(mode: FileMode.append);
    logSink.writeln(
      '--- starting ${DateTime.now().toIso8601String()} node=$node entry=$entry ---',
    );
    try {
      _proc = await Process.start(
        node,
        [entry],
        environment: {
          ...Platform.environment,
          'NODE_ENV': 'production',
          'PORT': '$port',
          'HOST': '127.0.0.1',
          'DANGO_DATA_ROOT': dataRoot,
        },
        workingDirectory: p.dirname(p.dirname(entry)),
      );
    } catch (e) {
      lastError = 'Failed to start Node: $e';
      logSink.writeln(lastError);
      await logSink.close();
      return null;
    }
    void onLine(String s) {
      logSink.write(s);
      _status?.call(s);
    }

    _proc!.stdout.transform(utf8.decoder).listen(onLine);
    _proc!.stderr.transform(utf8.decoder).listen(onLine);
    final url = 'http://127.0.0.1:$port';
    for (var i = 0; i < 60; i++) {
      try {
        final res = await HttpClient()
            .getUrl(Uri.parse('$url/api/health'))
            .then((r) => r.close())
            .timeout(const Duration(seconds: 2));
        if (res.statusCode == 200) {
          baseUrl = url;
          logSink.writeln('healthy');
          return baseUrl;
        }
      } catch (_) {}
      await Future<void>.delayed(const Duration(seconds: 1));
    }
    lastError = 'Server started but unhealthy. Log: ${logFile.path}';
    logSink.writeln(lastError);
    await logSink.close();
    _proc?.kill();
    _proc = null;
    return null;
  }

  static Future<bool> _healthy(String url) async {
    try {
      final client = HttpClient();
      final req = await client
          .getUrl(Uri.parse('$url/api/health'))
          .timeout(const Duration(seconds: 1));
      final res = await req.close().timeout(const Duration(seconds: 1));
      client.close(force: true);
      return res.statusCode == 200;
    } catch (_) {
      return false;
    }
  }

  static Future<void> stop({
    String? url,
    void Function(String)? onStatus,
  }) async {
    _status = onStatus;
    void emit(String s) => onStatus?.call(s);
    final target = url ?? baseUrl ?? 'http://127.0.0.1:3000';
    final p = _proc;
    if (await _healthy(target)) {
      emit('Requesting server shutdown...');
      try {
        final client = HttpClient();
        final req = await client
            .postUrl(Uri.parse('$target/api/internal/shutdown'))
            .timeout(const Duration(seconds: 2));
        await req.close().timeout(const Duration(seconds: 2));
        client.close(force: true);
      } catch (_) {}
      emit('Waiting for server to stop...');
      for (var i = 0; i < 40; i++) {
        if (!await _healthy(target)) break;
        await Future<void>.delayed(const Duration(milliseconds: 250));
      }
    }
    _proc = null;
    baseUrl = null;
    _starting = null;
    if (p != null) {
      try {
        await p.exitCode.timeout(const Duration(seconds: 2));
        emit('Server process exited.');
      } catch (_) {
        emit('Force killing server process...');
        try {
          p.kill();
        } catch (_) {}
      }
    } else {
      emit('Server stopped.');
    }
    _status = null;
  }

  static String _persistentDataRoot() {
    final env = Platform.environment;
    String base;
    if (Platform.isWindows) {
      base =
          env['APPDATA'] ??
          p.join(env['USERPROFILE'] ?? '', 'AppData', 'Roaming');
    } else if (Platform.isMacOS) {
      base = p.join(env['HOME'] ?? '', 'Library', 'Application Support');
    } else {
      final xdg = env['XDG_DATA_HOME'];
      base = (xdg != null && xdg.isNotEmpty)
          ? xdg
          : p.join(env['HOME'] ?? '', '.local', 'share');
    }
    final root = p.join(base, 'dango-native');
    Directory(root).createSync(recursive: true);
    return root;
  }

  static void _migrateLegacyData(String dataRoot) {
    final legacy = Directory(
      p.join(Directory.systemTemp.path, 'dango-native', 'dango'),
    );
    if (!legacy.existsSync()) return;
    final target = Directory(dataRoot);
    if (target.existsSync() && target.listSync().isNotEmpty) return;
    try {
      target.createSync(recursive: true);
      for (final entity in legacy.listSync(recursive: true)) {
        if (entity is! File) continue;
        final dest = p.join(
          dataRoot,
          p.relative(entity.path, from: legacy.path),
        );
        File(dest).parent.createSync(recursive: true);
        entity.copySync(dest);
      }
    } catch (_) {}
  }

  static String _platform() => Platform.isWindows
      ? 'windows'
      : Platform.isLinux
      ? 'linux'
      : 'macos';
  static String _nodeName() => Platform.isWindows ? 'node.exe' : 'bin/node';
}
