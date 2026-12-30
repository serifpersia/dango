import 'dart:io';
import 'dart:ui' as ui;

import 'dart:async';

import 'package:flutter/services.dart';
import 'package:fvp/fvp.dart' as fvp;
import 'package:material_ui/material_ui.dart';
import 'package:window_manager/window_manager.dart';

import 'core/android_node_bridge.dart';
import 'core/api.dart';
import 'core/breakpoints.dart';
import 'core/app_scope.dart';
import 'core/discord_presence.dart';
import 'core/managed_server.dart';
import 'core/models.dart';
import 'core/page_presence.dart';
import 'core/refresh_bus.dart';
import 'core/theme.dart';
import 'core/ui_mode.dart';
import 'screens/home_screen.dart';
import 'screens/insights_screen.dart';
import 'screens/mature_screen.dart';
import 'screens/music_screen.dart';
import 'screens/search_screen.dart';
import 'screens/server_gate.dart';
import 'screens/watchlist_screen.dart';
import 'screens/web_ui_screen.dart';
import 'screens/you_screen.dart';
import 'widgets/app_header.dart';
import 'widgets/update_prompt.dart';

bool get _isDesktop =>
    Platform.isWindows || Platform.isLinux || Platform.isMacOS;

const _windowSizeKey = 'window_size';

Future<void> _restoreWindowSize() async {
  try {
    final raw = await DangoApi.I.getPref(_windowSizeKey);
    if (raw == null) return;
    final window = WindowManager.instance.getCurrent();
    if (window == null) return;
    if (raw == 'max') {
      window.maximize();
      return;
    }
    final v = raw.split(',').map(double.tryParse).toList();
    if (v.length != 2 || v.contains(null)) return;
    window.setSize(Size(v[0]!, v[1]!).toNative(), false);
  } catch (_) {}
}

Future<void> _saveWindowSize() async {
  if (!_isDesktop) return;
  try {
    final window = WindowManager.instance.getCurrent();
    if (window == null) return;
    if (window.isMaximized) {
      await DangoApi.I.setPref(_windowSizeKey, 'max');
      return;
    }
    final size = window.size.toSize();
    await DangoApi.I.setPref(_windowSizeKey, '${size.width},${size.height}');
  } catch (_) {}
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  FlutterError.onError = (details) => FlutterError.presentError(details);
  ErrorWidget.builder = (details) => Material(
    child: Center(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Text(
          'Something went wrong: ${details.exceptionAsString()}',
          textAlign: TextAlign.center,
        ),
      ),
    ),
  );
  PaintingBinding.instance.imageCache
    ..maximumSize = 2000
    ..maximumSizeBytes = Platform.isAndroid || Platform.isIOS
        ? 128 << 20
        : 256 << 20;
  fvp.registerWith();
  WidgetsBinding.instance.addObserver(_DangoLifecycleObserver());
  if (_isDesktop) {
    WindowManager.instance.getCurrent()?.minimumSize = const Size(
      360,
      480,
    ).toNative();
    await _restoreWindowSize();
  }
  if (!Platform.isAndroid) {
    var stopping = false;
    Future<void> stopAndExit() async {
      if (stopping) return;
      stopping = true;
      await _saveWindowSize();
      await ManagedServer.stop(url: DangoApi.I.baseUrl);
      exit(0);
    }

    ProcessSignal.sigint.watch().listen((_) => stopAndExit());
    if (!Platform.isWindows) {
      ProcessSignal.sigterm.watch().listen((_) => stopAndExit());
    }
  }
  runApp(DangoApp(key: dangoAppKey));
}

Future<void>? _backendStart;

Future<void> ensureBackendStarted() {
  return _backendStart ??= _startBackend().whenComplete(
    () => _backendStart = null,
  );
}

Future<void> _startBackend() async {
  await DangoApi.I.load();
  final managed = await AndroidNodeBridge.ensureStarted();
  if (managed != null) DangoApi.I.setBaseUrl(managed);
}

Future<void> _stopBackend() async {
  if (Platform.isAndroid) {
    await AndroidNodeBridge.stop();
  } else {
    await ManagedServer.stop(url: DangoApi.I.baseUrl);
  }
}

