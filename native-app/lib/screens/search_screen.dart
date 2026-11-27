import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../core/api.dart';
import '../core/app_scope.dart';
import '../core/models.dart';
import '../widgets/common.dart';
import 'tv_search_view.dart';

class SearchScreen extends StatefulWidget {
  const SearchScreen({super.key});

  @override
  State<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends State<SearchScreen> {
  final controller = TextEditingController();
  Timer? debounce;
  List<Show>? results;
  String? error;
  String type = '';
  String sortBy = 'POPULARITY_DESC';
  int page = 1;
  bool hasMore = false;
  bool loadingMore = false;

  static const types = ['', 'TV', 'TV_SHORT', 'MOVIE', 'OVA', 'ONA', 'SPECIAL'];
  static const sorts = [
    '',
    'POPULARITY_DESC',
    'TRENDING_DESC',
    'SCORE_DESC',
    'START_DATE_DESC',
  ];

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
    final q = controller.text.trim();
    setState(() => error = null);
    try {
      final list = await DangoApi.I.search(q: q, type: type, sortBy: sortBy);
      if (!mounted) return;
      setState(() {
        results = list;
        page = 1;
        hasMore = list.length >= 14;
      });
    } on ApiException catch (e) {
      if (e.isLanAuth || e.isProfileAuth) rethrow;
      setState(() => error = e.message);
    } catch (e) {
      setState(() => error = '$e');
    }
  }

  Future<void> _loadMore() async {
    if (loadingMore || results == null || !hasMore) return;
    setState(() => loadingMore = true);
    try {
      final list = await DangoApi.I.search(
        q: controller.text.trim(),
        page: page + 1,
        type: type,
        sortBy: sortBy,
      );
      if (!mounted) return;
      setState(() {
        results!.addAll(list);
        page++;
        hasMore = list.length >= 14;
        loadingMore = false;
      });
    } catch (_) {
      if (mounted) setState(() => loadingMore = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (AppContentScope.of(context).contentType == AppContentType.tv) {
      return const TvSearchView();
    }
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
          child: Row(
            children: [
              Expanded(
                child: TextField(
                  controller: controller,
                  decoration: const InputDecoration(
                    hintText: 'Search anime…',
                    prefixIcon: Icon(Icons.search),
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              DropdownButton<String>(
                value: type,
                hint: const Text('Type'),
                items: types
                    .map(
                      (t) => DropdownMenuItem(
                        value: t,
                        child: Text(t.isEmpty ? 'All' : t),
                      ),
                    )
                    .toList(),
                onChanged: (v) {
                  setState(() => type = v ?? '');
                  _search();
                },
              ),
              const SizedBox(width: 8),
              DropdownButton<String>(
                value: sortBy,
                hint: const Text('Sort'),
                items: sorts
                    .map(
                      (s) => DropdownMenuItem(
                        value: s,
                        child: Text(
                          s.isEmpty
                              ? 'Relevance'
                              : s.replaceAll('_DESC', '').toLowerCase(),
                        ),
                      ),
                    )
                    .toList(),
                onChanged: (v) {
                  setState(() => sortBy = v ?? '');
                  _search();
                },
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
