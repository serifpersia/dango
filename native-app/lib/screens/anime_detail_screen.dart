import 'package:flutter/material.dart';

import '../core/api.dart';
import '../core/models.dart';
import '../widgets/common.dart';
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
  List<String> episodes = [];
  Set<String> watched = {};
  List<ProviderInfo> providers = [];
  String? selectedProvider;
  String mode = 'sub';
  String? error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => error = null);
    try {
      final providerList = await DangoApi.I.providers()
        ..removeWhere((p) => !p.supports(mode));
      if (selectedProvider == null ||
          !providerList.any((p) => p.id == selectedProvider)) {
        selectedProvider = providerList.isNotEmpty
            ? providerList.first.id
            : null;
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
      ]);
      if (!mounted) return;
      setState(() {
        full = results[0] as Show? ?? widget.show;
        final check = results[1] as Map<dynamic, dynamic>;
        inWatchlist = check['inWatchlist'] == true;
        episodes = results[2] as List<String>;
        watched = (results[3] as List<String>).toSet();
        providers = providerList;
      });
    } on ApiException catch (e) {
      if (e.isLanAuth || e.isProfileAuth) rethrow;
      setState(() => error = e.message);
    } catch (e) {
      setState(() => error = '$e');
    }
  }

  Future<void> _switchProvider(String? provider) async {
    if (provider == null || provider == selectedProvider) return;
    setState(() {
      selectedProvider = provider;
      episodes = [];
    });
    try {
      final list = await DangoApi.I.episodes(
        widget.show.id,
        mode: mode,
        provider: provider,
      );
      if (!mounted) return;
      setState(() => episodes = list);
    } catch (e) {
      if (mounted) setState(() => episodes = []);
    }
  }

  Future<void> _toggleWatchlist() async {
    if (inWatchlist) {
      await DangoApi.I.watchlistRemove(widget.show.id);
    } else {
      await DangoApi.I.watchlistAdd(widget.show);
    }
    setState(() => inWatchlist = !inWatchlist);
  }

  void _play(String episodeNumber) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => PlayerScreen(
          show: full ?? widget.show,
          episodeNumber: episodeNumber,
          episodes: episodes,
          mode: mode,
          provider: selectedProvider,
          providers: providers,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final show = full ?? widget.show;
    final posterUrl = DangoApi.I.imageUrl(show.thumbnail);
    final bannerUrl = DangoApi.I.imageUrl(show.bannerImage);
    return Scaffold(
      body: error != null
          ? ErrorRetry(error!, onRetry: _load)
          : CustomScrollView(
              slivers: [
                SliverAppBar(
                  expandedHeight: 200,
                  pinned: true,
                  flexibleSpace: FlexibleSpaceBar(
                    background: bannerUrl.isNotEmpty
                        ? Image.network(
                            bannerUrl,
                            fit: BoxFit.cover,
                            headers: DangoApi.I.authHeaders,
                            errorBuilder: (_, e, _) {
                              debugPrint('image failed: $bannerUrl ($e)');
                              return Container(color: Colors.grey.shade900);
                            },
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
                            child: posterUrl.isNotEmpty
                                ? Image.network(
                                    posterUrl,
                                    width: 110,
                                    fit: BoxFit.cover,
                                    headers: DangoApi.I.authHeaders,
                                    errorBuilder: (_, e, _) {
                                      debugPrint(
                                        'image failed: $posterUrl ($e)',
                                      );
                                      return const SizedBox(
                                        width: 110,
                                        height: 160,
                                      );
                                    },
                                  )
                                : const SizedBox(width: 110, height: 160),
                          ),
                          const SizedBox(width: 16),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  show.displayTitle,
                                  style: Theme.of(context).textTheme.titleLarge,
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  [
                                    if (show.year != null) '${show.year}',
                                    if (show.type != null) show.type!,
                                    if (show.episodeCount != null &&
                                        show.episodeCount.toString().isNotEmpty)
                                      '${show.episodeCount} eps',
                                    if (show.status != null) show.status!,
                                  ].join(' • '),
                                  style: TextStyle(color: Colors.grey.shade400),
                                ),
                                const SizedBox(height: 4),
                                if (show.score != null)
                                  Row(
                                    children: [
                                      const Icon(
                                        Icons.star,
                                        size: 16,
                                        color: Colors.amber,
                                      ),
                                      const SizedBox(width: 4),
                                      Text('${show.score}/10'),
                                    ],
                                  ),
                                const SizedBox(height: 12),
                                if (providers.length > 1)
                                  DropdownButton<String>(
                                    value: selectedProvider,
                                    isExpanded: true,
                                    hint: const Text('Provider'),
                                    items: [
                                      for (final p in providers)
                                        DropdownMenuItem(
                                          value: p.id,
                                          child: Text(p.label),
                                        ),
                                    ],
                                    onChanged: _switchProvider,
                                  ),
                                Wrap(
                                  spacing: 8,
                                  runSpacing: 8,
                                  children: [
                                    FilledButton.icon(
                                      onPressed: episodes.isNotEmpty
                                          ? () => _play(
                                              watched.isNotEmpty
                                                  ? _nextEpisode()
                                                  : episodes.first,
                                            )
                                          : null,
                                      icon: const Icon(Icons.play_arrow),
                                      label: Text(
                                        watched.isEmpty
                                            ? 'Start Watching'
                                            : 'Continue',
                                      ),
                                    ),
                                    OutlinedButton.icon(
                                      onPressed: _toggleWatchlist,
                                      icon: Icon(
                                        inWatchlist ? Icons.check : Icons.add,
                                      ),
                                      label: Text(
                                        inWatchlist
                                            ? 'In Watchlist'
                                            : 'Add to Watchlist',
                                      ),
                                    ),
                                    SegmentedButton<String>(
                                      segments: const [
                                        ButtonSegment(
                                          value: 'sub',
                                          label: Text('SUB'),
                                        ),
                                        ButtonSegment(
                                          value: 'dub',
                                          label: Text('DUB'),
                                        ),
                                      ],
                                      selected: {mode},
                                      onSelectionChanged: (v) {
                                        setState(() => mode = v.first);
                                        _load();
                                      },
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      if (show.genres.isNotEmpty) ...[
                        const SizedBox(height: 12),
                        Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          children: [
                            for (final g in show.genres)
                              Chip(
                                label: Text(
                                  g,
                                  style: const TextStyle(fontSize: 12),
                                ),
                                visualDensity: VisualDensity.compact,
                              ),
                          ],
                        ),
                      ],
                      if (show.description != null &&
                          show.description!.isNotEmpty) ...[
                        const SizedBox(height: 12),
                        Text(
                          show.description!,
                          style: TextStyle(color: Colors.grey.shade300),
                        ),
                      ],
                      const SizedBox(height: 16),
                      Text(
                        'Episodes',
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      const SizedBox(height: 8),
                      if (episodes.isEmpty)
                        const Padding(
                          padding: EdgeInsets.all(8),
                          child: Text('No episodes available'),
                        )
                      else
                        LayoutBuilder(
                          builder: (context, constraints) {
                            final columns = (constraints.maxWidth / 90)
                                .floor()
                                .clamp(3, 12);
                            return GridView.builder(
                              shrinkWrap: true,
                              physics: const NeverScrollableScrollPhysics(),
                              gridDelegate:
                                  SliverGridDelegateWithFixedCrossAxisCount(
                                    crossAxisCount: columns,
                                    childAspectRatio: 1.6,
                                    crossAxisSpacing: 6,
                                    mainAxisSpacing: 6,
                                  ),
                              itemCount: episodes.length,
                              itemBuilder: (_, i) {
                                final ep = episodes[i];
                                final isWatched = watched.contains(ep);
                                return OutlinedButton(
                                  onPressed: () => _play(ep),
                                  style: OutlinedButton.styleFrom(
                                    backgroundColor: isWatched
                                        ? Colors.green.withValues(alpha: 0.15)
                                        : null,
                                    side: BorderSide(
                                      color: isWatched
                                          ? Colors.green
                                          : Colors.white24,
                                    ),
                                  ),
                                  child: Text(
                                    ep.contains('.') ? ep : 'EP $ep',
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                );
                              },
                            );
                          },
                        ),
                      const SizedBox(height: 32),
                    ]),
                  ),
                ),
              ],
            ),
    );
  }

  String _nextEpisode() {
    for (final ep in episodes) {
      if (!watched.contains(ep)) return ep;
    }
    return episodes.first;
  }
}