class _DangoLifecycleObserver with WidgetsBindingObserver {
  bool _stopping = false;
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) async {
    if (state == AppLifecycleState.hidden ||
        state == AppLifecycleState.paused) {
      PagePresence.I.sendBye();
    }
    if (state == AppLifecycleState.resumed) {
      PagePresence.I.refresh();
      bumpLibraryRevision();
    }
    if (state != AppLifecycleState.detached || _stopping) return;
    _stopping = true;
    PagePresence.I.stop();
    await DiscordPresence.I.shutdown();
    await _saveWindowSize();
    await _stopBackend();
  }
}

final dangoAppKey = GlobalKey<_DangoAppState>();
final ValueNotifier<bool> matureConsentNotifier = ValueNotifier<bool>(false);

class DangoApp extends StatefulWidget {
  const DangoApp({super.key});

  static Future<void> requestExit() async {
    final s = dangoAppKey.currentState;
    if (s != null) await s._requestExit();
  }

  @override
  State<DangoApp> createState() => _DangoAppState();
}

class _DangoAppState extends State<DangoApp> with WidgetsBindingObserver {
  DangoTheme theme = DangoTheme.taro;
  double uiScale = 1.0;
  final _navKey = GlobalKey<NavigatorState>();
  bool _exitInProgress = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _boot();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  Future<void> _requestExit() async {
    if (_exitInProgress) return;
    _exitInProgress = true;
    PagePresence.I.stop();
    final ctx = _navKey.currentContext;
    if (ctx == null) {
      await DiscordPresence.I.shutdown();
      await _stopBackend();
      await _exitProcess();
      return;
    }
    final shutdown = DiscordPresence.I.shutdown();
    final done = ValueNotifier<bool>(false);
    showDialog<void>(
      context: ctx,
      barrierDismissible: false,
      builder: (_) => ValueListenableBuilder<bool>(
        valueListenable: done,
        builder: (c, v, _) => AlertDialog(
          title: const Text('Shutting down'),
          content: Row(
            children: [
              if (!v)
                const SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              else
                const Icon(Icons.check_circle, color: Colors.green),
              const SizedBox(width: 12),
              Expanded(
                child: Text(v ? 'Server stopped.' : 'Stopping server...'),
              ),
            ],
          ),
          actions: [
            FilledButton(
              onPressed: v
                  ? () async {
                      Navigator.of(c, rootNavigator: true).pop();
                      await Future<void>.delayed(
                        const Duration(milliseconds: 100),
                      );
                      await _exitProcess();
                    }
                  : null,
              child: const Text('Close'),
            ),
          ],
        ),
      ),
    );
    await shutdown;
    await _saveWindowSize();
    await _stopBackend();
    done.value = true;
  }

  Future<void> _exitProcess() async {
    if (Platform.isAndroid) {
      await AndroidNodeBridge.quit();
      return;
    }
    exit(0);
  }

  @override
  Future<ui.AppExitResponse> didRequestAppExit() async {
    if (_exitInProgress) return ui.AppExitResponse.cancel;
    await _requestExit();
    return ui.AppExitResponse.cancel;
  }

