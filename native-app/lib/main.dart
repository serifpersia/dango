import 'dart:io';
import 'dart:ui' as ui;

import 'dart:async';

import 'package:fvp/fvp.dart' as fvp;
import 'package:material_ui/material_ui.dart';

import 'core/android_node_bridge.dart';
import 'core/api.dart';
import 'core/app_scope.dart';
import 'core/managed_server.dart';
import 'core/models.dart';
import 'core/page_presence.dart';
import 'core/refresh_bus.dart';
import 'core/smooth_scroll.dart';
import 'core/theme.dart';
import 'screens/home_screen.dart';
import 'screens/insights_screen.dart';
import 'screens/mature_screen.dart';
import 'screens/search_screen.dart';
import 'screens/server_gate.dart';
import 'screens/watchlist_screen.dart';
import 'screens/you_screen.dart';
import 'widgets/app_header.dart';
import 'widgets/update_prompt.dart';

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
  if (!Platform.isAndroid) {
    var stopping = false;
    Future<void> stopAndExit() async {
      if (stopping) return;
      stopping = true;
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

Future<void> ensureBackendStarted() async {
  await DangoApi.I.load();
  final managed = await AndroidNodeBridge.ensureStarted();
  if (managed != null) DangoApi.I.setBaseUrl(managed);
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
    await ManagedServer.stop(url: DangoApi.I.baseUrl);
  }
}

final dangoAppKey = GlobalKey<_DangoAppState>();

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
  bool matureConsent = false;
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
    final ctx = _navKey.currentContext;
    if (ctx == null) {
      await ManagedServer.stop(url: DangoApi.I.baseUrl);
      await AndroidNodeBridge.stop();
      exit(0);
    }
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
                  ? () {
                      Navigator.of(c, rootNavigator: true).pop();
                      Future<void>.delayed(
                        const Duration(milliseconds: 100),
                        () => exit(0),
                      );
                    }
                  : null,
              child: const Text('Close'),
            ),
          ],
        ),
      ),
    );
    await ManagedServer.stop(url: DangoApi.I.baseUrl);
    await AndroidNodeBridge.stop();
    done.value = true;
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
    final parsed = double.tryParse(scale ?? '');
    if (mounted) {
      setState(() {
        theme = DangoThemeX.fromId(id);
        uiScale = (parsed ?? 1.0).clamp(1.0, 3.0);
        matureConsent = mature == 'true';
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
    final value = next.clamp(1.0, 3.0);
    setState(() => uiScale = value);
    await DangoApi.I.setSetting('uiScale', value.toStringAsFixed(2));
  }

  Future<void> _setMatureConsent(bool next) async {
    setState(() => matureConsent = next);
  }

  @override
  Widget build(BuildContext context) => MaterialApp(
    navigatorKey: _navKey,
    navigatorObservers: [homeRouteObserver],
    title: 'dango',

    theme: theme.build(),
    builder: (context, child) {
      final mq = MediaQuery.of(context);
      final c = child ?? const SizedBox.shrink();
      if (uiScale == 1.0) return c;
      return MediaQuery(
        data: mq.copyWith(
          size: mq.size / uiScale,
          devicePixelRatio: mq.devicePixelRatio * uiScale,
          padding: mq.padding / uiScale,
          viewPadding: mq.viewPadding / uiScale,
          viewInsets: mq.viewInsets / uiScale,
        ),
        child: Align(
          alignment: Alignment.topLeft,
          child: Transform.scale(
            scale: uiScale,
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: mq.size.width / uiScale,
              height: mq.size.height / uiScale,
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
      matureConsent: matureConsent,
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
  final bool matureConsent;
  final ValueChanged<bool> onMatureConsentChanged;

  const RootScreen({
    super.key,
    required this.theme,
    required this.onThemeChanged,
    required this.uiScale,
    required this.onUiScaleChanged,
    required this.matureConsent,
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
      body: Center(child: CircularProgressIndicator()),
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
    BootPhase.profileGate => ProfileGateScreen(
      onDone: () => setState(() => phase = BootPhase.ready),
    ),
    BootPhase.ready => _AppShell(
      onApiError: _handleApiError,
      theme: widget.theme,
      onThemeChanged: widget.onThemeChanged,
      uiScale: widget.uiScale,
      onUiScaleChanged: widget.onUiScaleChanged,
      matureConsent: widget.matureConsent,
      onMatureConsentChanged: widget.onMatureConsentChanged,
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
  int index = 0;
  AppContentType contentType = AppContentType.anime;
  final _scaffoldKey = GlobalKey<ScaffoldState>();
  bool _headerVisible = true;
  bool _headerScrolled = false;
  bool _headerHovered = false;
  Timer? _hideTimer;
  double _lastScroll = 0;
  String _searchQuery = '';

  List<({String label, IconData icon, IconData selectedIcon})>
  get destinations => [
    (label: 'Home', icon: Icons.home_outlined, selectedIcon: Icons.home),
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
    (
      label: switch (contentType) {
        AppContentType.tv => 'TV Watchlist',
        AppContentType.asmr => 'Listening List',
        _ => 'Watchlist',
      },
      icon: Icons.bookmark_border,
      selectedIcon: Icons.bookmark,
    ),
    (label: 'You', icon: Icons.person_outline, selectedIcon: Icons.person),
  ];

  @override
  void initState() {
    super.initState();
    PagePresence.I.start();
    _loadContentType();
  }

  @override
  void didUpdateWidget(covariant _AppShell old) {
    super.didUpdateWidget(old);
    if (old.matureConsent != widget.matureConsent) {
      PagePresence.I.update(
        index: index,
        contentType: contentType,
        matureConsent: widget.matureConsent,
      );
    }
  }

  @override
  void dispose() {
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
    PagePresence.I.update(
      index: index,
      contentType: next,
      matureConsent: widget.matureConsent,
    );
  }

  void _setContentType(AppContentType next) {
    if (next == contentType) return;
    setState(() => contentType = next);
    DangoApi.I.setPref('content_type', next.name);
    PagePresence.I.update(
      index: index,
      contentType: next,
      matureConsent: widget.matureConsent,
    );
  }

  void _setIndex(int i) {
    if (i == index) return;
    setState(() => index = i);
    PagePresence.I.update(
      index: i,
      contentType: contentType,
      matureConsent: widget.matureConsent,
    );
  }

  @override
  Widget build(BuildContext context) {
    final dest = destinations;
    if (index >= dest.length) index = dest.length - 1;
    final topPadPx = 64.0 + MediaQuery.viewPaddingOf(context).top;
    Widget topPad(Widget child) => Padding(
      padding: EdgeInsets.only(top: topPadPx),
      child: child,
    );
    final pages = <Widget>[
      const SmoothScrollScope(key: ValueKey('home'), child: HomeScreen()),
      SmoothScrollScope(
        key: const ValueKey('search'),
        child: topPad(const SearchScreen()),
      ),
      if (contentType == AppContentType.anime)
        SmoothScrollScope(
          key: const ValueKey('insights'),
          child: topPad(const InsightsScreen()),
        ),
      if (widget.matureConsent)
        SmoothScrollScope(
          key: const ValueKey('mature'),
          child: topPad(const MatureScreen()),
        ),
      SmoothScrollScope(
        key: const ValueKey('watchlist'),
        child: topPad(const WatchlistScreen()),
      ),
      SmoothScrollScope(
        key: const ValueKey('you'),
        child: topPad(
          YouScreen(
            theme: widget.theme,
            onThemeChanged: widget.onThemeChanged,
            uiScale: widget.uiScale,
            onUiScaleChanged: widget.onUiScaleChanged,
            matureConsent: widget.matureConsent,
            onMatureConsentChanged: widget.onMatureConsentChanged,
          ),
        ),
      ),
    ];
    return AppContentScope(
      contentType: contentType,
      setContentType: _setContentType,
      searchQuery: _searchQuery,
      setSearchQuery: (q) => setState(() => _searchQuery = q),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final wide = constraints.maxWidth >= 900;
          final landscape = constraints.maxHeight < constraints.maxWidth;
          final navDest = [
            for (var i = 0; i < dest.length; i++)
              if (dest[i].label != 'Mature') i,
          ];
          final navIndex = navDest.indexOf(index);
          final body = NotificationListener<ScrollNotification>(
            onNotification: _onScroll,
            child: _FadeIndexedStack(index: index, children: pages),
          );
          return Scaffold(
            key: _scaffoldKey,
            drawer: AppDrawer(
              destinations: dest,
              index: index,
              onSelected: _setIndex,
              onQuit: DangoApp.requestExit,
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
                      _setIndex(1);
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
                              MediaQuery.sizeOf(context).width < 420 &&
                                  (dest[i].label == 'TV Watchlist' ||
                                      dest[i].label == 'Listening List')
                              ? 'List'
                              : dest[i].label,
                        ),
                    ],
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
