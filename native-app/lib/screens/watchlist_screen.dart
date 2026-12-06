import 'package:material_ui/material_ui.dart';

import '../core/api.dart';
import '../core/app_scope.dart';
import '../core/models.dart';
import '../widgets/common.dart';
import 'asmr_detail_screen.dart';

class WatchlistScreen extends StatefulWidget {
  final String? initialStatus;
  final AppContentType? contentType;
  const WatchlistScreen({super.key, this.initialStatus, this.contentType});
  @override
  State<WatchlistScreen> createState() => _WatchlistScreenState();
}

class _WatchlistScreenState extends State<WatchlistScreen> {
  static const _statuses = [
    '',
    'Continue Watching',
    'Watching',
    'Completed',
    'On-Hold',
    'Dropped',
    'Planned',
  ];
  static const _tvStatuses = [
    '',
    'Watching',
    'Completed',
    'On-Hold',
    'Dropped',
    'Planned',
  ];
  static const _asmrStatuses = [
    '',
    'Listening',
    'Completed',
    'On-Hold',
    'Dropped',
    'Planned',
  ];
  static const _types = ['', 'TV', 'Movie', 'OVA', 'ONA', 'Special'];
  static const _seasons = ['', 'WINTER', 'SPRING', 'SUMMER', 'FALL'];
  static const _sorts = {
    '': 'Default',
    'name_asc': 'Name A-Z',
    'name_desc': 'Name Z-A',
  };

  String status = '';
  String query = '';
  String type = '';
  String season = '';
  String year = '';
  String sortBy = '';
  final Set<String> _incGenres = {};
  final Set<String> _excGenres = {};
  bool showFilters = false;
  bool manage = false;
  final Set<String> selected = {};
  List<WatchlistItem>? items;
  List<AsmrContinueItem>? asmrItems;
  String? error;
  bool loading = false;
  bool loadingMore = false;
  int page = 1;
  bool hasMore = false;
  AppContentType? _ct;
  List<String> allGenres = const [];
  final _q = TextEditingController();

