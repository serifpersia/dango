import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:video_player/video_player.dart';

import '../core/api.dart';
import '../core/discord_presence.dart';
import '../core/models.dart';
import '../core/page_presence.dart';
import '../widgets/common.dart';
import '../widgets/media_player.dart';

class RadioPlayerScreen extends StatefulWidget {
  final List<RadioStation> stations;
  final RadioStation initialStation;

  const RadioPlayerScreen({
    super.key,
    required this.stations,
    required this.initialStation,
  });

  @override
  State<RadioPlayerScreen> createState() => _RadioPlayerScreenState();
}

class _RadioPlayerScreenState extends State<RadioPlayerScreen> {
  late int _index;
  late final String _sessionId;
  VideoPlayerController? _c;
  bool _loading = true;
  String? _error;
  double _volume = 1.0;
  double _lastVolume = 1.0;
  int _token = 0;
  Timer? _presenceTimer;
  WebSocket? _moeSocket;
  Timer? _moeHeartbeat;
  int _moeToken = 0;
  ListenMoeNowPlaying _nowPlaying = const ListenMoeNowPlaying();

  List<RadioStation> get _queue =>
      widget.stations.isEmpty ? [widget.initialStation] : widget.stations;

  RadioStation get _station => _queue[_index.clamp(0, _queue.length - 1)];

  @override
  void initState() {
    super.initState();
    _sessionId =
        'radio-${DateTime.now().millisecondsSinceEpoch}-${math.Random().nextInt(0x7fffffff)}';
    _index = _queue.indexWhere((s) => s.id == widget.initialStation.id);
    if (_index < 0) _index = 0;
    _loadVolume();
    _loadStation();
    _presenceTimer = Timer.periodic(
      const Duration(seconds: 15),
      (_) => _sendPresence(),
    );
  }

  @override
  void dispose() {
    _token++;
    _disconnectMoe();
    _presenceTimer?.cancel();
    DangoApi.I.discordClearPresence(_sessionId).catchError((_) {});
    unawaited(DiscordPresence.I.clear());
    PagePresence.I.refresh();
    _c?.dispose();
    super.dispose();
  }

  Future<void> _loadVolume() async {
    final raw = await DangoApi.I.getPref('radioVolume').catchError((_) => null);
    final n = double.tryParse(raw ?? '');
    if (n == null || !mounted) return;
    setState(() {
      _volume = n.clamp(0.0, 1.0);
      if (_volume > 0) _lastVolume = _volume;
    });
    _c?.setVolume(_volume);
  }

  Future<void> _loadStation() async {
    final token = ++_token;
    _disconnectMoe();
    final old = _c;
    _c = null;
    await old?.dispose();
    if (token != _token || !mounted) return;
    setState(() {
      _loading = true;
      _error = null;
      _nowPlaying = const ListenMoeNowPlaying();
    });
    unawaited(_connectMoe());
    VideoPlayerController? c;
    try {
      c = await loadMediaController(
        rawUrl: _station.streamUrl,
        volume: _volume,
      );
      if (token != _token || !mounted) {
        await c.dispose();
        return;
      }
      await c.play();
      if (token != _token || !mounted) {
        await c.pause();
        await c.dispose();
        return;
      }
      setState(() {
        _c = c;
        _loading = false;
      });
      _sendPresence();
    } catch (e) {
      await c?.dispose();
      if (token != _token || !mounted) return;
      setState(() {
        _error = '$e';
        _loading = false;
      });
    }
  }

  void _disconnectMoe() {
    _moeToken++;
    _moeHeartbeat?.cancel();
    _moeHeartbeat = null;
    final ws = _moeSocket;
    _moeSocket = null;
    try {
      ws?.close();
    } catch (_) {}
  }

  Future<void> _connectMoe() async {
    final gateway = _station.gateway?.trim();
    if (gateway == null || gateway.isEmpty) return;
    final token = ++_moeToken;
    try {
      final ws = await WebSocket.connect(gateway);
      if (!mounted || token != _moeToken) {
        ws.close();
        return;
      }
      _moeSocket = ws;
      ws.listen(
        (data) {
          if (!mounted || token != _moeToken) return;
          _onMoeMessage(ws, data);
        },
        onDone: () {
          if (token != _moeToken) return;
          _moeHeartbeat?.cancel();
          _moeHeartbeat = null;
          _moeSocket = null;
        },
        onError: (_) {
          if (token != _moeToken) return;
          _moeHeartbeat?.cancel();
          _moeHeartbeat = null;
          _moeSocket = null;
        },
        cancelOnError: true,
      );
    } catch (_) {}
  }

  void _onMoeMessage(WebSocket ws, dynamic data) {
    try {
      final text = data is String ? data : utf8.decode(data as List<int>);
      final msg = jsonDecode(text);
      if (msg is! Map) return;
      if (msg['op'] == 0) {
        final d = msg['d'];
        final ms = d is Map
            ? (d['heartbeat'] as num?)?.toInt() ?? 35000
            : 35000;
        _moeHeartbeat?.cancel();
        _moeHeartbeat = Timer.periodic(Duration(milliseconds: ms), (_) {
          if (ws.readyState == WebSocket.open) {
            try {
              ws.add(jsonEncode({'op': 9}));
            } catch (_) {}
          }
        });
      } else if (msg['op'] == 1) {
        final d = msg['d'];
        if (d is Map) {
          final np = ListenMoeNowPlaying.fromJson(d);
          if (!mounted) return;
          setState(() => _nowPlaying = np);
          _sendPresence();
        }
      }
    } catch (_) {}
  }

