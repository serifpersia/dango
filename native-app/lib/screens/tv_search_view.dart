import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../core/api.dart';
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
  final controller = TextEditingController();
  Timer? debounce;

  List<Show>? results;
  String? error;
  String type = 'multi';
  String genre = '';
  String year = 'ALL';
  String sortBy = 'popularity.desc';
  int page = 1;
  bool hasMore = false;
  bool loadingMore = false;

  Map<String, String> get _genreOptions {
    final all = <String, String>{};
    if (type != 'movie') all.addAll(_tvGenres);
    if (type != 'tv') all.addAll(_movieGenres);
    return {'': 'All Genres', ...all};
  }

  Map<String, String> get _yearOptions {
    final now = DateTime.now().year;
    return {'ALL': 'All Years', for (var y = now; y >= 1980; y--) '$y': '$y'};
  }

  @override
  void initState() {
    super.initState();
    controller.addListener(_onChanged);
    _search();
  }

  void _onChanged() {
    debounce?.cancel();
    debounce = Timer(const Duration(milliseconds: 400), _search);
  }

  Future<void> _search() async {
    setState(() => error = null);
    try {
      final list = await DangoApi.I.tvSearch(
        q: controller.text.trim(),
        type: type,
        genre: genre,
        year: year == 'ALL' ? '' : year,
        sortBy: sortBy,
      );
      if (!mounted) return;
      setState(() {
        results = list;
        page = 1;
        hasMore = list.length >= 20;
      });
    } on ApiException catch (e) {
      if (e.isLanAuth || e.isProfileAuth) rethrow;
      if (!mounted) return;
      setState(() => error = e.message);
    } catch (e) {
      if (!mounted) return;
      setState(() => error = '$e');
    }
  }

  Future<void> _loadMore() async {
    if (loadingMore || results == null || !hasMore) return;
    setState(() => loadingMore = true);
    try {
      final list = await DangoApi.I.tvSearch(
        q: controller.text.trim(),
        type: type,
        genre: genre,
        year: year == 'ALL' ? '' : year,
        sortBy: sortBy,
        page: page + 1,
      );
      if (!mounted) return;
      setState(() {
        results!.addAll(list);
        page++;
        hasMore = list.length >= 20;
        loadingMore = false;
      });
    } catch (_) {
      if (mounted) setState(() => loadingMore = false);
    }
  }

  void _apply(VoidCallback change) {
    setState(change);
    _search();
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TextField(
                controller: controller,
                decoration: const InputDecoration(
                  hintText: 'Search TV & movies...',
                  prefixIcon: Icon(Icons.search),
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  DropdownButton<String>(
                    value: type,
                    isDense: true,
                    items: [
                      for (final e in _types.entries)
                        DropdownMenuItem(value: e.key, child: Text(e.value)),
                    ],
                    onChanged: (v) {
                      if (v == null) return;
                      _apply(() {
                        type = v;
                        genre = '';
                      });
                    },
                  ),
                  DropdownButton<String>(
                    value: genre,
                    isDense: true,
                    items: [
                      for (final e in _genreOptions.entries)
                        DropdownMenuItem(value: e.key, child: Text(e.value)),
                    ],
                    onChanged: (v) => _apply(() => genre = v ?? ''),
                  ),
                  DropdownButton<String>(
                    value: year,
                    isDense: true,
                    items: [
                      for (final e in _yearOptions.entries)
                        DropdownMenuItem(value: e.key, child: Text(e.value)),
                    ],
                    onChanged: (v) => _apply(() => year = v ?? 'ALL'),
                  ),
                  DropdownButton<String>(
                    value: sortBy,
                    isDense: true,
                    items: [
                      for (final e in _sorts.entries)
                        DropdownMenuItem(value: e.key, child: Text(e.value)),
                    ],
                    onChanged: (v) =>
                        _apply(() => sortBy = v ?? 'popularity.desc'),
                  ),
                ],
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
              ? const Center(child: Text('No results found.'))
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
      ],
    );
  }

  @override
  void dispose() {
    controller.dispose();
    debounce?.cancel();
    super.dispose();
  }
}