  Future<void> _boot() async {
    await ensureBackendStarted();
    final id = await DangoApi.I.getSetting('theme').catchError((_) => null);
    final scale = await DangoApi.I
        .getSetting('uiScale')
        .catchError((_) => null);
    final mature = await DangoApi.I
        .getPref('agreedToViewMature')
        .catchError((_) => null);
    final titlePref = await DangoApi.I
        .getSetting('titlePreference')
        .catchError((_) => null);
    TitlePrefs.current = TitlePrefs.parse(titlePref);
    matureConsentNotifier.value = mature == 'true';
    final parsed = double.tryParse(scale ?? '');
    if (mounted) {
      setState(() {
        theme = DangoThemeX.fromId(id);
        uiScale = (parsed ?? 1.0).clamp(1.0, 3.0);
      });
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final ctx = _navKey.currentContext;
        if (ctx != null) maybeShowUpdatePrompt(ctx);
      });
    }
  }

  Future<void> _setTheme(DangoTheme next) async {
    setState(() => theme = next);
    await DangoApi.I.setSetting('theme', next.id);
  }

  Future<void> _setUiScale(double next) async {
    final view = View.of(context);
    final maxScale = Breakpoints.maxUiScale(
      view.physicalSize / view.devicePixelRatio,
    );
    final value = next > maxScale ? 1.0 : next.clamp(1.0, 3.0);
    setState(() => uiScale = value);
    await DangoApi.I.setSetting('uiScale', value.toStringAsFixed(2));
  }

  Future<void> _setMatureConsent(bool next) async {
    matureConsentNotifier.value = next;
  }

  @override
  Widget build(BuildContext context) => MaterialApp(
    navigatorKey: _navKey,
    navigatorObservers: [homeRouteObserver],
    title: 'dango',

    theme: theme.build(),
    scrollBehavior: const MaterialScrollBehavior().copyWith(
      dragDevices: {
        ui.PointerDeviceKind.touch,
        ui.PointerDeviceKind.mouse,
        ui.PointerDeviceKind.trackpad,
        ui.PointerDeviceKind.stylus,
        ui.PointerDeviceKind.invertedStylus,
      },
    ),
    builder: (context, child) {
      final mq = MediaQuery.of(context);
      final c = child ?? const SizedBox.shrink();
      final scale = uiScale > Breakpoints.maxUiScale(mq.size) ? 1.0 : uiScale;
      if (scale == 1.0) return c;
      return MediaQuery(
        data: mq.copyWith(
          size: mq.size / scale,
          devicePixelRatio: mq.devicePixelRatio * scale,
          padding: mq.padding / scale,
          viewPadding: mq.viewPadding / scale,
          viewInsets: mq.viewInsets / scale,
        ),
        child: Align(
          alignment: Alignment.topLeft,
          child: Transform.scale(
            scale: scale,
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: mq.size.width / scale,
              height: mq.size.height / scale,
              child: c,
            ),
          ),
        ),
      );
    },
    home: RootScreen(
      theme: theme,
      onThemeChanged: _setTheme,
      uiScale: uiScale,
      onUiScaleChanged: _setUiScale,
      onMatureConsentChanged: _setMatureConsent,
    ),
  );
}

enum BootPhase { loading, offline, lanGate, profileGate, ready }

class RootScreen extends StatefulWidget {
  final DangoTheme theme;
  final ValueChanged<DangoTheme> onThemeChanged;
  final double uiScale;
  final ValueChanged<double> onUiScaleChanged;
  final ValueChanged<bool> onMatureConsentChanged;

  const RootScreen({
    super.key,
    required this.theme,
    required this.onThemeChanged,
    required this.uiScale,
    required this.onUiScaleChanged,
    required this.onMatureConsentChanged,
  });

  @override
  State<RootScreen> createState() => _RootScreenState();
}

class _RootScreenState extends State<RootScreen> {
  BootPhase phase = BootPhase.loading;
  String? offlineMessage;

  @override
  void initState() {
    super.initState();
    _boot();
  }

  Future<void> _boot() async {
    setState(() => phase = BootPhase.loading);
    await ensureBackendStarted();
    if (DangoApi.I.baseUrl == null) {
      setState(() {
        phase = BootPhase.offline;
        offlineMessage = 'Local server unavailable';
      });
      return;
    }
    await _connect();
  }

  Future<void> _connect() async {
    try {
      await DangoApi.I.health();
    } catch (_) {
      setState(() {
        phase = BootPhase.offline;
        offlineMessage = 'Server unreachable at ${DangoApi.I.baseUrl}';
      });
      return;
    }
    try {
      final status = await DangoApi.I.appStatus();
      if (status['hasPassword'] == true && status['isAuthenticated'] != true) {
        setState(() => phase = BootPhase.lanGate);
        return;
      }
      await _checkProfile();
    } on ApiException catch (e) {
      if (e.isLanAuth) {
        setState(() => phase = BootPhase.lanGate);
      } else if (e.isProfileAuth) {
        setState(() => phase = BootPhase.profileGate);
      } else {
        setState(() {
          phase = BootPhase.offline;
          offlineMessage = e.message;
        });
      }
    } catch (e) {
      setState(() {
        phase = BootPhase.offline;
        offlineMessage = '$e';
      });
    }
  }

