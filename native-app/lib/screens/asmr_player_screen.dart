import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:video_player/video_player.dart';

import '../core/api.dart';
import '../core/models.dart';
import '../widgets/common.dart';

class AsmrPlayerScreen extends StatefulWidget {
  final AsmrWork work;
  final AsmrWorkDetail detail;
  final int initialTrackIndex;
  final int? initialSeekSeconds;
  const AsmrPlayerScreen({
    super.key,
    required this.work,
    required this.detail,
    this.initialTrackIndex = 0,
    this.initialSeekSeconds,
  });
  @override
  State<AsmrPlayerScreen> createState() => _AsmrPlayerScreenState();
}

class _AsmrPlayerScreenState extends State<AsmrPlayerScreen> {
  VideoPlayerController? _c;
  int index = 0;
  int imageIndex = 0;
  bool loading = true;
  String? error;
  Timer? _saveTimer;
  Timer? _presenceTimer;
  num _lastSaved = -1;
  double _volume = 1.0;
  late final String _sessionId;
  int _trackToken = 0;

  AsmrTrack get track => widget.detail.tracks[index];
  List<String> get _images => widget.detail.images.isNotEmpty
      ? widget.detail.images
      : [if (widget.work.thumbnail != null) widget.work.thumbnail!];

  @override
  void initState() {
    super.initState();
    _sessionId =
        'asmr-${DateTime.now().millisecondsSinceEpoch}-${math.Random().nextInt(0x7fffffff)}';
    index = widget.initialTrackIndex.clamp(0, widget.detail.tracks.length - 1);
    DangoApi.I.getPref('asmrVolume').then((v) {
      final n = double.tryParse(v ?? '');
      if (n != null && mounted) setState(() => _volume = n.clamp(0.0, 1.0));
    });
    _loadTrack(seekSeconds: widget.initialSeekSeconds);
    _presenceTimer = Timer.periodic(
      const Duration(seconds: 15),
      (_) => _sendPresence(),
    );
  }

  @override
  void dispose() {
    _trackToken++;
    _saveTimer?.cancel();
    _presenceTimer?.cancel();
    _flushSave(force: true);
    DangoApi.I.discordClearPresence(_sessionId).catchError((_) {});
    _c?.removeListener(_onTick);
    _c?.dispose();
    super.dispose();
  }

  Uri _abs(String raw) {
    if (raw.startsWith('http://') || raw.startsWith('https://')) {
      return Uri.parse(raw);
    }
    final base = DangoApi.I.baseUrl ?? '';
    return Uri.parse('$base${raw.startsWith('/') ? '' : '/'}$raw');
  }

  Future<void> _loadTrack({int? seekSeconds}) async {
    final token = ++_trackToken;
    setState(() {
      loading = true;
      error = null;
    });
    final old = _c;
    _c = null;
    old?.removeListener(_onTick);
    await old?.dispose();
    if (token != _trackToken || !mounted) return;
    final raw = track.link.trim();
    final abs = _abs(raw);
    final isProxy = raw.startsWith('/api/proxy') || raw.startsWith('/api/');
    final candidates = <({Uri uri, VideoFormat? hint})>[
      (uri: abs, hint: track.hls ? VideoFormat.hls : null),
      (uri: abs, hint: track.hls ? VideoFormat.hls : VideoFormat.other),
      if (!isProxy)
        (
          uri: Uri.parse(
            '${DangoApi.I.baseUrl ?? ''}/api/proxy?url=${Uri.encodeComponent(raw)}',
          ),
          hint: null,
        ),
    ];
    Object? lastErr;
    for (final cand in candidates) {
      final c = VideoPlayerController.networkUrl(
        cand.uri,
        httpHeaders: {
          'User-Agent': 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36',
          'Accept': '*/*',
          ...DangoApi.I.authHeaders,
        },
        formatHint: cand.hint,
      );
      c.setLooping(false);
      try {
        await c.initialize();
        await c.setVolume(_volume);
        if (seekSeconds != null && seekSeconds > 0) {
          final dur = c.value.duration.inSeconds;
          final target = dur > 0
              ? seekSeconds.clamp(0, math.max(0, dur - 5)).toInt()
              : seekSeconds;
          await c.seekTo(Duration(seconds: target));
        }
        if (token != _trackToken || !mounted) {
          await c.dispose();
          return;
        }
        await c.play();
        if (token != _trackToken || !mounted) {
          await c.pause();
          await c.dispose();
          return;
        }
        c.addListener(_onTick);
        setState(() {
          _c = c;
          loading = false;
          _lastSaved = -1;
        });
        _scheduleSave();
        _sendPresence(force: true);
        _flushSave(force: true);
        return;
      } catch (e) {
        lastErr = e;
        await c.dispose();
      }
    }
    if (token != _trackToken || !mounted) return;
    setState(() {
      error = '$lastErr\nURL: $abs';
      loading = false;
    });
  }

