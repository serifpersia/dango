import 'package:material_ui/material_ui.dart';

import '../core/api.dart';
import '../core/app_scope.dart';
import '../core/breakpoints.dart';
import '../core/models.dart';
import '../core/refresh_bus.dart';
import '../widgets/common.dart';
import 'watchlist_screen.dart';

const _defaultSortOptions = <String, String>{
  'latest': 'Latest',
  'popular': 'Popular',
  'followed': 'Most Followed',
  'rating': 'Top Rated',
};

class MangaHomeView extends StatefulWidget {
  final int refreshTick;

  const MangaHomeView({super.key, this.refreshTick = 0});

  @override
  State<MangaHomeView> createState() => _MangaHomeViewState();
}

class _MangaHomeViewState extends State<MangaHomeView> {
  int _req = 0;
  bool loading = true;
  bool consent = false;
  String provider = '';
  String discoverTab = 'latest';
  String trendingSort = 'popular';
  Map<String, String> sortOptions = _defaultSortOptions;
  List<MangaSummary> rail = const [];
  List<MangaContinueItem> continueRows = const [];
  String? error;
  String? continueError;

  bool get _showLatest => sortOptions.containsKey('latest');
  Map<String, String> get _trendingTabs =>
      Map.fromEntries(sortOptions.entries.where((e) => e.key != 'latest'));
  String get _effectiveTab => discoverTab == 'trending' && _trendingTabs.isEmpty
      ? 'latest'
      : discoverTab;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(MangaHomeView old) {
    super.didUpdateWidget(old);
    if (old.refreshTick != widget.refreshTick) _load();
  }

  Future<void> _load() async {
    final req = ++_req;
    setState(() {
      loading = true;
      error = null;
    });
    try {
      final prefs = await Future.wait<dynamic>([
        DangoApi.I.getPref('mangaPreferredProvider'),
        DangoApi.I.getPref('manga_discover_tab'),
        DangoApi.I.getPref('manga_trending_sort'),
        DangoApi.I.getPref('agreedToViewMature'),
      ]);
      final p = (prefs[0] as String?) ?? '';
      final filters = await DangoApi.I.mangaFilters(provider: p);
      if (!mounted || req != _req) return;
      final opts = <String, String>{};
      final raw = filters['sortOptions'];
      if (raw is List) {
        for (final e in raw.whereType<Map>()) {
          final v = (e['value'] ?? '').toString();
          if (v.isNotEmpty) opts[v] = (e['label'] ?? v).toString();
        }
      }
      final all = opts.isEmpty ? _defaultSortOptions : opts;
      final trending = Map.fromEntries(
        all.entries.where((e) => e.key != 'latest'),
      );
      var ts = (prefs[2] as String?) ?? 'popular';
      if (trending.isNotEmpty && !trending.containsKey(ts)) {
        ts = trending.keys.first;
      }
      setState(() {
        provider = p;
        sortOptions = all;
        trendingSort = ts;
        discoverTab = prefs[1] == 'trending' ? 'trending' : 'latest';
        consent = prefs[3] == 'true';
      });
      await Future.wait([_loadRail(), _loadContinue()]);
    } catch (e) {
      if (!mounted || req != _req) return;
      setState(() {
        error = '$e';
        loading = false;
      });
    }
  }

  Future<void> _loadRail() async {
    final req = _req;
    setState(() {
      loading = true;
      error = null;
    });
    try {
      final r = await DangoApi.I.mangaSearch(
        provider: provider,
        sort: _effectiveTab == 'latest' ? 'latest' : trendingSort,
        limit: 24,
        rating: consent ? 'safe,suggestive,erotica,pornographic' : 'safe',
        mature: consent,
      );
      if (!mounted || req != _req) return;
      setState(() {
        rail = r.items;
        loading = false;
      });
    } on ApiException catch (e) {
      if (e.isLanAuth || e.isProfileAuth) rethrow;
      if (e.isProviderAuth && mounted) {
        final ok = await promptProviderAuth(
          context,
          providerId: e.provider ?? provider,
        );
        if (ok && mounted) {
          _loadRail();
          return;
        }
      }
      if (!mounted || req != _req) return;
      setState(() {
        error = e.message;
        loading = false;
      });
    } catch (e) {
      if (!mounted || req != _req) return;
      setState(() {
        error = '$e';
        loading = false;
      });
    }
  }

