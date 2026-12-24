import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../core/api.dart';
import '../core/app_scope.dart';
import '../core/models.dart';
import '../core/refresh_bus.dart';
import '../widgets/common.dart';

class MangaSearchView extends StatefulWidget {
  const MangaSearchView({super.key});
  @override
  State<MangaSearchView> createState() => _MangaSearchViewState();
}

class _MangaSearchViewState extends State<MangaSearchView> {
  final q = TextEditingController();
  Timer? debounce;
  int _req = 0;
  List<Show>? results;
  String? error;
  bool loadingMore = false, hasMore = false, showFilters = false;
  int page = 1;

  String provider = '';
  List<ProviderInfo> providers = const [];
  bool consent = false;

  Map<String, String> sortOptions = const {};
  Map<String, String> statusOptions = const {};
  Map<String, String> typeOptions = const {};
  Map<String, String> ratingOptions = const {};
  String sortBy = 'popular';
  String status = '';
  String type = '';
  String rating = 'safe';

  String _appliedScopeQuery = '';
  bool _ready = false;

  Map<String, String> get _effectiveRatingOptions =>
      consent && ratingOptions.isNotEmpty
      ? ratingOptions
      : (ratingOptions.isNotEmpty ? {'safe': 'Safe'} : const {});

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
      _init();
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

  Future<void> _init() async {
    try {
      final results = await Future.wait<dynamic>([
        DangoApi.I.providers(kind: 'manga'),
        DangoApi.I.getPref('mangaPreferredProvider'),
        DangoApi.I.getPref('agreedToViewMature'),
      ]);
      if (!mounted) return;
      final provs = results[0] as List<ProviderInfo>;
      final stored = (results[1] as String?) ?? '';
      setState(() {
        providers = provs;
        consent = results[2] == 'true';
        if (stored.isNotEmpty && provs.any((e) => e.id == stored)) {
          provider = stored;
        }
      });
    } catch (_) {}
    await _loadFilters();
    if (mounted) _search(reset: true);
  }

