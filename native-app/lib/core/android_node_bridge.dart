import 'dart:io';

import 'package:flutter/services.dart';

import 'managed_server.dart';

class AndroidNodeBridge {
  static const _ch = MethodChannel('dango/node');
  static const _managed = bool.fromEnvironment(
    'DANGO_MANAGED_SERVER',
    defaultValue: false,
  );
  static const _mode = String.fromEnvironment(
    'DANGO_SERVER_MODE',
    defaultValue: 'dev',
  );

  static Future<String?>? _starting;

  static Future<String?> ensureStarted() {
    if (Platform.isAndroid) {
      return _starting ??= _startAndroid().whenComplete(() => _starting = null);
    }
    if (_managed && _mode == 'prod') return ManagedServer.ensureStarted();
    return Future.value('http://localhost:3000');
  }

  static Future<void> stop() async {
    if (!Platform.isAndroid) return;
    try {
      await _ch.invokeMethod('stop').timeout(const Duration(seconds: 12));
    } catch (_) {}
  }

  static Future<void> quit() async {
    if (!Platform.isAndroid) return;
    try {
      await _ch.invokeMethod('quit').timeout(const Duration(seconds: 5));
    } catch (_) {}
  }

  static Future<String?> _startAndroid() async {
    try {
      await _ch.invokeMethod('ensurePayload');
      final url = await _ch.invokeMethod<String>('start');
      for (var i = 0; i < 60; i++) {
        final ok = await _ch.invokeMethod<bool>('isHealthy');
        if (ok == true) return url ?? 'http://127.0.0.1:3000';
        await Future<void>.delayed(const Duration(seconds: 1));
      }
      return null;
    } catch (e) {
      stderr.writeln('[AndroidNodeBridge] start failed: $e');
      return null;
    }
  }
}