  bool _lastPlaying = false;

  void _onTick() {
    if (!mounted) return;
    final c = _c;
    if (c == null || !c.value.isInitialized) return;
    final playing = c.value.isPlaying;
    if (playing != _lastPlaying) {
      _lastPlaying = playing;
      _sendPresence(force: true);
    }
    if (c.value.position >= c.value.duration &&
        c.value.duration > Duration.zero &&
        !playing) {
      _flushSave(force: true);
      _sendPresence(force: true);
      if (index < widget.detail.tracks.length - 1) {
        setState(() => index++);
        _loadTrack();
      }
      return;
    }
    setState(() {});
  }

  void _scheduleSave() {
    _saveTimer?.cancel();
    _saveTimer = Timer.periodic(
      const Duration(seconds: 5),
      (_) => _flushSave(),
    );
  }

  Future<void> _flushSave({bool force = false}) async {
    final c = _c;
    if (c == null || !c.value.isInitialized) return;
    final pos = c.value.position.inSeconds;
    final dur = c.value.duration.inSeconds;
    if (dur < 10) return;
    if (!force && (_lastSaved >= 0 && (pos - _lastSaved).abs() < 5)) return;
    _lastSaved = pos;
    try {
      await DangoApi.I.asmrSaveProgress(
        workId: widget.work.rjCode,
        trackIndex: index,
        trackLabel: track.resolutionStr,
        currentTime: pos,
        duration: dur,
        title: widget.work.name,
        thumbnail: _images.isNotEmpty ? _images.first : widget.work.thumbnail,
        rjCode: widget.work.rjCode,
        isAdult: widget.work.isAdult,
      );
    } catch (_) {}
  }

  Future<void> _sendPresence({bool force = false}) async {
    final c = _c;
    if (c == null || !c.value.isInitialized) return;
    try {
      await DangoApi.I.discordAsmrPresence(
        title: widget.work.name,
        trackLabel:
            '${track.resolutionStr} (${index + 1}/${widget.detail.tracks.length})',
        isPlaying: c.value.isPlaying,
        thumbnail: _images.isNotEmpty
            ? _images.first
            : (widget.work.thumbnail ?? ''),
        thumbnails: _images.take(8).toList(),
        currentTime: c.value.position.inSeconds,
        duration: c.value.duration.inSeconds,
        isAdult: widget.work.isAdult,
        rjCode: widget.work.rjCode,
        sessionId: _sessionId,
      );
    } catch (_) {}
  }

  String _fmt(Duration d) {
    final h = d.inHours;
    final m = d.inMinutes.remainder(60).toString().padLeft(2, '0');
    final s = d.inSeconds.remainder(60).toString().padLeft(2, '0');
    return h > 0 ? '$h:$m:$s' : '${d.inMinutes}:$s';
  }

