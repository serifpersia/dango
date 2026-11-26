import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

import '../core/api.dart';
import '../core/models.dart';

class PlayerScreen extends StatefulWidget {
  final Show show;
  final String episodeNumber;
  final List<String> episodes;
  final String mode;
  final String? provider;
  final List<ProviderInfo> providers;

  const PlayerScreen({
    super.key,
    required this.show,
    required this.episodeNumber,
    required this.episodes,
    required this.mode,
    this.provider,
    this.providers = const [],
  });

  @override
  State<PlayerScreen> createState() => _PlayerScreenState();
}

class _PlayerScreenState extends State<PlayerScreen> {
  late final Player player;
  late final VideoController controller;
  late String episodeNumber;

  List<VideoSource> sources = [];
  List<SkipInterval> skips = [];
  VideoSource? selectedSource;
  VideoLink? selectedLink;
  StreamSubscription<Duration>? _positionSub;
  Timer? _saveTimer;
  bool saving = false;
  bool completedMarked = false;
  bool ended = false;
  SkipInterval? activeSkip;
  String? error;
  late String? provider = widget.provider;
  List<SubTrack> currentSubs = [];
  SubTrack? activeSub;
  bool subsOff = false;
  List<VideoSource> candidates = [];
  int candidateIndex = 0;
  String? playbackError;
  String? _resumePromptedFor;

  static const completionThreshold = 0.8;

  @override
  void initState() {
    super.initState();
    episodeNumber = widget.episodeNumber;
    player = Player();
    controller = VideoController(player);
    _listen();
    _load();
  }

  void _listen() {
    _positionSub = player.stream.position.listen(_onPosition);
    player.stream.error.listen((e) {
      if (ended) return;
      final msg = e.toString();
      if (msg.contains('external file') || msg.contains('subtitle-proxy')) {
        return;
      }
      final recovered = _onPlaybackError(msg);
      if (!recovered && mounted) {
        setState(
          () => error =
              'Stream failed: $e\nTry a different provider or source from the app bar.',
        );
      }
    });
    player.stream.completed.listen((done) {
      if (done && !ended) {
        ended = true;
        _save(_duration(), force: true);
        _onEpisodeEnded();
      }
    });
  }

  Show get show => widget.show;

  num _duration() => player.state.duration.inSeconds;

  static String _formatTime(num seconds) {
    if (seconds.isNaN || seconds <= 0) return '00:00';
    final s = seconds.round();
    final h = s ~/ 3600;
    final m = (s % 3600) ~/ 60;
    final sec = s % 60;
    final mm = m.toString().padLeft(2, '0');
    final ss = sec.toString().padLeft(2, '0');
    return h > 0 ? '${h.toString().padLeft(2, '0')}:$mm:$ss' : '$mm:$ss';
  }

