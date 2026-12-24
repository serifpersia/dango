import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../core/api.dart';
import '../core/breakpoints.dart';
import '../core/models.dart';
import '../widgets/common.dart';
import 'anime_detail_screen.dart';
import 'player_screen.dart';

class MatureScreen extends StatefulWidget {
  const MatureScreen({super.key});
  @override
  State<MatureScreen> createState() => _MatureScreenState();
}

class _MatureScreenState extends State<MatureScreen> {
  final q = TextEditingController();
  final studioCtrl = TextEditingController();
  bool loading = true;
  bool loadingMore = false;
  String? error;
  List<Show> results = const [];
  bool hasMore = false;
  int? total;
  int page = 1;

  String category = 'hentai';
  String provider = 'anilist';
  String submittedQuery = '';
  String submittedStudio = '';
  String sort = 'POPULARITY_DESC';
  String status = '';
  String season = 'ALL';
  String year = 'ALL';
  String genre = '';
  String remoteOrder = 'recent';
  String remoteSort = '';

  List<Map<String, dynamic>> catalog = const [];
  Map<String, dynamic> filters = const {};

  static const metaProviders = [
    {'value': 'anilist', 'label': 'AniList'},
    {'value': 'mal', 'label': 'MAL'},
  ];
  static const sortOptions = {
    'POPULARITY_DESC': 'Popularity',
    'TRENDING_DESC': 'Trending',
    'SCORE_DESC': 'Score',
    'START_DATE_DESC': 'Newest',
    'FAVOURITES_DESC': 'Favourites',
  };
  static const statusOptions = {
    '': 'All Status',
    'RELEASING': 'Currently Airing',
    'FINISHED': 'Finished',
    'NOT_YET_RELEASED': 'Not Yet Released',
  };
  static const seasonOptions = {
    'ALL': 'All Seasons',
    'WINTER': 'Winter',
    'SPRING': 'Spring',
    'SUMMER': 'Summer',
    'FALL': 'Fall',
  };

  List<String> get years => [
    'ALL',
    for (var y = DateTime.now().year; y >= 1980; y--) '$y',
  ];

  bool get isMeta =>
      category == 'hentai' && (provider == 'anilist' || provider == 'mal');

  List<Map<String, String>> get providerOptions {
    final adult = catalog
        .where((p) => p['kind'] == 'adult')
        .map(
          (p) => {'value': '${p['id']}', 'label': '${p['label'] ?? p['id']}'},
        )
        .toList();
    final hentai = catalog
        .where(
          (p) =>
              p['kind'] == 'hentai' ||
              (p['mature'] == true && (p['kind'] ?? 'anime') == 'anime'),
        )
        .map(
          (p) => {'value': '${p['id']}', 'label': '${p['label'] ?? p['id']}'},
        )
        .toList();
    if (category == 'adult') return adult;
    return [...metaProviders, ...hentai];
  }

  Map<String, dynamic> get providerFilter {
    final p = (filters['providers'] as Map?)?[provider];
    return p is Map ? Map<String, dynamic>.from(p) : const {};
  }

  Map<String, dynamic> get caps => providerFilter['browse'] is Map
      ? Map<String, dynamic>.from(providerFilter['browse'] as Map)
      : const {};

  List<ProviderInfo> get _catalogProviders => catalog
      .map(
        (p) => ProviderInfo(
          id: (p['id'] ?? '').toString(),
          label: (p['label'] ?? p['id'] ?? '').toString(),
          modes: ((p['modes'] as List?) ?? const [])
              .map((m) => m.toString())
              .toList(),
          servers: ((p['servers'] as List?) ?? const [])
              .map((s) => s.toString())
              .where((s) => s.isNotEmpty)
              .toList(),
          auth: ProviderAuth.fromJson(p['auth']),
        ),
      )
      .where((p) => p.id.isNotEmpty)
      .toList();

  ProviderInfo? get _currentProviderInfo {
    for (final p in _catalogProviders) {
      if (p.id == provider) return p;
    }
    return null;
  }

  List<String> _strList(dynamic v) => v is List
      ? v.map((e) => '$e').where((e) => e.isNotEmpty).toList()
      : const [];

  @override
  void initState() {
    super.initState();
    _bootstrap();
  }

  @override
  void dispose() {
    q.dispose();
    studioCtrl.dispose();
    super.dispose();
  }

