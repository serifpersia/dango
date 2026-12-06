import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../core/api.dart';
import '../core/app_scope.dart';
import '../core/models.dart';
import '../widgets/common.dart';

const _tvGenres = {
  '10759': 'Action & Adventure',
  '16': 'Animation',
  '35': 'Comedy',
  '80': 'Crime',
  '99': 'Documentary',
  '18': 'Drama',
  '10751': 'Family',
  '10762': 'Kids',
  '9648': 'Mystery',
  '10765': 'Sci-Fi & Fantasy',
  '37': 'Western',
};
const _movieGenres = {
  '28': 'Action',
  '12': 'Adventure',
  '16': 'Animation',
  '35': 'Comedy',
  '80': 'Crime',
  '99': 'Documentary',
  '18': 'Drama',
  '10751': 'Family',
  '14': 'Fantasy',
  '36': 'History',
  '27': 'Horror',
  '9648': 'Mystery',
  '10749': 'Romance',
  '878': 'Sci-Fi',
  '53': 'Thriller',
  '10752': 'War',
  '37': 'Western',
};
const _types = {'multi': 'All', 'tv': 'TV Shows', 'movie': 'Movies'};
const _sorts = {
  'popularity.desc': 'Popularity',
  'vote_average.desc': 'Top Rated',
  'primary_release_date.desc': 'Newest',
  'primary_release_date.asc': 'Oldest',
  'vote_count.desc': 'Most Voted',
};

class TvSearchView extends StatefulWidget {
  const TvSearchView({super.key});
  @override
  State<TvSearchView> createState() => _TvSearchViewState();
}

class _TvSearchViewState extends State<TvSearchView> {
  final q = TextEditingController();
  Timer? debounce;
  int _req = 0;
  List<Show>? results;
  String? error;
  bool loadingMore = false, hasMore = false, showFilters = false;
  int page = 1;
  String type = 'multi', year = 'ALL', sortBy = 'popularity.desc';
  final Map<String, String> gState = {};

  Map<String, String> get genreOptions {
    final m = <String, String>{};
    if (type != 'movie') m.addAll(_tvGenres);
    if (type != 'tv') m.addAll(_movieGenres);
    return m;
  }

  List<String> get years => [
    'ALL',
    for (var y = DateTime.now().year; y >= 1980; y--) '$y',
  ];
  String get genreParam => gState.entries
      .where((e) => e.value == 'include')
      .map((e) => e.key)
      .join(',');

  String _appliedScopeQuery = '';
  bool _ready = false;