  Future<bool> _askResume(num resume) async {
    final choice = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('Resume Playback?'),
        content: Text(
          'You were watching at ${_formatTime(resume)}. Would you like to continue?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Start Over'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Resume'),
          ),
        ],
      ),
    );
    return choice == true;
  }

  Future<void> _load() async {
    setState(() {
      sources = [];
      error = null;
      completedMarked = false;
      ended = false;
      activeSkip = null;
      candidates = [];
      candidateIndex = 0;
    });
    try {
      final results = await Future.wait([
        DangoApi.I.video(
          show.id,
          episodeNumber,
          mode: widget.mode,
          provider: provider,
        ),
        DangoApi.I.resumeTime(show.id, episodeNumber),
        DangoApi.I.skipTimes(show.id, episodeNumber),
      ]);
      final list = results[0] as List<VideoSource>;
      final resume = results[1] as num;
      skips = results[2] as List<SkipInterval>;
      if (list.isEmpty) {
        setState(() => error = 'No sources found for episode $episodeNumber');
        return;
      }
      final direct = list
          .where((s) => !s.isIframe && s.links.isNotEmpty)
          .map(_sortedSource)
          .toList();
      setState(() {
        sources = direct;
        candidates = direct;
      });
      if (direct.isEmpty) {
        setState(
          () => error = 'No direct sources found for episode $episodeNumber',
        );
        return;
      }
      var start = resume;
      final promptKey = '${show.id}/$episodeNumber';
      if (resume > 5 && _resumePromptedFor != promptKey) {
        _resumePromptedFor = promptKey;
        start = await _askResume(resume) ? resume : 0;
        if (!mounted) return;
      }
      await _playCandidate(0, resume: start);
      _startSaveTimer();
    } on ApiException catch (e) {
      setState(() => error = e.message);
    } catch (e) {
      setState(() => error = 'Failed to load stream: $e');
    }
  }

  VideoSource _sortedSource(VideoSource s) {
    final links = [...s.links]
      ..sort((a, b) {
        num ra = num.tryParse(a.resolutionStr) ?? 0;
        num rb = num.tryParse(b.resolutionStr) ?? 0;
        return rb.compareTo(ra);
      });
    return VideoSource(s.sourceName, s.isIframe, links, s.subtitles);
  }

  Future<void> _playCandidate(int index, {num resume = 0}) async {
    if (index >= candidates.length) {
      setState(() {
        error = 'Playback failed for all sources.';
        selectedSource = null;
        selectedLink = null;
      });
      return;
    }
    final source = candidates[index];
    setState(() {
      candidateIndex = index;
      selectedSource = source;
      selectedLink = source.links.first;
      error = null;
    });
    await player.open(
      Media(
        DangoApi.I.streamUrl(selectedLink!),
        httpHeaders: DangoApi.I.authHeaders,
        start: resume > 5 ? Duration(seconds: resume.round()) : null,
      ),
    );
    await _applySubtitles(source);
  }

  Future<void> _applySubtitles(VideoSource source) async {
    currentSubs = source.subtitles;
    if (subsOff || source.subtitles.isEmpty) {
      await player.setSubtitleTrack(SubtitleTrack.no());
      return;
    }
    final sub = activeSub != null && source.subtitles.contains(activeSub)
        ? activeSub
        : _defaultSub(source);
    await _setSub(sub);
  }

  SubTrack _defaultSub(VideoSource source) {
    for (final s in source.subtitles) {
      final lang = s.language.toLowerCase();
      if (lang.contains('english') || lang == 'en') return s;
    }
    return source.subtitles.first;
  }

  String? get _referer => selectedLink?.headers['Referer']?.toString();

  Future<void> _setSub(SubTrack? sub) async {
    activeSub = sub;
    if (sub == null) {
      await player.setSubtitleTrack(SubtitleTrack.no());
      return;
    }
    // set AFTER open(): opening media resets track selection.
    // Prefer a local temp file (mpv can be picky about network sub URLs),
    // fall back to the network URI via the proxy.
    if (await _setSubFromFile(sub)) return;
    await player.setSubtitleTrack(
      SubtitleTrack.uri(
        DangoApi.I.subtitleUrl(sub.url, referer: _referer),
        title: sub.label,
        language: sub.language,
      ),
    );
  }

  Future<bool> _setSubFromFile(SubTrack sub) async {
    try {
      final res = await http.get(
        Uri.parse(DangoApi.I.subtitleUrl(sub.url, referer: _referer)),
        headers: DangoApi.I.authHeaders,
      );
      if (res.statusCode != 200 || res.bodyBytes.isEmpty) {
        debugPrint('subtitle failed: ${res.statusCode} ${sub.url}');
        return false;
      }
      final dir = await getTemporaryDirectory();
      final file = File(
        '${dir.path}/sub_${show.id}_${episodeNumber}_${sub.label.hashCode}.vtt',
      );
      await file.writeAsBytes(res.bodyBytes, flush: true);
      await player.setSubtitleTrack(
        SubtitleTrack.uri(
          Uri.file(file.path).toString(),
          title: sub.label,
          language: sub.language,
        ),
      );
      return true;
    } catch (e) {
      debugPrint('subtitle failed: $e ${sub.url}');
      return false;
    }
  }

  Future<void> _pickSub(SubTrack? sub) async {
    setState(() => subsOff = sub == null);
    await _setSub(sub);
  }

  bool _onPlaybackError(String message) {
    playbackError = message;
    if (candidateIndex + 1 < candidates.length) {
      _playCandidate(candidateIndex + 1);
      return true;
    }
    return false;
  }

  void _startSaveTimer() {
    _saveTimer?.cancel();
    _saveTimer = Timer.periodic(const Duration(seconds: 5), (_) {
      final pos = player.state.position.inSeconds;
      if (pos > 0 && player.state.playing) _save(pos);
    });
  }

  Future<void> _save(num position, {bool force = false}) async {
    if (saving) return;
    final duration = _duration();
    if (duration <= 0 || position <= 0) return;
    saving = true;
    try {
      await DangoApi.I.saveProgress(
        show,
        episodeNumber,
        position,
        duration,
        isPlaying: player.state.playing && !ended,
      );
      if (position / duration >= completionThreshold && !completedMarked) {
        completedMarked = true;
        if (mounted) setState(() {});
      }
    } catch (_) {
    } finally {
      saving = false;
    }
  }

  void _onPosition(Duration pos) {
    if (skips.isEmpty) return;
    final seconds = pos.inMilliseconds / 1000;
    SkipInterval? current;
    for (final s in skips) {
      if (seconds >= s.startTime && seconds < s.endTime) {
        current = s;
        break;
      }
    }
    if (current != activeSkip && mounted) setState(() => activeSkip = current);
  }

  Future<void> _skipIntro() async {
    final s = activeSkip;
    if (s == null) return;
    await player.seek(Duration(milliseconds: (s.endTime * 1000).round()));
    setState(() => activeSkip = null);
  }

  Future<void> _onEpisodeEnded() async {
    final idx = widget.episodes.indexOf(episodeNumber);
    if (idx >= 0 && idx < widget.episodes.length - 1 && mounted) {
      final next = widget.episodes[idx + 1];
      final choice = await showDialog<String>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text('Episode $episodeNumber finished'),
          content: Text('Play episode $next?'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Close'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, 'next'),
              child: Text('Play EP $next'),
            ),
          ],
        ),
      );
      if (choice == 'next' && mounted) {
        setState(() => episodeNumber = next);
        _load();
      }
    }
  }

  @override
  void dispose() {
    if (!ended) {
      final pos = player.state.position.inSeconds;
      if (pos > 0) _save(pos, force: true);
    }
    _saveTimer?.cancel();
    _positionSub?.cancel();
    player.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        title: Text(
          '${show.displayTitle} — EP $episodeNumber'
          '${completedMarked ? " ✓" : ""}',
        ),
        actions: [
          PopupMenuButton<Object>(
            icon: Icon(
              Icons.subtitles,
              color: subsOff
                  ? Colors.white38
                  : (activeSub != null ? null : Colors.white38),
            ),
            tooltip: 'Subtitles',
            onSelected: (v) {
              if (v is SubTrack) {
                _pickSub(v);
              } else if (v == 'off') {
                _pickSub(null);
              }
            },
            itemBuilder: (_) => [
              const PopupMenuItem(
                value: 'off',
                child: Text(
                  'Off',
                  style: TextStyle(fontWeight: FontWeight.bold),
                ),
              ),
              if (currentSubs.isNotEmpty) const PopupMenuDivider(),
              for (final s in currentSubs)
                PopupMenuItem(
                  value: s,
                  child: Row(
                    children: [
                      if (!subsOff && activeSub == s)
                        const Icon(Icons.check, size: 16)
                      else
                        const SizedBox(width: 16),
                      const SizedBox(width: 4),
                      Expanded(
                        child: Text(
                          [
                            s.label,
                            s.language,
                          ].where((p) => p.isNotEmpty).join(' — '),
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
          if (widget.providers.length > 1)
            PopupMenuButton<String>(
              icon: const Icon(Icons.dns),
              tooltip: 'Provider',
              onSelected: (p) {
                if (p == provider) return;
                setState(() => provider = p);
                _load();
              },
              itemBuilder: (_) => [
                for (final p in widget.providers)
                  PopupMenuItem(
                    value: p.id,
                    child: Text(
                      p.label,
                      style: TextStyle(
                        color: p.id == provider
                            ? Theme.of(context).colorScheme.primary
                            : null,
                      ),
                    ),
                  ),
              ],
            ),
          if (widget.episodes.length > 1)
            PopupMenuButton<String>(
              icon: const Icon(Icons.format_list_numbered),
              tooltip: 'Episodes',
              onSelected: (ep) {
                if (ep == episodeNumber) return;
                setState(() => episodeNumber = ep);
                _load();
              },
              itemBuilder: (_) => [
                for (final ep in widget.episodes)
                  PopupMenuItem(
                    value: ep,
                    child: Text(
                      'EP $ep',
                      style: TextStyle(
                        color: ep == episodeNumber
                            ? Theme.of(context).colorScheme.primary
                            : null,
                      ),
                    ),
                  ),
              ],
            ),
          if (sources.length > 1)
            PopupMenuButton<VideoSource>(
              icon: const Icon(Icons.video_settings),
              tooltip: 'Source',
              onSelected: (s) async {
                if (s.links.isEmpty) return;
                final links = [...s.links]
                  ..sort((a, b) {
                    num ra = num.tryParse(a.resolutionStr) ?? 0;
                    num rb = num.tryParse(b.resolutionStr) ?? 0;
                    return rb.compareTo(ra);
                  });
                final pos = player.state.position;
                setState(() {
                  selectedSource = s;
                  selectedLink = links.first;
                });
                await player.open(
                  Media(
                    DangoApi.I.streamUrl(links.first),
                    httpHeaders: DangoApi.I.authHeaders,
                    start: pos > Duration.zero ? pos : null,
                  ),
                );
                await _applySubtitles(s);
              },
              itemBuilder: (_) => [
                for (final s in sources)
                  PopupMenuItem(value: s, child: Text(s.sourceName)),
              ],
            ),
        ],
      ),
      body: Stack(
        children: [
          Center(
            child: error != null
                ? Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        error!,
                        textAlign: TextAlign.center,
                        style: const TextStyle(color: Colors.red),
                      ),
                      const SizedBox(height: 12),
                      FilledButton.tonal(
                        onPressed: _load,
                        child: const Text('Retry'),
                      ),
                    ],
                  )
                : AspectRatio(
                    aspectRatio: 16 / 9,
                    child: Video(controller: controller),
                  ),
          ),
          if (activeSkip != null)
            Positioned(
              right: 24,
              bottom: 96,
              child: FilledButton(
                onPressed: _skipIntro,
                child: Text('Skip ${activeSkip!.skipType.toUpperCase()}'),
              ),
            ),
        ],
      ),
    );
  }
}