  Future<void> _bootstrap() async {
    setState(() {
      loading = true;
      error = null;
    });
    try {
      var providers = await DangoApi.I.matureCatalog();
      if (providers.isEmpty) {
        await DangoApi.I.refreshProviders().catchError((_) {});
        providers = await DangoApi.I.matureCatalog();
      }
      final filterData = await DangoApi.I.matureFilters();
      if (!mounted) return;
      catalog = providers;
      filters = filterData;
      _ensureProvider();
      await _search(reset: true);
    } catch (e) {
      if (mounted) {
        setState(() {
          error = '$e';
          loading = false;
        });
      }
    }
  }

  void _ensureProvider() {
    final opts = providerOptions;
    if (opts.isEmpty) return;
    if (!opts.any((o) => o['value'] == provider)) {
      provider = opts.first['value']!;
    }
  }

  int get _limit {
    if (isMeta) return 24;
    final ps = caps['pageSize'];
    return ps is num && ps > 0 ? ps.toInt() : 24;
  }

  Map<String, dynamic> _buildInput() {
    final input = <String, dynamic>{
      'provider': provider,
      'page': page,
      'limit': _limit,
    };
    if (submittedQuery.trim().isNotEmpty) {
      input['query'] = submittedQuery.trim();
    }
    if (provider == 'anilist') {
      input['sortBy'] = sort;
      if (status.isNotEmpty) input['status'] = status;
      if (season != 'ALL') input['season'] = season;
      if (year != 'ALL') input['year'] = int.tryParse(year) ?? year;
    } else if (provider == 'mal') {
      input['sortBy'] = sort;
      if (status.isNotEmpty) input['status'] = status;
    } else {
      if (genre.isNotEmpty) input['genre'] = genre;
      final orders = _strList(providerFilter['orders']);
      final ord = orders.isNotEmpty && !orders.contains(remoteOrder)
          ? orders.first
          : remoteOrder;
      if (caps['order'] != false || orders.isNotEmpty) input['order'] = ord;
      final sorts = _strList(providerFilter['sorts']);
      if (remoteSort.isNotEmpty && (caps['sort'] == true || sorts.isNotEmpty)) {
        input['sortBy'] = remoteSort;
      }
      if (submittedStudio.trim().isNotEmpty && caps['studio'] == true) {
        input['studio'] = submittedStudio.trim();
      }
    }
    return input;
  }

  Future<void> _search({bool reset = true}) async {
    if (reset) {
      page = 1;
      hasMore = false;
      total = null;
    }
    final pageToLoad = page;
    setState(() {
      if (reset) loading = true;
      loadingMore = !reset;
      error = null;
    });
    try {
      final res = await DangoApi.I.matureSearch({
        ..._buildInput(),
        'page': pageToLoad,
      });
      final data = (res['data'] as List? ?? const [])
          .whereType<Map>()
          .map((m) => Show.fromJson(Map<String, dynamic>.from(m)))
          .toList();
      if (!mounted) return;
      setState(() {
        results = reset ? data : [...results, ...data];
        hasMore = res['hasMore'] == true;
        total = res['total'] is num ? (res['total'] as num).toInt() : null;
        page = pageToLoad;
        loading = false;
        loadingMore = false;
      });
    } on ApiException catch (e) {
      if (e.isProviderAuth && mounted) {
        final ok = await promptProviderAuth(
          context,
          providerId: e.provider ?? provider,
          info: _currentProviderInfo,
        );
        if (ok && mounted) {
          await _search(reset: reset);
          return;
        }
      }
      if (!mounted) return;
      setState(() {
        error = '$e';
        loading = false;
        loadingMore = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        error = '$e';
        loading = false;
        loadingMore = false;
      });
    }
  }

  void _submit() {
    submittedQuery = q.text;
    submittedStudio = studioCtrl.text;
    _search(reset: true);
  }

  Future<void> _loadMore() async {
    if (loading || loadingMore || !hasMore) return;
    page += 1;
    await _search(reset: false);
  }