  @override
  void initState() {
    super.initState();
    q.addListener(_onChanged);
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
      final list = await DangoApi.I.tvSearch(
        q: q.text.trim(),
        page: reset ? 1 : page,
        type: type,
        genre: genreParam,
        year: year == 'ALL' ? '' : year,
        sortBy: sortBy,
      );
      if (!mounted || req != _req) return;
      setState(() {
        results = list;
        page = 1;
        hasMore = list.length >= 20;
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
      final list = await DangoApi.I.tvSearch(
        q: q.text.trim(),
        page: next,
        type: type,
        genre: genreParam,
        year: year == 'ALL' ? '' : year,
        sortBy: sortBy,
      );
      if (!mounted || req != _req) return;
      setState(() {
        results!.addAll(list);
        page = next;
        hasMore = list.length >= 20;
        loadingMore = false;
      });
    } catch (_) {
      if (mounted && req == _req) setState(() => loadingMore = false);
    }
  }

  void _toggleGenre(String id) {
    setState(() {
      final c = gState[id];
      if (c == 'include') {
        gState[id] = 'exclude';
      } else if (c == 'exclude') {
        gState.remove(id);
      } else {
        gState[id] = 'include';
      }
    });
    _search();
  }

  void _reset() {
    setState(() {
      type = 'multi';
      year = 'ALL';
      sortBy = 'popularity.desc';
      gState.clear();
    });
    _search();
  }

  Widget _dd<T>(
    T value,
    Map<T, String> opts,
    ValueChanged<T> onChanged, {
    String? label,
    double? width,
  }) => SizedBox(
    width: width,
    child: InputDecorator(
      decoration: InputDecoration(
        labelText: label,
        isDense: true,
        border: const OutlineInputBorder(),
        contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      ),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<T>(
          value: opts.containsKey(value) ? value : opts.keys.first,
          isDense: true,
          isExpanded: true,
          items: [
            for (final e in opts.entries)
              DropdownMenuItem(
                value: e.key,
                child: Text(e.value, overflow: TextOverflow.ellipsis),
              ),
          ],
          onChanged: (v) {
            if (v != null) onChanged(v);
          },
        ),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final chips = <Widget>[
      for (final e in gState.entries)
        InputChip(
          label: Text(
            '${e.value == 'include' ? '+' : '-'} ${genreOptions[e.key] ?? e.key}',
          ),
          onDeleted: () {
            setState(() => gState.remove(e.key));
            _search();
          },
          backgroundColor: e.value == 'exclude' ? scheme.errorContainer : null,
        ),
      if (year != 'ALL')
        InputChip(
          label: Text('Year: $year'),
          onDeleted: () {
            setState(() => year = 'ALL');
            _search();
          },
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
                  final narrow = c.maxWidth < 560;
                  final field = TextField(
                    controller: q,
                    decoration: const InputDecoration(
                      hintText: 'Search TV & movies...',
                      prefixIcon: Icon(Icons.search),
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                    onSubmitted: (_) => _search(),
                  );
                  final typeDd = _dd(type, _types, (v) {
                    setState(() {
                      type = v;
                      gState.removeWhere(
                        (k, _) => !genreOptions.containsKey(k),
                      );
                    });
                    _search();
                  }, width: narrow ? 150 : 170);
                  final filterBtn = IconButton.filledTonal(
                    icon: Icon(
                      showFilters ? Icons.filter_alt_off : Icons.filter_alt,
                    ),
                    onPressed: () => setState(() => showFilters = !showFilters),
                  );
                  if (narrow) {
                    return Column(
                      children: [
                        field,
                        const SizedBox(height: 8),
                        Row(
                          children: [
                            Expanded(child: typeDd),
                            const SizedBox(width: 8),
                            filterBtn,
                          ],
                        ),
                      ],
                    );
                  }
                  return Row(
                    children: [
                      Expanded(child: field),
                      const SizedBox(width: 8),
                      typeDd,
                      const SizedBox(width: 4),
                      filterBtn,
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
                      year,
                      {for (final y in years) y: y == 'ALL' ? 'All Years' : y},
                      (v) {
                        setState(() => year = v);
                        _search();
                      },
                      label: 'Year',
                      width: 170,
                    ),
                    _dd(
                      sortBy,
                      _sorts,
                      (v) {
                        setState(() => sortBy = v);
                        _search();
                      },
                      label: 'Sort By',
                      width: 170,
                    ),
                  ],
                ),
                if (genreOptions.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: SizedBox(
                      height: 40,
                      child: ListView(
                        scrollDirection: Axis.horizontal,
                        children: [
                          for (final e in genreOptions.entries)
                            Padding(
                              padding: const EdgeInsets.only(right: 6),
                              child: FilterChip(
                                label: Text(
                                  (gState[e.key] == 'include'
                                          ? '+ '
                                          : gState[e.key] == 'exclude'
                                          ? '- '
                                          : '') +
                                      e.value,
                                ),
                                selected: gState.containsKey(e.key),
                                selectedColor: gState[e.key] == 'exclude'
                                    ? scheme.errorContainer
                                    : scheme.primaryContainer,
                                onSelected: (_) => _toggleGenre(e.key),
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
                  child: ShowGrid(results!),
                ),
        ),
        if (loadingMore)
          const Padding(
            padding: EdgeInsets.all(8),
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
      ],
    );
  }
}
