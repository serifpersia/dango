import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
// ignore: deprecated_member_use
import 'package:window_manager/legacy.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:video_player/video_player.dart';
import 'package:wakelock_plus/wakelock_plus.dart';
import 'package:fvp/fvp.dart' as fvp;

import '../core/api.dart';
import '../core/breakpoints.dart';
import '../core/models.dart';
import '../core/page_presence.dart';
import '../core/playback.dart';
import '../widgets/player/dango_player_controls.dart';
import 'anime_detail_screen.dart';
import 'tv_detail_screen.dart';

int _qualityHeight(String label) {
  final match = RegExp(r'\d{3,4}').firstMatch(label);
  return match == null ? 0 : int.tryParse(match.group(0)!) ?? 0;
}

class PlayerScreen extends StatefulWidget {
  final Show show;
  final String episodeNumber;
  final List<String> episodes;
  final String mode;
  final String? provider;
  final List<ProviderInfo> providers;
  final num initialResumeTime;
  final bool isTv;
  final int? tvSeason;
  final int? tvEpisode;
  final int? tvNextSeason;
  final int? tvTotalSeasons;
  final String? tvTmdbId;
  final bool isMature;
  final String? matureProvider;
  final String? matureNativeId;

  const PlayerScreen({
    super.key,
    required this.show,
    required this.episodeNumber,
    required this.episodes,
    required this.mode,
    this.provider,
    this.providers = const [],
    this.initialResumeTime = 0,
    this.isTv = false,
    this.tvSeason,
    this.tvEpisode,
    this.tvNextSeason,
    this.tvTotalSeasons,
    this.tvTmdbId,
    this.isMature = false,
    this.matureProvider,
    this.matureNativeId,
  });

  @override
  State<PlayerScreen> createState() => _PlayerScreenState();
}