  Future<void> _loadFilters() async {
    try {
      final data = await DangoApi.I.mangaFilters(provider: provider);
      if (!mounted) return;
      Map<String, String> opts(dynamic v) {
        if (v is! List) return const {};
        return {
          for (final e in v.whereType<Map>())
            (e['value'] ?? '').toString(): (e['label'] ?? e['value'] ?? '')
                .toString(),
        }..removeWhere((k, _) => k.isEmpty);
      }

      final sorts = opts(data['sortOptions']);
      final statuses = opts(data['statusOptions']);
      final types = opts(data['typeOptions']);
      final ratings = consent
          ? opts(data['ratingOptions'])
          : opts(data['safeRatingOptions']);
      final effProvider = (data['provider'] ?? '').toString();
      setState(() {
        sortOptions = sorts;
        statusOptions = statuses;
        typeOptions = types;
        ratingOptions = ratings;
        if (sorts.isNotEmpty && !sorts.containsKey(sortBy)) {
          sortBy = sorts.keys.first;
        }
        if (statuses.isNotEmpty && !statuses.containsKey(status)) {
          status = '';
        }
        if (types.isNotEmpty && !types.containsKey(type)) {
          type = '';
        }
        if (ratings.isNotEmpty && !ratings.containsKey(rating)) {
          rating = ratings.keys.first;
        }
        if (provider.isEmpty && effProvider.isNotEmpty) {
          provider = effProvider;
        }
      });
    } catch (_) {}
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
      final r = await DangoApi.I.mangaSearch(
        provider: provider,
        q: q.text.trim(),
        page: reset ? 1 : page,
        sort: sortBy,
        status: status,
        type: type,
        rating: ratingOptions.isEmpty ? 'safe' : rating,
        mature: consent,
      );
      if (!mounted || req != _req) return;
      setState(() {
        results = r.items.map((m) => m.toShow()).toList();
        page = 1;
        hasMore = r.hasNext;
        if (provider.isEmpty && r.provider.isNotEmpty) {
          provider = r.provider;
        }
      });
    } on ApiException catch (e) {
      if (e.isLanAuth || e.isProfileAuth) rethrow;
      if (e.isProviderAuth && mounted) {
        final ok = await promptProviderAuth(
          context,
          providerId: e.provider ?? provider,
          info: _currentProviderInfo,
        );
        if (ok && mounted) {
          _search(reset: reset);
          return;
        }
      }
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
      final r = await DangoApi.I.mangaSearch(
        provider: provider,
        q: q.text.trim(),
        page: next,
        sort: sortBy,
        status: status,
        type: type,
        rating: ratingOptions.isEmpty ? 'safe' : rating,
        mature: consent,
      );
      if (!mounted || req != _req) return;
      setState(() {
        results!.addAll(r.items.map((m) => m.toShow()));
        page = next;
        hasMore = r.hasNext && r.items.isNotEmpty;
        loadingMore = false;
      });
    } catch (_) {
      if (mounted && req == _req) setState(() => loadingMore = false);
    }
  }

  Future<void> _setProvider(String p) async {
    if (p == provider) return;
    setState(() => provider = p);
    await DangoApi.I.setPref('mangaPreferredProvider', p);
    bumpLibraryRevision();
    await _loadFilters();
    if (mounted) _search(reset: true);
  }

  void _reset() {
    setState(() {
      status = '';
      type = '';
      rating = ratingOptions.containsKey('safe')
          ? 'safe'
          : (ratingOptions.keys.firstOrNull ?? 'safe');
      sortBy = sortOptions.keys.firstOrNull ?? 'popular';
    });
    _search(reset: true);
  }

  ProviderInfo? get _currentProviderInfo {
    for (final p in providers) {
      if (p.id == provider) return p;
    }
    return null;
  }

  Map<String, String> get _providerOptions {
    final m = <String, String>{'': 'Auto (first available)'};
    for (final p in providers) {
      m[p.id] = p.label;
    }
    return m;
  }

  Widget _dd(
    String value,
    Map<String, String> opts,
    ValueChanged<String> onChanged, {
    String? label,
    double? width,
  }) => FilterDropdown<String>(
    value: value,
    options: opts.isEmpty ? {'': label ?? 'Any'} : opts,
    onChanged: onChanged,
    label: label,
    width: width,
  );

  @override
  Widget build(BuildContext context) {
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
                    decoration: InputDecoration(
                      hintText: 'Search manga...',
                      prefixIcon: const Icon(Icons.search),
                      suffixIcon: q.text.isEmpty
                          ? null
                          : IconButton(
                              tooltip: 'Clear',
                              icon: const Icon(Icons.clear, size: 18),
                              onPressed: () {
                                q.clear();
                                _search(reset: true);
                              },
                            ),
                      border: const OutlineInputBorder(),
                      isDense: true,
                    ),
                    onSubmitted: (_) => _search(reset: true),
                  );
                  final providerDd = _dd(
                    provider,
                    _providerOptions,
                    _setProvider,
                    width: narrow ? 180 : 210,
                  );
                  final filterBtn = IconButton.filledTonal(
                    tooltip: 'Filters',
                    icon: Icon(
                      showFilters ? Icons.filter_alt_off : Icons.filter_alt,
                    ),
                    onPressed: () => setState(() => showFilters = !showFilters),
                  );
                  final authBtn = _currentProviderInfo?.needsAuth == true
                      ? IconButton(
                          tooltip: 'Provider auth',
                          icon: const Icon(Icons.vpn_key),
                          onPressed: () async {
                            final ok = await promptProviderAuth(
                              context,
                              providerId: provider,
                              info: _currentProviderInfo,
                            );
                            if (ok && mounted) _search(reset: true);
                          },
                        )
                      : null;
                  if (narrow) {
                    return Column(
                      children: [
                        field,
                        const SizedBox(height: 8),
                        Row(
                          children: [
                            Expanded(child: providerDd),
                            ?authBtn,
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
                      providerDd,
                      ?authBtn,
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
                    if (sortOptions.isNotEmpty)
                      _dd(
                        sortBy,
                        sortOptions,
                        (v) {
                          setState(() => sortBy = v);
                          _search(reset: true);
                        },
                        label: 'Sort By',
                        width: 170,
                      ),
                    if (statusOptions.isNotEmpty)
                      _dd(
                        status,
                        statusOptions,
                        (v) {
                          setState(() => status = v);
                          _search(reset: true);
                        },
                        label: 'Status',
                        width: 170,
                      ),
                    if (typeOptions.isNotEmpty)
                      _dd(
                        type,
                        typeOptions,
                        (v) {
                          setState(() => type = v);
                          _search(reset: true);
                        },
                        label: 'Type',
                        width: 170,
                      ),
                    if (_effectiveRatingOptions.isNotEmpty)
                      _dd(
                        rating,
                        _effectiveRatingOptions,
                        (v) {
                          setState(() => rating = v);
                          _search(reset: true);
                        },
                        label: 'Rating',
                        width: 170,
                      ),
                    TextButton(onPressed: _reset, child: const Text('Reset')),
                  ],
                ),
              ],
            ],
          ),
        ),
        Expanded(
          child: error != null
              ? ErrorRetry(error!, onRetry: () => _search(reset: true))
              : results == null
              ? const Center(child: CircularProgressIndicator())
              : results!.isEmpty
              ? const EmptyState(
                  icon: Icons.search_off,
                  message: 'No results found',
                  hint: 'Try a different title or provider.',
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
        LoadMoreIndicator(visible: loadingMore),
      ],
    );
  }
}