  Future<void> _onProfileReady() async {
    final mature = await DangoApi.I
        .getPref('agreedToViewMature')
        .catchError((_) => null);
    matureConsentNotifier.value = mature == 'true';
    if (mounted) setState(() => phase = BootPhase.ready);
  }

  Future<void> _checkProfile() async {
    try {
      await DangoApi.I.continueWatching(limit: 1);
      if (!mounted) return;
      setState(() => phase = BootPhase.ready);
    } on ApiException catch (e) {
      if (e.isLanAuth) {
        setState(() => phase = BootPhase.lanGate);
      } else if (e.isProfileAuth) {
        setState(() => phase = BootPhase.profileGate);
      } else {
        setState(() => phase = BootPhase.ready);
      }
    } catch (_) {
      if (mounted) setState(() => phase = BootPhase.ready);
    }
  }

  Future<void> _handleApiError(ApiException e) async {
    if (e.isLanAuth) {
      setState(() => phase = BootPhase.lanGate);
    } else if (e.isProfileAuth) {
      setState(() => phase = BootPhase.profileGate);
    }
  }

  @override
  Widget build(BuildContext context) => switch (phase) {
    BootPhase.loading => const Scaffold(
      body: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            DangoLogo(height: 64),
            SizedBox(height: 24),
            SizedBox(
              width: 22,
              height: 22,
              child: CircularProgressIndicator(strokeWidth: 2.5),
            ),
          ],
        ),
      ),
    ),
    BootPhase.offline => Scaffold(
      body: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.wifi_off, size: 48),
            const SizedBox(height: 12),
            Text(offlineMessage ?? 'Server unreachable'),
            const SizedBox(height: 16),
            FilledButton.tonal(onPressed: _boot, child: const Text('Retry')),
          ],
        ),
      ),
    ),
    BootPhase.lanGate => LanGateScreen(onUnlocked: _checkProfile),
    BootPhase.profileGate => ProfileGateScreen(onDone: _onProfileReady),
    BootPhase.ready => ValueListenableBuilder<bool>(
      valueListenable: matureConsentNotifier,
      builder: (_, matureConsent, _) => _AppShell(
        onApiError: _handleApiError,
        theme: widget.theme,
        onThemeChanged: widget.onThemeChanged,
        uiScale: widget.uiScale,
        onUiScaleChanged: widget.onUiScaleChanged,
        matureConsent: matureConsent,
        onMatureConsentChanged: widget.onMatureConsentChanged,
      ),
    ),
  };
}

class _AppShell extends StatefulWidget {
  final void Function(ApiException e) onApiError;
  final DangoTheme theme;
  final ValueChanged<DangoTheme> onThemeChanged;
  final double uiScale;
  final ValueChanged<double> onUiScaleChanged;
  final bool matureConsent;
  final ValueChanged<bool> onMatureConsentChanged;

  const _AppShell({
    required this.onApiError,
    required this.theme,
    required this.onThemeChanged,
    required this.uiScale,
    required this.onUiScaleChanged,
    required this.matureConsent,
    required this.onMatureConsentChanged,
  });