class _PlayerScreenState extends State<PlayerScreen>
    with WidgetsBindingObserver {
  VideoPlayerController? controller;
  late String episodeNumber;

  List<VideoSource> sources = [];
  List<SkipInterval> skips = [];
  VideoSource? selectedSource;
  VideoLink? selectedLink;
  List<String> tvServers = [];
  String? tvServer;
  Timer? _saveTimer;
  Timer? _presenceTimer;
  late final String _presenceSessionId;
  bool _presenceStarted = false;
  bool _lastPresencePlaying = false;
  int _lastPresencePosition = 0;
  bool saving = false;
  bool completedMarked = false;
  bool ended = false;
  bool _completionShown = false;
  late int _season = widget.tvSeason ?? 1;
  late List<String> _episodes = widget.episodes;
  late int? _nextSeason = widget.tvNextSeason;
  String? error;
  late String? provider = widget.provider;
  List<SubTrack> currentSubs = [];
  SubTrack? activeSub;
  bool subsOff = false;
  List<VideoSource> candidates = [];
  int candidateIndex = 0;

  String _preferredQuality = 'auto';
  double _speedBoostRate = 2.0;
  double _subtitlePosition = 0.1;
  int _subtitleDelayMs = 0;
  SubtitleStyleConfig _subCfg = const SubtitleStyleConfig();

  static const completionThreshold = 0.8;

  bool _autoFullscreen = false;
  bool _desktopWindow = false;
  bool _isFullscreen = false;
  int _playbackToken = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(WakelockPlus.enable().catchError((_) {}));
    episodeNumber = widget.episodeNumber;
    _presenceSessionId =
        'tv-${DateTime.now().microsecondsSinceEpoch}-${identityHashCode(this)}';
    if (widget.isTv) {
      _presenceTimer = Timer.periodic(
        const Duration(seconds: 15),
        (_) => _sendPresence(),
      );
    }
    _restorePrefs();
    _load();
  }

  Future<void> _restorePrefs() async {
    final boost = await DangoApi.I.getPref('player.speedBoost');
    final subPos = await DangoApi.I.getPref('player.subtitlePosition');
    final subStyle = await DangoApi.I.getPref('player.subtitleStyle');
    final quality = await DangoApi.I.getPref('player.quality');
    final subDelay = widget.isTv
        ? await DangoApi.I.getPref('tvSubtitleDelayMs')
        : null;
    final b = double.tryParse(boost ?? '');
    final sp = double.tryParse(subPos ?? '');
    final sd = int.tryParse(subDelay ?? '');
    if (mounted) {
      setState(() {
        if (b != null && [2.0, 4.0, 8.0].contains(b)) _speedBoostRate = b;
        if (sp != null) _subtitlePosition = sp.clamp(0.0, 1.0);
        if (sd != null) _subtitleDelayMs = sd.clamp(-60000, 60000);
        _subCfg = SubtitleStyleConfig.fromJson(subStyle);
        if (quality != null && quality.isNotEmpty) _preferredQuality = quality;
      });
    }
  }

  Show get show => widget.show;
  num _duration() => (controller?.value.duration.inSeconds ?? 0);

  static String _formatTime(num seconds) {
    if (seconds.isNaN || seconds <= 0) return '00:00';
    final s = seconds.round();
    final h = s ~/ 3600;
    final m = (s % 3600) ~/ 60;
    final sec = s % 60;
    final mm = m.toString().padLeft(2, '0');
    final ss = sec.toString().padLeft(2, '0');
    return h > 0 ? '$h:$mm:$ss' : '$mm:$ss';
  }

  Future<String> _askResume(
    num resume, {
    bool canNext = false,
    String? nextEp,
    bool canComplete = false,
  }) async {
    final choice = await showDialog<String>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('Resume playback?'),
        content: Text('You stopped at ${_formatTime(resume)}.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, 'start'),
            child: const Text('Start over'),
          ),
          if (canComplete)
            TextButton(
              onPressed: () => Navigator.pop(context, 'complete'),
              child: const Text('Move to Completed'),
            ),
          if (canNext && nextEp != null)
            TextButton(
              onPressed: () => Navigator.pop(context, 'next'),
              child: Text('Next EP $nextEp'),
            ),
          FilledButton(
            onPressed: () => Navigator.pop(context, 'resume'),
            child: const Text('Resume'),
          ),
        ],
      ),
    );
    return choice ?? 'resume';
  }

  Future<void> _load() async {
    final token = ++_playbackToken;
    final useInitialResume = episodeNumber == widget.episodeNumber;
    _saveTimer?.cancel();
    _saveTimer = null;
    controller?.pause();
    setState(() {
      sources = [];
      error = null;
      completedMarked = false;
      ended = false;
      _completionShown = false;
      candidates = [];
      candidateIndex = 0;
    });
    try {
      if (widget.isTv) {
        final results = await Future.wait([
          DangoApi.I.tvSources(
            provider: provider ?? 'embedmaster',
            type: widget.show.type ?? 'tv',
            tmdbId: widget.tvTmdbId ?? widget.show.id,
            season: _season,
            episode: int.tryParse(episodeNumber) ?? widget.tvEpisode ?? 1,
            title: widget.show.displayTitle,
            year: widget.show.year?.toString(),
          ),
          DangoApi.I.tvSubtitles(
            type: widget.show.type ?? 'tv',
            tmdbId: widget.tvTmdbId ?? widget.show.id,
            season: _season,
            episode: int.tryParse(episodeNumber) ?? widget.tvEpisode ?? 1,
          ),
        ]);
        final data = results[0] as Map<String, dynamic>;
        final subs = results[1] as List<SubTrack>;
        final referer = (data['referer'] ?? '').toString();
        final currentServer = (data['server'] ?? '').toString();
        final providerMeta = widget.providers
            .where((p) => p.id == (provider ?? ''))
            .firstOrNull;
        final rawServers = ((data['servers'] as List?) ?? const [])
            .map((e) => e.toString())
            .where((e) => e.isNotEmpty)
            .toList();
        final catalogServers = rawServers.isNotEmpty
            ? rawServers
            : (providerMeta?.servers ?? const <String>[]);
        final activeServer = currentServer.isNotEmpty
            ? currentServer
            : (catalogServers.isNotEmpty
                  ? catalogServers.first
                  : (data['provider'] ?? provider ?? 'TV').toString());
        final serverList = [
          ...catalogServers,
          if (!catalogServers.contains(activeServer)) activeServer,
        ];
        final links = <VideoLink>[];
        for (final s in ((data['sources'] as List?) ?? const [])) {
          if (s is! Map) continue;
          final m = Map<dynamic, dynamic>.from(s);
          final type = (m['type'] ?? '').toString();
          if (type == 'iframe') continue;
          final url = (m['url'] ?? '').toString();
          if (url.isEmpty) continue;
          links.add(
            VideoLink((m['quality'] ?? '').toString(), url, type == 'hls', {
              if (referer.isNotEmpty) 'Referer': referer,
            }),
          );
        }
        final sortedLinks = [...links]
          ..sort(
            (a, b) =>
                (_qualityHeight(b.resolutionStr))
                    .compareTo(_qualityHeight(a.resolutionStr)),
          );
        final list = serverList
            .map(
              (srv) => VideoSource(
                srv,
                false,
                srv == activeServer ? sortedLinks : const <VideoLink>[],
                srv == activeServer ? subs : const <SubTrack>[],
              ),
            )
            .toList();
        skips = const [];
        final active = list.where((s) => s.links.isNotEmpty).toList();
        setState(() {
          tvServers = serverList;
          tvServer = activeServer;
          sources = list;
          candidates = active;
          selectedSource = active.isNotEmpty ? active.first : null;
          currentSubs = subs;
        });
        if (active.isEmpty) {
          if (!mounted) return;
          setState(() => error = 'No sources found for episode $episodeNumber');
          return;
        }
        var start = useInitialResume && widget.initialResumeTime > 5
            ? widget.initialResumeTime
            : 0;
        if (start <= 5) {
          try {
            final resumeInfo = await DangoApi.I.tvProgressLatest(
              (widget.show.type ?? 'tv').toString(),
              (widget.tvTmdbId ?? widget.show.id).toString(),
              season: _season,
              episode: int.tryParse(episodeNumber) ?? widget.tvEpisode ?? 1,
            );
            start = resumeInfo.time;
          } catch (_) {}
        }
        if (start > 5 && mounted) {
          final nextEp = _nextEpisode;
          final canComplete =
              (widget.show.type ?? 'tv') == 'movie' ||
              (nextEp == null && _nextSeason == null && _showFinished);
          final choice = await _askResume(
            start,
            canNext: nextEp != null,
            nextEp: nextEp,
            canComplete: canComplete,
          );
          if (!mounted) return;
          if (choice == 'complete') {
            await _moveTvToCompletedAndHome();
            return;
          }
          if (choice == 'next' && nextEp != null) {
            setState(() => episodeNumber = nextEp);
            _load();
            return;
          }
          start = choice == 'resume' ? start : 0;
        }
        if (!_isCurrent(token)) return;
        await _playCandidate(0, resume: start, token: token);
        _startSaveTimer();
        return;
      }
      final results = await Future.wait([
        widget.isMature
            ? DangoApi.I.matureStream(
                widget.matureProvider ?? provider ?? '',
                widget.matureNativeId ?? show.id,
                episode: episodeNumber,
              )
            : DangoApi.I.video(
                show.id,
                episodeNumber,
                mode: widget.mode,
                provider: provider,
              ),
        widget.isMature
            ? Future.value((time: (0 as num), duration: (0 as num)))
            : DangoApi.I.resumeData(show.id, episodeNumber),
        widget.isMature
            ? Future.value(const <SkipInterval>[])
            : DangoApi.I.skipTimes(show.id, episodeNumber),
      ]);
      final list = results[0] as List<VideoSource>;
      final resumeInfo = results[1] as ({num time, num duration});
      skips = results[2] as List<SkipInterval>;
      if (list.isEmpty) {
        if (!mounted) return;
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
        if (!mounted) return;
        setState(
          () => error = 'No direct sources found for episode $episodeNumber',
        );
        return;
      }
      final initial = useInitialResume && widget.initialResumeTime > 5
          ? widget.initialResumeTime
          : resumeInfo.time;
      var start = initial;
      final idx = _episodes.indexOf(episodeNumber);
      final nextEp = idx >= 0 && idx < _episodes.length - 1
          ? _episodes[idx + 1]
          : null;
      final mostlyDone =
          resumeInfo.duration > 0 && initial >= resumeInfo.duration * 0.8;
      if (initial > 5) {
        final canComplete = nextEp == null && _showFinished;
        final choice = await _askResume(
          initial,
          canNext: mostlyDone,
          nextEp: nextEp,
          canComplete: canComplete,
        );
        if (!mounted) return;
        if (choice == 'complete') {
          await _moveAnimeToCompletedAndHome();
          return;
        }
        if (choice == 'next' && nextEp != null) {
          setState(() => episodeNumber = nextEp);
          _load();
          return;
        }
        start = choice == 'resume' ? initial : 0;
      }
      if (!_isCurrent(token)) return;
      await _playCandidate(0, resume: start, token: token);
      _startSaveTimer();
    } on ApiException catch (e) {
      if (e.isProviderAuth && mounted) {
        final ok = await _promptProviderAuth(e.provider ?? provider);
        if (ok && mounted) {
          _load();
          return;
        }
      }
      if (!mounted) return;
      setState(
        () => error = e.isProviderAuth
            ? 'Provider auth required for ${e.provider ?? provider ?? 'this source'}.\nUse Set Provider Auth, paste cookie/UA, then retry.'
            : _friendlyError(e.message),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => error = 'Failed to load stream: $e');
    }
  }

  String _mediaUrl(VideoLink link) => widget.isTv
      ? DangoApi.I.tvStreamUrl(link, provider ?? '')
      : DangoApi.I.streamUrl(link);

  List<String> get _qualityOptions {
    final vals = <String>{};
    for (final s in sources) {
      for (final l in s.links) {
        final q = l.resolutionStr.trim();
        if (q.isEmpty) continue;
        vals.add(q.toLowerCase() == 'auto' ? 'auto' : q);
      }
    }
    final list = vals.toList()
      ..sort((a, b) => _qualityHeight(b).compareTo(_qualityHeight(a)));
    return ['auto', ...list.where((q) => q != 'auto')];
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
      ..sort(
        (a, b) =>
            (_qualityHeight(b.resolutionStr))
                .compareTo(_qualityHeight(a.resolutionStr)),
      );
    return VideoSource(s.sourceName, s.isIframe, links, s.subtitles);
  }

  bool _isCurrent(int token) => mounted && token == _playbackToken;

  Future<void> _disposeController(VideoPlayerController? old) async {
    if (old == null) return;
    old.removeListener(_onController);
    try {
      await old.pause();
    } catch (_) {}
    try {
      await old.setVolume(0);
    } catch (_) {}
    await old.dispose();
  }

  Future<bool> _startPlayback(
    VideoPlayerController c,
    int token, {
    Duration seek = Duration.zero,
    required VideoSource source,
  }) async {
    try {
      await c.initialize();
      if (!_isCurrent(token)) return false;
      if (seek > Duration.zero) await c.seekTo(seek);
      if (!_isCurrent(token)) return false;
      await c.play();
      if (!_isCurrent(token)) {
        await c.pause();
        return false;
      }
      await c.setPlaybackSpeed(1.0);
      if (!_isCurrent(token)) {
        await c.pause();
        return false;
      }
      await _applySubtitles(source);
      if (!_isCurrent(token)) {
        await c.pause();
        return false;
      }
      if (mounted) setState(() {});
      return true;
    } catch (e) {
      if (_isCurrent(token)) _onPlaybackError(e.toString(), token);
      return false;
    }
  }

  Future<void> _playCandidate(int index, {num resume = 0, int? token}) async {
    final gen = token ?? ++_playbackToken;
    if (!_isCurrent(gen)) return;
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
    final old = controller;
    controller = null;
    if (mounted) setState(() {});
    await _disposeController(old);
    if (!_isCurrent(gen)) return;
    final c = VideoPlayerController.networkUrl(
      Uri.parse(_mediaUrl(link)),
      httpHeaders: DangoApi.I.authHeaders,
    );
    controller = c;
    c.addListener(_onController);
    await _startPlayback(
      c,
      gen,
      seek: resume > 5 ? Duration(seconds: resume.round()) : Duration.zero,
      source: source,
    );
  }

  void _onController() {
    final c = controller;
    if (c == null || !mounted) return;
    final v = c.value;
    if (v.hasError) {
      _onPlaybackError(v.errorDescription ?? 'Playback error');
      return;
    }
    if (widget.isTv && v.isInitialized) {
      final pos = v.position.inSeconds;
      if (!_presenceStarted || v.isPlaying != _lastPresencePlaying) {
        _presenceStarted = true;
        _lastPresencePlaying = v.isPlaying;
        _sendPresence(force: true);
      } else if ((pos - _lastPresencePosition).abs() > 4) {
        _sendPresence(force: true);
      }
      _lastPresencePosition = pos;
    }
    if (v.isInitialized &&
        v.duration > Duration.zero &&
        v.position >= v.duration - const Duration(milliseconds: 250) &&
        !ended) {
      ended = true;
      _save(v.position.inSeconds.toDouble());
      _maybeShowCompletion();
    }
  }

  Future<void> _sendPresence({bool force = false}) async {
    if (!widget.isTv) return;
    final c = controller;
    if (c == null || !c.value.isInitialized) return;
    final v = c.value;
    if (!force && !v.isPlaying) return;
    final isMovie = (widget.show.type ?? 'tv') == 'movie';
    final season = _season;
    final episode = int.tryParse(episodeNumber) ?? widget.tvEpisode ?? 1;
    final episodeLabel = isMovie
        ? ''
        : 'S${season.toString().padLeft(2, '0')}E${episode.toString().padLeft(2, '0')}';
    try {
      await DangoApi.I.discordTvPresence(
        title: show.displayTitle,
        episodeLabel: episodeLabel,
        isPlaying: v.isPlaying && !ended,
        thumbnail: show.thumbnail ?? '',
        currentTime: v.position.inSeconds,
        duration: v.duration.inSeconds,
        isAdult: show.isAdult,
        sessionId: _presenceSessionId,
      );
      await DangoApi.I.discordHeartbeat(_presenceSessionId);
    } catch (_) {}
  }

  Future<void> _applySubtitles(VideoSource source) async {
    final subs = source.subtitles;
    final nextSub = subsOff
        ? null
        : (activeSub != null && subs.any((s) => s.url == activeSub!.url)
              ? subs.firstWhere((s) => s.url == activeSub!.url)
              : (subs.isEmpty ? null : _defaultSub(source)));
    if (mounted) {
      setState(() {
        currentSubs = subs;
        activeSub = nextSub;
      });
    }
    if (subsOff || nextSub == null) {
      await _clearSub();
      return;
    }
    await _setSub(nextSub);
  }

  SubTrack _defaultSub(VideoSource source) {
    for (final s in source.subtitles) {
      final lang = s.language.toLowerCase();
      if (lang.contains('english') || lang == 'en') return s;
    }
    return source.subtitles.first;
  }

  String? get _referer => selectedLink?.headers['Referer']?.toString();

  Future<void> _clearSub() async {
    try {
      controller?.setExternalSubtitle('');
    } catch (_) {}
    try {
      controller?.setProperty('subtitle', '1');
    } catch (_) {}
  }

  Future<void> _setSub(SubTrack? sub) async {
    activeSub = sub;
    if (sub == null) {
      await _clearSub();
      return;
    }
    final url = DangoApi.I.subtitleUrl(sub.url, referer: _referer);
    try {
      controller?.setProperty(
        'subtitle',
        '0',
      ); // disable native render; overlay handles display
      controller?.setExternalSubtitle(url);
      try {
        controller?.setSubtitleTracks([0]);
      } catch (_) {}
      if (mounted) setState(() {});
      return;
    } catch (e) {
      debugPrint('[DangoSub] external failed: $e');
    }
    if (await _setSubFromFile(sub)) {
      if (mounted) setState(() {});
      return;
    }
    debugPrint('[DangoSub] failed to set subtitle');
  }

  Future<bool> _setSubFromFile(SubTrack sub) async {
    try {
      final res = await http.get(
        Uri.parse(DangoApi.I.subtitleUrl(sub.url, referer: _referer)),
        headers: DangoApi.I.authHeaders,
      );
      if (res.statusCode != 200 || res.bodyBytes.isEmpty) return false;
      final dir = await getTemporaryDirectory();
      final file = File(
        '${dir.path}/sub_${show.id}_${episodeNumber}_${sub.label.hashCode}.vtt',
      );
      await file.writeAsBytes(res.bodyBytes, flush: true);
      controller?.setProperty('subtitle', '0');
      controller?.setExternalSubtitle(file.path);
      try {
        controller?.setSubtitleTracks([0]);
      } catch (_) {}
      debugPrint('[DangoSub] set from file ${file.path}');
      return true;
    } catch (e) {
      debugPrint('[DangoSub] file failed: $e');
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

  bool _looksLikeAuthError(String message) {
    final m = message.toLowerCase();
    return m.contains('303') ||
        m.contains('401') ||
        m.contains('403') ||
        m.contains('forbidden') ||
        m.contains('unauthorized') ||
        m.contains('cookie') ||
        m.contains('cloudflare');
  }

  String _friendlyError(String raw) {
    if (_looksLikeAuthError(raw)) {
      final p = _currentProviderInfo;
      final site = p?.auth.siteUrl.isNotEmpty == true
          ? '\nSite: ${p!.auth.siteUrl}'
          : '';
      return 'Source blocked (${raw.length > 80 ? raw.substring(0, 80) : raw}).\nThis provider may require cookie/auth or a site visit.$site\nUse Set Provider Auth to save credentials, then retry.';
    }
    return raw;
  }

  bool _onPlaybackError(String message, [int? token]) {
    if (token != null && !_isCurrent(token)) return false;
    if (_looksLikeAuthError(message) &&
        _currentProviderInfo?.needsAuth == true) {
      setState(() => error = _friendlyError(message));
      return true;
    }
    if (candidateIndex + 1 < candidates.length) {
      _playCandidate(candidateIndex + 1, token: ++_playbackToken);
      return true;
    }
    setState(() => error = _friendlyError(message));
    return false;
  }

  void _startSaveTimer() {
    _saveTimer?.cancel();
    _saveTimer = Timer.periodic(const Duration(seconds: 5), (_) {
      final c = controller;
      if (c == null) return;
      final pos = c.value.position.inSeconds;
      if (pos > 0 && c.value.isPlaying) _save(pos);
    });
  }

  ({num position, num duration, bool isPlaying})? _queuedSave;

  Future<void> _save(num position) async {
    if (widget.isMature) return;
    final duration = _duration();
    if (duration <= 0 || position <= 0) return;
    _queuedSave = (
      position: position,
      duration: duration,
      isPlaying: controller?.value.isPlaying == true && !ended,
    );
    if (saving) return;
    saving = true;
    try {
      while (_queuedSave != null) {
        final next = _queuedSave!;
        _queuedSave = null;
        try {
          await _persist(next.position, next.duration, next.isPlaying);
          _markCompletion(next.position, next.duration);
        } catch (_) {}
      }
    } finally {
      saving = false;
    }
  }

  Future<void> _persist(num position, num duration, bool isPlaying) async {
    if (widget.isTv) {
      await DangoApi.I.tvSaveProgress(
        type: (widget.show.type ?? 'tv').toString(),
        tmdbId: (widget.tvTmdbId ?? widget.show.id).toString(),
        season: _season,
        episode: int.tryParse(episodeNumber) ?? widget.tvEpisode ?? 1,
        currentTime: position,
        duration: duration,
        title: show.displayTitle,
        poster: show.thumbnail,
        backdrop: show.bannerImage,
        year: show.year?.toString(),
      );
    } else {
      await DangoApi.I.saveProgress(
        show,
        episodeNumber,
        position,
        duration,
        isPlaying: isPlaying,
      );
    }
  }

  void _markCompletion(num position, num duration) {
    if (position / duration >= completionThreshold && !completedMarked) {
      completedMarked = true;
      if (mounted) setState(() {});
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) return;
    final c = controller;
    final pos = c?.value.position.inSeconds ?? 0;
    if (pos > 0) _save(pos);
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden) {
      c?.pause();
    }
  }

  bool get _showFinished => isShowFinishedStatus(widget.show.status);

  String? get _nextEpisode {
    final idx = _episodes.indexOf(episodeNumber);
    return idx >= 0 && idx < _episodes.length - 1 ? _episodes[idx + 1] : null;
  }

  void _maybeShowCompletion() {
    if (_completionShown || !mounted) return;
    if (!widget.isTv) {
      if (!_showFinished || _nextEpisode != null) return;
      _completionShown = true;
      _showAnimeCompletion();
      return;
    }
    final isMovie = (widget.show.type ?? 'tv') == 'movie';
    final hasNextSeason = _nextSeason != null;
    if (!isMovie && !hasNextSeason && !_showFinished) return;
    _completionShown = true;
    _showTvCompletion(isMovie: isMovie, hasNextSeason: hasNextSeason);
  }

  Future<void> _showAnimeCompletion() async {
    final move = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Show Completed!'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              show.displayTitle,
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 8),
            const Text('Congratulations! You finished all available episodes.'),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Close'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Move to Completed'),
          ),
        ],
      ),
    );
    if (move == true) await _moveAnimeToCompletedAndHome();
  }

  Future<void> _showTvCompletion({
    required bool isMovie,
    required bool hasNextSeason,
  }) async {
    final title = isMovie
        ? 'Movie Completed!'
        : hasNextSeason
        ? 'Season Complete!'
        : 'Show Completed!';
    final heading = isMovie ? show.displayTitle : 'S$_season E$episodeNumber';
    final message = isMovie
        ? 'You finished this movie!'
        : hasNextSeason
        ? 'You finished Season $_season.'
        : 'Congratulations! You finished all available episodes.';
    final action = await showDialog<String>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(heading, style: const TextStyle(fontWeight: FontWeight.w600)),
            const SizedBox(height: 8),
            Text(message, textAlign: TextAlign.center),
          ],
        ),
        actions: hasNextSeason
            ? [
                TextButton(
                  onPressed: () => Navigator.pop(ctx, 'close'),
                  child: const Text('Close'),
                ),
                FilledButton(
                  onPressed: () => Navigator.pop(ctx, 'next'),
                  child: Text('Start Season $_nextSeason'),
                ),
              ]
            : [
                TextButton(
                  onPressed: () => Navigator.pop(ctx, 'details'),
                  child: const Text('Back to Details'),
                ),
                FilledButton(
                  onPressed: () => Navigator.pop(ctx, 'complete'),
                  child: const Text('Move to Completed'),
                ),
              ],
      ),
    );
    if (!mounted) return;
    if (action == 'next') {
      await _startNextSeason();
    } else if (action == 'details') {
      _exitPlayer();
    } else if (action == 'complete') {
      await _moveTvToCompletedAndHome();
    }
  }

  Future<void> _startNextSeason() async {
    final next = _nextSeason;
    if (next == null) return;
    final total = widget.tvTotalSeasons;
    setState(() {
      _season = next;
      episodeNumber = '1';
      _nextSeason = total != null && next < total ? next + 1 : null;
    });
    try {
      final data = await DangoApi.I.tvEpisodes(widget.show.id, next);
      final eps = ((data['episodes'] as List?) ?? const [])
          .whereType<Map>()
          .map((e) => '${e['episode_number'] ?? ''}')
          .where((e) => e.isNotEmpty && e != '0')
          .toList();
      if (eps.isNotEmpty) _episodes = eps;
    } catch (_) {}
    _load();
  }

  void _goHome() {
    if (_isFullscreen) _exitNativeFullscreen();
    Navigator.of(context).popUntil((r) => r.isFirst);
  }

  Future<void> _moveAnimeToCompletedAndHome() async {
    try {
      final check = await DangoApi.I.watchlistCheck(show.id);
      if (check['inWatchlist'] == true) {
        await DangoApi.I.watchlistSetStatus(show.id, 'Completed');
      } else {
        await DangoApi.I.watchlistAdd(show);
        await DangoApi.I.watchlistSetStatus(show.id, 'Completed');
      }
    } catch (_) {}
    if (mounted) _goHome();
  }

  Future<void> _moveTvToCompletedAndHome() async {
    final type = widget.show.type ?? 'tv';
    final tmdbId = widget.tvTmdbId ?? widget.show.id;
    final mediaId = DangoApi.I.tvMediaId(type, tmdbId);
    try {
      final check = await DangoApi.I.tvWatchlistCheck(type, tmdbId);
      if (check['inLibrary'] != true) {
        await DangoApi.I.tvWatchlistAdd(
          type: type,
          tmdbId: tmdbId,
          title: show.displayTitle,
          poster: show.thumbnail,
          backdrop: show.bannerImage,
          year: show.year?.toString(),
          overview: show.description,
        );
      }
      await DangoApi.I.tvWatchlistSetStatus(mediaId, 'Completed');
    } catch (_) {}
    if (mounted) _goHome();
  }

  Future<void> _switchTvServer(VideoSource s) async {
    if (s.sourceName == tvServer) return;
    await _loadTvServer(s.sourceName);
  }

  Future<void> _loadTvServer(String server) async {
    final token = ++_playbackToken;
    final pos = controller?.value.position ?? Duration.zero;
    setState(() => error = null);
    try {
      final data = await DangoApi.I.tvSources(
        provider: provider ?? 'embedmaster',
        type: widget.show.type ?? 'tv',
        tmdbId: widget.tvTmdbId ?? widget.show.id,
        season: _season,
        episode: int.tryParse(episodeNumber) ?? widget.tvEpisode ?? 1,
        title: widget.show.displayTitle,
        year: widget.show.year?.toString(),
        server: server,
      );
      final referer = (data['referer'] ?? '').toString();
      final currentServer = (data['server'] ?? server).toString();
      final providerMeta = widget.providers
          .where((p) => p.id == (provider ?? ''))
          .firstOrNull;
      final rawServers = ((data['servers'] as List?) ?? const [])
          .map((e) => e.toString())
          .where((e) => e.isNotEmpty)
          .toList();
      final catalogServers = rawServers.isNotEmpty
          ? rawServers
          : (providerMeta?.servers ?? const <String>[]);
      final serverList = [
        ...catalogServers,
        if (!catalogServers.contains(currentServer)) currentServer,
      ];
      final links = <VideoLink>[];
      for (final src in ((data['sources'] as List?) ?? const [])) {
        if (src is! Map) continue;
        final m = Map<dynamic, dynamic>.from(src);
        final type = (m['type'] ?? '').toString();
        if (type == 'iframe') continue;
        final url = (m['url'] ?? '').toString();
        if (url.isEmpty) continue;
        links.add(
          VideoLink((m['quality'] ?? '').toString(), url, type == 'hls', {
            if (referer.isNotEmpty) 'Referer': referer,
          }),
        );
      }
      final sortedLinks = [...links]
        ..sort(
          (a, b) =>
              (_qualityHeight(b.resolutionStr))
                  .compareTo(_qualityHeight(a.resolutionStr)),
        );
      final list = serverList
          .map(
            (srv) => VideoSource(
              srv,
              false,
              srv == currentServer ? sortedLinks : const <VideoLink>[],
              srv == currentServer ? currentSubs : const <SubTrack>[],
            ),
          )
          .toList();
      final active = list.where((s) => s.links.isNotEmpty).toList();
      if (!mounted) return;
      setState(() {
        tvServers = serverList;
        tvServer = currentServer;
        sources = list;
        candidates = active;
        selectedSource = active.isNotEmpty ? active.first : null;
      });
      if (active.isEmpty) {
        setState(() => error = 'No sources found for episode $episodeNumber');
        return;
      }
      if (!_isCurrent(token)) return;
      await _playCandidate(0, resume: pos.inSeconds.toDouble(), token: token);
    } catch (e) {
      if (!mounted) return;
      final message = _friendlyError('$e');
      if (controller != null) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Server switch failed: $message')),
        );
      } else {
        setState(() => error = message);
      }
    }
  }

  Future<void> _switchSource(VideoSource s) async {
    if (s.links.isEmpty) return;
    final sorted = _sortedSource(s);
    final link = _pickLink(sorted);
    final pos = controller?.value.position ?? Duration.zero;
    setState(() {
      selectedSource = sorted;
      selectedLink = link;
    });
    await _openLink(link, sorted, pos);
  }

  Future<void> _switchQuality(String q) async {
    setState(() => _preferredQuality = q);
    DangoApi.I.setPref('player.quality', q);
    final s = selectedSource;
    if (s == null) return;
    final link = _pickLink(_sortedSource(s));
    final pos = controller?.value.position ?? Duration.zero;
    setState(() => selectedLink = link);
    await _openLink(link, s, pos);
  }

  Future<void> _openLink(
    VideoLink link,
    VideoSource source,
    Duration pos,
  ) async {
    final token = ++_playbackToken;
    final old = controller;
    controller = null;
    if (mounted) setState(() {});
    await _disposeController(old);
    if (!_isCurrent(token)) return;
    final c = VideoPlayerController.networkUrl(
      Uri.parse(_mediaUrl(link)),
      httpHeaders: DangoApi.I.authHeaders,
    );
    controller = c;
    c.addListener(_onController);
    await _startPlayback(c, token, seek: pos, source: source);
  }

  @override
  void dispose() {
    unawaited(WakelockPlus.disable().catchError((_) {}));
    WidgetsBinding.instance.removeObserver(this);
    _playbackToken++;
    if (_isFullscreen) _exitNativeFullscreen();
    if (!ended) {
      final pos = controller?.value.position.inSeconds ?? 0;
      if (pos > 0) _save(pos);
    }
    _saveTimer?.cancel();
    _presenceTimer?.cancel();
    if (widget.isTv) {
      DangoApi.I
          .discordHeartbeat(_presenceSessionId, bye: true)
          .catchError((_) {});
      unawaited(
        DangoApi.I
            .discordClearPresence(_presenceSessionId)
            .catchError((_) {})
            .whenComplete(PagePresence.I.refresh),
      );
    }
    controller?.removeListener(_onController);
    controller?.dispose();
    super.dispose();
  }

  @override
  void didChangeMetrics() {
    if (!Platform.isAndroid && !Platform.isIOS) return;
    final v = View.maybeOf(context);
    if (v == null) return;
    final size = v.physicalSize / v.devicePixelRatio;
    final landscape = size.width > size.height;
    _desktopWindow =
        landscape &&
        (size.width >= Breakpoints.desktop || v.devicePixelRatio < 1.5);
    if (_desktopWindow || landscape == _autoFullscreen) return;
    _autoFullscreen = landscape;
    _setFullscreen(landscape);
  }

  Future<void> _enterNativeFullscreen() async {
    try {
      if (Platform.isAndroid || Platform.isIOS) {
        await SystemChrome.setEnabledSystemUIMode(
          SystemUiMode.immersiveSticky,
          overlays: [],
        );
        if (!_desktopWindow) {
          await SystemChrome.setPreferredOrientations([
            DeviceOrientation.landscapeLeft,
            DeviceOrientation.landscapeRight,
          ]);
        }
      } else if (Platform.isWindows || Platform.isLinux || Platform.isMacOS) {
        // ignore: deprecated_member_use
        await windowManager.ensureInitialized();
        // ignore: deprecated_member_use
        await windowManager.setFullScreen(true);
      }
    } catch (_) {}
  }

  Future<void> _exitNativeFullscreen() async {
    try {
      if (Platform.isAndroid || Platform.isIOS) {
        await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
        if (!_desktopWindow) {
          await SystemChrome.setPreferredOrientations([]);
        }
      } else if (Platform.isWindows || Platform.isLinux || Platform.isMacOS) {
        // ignore: deprecated_member_use
        await windowManager.setFullScreen(false);
      }
    } catch (_) {}
  }

  Future<void> _setFullscreen(bool value) async {
    if (_isFullscreen == value) return;
    if (!value) {
      if (mounted) setState(() => _isFullscreen = false);
      await _exitNativeFullscreen();
      return;
    }
    await _enterNativeFullscreen();
    if (!mounted) return;
    setState(() => _isFullscreen = true);
  }

  void _toggleFullscreen() => _setFullscreen(!_isFullscreen);

  void _exitPlayer() {
    if (_isFullscreen) _exitNativeFullscreen();
    final nav = Navigator.of(context);
    if (nav.canPop()) {
      nav.pop();
      return;
    }
    nav.pushReplacement(
      MaterialPageRoute(
        builder: (_) => widget.isTv
            ? TvDetailScreen(show: show)
            : AnimeDetailScreen(show: show),
      ),
    );
  }

  DangoPlayerControls _controls(
    bool isFullscreen,
    VoidCallback onToggleFullscreen,
  ) {
    final idx = _episodes.indexOf(episodeNumber);
    final hasNext = idx >= 0 && idx < _episodes.length - 1;
    return DangoPlayerControls(
      controller: controller,
      title: show.displayTitle,
      episode: widget.isTv
          ? ((widget.show.type ?? 'tv') == 'movie'
                ? ''
                : 'S${_season}E${int.tryParse(episodeNumber) ?? widget.tvEpisode ?? 1}')
          : episodeNumber,
      mode: widget.isTv
          ? ((widget.show.type ?? 'tv') == 'movie' ? 'Movie' : 'TV')
          : widget.mode,
      server: selectedSource?.sourceName,
      skips: skips,
      showNext: hasNext,
      onNext: () {
        if (hasNext) {
          final n = _episodes[idx + 1];
          setState(() => episodeNumber = n);
          _load();
        }
      },
      onBack: _exitPlayer,
      subs: currentSubs,
      activeSub: activeSub,
      subsOff: subsOff,
      onSub: _pickSub,
      sources: sources,
      selectedSource: selectedSource,
      onSource: widget.isTv ? _switchTvServer : _switchSource,
      qualities: _qualityOptions,
      quality: _preferredQuality,
      onQuality: _switchQuality,
      needsAuth: _currentProviderInfo?.needsAuth == true,
      onAuth: () async {
        final ok = await _promptProviderAuth(provider);
        if (ok && mounted) _load();
      },
      isFullscreen: isFullscreen,
      onToggleFullscreen: onToggleFullscreen,
      speedBoostRate: _speedBoostRate,
      onSpeedBoostRate: (r) => setState(() => _speedBoostRate = r),
      subtitleConfig: _subCfg,
      onSubtitleConfig: (c) {
        setState(() => _subCfg = c);
        DangoApi.I.setPref('player.subtitleStyle', c.toJson());
      },
      subtitlePosition: _subtitlePosition,
      onSubtitlePosition: (p) {
        setState(() => _subtitlePosition = p);
        DangoApi.I.setPref('player.subtitlePosition', p.toString());
      },
      subtitleDelayMs: _subtitleDelayMs,
      onSubtitleDelayMs: (ms) {
        final next = ms.clamp(-60000, 60000);
        setState(() => _subtitleDelayMs = next);
        DangoApi.I.setPref('tvSubtitleDelayMs', next.toString());
      },
      subtitleReferer: _referer,
    );
  }

  @override
  Widget build(BuildContext context) {
    if (error != null) {
      return Scaffold(
        appBar: AppBar(title: Text('${show.displayTitle} • EP $episodeNumber')),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  error!,
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: Colors.redAccent),
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  alignment: WrapAlignment.center,
                  children: [
                    FilledButton.tonal(
                      onPressed: _load,
                      child: const Text('Retry'),
                    ),
                    if (_currentProviderInfo?.needsAuth == true)
                      FilledButton(
                        onPressed: () async {
                          final ok = await _promptProviderAuth(provider);
                          if (ok && mounted) _load();
                        },
                        child: const Text('Set Provider Auth'),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ),
      );
    }
    return Scaffold(
      backgroundColor: Colors.black,
      body: LayoutBuilder(
        builder: (ctx, cons) {
          final portraitMobile =
              (Platform.isAndroid || Platform.isIOS) &&
              cons.maxHeight > cons.maxWidth;
          if (_isFullscreen || portraitMobile) {
            return SizedBox.expand(
              child: _controls(_isFullscreen, _toggleFullscreen),
            );
          }
          return Center(
            child: AspectRatio(
              aspectRatio: 16 / 9,
              child: _controls(false, _toggleFullscreen),
            ),
          );
        },
      ),
    );
  }
}