  Future<void> _open(Show show) async {
    if (category == 'adult') {
      if (!mounted) return;
      Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => PlayerScreen(
            show: show,
            episodeNumber: '1',
            episodes: const ['1'],
            mode: 'sub',
            provider: provider,
            providers: _catalogProviders,
            isMature: true,
            matureProvider: provider,
            matureNativeId: show.id,
          ),
        ),
      );
      return;
    }
    final id = show.id;
    if (provider == 'mal') return;
    if (RegExp(r'^\d+$').hasMatch(id)) {
      if (!mounted) return;
      Navigator.of(
        context,
      ).push(MaterialPageRoute(builder: (_) => AnimeDetailScreen(show: show)));
      return;
    }
    try {
      if (provider != 'anilist') {
        final allocated = await DangoApi.I.matureAllocate({
          'provider': provider,
          'nativeId': id,
          'title': show.name,
          'thumbnail': show.thumbnail ?? '',
        });
        final newId = allocated['id'];
        if (newId != null && mounted) {
          Navigator.of(context).push(
            MaterialPageRoute(
              builder: (_) =>
                  AnimeDetailScreen(show: show.copyWith(id: '$newId')),
            ),
          );
        }
        return;
      }
      final resolved = await DangoApi.I.matureResolve(show.name);
      final rid = resolved['id'];
      if (rid != null && mounted) {
        Navigator.of(context).push(
          MaterialPageRoute(
            builder: (_) => AnimeDetailScreen(show: show.copyWith(id: '$rid')),
          ),
        );
      }
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('Could not open: $e')));
    }
  }

  Widget _dd(
    String value,
    Map<String, String> options,
    ValueChanged<String> onChanged,
  ) {
    if (options.isEmpty) return const SizedBox.shrink();
    return FilterDropdown<String>(
      value: value,
      options: options,
      onChanged: onChanged,
      width: 170,
    );
  }

  @override
  Widget build(BuildContext context) {
    final opts = providerOptions;
    final narrow = MediaQuery.sizeOf(context).width < Breakpoints.mobile;
    final scheme = Theme.of(context).colorScheme;
    final genres = _strList(providerFilter['genres']);
    final orders = _strList(providerFilter['orders']);
    final sorts = _strList(providerFilter['sorts']);
    final genreSupported =
        !isMeta && (caps['genre'] == true || genres.isNotEmpty);
    final orderSupported =
        !isMeta && (caps['order'] == true || orders.isNotEmpty);
    final sortSupported = !isMeta && (caps['sort'] == true || sorts.isNotEmpty);
    final studioSupported = !isMeta && caps['studio'] == true;

    return RefreshIndicator(
      onRefresh: _bootstrap,
      child: NotificationListener<ScrollNotification>(
        onNotification: (n) {
          if (n.metrics.pixels > n.metrics.maxScrollExtent - 400) _loadMore();
          return false;
        },
        child: CustomScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          slivers: [
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
              sliver: SliverToBoxAdapter(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Mature',
                      style: Theme.of(context).textTheme.headlineSmall,
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Browse 18+ titles across AniList and streaming providers',
                      style: Theme.of(context).textTheme.bodyMedium
                          ?.copyWith(color: scheme.onSurfaceVariant),
                    ),
                    const SizedBox(height: 12),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        SegmentedButton<String>(
                          segments: const [
                            ButtonSegment(
                              value: 'hentai',
                              label: Text('Hentai'),
                            ),
                            ButtonSegment(value: 'adult', label: Text('Adult')),
                          ],
                          selected: {category},
                          onSelectionChanged: (v) {
                            setState(() {
                              category = v.first;
                              _ensureProvider();
                              page = 1;
                              genre = '';
                              remoteSort = '';
                              remoteOrder = 'recent';
                              q.clear();
                              studioCtrl.clear();
                              submittedQuery = '';
                              submittedStudio = '';
                            });
                            _search(reset: true);
                          },
                        ),
                        if (opts.isNotEmpty)
                          DropdownButton<String>(
                            value: opts.any((o) => o['value'] == provider)
                                ? provider
                                : opts.first['value'],
                            isDense: true,
                            underline: const SizedBox.shrink(),
                            items: [
                              for (final o in opts)
                                DropdownMenuItem(
                                  value: o['value'],
                                  child: Text(o['label']!),
                                ),
                            ],
                            onChanged: (v) {
                              if (v == null) return;
                              setState(() {
                                provider = v;
                                page = 1;
                                genre = '';
                                remoteSort = '';
                                submittedQuery = q.text;
                              });
                              _search(reset: true);
                            },
                          ),
                        if (_currentProviderInfo?.needsAuth == true)
                          IconButton(
                            icon: const Icon(Icons.vpn_key),
                            tooltip: 'Provider auth',
                            onPressed: () async {
                              final ok = await promptProviderAuth(
                                context,
                                providerId: provider,
                                info: _currentProviderInfo,
                              );
                              if (ok && mounted) {
                                _search(reset: true);
                              }
                            },
                          ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: q,
                            decoration: const InputDecoration(
                              hintText: 'Search...',
                              isDense: true,
                              border: OutlineInputBorder(),
                            ),
                            onSubmitted: (_) => _submit(),
                          ),
                        ),
                        const SizedBox(width: 8),
                        FilledButton(
                          onPressed: _submit,
                          child: const Text('Search'),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        if (isMeta)
                          _dd(sort, sortOptions, (v) {
                            setState(() => sort = v);
                            _search(reset: true);
                          }),
                        if (isMeta)
                          _dd(status, statusOptions, (v) {
                            setState(() => status = v);
                            _search(reset: true);
                          }),
                        if (provider == 'anilist')
                          _dd(season, seasonOptions, (v) {
                            setState(() => season = v);
                            _search(reset: true);
                          }),
                        if (provider == 'anilist')
                          _dd(year, {for (final y in years) y: y}, (v) {
                            setState(() => year = v);
                            _search(reset: true);
                          }),
                        if (genreSupported)
                          _dd(
                            genre,
                            {'': 'All Genres', for (final g in genres) g: g},
                            (v) {
                              setState(() {
                                genre = v;
                                page = 1;
                                if (v.isNotEmpty) {
                                  q.clear();
                                  submittedQuery = '';
                                }
                              });
                              _search(reset: true);
                            },
                          ),
                        if (orderSupported)
                          _dd(
                            orders.contains(remoteOrder)
                                ? remoteOrder
                                : (orders.isNotEmpty
                                      ? orders.first
                                      : remoteOrder),
                            {for (final o in orders) o: o},
                            (v) {
                              setState(() {
                                remoteOrder = v;
                                page = 1;
                              });
                              _search(reset: true);
                            },
                          ),
                        if (sortSupported)
                          _dd(
                            sorts.contains(remoteSort)
                                ? remoteSort
                                : (sorts.isNotEmpty ? sorts.first : remoteSort),
                            {for (final s in sorts) s: s},
                            (v) {
                              setState(() {
                                remoteSort = v;
                                page = 1;
                              });
                              _search(reset: true);
                            },
                          ),
                      ],
                    ),
                    if (studioSupported) ...[
                      const SizedBox(height: 8),
                      TextField(
                        controller: studioCtrl,
                        decoration: const InputDecoration(
                          hintText: 'Studio name...',
                          isDense: true,
                          border: OutlineInputBorder(),
                        ),
                        onSubmitted: (_) => _submit(),
                      ),
                    ],
                    const SizedBox(height: 12),
                    if (total != null)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: Text(
                          '$total results',
                          style: TextStyle(
                            fontSize: 12,
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
            if (loading)
              const SliverToBoxAdapter(
                child: Padding(
                  padding: EdgeInsets.all(24),
                  child: Center(child: CircularProgressIndicator()),
                ),
              )
            else if (error != null)
              SliverToBoxAdapter(
                child: ErrorRetry(error!, onRetry: () => _search(reset: true)),
              )
            else if (results.isEmpty)
              const SliverToBoxAdapter(
                child: EmptyState(
                  icon: Icons.local_fire_department_outlined,
                  message: 'No results found',
                ),
              )
            else ...[
              SliverPadding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                sliver: SliverGrid(
                  gridDelegate: category == 'adult'
                      ? (narrow
                            ? const SliverGridDelegateWithFixedCrossAxisCount(
                                crossAxisCount: 2,
                                childAspectRatio: 1.25,
                                crossAxisSpacing: 10,
                                mainAxisSpacing: 10,
                              )
                            : const SliverGridDelegateWithMaxCrossAxisExtent(
                                maxCrossAxisExtent: 240,
                                childAspectRatio: 1.25,
                                crossAxisSpacing: 10,
                                mainAxisSpacing: 10,
                              ))
                      : (narrow
                            ? const SliverGridDelegateWithFixedCrossAxisCount(
                                crossAxisCount: 3,
                                childAspectRatio: 0.62,
                                crossAxisSpacing: 10,
                                mainAxisSpacing: 10,
                              )
                            : const SliverGridDelegateWithMaxCrossAxisExtent(
                                maxCrossAxisExtent: 170,
                                childAspectRatio: 0.62,
                                crossAxisSpacing: 10,
                                mainAxisSpacing: 10,
                              )),
                  delegate: SliverChildBuilderDelegate((context, i) {
                    final show = results[i];
                    return ShowCard(
                      show,
                      onTap: () => _open(show),
                      animationIndex: i,
                    );
                  }, childCount: results.length),
                ),
              ),
              SliverToBoxAdapter(
                child: LoadMoreIndicator(visible: loadingMore),
              ),
            ],
            const SliverToBoxAdapter(child: SizedBox(height: 16)),
          ],
        ),
      ),
    );
  }
}
