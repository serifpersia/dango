import 'package:material_ui/material_ui.dart';

import '../core/api.dart';
import '../core/models.dart';
import '../core/playback.dart';

import '../widgets/common.dart';
import 'player_screen.dart';

class TvDetailScreen extends StatefulWidget {
  final Show show;
  const TvDetailScreen({super.key, required this.show});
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
  List<ProviderInfo> providers = const [];
  String? provider;
  bool inWatchlist = false;
  String? watchlistStatus;
  ({int season, int episode, num time})? resume;
  final _scroll = ScrollController();

  bool get isMovie => (widget.show.type == 'movie');

  String _fmtTime(num seconds) {
    final s = seconds.toInt().clamp(0, 1 << 30);
    final h = s ~/ 3600;
    final m = (s % 3600) ~/ 60;
    final sec = (s % 60).toString().padLeft(2, '0');
    return h > 0 ? '$h:${m.toString().padLeft(2, '0')}:$sec' : '$m:$sec';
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
        if (ss.isNotEmpty) {
          season = (ss.first['season_number'] as num?)?.toInt() ?? 1;
        }
      });
      if (!isMovie) {
        await _loadEpisodes();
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
    setState(() => episodesLoading = true);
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
    } catch (_) {
      if (mounted) {
        setState(() => episodesLoading = false);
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
    } catch (_) {}
  }

  Future<void> _setWatchlistStatus(String status) async {
    if (status == '__remove') return _toggleWatchlist();
    final type = widget.show.type ?? 'tv';
    await DangoApi.I.tvWatchlistSetStatus(
      DangoApi.I.tvMediaId(type, widget.show.id),
      status,
    );
    if (mounted) setState(() => watchlistStatus = status);
  }

  Widget _watchlistButton() {
    if (!inWatchlist) {
      return OutlinedButton.icon(
        onPressed: _toggleWatchlist,
        icon: const Icon(Icons.add),
        label: const Text('Watchlist'),
      );
    }
    final status = watchlistStatus ?? 'Watching';
    return PopupMenuButton<String>(
      tooltip: 'Watchlist status',
      onSelected: _setWatchlistStatus,
      itemBuilder: (_) => [
        for (final s in const [
          'Watching',
          'Completed',
          'On-Hold',
          'Dropped',
          'Planned',
        ])
          PopupMenuItem(
            value: s,
            child: Row(
              children: [
                Icon(
                  s == status ? Icons.check : Icons.circle_outlined,
                  size: 16,
                ),
                const SizedBox(width: 8),
                Text(s),
              ],
            ),
          ),
        const PopupMenuDivider(),
        const PopupMenuItem(
          value: '__remove',
          child: Text(
            'Remove from Watchlist',
            style: TextStyle(color: Colors.red),
          ),
        ),
      ],
      child: IgnorePointer(
        child: OutlinedButton.icon(
          onPressed: () {},
          icon: const Icon(Icons.check),
          label: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(status),
              const Icon(Icons.arrow_drop_down, size: 18),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _play({int? s, int? e}) async {
    final seasonNum = s ?? season;
    final epNum = e ?? 1;
    final total = (details?['number_of_seasons'] as num?)?.toInt();
    final nextSeason = nextSeasonNumber(
      seasons.map((x) => (x['season_number'] as num?)?.toInt() ?? 0).toList(),
      seasonNum,
      total,
    );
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
          episodes: episodes
              .map((x) => '${x['episode_number'] ?? ''}')
              .where((x) => x.isNotEmpty && x != '0')
              .toList(),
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
      setState(() {
        resume = latest.time > 5
            ? (
                season: latest.season ?? 1,
                episode: latest.episode ?? 1,
                time: latest.time,
              )
            : null;
      });
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final show = widget.show;
    final d = details;
    final poster = DangoApi.I.imageUrl(
      (d?['poster'] ?? show.thumbnail)?.toString(),
    );
    final backdrop = DangoApi.I.imageUrl(
      (d?['backdrop'] ?? show.bannerImage)?.toString(),
    );
    return Scaffold(
      body: loading
          ? const Center(child: CircularProgressIndicator())
          : error != null
          ? ErrorRetry(error!, onRetry: _load)
          : CustomScrollView(
              controller: _scroll,
              slivers: [
                SliverAppBar(
                  expandedHeight: 220,
                  pinned: true,
                  automaticallyImplyLeading: false,
                  leading: IconButton.filled(
                    style: IconButton.styleFrom(
                      backgroundColor: Colors.black54,
                      foregroundColor: Colors.white,
                      hoverColor: Colors.black87,
                    ),
                    onPressed: () => Navigator.of(context).maybePop(),
                    icon: const Icon(Icons.arrow_back),
                  ),
                  flexibleSpace: FlexibleSpaceBar(
                    background: backdrop.isNotEmpty
                        ? Image.network(
                            backdrop,
                            fit: BoxFit.cover,
                            filterQuality: FilterQuality.medium,
                            headers: DangoApi.I.authHeaders,
                            errorBuilder: (_, _, _) =>
                                Container(color: Colors.grey.shade900),
                          )
                        : Container(color: Colors.grey.shade900),
                  ),
                ),
                SliverPadding(
                  padding: const EdgeInsets.all(16),
                  sliver: SliverList(
                    delegate: SliverChildListDelegate([
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          ClipRRect(
                            borderRadius: BorderRadius.circular(8),
                            child: poster.isNotEmpty
                                ? Image.network(
                                    poster,
                                    width: 120,
                                    height: 180,
                                    fit: BoxFit.cover,
                                    filterQuality: FilterQuality.medium,
                                    headers: DangoApi.I.authHeaders,
                                    errorBuilder: (_, _, _) =>
                                        const SizedBox(width: 120, height: 180),
                                  )
                                : const SizedBox(width: 120, height: 180),
                          ),
                          const SizedBox(width: 16),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  (d?['title'] ?? show.displayTitle).toString(),
                                  style: Theme.of(context).textTheme.titleLarge,
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  [
                                        (d?['year'] ?? show.year)?.toString(),
                                        (d?['status'] ?? show.status)
                                            ?.toString(),
                                      ]
                                      .where(
                                        (e) =>
                                            e != null &&
                                            e.isNotEmpty &&
                                            e != 'null',
                                      )
                                      .join(' • '),
                                  style: TextStyle(color: Colors.grey.shade400),
                                ),
                                if (d?['vote_average'] != null)
                                  Padding(
                                    padding: const EdgeInsets.only(top: 4),
                                    child: Row(
                                      children: [
                                        const Icon(
                                          Icons.star,
                                          size: 16,
                                          color: Colors.amber,
                                        ),
                                        const SizedBox(width: 4),
                                        Text(
                                          (d?['vote_average'] as num?)
                                                  ?.toStringAsFixed(1) ??
                                              '',
                                        ),
                                      ],
                                    ),
                                  ),
                                const SizedBox(height: 12),
                                if (providers.isNotEmpty)
                                  DropdownButton<String>(
                                    value: provider,
                                    isExpanded: true,
                                    items: [
                                      for (final p in providers)
                                        DropdownMenuItem(
                                          value: p.id,
                                          child: Text(p.label),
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
                                const SizedBox(height: 8),
                                Wrap(
                                  spacing: 8,
                                  runSpacing: 8,
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  children: [
                                    FilledButton.icon(
                                      onPressed: () => _play(
                                        s: isMovie
                                            ? 1
                                            : (resume?.season ?? season),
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
                                      label: Text(
                                        isMovie
                                            ? (resume != null &&
                                                      resume!.time > 0
                                                  ? 'Resume ${_fmtTime(resume!.time)}'
                                                  : (resume != null
                                                        ? 'Resume'
                                                        : 'Play Movie'))
                                            : (resume != null
                                                  ? (resume!.time > 0
                                                        ? 'Resume S${resume!.season}E${resume!.episode} ${_fmtTime(resume!.time)}'
                                                        : 'Resume S${resume!.season}E${resume!.episode}')
                                                  : 'Play'),
                                      ),
                                    ),
                                    _watchlistButton(),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      if ((d?['overview'] ?? show.description) != null) ...[
                        const SizedBox(height: 12),
                        Text(
                          (d?['overview'] ?? show.description).toString(),
                          style: TextStyle(
                            color: Theme.of(context)
                                .colorScheme
                                .onSurfaceVariant,
                          ),
                        ),
                      ],
                      if (!isMovie) ...[
                        const SizedBox(height: 16),
                        Row(
                          children: [
                            Text(
                              'Episodes',
                              style: Theme.of(context).textTheme.titleMedium,
                            ),
                            const Spacer(),
                            if (seasons.isNotEmpty)
                              DropdownButton<int>(
                                value: season,
                                items: [
                                  for (final s in seasons)
                                    DropdownMenuItem(
                                      value: (s['season_number'] as num)
                                          .toInt(),
                                      child: Text(
                                        'Season ${(s['season_number'] as num).toInt()}',
                                      ),
                                    ),
                                ],
                                onChanged: (v) {
                                  if (v == null) return;
                                  setState(() => season = v);
                                  _loadEpisodes();
                                },
                              ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        if (episodesLoading)
                          const Padding(
                            padding: EdgeInsets.all(16),
                            child: Center(child: CircularProgressIndicator()),
                          )
                        else
                          for (final ep in episodes)
                            Card(
                              margin: const EdgeInsets.only(bottom: 8),
                              color: Theme.of(context)
                                  .colorScheme
                                  .surfaceContainerLow,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(12),
                                side: BorderSide(
                                  color: Theme.of(context).colorScheme.outline
                                      .withValues(alpha: 0.2),
                                ),
                              ),
                              child: ListTile(
                                contentPadding: const EdgeInsets.all(8),
                                leading: ep['still_path'] != null
                                    ? ClipRRect(
                                        borderRadius: BorderRadius.circular(8),
                                        child: Image.network(
                                          'https://image.tmdb.org/t/p/w300${ep['still_path']}',
                                          width: 96,
                                          height: 54,
                                          fit: BoxFit.cover,
                                          cacheWidth: 240,
                                          filterQuality: FilterQuality.medium,
                                          errorBuilder: (_, _, _) => Container(
                                            width: 96,
                                            height: 54,
                                            color: Theme.of(context)
                                                .colorScheme
                                                .surfaceContainerHighest,
                                          ),
                                        ),
                                      )
                                    : Container(
                                        width: 96,
                                        height: 54,
                                        decoration: BoxDecoration(
                                          color: Theme.of(context)
                                              .colorScheme
                                              .surfaceContainerHighest,
                                          borderRadius: BorderRadius.circular(
                                            8,
                                          ),
                                        ),
                                      ),
                                title: Text(
                                  'E${(ep['episode_number'] as num?)?.toInt() ?? ''} - ${(ep['name'] ?? '').toString()}',
                                ),
                                subtitle:
                                    ep['overview'] != null &&
                                        ep['overview'].toString().isNotEmpty
                                    ? Text(
                                        ep['overview'].toString(),
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                      )
                                    : null,
                                trailing: Icon(
                                  Icons.play_circle_outline,
                                  color: Theme.of(context).colorScheme.primary,
                                ),
                                onTap: () => _play(
                                  s: season,
                                  e:
                                      (ep['episode_number'] as num?)?.toInt() ??
                                      1,
                                ),
                              ),
                            ),
                      ],
                      const SizedBox(height: 32),
                    ]),
                  ),
                ),
              ],
            ),
    );
  }
}