  bool get isTv => _ct == AppContentType.tv;
  bool get isAsmr => _ct == AppContentType.asmr;
  bool get isCw => status == 'Continue Watching';
  bool get isAsmrCw => isAsmr && status == 'Continue Listening';
  List<String> get statuses => isAsmr
      ? ['', 'Continue Listening', ..._asmrStatuses.where((s) => s.isNotEmpty)]
      : isTv
      ? _tvStatuses
      : _statuses;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final scope = AppContentScope.maybeOf(context);
    final next =
        scope?.contentType ?? widget.contentType ?? _ct ?? AppContentType.anime;
    if (next == _ct) return;
    final first = _ct == null;
    _ct = next;
    status = first ? (widget.initialStatus ?? '') : '';
    query = '';
    type = '';
    season = '';
    year = '';
    sortBy = '';
    _incGenres.clear();
    _excGenres.clear();
    selected.clear();
    manage = false;
    page = 1;
    _q.text = '';
    _load();
    if (!isTv && allGenres.isEmpty) _loadGenres();
  }

  @override
  void dispose() {
    _q.dispose();
    super.dispose();
  }

  Future<void> _loadGenres() async {
    try {
      final d = await DangoApi.I.genresAndTags();
      final g =
          (d['genres'] as List?)?.map((e) => e.toString()).toList() ??
          const <String>[];
      if (mounted) setState(() => allGenres = g);
    } catch (_) {}
  }

  String _gInc() => _incGenres.join(',');
  String _gExc() => _excGenres.join(',');

  Future<void> _loadMore() async {
    if (loading || loadingMore || !hasMore) return;
    await _load(p: page + 1, append: true);
  }

  Future<void> _load({int p = 1, bool append = false}) async {
    setState(() {
      if (append) {
        loadingMore = true;
      } else {
        loading = true;
        error = null;
      }
      page = p;
    });
    try {
      if (isAsmr) {
        final mature = await DangoApi.I.getPref('agreedToViewMature');
        final allowAdult = mature == 'true';
        final list = isAsmrCw
            ? await DangoApi.I.asmrContinueListening(
                limit: 100,
                allowAdult: allowAdult,
              )
            : await DangoApi.I.asmrLibrary(
                status: status.isEmpty ? 'All' : status,
                page: p,
                limit: 30,
                allowAdult: allowAdult,
              );
        if (!mounted) return;
        setState(() {
          asmrItems = append ? [...(asmrItems ?? const []), ...list] : list;
          items = null;
          hasMore = !isAsmrCw && list.length >= 30;
          loading = false;
          loadingMore = false;
        });
        return;
      }
      List<WatchlistItem> list;
      if (isTv) {
        list = await DangoApi.I.tvWatchlist(
          status: status.isEmpty ? null : status,
          page: p,
          limit: 30,
        );
      } else if (isCw) {
        list = await DangoApi.I.continueWatchingAll(
          page: p,
          limit: 30,
          query: query,
          type: type,
          season: season,
          year: year,
          genres: _gInc(),
          excludeGenres: _gExc(),
          sortBy: sortBy,
        );
      } else {
        list = await DangoApi.I.watchlist(
          status: status.isEmpty ? null : status,
          page: p,
          limit: 30,
          query: query,
          type: type,
          season: season,
          year: year,
          genres: _gInc(),
          excludeGenres: _gExc(),
          sortBy: sortBy,
        );
      }
      if (!mounted) return;
      setState(() {
        items = append ? [...(items ?? const []), ...list] : list;
        asmrItems = null;
        hasMore = list.length >= 30;
        loading = false;
        loadingMore = false;
      });
    } on ApiException catch (e) {
      if (e.isLanAuth || e.isProfileAuth) rethrow;
      if (mounted) {
        setState(() {
          error = e.message;
          loading = false;
          loadingMore = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          error = '$e';
          loading = false;
          loadingMore = false;
        });
      }
    }
  }

  void _apply() {
    selected.clear();
    _load(p: 1);
  }

  Future<void> _setStatus(dynamic item, String s) async {
    if (isAsmr) {
      await DangoApi.I.asmrLibrarySetStatus(item.id, s);
    } else if (isTv) {
      await DangoApi.I.tvWatchlistSetStatus(item.id, s);
    } else {
      await DangoApi.I.watchlistSetStatus(item.id, s);
    }
    _load(p: page);
  }

  Future<void> _remove(dynamic item) async {
    if (isAsmr) {
      await DangoApi.I.asmrLibraryRemove(item.id);
    } else if (isTv) {
      await DangoApi.I.tvWatchlistRemove(item.id);
    } else {
      await DangoApi.I.watchlistRemove(item.id);
    }
    _load(p: page);
  }

  Future<void> _bulkStatus(String s) async {
    if (selected.isEmpty) return;
    final ids = selected.toList();
    if (isAsmr) {
      await DangoApi.I.asmrLibraryBatchStatus(ids, s);
    } else if (isTv) {
      await DangoApi.I.tvWatchlistBatchStatus(ids, s);
    } else {
      await DangoApi.I.watchlistBatchStatus(ids, s);
    }
    setState(selected.clear);
    _load(p: page);
  }

  Future<void> _bulkRemove() async {
    if (selected.isEmpty) return;
    final ids = selected.toList();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Remove selected?'),
        content: Text('Remove ${ids.length} item(s)?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Remove'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    if (isAsmr) {
      if (isAsmrCw) {
        await DangoApi.I.asmrProgressRemoveMany(ids);
      } else {
        await DangoApi.I.asmrLibraryRemoveMany(ids);
      }
    } else if (isTv) {
      if (isCw) {
        await DangoApi.I.tvProgressRemoveMany(ids);
      } else {
        await DangoApi.I.tvWatchlistRemoveMany(ids);
      }
    } else {
      if (isCw) {
        await DangoApi.I.continueWatchingRemoveMany(ids);
      } else {
        await DangoApi.I.watchlistRemoveMany(ids);
      }
    }
    setState(() {
      selected.clear();
      manage = false;
    });
    _load(p: page);
  }

  void _toggleSelect(String id) => setState(() {
    if (selected.contains(id)) {
      selected.remove(id);
    } else {
      selected.add(id);
    }
  });
  void _selectAll() {
    final ids = isAsmr
        ? (asmrItems?.map((e) => e.id).toList() ?? const [])
        : (items?.map((e) => e.id).toList() ?? const []);
    final all = ids.isNotEmpty && ids.every(selected.contains);
    setState(() {
      if (all) {
        selected.removeAll(ids);
      } else {
        selected.addAll(ids);
      }
    });
  }

  Widget _chip(String label, bool sel, VoidCallback onTap) => Padding(
    padding: const EdgeInsets.only(right: 8),
    child: ChoiceChip(
      label: Text(label),
      selected: sel,
      onSelected: (_) => onTap(),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final years = [
      'ALL',
      for (var y = DateTime.now().year; y >= 1980; y--) '$y',
    ];
    final body = Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
          child: Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _q,
                  decoration: InputDecoration(
                    hintText: isTv
                        ? 'Search watchlist...'
                        : 'Search watchlist...',
                    prefixIcon: const Icon(Icons.search),
                    isDense: true,
                    border: const OutlineInputBorder(),
                    suffixIcon: IconButton(
                      icon: const Icon(Icons.arrow_forward),
                      onPressed: () {
                        query = _q.text.trim();
                        _apply();
                      },
                    ),
                  ),
                  onSubmitted: (v) {
                    query = v.trim();
                    _apply();
                  },
                ),
              ),
              const SizedBox(width: 8),
              IconButton.filledTonal(
                icon: Icon(
                  showFilters ? Icons.filter_alt_off : Icons.filter_alt,
                ),
                onPressed: () => setState(() => showFilters = !showFilters),
              ),
              IconButton.filledTonal(
                icon: Icon(manage ? Icons.close : Icons.checklist),
                tooltip: manage ? 'Close manage' : 'Bulk manage',
                onPressed: () => setState(() {
                  manage = !manage;
                  selected.clear();
                }),
              ),
            ],
          ),
        ),
        SizedBox(
          height: 52,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            children: [
              for (final s in statuses)
                _chip(s.isEmpty ? 'All' : s, status == s, () {
                  setState(() {
                    status = s;
                    if (isTv && s == 'Continue Watching') status = '';
                  });
                  _apply();
                }),
            ],
          ),
        ),
        if (showFilters && !isTv)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                DropdownButton<String>(
                  value: type,
                  isDense: true,
                  items: [
                    for (final t in _types)
                      DropdownMenuItem(
                        value: t,
                        child: Text(t.isEmpty ? 'All types' : t),
                      ),
                  ],
                  onChanged: (v) {
                    type = v ?? '';
                    _apply();
                  },
                ),
                DropdownButton<String>(
                  value: season,
                  isDense: true,
                  items: [
                    for (final s in _seasons)
                      DropdownMenuItem(
                        value: s,
                        child: Text(s.isEmpty ? 'All seasons' : s),
                      ),
                  ],
                  onChanged: (v) {
                    season = v ?? '';
                    _apply();
                  },
                ),
                DropdownButton<String>(
                  value: year.isEmpty ? 'ALL' : year,
                  isDense: true,
                  items: [
                    for (final y in years)
                      DropdownMenuItem(
                        value: y,
                        child: Text(y == 'ALL' ? 'All years' : y),
                      ),
                  ],
                  onChanged: (v) {
                    year = (v == null || v == 'ALL') ? '' : v;
                    _apply();
                  },
                ),
                DropdownButton<String>(
                  value: sortBy,
                  isDense: true,
                  items: [
                    for (final e in _sorts.entries)
                      DropdownMenuItem(value: e.key, child: Text(e.value)),
                  ],
                  onChanged: (v) {
                    sortBy = v ?? '';
                    _apply();
                  },
                ),
                TextButton(
                  onPressed: () {
                    setState(() {
                      query = '';
                      _q.text = '';
                      type = '';
                      season = '';
                      year = '';
                      sortBy = '';
                      _incGenres.clear();
                      _excGenres.clear();
                    });
                    _apply();
                  },
                  child: const Text('Reset'),
                ),
              ],
            ),
          ),
        if (showFilters && !isTv && allGenres.isNotEmpty)
          SizedBox(
            height: 40,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              children: [
                for (final g in allGenres)
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: FilterChip(
                      label: Text(
                        (_incGenres.contains(g)
                                ? '+ '
                                : _excGenres.contains(g)
                                ? '- '
                                : '') +
                            g,
                      ),
                      selected:
                          _incGenres.contains(g) || _excGenres.contains(g),
                      selectedColor: _excGenres.contains(g)
                          ? scheme.errorContainer
                          : scheme.primaryContainer,
                      onSelected: (_) {
                        setState(() {
                          if (_incGenres.contains(g)) {
                            _incGenres.remove(g);
                            _excGenres.add(g);
                          } else if (_excGenres.contains(g)) {
                            _excGenres.remove(g);
                          } else {
                            _incGenres.add(g);
                          }
                        });
                        _apply();
                      },
                    ),
                  ),
              ],
            ),
          ),
        if (manage)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text('${selected.length} selected'),
                TextButton(
                  onPressed: _selectAll,
                  child: const Text('Select all loaded'),
                ),
                if (!isCw)
                  DropdownButton<String>(
                    value: null,
                    hint: const Text('Set status'),
                    isDense: true,
                    items: [
                      for (final s in const [
                        'Watching',
                        'Completed',
                        'On-Hold',
                        'Dropped',
                        'Planned',
                      ])
                        DropdownMenuItem(value: s, child: Text(s)),
                    ],
                    onChanged: selected.isEmpty
                        ? null
                        : (v) {
                            if (v != null) _bulkStatus(v);
                          },
                  ),
                FilledButton.tonal(
                  onPressed: selected.isEmpty ? null : _bulkRemove,
                  child: const Text('Remove'),
                ),
              ],
            ),
          ),
        Expanded(
          child: error != null
              ? ErrorRetry(error!, onRetry: () => _load(p: page))
              : loading && items == null && asmrItems == null
              ? const Center(child: CircularProgressIndicator())
              : (isAsmr
                    ? (asmrItems ?? const []).isEmpty
                    : (items ?? const []).isEmpty)
              ? const EmptyState(
                  icon: Icons.bookmark_border,
                  message: 'Nothing here yet',
                  hint: 'Shows you save will appear here.',
                )
              : Column(
                  children: [
                    Expanded(
                      child: NotificationListener<ScrollNotification>(
                        onNotification: (n) {
                          if (n.metrics.pixels >
                              n.metrics.maxScrollExtent - 400) {
                            _loadMore();
                          }
                          return false;
                        },
                        child: isAsmr
                            ? ListView.separated(
                                padding: const EdgeInsets.all(16),
                                itemCount: asmrItems!.length,
                                separatorBuilder: (_, _) =>
                                    const SizedBox(height: 10),
                                itemBuilder: (_, i) {
                                  final item = asmrItems![i];
                                  final sel = selected.contains(item.id);
                                  final work = AsmrWork(
                                    id: item.rjCode,
                                    name: item.title,
                                    thumbnail: item.thumbnail,
                                    isAdult: item.isAdult,
                                  );
                                  final prog = item.duration > 0
                                      ? (item.currentTime / item.duration)
                                            .clamp(0, 1)
                                            .toDouble()
                                      : null;
                                  return Stack(
                                    children: [
                                      Padding(
                                        padding: const EdgeInsets.only(
                                          right: 40,
                                        ),
                                        child: AsmrWorkCard(
                                          work,
                                          badge: 'Track ${item.trackIndex + 1}',
                                          progressLabel: item.progressLabel,
                                          progress: prog,
                                          listMode: true,
                                          onTap: manage
                                              ? () => _toggleSelect(item.id)
                                              : () => Navigator.of(context)
                                                    .push(
                                                      MaterialPageRoute(
                                                        builder: (_) =>
                                                            AsmrDetailScreen(
                                                              work: work,
                                                            ),
                                                      ),
                                                    )
                                                    .then(
                                                      (_) => _load(p: page),
                                                    ),
                                        ),
                                      ),
                                      if (manage)
                                        Positioned(
                                          top: 6,
                                          left: 6,
                                          child: CircleAvatar(
                                            radius: 12,
                                            backgroundColor: sel
                                                ? scheme.primary
                                                : scheme.surfaceContainerHigh,
                                            child: Icon(
                                              sel
                                                  ? Icons.check
                                                  : Icons.circle_outlined,
                                              size: 14,
                                              color: sel
                                                  ? scheme.onPrimary
                                                  : scheme.onSurface,
                                            ),
                                          ),
                                        ),
                                      if (!manage)
                                        Positioned(
                                          top: 0,
                                          right: 0,
                                          child: PopupMenuButton<String>(
                                            icon: const Icon(
                                              Icons.more_vert,
                                              size: 20,
                                            ),
                                            onSelected: (v) {
                                              if (v == '__remove') {
                                                _remove(item);
                                              } else {
                                                _setStatus(item, v);
                                              }
                                            },
                                            itemBuilder: (_) => [
                                              if (!isAsmrCw) ...[
                                                for (final s in const [
                                                  'Listening',
                                                  'Completed',
                                                  'On-Hold',
                                                  'Dropped',
                                                  'Planned',
                                                ])
                                                  PopupMenuItem(
                                                    value: s,
                                                    child: Text(s),
                                                  ),
                                                const PopupMenuDivider(),
                                              ],
                                              const PopupMenuItem(
                                                value: '__remove',
                                                child: Text(
                                                  'Remove',
                                                  style: TextStyle(
                                                    color: Colors.red,
                                                  ),
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                    ],
                                  );
                                },
                              )
                            : LayoutBuilder(
                                builder: (context, c) {
                                  final columns = c.maxWidth < 600
                                      ? 3
                                      : (c.maxWidth / 160).floor().clamp(3, 8);
                                  return GridView.builder(
                                    padding: const EdgeInsets.all(16),
                                    gridDelegate:
                                        SliverGridDelegateWithFixedCrossAxisCount(
                                          crossAxisCount: columns,
                                          childAspectRatio: 0.62,
                                          crossAxisSpacing: 10,
                                          mainAxisSpacing: 12,
                                        ),
                                    itemCount: items!.length,
                                    itemBuilder: (_, i) {
                                      final item = items![i];
                                      final sel = selected.contains(item.id);
                                      return Stack(
                                        children: [
                                          Positioned.fill(
                                            child: ShowCard(
                                              item.show,
                                              badge: item.status.isNotEmpty
                                                  ? item.status
                                                  : null,
                                              onTap: manage
                                                  ? () => _toggleSelect(item.id)
                                                  : null,
                                            ),
                                          ),
                                          if (manage)
                                            Positioned(
                                              top: 6,
                                              left: 6,
                                              child: CircleAvatar(
                                                radius: 12,
                                                backgroundColor: sel
                                                    ? scheme.primary
                                                    : scheme
                                                          .surfaceContainerHigh,
                                                child: Icon(
                                                  sel
                                                      ? Icons.check
                                                      : Icons.circle_outlined,
                                                  size: 14,
                                                  color: sel
                                                      ? scheme.onPrimary
                                                      : scheme.onSurface,
                                                ),
                                              ),
                                            ),
                                          if (!manage)
                                            Positioned(
                                              top: 0,
                                              right: 0,
                                              child: PopupMenuButton<String>(
                                                icon: const Icon(
                                                  Icons.more_vert,
                                                  size: 20,
                                                  shadows: [
                                                    Shadow(blurRadius: 8),
                                                  ],
                                                ),
                                                onSelected: (v) {
                                                  if (v == '__remove') {
                                                    _remove(item);
                                                  } else {
                                                    _setStatus(item, v);
                                                  }
                                                },
                                                itemBuilder: (_) => [
                                                  if (!isCw) ...[
                                                    for (final s in const [
                                                      'Watching',
                                                      'Completed',
                                                      'On-Hold',
                                                      'Dropped',
                                                      'Planned',
                                                    ])
                                                      PopupMenuItem(
                                                        value: s,
                                                        child: Text(s),
                                                      ),
                                                    const PopupMenuDivider(),
                                                  ],
                                                  const PopupMenuItem(
                                                    value: '__remove',
                                                    child: Text(
                                                      'Remove',
                                                      style: TextStyle(
                                                        color: Colors.red,
                                                      ),
                                                    ),
                                                  ),
                                                ],
                                              ),
                                            ),
                                        ],
                                      );
                                    },
                                  );
                                },
                              ),
                      ),
                    ),
                    if (loadingMore)
                      const Padding(
                        padding: EdgeInsets.fromLTRB(16, 0, 16, 12),
                        child: Center(child: CircularProgressIndicator()),
                      ),
                  ],
                ),
        ),
      ],
    );
    if (Scaffold.maybeOf(context) != null) return body;
    return Scaffold(
      appBar: AppBar(title: const Text('Watchlist')),
      body: body,
    );
  }
}
