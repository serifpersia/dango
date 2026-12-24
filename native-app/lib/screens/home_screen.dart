import 'package:material_ui/material_ui.dart';
import 'package:shimmer/shimmer.dart';

import '../core/api.dart';
import '../core/app_scope.dart';
import '../core/breakpoints.dart';
import '../core/models.dart';
import '../core/refresh_bus.dart';
import '../widgets/common.dart';
import 'anime_detail_screen.dart';
import 'asmr_detail_screen.dart';
import 'asmr_home_view.dart';
import 'manga_home_view.dart';
import 'manga_info_screen.dart';
import 'watchlist_screen.dart';
import 'tv_detail_screen.dart';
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
  List<Show> spotlightItems = const [];
  List<AsmrWork> spotlightAsmr = const [];
  bool spotlightLoading = true;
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
    libraryRevision.addListener(_onLibraryRevision);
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
    setState(() => spotlightLoading = true);
    if (!_tabRestored) {
      _tabRestored = true;
      await _restoreTab();
      if (!mounted || _ct != next) return;
    }
    _loadSpotlight();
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

  void _onLibraryRevision() {
    if (!mounted) return;
    if (_ct == AppContentType.tv) {
      setState(() => _tvRefresh++);
      _loadTvContinue();
    } else if (_ct == AppContentType.manga) {
      setState(() => _tvRefresh++);
    } else if (_ct == AppContentType.asmr) {
      setState(() => _tvRefresh++);
    } else {
      _loadContinue();
      if (tab == _Tab.week) {
        _loadBrowse();
      } else {
        _loadThisWeek();
      }
    }
  }

  @override
  void dispose() {
    libraryRevision.removeListener(_onLibraryRevision);
    homeRouteObserver.unsubscribe(this);
    _dayController.dispose();
    super.dispose();
  }

  Future<void> _loadAll() async {
    if (_ct == AppContentType.manga) {
      setState(() => _tvRefresh++);
      await _loadSpotlight();
      return;
    }
    if (_ct == AppContentType.asmr) {
      setState(() => _tvRefresh++);
      await _loadSpotlight();
      return;
    }
    if (_ct == AppContentType.tv) {
      setState(() => _tvRefresh++);
      await Future.wait([_loadTvContinue(), _loadSpotlight()]);
      return;
    }
    if (tab != _Tab.week) _loadThisWeek();
    await Future.wait([
      _loadSpotlight(),
      _loadContinue(),
      _loadBrowse(),
      _loadSchedule(),
    ]);
  }

  Future<void> _loadSpotlight() async {
    final ct = _ct ?? AppContentType.anime;
    try {
      List<Show> items = const [];
      List<AsmrWork> asmr = const [];
      switch (ct) {
        case AppContentType.anime:
          items = await DangoApi.I.spotlight();
        case AppContentType.tv:
          items = await DangoApi.I.tvTrending();
        case AppContentType.asmr:
          final preferred = await DangoApi.I.getPref('asmr.provider') ?? '';
          final r = await _asmrBrowse(
            sort: 'popular_month',
            provider: preferred,
          );
          asmr = r.shows
              .where(
                (w) =>
                    !w.isAdult &&
                    ((w.rating?.isEmpty ?? true) ||
                        w.rating?.toLowerCase() == 'sfw') &&
                    (w.thumbnail?.isNotEmpty == true),
              )
              .take(6)
              .toList();
          if (asmr.length < 6) {
            final f = await _asmrBrowse(
              sort: 'popular',
              rating: 'sfw',
              provider: preferred,
            );
            final seen = asmr.map((w) => w.id).toSet();
            asmr = [
              ...asmr,
              ...f.shows.where(
                (w) =>
                    !w.isAdult &&
                    (w.thumbnail?.isNotEmpty == true) &&
                    seen.add(w.id),
              ),
            ].take(6).toList();
          }
          items = asmr
              .map(
                (w) => Show(
                  id: w.id,
                  name: w.name,
                  thumbnail: w.thumbnail,
                  bannerImage: w.thumbnail,
                  description: w.description,
                  type: 'asmr',
                ),
              )
              .toList();
        case AppContentType.manga:
          final stored =
              await DangoApi.I.getPref('mangaPreferredProvider') ?? '';
          final trending = await DangoApi.I.mangaTrending(provider: stored);
          items = trending.map((m) => m.toShow()).toList();
      }
      if (!mounted || _ct != ct) return;
      setState(() {
        spotlightItems = items.take(6).toList();
        spotlightAsmr = asmr;
        spotlightLoading = false;
      });
    } catch (_) {
      if (!mounted || _ct != ct) return;
      setState(() {
        spotlightItems = const [];
        spotlightAsmr = const [];
        spotlightLoading = false;
      });
    }
  }

  Future<({List<AsmrWork> shows, bool hasNext, String provider})> _asmrBrowse({
    String sort = '',
    String rating = '',
    String provider = '',
  }) async {
    if (provider.isEmpty) {
      return DangoApi.I.asmrBrowse(sort: sort, rating: rating);
    }
    try {
      return await DangoApi.I.asmrBrowse(
        sort: sort,
        rating: rating,
        provider: provider,
      );
    } on ApiException catch (e) {
      if (e.isLanAuth || e.isProfileAuth) rethrow;
      return DangoApi.I.asmrBrowse(sort: sort, rating: rating);
    }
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

  void _openSpotlight(Show s, AppContentType ct) {
    switch (ct) {
      case AppContentType.anime:
        Navigator.of(
          context,
        ).push(MaterialPageRoute(builder: (_) => AnimeDetailScreen(show: s)));
      case AppContentType.tv:
        Navigator.of(context)
            .push(MaterialPageRoute(builder: (_) => TvDetailScreen(show: s)));
      case AppContentType.asmr:
        final work =
            spotlightAsmr.where((w) => w.id == s.id).firstOrNull ??
            AsmrWork(
              id: s.id,
              name: s.name,
              thumbnail: s.thumbnail,
              description: s.description,
            );
        Navigator.of(
          context,
        ).push(MaterialPageRoute(builder: (_) => AsmrDetailScreen(work: work)));
      case AppContentType.manga:
        final parsed = parseMangaKey(s.id);
        if (parsed == null) return;
        Navigator.of(context).push(
          MaterialPageRoute(
            builder: (_) => MangaInfoScreen(
              provider: parsed.provider,
              mangaId: parsed.id,
              seed: MangaSummary(
                id: parsed.id,
                provider: parsed.provider,
                title: s.name,
                cover: s.thumbnail ?? '',
                rawCover: s.thumbnail ?? '',
                status: s.status,
                year: s.year,
                description: s.description,
                genres: s.genres,
              ),
            ),
          ),
        );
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

  static String? _cwProgressLabel(ContinueItem c) =>
      continueProgress(c.currentTime, c.duration).label;

  static double? _cwProgress(ContinueItem c) =>
      continueProgress(c.currentTime, c.duration).progress;

  Widget _continueErrorRow(Future<void> Function() retry) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
    child: ErrorRetry('Continue watching: $continueError', onRetry: retry),
  );

  Widget _continueSection({
    required List<ContinueItem> items,
    required Map<String, ContinueItem> byId,
    required bool tv,
  }) => CarouselSection(
    'Continue Watching',
    items.map((c) => c.show).toList(),
    eyebrow: 'Pick up where you left off',
    onTitleTap: () => Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => WatchlistScreen(
          initialStatus: 'Continue Watching',
          contentType: tv ? AppContentType.tv : AppContentType.anime,
        ),
      ),
    ),
    badge: (s) {
      final c = byId[s.id];
      if (c == null) return null;
      return tv ? c.episodeNumber : 'EP ${c.episodeNumber}';
    },
    progressLabel: (s) {
      final c = byId[s.id];
      return c == null ? null : _cwProgressLabel(c);
    },
    progress: (s) {
      final c = byId[s.id];
      return c == null ? null : _cwProgress(c);
    },
    onRemove: (s) {
      final c = byId[s.id];
      if (c != null) _confirmRemoveContinue(c, tv: tv);
    },
  );

  Future<void> _confirmRemoveContinue(
    ContinueItem c, {
    required bool tv,
  }) async {
    final alsoWatchlist = await confirmRemoveProgress(
      context,
      c.show.displayTitle,
    );
    if (alsoWatchlist == null) return;
    try {
      if (tv) {
        final mediaId = DangoApi.I.tvMediaId(c.show.type ?? 'tv', c.show.id);
        await DangoApi.I.tvProgressRemoveMany([mediaId]);
        if (alsoWatchlist) await DangoApi.I.tvWatchlistRemove(mediaId);
      } else {
        await DangoApi.I.continueWatchingRemoveMany([c.show.id]);
        if (alsoWatchlist) await DangoApi.I.watchlistRemove(c.show.id);
      }
      if (!mounted) return;
      if (tv) {
        _loadTvContinue();
      } else {
        _loadContinue();
      }
    } catch (e) {
      if (mounted) setState(() => continueError = '$e');
    }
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

  static const _dayItemW = 64.0;
  static const _dayGap = 8.0;

  void _scrollToSelectedDay({bool animate = true}) {
    if (!_dayController.hasClients) return;
    final i = _days.indexWhere((d) => d == scheduleDate);
    if (i < 0) return;
    final viewport = _dayController.position.viewportDimension;
    final contentW = _days.length * _dayItemW + (_days.length - 1) * _dayGap;
    final pad = ((viewport - contentW) / 2) > 16
        ? (viewport - contentW) / 2
        : 16.0;
    final target =
        (pad + i * (_dayItemW + _dayGap) + _dayItemW / 2 - viewport / 2).clamp(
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
          final contentW =
              _days.length * _dayItemW + (_days.length - 1) * _dayGap;
          final pad = (c.maxWidth - contentW) / 2;
          final hPad = pad > 16 ? pad : 16.0;
          return ListView.separated(
            controller: _dayController,
            padding: EdgeInsets.symmetric(horizontal: hPad),
            scrollDirection: Axis.horizontal,
            itemCount: _days.length,
            separatorBuilder: (_, _) => const SizedBox(width: _dayGap),
            itemBuilder: (_, i) =>
                SizedBox(width: _dayItemW, child: _dayButton(_days[i])),
          );
        },
      ),
    );
  }

  Widget _contentSwitcher(BuildContext context) {
    final compact = MediaQuery.sizeOf(context).width < Breakpoints.mobile;
    final options = compact
        ? const [
            (AppContentType.anime, 'Anime'),
            (AppContentType.manga, 'Manga'),
            (AppContentType.tv, 'TV'),
            (AppContentType.asmr, 'ASMR'),
          ]
        : const [
            (AppContentType.anime, 'Anime'),
            (AppContentType.manga, 'Manga'),
            (AppContentType.asmr, 'ASMR'),
            (AppContentType.tv, 'TV & Movies'),
          ];
    final contentType = _ct ?? AppContentType.anime;
    return LayoutBuilder(
      builder: (context, c) {
        final scheme = Theme.of(context).colorScheme;
        return Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (var i = 0; i < options.length; i++) ...[
              if (i > 0) const SizedBox(width: 8),
              () {
                final (value, label) = options[i];
                final sel = value == contentType;
                final icon = Icon(switch (value) {
                  AppContentType.anime => Icons.movie_outlined,
                  AppContentType.asmr => Icons.headphones_outlined,
                  AppContentType.tv => Icons.live_tv_outlined,
                  AppContentType.manga => Icons.menu_book_outlined,
                }, size: 18);
                void onPressed() {
                  setState(() => seasonPage = 1);
                  AppContentScope.of(context).setContentType(value);
                }

                final style = TextButton.styleFrom(
                  foregroundColor: sel
                      ? scheme.primary
                      : scheme.onSurfaceVariant,
                  backgroundColor: sel
                      ? scheme.primary.withValues(alpha: 0.14)
                      : scheme.surfaceContainerLow,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                  padding: EdgeInsets.symmetric(
                    horizontal: compact ? 10 : 14,
                    vertical: 10,
                  ),
                );
                return Tooltip(
                  message: label,
                  child: compact
                      ? TextButton(
                          onPressed: onPressed,
                          style: style,
                          child: icon,
                        )
                      : TextButton.icon(
                          onPressed: onPressed,
                          icon: icon,
                          label: Text(label),
                          style: style,
                        ),
                );
              }(),
            ],
          ],
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final contentType = _ct ?? AppContentType.anime;
    final cwById = {for (final c in continueItems) c.show.id: c};
    final tvCwById = {for (final c in tvContinueItems) c.show.id: c};
    final noSpotlight = spotlightItems.isEmpty && !spotlightLoading;
    final headerClearance = 64.0 + MediaQuery.viewPaddingOf(context).top;
    return RefreshIndicator(
      onRefresh: _loadAll,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        children: [
          AnimatedSwitcher(
            duration: const Duration(milliseconds: 260),
            switchInCurve: Curves.easeOut,
            switchOutCurve: Curves.easeOut,
            child: spotlightItems.isEmpty && spotlightLoading
                ? SizedBox(
                    key: const ValueKey('spot-skel'),
                    height: SpotlightBanner.heightFor(context),
                    child: Shimmer.fromColors(
                      baseColor: Theme.of(context)
                          .colorScheme
                          .surfaceContainerLow,
                      highlightColor: Color.lerp(
                        Theme.of(context).colorScheme.surfaceContainerLow,
                        Theme.of(context).colorScheme.onSurface,
                        0.08,
                      )!,
                      child: ColoredBox(
                        color: Theme.of(context)
                            .colorScheme
                            .surfaceContainerLow,
                      ),
                    ),
                  )
                : spotlightItems.isNotEmpty
                ? SpotlightBanner(
                    key: ValueKey('spot-${contentType.name}'),
                    spotlightItems,
                    eyebrow: switch (contentType) {
                      AppContentType.anime => 'SPOTLIGHT',
                      AppContentType.tv => 'TV SPOTLIGHT',
                      AppContentType.asmr => 'ASMR SPOTLIGHT',
                      AppContentType.manga => 'MANGA SPOTLIGHT',
                    },
                    onOpen: (s) => _openSpotlight(s, contentType),
                    landscapePoster: contentType == AppContentType.asmr,
                  )
                : const SizedBox.shrink(key: ValueKey('spot-empty')),
          ),
          Padding(
            padding: EdgeInsets.fromLTRB(
              16,
              noSpotlight ? 16 + headerClearance : 16,
              16,
              0,
            ),
            child: Center(child: _contentSwitcher(context)),
          ),
          AnimatedSwitcher(
            duration: const Duration(milliseconds: 260),
            switchInCurve: Curves.easeOutCubic,
            switchOutCurve: Curves.easeOutCubic,
            layoutBuilder: (current, previous) => Stack(
              alignment: Alignment.topCenter,
              children: [...previous, ?current],
            ),
            child: KeyedSubtree(
              key: ValueKey(contentType),
              child: contentType == AppContentType.manga
                  ? MangaHomeView(refreshTick: _tvRefresh)
                  : contentType == AppContentType.asmr
                  ? AsmrHomeView(refreshTick: _tvRefresh)
                  : contentType == AppContentType.tv
                  ? Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (continueError != null)
                          _continueErrorRow(_loadTvContinue),
                        if (tvContinueItems.isNotEmpty)
                          _continueSection(
                            items: tvContinueItems,
                            byId: tvCwById,
                            tv: true,
                          ),
                        TvHomeView(refreshTick: _tvRefresh),
                      ],
                    )
                  : Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (continueError != null)
                          _continueErrorRow(_loadContinue),
                        if (continueItems.isNotEmpty)
                          _continueSection(
                            items: continueItems,
                            byId: cwById,
                            tv: false,
                          ),
                        Padding(
                          padding: const EdgeInsets.fromLTRB(16, 20, 16, 0),
                          child: Center(
                            child: LayoutBuilder(
                              builder: (context, c) {
                                final compact = c.maxWidth < Breakpoints.phone;
                                return SegmentedButton<_Tab>(
                                  showSelectedIcon: false,
                                  segments: [
                                    if (thisWeekItems.isNotEmpty)
                                      iconSegment(
                                        value: _Tab.week,
                                        icon: Icons.date_range_outlined,
                                        label: 'This Week',
                                        compact: compact,
                                      ),
                                    iconSegment(
                                      value: _Tab.latest,
                                      icon: Icons.fiber_new_outlined,
                                      label: 'Latest',
                                      compact: compact,
                                    ),
                                    iconSegment(
                                      value: _Tab.season,
                                      icon: Icons.calendar_month_outlined,
                                      label: 'Seasonal',
                                      compact: compact,
                                    ),
                                    iconSegment(
                                      value: _Tab.trending,
                                      icon: Icons.trending_up,
                                      label: 'Trending',
                                      compact: compact,
                                    ),
                                  ],
                                  selected: {_effectiveTab},
                                  onSelectionChanged: (s) =>
                                      _selectTab(s.first),
                                );
                              },
                            ),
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
                                  const Expanded(
                                    child: SectionTitle(
                                      'Episode Schedule',
                                      eyebrow: 'Never miss an episode',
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
                              emptyMessage:
                                  'No episodes scheduled for this day.',
                              badge: _epBadge,
                            ),
                          ],
                        ),
                      ],
                    ),
            ),
          ),
          const SizedBox(height: 24),
        ],
      ),
    );
  }
}
