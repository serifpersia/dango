import 'package:material_ui/material_ui.dart';

import '../core/api.dart';
import '../core/app_scope.dart';
import '../core/models.dart';
import '../widgets/common.dart';
import 'asmr_home_view.dart';
import 'tv_home_view.dart';

final RouteObserver<PageRoute<dynamic>> homeRouteObserver =
    RouteObserver<PageRoute<dynamic>>();

enum _Tab { latest, season, trending, week }

const _formatOptions = {
  'TV': 'TV',
  'ONA': 'ONA',
  'OVA': 'OVA',
  'MOVIE': 'Movie',
  'ALL': 'All',
};

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> with RouteAware {
  AppContentType? _ct;
  _Tab tab = _Tab.latest;
  Route<dynamic>? _subscribedRoute;
  bool _tabRestored = false;

  List<ContinueItem> continueItems = const [];
  List<ContinueItem> tvContinueItems = const [];
  List<Show> browseItems = const [];
  List<Show> thisWeekItems = const [];
  String? continueError;
  String? weekError;
  bool browseLoading = true;
  String? browseError;

  String latestFormat = 'TV';
  String seasonFormat = 'TV';
  int seasonPage = 1;
  bool seasonHasNext = false;
  String trendingSort = 'TRENDING_DESC';

  List<Show> scheduleItems = const [];
  bool scheduleLoading = true;
  String? scheduleError;
  String scheduleFormat = 'TV';
  late DateTime scheduleDate = _today();

  final _dayController = ScrollController();
  int _tvRefresh = 0;

  static DateTime _today() {
    final now = DateTime.now();
    return DateTime(now.year, now.month, now.day);
  }

  static String _dateString(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  List<DateTime> get _days => [
    for (var i = -6; i <= 6; i++) _today().add(Duration(days: i)),
  ];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => _scrollToSelectedDay(animate: false),
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final route = ModalRoute.of(context);
    if (route != _subscribedRoute) {
      if (_subscribedRoute != null) homeRouteObserver.unsubscribe(this);
      _subscribedRoute = route;
      if (route is PageRoute) homeRouteObserver.subscribe(this, route);
    }
    final next = AppContentScope.of(context).contentType;
    if (next == _ct) return;
    _ct = next;
    _initContent(next);
  }

  Future<void> _initContent(AppContentType next) async {
    if (!_tabRestored) {
      _tabRestored = true;
      await _restoreTab();
      if (!mounted || _ct != next) return;
    }
    if (next == AppContentType.anime) {
      if (tab != _Tab.week) _loadThisWeek();
      _loadContinue();
      _loadBrowse();
      _loadSchedule();
    } else if (next == AppContentType.tv) {
      _loadTvContinue();
    }
  }

  Future<void> _restoreTab() async {
    String? saved;
    try {
      saved = await DangoApi.I.getPref('home_activeTab');
    } catch (_) {
      return;
    }
    if (saved == null) return;
    _Tab? restored;
    for (final t in _Tab.values) {
      if (t.name == saved) {
        restored = t;
        break;
      }
    }
    if (restored == null || restored == tab || !mounted) return;
    setState(() => tab = restored!);
  }

  @override
  void didPopNext() {
    _loadAll();
  }

  @override
  void dispose() {
    homeRouteObserver.unsubscribe(this);
    _dayController.dispose();
    super.dispose();
  }

  Future<void> _loadAll() async {
    if (_ct == AppContentType.asmr) {
      setState(() => _tvRefresh++);
      return;
    }
    if (_ct == AppContentType.tv) {
      setState(() => _tvRefresh++);
      await _loadTvContinue();
      return;
    }
    if (tab != _Tab.week) _loadThisWeek();
    await Future.wait([_loadContinue(), _loadBrowse(), _loadSchedule()]);
  }

  Future<void> _loadThisWeek() async {
    setState(() => weekError = null);
    try {
      final items = await DangoApi.I.thisWeek();
      if (!mounted) return;
      final switchAway = items.isEmpty && tab == _Tab.week;
      setState(() {
        thisWeekItems = items;
        if (switchAway) tab = _Tab.latest;
      });
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() => weekError = e.message);
      if (e.isLanAuth || e.isProfileAuth) rethrow;
    } catch (e) {
      if (mounted) setState(() => weekError = '$e');
    }
  }

  Future<void> _loadContinue() async {
    setState(() => continueError = null);
    try {
      final items = await DangoApi.I.continueWatching();
      if (mounted) setState(() => continueItems = items);
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() => continueError = e.message);
      if (e.isLanAuth || e.isProfileAuth) rethrow;
    } catch (e) {
      if (mounted) setState(() => continueError = '$e');
    }
  }

  Future<void> _loadTvContinue() async {
    setState(() => continueError = null);
    try {
      final items = await DangoApi.I.tvContinueWatching();
      if (mounted) setState(() => tvContinueItems = items);
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() => continueError = e.message);
      if (e.isLanAuth || e.isProfileAuth) rethrow;
    } catch (e) {
      if (mounted) setState(() => continueError = '$e');
    }
  }

  Future<void> _loadBrowse() async {
    setState(() {
      browseLoading = true;
      browseError = null;
    });
    final wasWeek = tab == _Tab.week;
    try {
      List<Show> items = const [];
      var hasNext = false;
      switch (tab) {
        case _Tab.latest:
          items = await DangoApi.I.latestReleases(format: latestFormat);
        case _Tab.season:
          items = await DangoApi.I.seasonal(
            format: seasonFormat,
            page: seasonPage,
            size: 14,
          );
          hasNext = items.length >= 14;
        case _Tab.trending:
          items = await DangoApi.I.popularList(sort: trendingSort);
        case _Tab.week:
          items = await DangoApi.I.thisWeek();
      }
      final switchAway = wasWeek && items.isEmpty;
      if (!mounted) return;
      setState(() {
        browseItems = items;
        if (wasWeek) thisWeekItems = items;
        if (switchAway) tab = _Tab.latest;
        seasonHasNext = hasNext;
        browseLoading = false;
      });
      if (switchAway) _loadBrowse();
    } on ApiException catch (e) {
      if (e.isLanAuth || e.isProfileAuth) rethrow;
      if (!mounted) return;
      setState(() {
        browseError = e.message;
        browseLoading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        browseError = '$e';
        browseLoading = false;
      });
    }
  }

  Future<void> _loadSchedule() async {
    setState(() {
      scheduleLoading = true;
      scheduleError = null;
    });
    try {
      final items = await DangoApi.I.schedule(
        _dateString(scheduleDate),
        format: scheduleFormat,
      );
      if (!mounted) return;
      setState(() {
        scheduleItems = items;
        scheduleLoading = false;
      });
    } on ApiException catch (e) {
      if (e.isLanAuth || e.isProfileAuth) rethrow;
      if (!mounted) return;
      setState(() {
        scheduleError = e.message;
        scheduleLoading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        scheduleError = '$e';
        scheduleLoading = false;
      });
    }
  }

  void _selectTab(_Tab next) {
    if (next == tab) return;
    setState(() {
      tab = next;
      seasonPage = 1;
    });
    DangoApi.I.setPref('home_activeTab', next.name);
    _loadBrowse();
  }

  _Tab get _effectiveTab =>
      tab == _Tab.week && thisWeekItems.isEmpty ? _Tab.latest : tab;

  (String, String, String) get _browseMeta => switch (_effectiveTab) {
    _Tab.latest => ('Latest Releases', 'Fresh episodes', 'No releases found.'),
    _Tab.season => ('Current Season', 'This season', 'No shows this season.'),
    _Tab.trending => ('Trending', 'Discover', 'No trending shows.'),
    _Tab.week => ('This Week', 'Aired this week', 'No episodes this week.'),
  };

  static String _fmtTime(num seconds) {
    final s = seconds.toInt().clamp(0, 1 << 30);
    final h = s ~/ 3600;
    final m = (s % 3600) ~/ 60;
    final sec = (s % 60).toString().padLeft(2, '0');
    return h > 0 ? '$h:${m.toString().padLeft(2, '0')}:$sec' : '$m:$sec';
  }

  static String? _cwProgressLabel(ContinueItem c) {
    final ct = c.currentTime.toDouble();
    final dur = c.duration.toDouble();
    if (ct > 5 && dur > 5 && ct < dur * 0.8) {
      return '${_fmtTime(ct)} / ${_fmtTime(dur)}';
    }
    if (ct > 0 && (dur <= 5 || ct >= dur * 0.8)) return 'Watched';
    return null;
  }

  static double? _cwProgress(ContinueItem c) {
    final ct = c.currentTime.toDouble();
    final dur = c.duration.toDouble();
    if (ct > 5 && dur > 5 && ct < dur * 0.8) return ct / dur;
    if (ct > 0 && (dur <= 5 || ct >= dur * 0.8)) return 1;
    return null;
  }

  Widget? get _browseControls => switch (_effectiveTab) {
    _Tab.latest => SectionDropdown(
      value: latestFormat,
      options: _formatOptions,
      onChanged: (v) {
        setState(() => latestFormat = v);
        _loadBrowse();
      },
    ),
    _Tab.season => Wrap(
      spacing: 4,
      runSpacing: 4,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        SectionDropdown(
          value: seasonFormat,
          options: _formatOptions,
          onChanged: (v) {
            setState(() {
              seasonFormat = v;
              seasonPage = 1;
            });
            _loadBrowse();
          },
        ),
        IconButton(
          tooltip: 'Previous page',
          icon: const Icon(Icons.arrow_back_ios, size: 18),
          onPressed: seasonPage <= 1 || browseLoading
              ? null
              : () {
                  setState(() => seasonPage--);
                  _loadBrowse();
                },
        ),
        Text('Page $seasonPage'),
        IconButton(
          tooltip: 'Next page',
          icon: const Icon(Icons.arrow_forward_ios, size: 18),
          onPressed: !seasonHasNext || browseLoading
              ? null
              : () {
                  setState(() => seasonPage++);
                  _loadBrowse();
                },
        ),
      ],
    ),
    _Tab.trending => SectionDropdown(
      value: trendingSort,
      options: const {
        'TRENDING_DESC': 'Trending',
        'POPULARITY_DESC': 'All Time',
      },
      onChanged: (v) {
        setState(() => trendingSort = v);
        _loadBrowse();
      },
    ),
    _Tab.week => null,
  };

  String? _epBadge(Show s) =>
      s.episodeNumber != null ? 'EP ${s.episodeNumber}' : null;

  static const _dayNames = ['Sun', 'Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat'];
  static const _monthNames = [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ];

  String _dayTitle(DateTime d) =>
      '${_dayNames[d.weekday % 7]}, ${_monthNames[d.month - 1]} ${d.day}';

  Widget _dayButton(DateTime d) {
    final today = _today();
    final yesterday = today.subtract(const Duration(days: 1));
    final selected = d == scheduleDate;
    final label = d == today
        ? 'Today'
        : d == yesterday
        ? 'Yest'
        : _dayNames[d.weekday % 7];
    final scheme = Theme.of(context).colorScheme;
    final textColor = selected ? scheme.onPrimaryContainer : null;
    return InkWell(
      key: ValueKey(_dateString(d)),
      borderRadius: BorderRadius.circular(10),
      onTap: () {
        setState(() => scheduleDate = d);
        _loadSchedule();
        WidgetsBinding.instance.addPostFrameCallback(
          (_) => _scrollToSelectedDay(),
        );
      },
      child: Container(
        decoration: BoxDecoration(
          color: selected
              ? scheme.primaryContainer
              : scheme.surfaceContainerHigh,
          borderRadius: BorderRadius.circular(10),
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Text(
              _monthNames[d.month - 1],
              maxLines: 1,
              overflow: TextOverflow.clip,
              style: TextStyle(fontSize: 11, height: 1.1, color: textColor),
            ),
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                '${d.day}',
                style: TextStyle(
                  fontSize: 20,
                  height: 1.1,
                  fontWeight: FontWeight.bold,
                  color: textColor,
                ),
              ),
            ),
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.clip,
              style: TextStyle(fontSize: 11, height: 1.1, color: textColor),
            ),
          ],
        ),
      ),
    );
  }

  void _scrollToSelectedDay({bool animate = true}) {
    if (!_dayController.hasClients) return;
    final i = _days.indexWhere((d) => d == scheduleDate);
    if (i < 0) return;
    const itemW = 64.0;
    const gap = 8.0;
    final viewport = _dayController.position.viewportDimension;
    final contentW = _days.length * itemW + (_days.length - 1) * gap;
    final pad = ((viewport - contentW) / 2) > 16
        ? (viewport - contentW) / 2
        : 16.0;
    final target = (pad + i * (itemW + gap) + itemW / 2 - viewport / 2).clamp(
      0.0,
      _dayController.position.maxScrollExtent,
    );
    if (!animate) {
      _dayController.jumpTo(target);
      return;
    }
    _dayController.animateTo(
      target,
      duration: const Duration(milliseconds: 280),
      curve: Curves.easeOutCubic,
    );
  }

  Widget _daySelector() {
    return SizedBox(
      height: 72,
      child: LayoutBuilder(
        builder: (context, c) {
          const itemW = 64.0;
          const gap = 8.0;
          final contentW = _days.length * itemW + (_days.length - 1) * gap;
          final pad = (c.maxWidth - contentW) / 2;
          final hPad = pad > 16 ? pad : 16.0;
          return WheelDragScroll(
            controller: _dayController,
            child: ListView.separated(
              controller: _dayController,
              padding: EdgeInsets.symmetric(horizontal: hPad),
              scrollDirection: Axis.horizontal,
              itemCount: _days.length,
              separatorBuilder: (_, _) => const SizedBox(width: gap),
              itemBuilder: (_, i) =>
                  SizedBox(width: itemW, child: _dayButton(_days[i])),
            ),
          );
        },
      ),
    );
  }

  Widget _contentSwitcher(BuildContext context) {
    final compact = MediaQuery.sizeOf(context).width < 600;
    final options = compact
        ? const [
            (AppContentType.anime, 'Anime'),
            (AppContentType.asmr, 'ASMR'),
            (AppContentType.tv, 'TV'),
          ]
        : const [
            (AppContentType.anime, 'Anime'),
            (AppContentType.asmr, 'ASMR'),
            (AppContentType.tv, 'TV & Movies'),
          ];
    final contentType = _ct ?? AppContentType.anime;
    return LayoutBuilder(
      builder: (context, c) {
        final compact = c.maxWidth < 430;
        return SegmentedButton<AppContentType>(
          showSelectedIcon: false,
          segments: [
            for (final (value, label) in options)
              ButtonSegment(
                value: value,
                tooltip: label,
                icon: Icon(switch (value) {
                  AppContentType.anime => Icons.movie_outlined,
                  AppContentType.asmr => Icons.headphones_outlined,
                  AppContentType.tv => Icons.live_tv_outlined,
                }),
                label: compact
                    ? const SizedBox.shrink()
                    : Text(label, overflow: TextOverflow.ellipsis),
              ),
          ],
          selected: {contentType},
          onSelectionChanged: (s) {
            setState(() => seasonPage = 1);
            AppContentScope.of(context).setContentType(s.first);
          },
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final contentType = _ct ?? AppContentType.anime;
    final cwById = {for (final c in continueItems) c.show.id: c};
    final tvCwById = {for (final c in tvContinueItems) c.show.id: c};
    return RefreshIndicator(
      onRefresh: _loadAll,
      child: ListView(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
            child: _contentSwitcher(context),
          ),
          if (contentType == AppContentType.asmr)
            AsmrHomeView(refreshTick: _tvRefresh)
          else if (contentType == AppContentType.tv) ...[
            if (continueError != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                child: ErrorRetry(
                  'Continue watching: $continueError',
                  onRetry: _loadTvContinue,
                ),
              ),
            if (tvContinueItems.isNotEmpty)
              CarouselSection(
                'Continue Watching',
                tvContinueItems.map((c) => c.show).toList(),
                eyebrow: 'Pick up where you left off',
                badge: (s) => tvCwById[s.id]?.episodeNumber,
                progressLabel: (s) {
                  final c = tvCwById[s.id];
                  return c == null ? null : _cwProgressLabel(c);
                },
                progress: (s) {
                  final c = tvCwById[s.id];
                  return c == null ? null : _cwProgress(c);
                },
              ),
            TvHomeView(refreshTick: _tvRefresh),
          ] else ...[
            if (continueError != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                child: ErrorRetry(
                  'Continue watching: $continueError',
                  onRetry: _loadContinue,
                ),
              ),
            if (continueItems.isNotEmpty)
              CarouselSection(
                'Continue Watching',
                continueItems.map((c) => c.show).toList(),
                eyebrow: 'Pick up where you left off',
                badge: (s) {
                  final c = cwById[s.id];
                  return c == null ? null : 'EP ${c.episodeNumber}';
                },
                progressLabel: (s) {
                  final c = cwById[s.id];
                  return c == null ? null : _cwProgressLabel(c);
                },
                progress: (s) {
                  final c = cwById[s.id];
                  return c == null ? null : _cwProgress(c);
                },
              ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 20, 16, 0),
              child: LayoutBuilder(
                builder: (context, c) {
                  final compact = c.maxWidth < 430;
                  return SegmentedButton<_Tab>(
                    showSelectedIcon: false,
                    segments: [
                      if (thisWeekItems.isNotEmpty)
                        ButtonSegment(
                          value: _Tab.week,
                          tooltip: 'This Week',
                          icon: compact
                              ? null
                              : const Icon(Icons.date_range_outlined),
                          label: compact
                              ? const Icon(Icons.date_range_outlined)
                              : const Text('This Week'),
                        ),
                      ButtonSegment(
                        value: _Tab.latest,
                        tooltip: 'Latest',
                        icon: compact
                            ? null
                            : const Icon(Icons.fiber_new_outlined),
                        label: compact
                            ? const Icon(Icons.fiber_new_outlined)
                            : const Text('Latest'),
                      ),
                      ButtonSegment(
                        value: _Tab.season,
                        tooltip: 'Seasonal',
                        icon: compact
                            ? null
                            : const Icon(Icons.calendar_month_outlined),
                        label: compact
                            ? const Icon(Icons.calendar_month_outlined)
                            : const Text('Seasonal'),
                      ),
                      ButtonSegment(
                        value: _Tab.trending,
                        tooltip: 'Trending',
                        icon: compact ? null : const Icon(Icons.trending_up),
                        label: compact
                            ? const Icon(Icons.trending_up)
                            : const Text('Trending'),
                      ),
                    ],
                    selected: {_effectiveTab},
                    onSelectionChanged: (s) => _selectTab(s.first),
                  );
                },
              ),
            ),
            if (weekError != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                child: ErrorRetry(
                  'This Week: $weekError',
                  onRetry: _loadThisWeek,
                ),
              ),
            CarouselSection(
              _browseMeta.$1,
              browseItems,
              eyebrow: _browseMeta.$2,
              loading: browseLoading,
              error: browseError,
              emptyMessage: _browseMeta.$3,
              badge: _effectiveTab == _Tab.week ? _epBadge : null,
              controls: _browseControls,
            ),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 20, 16, 8),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Never miss an episode',
                              style: Theme.of(context).textTheme.labelMedium
                                  ?.copyWith(
                                    color: Theme.of(context)
                                        .colorScheme
                                        .onSurfaceVariant,
                                  ),
                            ),
                            Text(
                              'Episode Schedule',
                              style: Theme.of(context).textTheme.titleLarge,
                            ),
                          ],
                        ),
                      ),
                      SectionDropdown(
                        value: scheduleFormat,
                        options: _formatOptions,
                        onChanged: (v) {
                          setState(() => scheduleFormat = v);
                          _loadSchedule();
                        },
                      ),
                    ],
                  ),
                ),
                _daySelector(),
                CarouselSection(
                  _dayTitle(scheduleDate),
                  scheduleItems,
                  loading: scheduleLoading,
                  error: scheduleError,
                  emptyMessage: 'No episodes scheduled for this day.',
                  badge: _epBadge,
                ),
              ],
            ),
          ],
          const SizedBox(height: 24),
        ],
      ),
    );
  }
}
