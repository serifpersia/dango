import 'package:material_ui/material_ui.dart';

import '../core/api.dart';
import '../core/format.dart';
import '../core/breakpoints.dart';
import '../core/models.dart';

import '../widgets/common.dart';
import '../widgets/episode_picker.dart';
import 'music_screen.dart';
import 'player_screen.dart';

class AnimeDetailScreen extends StatefulWidget {
  final Show show;

  const AnimeDetailScreen({super.key, required this.show});

  @override
  State<AnimeDetailScreen> createState() => _AnimeDetailScreenState();
}

class _AnimeDetailScreenState extends State<AnimeDetailScreen> {
  Show? full;
  bool inWatchlist = false;
  String? watchlistStatus;
  List<String> episodes = [];
  final Map<String, ({String? title, String? thumbnail})> _episodeMeta = {};
  final Map<String, Future<void>> _episodeMetaRequests = {};
  Set<String> watched = {};
  List<ProviderInfo> providers = [];
  String? selectedProvider;
  String mode = 'sub';
  bool loading = true;
  String? error;
  ({String episodeNumber, num resumeTime})? _suggested;
  final _scroll = ScrollController();

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      error = null;
      loading = true;
    });
    try {
      final providerList =
          await DangoApi.I.providers(
              includeMature: widget.show.isAdult,
              matureOnly: widget.show.isAdult,
            )
            ..removeWhere((p) => !p.supports(mode));
      if (selectedProvider == null ||
          !providerList.any((p) => p.id == selectedProvider)) {
        final saved = await DangoApi.I.getPref('player.provider.anime');
        selectedProvider = providerList.any((p) => p.id == saved)
            ? saved
            : (providerList.isNotEmpty ? providerList.first.id : null);
      }
      final results = await Future.wait([
        DangoApi.I.showMeta(widget.show.id),
        DangoApi.I.watchlistCheck(widget.show.id),
        DangoApi.I.episodes(
          widget.show.id,
          mode: mode,
          provider: selectedProvider,
        ),
        DangoApi.I.watchedEpisodes(widget.show.id),
        DangoApi.I.queueSuggested(widget.show.id).catchError((_) => null),
      ]);
      if (!mounted) return;
      setState(() {
        full = results[0] as Show? ?? widget.show;
        final check = results[1] as Map<dynamic, dynamic>;
        inWatchlist = check['inWatchlist'] == true;
        watchlistStatus = check['status']?.toString();
        episodes = results[2] as List<String>;
        watched = (results[3] as List<String>).toSet();
        _suggested = results[4] as ({String episodeNumber, num resumeTime})?;
        providers = providerList;
        loading = false;
      });
      if (episodes.isNotEmpty) {
        _loadEpisodeMeta(1, episodes.length < 100 ? episodes.length : 100);
      }
    } on ApiException catch (e) {
      if (e.isLanAuth || e.isProfileAuth) rethrow;
      if (e.isProviderAuth && mounted) {
        final ok = await promptProviderAuth(
          context,
          providerId: e.provider ?? selectedProvider ?? '',
          info: _currentProviderInfo,
        );
        if (ok && mounted) {
          _load();
          return;
        }
      }
      setState(() {
        error = e.message;
        loading = false;
      });
    } catch (e) {
      setState(() {
        error = '$e';
        loading = false;
      });
    }
  }

  String? _episodeError;

  Future<void> _reloadEpisodes() async {
    setState(() {
      episodes = [];
      _episodeError = null;
    });
    try {
      final list = await DangoApi.I.episodes(
        widget.show.id,
        mode: mode,
        provider: selectedProvider,
      );
      if (mounted) {
        setState(() => episodes = list);
        if (list.isNotEmpty) {
          _loadEpisodeMeta(1, list.length < 100 ? list.length : 100);
        }
      }
    } on ApiException catch (e) {
      if (e.isProviderAuth && mounted) {
        final ok = await promptProviderAuth(
          context,
          providerId: e.provider ?? selectedProvider ?? '',
          info: _currentProviderInfo,
        );
        if (ok && mounted) return _reloadEpisodes();
      }
      if (mounted) setState(() => _episodeError = e.message);
    } catch (e) {
      if (mounted) setState(() => _episodeError = '$e');
    }
  }

  Future<void> _loadEpisodeMeta(int start, int end) {
    if (episodes.isEmpty || start < 1 || end < start) return Future.value();
    final key = '$start-$end';
    return _episodeMetaRequests[key] ??= _fetchEpisodeMeta(key, start, end);
  }

  Future<void> _fetchEpisodeMeta(String key, int start, int end) async {
    try {
      final meta = await DangoApi.I.episodeMeta(
        widget.show.id,
        start: start,
        end: end,
      );
      if (!mounted || meta.isEmpty) return;
      setState(() => _episodeMeta.addAll(meta));
    } catch (_) {
      _episodeMetaRequests.remove(key);
    }
  }

  List<EpisodePickerItem> _episodeItems() => [
    for (final e in episodes)
      EpisodePickerItem(
        id: e,
        label: _episodeMeta[e]?.title == null
            ? 'Episode $e'
            : 'E$e · ${_episodeMeta[e]!.title}',
        thumbnail: _episodeMeta[e]?.thumbnail,
        watched: watched.contains(e),
      ),
  ];

  Future<void> _switchProvider(String? provider) async {
    if (provider == null || provider == selectedProvider) return;
    DangoApi.I.setPref('player.provider.anime', provider);
    setState(() => selectedProvider = provider);
    await _reloadEpisodes();
  }

  ProviderInfo? get _currentProviderInfo {
    for (final p in providers) {
      if (p.id == selectedProvider) return p;
    }
    return null;
  }

  Future<void> _toggleWatchlist() async {
    try {
      if (inWatchlist) {
        await DangoApi.I.watchlistRemove(widget.show.id);
        if (mounted) {
          setState(() {
            inWatchlist = false;
            watchlistStatus = null;
          });
        }
      } else {
        await DangoApi.I.watchlistAdd(widget.show);
        if (mounted) {
          setState(() {
            inWatchlist = true;
            watchlistStatus = 'Watching';
          });
        }
      }
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('Watchlist update failed: $e')));
    }
  }

  Future<void> _setWatchlistStatus(String status) async {
    try {
      await DangoApi.I.watchlistSetStatus(widget.show.id, status);
      if (mounted) setState(() => watchlistStatus = status);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('Could not update status: $e')));
    }
  }

  Widget _watchlistButton() => WatchlistStatusButton(
    status: inWatchlist ? (watchlistStatus ?? 'Watching') : null,
    statuses: const ['Watching', 'Completed', 'On-Hold', 'Dropped', 'Planned'],
    addLabel: 'Add to Watchlist',
    onAdd: _toggleWatchlist,
    onStatus: _setWatchlistStatus,
    onRemove: _toggleWatchlist,
  );

  String _resumeLabel() {
    final s = _suggested;
    if (s == null) return 'Continue';
    return s.resumeTime > 0
        ? 'Resume EP ${s.episodeNumber} ${formatDuration(s.resumeTime)}'
        : 'Resume EP ${s.episodeNumber}';
  }

  void _openMusic(Show show) {
    final query = show.displayTitle.trim().isEmpty
        ? show.name.trim()
        : show.displayTitle.trim();
    if (query.isEmpty) return;
    MusicScreen.openSearch(query);
    Navigator.of(context).popUntil((route) => route.isFirst);
  }

  Future<void> _play(String episodeNumber, {num resumeTime = 0}) async {
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => PlayerScreen(
          show: full ?? widget.show,
          episodeNumber: episodeNumber,
          episodes: episodes,
          mode: mode,
          provider: selectedProvider,
          providers: providers,
          initialResumeTime: resumeTime,
        ),
      ),
    );
    if (mounted) _load();
  }

  Future<void> _continue() async {
    try {
      final s = await DangoApi.I.queueSuggested(widget.show.id);
      if (!mounted) return;
      _play(
        s?.episodeNumber ??
            episodes.firstWhere(
              (e) => !watched.contains(e),
              orElse: () => episodes.first,
            ),
        resumeTime: s?.resumeTime ?? 0,
      );
    } catch (_) {
      if (!mounted || episodes.isEmpty) return;
      _play(
        episodes.firstWhere(
          (e) => !watched.contains(e),
          orElse: () => episodes.first,
        ),
      );
    }
  }

  Widget? _providerRow() {
    if (providers.length <= 1) return null;
    return Row(
      children: [
        Expanded(
          child: DropdownButton<String>(
            value: selectedProvider,
            isExpanded: true,
            hint: const Text('Provider'),
            items: [
              for (final p in providers)
                DropdownMenuItem(
                  value: p.id,
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(p.label, overflow: TextOverflow.ellipsis),
                      ),
                      if (p.needsAuth)
                        const Padding(
                          padding: EdgeInsets.only(left: 6),
                          child: Icon(Icons.vpn_key, size: 16),
                        ),
                    ],
                  ),
                ),
            ],
            onChanged: _switchProvider,
          ),
        ),
        if (_currentProviderInfo?.needsAuth == true)
          IconButton(
            icon: const Icon(Icons.vpn_key),
            tooltip: 'Provider auth',
            onPressed: () async {
              final providerId = selectedProvider;
              if (providerId == null) return;
              final ok = await promptProviderAuth(
                context,
                providerId: providerId,
                info: _currentProviderInfo,
              );
              if (ok && mounted) _reloadEpisodes();
            },
          ),
      ],
    );
  }

  Widget _episodePanel({required bool wide}) {
    if (_episodeError != null) {
      return ErrorRetry(_episodeError!, onRetry: _reloadEpisodes);
    }
    if (episodes.isEmpty) {
      return const EmptyState(
        icon: Icons.tv_off_outlined,
        message: 'No episodes available',
        hint: 'Try another provider or subtitle mode.',
      );
    }
    if (!wide) {
      return OutlinedButton.icon(
        onPressed: _openEpisodePicker,
        icon: const Icon(Icons.list),
        label: Text('Choose episode (${episodes.length})'),
      );
    }
    return ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * 0.72,
      ),
      child: EpisodePicker(
        items: _episodeItems(),
        currentId: _suggested?.episodeNumber,
        onVisibleRangeChange: (r) => _loadEpisodeMeta(r.$1, r.$2),
        onSelect: _play,
      ),
    );
  }

  void _openEpisodePicker() {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Theme.of(context).colorScheme.surfaceContainerLow,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheet) => FractionallySizedBox(
          heightFactor: 0.85,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
            child: EpisodePicker(
              items: _episodeItems(),
              currentId: _suggested?.episodeNumber,
              onVisibleRangeChange: (r) async {
                await _loadEpisodeMeta(r.$1, r.$2);
                if (ctx.mounted) setSheet(() {});
              },
              onSelect: (ep) {
                Navigator.pop(ctx);
                _play(ep);
              },
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final show = full ?? widget.show;
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      body: CustomScrollView(
        controller: _scroll,
        slivers: [
          DetailAppBar(bannerUrl: show.bannerImage, expandedHeight: 220),
          if (loading)
            const SliverFillRemaining(
              hasScrollBody: false,
              child: Center(child: CircularProgressIndicator()),
            )
          else if (error != null)
            SliverFillRemaining(
              hasScrollBody: false,
              child: ErrorRetry(error!, onRetry: _load),
            )
          else
            SliverPadding(
              padding: contentPadding(context),
              sliver: SliverToBoxAdapter(
                child: LayoutBuilder(
                  builder: (context, c) {
                    final wide = c.maxWidth >= Breakpoints.desktop;
                    final hero = DetailHero(
                      posterUrl: show.thumbnail,
                      heroTag: 'show-${show.id}',
                      posterWidth: wide ? 180 : 120,
                      title: show.displayTitle,
                      meta: [
                        if (show.year != null) '${show.year}',
                        if (show.type != null) show.type!,
                        if (show.episodeCount != null &&
                            show.episodeCount.toString().isNotEmpty)
                          '${show.episodeCount} eps',
                        if (show.status != null) show.status!,
                      ].join(' • '),
                      scoreText: show.score != null ? '${show.score}/10' : null,
                      genres: show.genres,
                      extra: _providerRow(),
                      actions: [
                        FilledButton.icon(
                          onPressed: episodes.isNotEmpty
                              ? (watched.isEmpty
                                    ? () => _play(episodes.first)
                                    : _continue)
                              : null,
                          icon: const Icon(Icons.play_arrow),
                          label: Text(
                            watched.isEmpty ? 'Start Watching' : _resumeLabel(),
                          ),
                        ),
                        _watchlistButton(),
                        OutlinedButton.icon(
                          onPressed: () => _openMusic(show),
                          icon: const Icon(Icons.music_note),
                          label: const Text('Music'),
                        ),
                        SegmentedButton<String>(
                          showSelectedIcon: false,
                          segments: const [
                            ButtonSegment(value: 'sub', label: Text('SUB')),
                            ButtonSegment(value: 'dub', label: Text('DUB')),
                          ],
                          selected: {mode},
                          onSelectionChanged: (v) {
                            setState(() => mode = v.first);
                            _reloadEpisodes();
                          },
                        ),
                      ],
                    );
                    final overview =
                        show.description != null && show.description!.isNotEmpty
                        ? ExpandableText(
                            show.description!,
                            style: TextStyle(
                              color: scheme.onSurfaceVariant,
                              height: 1.5,
                            ),
                          )
                        : null;
                    final episodesSection = _episodePanel(wide: wide);
                    if (!wide) {
                      return Padding(
                        padding: const EdgeInsets.only(bottom: 32),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            hero,
                            if (overview != null) ...[
                              const SizedBox(height: 20),
                              overview,
                            ],
                            const SizedBox(height: 24),
                            episodesSection,
                          ],
                        ),
                      );
                    }
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 32),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
                            flex: 5,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                hero,
                                if (overview != null) ...[
                                  const SizedBox(height: 20),
                                  overview,
                                ],
                              ],
                            ),
                          ),
                          const SizedBox(width: 32),
                          Expanded(flex: 4, child: episodesSection),
                        ],
                      ),
                    );
                  },
                ),
              ),
            ),
        ],
      ),
    );
  }
}
