import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../core/api.dart';
import '../core/app_scope.dart';
import '../core/breakpoints.dart';
import '../core/models.dart';
import '../widgets/common.dart';
import 'asmr_search_view.dart';
import 'manga_search_view.dart';
import 'tv_search_view.dart';

class SearchScreen extends StatefulWidget {
  const SearchScreen({super.key});
  @override
  State<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends State<SearchScreen> {
  final q = TextEditingController();
  Timer? debounce;
  int _req = 0;
  List<Show>? results;
  String? error;
  bool loadingMore = false, hasMore = false;
  int page = 1;
  bool showFilters = false;
  String type = 'ALL',
      status = '',
      season = 'ALL',
      year = 'ALL',
      country = 'ALL',
      sortBy = 'POPULARITY_DESC';
  final Map<String, String> gState = {}; // include/exclude
  List<String> genres = const [];

  static const types = {
    'ALL': 'All Types',
    'TV': 'TV Series',
    'Movie': 'Movie',
    'OVA': 'OVA',
    'ONA': 'ONA',
    'TV_SHORT': 'TV Short',
    'SPECIAL': 'Special',
  };
  static const statuses = {
    '': 'All Status',
    'RELEASING': 'Currently Airing',
    'FINISHED': 'Finished',
    'NOT_YET_RELEASED': 'Not Yet Released',
    'CANCELLED': 'Cancelled',
    'HIATUS': 'Hiatus',
  };
  static const seasons = {
    'ALL': 'All Seasons',
    'WINTER': 'Winter',
    'SPRING': 'Spring',
    'SUMMER': 'Summer',
    'FALL': 'Fall',
  };
  static const countries = {
    'ALL': 'All Countries',
    'JP': 'Japan',
    'CN': 'China',
  };
  static const sorts = {
    'POPULARITY_DESC': 'Popularity',
    'TRENDING_DESC': 'Trending',
    'SCORE_DESC': 'Score',
    'START_DATE_DESC': 'Newest',
    'START_DATE_ASC': 'Oldest',
    'EPISODES_DESC': 'Most Episodes',
    'FAVOURITES_DESC': 'Favourites',
  };
  List<String> get years => [
    'ALL',
    for (var y = DateTime.now().year; y >= 1980; y--) '$y',
  ];

  String _appliedScopeQuery = '';
  bool _ready = false;

  @override
  void initState() {
    super.initState();
    q.addListener(_onChanged);
    _loadGenres();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final sq = AppContentScope.of(context).searchQuery;
    if (!_ready) {
      _ready = true;
      _appliedScopeQuery = sq;
      if (sq.isNotEmpty) {
        q.text = sq;
        q.selection = TextSelection.collapsed(offset: q.text.length);
      }
      debounce?.cancel();
      _search();
      return;
    }
    if (sq != _appliedScopeQuery) {
      _appliedScopeQuery = sq;
      q.text = sq;
      q.selection = TextSelection.collapsed(offset: q.text.length);
      debounce?.cancel();
      _search(reset: true);
    }
  }

  void _onChanged() {
    setState(() {});
    debounce?.cancel();
    debounce = Timer(
      const Duration(milliseconds: 400),
      () => _search(reset: true),
    );
  }

  @override
  void dispose() {
    q.dispose();
    debounce?.cancel();
    super.dispose();
  }

  Future<void> _loadGenres() async {
    try {
      final d = await DangoApi.I.genresAndTags();
      final g =
          (d['genres'] as List?)?.map((e) => e.toString()).toList() ??
          const <String>[];
      if (mounted) setState(() => genres = g);
    } catch (_) {}
  }

  Future<void> _search({bool reset = true}) async {
    final req = ++_req;
    if (reset) {
      setState(() {
        error = null;
        page = 1;
        hasMore = false;
        loadingMore = false;
      });
    }
    try {
      final list = await DangoApi.I.search(
        q: q.text.trim(),
        page: reset ? 1 : page,
        type: type == 'ALL' ? null : type,
        status: status.isEmpty ? null : status,
        season: season == 'ALL' ? null : season,
        year: year == 'ALL' ? null : year,
        country: country == 'ALL' ? null : country,
        sortBy: sortBy,
        genres: gState.entries
            .where((e) => e.value == 'include')
            .map((e) => e.key)
            .join(','),
        excludeGenres: gState.entries
            .where((e) => e.value == 'exclude')
            .map((e) => e.key)
            .join(','),
      );
      if (!mounted || req != _req) return;
      setState(() {
        results = list;
        page = 1;
        hasMore = list.length >= 24;
      });
    } on ApiException catch (e) {
      if (e.isLanAuth || e.isProfileAuth) rethrow;
      if (mounted && req == _req) setState(() => error = e.message);
    } catch (e) {
      if (mounted && req == _req) setState(() => error = '$e');
    }
  }

  Future<void> _loadMore() async {
    if (loadingMore || results == null || !hasMore) return;
    final req = _req;
    setState(() => loadingMore = true);
    try {
      final next = page + 1;
      final list = await DangoApi.I.search(
        q: q.text.trim(),
        page: next,
        type: type == 'ALL' ? null : type,
        status: status.isEmpty ? null : status,
        season: season == 'ALL' ? null : season,
        year: year == 'ALL' ? null : year,
        country: country == 'ALL' ? null : country,
        sortBy: sortBy,
        genres: gState.entries
            .where((e) => e.value == 'include')
            .map((e) => e.key)
            .join(','),
        excludeGenres: gState.entries
            .where((e) => e.value == 'exclude')
            .map((e) => e.key)
            .join(','),
      );
      if (!mounted || req != _req) return;
      setState(() {
        results!.addAll(list);
        page = next;
        hasMore = list.length >= 24;
        loadingMore = false;
      });
    } catch (_) {
      if (mounted && req == _req) setState(() => loadingMore = false);
    }
  }

  void _toggleGenre(String g) {
    setState(() {
      final c = gState[g];
      if (c == 'include') {
        gState[g] = 'exclude';
      } else if (c == 'exclude') {
        gState.remove(g);
      } else {
        gState[g] = 'include';
      }
    });
    _search();
  }

  void _reset() {
    setState(() {
      type = 'ALL';
      status = '';
      season = 'ALL';
      year = 'ALL';
      country = 'ALL';
      sortBy = 'POPULARITY_DESC';
      gState.clear();
    });
    _search();
  }

  Widget _dd(
    String value,
    Map<String, String> opts,
    ValueChanged<String> onChanged, {
    String? label,
  }) => FilterDropdown<String>(
    value: value,
    options: opts,
    onChanged: onChanged,
    label: label,
    width: label == null ? null : 170,
  );

  @override
  Widget build(BuildContext context) {
    final ct = AppContentScope.of(context).contentType;
    if (ct == AppContentType.tv) return const TvSearchView();
    if (ct == AppContentType.asmr) return const AsmrSearchView();
    if (ct == AppContentType.manga) return const MangaSearchView();
    final scheme = Theme.of(context).colorScheme;
    final chips = <Widget>[
      if (type != 'ALL')
        InputChip(
          label: Text('Type: ${types[type] ?? type}'),
          onDeleted: () {
            setState(() => type = 'ALL');
            _search();
          },
        ),
      if (status.isNotEmpty)
        InputChip(
          label: Text('Status: ${statuses[status] ?? status}'),
          onDeleted: () {
            setState(() => status = '');
            _search();
          },
        ),
      if (season != 'ALL')
        InputChip(
          label: Text('Season: ${seasons[season] ?? season}'),
          onDeleted: () {
            setState(() => season = 'ALL');
            _search();
          },
        ),
      if (year != 'ALL')
        InputChip(
          label: Text('Year: $year'),
          onDeleted: () {
            setState(() => year = 'ALL');
            _search();
          },
        ),
      if (country != 'ALL')
        InputChip(
          label: Text('Country: ${countries[country] ?? country}'),
          onDeleted: () {
            setState(() => country = 'ALL');
            _search();
          },
        ),
      for (final e in gState.entries)
        InputChip(
          label: Text('${e.value == 'include' ? '+' : '-'} ${e.key}'),
          onDeleted: () {
            setState(() => gState.remove(e.key));
            _search();
          },
          backgroundColor: e.value == 'exclude' ? scheme.errorContainer : null,
        ),
    ];
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
          child: Column(
            children: [
              LayoutBuilder(
                builder: (context, c) {
                  final field = TextField(
                    controller: q,
                    decoration: InputDecoration(
                      hintText: 'Search anime...',
                      prefixIcon: const Icon(Icons.search),
                      suffixIcon: q.text.isEmpty
                          ? null
                          : IconButton(
                              tooltip: 'Clear',
                              icon: const Icon(Icons.clear, size: 18),
                              onPressed: () {
                                q.clear();
                                _search();
                              },
                            ),
                      border: const OutlineInputBorder(),
                      isDense: true,
                    ),
                    onSubmitted: (_) => _search(),
                  );
                  final actions = Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      FilledButton(
                        onPressed: _search,
                        child: const Text('Search'),
                      ),
                      const SizedBox(width: 4),
                      IconButton.filledTonal(
                        tooltip: 'Filters',
                        icon: Icon(
                          showFilters ? Icons.filter_alt_off : Icons.filter_alt,
                        ),
                        onPressed: () =>
                            setState(() => showFilters = !showFilters),
                      ),
                    ],
                  );
                  if (c.maxWidth < Breakpoints.compact) {
                    return Column(
                      children: [
                        field,
                        const SizedBox(height: 8),
                        Align(alignment: Alignment.centerRight, child: actions),
                      ],
                    );
                  }
                  return Row(
                    children: [
                      Expanded(child: field),
                      const SizedBox(width: 8),
                      actions,
                    ],
                  );
                },
              ),
              if (showFilters) ...[
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    _dd(
                      type,
                      types,
                      (v) => setState(() => type = v),
                      label: 'Type',
                    ),
                    _dd(
                      status,
                      statuses,
                      (v) => setState(() => status = v),
                      label: 'Status',
                    ),
                    _dd(
                      season,
                      seasons,
                      (v) => setState(() => season = v),
                      label: 'Season',
                    ),
                    _dd(
                      year,
                      {for (final y in years) y: y == 'ALL' ? 'All Years' : y},
                      (v) => setState(() => year = v),
                      label: 'Year',
                    ),
                    _dd(
                      country,
                      countries,
                      (v) => setState(() => country = v),
                      label: 'Country',
                    ),
                    _dd(
                      sortBy,
                      sorts,
                      (v) => setState(() => sortBy = v),
                      label: 'Sort',
                    ),
                  ],
                ),
                if (genres.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: [
                          for (final g in genres)
                            Padding(
                              padding: const EdgeInsets.only(right: 6),
                              child: FilterChip(
                                label: Text(
                                  (gState[g] == 'include'
                                          ? '+ '
                                          : gState[g] == 'exclude'
                                          ? '- '
                                          : '') +
                                      g,
                                ),
                                selected: gState.containsKey(g),
                                selectedColor: gState[g] == 'exclude'
                                    ? scheme.errorContainer
                                    : scheme.primaryContainer,
                                onSelected: (_) => _toggleGenre(g),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                Row(
                  children: [
                    TextButton(
                      onPressed: _reset,
                      child: const Text('Reset All'),
                    ),
                    const Spacer(),
                    FilledButton.tonal(
                      onPressed: _search,
                      child: const Text('Apply Filters'),
                    ),
                  ],
                ),
              ],
              if (chips.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: SizedBox(
                    width: double.infinity,
                    child: Wrap(spacing: 6, runSpacing: 6, children: chips),
                  ),
                ),
            ],
          ),
        ),
        Expanded(
          child: error != null
              ? ErrorRetry(error!, onRetry: _search)
              : results == null
              ? const Center(child: CircularProgressIndicator())
              : results!.isEmpty
              ? const EmptyState(
                  icon: Icons.search_off,
                  message: 'No results found',
                  hint: 'Try a different title or filter.',
                )
              : NotificationListener<ScrollNotification>(
                  onNotification: (n) {
                    if (n.metrics.pixels > n.metrics.maxScrollExtent - 400) {
                      _loadMore();
                    }
                    return false;
                  },
                  child: Column(
                    children: [
                      Expanded(child: ShowGrid(results!)),
                      LoadMoreIndicator(visible: loadingMore),
                    ],
                  ),
                ),
        ),
      ],
    );
  }
}
