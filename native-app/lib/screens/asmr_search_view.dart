import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../core/api.dart';
import '../core/app_scope.dart';
import '../core/models.dart';
import '../widgets/common.dart';
import 'asmr_detail_screen.dart';

class AsmrSearchView extends StatefulWidget {
  const AsmrSearchView({super.key});
  @override
  State<AsmrSearchView> createState() => _AsmrSearchViewState();
}

class _AsmrSearchViewState extends State<AsmrSearchView> {
  final q = TextEditingController();
  Timer? debounce;
  int _req = 0;
  List<AsmrWork>? results;
  String? error;
  bool loading = true, loadingMore = false, hasMore = false;
  int page = 1;
  String sort = 'latest', rating = 'sfw', provider = '';
  bool mature = false;
  Map<String, dynamic> filters = const {};
  List<ProviderInfo> providers = const [];

  String _appliedScopeQuery = '';
  bool _ready = false;

  @override
  void initState() {
    super.initState();
    q.addListener(_onChanged);
    DangoApi.I.getPref('agreedToViewMature').then((v) {
      if (!mounted) return;
      setState(() => mature = v == 'true');
      _reconcileFilters();
      _loadProviders();
    });
    DangoApi.I.getPref('asmr.provider').then((v) {
      if (!mounted || v == null || v == provider) return;
      setState(() => provider = v);
      _loadFilters();
      _search(reset: true);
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
      if (!mounted) return;
      setState(() => filters = f);
      _reconcileFilters();
    } catch (_) {}
  }

  Future<void> _loadProviders() async {
    try {
      final list = await DangoApi.I.providers(kind: 'asmr');
      if (mounted) setState(() => providers = list);
    } catch (_) {}
  }

  ProviderInfo? get _selectedProvider {
    for (final p in providers) {
      if (p.id == provider) return p;
    }
    return null;
  }

  ProviderInfo? _providerById(String id) {
    for (final p in providers) {
      if (p.id == id) return p;
    }
    return null;
  }

  void _reconcileFilters() {
    final sortOpts = _sortOptions;
    if (sortOpts.isNotEmpty && !sortOpts.any((o) => o['value'] == sort)) {
      sort = sortOpts.first['value']!;
    }
    final ratingOpts = _ratingOptions;
    if (ratingOpts.isNotEmpty && !ratingOpts.any((o) => o['value'] == rating)) {
      rating = ratingOpts.any((o) => o['value'] == 'sfw')
          ? 'sfw'
          : (ratingOpts.any((o) => o['value'] == 'all-ages')
                ? 'all-ages'
                : ratingOpts.first['value']!);
    }
  }

  Future<void> _selectProvider(String value) async {
    if (value == provider) return;
    setState(() => provider = value);
    await DangoApi.I.setPref('asmr.provider', value);
    final info = _providerById(value);
    if (info != null && info.needsAuth) {
      final existing = await DangoApi.I.getProviderAuth(value);
      if (existing.cookie.isEmpty && mounted) {
        await promptProviderAuth(context, providerId: value, info: info);
      }
    }
    await _loadFilters();
    if (!mounted) return;
    _search(reset: true);
  }

  Future<void> _authenticateProvider(String id) async {
    final ok = await promptProviderAuth(
      context,
      providerId: id,
      info: _providerById(id),
    );
    if (!ok || !mounted) return;
    setState(() => provider = id);
    await DangoApi.I.setPref('asmr.provider', id);
    await _loadFilters();
    if (!mounted) return;
    _search(reset: true);
  }

  Future<void> _authenticateSelectedProvider() {
    final info = _selectedProvider;
    if (info == null) return Future.value();
    return _authenticateProvider(info.id);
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
    final req = ++_req;
    if (reset) {
      setState(() {
        loading = true;
        error = null;
        page = 1;
        hasMore = false;
        loadingMore = false;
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
      if (!mounted || req != _req) return;
      setState(() {
        results = r.shows.toList();
        page = 1;
        hasMore = r.hasNext;
        loading = false;
      });
    } on ApiException catch (e) {
      if (e.isLanAuth || e.isProfileAuth) rethrow;
      if (e.isProviderAuth && provider.isNotEmpty) {
        final failed = provider;
        setState(() {
          provider = '';
          loading = false;
        });
        await DangoApi.I.setPref('asmr.provider', '');
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('$failed needs authentication - using Auto.'),
            action: SnackBarAction(
              label: 'Authenticate',
              onPressed: () => _authenticateProvider(failed),
            ),
          ),
        );
        await _loadFilters();
        if (!mounted) return;
        _search(reset: true);
        return;
      }
      if (mounted && req == _req) {
        setState(() {
          error = e.message;
          loading = false;
        });
      }
    } catch (e) {
      if (mounted && req == _req) {
        setState(() {
          error = '$e';
          loading = false;
        });
      }
    }
  }

  Future<void> _loadMore() async {
    if (loadingMore || results == null || !hasMore) return;
    final req = _req;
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
      if (!mounted || req != _req) return;
      setState(() {
        results!.addAll(r.shows);
        page = next;
        hasMore = r.hasNext;
        loadingMore = false;
      });
    } catch (_) {
      if (mounted && req == _req) setState(() => loadingMore = false);
    }
  }