  int _elapsedSeconds() {
    final start = _nowPlaying.startTime;
    if (start != null) {
      final s = DateTime.now().difference(start).inSeconds;
      return s < 0 ? 0 : s;
    }
    return _c?.value.position.inSeconds ?? 0;
  }

  Future<void> _togglePlay() async {
    final c = _c;
    if (c == null || _loading) return;
    if (c.value.isPlaying) {
      await c.pause();
    } else {
      await c.play();
    }
    _sendPresence();
    if (mounted) setState(() {});
  }

  void _step(int delta) {
    final next = _index + delta;
    if (next < 0 || next >= _queue.length) return;
    setState(() => _index = next);
    _loadStation();
  }

  void _setVolume(double v) {
    final next = v.clamp(0.0, 1.0);
    _c?.setVolume(next);
    setState(() {
      _volume = next;
      if (next > 0) _lastVolume = next;
    });
    DangoApi.I.setPref('radioVolume', '$next');
  }

  void _toggleMute() {
    if (_volume > 0) {
      _c?.setVolume(0);
      setState(() => _volume = 0);
      return;
    }
    _setVolume(_lastVolume > 0 ? _lastVolume : 1.0);
  }

  Future<void> _sendPresence() async {
    final c = _c;
    if (c == null || !c.value.isInitialized) return;
    final station = _station;
    final song = _nowPlaying.song;
    final thumb = song?.artUrl ?? station.imageUrl ?? '';
    final title = song?.label ?? station.name;
    final label = song != null
        ? station.name
        : station.subtitle.isEmpty
        ? 'LIVE'
        : station.subtitle;
    final currentTime = _elapsedSeconds();
    unawaited(
      DiscordPresence.I.update(
        title: title,
        state: label,
        isListening: true,
        isPlaying: c.value.isPlaying,
        currentTime: currentTime,
        image: thumb,
      ),
    );
    try {
      await DangoApi.I.discordRadioPresence(
        title: title,
        trackLabel: label,
        isPlaying: c.value.isPlaying,
        thumbnail: thumb,
        currentTime: currentTime,
        sessionId: _sessionId,
      );
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final station = _station;
    final song = _nowPlaying.song;
    final coverUrl = song?.artUrl ?? station.imageUrl;
    final headline = song?.label ?? station.name;
    final meta = song != null
        ? station.name
        : station.subtitle.isEmpty
        ? 'Live radio'
        : station.subtitle;
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Radio'),
        actions: [
          IconButton(
            tooltip: 'Reload stream',
            icon: const Icon(Icons.refresh),
            onPressed: _loading ? null : _loadStation,
          ),
        ],
      ),
      body: Column(
        children: [
          Expanded(
            child: _error != null
                ? ErrorRetry(_error!, onRetry: _loadStation)
                : Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      children: [
                        Expanded(
                          child: Center(
                            child: ConstrainedBox(
                              constraints: const BoxConstraints(maxWidth: 420),
                              child: AspectRatio(
                                aspectRatio: 1,
                                child: ClipRRect(
                                  borderRadius: BorderRadius.circular(16),
                                  child: ColoredBox(
                                    color: scheme.surfaceContainerHighest,
                                    child: DangoImage(
                                      coverUrl,
                                      width: double.infinity,
                                      height: double.infinity,
                                      placeholderIcon: Icons.radio,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 16),
                        Text(
                          headline,
                          textAlign: TextAlign.center,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.headlineSmall
                              ?.copyWith(fontWeight: FontWeight.w700),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          meta,
                          textAlign: TextAlign.center,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(color: scheme.onSurfaceVariant),
                        ),
                        if (station.source.isNotEmpty) ...[
                          const SizedBox(height: 10),
                          Chip(
                            label: Text(
                              station.source == 'listen.moe'
                                  ? 'listen.moe'
                                  : station.source,
                            ),
                            visualDensity: VisualDensity.compact,
                          ),
                        ],
                      ],
                    ),
                  ),
          ),
          MediaPlayerBar(
            controller: _c,
            title: headline,
            subtitle: meta,
            leading: ClipRRect(
              borderRadius: BorderRadius.circular(6),
              child: DangoImage(
                coverUrl,
                width: 40,
                height: 40,
                placeholderIcon: Icons.radio,
              ),
            ),
            loading: _loading,
            live: true,
            isPlaying: _c?.value.isPlaying ?? false,
            onTogglePlay: _togglePlay,
            canPrev: _index > 0,
            onPrev: () => _step(-1),
            canNext: _index < _queue.length - 1,
            onNext: () => _step(1),
            volume: _volume,
            onVolumeChange: _setVolume,
            onToggleMute: _toggleMute,
          ),
        ],
      ),
    );
  }
}
