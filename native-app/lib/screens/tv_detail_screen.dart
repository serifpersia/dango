import 'package:material_ui/material_ui.dart';

import '../core/api.dart';
import '../core/format.dart';
import '../core/breakpoints.dart';
import '../core/models.dart';
import '../core/playback.dart';

import '../widgets/common.dart';
import '../widgets/episode_picker.dart';
import 'player_screen.dart';

const _tmdbImageBase = 'https://image.tmdb.org/t/p/w300';

class TvDetailScreen extends StatefulWidget {
  final Show show;
  final int? initialSeason;
  final int? initialEpisode;
  const TvDetailScreen({
    super.key,
    required this.show,
    this.initialSeason,
    this.initialEpisode,
  });
  @override
  State<TvDetailScreen> createState() => _TvDetailScreenState();
}

class _TvDetailScreenState extends State<TvDetailScreen> {
  Map<String, dynamic>? details;
  List<dynamic> seasons = const [];
  int season = 1;
  List<Map<String, dynamic>> episodes = const [];
  bool loading = true;
  bool episodesLoading = false;
  String? error;
  String? episodesError;
  List<ProviderInfo> providers = const [];
  String? provider;
  bool inWatchlist = false;
  String? watchlistStatus;
  ({int season, int episode, num time})? resume;
  final _scroll = ScrollController();

  bool get isMovie => (widget.show.type == 'movie');

