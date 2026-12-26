import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import 'api.dart';
import 'app_scope.dart';
import 'discord_presence.dart';

class PagePresence {
  static final PagePresence I = PagePresence._();
  PagePresence._();

  late final String sessionId =
      'native-${DateTime.now().millisecondsSinceEpoch}-${math.Random().nextInt(0x7fffffff)}';
  Timer? _heartbeat;
  String _page = 'home-anime';
  bool _started = false;

  void start() {
    if (_started) return;
    _started = true;
    DiscordPresence.I.startWebBridge();
    _heartbeat = Timer.periodic(const Duration(seconds: 15), (_) => _beat());
    refresh();
  }

  void stop() {
    _heartbeat?.cancel();
    _heartbeat = null;
    _started = false;
  }

  void update({required String pageId, required AppContentType contentType}) {
    final page = pageFor(pageId, contentType);
    if (page == _page) return;
    _page = page;
    refresh();
  }

  void refresh() {
    DangoApi.I
        .discordPageStatus(page: _page, sessionId: sessionId)
        .catchError((_) {});
    _beat();
  }

  void sendBye() {
    DangoApi.I.discordHeartbeat(sessionId, bye: true).catchError((_) {});
  }

  void _beat() {
    DangoApi.I.discordHeartbeat(sessionId).catchError((_) {});
    final discord = DiscordPresence.I;
    if (WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed &&
        !discord.webViewActive) {
      unawaited(discord.setIdle(_page));
    }
  }

  static String pageFor(String pageId, AppContentType contentType) {
    return switch (pageId) {
      'home' => 'home-${contentType.name}',
      'watchlist' => switch (contentType) {
        AppContentType.anime => 'watchlist',
        AppContentType.tv => 'tv-watchlist',
        AppContentType.manga => 'reading-list',
        AppContentType.asmr => 'listening-list',
      },
      'music' => 'music',
      'search' => 'search-${contentType.name}',
      'insights' => 'insights',
      'mature' => 'search-anime',
      'you' => 'settings',
      _ => 'home-${contentType.name}',
    };
  }
}
