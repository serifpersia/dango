import 'package:material_ui/material_ui.dart';

import '../core/api.dart';
import '../core/format.dart';
import '../core/breakpoints.dart';
import '../core/models.dart';

import '../widgets/common.dart';
import 'asmr_player_screen.dart';

class AsmrDetailScreen extends StatefulWidget {
  final AsmrWork work;
  const AsmrDetailScreen({super.key, required this.work});
  @override
  State<AsmrDetailScreen> createState() => _AsmrDetailScreenState();
}

class _AsmrDetailScreenState extends State<AsmrDetailScreen> {
  AsmrWorkDetail? detail;
  Map<String, dynamic>? libCheck;
  List<Map<String, dynamic>> progress = const [];
  bool loading = true;
  String? error;
  final _scroll = ScrollController();

  String get id => widget.work.rjCode;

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
      loading = true;
      error = null;
    });
    try {
      final results = await Future.wait([
        DangoApi.I.asmrWork(id, provider: widget.work.provider ?? ''),
        DangoApi.I.asmrLibraryCheck(id),
        DangoApi.I.asmrProgressByWork(id),
      ]);
      if (!mounted) return;
      setState(() {
        detail = results[0] as AsmrWorkDetail?;
        libCheck = results[1] as Map<String, dynamic>?;
        progress = (results[2] as List).cast<Map<String, dynamic>>();
        loading = false;
      });
    } on ApiException catch (e) {
      if (e.isLanAuth || e.isProfileAuth) rethrow;
      if (e.isProviderAuth && mounted) {
        setState(() => loading = false);
        final id = e.provider ?? widget.work.provider ?? '';
        final ok = await promptProviderAuth(context, providerId: id);
        if (ok && mounted) {
          _load();
          return;
        }
      }
      if (!mounted) return;
      setState(() {
        error = e.message;
        loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        error = '$e';
        loading = false;
      });
    }
  }

  Map<String, dynamic>? get _latestProgress {
    if (progress.isEmpty) return null;
    final sorted = [...progress]
      ..sort(
        (a, b) => ((b['updatedAt'] as num?) ?? 0).compareTo(
          (a['updatedAt'] as num?) ?? 0,
        ),
      );
    return sorted.first;
  }

  Future<void> _toggleLibrary() async {
    final inLib = libCheck?['inLibrary'] == true;
    try {
      if (inLib) {
        await DangoApi.I.asmrLibraryRemove(id);
      } else {
        await DangoApi.I.asmrLibraryAdd(
          rjCode: id,
          title: widget.work.name,
          thumbnail: widget.work.thumbnail,
          isAdult: widget.work.isAdult,
        );
      }
      final check = await DangoApi.I.asmrLibraryCheck(id);
      if (mounted) setState(() => libCheck = check as Map<String, dynamic>?);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Listening list update failed: $e')),
      );
    }
  }

  Future<void> _play(int index, {int? seekSeconds}) async {
    final d = detail;
    if (d == null || d.tracks.isEmpty) return;
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => AsmrPlayerScreen(
          work: widget.work,
          detail: d,
          initialTrackIndex: index,
          initialSeekSeconds: seekSeconds,
        ),
      ),
    );
    if (mounted) _load();
  }

  Widget _tracksSection(AsmrWorkDetail d) {
    final scheme = Theme.of(context).colorScheme;
    final byTrack = <int, Map<String, dynamic>>{};
    for (final r in progress) {
      final i = (r['trackIndex'] as num?)?.toInt();
      if (i == null) continue;
      final prev = byTrack[i];
      if (prev == null ||
          ((r['updatedAt'] as num?) ?? 0) >
              ((prev['updatedAt'] as num?) ?? 0)) {
        byTrack[i] = r;
      }
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SectionHeader(
          'Tracks',
          trailing: Text(
            '${d.tracks.length}',
            style: TextStyle(color: scheme.onSurfaceVariant),
          ),
        ),
        if (d.tracks.isEmpty)
          const EmptyState(
            icon: Icons.audiotrack_outlined,
            message: 'No audio streams available',
          )
        else
          for (var i = 0; i < d.tracks.length; i++)
            () {
              final row = byTrack[i];
              final ct = (row?['currentTime'] as num?) ?? 0;
              final dur = (row?['duration'] as num?) ?? 0;
              final watched = ct > 0 && (dur <= 5 || ct >= dur * 0.8);
              final inProgress = ct > 5 && dur > 5 && ct < dur * 0.8;
              final sub = inProgress
                  ? '${formatDuration(ct)} / ${formatDuration(dur)}'
                  : watched
                  ? 'Watched'
                  : (d.tracks[i].hls ? 'HLS' : 'MP3');
              return Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Material(
                  color: scheme.surfaceContainerLow,
                  clipBehavior: Clip.antiAlias,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                    side: BorderSide(
                      color: scheme.outlineVariant.withValues(alpha: 0.25),
                    ),
                  ),
                  child: ListTile(
                    leading: Icon(
                      watched
                          ? Icons.check_circle
                          : inProgress
                          ? Icons.play_circle
                          : Icons.play_circle_outline,
                      color: watched || inProgress ? scheme.primary : null,
                    ),
                    title: Text(d.tracks[i].resolutionStr),
                    subtitle: Text(sub),
                    trailing: (inProgress || watched)
                        ? SizedBox(
                            width: 56,
                            child: LinearProgressIndicator(
                              value: watched
                                  ? 1
                                  : (ct / dur).clamp(0, 1).toDouble(),
                            ),
                          )
                        : null,
                    onTap: () =>
                        _play(i, seekSeconds: ct > 0 ? ct.toInt() : null),
                  ),
                ),
              );
            }(),
      ],
    );
  }

  String _resumeLabel(Map<String, dynamic> latest) {
    final ct = (latest['currentTime'] as num?) ?? 0;
    return ct > 0 ? 'Resume ${formatDuration(ct)}' : 'Resume';
  }

  @override
  Widget build(BuildContext context) {
    final d = detail;
    final inLib = libCheck?['inLibrary'] == true;
    final latest = _latestProgress;
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      body: CustomScrollView(
        controller: _scroll,
        slivers: [
          DetailAppBar(bannerUrl: widget.work.thumbnail, expandedHeight: 200),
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
          else if (d == null)
            const SliverFillRemaining(
              hasScrollBody: false,
              child: EmptyState(
                icon: Icons.headphones_outlined,
                message: 'Work not found',
              ),
            )
          else
            SliverPadding(
              padding: contentPadding(context),
              sliver: SliverToBoxAdapter(
                child: LayoutBuilder(
                  builder: (context, c) {
                    final wide = c.maxWidth >= Breakpoints.desktop;
                    final hero = DetailHero(
                      posterUrl:
                          widget.work.thumbnail ??
                          (d.images.isNotEmpty ? d.images.first : null),
                      heroTag: 'asmr-$id',
                      posterIcon: Icons.headphones_outlined,
                      posterWidth: wide ? 260 : 150,
                      posterAspect: 16 / 9,
                      title: widget.work.name,
                      meta: d.rjCode,
                      actions: [
                        FilledButton.icon(
                          onPressed: d.tracks.isEmpty ? null : () => _play(0),
                          icon: const Icon(Icons.play_arrow),
                          label: const Text('Play'),
                        ),
                        if (latest != null &&
                            (latest['trackIndex'] as num?) != null &&
                            (latest['trackIndex'] as num).toInt() <
                                d.tracks.length)
                          FilledButton.tonalIcon(
                            onPressed: () => _play(
                              (latest['trackIndex'] as num).toInt(),
                              seekSeconds: (latest['currentTime'] as num?)
                                  ?.toInt(),
                            ),
                            icon: const Icon(Icons.history),
                            label: Text(_resumeLabel(latest)),
                          ),
                        OutlinedButton.icon(
                          onPressed: _toggleLibrary,
                          icon: Icon(inLib ? Icons.check : Icons.add),
                          label: Text(
                            inLib ? 'In listening list' : 'Add to list',
                          ),
                        ),
                      ],
                    );
                    final description = d.description.isNotEmpty
                        ? ExpandableText(
                            d.description,
                            style: TextStyle(
                              color: scheme.onSurfaceVariant,
                              height: 1.5,
                            ),
                          )
                        : null;
                    final tracks = _tracksSection(d);
                    if (!wide) {
                      return Padding(
                        padding: const EdgeInsets.only(bottom: 32),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            hero,
                            if (description != null) ...[
                              const SizedBox(height: 20),
                              description,
                            ],
                            const SizedBox(height: 24),
                            tracks,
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
                                if (description != null) ...[
                                  const SizedBox(height: 20),
                                  description,
                                ],
                              ],
                            ),
                          ),
                          const SizedBox(width: 32),
                          Expanded(flex: 4, child: tracks),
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