  ProviderInfo? get _currentProviderInfo {
    for (final p in providers) {
      if (p.id == provider) return p;
    }
    return null;
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      loading = true;
      error = null;
    });
    try {
      final type = widget.show.type ?? 'tv';
      final id = widget.show.id;
      final results = await Future.wait([
        DangoApi.I.providers(kind: 'tv'),
        DangoApi.I.tvDetails(type, id),
        DangoApi.I.tvWatchlistCheck(type, id),
        DangoApi.I.tvProgressLatest(type, id),
      ]);
      final provs = results[0] as List<ProviderInfo>;
      final det = results[1] as Map<String, dynamic>?;
      final check = results[2] as Map<dynamic, dynamic>;
      final latest =
          results[3] as ({num time, num duration, int? season, int? episode});
      final ss = ((det?['seasons'] as List?) ?? const [])
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .where((s) => (s['season_number'] as num?)?.toInt() != 0)
          .toList();
      final saved = await DangoApi.I.getPref('player.provider.tv');
      ({int season, int episode, num time})? resumePoint;
      if (latest.time > 5) {
        resumePoint = (
          season: latest.season ?? 1,
          episode: latest.episode ?? 1,
          time: latest.time,
        );
      }
      if (!mounted) return;
      setState(() {
        details = det;
        seasons = ss;
        providers = provs;
        provider = provs.any((p) => p.id == saved)
            ? saved
            : (provs.isNotEmpty ? provs.first.id : null);
        inWatchlist = check['inLibrary'] == true;
        watchlistStatus = check['status']?.toString();
        resume = resumePoint;
        loading = false;
        season =
            pickTvSeason(
              ss
                  .map((s) => (s['season_number'] as num?)?.toInt() ?? 0)
                  .toList(),
              preferred: widget.initialSeason,
              fallback: latest.season,
            ) ??
            season;
      });
      if (!isMovie) {
        await _loadEpisodes();
        final ep = widget.initialEpisode;
        if (ep != null &&
            mounted &&
            widget.initialSeason == season &&
            episodes.any((x) => (x['episode_number'] as num?)?.toInt() == ep)) {
          await _play(s: season, e: ep);
        }
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          error = '$e';
          loading = false;
        });
      }
    }
  }

  Future<void> _loadEpisodes() async {
    setState(() {
      episodesLoading = true;
      episodesError = null;
    });
    try {
      final data = await DangoApi.I.tvEpisodes(widget.show.id, season);
      final eps = ((data['episodes'] as List?) ?? const [])
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList();
      if (mounted) {
        setState(() {
          episodes = eps;
          episodesLoading = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          episodesError = '$e';
          episodesLoading = false;
        });
      }
    }
  }

  Future<void> _toggleWatchlist() async {
    final type = widget.show.type ?? 'tv';
    final id = widget.show.id;
    try {
      if (inWatchlist) {
        await DangoApi.I.tvWatchlistRemove(DangoApi.I.tvMediaId(type, id));
        if (mounted) {
          setState(() {
            inWatchlist = false;
            watchlistStatus = null;
          });
        }
      } else {
        await DangoApi.I.tvWatchlistAdd(
          type: type,
          tmdbId: id,
          title: (details?['title'] ?? widget.show.displayTitle).toString(),
          poster: (details?['poster'] ?? widget.show.thumbnail)?.toString(),
          backdrop: (details?['backdrop'] ?? widget.show.bannerImage)
              ?.toString(),
          year: (details?['year'] ?? widget.show.year)?.toString(),
          overview: (details?['overview'] ?? widget.show.description)
              ?.toString(),
        );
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
    final type = widget.show.type ?? 'tv';
    try {
      await DangoApi.I.tvWatchlistSetStatus(
        DangoApi.I.tvMediaId(type, widget.show.id),
        status,
      );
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

  Future<void> _play({int? s, int? e}) async {
    final seasonNum = s ?? season;
    final epNum = e ?? 1;
    final total = (details?['number_of_seasons'] as num?)?.toInt();
    final nextSeason = nextSeasonNumber(
      seasons.map((x) => (x['season_number'] as num?)?.toInt() ?? 0).toList(),
      seasonNum,
      total,
    );
    var playEpisodes = seasonNum == season && !isMovie
        ? episodes
              .map((x) => '${x['episode_number'] ?? ''}')
              .where((x) => x.isNotEmpty && x != '0')
              .toList()
        : <String>[];
    if (seasonNum != season && !isMovie) {
      try {
        final data = await DangoApi.I.tvEpisodes(widget.show.id, seasonNum);
        playEpisodes = ((data['episodes'] as List?) ?? const [])
            .whereType<Map>()
            .map((x) => '${x['episode_number'] ?? ''}')
            .where((x) => x.isNotEmpty && x != '0')
            .toList();
      } catch (_) {}
    }
    if (!mounted) return;
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => PlayerScreen(
          show: Show.fromJson({
            ...details ?? {},
            'id': widget.show.id,
            'type': widget.show.type ?? 'tv',
            'name': details?['title'] ?? widget.show.name,
            'thumbnail': details?['poster'] ?? widget.show.thumbnail,
            'bannerImage': details?['backdrop'] ?? widget.show.bannerImage,
          }),
          episodeNumber: '$epNum',
          episodes: playEpisodes,
          mode: 'sub',
          provider: provider,
          providers: providers,
          isTv: true,
          tvSeason: seasonNum,
          tvEpisode: epNum,
          tvNextSeason: nextSeason,
          tvTotalSeasons: total,
          tvTmdbId: widget.show.id,
        ),
      ),
    );
    if (!mounted) return;
    final type = widget.show.type ?? 'tv';
    final id = widget.show.id;
    try {
      final latest = await DangoApi.I.tvProgressLatest(type, id);
      if (!mounted) return;
      final picked =
          pickTvSeason(
            seasons
                .map((x) => (x['season_number'] as num?)?.toInt() ?? 0)
                .toList(),
            preferred: latest.season,
            fallback: season,
          ) ??
          season;
      final seasonChanged = picked != season;
      setState(() {
        resume = latest.season != null || latest.episode != null
            ? (
                season: latest.season ?? 1,
                episode: latest.episode ?? 1,
                time: latest.time,
              )
            : null;
        season = picked;
      });
      if (seasonChanged && !isMovie) await _loadEpisodes();
    } catch (_) {}
  }

  Widget _playLabel() {
    if (isMovie) {
      return Text(
        resume != null && resume!.time > 0
            ? 'Resume ${formatDuration(resume!.time)}'
            : (resume != null ? 'Resume' : 'Play Movie'),
      );
    }
    return Text(
      resume != null
          ? (resume!.time > 0
                ? 'Resume S${resume!.season}E${resume!.episode} ${formatDuration(resume!.time)}'
                : 'Resume S${resume!.season}E${resume!.episode}')
          : 'Play',
    );
  }

  List<EpisodePickerItem> _pickerItems() => [
    for (final ep in episodes)
      () {
        final n = (ep['episode_number'] as num?)?.toInt() ?? 0;
        final name = (ep['name'] ?? '').toString();
        final still = ep['still_path']?.toString();
        final overview = (ep['overview'] ?? '').toString();
        return EpisodePickerItem(
          id: '$n',
          label: name.isEmpty ? 'Episode $n' : 'E$n · $name',
          sublabel: overview.isEmpty ? null : overview,
          thumbnail: still == null || still.isEmpty
              ? null
              : '$_tmdbImageBase$still',
        );
      }(),
  ];

  String? get _currentEpisodeId {
    final r = resume;
    if (r == null || r.season != season) return null;
    return '${r.episode}';
  }

  Widget _seasonDropdown({ValueChanged<int>? onChanged}) => DropdownButton<int>(
    value: season,
    isExpanded: true,
    underline: const SizedBox(),
    items: [
      for (final s in seasons)
        DropdownMenuItem(
          value: (s['season_number'] as num).toInt(),
          child: Text('Season ${(s['season_number'] as num).toInt()}'),
        ),
    ],
    onChanged: (v) {
      if (v == null) return;
      onChanged?.call(v);
    },
  );

  Future<void> _changeSeason(int v) async {
    if (v == season) return;
    setState(() {
      season = v;
      episodes = const [];
    });
    await _loadEpisodes();
  }

  Widget _episodePanel() {
    if (episodesLoading && episodes.isEmpty) {
      return const Center(child: CircularProgressIndicator());
    }
    if (episodesError != null) {
      return ErrorRetry(episodesError!, onRetry: _loadEpisodes);
    }
    if (episodes.isEmpty) {
      return const EmptyState(
        icon: Icons.tv_off_outlined,
        message: 'No episodes available',
      );
    }
    return ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * 0.72,
      ),
      child: EpisodePicker(
        items: _pickerItems(),
        currentId: _currentEpisodeId,
        header: seasons.isNotEmpty
            ? _seasonDropdown(onChanged: _changeSeason)
            : null,
        onSelect: (id) => _play(s: season, e: int.tryParse(id) ?? 1),
      ),
    );
  }

  Widget _episodeChooser() => OutlinedButton.icon(
    onPressed: _openEpisodePicker,
    icon: const Icon(Icons.list),
    label: Text(
      episodes.isEmpty
          ? 'Choose episode'
          : 'Choose episode (${episodes.length})',
    ),
  );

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
            child: episodesLoading && episodes.isEmpty
                ? const Center(child: CircularProgressIndicator())
                : episodesError != null
                ? ErrorRetry(episodesError!, onRetry: _loadEpisodes)
                : EpisodePicker(
                    items: _pickerItems(),
                    currentId: _currentEpisodeId,
                    header: seasons.isNotEmpty
                        ? _seasonDropdown(
                            onChanged: (v) async {
                              final done = _changeSeason(v);
                              setSheet(() {});
                              await done;
                              if (ctx.mounted) setSheet(() {});
                            },
                          )
                        : null,
                    onSelect: (id) {
                      Navigator.pop(ctx);
                      _play(s: season, e: int.tryParse(id) ?? 1);
                    },
                  ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final show = widget.show;
    final d = details;
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      body: CustomScrollView(
        controller: _scroll,
        slivers: [
          DetailAppBar(
            bannerUrl: (d?['backdrop'] ?? show.bannerImage)?.toString(),
            expandedHeight: 220,
          ),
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
                      posterUrl: (d?['poster'] ?? show.thumbnail)?.toString(),
                      heroTag: 'show-${show.id}',
                      posterWidth: wide ? 180 : 120,
                      title: (d?['title'] ?? show.displayTitle).toString(),
                      meta:
                          [
                                (d?['year'] ?? show.year)?.toString(),
                                (d?['status'] ?? show.status)?.toString(),
                              ]
                              .where(
                                (e) => e != null && e.isNotEmpty && e != 'null',
                              )
                              .join(' • '),
                      scoreText: d?['vote_average'] != null
                          ? (d!['vote_average'] as num).toStringAsFixed(1)
                          : null,
                      extra: providers.isNotEmpty
                          ? Row(
                              children: [
                                Expanded(
                                  child: DropdownButton<String>(
                                    value: provider,
                                    isExpanded: true,
                                    items: [
                                      for (final p in providers)
                                        DropdownMenuItem(
                                          value: p.id,
                                          child: Row(
                                            children: [
                                              Expanded(
                                                child: Text(
                                                  p.label,
                                                  overflow:
                                                      TextOverflow.ellipsis,
                                                ),
                                              ),
                                              if (p.needsAuth)
                                                const Padding(
                                                  padding: EdgeInsets.only(
                                                    left: 6,
                                                  ),
                                                  child: Icon(
                                                    Icons.vpn_key,
                                                    size: 16,
                                                  ),
                                                ),
                                            ],
                                          ),
                                        ),
                                    ],
                                    onChanged: (v) {
                                      if (v != null) {
                                        DangoApi.I.setPref(
                                          'player.provider.tv',
                                          v,
                                        );
                                      }
                                      setState(() => provider = v);
                                    },
                                  ),
                                ),
                                if (_currentProviderInfo?.needsAuth == true)
                                  IconButton(
                                    icon: const Icon(Icons.vpn_key),
                                    tooltip: 'Provider auth',
                                    onPressed: () {
                                      final id = provider;
                                      if (id == null) return;
                                      promptProviderAuth(
                                        context,
                                        providerId: id,
                                        info: _currentProviderInfo,
                                      );
                                    },
                                  ),
                              ],
                            )
                          : null,
                      actions: [
                        FilledButton.icon(
                          onPressed: () => _play(
                            s: isMovie ? 1 : (resume?.season ?? season),
                            e: isMovie
                                ? 1
                                : (resume?.episode ??
                                      ((episodes.isNotEmpty
                                              ? (episodes.first['episode_number']
                                                        as num?)
                                                    ?.toInt()
                                              : 1) ??
                                          1)),
                          ),
                          icon: const Icon(Icons.play_arrow),
                          label: _playLabel(),
                        ),
                        _watchlistButton(),
                      ],
                    );
                    final overview = (d?['overview'] ?? show.description);
                    final overviewWidget =
                        overview != null && overview.toString().isNotEmpty
                        ? ExpandableText(
                            overview.toString(),
                            style: TextStyle(
                              color: scheme.onSurfaceVariant,
                              height: 1.5,
                            ),
                          )
                        : null;
                    if (isMovie) {
                      return Padding(
                        padding: const EdgeInsets.only(bottom: 32),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            hero,
                            if (overviewWidget != null) ...[
                              const SizedBox(height: 20),
                              overviewWidget,
                            ],
                          ],
                        ),
                      );
                    }
                    if (!wide) {
                      return Padding(
                        padding: const EdgeInsets.only(bottom: 32),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            hero,
                            if (overviewWidget != null) ...[
                              const SizedBox(height: 20),
                              overviewWidget,
                            ],
                            const SizedBox(height: 24),
                            _episodeChooser(),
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
                                if (overviewWidget != null) ...[
                                  const SizedBox(height: 20),
                                  overviewWidget,
                                ],
                              ],
                            ),
                          ),
                          const SizedBox(width: 32),
                          Expanded(flex: 4, child: _episodePanel()),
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