  @override
  State<_AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<_AppShell> {
  String _pageId = 'home';

  int get index {
    final i = _pageIds.indexOf(_pageId);
    return i < 0 ? 0 : i;
  }

  AppContentType contentType = AppContentType.anime;
  final _scaffoldKey = GlobalKey<ScaffoldState>();
  bool _headerVisible = true;
  bool _headerScrolled = false;
  bool _headerHovered = false;
  Timer? _hideTimer;
  double _lastScroll = 0;
  String _searchQuery = '';
  final Set<String> _visited = {'home'};
  bool _webMode = false;

  List<String> get _pageIds => [
    'home',
    'watchlist',
    'music',
    'search',
    if (contentType == AppContentType.anime) 'insights',
    if (widget.matureConsent) 'mature',
    'you',
  ];

  List<({String label, IconData icon, IconData selectedIcon})>
  get destinations => [
    (label: 'Home', icon: Icons.home_outlined, selectedIcon: Icons.home),
    (
      label: switch (contentType) {
        AppContentType.tv => 'TV Watchlist',
        AppContentType.asmr => 'Listening List',
        AppContentType.manga => 'Reading List',
        _ => 'Watchlist',
      },
      icon: Icons.bookmark_border,
      selectedIcon: Icons.bookmark,
    ),
    (
      label: 'Music',
      icon: Icons.library_music_outlined,
      selectedIcon: Icons.library_music,
    ),
    (label: 'Search', icon: Icons.search, selectedIcon: Icons.search),
    if (contentType == AppContentType.anime)
      (
        label: 'Insights',
        icon: Icons.insights_outlined,
        selectedIcon: Icons.insights,
      ),
    if (widget.matureConsent)
      (
        label: 'Mature',
        icon: Icons.local_fire_department_outlined,
        selectedIcon: Icons.local_fire_department,
      ),
    (label: 'You', icon: Icons.person_outline, selectedIcon: Icons.person),
  ];

  @override
  void initState() {
    super.initState();
    PagePresence.I.start();
    MusicScreen.launchRequest.addListener(_onMusicLaunch);
    _loadContentType();
    _loadTitlePreference();
    _loadUiMode();
  }

  void _onMusicLaunch() {
    if (MusicScreen.launchRequest.value == null) return;
    final i = _pageIds.indexOf('music');
    if (i >= 0 && _pageId != 'music') _setIndex(i);
  }

  void _openTrackers() {
    YouScreen.openTrackers();
    final i = _pageIds.indexOf('you');
    if (i >= 0 && _pageId != 'you') _setIndex(i);
  }

  Future<void> _loadTitlePreference() async {
    final saved = await DangoApi.I
        .getSetting('titlePreference')
        .catchError((_) => null);
    if (!mounted) return;
    TitlePrefs.current = TitlePrefs.parse(saved);
    setState(() {});
  }

  Future<void> _loadUiMode() async {
    final saved = await DangoApi.I.getPref(uiModeKey);
    final web = saved == 'web' && canEmbedWebUi;
    DiscordPresence.I.webViewActive = web;
    if (web && mounted) {
      setState(() => _webMode = true);
    }
  }

  Future<void> _setWebMode(bool web) async {
    await DangoApi.I.setPref(uiModeKey, web ? 'web' : 'native');
    DiscordPresence.I.webViewActive = web;
    if (mounted) setState(() => _webMode = web);
  }

  @override
  void didUpdateWidget(covariant _AppShell old) {
    super.didUpdateWidget(old);
    if (old.matureConsent != widget.matureConsent) {
      PagePresence.I.update(pageId: _pageIds[index], contentType: contentType);
    }
  }

  @override
  void dispose() {
    MusicScreen.launchRequest.removeListener(_onMusicLaunch);
    _hideTimer?.cancel();
    PagePresence.I.stop();
    super.dispose();
  }

  void _onHeaderHover(bool h) {
    _headerHovered = h;
    if (h) {
      _hideTimer?.cancel();
      if (!_headerVisible) setState(() => _headerVisible = true);
    } else if (_headerScrolled) {
      _scheduleHide();
    }
  }

  bool _headerFocus = false;

  void _onHeaderFocus(bool f) {
    _headerFocus = f;
    if (f) {
      _hideTimer?.cancel();
      if (!_headerVisible) setState(() => _headerVisible = true);
    } else if (_headerScrolled) {
      _scheduleHide();
    }
  }

  void _scheduleHide() {
    _hideTimer?.cancel();
    final ctx = _scaffoldKey.currentContext;
    if (ctx != null && MediaQuery.sizeOf(ctx).width >= Breakpoints.desktop) {
      return;
    }
    _hideTimer = Timer(const Duration(milliseconds: 2500), () {
      if (!mounted || _headerHovered || _headerFocus) return;
      if (_headerScrolled) setState(() => _headerVisible = false);
    });
  }

  bool _onScroll(ScrollNotification n) {
    if (n is! ScrollUpdateNotification || n.metrics.axis != Axis.vertical) {
      return false;
    }
    final p = n.metrics.pixels;
    final d = p - _lastScroll;
    _lastScroll = p;
    if (p <= 10) {
      _hideTimer?.cancel();
      if (!_headerVisible || _headerScrolled) {
        setState(() {
          _headerVisible = true;
          _headerScrolled = false;
        });
      }
    } else if (d > 2) {
      if (!_headerScrolled) {
        setState(() => _headerScrolled = true);
      }
      _scheduleHide();
    } else if (d < -2) {
      _hideTimer?.cancel();
      if (!_headerVisible || !_headerScrolled) {
        setState(() {
          _headerVisible = true;
          _headerScrolled = true;
        });
      }
    }
    return false;
  }

  Future<void> _loadContentType() async {
    final saved = await DangoApi.I.getPref('content_type');
    if (!mounted) return;
    var next = contentType;
    if (saved != null) {
      for (final v in AppContentType.values) {
        if (v.name == saved) {
          next = v;
          break;
        }
      }
    }
    setState(() => contentType = next);
    PagePresence.I.update(pageId: _pageIds[index], contentType: next);
  }

  void _setContentType(AppContentType next) {
    if (next == contentType) return;
    setState(() => contentType = next);
    DangoApi.I.setPref('content_type', next.name);
    PagePresence.I.update(pageId: _pageIds[index], contentType: next);
  }

  void _closeOverlays() {
    if (_scaffoldKey.currentState?.isDrawerOpen ?? false) {
      Navigator.of(context).pop();
    }
  }

  void _setIndex(int i) {
    final ids = _pageIds;
    if (i < 0 || i >= ids.length) return;
    final next = ids[i];
    if (next == _pageId) return;
    _pageId = next;
    _visited.add(next);
    _lastScroll = 0;
    setState(() {});
    PagePresence.I.update(pageId: next, contentType: contentType);
  }

  @override
  Widget build(BuildContext context) {
    if (_webMode) return WebUiScreen(onExit: () => _setWebMode(false));
    final dest = destinations;
    final topPadPx = 64.0 + MediaQuery.viewPaddingOf(context).top;
    Widget topPad(Widget child) => Padding(
      padding: EdgeInsets.only(top: topPadPx),
      child: child,
    );
    final pages = <Widget>[
      const HomeScreen(key: ValueKey('home')),
      topPad(const WatchlistScreen(key: ValueKey('watchlist'))),
      topPad(const MusicScreen(key: ValueKey('music'))),
      topPad(const SearchScreen(key: ValueKey('search'))),
      if (contentType == AppContentType.anime)
        topPad(const InsightsScreen(key: ValueKey('insights'))),
      if (widget.matureConsent)
        topPad(const MatureScreen(key: ValueKey('mature'))),
      topPad(
        YouScreen(
          key: const ValueKey('you'),
          theme: widget.theme,
          onThemeChanged: widget.onThemeChanged,
          uiScale: widget.uiScale,
          onUiScaleChanged: widget.onUiScaleChanged,
          matureConsent: widget.matureConsent,
          onMatureConsentChanged: widget.onMatureConsentChanged,
          onOpenWebUi: () => _setWebMode(true),
        ),
      ),
    ];
    final ids = _pageIds;
    final gatedPages = <Widget>[
      for (var i = 0; i < pages.length; i++)
        _visited.contains(ids[i]) ? pages[i] : const SizedBox.shrink(),
    ];
    return AppContentScope(
      contentType: contentType,
      setContentType: _setContentType,
      searchQuery: _searchQuery,
      setSearchQuery: (q) => setState(() => _searchQuery = q),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final wide = constraints.maxWidth >= Breakpoints.desktop;
          final landscape = constraints.maxHeight < constraints.maxWidth;
          final navDest = [
            for (var i = 0; i < dest.length; i++)
              if (dest[i].label != 'Mature' && dest[i].label != 'Music') i,
          ];
          final navIndex = navDest.indexOf(index);
          final body = NotificationListener<ScrollNotification>(
            onNotification: _onScroll,
            child: _FadeIndexedStack(index: index, children: gatedPages),
          );
          return CallbackShortcuts(
            bindings: {
              const SingleActivator(
                LogicalKeyboardKey.keyF,
                control: true,
              ): () =>
                  _setIndex(_pageIds.indexOf('search')),
              const SingleActivator(LogicalKeyboardKey.keyF, meta: true): () =>
                  _setIndex(_pageIds.indexOf('search')),
              const SingleActivator(LogicalKeyboardKey.escape): _closeOverlays,
            },
            child: Focus(
              autofocus: true,
              child: Scaffold(
                key: _scaffoldKey,
                drawer: AppDrawer(
                  destinations: dest,
                  index: index,
                  onSelected: _setIndex,
                  onQuit: DangoApp.requestExit,
                  onOpenTrackers:
                      contentType == AppContentType.anime ||
                          contentType == AppContentType.manga
                      ? _openTrackers
                      : null,
                  contentType: contentType,
                  onContentTypeChanged: _setContentType,
                ),
                body: Stack(
                  children: [
                    Positioned.fill(child: body),
                    Positioned(
                      top: 0,
                      left: 0,
                      right: 0,
                      child: AppHeader(
                        visible: _headerVisible,
                        scrolled: _headerScrolled,
                        onMenu: () => _scaffoldKey.currentState?.openDrawer(),
                        onHover: _onHeaderHover,
                        onFocusChange: _onHeaderFocus,
                        onSeeAllSearch: (q) {
                          AppContentScope.of(context).setSearchQuery(q);
                          _setIndex(_pageIds.indexOf('search'));
                        },
                        onOpenProfile: () {
                          final i = dest.indexWhere((d) => d.label == 'You');
                          if (i >= 0) _setIndex(i);
                        },
                        index: index,
                        destinations: dest,
                        onNavigate: _setIndex,
                      ),
                    ),
                  ],
                ),
                bottomNavigationBar: wide
                    ? null
                    : NavigationBar(
                        selectedIndex: navIndex < 0 ? 0 : navIndex,
                        onDestinationSelected: (i) => _setIndex(navDest[i]),
                        height: landscape ? 56 : null,
                        labelBehavior: landscape
                            ? NavigationDestinationLabelBehavior.alwaysHide
                            : null,
                        destinations: [
                          for (final i in navDest)
                            NavigationDestination(
                              icon: Icon(dest[i].icon),
                              selectedIcon: Icon(dest[i].selectedIcon),
                              label:
                                  MediaQuery.sizeOf(context).width <
                                          Breakpoints.phone &&
                                      (dest[i].label == 'TV Watchlist' ||
                                          dest[i].label == 'Listening List')
                                  ? 'List'
                                  : dest[i].label,
                            ),
                        ],
                      ),
              ),
            ),
          );
        },
      ),
    );
  }
}

