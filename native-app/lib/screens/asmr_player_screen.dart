import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:video_player/video_player.dart';

import '../core/api.dart';
import '../core/discord_presence.dart';
import '../core/format.dart';
import '../core/models.dart';
import '../core/page_presence.dart';
import '../widgets/common.dart';
import '../widgets/media_player.dart';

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
  double _lastVolume = 1.0;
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
      if (n != null && mounted) {
        setState(() {
          _volume = n.clamp(0.0, 1.0);
          if (_volume > 0) _lastVolume = _volume;
        });
      }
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
    unawaited(DiscordPresence.I.clear());
    PagePresence.I.refresh();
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
    VideoPlayerController? c;
    try {
      c = await loadMediaController(
        rawUrl: raw,
        hls: track.hls,
        volume: _volume,
        seekTo: seekSeconds == null ? null : Duration(seconds: seekSeconds),
      );
      if (token != _trackToken || !mounted) {
        await c.dispose();
        return;
      }
      c.addListener(_onTick);
      await c.play();
      if (token != _trackToken || !mounted) {
        c.removeListener(_onTick);
        await c.pause();
        await c.dispose();
        return;
      }
      setState(() {
        _c = c;
        loading = false;
        _lastSaved = -1;
        _endHandled = false;
      });
      _scheduleSave();
      _sendPresence(force: true);
      _flushSave(force: true);
    } catch (e) {
      c?.removeListener(_onTick);
      await c?.dispose();
      if (token != _trackToken || !mounted) return;
      setState(() {
        error = '$e\nURL: $abs';
        loading = false;
      });
    }
  }

  bool _lastPlaying = false;
  bool _endHandled = false;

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
      if (_endHandled) return;
      _endHandled = true;
      _flushSave(force: true);
      _sendPresence(force: true);
      if (index < widget.detail.tracks.length - 1) {
        setState(() => index++);
        _loadTrack();
      }
      return;
    }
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
    final trackLabel =
        '${track.resolutionStr} (${index + 1}/${widget.detail.tracks.length})';
    final thumb = _images.isNotEmpty
        ? _images.first
        : (widget.work.thumbnail ?? '');
    final thumbs = _images.take(8).toList();
    unawaited(
      DiscordPresence.I.update(
        title: widget.work.name,
        state: trackLabel,
        isListening: true,
        isPlaying: c.value.isPlaying,
        currentTime: c.value.position.inSeconds,
        duration: c.value.duration.inSeconds,
        image: thumb,
        thumbnails: thumbs,
        isAdult: widget.work.isAdult,
      ),
    );
    try {
      await DangoApi.I.discordAsmrPresence(
        title: widget.work.name,
        trackLabel: trackLabel,
        isPlaying: c.value.isPlaying,
        thumbnail: thumb,
        thumbnails: thumbs,
        currentTime: c.value.position.inSeconds,
        duration: c.value.duration.inSeconds,
        isAdult: widget.work.isAdult,
        rjCode: widget.work.rjCode,
        sessionId: _sessionId,
      );
    } catch (_) {}
  }

  String _fmt(Duration d) => formatDuration(d.inSeconds);

  void _seekTo(Duration target) {
    final c = _c;
    if (c == null || !c.value.isInitialized) return;
    final dur = c.value.duration;
    var t = target;
    if (t < Duration.zero) t = Duration.zero;
    if (dur > Duration.zero && t > dur) t = dur;
    c.seekTo(t);
  }

  void _togglePlay() {
    final c = _c;
    if (c == null || loading) return;
    c.value.isPlaying ? c.pause() : c.play();
    _sendPresence(force: true);
    setState(() {});
  }

  void _changeTrack(int delta) {
    final next = index + delta;
    if (next < 0 || next >= widget.detail.tracks.length) return;
    _flushSave(force: true);
    setState(() => index = next);
    _loadTrack();
  }

  void _setVolume(double v) {
    final next = v.clamp(0.0, 1.0);
    _c?.setVolume(next);
    setState(() {
      _volume = next;
      if (next > 0) _lastVolume = next;
    });
    DangoApi.I.setPref('asmrVolume', '$next');
  }

  void _toggleMute() {
    if (_volume > 0) {
      _c?.setVolume(0);
      setState(() => _volume = 0);
      return;
    }
    _setVolume(_lastVolume > 0 ? _lastVolume : 1.0);
  }

  KeyEventResult _onKey(FocusNode _, KeyEvent e) {
    if (e is! KeyDownEvent && e is! KeyRepeatEvent) {
      return KeyEventResult.ignored;
    }
    final c = _c;
    if (c == null || !c.value.isInitialized) return KeyEventResult.ignored;
    final k = e.logicalKey;
    if (k == LogicalKeyboardKey.space) {
      if (e is KeyDownEvent) _togglePlay();
      return KeyEventResult.handled;
    }
    if (k == LogicalKeyboardKey.arrowLeft) {
      _seekTo(c.value.position - const Duration(seconds: 10));
      return KeyEventResult.handled;
    }
    if (k == LogicalKeyboardKey.arrowRight) {
      _seekTo(c.value.position + const Duration(seconds: 10));
      return KeyEventResult.handled;
    }
    if (k == LogicalKeyboardKey.arrowUp) {
      _setVolume(_volume + 0.05);
      return KeyEventResult.handled;
    }
    if (k == LogicalKeyboardKey.arrowDown) {
      _setVolume(_volume - 0.05);
      return KeyEventResult.handled;
    }
    if (k == LogicalKeyboardKey.keyM) {
      _toggleMute();
      return KeyEventResult.handled;
    }
    if (k == LogicalKeyboardKey.keyN) {
      _changeTrack(1);
      return KeyEventResult.handled;
    }
    if (k == LogicalKeyboardKey.keyP) {
      _changeTrack(-1);
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  Future<void> _showTracks() async {
    final scheme = Theme.of(context).colorScheme;
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
              child: Text('Tracks', style: Theme.of(ctx).textTheme.titleMedium),
            ),
            Flexible(
              child: ListView.builder(
                shrinkWrap: true,
                itemCount: widget.detail.tracks.length,
                itemBuilder: (_, i) {
                  final t = widget.detail.tracks[i];
                  final selected = i == index;
                  return ListTile(
                    selected: selected,
                    leading: Text('${i + 1}'.padLeft(2, '0')),
                    title: Text(
                      t.resolutionStr,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    subtitle: Text(t.hls ? 'HLS' : 'MP3'),
                    trailing: selected
                        ? Icon(Icons.equalizer, color: scheme.primary)
                        : null,
                    onTap: () {
                      Navigator.pop(ctx);
                      if (i != index) _changeTrack(i - index);
                    },
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = _c;
    final imgs = _images;
    final cover = imgs.isNotEmpty
        ? imgs[imageIndex.clamp(0, imgs.length - 1)]
        : null;
    final chapters = widget.detail.chapters;
    return Focus(
      autofocus: true,
      onKeyEvent: _onKey,
      child: Scaffold(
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
              if (error != null)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        'Could not play this track.',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.error,
                        ),
                      ),
                      ExpansionTile(
                        title: const Text(
                          'Details',
                          style: TextStyle(fontSize: 12),
                        ),
                        tilePadding: EdgeInsets.zero,
                        childrenPadding: EdgeInsets.zero,
                        children: [
                          Text(
                            error!,
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 11,
                              color: Theme.of(context)
                                  .colorScheme
                                  .onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          TextButton.icon(
                            onPressed: () => _loadTrack(),
                            icon: const Icon(Icons.refresh),
                            label: const Text('Retry'),
                          ),
                          if (index < widget.detail.tracks.length - 1)
                            TextButton.icon(
                              onPressed: () => _changeTrack(1),
                              icon: const Icon(Icons.skip_next),
                              label: const Text('Next track'),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
              MediaPlayerBar(
                controller: c,
                title: track.resolutionStr,
                subtitle:
                    'Track ${index + 1} of ${widget.detail.tracks.length}'
                    '${track.hls ? ' · HLS' : ' · MP3'}',
                loading: loading,
                isPlaying: c?.value.isPlaying ?? false,
                onTogglePlay: _togglePlay,
                canPrev: index > 0,
                onPrev: () => _changeTrack(-1),
                canNext: index < widget.detail.tracks.length - 1,
                onNext: () => _changeTrack(1),
                volume: _volume,
                onVolumeChange: c == null ? null : _setVolume,
                onToggleMute: _toggleMute,
                actions: [
                  IconButton(
                    icon: const Icon(Icons.queue_music),
                    tooltip: 'Tracks',
                    onPressed: widget.detail.tracks.length > 1
                        ? _showTracks
                        : null,
                  ),
                  if (chapters.isNotEmpty)
                    IconButton(
                      icon: const Icon(Icons.list),
                      tooltip: 'Chapters',
                      onPressed: () => _showChapters(context, chapters),
                    ),
                ],
              ),
            ],
          ),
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
