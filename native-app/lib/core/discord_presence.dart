import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import 'api.dart';

class DiscordPresence {
  static final DiscordPresence I = DiscordPresence._();
  DiscordPresence._();

  static const int _appId = int.fromEnvironment(
    'DANGO_DISCORD_APP_ID',
    defaultValue: 1512253778022367426,
  );
  static const MethodChannel _channel = MethodChannel(
    'com.serifpersia.dango/discord',
  );
  static const List<String> _blockedDomains = [
    'youtube-anime.com',
    'animepahe',
    'animeya.cc',
    'gogocdn.net',
  ];

  bool _enabled = true;
  bool _hideMature = true;
  bool _settingsLoaded = false;
  Future<void>? _loading;
  bool _started = false;
  bool _playback = false;
  bool _lastAdult = false;
  int _generation = 0;
  bool webViewActive = false;
  Timer? _bridge;
  String? _bridgeKey;

  bool get _supported =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  static bool _asBool(dynamic v, bool fallback) {
    final s = v?.toString();
    if (s == 'true' || s == '1') return true;
    if (s == 'false' || s == '0') return false;
    return fallback;
  }

  Future<void> _ensureSettings() {
    if (_settingsLoaded) return Future.value();
    return _loading ??= _loadSettings();
  }

  Future<void> _loadSettings() async {
    try {
      final r = await Future.wait<dynamic>([
        DangoApi.I.getSetting('discordRPCEnabled').catchError((_) => 'true'),
        DangoApi.I.getSetting('discordRPCHideMature').catchError((_) => 'true'),
      ]);
      _enabled = _asBool(r[0], true);
      _hideMature = _asBool(r[1], true);
    } catch (_) {}
    _settingsLoaded = true;
  }

  Future<void> setEnabled(bool v) async {
    _settingsLoaded = true;
    _enabled = v;
    _bridgeKey = null;
    if (!_supported) return;
    if (v) {
      _started = false;
      return;
    }
    await shutdown();
  }

  Future<void> shutdown() async {
    _generation++;
    _playback = false;
    _lastAdult = false;
    _started = false;
    if (!_supported) return;
    await _invokeRaw('shutdown');
  }

  Future<void> setHideMature(bool v) async {
    _settingsLoaded = true;
    _hideMature = v;
    if (!_supported || !v) return;
    if (_playback && _lastAdult) await _invokeRaw('clear');
  }

  Future<void> update({
    required String title,
    required String state,
    required bool isListening,
    bool isPlaying = true,
    int currentTime = 0,
    int duration = 0,
    String? image,
    List<String>? thumbnails,
    bool isAdult = false,
  }) async {
    final gen = _generation;
    await _ensureSettings();
    if (gen != _generation) return;
    _playback = true;
    _lastAdult = isAdult;
    if (!_supported || !_enabled) return;
    if (_hideMature && isAdult) {
      await _invokeRaw('clear');
      return;
    }
    final now = DateTime.now().millisecondsSinceEpoch;
    var start = 0;
    var end = 0;
    if (isPlaying) {
      if (currentTime > 0) start = now - currentTime * 1000;
      if (duration > currentTime) end = now + (duration - currentTime) * 1000;
    }
    final text = _clip(state, 64);
    await _send(
      title: _clip(title, 128),
      state: isPlaying ? text : _clip('$text (Paused)', 64),
      image: resolveImage(image, thumbnails),
      type: isListening ? 2 : 3,
      start: start,
      end: end,
    );
  }

  Future<void> setIdle(String page) async {
    final gen = _generation;
    await _ensureSettings();
    if (gen != _generation) return;
    if (!_supported || !_enabled || _playback) return;
    final label = _pageLabels[page] ?? const (details: 'dango', state: 'Idle');
    final isListening =
        page == 'asmr' || page == 'home-asmr' || page == 'search-asmr';
    await _send(
      title: label.details,
      state: label.state,
      image: '',
      type: isListening ? 2 : 3,
      start: 0,
      end: 0,
    );
  }

  void startWebBridge() {
    if (!_supported || _bridge != null) return;
    _bridge = Timer.periodic(const Duration(seconds: 5), (_) => _pollWeb());
    unawaited(_pollWeb());
  }