class _FadeIndexedStack extends StatefulWidget {
  final int index;
  final List<Widget> children;

  const _FadeIndexedStack({required this.index, required this.children});

  @override
  State<_FadeIndexedStack> createState() => _FadeIndexedStackState();
}

class _FadeIndexedStackState extends State<_FadeIndexedStack>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 200),
    value: 1,
  );
  late final Animation<double> _fade = CurvedAnimation(
    parent: _ctrl,
    curve: Curves.easeOutCubic,
  );
  late final Animation<Offset> _slide = Tween<Offset>(
    begin: const Offset(0, 0.015),
    end: Offset.zero,
  ).animate(_fade);

  @override
  void didUpdateWidget(_FadeIndexedStack old) {
    super.didUpdateWidget(old);
    if (old.index != widget.index) {
      _ctrl.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.expand,
      children: [
        for (var i = 0; i < widget.children.length; i++)
          Offstage(
            offstage: i != widget.index,
            child: TickerMode(
              enabled: i == widget.index,
              child: FadeTransition(
                opacity: i == widget.index
                    ? _fade
                    : const AlwaysStoppedAnimation<double>(1),
                child: SlideTransition(
                  position: i == widget.index
                      ? _slide
                      : const AlwaysStoppedAnimation<Offset>(Offset.zero),
                  child: widget.children[i],
                ),
              ),
            ),
          ),
      ],
    );
  }
}