  Widget _filterDropdown({
    required String label,
    required String value,
    required List<Map<String, String>> options,
    required ValueChanged<String> onChanged,
    double width = 170,
  }) {
    final effective = options.any((o) => o['value'] == value)
        ? value
        : (options.isNotEmpty ? options.first['value'] : null);
    return SizedBox(
      width: width,
      child: InputDecorator(
        decoration: InputDecoration(
          labelText: label,
          border: const OutlineInputBorder(),
          isDense: true,
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 12,
            vertical: 8,
          ),
        ),
        child: DropdownButtonHideUnderline(
          child: DropdownButton<String>(
            value: effective,
            isDense: true,
            isExpanded: true,
            items: [
              for (final o in options)
                DropdownMenuItem(
                  value: o['value'],
                  child: Text(o['label']!, overflow: TextOverflow.ellipsis),
                ),
            ],
            onChanged: (v) {
              if (v != null) onChanged(v);
            },
          ),
        ),
      ),
    );
  }

  void _openDetail(AsmrWork work) {
    Navigator.of(context)
        .push(MaterialPageRoute(builder: (_) => AsmrDetailScreen(work: work)));
  }

  @override
  Widget build(BuildContext context) {
    final sortOpts = _sortOptions;
    final ratingOpts = _ratingOptions;
    final providerOpts = <Map<String, String>>[
      {'value': '', 'label': 'Auto'},
      for (final p in providers) {'value': p.id, 'label': p.label},
    ];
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
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  _filterDropdown(
                    label: 'Provider',
                    value: provider,
                    options: providerOpts,
                    width: 170,
                    onChanged: _selectProvider,
                  ),
                  if (_selectedProvider?.needsAuth == true)
                    IconButton.outlined(
                      tooltip: 'Provider authentication',
                      onPressed: _authenticateSelectedProvider,
                      icon: const Icon(Icons.vpn_key, size: 20),
                    ),
                  _filterDropdown(
                    label: 'Sort',
                    value: sort,
                    options: sortOpts,
                    width: 170,
                    onChanged: (v) {
                      setState(() => sort = v);
                      _search();
                    },
                  ),
                  _filterDropdown(
                    label: 'Type',
                    value: rating,
                    options: ratingOpts,
                    width: 140,
                    onChanged: (v) {
                      setState(() => rating = v);
                      _search();
                    },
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
              ? const EmptyState(
                  icon: Icons.headphones_outlined,
                  message: 'No works found',
                  hint: 'Try a different keyword.',
                )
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
                      return AsmrWorkCard(
                        w,
                        badge: w.rjCode,
                        listMode: true,
                        onTap: () => _openDetail(w),
                      );
                    },
                  ),
                ),
        ),
      ],
    );
  }
}