  Future<void> _pollWeb() async {
    Map<String, dynamic>? data;
    try {
      data = await DangoApi.I.discordPresenceState();
    } catch (_) {
      return;
    }
    if (data == null) {
      if (_bridgeKey == null) return;
      _bridgeKey = null;
      if (_playback) await clear();
      return;
    }
    final page = data['page'];
    if (page != null) {
      if (WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed &&
          !webViewActive) {
        return;
      }
      final pageKey = 'page|${data['sessionId']}|$page';
      if (pageKey == _bridgeKey || _playback) return;
      _bridgeKey = pageKey;
      await setIdle('$page');
      return;
    }
    final key = [
      data['sessionId'],
      data['title'],
      data['state'],
      data['isPlaying'],
      data['isAdult'],
      data['currentTime'],
      data['duration'],
    ].join('|');
    if (key == _bridgeKey) return;
    _bridgeKey = key;
    await update(
      title: '${data['title'] ?? ''}',
      state: '${data['state'] ?? ''}',
      isListening: data['isListening'] == true,
      isPlaying: data['isPlaying'] == true,
      currentTime: (data['currentTime'] as num?)?.toInt() ?? 0,
      duration: (data['duration'] as num?)?.toInt() ?? 0,
      image: '${data['image'] ?? ''}',
      thumbnails: (data['thumbnails'] as List?)?.map((e) => '$e').toList(),
      isAdult: data['isAdult'] == true,
    );
  }

  Future<void> clear() async {
    _generation++;
    _playback = false;
    _lastAdult = false;
    if (!_supported) return;
    await _invokeRaw('clear');
  }

  Future<void> _send({
    required String title,
    required String state,
    required String image,
    required int type,
    required int start,
    required int end,
  }) async {
    if (!_started) {
      try {
        final ok = await _channel.invokeMethod<bool>('initialize', {
          'appId': _appId,
        });
        _started = ok == true;
      } catch (_) {
        _started = false;
      }
    }
    await _invokeRaw('update', {
      'title': title,
      'state': state,
      'image': image,
      'type': type,
      'start': start,
      'end': end,
    });
  }

  Future<void> _invokeRaw(String method, [Map<String, Object?>? args]) async {
    if (!_supported) return;
    try {
      await _channel.invokeMethod<void>(method, args);
    } catch (_) {}
  }

  static String _clip(String s, int max) =>
      s.length <= max ? s : s.substring(0, max);

  @visibleForTesting
  static String resolveImage(String? raw, List<String>? thumbnails) {
    final primary = _cleanThumb(raw ?? '');
    if (primary.isNotEmpty) return primary;
    for (final t in thumbnails ?? const <String>[]) {
      final c = _cleanThumb(t);
      if (c.isNotEmpty) return c;
    }
    return '';
  }

  static String _cleanThumb(String raw) {
    var thumb = raw;
    if (thumb.contains('/api/proxy') || thumb.contains('/api/image-proxy')) {
      final m = RegExp(r'url=([^&]+)').firstMatch(thumb);
      if (m != null) {
        try {
          thumb = Uri.decodeComponent(m.group(1)!);
        } catch (_) {
          return '';
        }
      }
    }
    if (!thumb.startsWith('https://')) return '';
    if (thumb.contains('localhost') || thumb.contains('127.0.0.1')) return '';
    if (_blockedDomains.any(thumb.contains)) return '';
    return thumb;
  }

  static const Map<String, ({String details, String state})> _pageLabels = {
    'home': (details: 'Home', state: 'Browsing anime'),
    'home-anime': (details: 'Home', state: 'Browsing anime'),
    'home-manga': (details: 'Home', state: 'Browsing manga'),
    'home-tv': (details: 'Home', state: 'Browsing movies & shows'),
    'home-asmr': (details: 'Home', state: 'Browsing ASMR works'),
    'search': (details: 'Search', state: 'Exploring titles...'),
    'search-anime': (details: 'Anime Search', state: 'Browsing titles'),
    'search-manga': (details: 'Manga Search', state: 'Browsing titles'),
    'search-tv': (details: 'TV Search', state: 'Browsing titles'),
    'search-asmr': (details: 'ASMR Search', state: 'Browsing titles'),
    'watchlist': (details: 'Watchlist', state: 'Reviewing the watchlist'),
    'tv-watchlist': (details: 'TV Watchlist', state: 'Reviewing the watchlist'),
    'reading-list': (
      details: 'Reading List',
      state: 'Reviewing the reading list',
    ),
    'listening-list': (
      details: 'Listening List',
      state: 'Reviewing the listening list',
    ),
    'anime': (details: 'Anime Info', state: 'Reading show details'),
    'insights': (details: 'Insights', state: 'Reviewing stats'),
    'settings': (details: 'Settings', state: 'Tweaking preferences'),
    'mal': (details: 'MAL Sync', state: 'Syncing with MyAnimeList'),
    'map': (details: 'Map', state: 'Exploring the global user map'),
    'asmr': (details: 'ASMR Info', state: 'Reading details'),
    'tv': (details: 'TV Info', state: 'Reading show details'),
    'manga': (details: 'Manga Info', state: 'Reading manga details'),
  };
}
