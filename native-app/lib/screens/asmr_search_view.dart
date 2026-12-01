import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../core/api.dart';
import '../core/app_scope.dart';
import '../core/models.dart';
import '../widgets/common.dart';

class AsmrSearchView extends StatefulWidget {
  const AsmrSearchView({super.key});
  @override
  State<AsmrSearchView> createState() => _AsmrSearchViewState();
}

class _AsmrSearchViewState extends State<AsmrSearchView> {
  final q = TextEditingController();
  Timer? debounce;
  List<AsmrWork>? results;
  String? error;
  bool loading = true, loadingMore = false, hasMore = false;
  int page = 1;
  String sort = 'latest', rating = 'sfw', provider = '';
  bool mature = false;
  Map<String, dynamic> filters = const {};

  String _appliedScopeQuery = '';
  bool _ready = false;

  @override
  void initState() {
    super.initState();
    q.addListener(_onChanged);
    DangoApi.I.getPref('agreedToViewMature').then((v) {
      if (mounted) setState(() => mature = v == 'true');
    });
    _loadFilters();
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

  Future<void> _loadFilters() async {
    try {
      final f = await DangoApi.I.asmrFilters(provider: provider);
      if (mounted) setState(() => filters = f);
    } catch (_) {}
  }

  List<Map<String, String>> get _sortOptions {
    final groups = (filters['sortGroups'] as List?) ?? const [];
    final out = <Map<String, String>>[];
    for (final g in groups.whereType<Map>()) {
      for (final o in ((g['options'] as List?) ?? const []).whereType<Map>()) {
        out.add({'value': '${o['value']}', 'label': '${o['label']}'});
      }
    }
    return out.isEmpty
        ? const [
            {'value': 'latest', 'label': 'Latest'},
          ]
        : out;
  }

  List<Map<String, String>> get _ratingOptions {
    final list = mature
        ? ((filters['ratingOptions'] as List?) ??
              (filters['safeRatingOptions'] as List?) ??
              const [])
        : ((filters['safeRatingOptions'] as List?) ??
              (filters['ratingOptions'] as List?) ??
              const []);
    final out = list
        .whereType<Map>()
        .map((o) => {'value': '${o['value']}', 'label': '${o['label']}'})
        .where((o) => mature || (o['value'] != 'r-18' && o['value'] != 'r18'))
        .toList();
    return out.isEmpty
        ? const [
            {'value': 'sfw', 'label': 'All Ages'},
          ]
        : out;
  }

  Future<void> _search({bool reset = true}) async {
    if (reset) {
      setState(() {
        loading = true;
        error = null;
        page = 1;
        hasMore = false;
      });
    }
    try {
      final safeRating = _ratingOptions.any((o) => o['value'] == rating)
          ? rating
          : (_ratingOptions.any((o) => o['value'] == 'sfw')
                ? 'sfw'
                : (_ratingOptions.firstOrNull?['value'] ?? 'sfw'));
      final r = await DangoApi.I.asmrBrowse(
        q: q.text.trim(),
        page: reset ? 1 : page,
        sort: sort,
        rating: safeRating,
        provider: provider,
        allowAdult: mature,
      );
      if (!mounted) return;
      setState(() {
        results = r.shows.toList();
        page = 1;
        hasMore = r.hasNext;
        loading = false;
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          error = '$e';
          loading = false;
        });
      }
    }
  }

  Future<void> _loadMore() async {
    if (loadingMore || results == null || !hasMore) return;
    setState(() => loadingMore = true);
    try {
      final next = page + 1;
      final safeRating = _ratingOptions.any((o) => o['value'] == rating)
          ? rating
          : (_ratingOptions.any((o) => o['value'] == 'sfw')
                ? 'sfw'
                : (_ratingOptions.firstOrNull?['value'] ?? 'sfw'));
      final r = await DangoApi.I.asmrBrowse(
        q: q.text.trim(),
        page: next,
        sort: sort,
        rating: safeRating,
        provider: provider,
        allowAdult: mature,
      );
      if (!mounted) return;
      setState(() {
        results!.addAll(r.shows);
        page = next;
        hasMore = r.hasNext;
        loadingMore = false;
      });
    } catch (_) {
      if (mounted) setState(() => loadingMore = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final sortOpts = _sortOptions;
    final ratingOpts = _ratingOptions;
    if (!sortOpts.any((o) => o['value'] == sort)) {
      sort = sortOpts.first['value']!;
    }
    if (!ratingOpts.any((o) => o['value'] == rating)) {
      rating = ratingOpts.any((o) => o['value'] == 'sfw')
          ? 'sfw'
          : (ratingOpts.any((o) => o['value'] == 'all-ages')
                ? 'all-ages'
                : ratingOpts.first['value']!);
    }
    final safeRating = ratingOpts.any((o) => o['value'] == rating)
        ? rating
        : (ratingOpts.first['value'] ?? 'sfw');
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
          child: Column(
            children: [
              TextField(
                controller: q,
                decoration: const InputDecoration(
                  hintText: 'Search ASMR...',
                  prefixIcon: Icon(Icons.search),
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
                onSubmitted: (_) => _search(),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  SizedBox(
                    width: 170,
                    child: DropdownButtonFormField<String>(
                      initialValue: sort,
                      isDense: true,
                      decoration: const InputDecoration(
                        labelText: 'Sort',
                        border: OutlineInputBorder(),
                      ),
                      items: [
                        for (final o in sortOpts)
                          DropdownMenuItem(
                            value: o['value'],
                            child: Text(
                              o['label']!,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                      ],
                      onChanged: (v) {
                        if (v == null) return;
                        setState(() => sort = v);
                        _search();
                      },
                    ),
                  ),
                  SizedBox(
                    width: 140,
                    child: DropdownButtonFormField<String>(
                      initialValue: safeRating,
                      isDense: true,
                      decoration: const InputDecoration(
                        labelText: 'Type',
                        border: OutlineInputBorder(),
                      ),
                      items: [
                        for (final o in ratingOpts)
                          DropdownMenuItem(
                            value: o['value'],
                            child: Text(
                              o['label']!,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                      ],
                      onChanged: (v) {
                        if (v == null) return;
                        setState(() => rating = v);
                        _search();
                      },
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        Expanded(
          child: error != null
              ? ErrorRetry(error!, onRetry: _search)
              : loading
              ? const Center(child: CircularProgressIndicator())
              : (results == null || results!.isEmpty)
              ? const Center(child: Text('No works found.'))
              : NotificationListener<ScrollNotification>(
                  onNotification: (n) {
                    if (n.metrics.pixels > n.metrics.maxScrollExtent - 400) {
                      _loadMore();
                    }
                    return false;
                  },
                  child: ListView.separated(
                    padding: const EdgeInsets.all(16),
                    itemCount: results!.length + (loadingMore ? 1 : 0),
                    separatorBuilder: (_, _) => const SizedBox(height: 10),
                    itemBuilder: (_, i) {
                      if (i >= results!.length) {
                        return const Center(
                          child: Padding(
                            padding: EdgeInsets.all(8),
                            child: CircularProgressIndicator(strokeWidth: 2),
                          ),
                        );
                      }
                      final w = results![i];
                      return AsmrWorkCard(w, badge: w.rjCode, listMode: true);
                    },
                  ),
                ),
        ),
      ],
    );
  }
}
