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
  String _preferredQuality = 'auto';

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
      if (msg.contains('external file') || msg.contains('subtitle-proxy')) return;
      _onPlaybackError(msg);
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
      if (e.isProviderAuth && mounted) {
        final ok = await _promptProviderAuth(e.provider ?? provider);
        if (ok && mounted) { _load(); return; }
      }
      setState(() => error = e.isProviderAuth
          ? 'Provider auth required for ${e.provider ?? provider ?? 'this source'}.\nOpen key icon, paste cookie/UA, then retry.'
          : _friendlyError(e.message));
    } catch (e) {
      setState(() => error = 'Failed to load stream: $e');
    }
  }

  List<String> get _qualityOptions {
    final vals = <String>{};
    for (final s in sources) {
      for (final l in s.links) {
        final q = l.resolutionStr.trim();
        if (q.isNotEmpty) vals.add(q);
      }
    }
    final list = vals.toList()
      ..sort((a, b) => (num.tryParse(b) ?? 0).compareTo(num.tryParse(a) ?? 0));
    return ['auto', ...list];
  }

  VideoLink _pickLink(VideoSource s) {
    if (_preferredQuality != 'auto') {
      for (final l in s.links) {
        if (l.resolutionStr.trim() == _preferredQuality) return l;
      }
    }
    return s.links.first;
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
    final link = _pickLink(source);
    setState(() {
      candidateIndex = index;
      selectedSource = source;
      selectedLink = link;
      error = null;
    });
    await player.open(
      Media(
        DangoApi.I.streamUrl(link),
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

  ProviderInfo? get _currentProviderInfo {
    for (final p in widget.providers) {
      if (p.id == provider) return p;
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
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            if (auth.instructions.isNotEmpty) Text(auth.instructions),
            if (auth.siteUrl.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 8), child: Text('Site: ${auth.siteUrl}', style: const TextStyle(fontSize: 12))),
            const SizedBox(height: 12),
            TextField(controller: cookieCtl, maxLines: 3, decoration: InputDecoration(labelText: auth.cookieName.isNotEmpty ? 'Cookie (${auth.cookieName})' : 'Cookie', hintText: 'Paste cookie value')),
            if (auth.needsUa) ...[
              const SizedBox(height: 8),
              TextField(controller: uaCtl, decoration: const InputDecoration(labelText: 'User-Agent', hintText: 'Paste browser UA')),
            ],
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Save')),
        ],
      ),
    );
    if (ok != true) return false;
    await DangoApi.I.setProviderAuth(providerId, cookie: cookieCtl.text, ua: uaCtl.text);
    return true;
  }

  bool _looksLikeAuthError(String message) {
    final m = message.toLowerCase();
    return m.contains('303') || m.contains('401') || m.contains('403') || m.contains('forbidden') || m.contains('unauthorized') || m.contains('cookie') || m.contains('cloudflare');
  }

  String _friendlyError(String raw) {
    if (_looksLikeAuthError(raw)) {
      final p = _currentProviderInfo;
      final site = p?.auth.siteUrl.isNotEmpty == true ? '\nSite: ${p!.auth.siteUrl}' : '';
      return 'Source blocked (${raw.length > 80 ? raw.substring(0, 80) : raw}).\nThis provider may require cookie/auth or a site visit.$site\nUse the key icon to set provider credentials, then retry.';
    }
    return raw;
  }

  bool _onPlaybackError(String message) {
    playbackError = message;
    if (_looksLikeAuthError(message) && _currentProviderInfo?.needsAuth == true) {
      setState(() => error = _friendlyError(message));
      return true;
    }
    if (candidateIndex + 1 < candidates.length) {
      _playCandidate(candidateIndex + 1);
      return true;
    }
    setState(() => error = _friendlyError(message));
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
                final sorted = _sortedSource(s);
                final link = _pickLink(sorted);
                final pos = player.state.position;
                setState(() {
                  selectedSource = sorted;
                  selectedLink = link;
                });
                await player.open(
                  Media(
                    DangoApi.I.streamUrl(link),
                    httpHeaders: DangoApi.I.authHeaders,
                    start: pos > Duration.zero ? pos : null,
                  ),
                );
                await _applySubtitles(sorted);
              },
              itemBuilder: (_) => [
                for (final s in sources)
                  PopupMenuItem(
                    value: s,
                    child: Text(s.sourceName, style: TextStyle(color: s == selectedSource ? Theme.of(context).colorScheme.primary : null)),
                  ),
              ],
            ),
          PopupMenuButton<String>(
            icon: const Icon(Icons.high_quality),
            tooltip: 'Quality',
            onSelected: (q) async {
              setState(() => _preferredQuality = q);
              final s = selectedSource;
              if (s == null) return;
              final link = _pickLink(_sortedSource(s));
              final pos = player.state.position;
              setState(() => selectedLink = link);
              await player.open(
                Media(
                  DangoApi.I.streamUrl(link),
                  httpHeaders: DangoApi.I.authHeaders,
                  start: pos > Duration.zero ? pos : null,
                ),
              );
              await _applySubtitles(s);
            },
            itemBuilder: (_) => [
              for (final q in _qualityOptions)
                PopupMenuItem(
                  value: q,
                  child: Text(q == 'auto' ? 'Auto (best)' : '${q}p', style: TextStyle(color: q == _preferredQuality ? Theme.of(context).colorScheme.primary : null)),
                ),
            ],
          ),
          if (_currentProviderInfo?.needsAuth == true)
            IconButton(
              icon: const Icon(Icons.vpn_key),
              tooltip: 'Provider auth',
              onPressed: () async {
                final ok = await _promptProviderAuth(provider);
                if (ok && mounted) _load();
              },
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
                      Padding(
                        padding: const EdgeInsets.all(24),
                        child: Text(
                          error!,
                          textAlign: TextAlign.center,
                          style: const TextStyle(color: Colors.redAccent),
                        ),
                      ),
                      Wrap(spacing: 8, alignment: WrapAlignment.center, children: [
                        FilledButton.tonal(onPressed: _load, child: const Text('Retry')),
                        if (_currentProviderInfo?.needsAuth == true)
                          FilledButton(onPressed: () async { final ok = await _promptProviderAuth(provider); if (ok && mounted) _load(); }, child: const Text('Set Provider Auth')),
                      ]),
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