  Future<void> _loadContinue() async {
    try {
      final rows = await DangoApi.I.mangaContinueReading(limit: 24);
      if (!mounted) return;
      setState(() {
        continueRows = rows;
        continueError = null;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => continueError = '$e');
    }
  }

  Future<void> _confirmRemoveContinue(MangaContinueItem c) async {
    final alsoList = await confirmRemoveProgress(context, c.title);
    if (alsoList == null) return;
    try {
      await DangoApi.I.mangaProgressRemoveMany([c.id]);
      if (alsoList) await DangoApi.I.mangaLibraryRemove(c.id);
      bumpLibraryRevision();
      await _loadContinue();
    } catch (e) {
      if (mounted) setState(() => continueError = '$e');
    }
  }

  Future<void> _setTab(String v) async {
    if (v == discoverTab) return;
    setState(() => discoverTab = v);
    await DangoApi.I.setPref('manga_discover_tab', v);
    _loadRail();
  }

  Future<void> _setTrendingSort(String v) async {
    if (v == trendingSort) return;
    setState(() => trendingSort = v);
    await DangoApi.I.setPref('manga_trending_sort', v);
    _loadRail();
  }

  @override
  Widget build(BuildContext context) {
    final byId = {for (final r in continueRows) r.id: r};
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (continueError != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
            child: ErrorRetry(
              'Continue reading: $continueError',
              onRetry: _loadContinue,
            ),
          ),
        if (continueRows.isNotEmpty)
          CarouselSection(
            'Continue Reading',
            continueRows.map((r) => r.toShow()).toList(),
            eyebrow: 'Pick up where you left off',
            onTitleTap: () => Navigator.of(context).push(
              MaterialPageRoute(
                builder: (_) => const WatchlistScreen(
                  initialStatus: 'Continue Reading',
                  contentType: AppContentType.manga,
                ),
              ),
            ),
            badge: (s) {
              final ch = byId[s.id]?.chapterNumber;
              return ch != null && ch.isNotEmpty ? 'Ch. $ch' : null;
            },
            progressLabel: (s) {
              final r = byId[s.id];
              if (r?.page == null || r?.pageCount == null) return null;
              return 'p. ${r!.page}/${r.pageCount}';
            },
            progress: (s) => byId[s.id]?.progress,
            onRemove: (s) {
              final c = byId[s.id];
              if (c != null) _confirmRemoveContinue(c);
            },
          ),
        if (_showLatest || _trendingTabs.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 20, 16, 0),
            child: LayoutBuilder(
              builder: (context, c) {
                final compact = c.maxWidth < Breakpoints.phone;
                final tabs = <ButtonSegment<String>>[
                  if (_showLatest)
                    iconSegment(
                      value: 'latest',
                      icon: Icons.fiber_new_outlined,
                      label: 'Latest Releases',
                      compact: compact,
                    ),
                  if (_trendingTabs.isNotEmpty)
                    iconSegment(
                      value: 'trending',
                      icon: Icons.trending_up,
                      label: 'Trending',
                      compact: compact,
                    ),
                ];
                if (tabs.length < 2) return const SizedBox.shrink();
                return SegmentedButton<String>(
                  showSelectedIcon: false,
                  segments: tabs,
                  selected: {_effectiveTab},
                  onSelectionChanged: (s) => _setTab(s.first),
                );
              },
            ),
          ),
        CarouselSection(
          _effectiveTab == 'latest' ? 'Latest Releases' : 'Trending',
          rail.map((m) => m.toShow()).toList(),
          eyebrow: _effectiveTab == 'latest' ? 'Fresh chapters' : 'Discover',
          loading: loading,
          error: error,
          emptyMessage: 'Nothing found for this provider.',
          controls: _effectiveTab == 'trending' && _trendingTabs.length > 1
              ? SectionDropdown(
                  value: trendingSort,
                  options: _trendingTabs,
                  onChanged: _setTrendingSort,
                )
              : null,
        ),
      ],
    );
  }
}
