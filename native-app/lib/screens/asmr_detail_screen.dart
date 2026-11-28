import 'package:material_ui/material_ui.dart';

import '../core/api.dart';
import '../core/models.dart';
import '../core/smooth_scroll.dart';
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
  final _scroll = SmoothScrollController();

  String get id => widget.work.rjCode;

  String _fmtDur(num s) {
    final d = Duration(seconds: s.toInt().clamp(0, 1 << 30));
    final h = d.inHours;
    final m = d.inMinutes.remainder(60).toString().padLeft(2, '0');
    final sec = d.inSeconds.remainder(60).toString().padLeft(2, '0');
    return h > 0 ? '$h:$m:$sec' : '${d.inMinutes}:$sec';
  }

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
    progress.sort(
      (a, b) => ((b['updatedAt'] as num?) ?? 0).compareTo(
        (a['updatedAt'] as num?) ?? 0,
      ),
    );
    return progress.first;
  }

  Future<void> _toggleLibrary() async {
    final inLib = libCheck?['inLibrary'] == true;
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
  }

  void _play(int index, {int? seekSeconds}) async {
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

  @override
  Widget build(BuildContext context) {
    final d = detail;
    final inLib = libCheck?['inLibrary'] == true;
    final latest = _latestProgress;
    return Scaffold(
      appBar: AppBar(
        title: Text(
          widget.work.name,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
      ),
      body: loading
          ? const Center(child: CircularProgressIndicator())
          : error != null
          ? ErrorRetry(error!, onRetry: _load)
          : d == null
          ? const Center(child: Text('Work not found.'))
          : ListView(
              controller: _scroll,
              padding: const EdgeInsets.all(16),
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(
                      width: 180,
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(12),
                        child: AspectRatio(
                          aspectRatio: 16 / 9,
                          child: DangoImage(
                            widget.work.thumbnail ??
                                (d.images.isNotEmpty ? d.images.first : null),
                            cacheWidth: 420,
                            placeholderIcon: Icons.headphones_outlined,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 16),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            widget.work.name,
                            style: Theme.of(context).textTheme.titleLarge,
                          ),
                          const SizedBox(height: 4),
                          Text(
                            d.rjCode,
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                          const SizedBox(height: 12),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              FilledButton.icon(
                                onPressed: d.tracks.isEmpty
                                    ? null
                                    : () => _play(0),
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
                                  label: Text(() {
                                    final ct =
                                        (latest['currentTime'] as num?) ?? 0;
                                    return ct > 0
                                        ? 'Resume ${_fmtDur(ct)}'
                                        : 'Resume';
                                  }()),
                                ),
                              OutlinedButton.icon(
                                onPressed: _toggleLibrary,
                                icon: Icon(inLib ? Icons.check : Icons.add),
                                label: Text(
                                  inLib ? 'In listening list' : 'Add to list',
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                if (d.description.isNotEmpty) ...[
                  const SizedBox(height: 16),
                  Text(
                    d.description,
                    style: Theme.of(context).textTheme.bodyMedium,
                  ),
                ],
                const SizedBox(height: 20),
                Text(
                  'Tracks (${d.tracks.length})',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 8),
                if (d.tracks.isEmpty)
                  const Text('No audio streams available.')
                else ...[
                  for (var i = 0; i < d.tracks.length; i++)
                    () {
                      final p = progress
                          .where((r) => (r['trackIndex'] as num?)?.toInt() == i)
                          .toList();
                      p.sort(
                        (a, b) => ((b['updatedAt'] as num?) ?? 0).compareTo(
                          (a['updatedAt'] as num?) ?? 0,
                        ),
                      );
                      final row = p.isEmpty ? null : p.first;
                      final ct = (row?['currentTime'] as num?) ?? 0;
                      final dur = (row?['duration'] as num?) ?? 0;
                      final watched = ct > 0 && (dur <= 5 || ct >= dur * 0.8);
                      final inProgress = ct > 5 && dur > 5 && ct < dur * 0.8;
                      final sub = inProgress
                          ? '${_fmtDur(ct)} / ${_fmtDur(dur)}'
                          : watched
                          ? 'Watched'
                          : (d.tracks[i].hls ? 'HLS' : 'MP3');
                      return Card(
                        child: ListTile(
                          leading: const Icon(Icons.play_circle_outline),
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
                      );
                    }(),
                ],
              ],
            ),
    );
  }
}
