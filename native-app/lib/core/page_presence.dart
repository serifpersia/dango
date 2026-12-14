import 'dart:async';
import 'dart:math' as math;

import 'api.dart';
import 'app_scope.dart';

class PagePresence {
  static final PagePresence I = PagePresence._();
  PagePresence._();

  late final String sessionId =
      'native-${DateTime.now().millisecondsSinceEpoch}-${math.Random().nextInt(0x7fffffff)}';
  Timer? _heartbeat;
  String _page = 'home-anime';
  bool _matureConsent = false;
  bool _started = false;

  void start() {
    if (_started) return;
    _started = true;
    _heartbeat = Timer.periodic(const Duration(seconds: 15), (_) => _beat());
    refresh();
  }

  void stop() {
    _heartbeat?.cancel();
    _heartbeat = null;
    _started = false;
  }

  void update({
    required int index,
    required AppContentType contentType,
    bool matureConsent = false,
  }) {
    _matureConsent = matureConsent;
    final page = _pageFor(index, contentType);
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
  }

  String _pageFor(int index, AppContentType contentType) {
    if (index == 0) return 'home-${contentType.name}';
    if (index == 1) {
      return switch (contentType) {
        AppContentType.anime => 'search-anime',
        AppContentType.asmr => 'search-asmr',
        AppContentType.tv => 'search-tv',
        AppContentType.manga => 'search-manga',
      };
    }
    final listPage = switch (contentType) {
      AppContentType.tv => 'tv-watchlist',
      AppContentType.manga => 'reading-list',
      _ => 'listening-list',
    };
    if (contentType == AppContentType.anime) {
      if (index == 2) return 'insights';
      if (_matureConsent) {
        if (index == 3) return 'search-anime';
        if (index == 4) return 'watchlist';
        if (index == 5) return 'settings';
      } else {
        if (index == 3) return 'watchlist';
        if (index == 4) return 'settings';
      }
    } else {
      if (_matureConsent) {
        if (index == 2) return 'search-anime';
        if (index == 3) return listPage;
        if (index == 4) return 'settings';
      } else {
        if (index == 2) return listPage;
        if (index == 3) return 'settings';
      }
    }
    return 'home-${contentType.name}';
  }
}
