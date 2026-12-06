import 'package:material_ui/material_ui.dart';

import '../core/api.dart';
import '../core/breakpoints.dart';
import '../core/models.dart';

import '../widgets/common.dart';
import '../widgets/episode_picker.dart';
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
    } on ApiException catch (e) {
      if (e.isLanAuth || e.isProfileAuth) rethrow;
      if (e.isProviderAuth && mounted) {
        final ok = await _promptProviderAuth(e.provider ?? selectedProvider);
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
      cookie: cookieCtl.text.trim(),
      ua: uaCtl.text.trim(),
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
                  child: Text(p.label + (p.needsAuth ? ' 🔑' : '')),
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
              final ok = await _promptProviderAuth(selectedProvider);
              if (ok && mounted) _load();
            },
          ),
      ],
    );
  }

  Widget _episodePanel({required bool wide}) {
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
        items: stringEpisodeItems(episodes, watched: watched),
        currentId: _suggested?.episodeNumber,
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
      builder: (ctx) => FractionallySizedBox(
        heightFactor: 0.85,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
          child: EpisodePicker(
            items: stringEpisodeItems(episodes, watched: watched),
            currentId: _suggested?.episodeNumber,
            onSelect: (ep) {
              Navigator.pop(ctx);
              _play(ep);
            },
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
                      posterWidth: wide ? 180 : 110,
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
                        SegmentedButton<String>(
                          showSelectedIcon: false,
                          segments: const [
                            ButtonSegment(value: 'sub', label: Text('SUB')),
                            ButtonSegment(value: 'dub', label: Text('DUB')),
                          ],
                          selected: {mode},
                          onSelectionChanged: (v) {
                            setState(() => mode = v.first);
                            _load();
                          },
                        ),
                      ],
                    );
                    final overview =
                        show.description != null && show.description!.isNotEmpty
                        ? Text(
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