  @override
  Widget build(BuildContext context) {
    final c = _c;
    final pos = c?.value.position ?? Duration.zero;
    final dur = c?.value.duration ?? Duration.zero;
    final playing = c?.value.isPlaying ?? false;
    final imgs = _images;
    final cover = imgs.isNotEmpty
        ? imgs[imageIndex.clamp(0, imgs.length - 1)]
        : null;
    final chapters = widget.detail.chapters;
    return Scaffold(
      appBar: AppBar(
        title: Text(
          widget.work.name,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
      ),
      body: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          children: [
            Expanded(
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 560),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      ClipRRect(
                        borderRadius: BorderRadius.circular(16),
                        child: AspectRatio(
                          aspectRatio: 16 / 9,
                          child: DangoImage(
                            cover,
                            cacheWidth: 900,
                            placeholderIcon: Icons.headphones_outlined,
                          ),
                        ),
                      ),
                      if (imgs.length > 1)
                        Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            IconButton(
                              icon: const Icon(Icons.chevron_left),
                              onPressed: imageIndex <= 0
                                  ? null
                                  : () => setState(() => imageIndex--),
                            ),
                            Text(
                              '${imageIndex + 1}/${imgs.length}',
                              style: Theme.of(context).textTheme.bodySmall,
                            ),
                            IconButton(
                              icon: const Icon(Icons.chevron_right),
                              onPressed: imageIndex >= imgs.length - 1
                                  ? null
                                  : () => setState(() => imageIndex++),
                            ),
                          ],
                        ),
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(height: 8),
            Text(
              track.resolutionStr,
              style: Theme.of(context).textTheme.titleMedium,
            ),
            Text(
              'Track ${index + 1} of ${widget.detail.tracks.length}${track.hls ? ' · HLS' : ' · MP3'}',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            if (error != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ),
            Slider(
              value: dur.inMilliseconds == 0
                  ? 0
                  : pos.inMilliseconds.clamp(0, dur.inMilliseconds).toDouble(),
              max: dur.inMilliseconds == 0 ? 1 : dur.inMilliseconds.toDouble(),
              onChanged: c == null
                  ? null
                  : (v) => c.seekTo(Duration(milliseconds: v.toInt())),
            ),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [Text(_fmt(pos)), Text(_fmt(dur))],
            ),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                IconButton(
                  icon: const Icon(Icons.skip_previous),
                  onPressed: index <= 0
                      ? null
                      : () {
                          _flushSave(force: true);
                          setState(() => index--);
                          _loadTrack();
                        },
                ),
                IconButton(
                  icon: const Icon(Icons.replay_10),
                  onPressed: c == null
                      ? null
                      : () => c.seekTo(pos - const Duration(seconds: 10)),
                ),
                FilledButton.icon(
                  onPressed: c == null || loading
                      ? null
                      : () {
                          playing ? c.pause() : c.play();
                          _sendPresence(force: true);
                          setState(() {});
                        },
                  icon: Icon(playing ? Icons.pause : Icons.play_arrow),
                  label: Text(
                    loading ? 'Loading' : (playing ? 'Pause' : 'Play'),
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.forward_10),
                  onPressed: c == null
                      ? null
                      : () => c.seekTo(pos + const Duration(seconds: 10)),
                ),
                IconButton(
                  icon: const Icon(Icons.skip_next),
                  onPressed: index >= widget.detail.tracks.length - 1
                      ? null
                      : () {
                          _flushSave(force: true);
                          setState(() => index++);
                          _loadTrack();
                        },
                ),
                if (chapters.isNotEmpty)
                  IconButton(
                    icon: const Icon(Icons.list),
                    tooltip: 'Chapters',
                    onPressed: () => _showChapters(context, chapters),
                  ),
              ],
            ),
            Row(
              children: [
                IconButton(
                  icon: Icon(_volume <= 0 ? Icons.volume_off : Icons.volume_up),
                  onPressed: () {
                    final nv = _volume > 0 ? 0.0 : 1.0;
                    c?.setVolume(nv);
                    setState(() => _volume = nv);
                    DangoApi.I.setPref('asmrVolume', '$nv');
                  },
                ),
                Expanded(
                  child: Slider(
                    value: _volume,
                    onChanged: c == null
                        ? null
                        : (v) {
                            c.setVolume(v);
                            setState(() => _volume = v);
                            DangoApi.I.setPref('asmrVolume', '$v');
                          },
                  ),
                ),
                SizedBox(width: 44, child: Text('${(_volume * 100).round()}%')),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _showChapters(
    BuildContext context,
    List<AsmrChapter> chapters,
  ) async {
    final c = _c;
    final current = c?.value.position.inSeconds ?? 0;
    int active = 0;
    for (var i = 0; i < chapters.length; i++) {
      if (current >= chapters[i].time) active = i;
    }
    await showModalBottomSheet<void>(
      context: context,
      builder: (ctx) => SafeArea(
        child: ListView.builder(
          itemCount: chapters.length,
          itemBuilder: (_, i) {
            final ch = chapters[i];
            final selected = i == active;
            return ListTile(
              selected: selected,
              leading: Text(_fmt(Duration(seconds: ch.time.toInt()))),
              title: Text(
                ch.label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              onTap: () {
                Navigator.pop(ctx);
                c?.seekTo(Duration(seconds: ch.time.toInt()));
              },
            );
          },
        ),
      ),
    );
  }
}
