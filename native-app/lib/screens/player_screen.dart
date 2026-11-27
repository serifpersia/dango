import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

import '../core/api.dart';
import '../core/models.dart';
import '../widgets/player/dango_player_controls.dart';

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
  final String? tvTmdbId;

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
    this.tvTmdbId,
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
  List<String> tvServers = [];
  String? tvServer;
  StreamSubscription<Duration>? _positionSub;
  Timer? _saveTimer;
  bool saving = false;
  bool completedMarked = false;
  bool ended = false;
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
  SubtitleViewConfiguration _subCfg = const SubtitleViewConfiguration(
    style: TextStyle(
      height: 1.4,
      fontSize: 46,
      letterSpacing: 0,
      wordSpacing: 0,
      color: Color(0xffffffff),
      fontWeight: FontWeight.normal,
      backgroundColor: Color(0xaa000000),
    ),
    textAlign: TextAlign.center,
    padding: EdgeInsets.fromLTRB(16, 0, 16, 24),
  );

  static const completionThreshold = 0.8;
  static const _defaultSubStyle = TextStyle(
    height: 1.4,
    fontSize: 46,
    letterSpacing: 0,
    wordSpacing: 0,
    color: Color(0xffffffff),
    fontWeight: FontWeight.normal,
    backgroundColor: Color(0xaa000000),
  );

  static String _subStyleToJson(TextStyle s) => jsonEncode({
    'fontSize': s.fontSize,
    'fontWeight': s.fontWeight == FontWeight.bold ? 'bold' : 'normal',
    'bgAlpha': (s.backgroundColor?.a ?? 0.7),
  });
  static TextStyle _subStyleFromJson(String? raw) {
    if (raw == null || raw.isEmpty) return _defaultSubStyle;
    try {
      final m = jsonDecode(raw) as Map<String, dynamic>;
      return _defaultSubStyle.copyWith(
        fontSize: (m['fontSize'] as num?)?.toDouble(),
        fontWeight: m['fontWeight'] == 'bold'
            ? FontWeight.bold
            : FontWeight.normal,
        backgroundColor: Colors.black.withValues(
          alpha: ((m['bgAlpha'] as num?)?.toDouble() ?? 0.7).clamp(0.0, 1.0),
        ),
      );
    } catch (_) {
      return _defaultSubStyle;
    }
  }

  @override
  void initState() {
    super.initState();
    episodeNumber = widget.episodeNumber;
    player = Player();
    controller = VideoController(player);
    _configurePlayer();
    _listen();
    _restorePrefs();
    _load();
  }

  Future<void> _configurePlayer() async {
    final p = player.platform;
    for (final e in const [
      ['force-seekable', 'yes'],
      ['hr-seek', 'yes'],
      ['hr-seek-framedrop', 'no'],
      ['cache', 'yes'],
      ['cache-secs', '300'],
      ['demuxer-max-bytes', '150MiB'],
      ['demuxer-max-back-bytes', '50MiB'],
      ['demuxer-seekable-cache', 'yes'],
      ['demuxer-lavf-o', 'allowed_extensions=ALL'],
      ['stream-lavf-o', 'reconnect=1,reconnect_streamed=1,reconnect_delay_max=5'],
      ['hls-bitrate', 'max'],
      ['msg-level', 'all=error'],
    ]) {
      try {
        await (p as dynamic).setProperty(e[0], e[1]);
      } catch (_) {}
    }
  }

  Future<void> _restorePrefs() async {
    final vol = await DangoApi.I.getPref('player.volume');
    final boost = await DangoApi.I.getPref('player.speedBoost');
    final subPos = await DangoApi.I.getPref('player.subtitlePosition');
    final subStyle = await DangoApi.I.getPref('player.subtitleStyle');
    final v = double.tryParse(vol ?? '');
    final b = double.tryParse(boost ?? '');
    final sp = double.tryParse(subPos ?? '');
    if (v != null) {
      await player.setVolume(v.clamp(0, 100));
    }
    if (b != null && [2.0, 4.0, 8.0].contains(b) && mounted) {
      setState(() => _speedBoostRate = b);
    }
    if (mounted) {
      setState(() {
        if (sp != null) _subtitlePosition = sp.clamp(0.0, 1.0);
        _subCfg = SubtitleViewConfiguration(
          style: _subStyleFromJson(subStyle),
          textAlign: TextAlign.center,
          padding: _subCfg.padding,
        );
      });
    }
  }

  void _listen() {
    _positionSub = player.stream.position.listen(_onPosition);
    player.stream.error.listen((e) {
      if (ended) return;
      final msg = e.toString();
      debugPrint('[DangoPlayer] error: $msg');
      if (msg.contains('external file') || msg.contains('subtitle-proxy')) {
        return;
      }
      _onPlaybackError(msg);
    });
    player.stream.log.listen((log) {
      if (log.level == 'error' || log.level == 'fatal') {
        debugPrint('[mpv/${log.prefix}] ${log.level}: ${log.text}');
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
    return h > 0 ? '$h:$mm:$ss' : '$mm:$ss';
  }

  Future<String> _askResume(
    num resume, {
    bool canNext = false,
    String? nextEp,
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
    return choice ?? 'start';
  }

  Future<void> _load() async {
    setState(() {
      sources = [];
      error = null;
      completedMarked = false;
      ended = false;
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
            season: widget.tvSeason ?? 1,
            episode: widget.tvEpisode ?? int.tryParse(episodeNumber) ?? 1,
            title: widget.show.displayTitle,
            year: widget.show.year?.toString(),
          ),
          DangoApi.I.tvSubtitles(
            type: widget.show.type ?? 'tv',
            tmdbId: widget.tvTmdbId ?? widget.show.id,
            season: widget.tvSeason ?? 1,
            episode: widget.tvEpisode ?? int.tryParse(episodeNumber) ?? 1,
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
            (a, b) => (num.tryParse(b.resolutionStr) ?? 0).compareTo(
              num.tryParse(a.resolutionStr) ?? 0,
            ),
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
          setState(() => error = 'No sources found for episode $episodeNumber');
          return;
        }
        final tmdbType = (widget.show.type ?? 'tv').toString();
        final tmdbId = (widget.tvTmdbId ?? widget.show.id).toString();
        final epNum = widget.tvEpisode ?? int.tryParse(episodeNumber) ?? 1;
        final seasonNum = widget.tvSeason ?? 1;
        var start = widget.initialResumeTime > 5 ? widget.initialResumeTime : 0;
        if (start <= 5) {
          try {
            final resumeInfo = await DangoApi.I.tvProgressLatest(
              tmdbType,
              tmdbId,
              season: seasonNum,
              episode: epNum,
            );
            start = resumeInfo.time;
          } catch (_) {}
        }
        if (start > 5 && mounted) {
          final choice = await _askResume(start);
          if (!mounted) return;
          start = choice == 'resume' ? start : 0;
        }
        await _playCandidate(0, resume: start);
        _startSaveTimer();
        return;
      }
      final results = await Future.wait([
        DangoApi.I.video(
          show.id,
          episodeNumber,
          mode: widget.mode,
          provider: provider,
        ),
        DangoApi.I.resumeData(show.id, episodeNumber),
        DangoApi.I.skipTimes(show.id, episodeNumber),
      ]);
      final list = results[0] as List<VideoSource>;
      final resumeInfo = results[1] as ({num time, num duration});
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
      final initial = widget.initialResumeTime > 5
          ? widget.initialResumeTime
          : resumeInfo.time;
      var start = initial;
      final idx = widget.episodes.indexOf(episodeNumber);
      final nextEp = idx >= 0 && idx < widget.episodes.length - 1
          ? widget.episodes[idx + 1]
          : null;
      final mostlyDone =
          resumeInfo.duration > 0 && initial >= resumeInfo.duration * 0.8;
      if (initial > 5) {
        final choice = await _askResume(
          initial,
          canNext: mostlyDone,
          nextEp: nextEp,
        );
        if (!mounted) return;
        if (choice == 'next' && nextEp != null) {
          setState(() => episodeNumber = nextEp);
          _load();
          return;
        }
        start = choice == 'resume' ? initial : 0;
      }
      await _playCandidate(0, resume: start);
      _startSaveTimer();
    } on ApiException catch (e) {
      if (e.isProviderAuth && mounted) {
        final ok = await _promptProviderAuth(e.provider ?? provider);
        if (ok && mounted) {
          _load();
          return;
        }
      }
      setState(
        () => error = e.isProviderAuth
            ? 'Provider auth required for ${e.provider ?? provider ?? 'this source'}.\nUse Set Provider Auth, paste cookie/UA, then retry.'
            : _friendlyError(e.message),
      );
    } catch (e) {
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
      ..sort(
        (a, b) => (num.tryParse(b.resolutionStr) ?? 0).compareTo(
          num.tryParse(a.resolutionStr) ?? 0,
        ),
      );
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
        _mediaUrl(link),
        httpHeaders: DangoApi.I.authHeaders,
        start: resume > 5 ? Duration(seconds: resume.round()) : null,
      ),
    );
    await player.setRate(1.0);
    await _applySubtitles(source);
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
      await player.setSubtitleTrack(SubtitleTrack.no());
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

  Future<void> _setSub(SubTrack? sub) async {
    activeSub = sub;
    if (sub == null) {
      await player.setSubtitleTrack(SubtitleTrack.no());
      return;
    }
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
      if (res.statusCode != 200 || res.bodyBytes.isEmpty) return false;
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
    } catch (_) {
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

  bool _onPlaybackError(String message) {
    if (_looksLikeAuthError(message) &&
        _currentProviderInfo?.needsAuth == true) {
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
      if (widget.isTv) {
        await DangoApi.I.tvSaveProgress(
          type: (widget.show.type ?? 'tv').toString(),
          tmdbId: (widget.tvTmdbId ?? widget.show.id).toString(),
          season: widget.tvSeason ?? 1,
          episode: widget.tvEpisode ?? int.tryParse(episodeNumber) ?? 1,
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
          isPlaying: player.state.playing && !ended,
        );
      }
      if (position / duration >= completionThreshold && !completedMarked) {
        completedMarked = true;
        if (mounted) setState(() {});
      }
    } catch (_) {
    } finally {
      saving = false;
    }
  }

  void _onPosition(Duration pos) {}

  Future<void> _switchTvServer(VideoSource s) async {
    if (s.sourceName == tvServer) return;
    await _loadTvServer(s.sourceName);
  }

  Future<void> _loadTvServer(String server) async {
    final pos = player.state.position;
    setState(() => error = null);
    try {
      final data = await DangoApi.I.tvSources(
        provider: provider ?? 'embedmaster',
        type: widget.show.type ?? 'tv',
        tmdbId: widget.tvTmdbId ?? widget.show.id,
        season: widget.tvSeason ?? 1,
        episode: widget.tvEpisode ?? int.tryParse(episodeNumber) ?? 1,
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
          (a, b) => (num.tryParse(b.resolutionStr) ?? 0).compareTo(
            num.tryParse(a.resolutionStr) ?? 0,
          ),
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
      await _playCandidate(0, resume: pos.inSeconds.toDouble());
    } catch (e) {
      if (mounted) setState(() => error = _friendlyError('$e'));
    }
  }

  Future<void> _switchSource(VideoSource s) async {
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
        _mediaUrl(link),
        httpHeaders: DangoApi.I.authHeaders,
        start: pos > Duration.zero ? pos : null,
      ),
    );
    await player.setRate(1.0);
    await _applySubtitles(sorted);
  }

  Future<void> _switchQuality(String q) async {
    setState(() => _preferredQuality = q);
    final s = selectedSource;
    if (s == null) return;
    final link = _pickLink(_sortedSource(s));
    final pos = player.state.position;
    setState(() => selectedLink = link);
    await player.open(
      Media(
        _mediaUrl(link),
        httpHeaders: DangoApi.I.authHeaders,
        start: pos > Duration.zero ? pos : null,
      ),
    );
    await player.setRate(1.0);
    await _applySubtitles(s);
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

  static const _fsChannel = MethodChannel('com.alexmercerind/media_kit_video');

  Future<void> _enterNativeFullscreen() async {
    try {
      if (Platform.isAndroid || Platform.isIOS) {
        await SystemChrome.setEnabledSystemUIMode(
          SystemUiMode.immersiveSticky,
          overlays: [],
        );
        await SystemChrome.setPreferredOrientations([
          DeviceOrientation.landscapeLeft,
          DeviceOrientation.landscapeRight,
        ]);
      } else if (Platform.isWindows || Platform.isLinux || Platform.isMacOS) {
        await _fsChannel.invokeMethod('Utils.EnterNativeFullscreen');
      }
    } catch (_) {}
  }

  Future<void> _exitNativeFullscreen() async {
    try {
      if (Platform.isAndroid || Platform.isIOS) {
        await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
        await SystemChrome.setPreferredOrientations([]);
      } else if (Platform.isWindows || Platform.isLinux || Platform.isMacOS) {
        await _fsChannel.invokeMethod('Utils.ExitNativeFullscreen');
      }
    } catch (_) {}
  }

  Future<void> _toggleFullscreen() async {
    await _enterNativeFullscreen();
    if (!mounted) return;
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => FullscreenPlayerPage(builder: _controls),
      ),
    );
    await _exitNativeFullscreen();
  }

  DangoPlayerControls _controls(
    bool isFullscreen,
    VoidCallback onToggleFullscreen,
  ) {
    final idx = widget.episodes.indexOf(episodeNumber);
    final hasNext = idx >= 0 && idx < widget.episodes.length - 1;
    return DangoPlayerControls(
      player: player,
      controller: controller,
      title: show.displayTitle,
      episode: widget.isTv
          ? ((widget.show.type ?? 'tv') == 'movie'
                ? ''
                : 'S${widget.tvSeason ?? 1}E${widget.tvEpisode ?? 1}')
          : episodeNumber,
      mode: widget.isTv
          ? ((widget.show.type ?? 'tv') == 'movie' ? 'Movie' : 'TV')
          : widget.mode,
      server: selectedSource?.sourceName,
      skips: skips,
      showNext: hasNext,
      onNext: () {
        if (hasNext) {
          final n = widget.episodes[idx + 1];
          setState(() => episodeNumber = n);
          _load();
        }
      },
      onBack: () => Navigator.of(context).maybePop(),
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
      subtitleViewConfiguration: _subCfg,
      onSubtitleConfig: (c) {
        setState(() => _subCfg = c);
        DangoApi.I.setPref('player.subtitleStyle', _subStyleToJson(c.style));
      },
      subtitlePosition: _subtitlePosition,
      onSubtitlePosition: (p) {
        setState(() => _subtitlePosition = p);
        DangoApi.I.setPref('player.subtitlePosition', p.toString());
      },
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
      body: Center(
        child: AspectRatio(
          aspectRatio: 16 / 9,
          child: _controls(false, _toggleFullscreen),
        ),
      ),
    );
  }
}
