import 'package:material_ui/material_ui.dart';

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
  String? watchlistStatus;
  List<String> episodes = [];
  Set<String> watched = {};
  List<ProviderInfo> providers = [];
  String? selectedProvider;
  String mode = 'sub';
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
    setState(() => error = null);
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
      });
    } on ApiException catch (e) {
      if (e.isLanAuth || e.isProfileAuth) rethrow;
      if (e.isProviderAuth && mounted) {
        final ok = await _promptProviderAuth(e.provider ?? selectedProvider);
        if (ok && mounted) {
          _load();
          return;
        }
      }
      setState(() => error = e.message);
    } catch (e) {
      setState(() => error = '$e');
    }
  }

  Future<void> _switchProvider(String? provider) async {
    if (provider == null || provider == selectedProvider) return;
    DangoApi.I.setPref('player.provider.anime', provider);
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
    } on ApiException catch (e) {
      if (e.isProviderAuth && mounted) {
        final ok = await _promptProviderAuth(e.provider ?? provider);
        if (ok && mounted) {
          _switchProvider(provider);
          return;
        }
      }
      if (mounted) setState(() => episodes = []);
    } catch (e) {
      if (mounted) setState(() => episodes = []);
    }
  }

  ProviderInfo? get _currentProviderInfo {
    for (final p in providers) {
      if (p.id == selectedProvider) return p;
    }
    return null;
  }

  Future<bool> _promptProviderAuth(String? providerId) async {
    if (providerId == null || providerId.isEmpty) return false;
    final info = _currentProviderInfo;
    final auth = info?.auth ?? const ProviderAuth();
    final existing = await DangoApi.I.getProviderAuth(providerId);
    final cookieCtl = TextEditingController(text: existing.cookie);
    final uaCtl = TextEditingController(text: existing.ua);
    if (!mounted) return false;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('${info?.label ?? providerId} authentication'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (auth.instructions.isNotEmpty) Text(auth.instructions),
              if (auth.siteUrl.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(
                    'Site: ${auth.siteUrl}',
                    style: const TextStyle(fontSize: 12),
                  ),
                ),
              const SizedBox(height: 12),
              TextField(
                controller: cookieCtl,
                maxLines: 3,
                decoration: InputDecoration(
                  labelText: auth.cookieName.isNotEmpty
                      ? 'Cookie (${auth.cookieName})'
                      : 'Cookie',
                  hintText: 'Paste cookie value',
                ),
              ),
              if (auth.needsUa) ...[
                const SizedBox(height: 8),
                TextField(
                  controller: uaCtl,
                  decoration: const InputDecoration(
                    labelText: 'User-Agent',
                    hintText: 'Paste browser UA',
                  ),
                ),
              ],
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    if (ok != true) return false;
    await DangoApi.I.setProviderAuth(
      providerId,
      cookie: cookieCtl.text,
      ua: uaCtl.text,
    );
    return true;
  }

  Future<void> _toggleWatchlist() async {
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
  }

  Future<void> _setWatchlistStatus(String status) async {
    if (status == '__remove') return _toggleWatchlist();
    await DangoApi.I.watchlistSetStatus(widget.show.id, status);
    if (mounted) setState(() => watchlistStatus = status);
  }

  Widget _watchlistButton() {
    if (!inWatchlist) {
      return OutlinedButton.icon(
        onPressed: _toggleWatchlist,
        icon: const Icon(Icons.add),
        label: const Text('Add to Watchlist'),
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

  String _fmtResume(num seconds) {
    final s = seconds.toInt().clamp(0, 1 << 30);
    final h = s ~/ 3600;
    final m = (s % 3600) ~/ 60;
    final sec = (s % 60).toString().padLeft(2, '0');
    return h > 0 ? '$h:${m.toString().padLeft(2, '0')}:$sec' : '$m:$sec';
  }

  String _resumeLabel() {
    final s = _suggested;
    if (s == null) return 'Continue';
    return s.resumeTime > 0
        ? 'Resume EP ${s.episodeNumber} ${_fmtResume(s.resumeTime)}'
        : 'Resume EP ${s.episodeNumber}';
  }

  void _play(String episodeNumber, {num resumeTime = 0}) {
    Navigator.of(context).push(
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

  @override
  Widget build(BuildContext context) {
    final show = full ?? widget.show;
    return Scaffold(
      body: error != null
          ? ErrorRetry(error!, onRetry: _load)
          : CustomScrollView(
              controller: _scroll,
              slivers: [
                SliverAppBar(
                  expandedHeight: 200,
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
                    background:
                        show.bannerImage != null && show.bannerImage!.isNotEmpty
                        ? DangoImage(show.bannerImage)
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
                            child: DangoImage(
                              show.thumbnail,
                              width: 110,
                              height: 160,
                            ),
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
                                  Row(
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
                                                child: Text(
                                                  p.label +
                                                      (p.needsAuth
                                                          ? ' 🔑'
                                                          : ''),
                                                ),
                                              ),
                                          ],
                                          onChanged: _switchProvider,
                                        ),
                                      ),
                                      if (_currentProviderInfo?.needsAuth ==
                                          true)
                                        IconButton(
                                          icon: const Icon(Icons.vpn_key),
                                          tooltip: 'Provider auth',
                                          onPressed: () async {
                                            final ok =
                                                await _promptProviderAuth(
                                                  selectedProvider,
                                                );
                                            if (ok && mounted) _load();
                                          },
                                        ),
                                    ],
                                  ),
                                Wrap(
                                  spacing: 8,
                                  runSpacing: 8,
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  children: [
                                    FilledButton.icon(
                                      onPressed: episodes.isNotEmpty
                                          ? (watched.isEmpty
                                                ? () => _play(episodes.first)
                                                : _continue)
                                          : null,
                                      icon: const Icon(Icons.play_arrow),
                                      label: Text(
                                        watched.isEmpty
                                            ? 'Start Watching'
                                            : _resumeLabel(),
                                      ),
                                    ),
                                    _watchlistButton(),
                                    SegmentedButton<String>(
                                      showSelectedIcon: false,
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
                          style: TextStyle(
                            color: Theme.of(context)
                                .colorScheme
                                .onSurfaceVariant,
                          ),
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
                                    childAspectRatio: 2.4,
                                    crossAxisSpacing: 6,
                                    mainAxisSpacing: 6,
                                  ),
                              itemCount: episodes.length,
                              itemBuilder: (_, i) {
                                final ep = episodes[i];
                                final isWatched = watched.contains(ep);
                                final scheme = Theme.of(context).colorScheme;
                                return FilledButton.tonal(
                                  onPressed: () => _play(ep),
                                  style: FilledButton.styleFrom(
                                    minimumSize: const Size(0, 34),
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 10,
                                      vertical: 0,
                                    ),
                                    tapTargetSize:
                                        MaterialTapTargetSize.shrinkWrap,
                                    visualDensity: VisualDensity.compact,
                                    backgroundColor: isWatched
                                        ? scheme.primaryContainer
                                        : scheme.surfaceContainerHighest,
                                    foregroundColor: isWatched
                                        ? scheme.onPrimaryContainer
                                        : scheme.onSurface,
                                    side: BorderSide(
                                      color: isWatched
                                          ? scheme.primary.withValues(
                                              alpha: 0.55,
                                            )
                                          : scheme.outline.withValues(
                                              alpha: 0.35,
                                            ),
                                    ),
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(8),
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
}
