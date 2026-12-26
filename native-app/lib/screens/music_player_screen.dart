import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:video_player/video_player.dart';

import '../core/api.dart';
import '../core/discord_presence.dart';
import '../core/models.dart';
import '../core/page_presence.dart';
import '../widgets/common.dart';
import '../widgets/media_player.dart';

class MusicPlayerScreen extends StatefulWidget {
  final MusicShow show;
  final MusicEpisodes episodes;
  final String initialEpisode;
  final String provider;

  const MusicPlayerScreen({
    super.key,
    required this.show,
    required this.episodes,
    required this.initialEpisode,
    this.provider = '',
  });

  @override
  State<MusicPlayerScreen> createState() => _MusicPlayerScreenState();
}

class _MusicPlayerScreenState extends State<MusicPlayerScreen> {
  late final List<MusicEpisodeDetail> _details;
  late int _index;
  late final String _sessionId;
  String _mediaType = 'video';
  String _effectiveType = 'video';
  double _volume = 1.0;
  double _lastVolume = 1.0;
  MusicStreams? _streams;
  List<MusicLinkOption> _links = const [];
  String? _selectedKey;
  VideoPlayerController? _c;
  bool _loading = true;
  String? _error;
  int _episodeToken = 0;
  int _playToken = 0;
  bool _endHandled = false;
  Timer? _presenceTimer;

  MusicEpisodeDetail get _detail =>
      _details[_index.clamp(0, _details.length - 1)];

  @override
  void initState() {
    super.initState();
    _details = widget.episodes.details;
    _index = _details.indexWhere((e) => e.number == widget.initialEpisode);
    if (_index < 0) _index = 0;
    _sessionId =
        'music-${DateTime.now().millisecondsSinceEpoch}-${math.Random().nextInt(0x7fffffff)}';
    if (_details.isEmpty) {
      _loading = false;
      return;
    }
    _init();
  }

  Future<void> _init() async {
    final type = await DangoApi.I
        .getPref('musicMediaType')
        .catchError((_) => null);
    final rawVol = await DangoApi.I
        .getPref('musicVolume')
        .catchError((_) => null);
    if (!mounted) return;
    final vol = double.tryParse(rawVol ?? '');
    setState(() {
      _mediaType = type == 'audio' ? 'audio' : 'video';
      if (vol != null) {
        _volume = vol.clamp(0.0, 1.0);
        if (_volume > 0) _lastVolume = _volume;
      }
    });
    _presenceTimer = Timer.periodic(
      const Duration(seconds: 15),
      (_) => _sendPresence(),
    );
    await _loadEpisode();
  }

  @override
  void dispose() {
    _episodeToken++;
    _playToken++;
    _presenceTimer?.cancel();
    DangoApi.I.discordClearPresence(_sessionId).catchError((_) {});
    unawaited(DiscordPresence.I.clear());
    PagePresence.I.refresh();
    final c = _c;
    _c = null;
    if (c != null) {
      c.removeListener(_onTick);
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _disposeController() async {
    _endHandled = false;
    final old = _c;
    _c = null;
    if (old == null) return;
    old.removeListener(_onTick);
    await old.dispose();
  }

  Future<void> _loadEpisode({Duration? seek}) async {
    final token = ++_episodeToken;
    _playToken++;
    await _disposeController();
    if (!mounted || _details.isEmpty) return;
    setState(() {
      _streams = null;
      _links = const [];
      _selectedKey = null;
      _loading = true;
      _error = null;
    });
    try {
      final streams = await DangoApi.I.musicStreams(
        widget.show.id,
        _detail.number,
        provider: widget.provider,
      );
      if (token != _episodeToken || !mounted) return;
      setState(() => _streams = streams);
      await _applyMediaType(seek: seek, episodeToken: token);
    } catch (e) {
      if (token != _episodeToken || !mounted) return;
      setState(() {
        _error = '$e';
        _loading = false;
      });
    }
  }

  Future<void> _applyMediaType({Duration? seek, int? episodeToken}) async {
    final token = episodeToken ?? _episodeToken;
    final streams = _streams;
    if (streams == null) return;
    final hasVideo = collectMusicMediaLinks(
      streams.sources,
      audio: false,
    ).isNotEmpty;
    final hasAudio = collectMusicMediaLinks(
      streams.sources,
      audio: true,
    ).isNotEmpty;
    var type = _mediaType;
    if (type == 'video' && !hasVideo && hasAudio) {
      type = 'audio';
    } else if (type == 'audio' && !hasAudio && hasVideo) {
      type = 'video';
    }
    final links = collectMusicMediaLinks(
      streams.sources,
      audio: type == 'audio',
    );
    if (!mounted || token != _episodeToken) return;
    setState(() {
      _effectiveType = type;
      _links = links;
      _selectedKey = null;
    });
    if (links.isEmpty) {
      _playToken++;
      await _disposeController();
      if (!mounted || token != _episodeToken) return;
      setState(() {
        _error = type == 'audio'
            ? 'No audio sources available.'
            : 'No video sources available.';
        _loading = false;
      });
      return;
    }
    await _play(links.first.link, seek: seek);
  }

  Future<void> _play(MusicSourceLink link, {Duration? seek}) async {
    final token = ++_playToken;
    await _disposeController();
    if (!mounted) return;
    setState(() {
      _loading = true;
      _error = null;
      _endHandled = false;
    });
    VideoPlayerController? c;
    try {
      final controller = await loadMediaController(
        rawUrl: link.link,
        hls: link.hls,
        volume: _volume,
        seekTo: seek,
      );
      c = controller;
      if (token != _playToken || !mounted) {
        await controller.dispose();
        return;
      }
      controller.addListener(_onTick);
      await controller.play();
      if (token != _playToken || !mounted) {
        controller.removeListener(_onTick);
        await controller.pause();
        await controller.dispose();
        return;
      }
      setState(() {
        _c = controller;
        _loading = false;
      });
      _sendPresence();
    } catch (e) {
      c?.removeListener(_onTick);
      await c?.dispose();
      if (token != _playToken || !mounted) return;
      setState(() {
        _error = '$e';
        _loading = false;
      });
    }
  }

  void _onTick() {
    final c = _c;
    if (c == null || _endHandled) return;
    final v = c.value;
    if (v.duration > Duration.zero &&
        v.position >= v.duration &&
        !v.isPlaying) {
      _endHandled = true;
      if (_index < _details.length - 1) _selectEpisode(_index + 1);
    }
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

  void _selectEpisode(int index) {
    if (index < 0 || index >= _details.length || index == _index) return;
    setState(() => _index = index);
    _loadEpisode();
  }

  void _setVolume(double v) {
    final next = v.clamp(0.0, 1.0);
    _c?.setVolume(next);
    setState(() {
      _volume = next;
      if (next > 0) _lastVolume = next;
    });
    DangoApi.I.setPref('musicVolume', '$next');
  }

  void _toggleMute() {
    if (_volume > 0) {
      _c?.setVolume(0);
      setState(() => _volume = 0);
      return;
    }
    _setVolume(_lastVolume > 0 ? _lastVolume : 1.0);
  }

  String _linkKey(MusicLinkOption option) =>
      '${option.sourceIndex}:${option.linkIndex}';

  void _selectLink(MusicLinkOption option) {
    setState(() => _selectedKey = _linkKey(option));
    _play(option.link);
  }

  void _setMediaType(String type) {
    if (_mediaType == type) return;
    _mediaType = type;
    DangoApi.I.setPref('musicMediaType', type);
    _applyMediaType();
  }

  Future<void> _retry() async {
    if (_streams == null || _details.isEmpty) {
      await _loadEpisode();
      return;
    }
    for (final option in _links) {
      if (_linkKey(option) == _selectedKey) {
        await _play(option.link);
        return;
      }
    }
    await _applyMediaType();
  }

  String _typeLabel(MusicEpisodeDetail detail) =>
      detail.slug ??
      (detail.type != null ? '${detail.type}${detail.sequence ?? ''}' : '');

  String _seriesLabel(MusicEpisodeDetail detail) =>
      detail.animeDisplayTitle.isNotEmpty
      ? detail.animeDisplayTitle
      : widget.show.displayTitle;

  String _presenceLabel(MusicEpisodeDetail detail) {
    final type = _typeLabel(detail);
    final series = _seriesLabel(detail);
    if (type.isNotEmpty && series.isNotEmpty) return '$type from $series';
    if (type.isNotEmpty) return type;
    if (series.isNotEmpty) return series;
    return 'Music';
  }

  Future<void> _sendPresence() async {
    final c = _c;
    if (c == null || !c.value.isInitialized || _details.isEmpty) {
      return;
    }
    final detail = _detail;
    final thumb = widget.show.thumbnail ?? '';
    final label = _presenceLabel(detail);
    unawaited(
      DiscordPresence.I.update(
        title: detail.displayTitle,
        state: label,
        isListening: true,
        isPlaying: c.value.isPlaying,
        currentTime: c.value.position.inSeconds,
        duration: c.value.duration.inSeconds,
        image: thumb,
      ),
    );
    try {
      await DangoApi.I.discordMusicPresence(
        title: detail.displayTitle,
        trackLabel: label,
        isPlaying: c.value.isPlaying,
        thumbnail: thumb,
        currentTime: c.value.position.inSeconds,
        duration: c.value.duration.inSeconds,
        sessionId: _sessionId,
      );
    } catch (_) {}
  }

  Future<void> _showSettings() async {
    final scheme = Theme.of(context).colorScheme;
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (ctx) {
        final sources = _streams?.sources ?? const <MusicSource>[];
        final sourceIndices = <int>[];
        for (final option in _links) {
          if (!sourceIndices.contains(option.sourceIndex)) {
            sourceIndices.add(option.sourceIndex);
          }
        }
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Playback settings',
                  style: Theme.of(ctx).textTheme.titleMedium,
                ),
                const SizedBox(height: 12),
                SegmentedButton<String>(
                  segments: const [
                    ButtonSegment(
                      value: 'video',
                      icon: Icon(Icons.tv),
                      label: Text('Video'),
                    ),
                    ButtonSegment(
                      value: 'audio',
                      icon: Icon(Icons.headphones),
                      label: Text('Audio'),
                    ),
                  ],
                  selected: {_mediaType},
                  onSelectionChanged: (s) {
                    Navigator.pop(ctx);
                    _setMediaType(s.first);
                  },
                ),
                const SizedBox(height: 12),
                Flexible(
                  child: SingleChildScrollView(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (_links.isEmpty)
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 16),
                            child: Text(
                              _loading
                                  ? 'Loading sources...'
                                  : 'No sources available.',
                              textAlign: TextAlign.center,
                              style: TextStyle(color: scheme.onSurfaceVariant),
                            ),
                          )
                        else
                          for (final sourceIndex in sourceIndices) ...[
                            Padding(
                              padding: const EdgeInsets.fromLTRB(4, 10, 4, 4),
                              child: Text(
                                musicVersionLabel(
                                  sourceIndex,
                                  sources.length > sourceIndex
                                      ? sources[sourceIndex].sourceName ?? ''
                                      : '',
                                ),
                                style: Theme.of(ctx).textTheme.labelLarge
                                    ?.copyWith(color: scheme.onSurfaceVariant),
                              ),
                            ),
                            for (final option in _links.where(
                              (o) => o.sourceIndex == sourceIndex,
                            ))
                              ListTile(
                                dense: true,
                                selected: _linkKey(option) == _selectedKey,
                                title: Text(
                                  option.link.resolutionStr.isEmpty
                                      ? 'Source'
                                      : option.link.resolutionStr,
                                ),
                                subtitle: option.link.hls
                                    ? const Text('HLS')
                                    : null,
                                trailing: _linkKey(option) == _selectedKey
                                    ? Icon(Icons.check, color: scheme.primary)
                                    : null,
                                onTap: () {
                                  Navigator.pop(ctx);
                                  _selectLink(option);
                                },
                              ),
                          ],
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _episodeTile(int index, {VoidCallback? onTap}) {
    final detail = _details[index];
    final selected = index == _index;
    final scheme = Theme.of(context).colorScheme;
    final meta = [
      ...detail.artists,
      if (_typeLabel(detail).isNotEmpty) _typeLabel(detail),
      if (_seriesLabel(detail).isNotEmpty) _seriesLabel(detail),
    ].join(' · ');
    return ListTile(
      selected: selected,
      leading: Text('${index + 1}'.padLeft(2, '0')),
      title: Text(
        detail.displayTitle,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      subtitle: meta.isEmpty
          ? null
          : Text(meta, maxLines: 1, overflow: TextOverflow.ellipsis),
      trailing: selected ? Icon(Icons.equalizer, color: scheme.primary) : null,
      onTap: onTap ?? () => _selectEpisode(index),
    );
  }

  Future<void> _showQueue() async {
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
              child: Text(
                'Up Next',
                style: Theme.of(ctx).textTheme.titleMedium,
              ),
            ),
            Flexible(
              child: ListView.builder(
                shrinkWrap: true,
                itemCount: _details.length,
                itemBuilder: (_, i) => _episodeTile(
                  i,
                  onTap: () {
                    Navigator.pop(ctx);
                    _selectEpisode(i);
                  },
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _artwork() => LayoutBuilder(
    builder: (_, c) => DangoImage(
      widget.show.thumbnail,
      width: c.maxWidth,
      height: c.maxHeight,
      placeholderIcon: Icons.music_note,
    ),
  );

  Widget _mainStage() {
    final scheme = Theme.of(context).colorScheme;
    final detail = _detail;
    final c = _c;
    final isVideo = _effectiveType == 'video';
    final showVideo = isVideo && c != null && c.value.isInitialized;
    final Widget visual;
    if (_error != null && c == null) {
      visual = ColoredBox(
        color: scheme.surfaceContainerHighest,
        child: ErrorRetry(_error!, onRetry: _retry),
      );
    } else if (c == null) {
      visual = const ColoredBox(
        color: Colors.black12,
        child: Center(child: CircularProgressIndicator()),
      );
    } else if (showVideo) {
      visual = ColoredBox(
        color: Colors.black,
        child: Center(
          child: AspectRatio(
            aspectRatio: c.value.aspectRatio > 0 ? c.value.aspectRatio : 16 / 9,
            child: VideoPlayer(c),
          ),
        ),
      );
    } else {
      visual = ColoredBox(
        color: scheme.surfaceContainerHighest,
        child: _artwork(),
      );
    }
    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        children: [
          Expanded(
            child: Center(
              child: ConstrainedBox(
                constraints: BoxConstraints(maxWidth: isVideo ? 760 : 420),
                child: AspectRatio(
                  aspectRatio: isVideo ? 16 / 9 : 1,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(16),
                    child: visual,
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 12),
          Text(
            detail.displayTitle,
            textAlign: TextAlign.center,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(context).textTheme.titleLarge,
          ),
          if (detail.artists.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(
              detail.artists.join(', '),
              textAlign: TextAlign.center,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(color: scheme.onSurfaceVariant),
            ),
          ],
          if (_seriesLabel(detail).isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(
              _seriesLabel(detail),
              textAlign: TextAlign.center,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(color: scheme.onSurfaceVariant),
            ),
          ],
        ],
      ),
    );
  }

  Widget _upNextPanel() {
    final scheme = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
          child: Row(
            children: [
              Text('Up Next', style: Theme.of(context).textTheme.titleMedium),
              const Spacer(),
              Text(
                '${_details.length} tracks',
                style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 12),
              ),
            ],
          ),
        ),
        Expanded(
          child: ListView.builder(
            itemCount: _details.length,
            itemBuilder: (_, i) => _episodeTile(i),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    if (_details.isEmpty) {
      return Scaffold(
        appBar: AppBar(title: Text(widget.show.displayTitle)),
        body: const EmptyState(
          icon: Icons.music_off,
          message: 'No tracks available',
        ),
      );
    }
    final detail = _detail;
    final wide = MediaQuery.sizeOf(context).width >= 980;
    final type = _typeLabel(detail);
    final series = _seriesLabel(detail);
    final subtitle = type.isNotEmpty && series.isNotEmpty
        ? '$type from $series'
        : type.isNotEmpty
        ? type
        : series;
    return Scaffold(
      appBar: AppBar(
        title: Text(
          widget.show.displayTitle,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
      ),
      body: Column(
        children: [
          Expanded(
            child: wide
                ? Row(
                    children: [
                      Expanded(child: _mainStage()),
                      Container(
                        width: 320,
                        decoration: BoxDecoration(
                          border: Border(
                            left: BorderSide(
                              color: scheme.outlineVariant.withValues(
                                alpha: 0.3,
                              ),
                            ),
                          ),
                        ),
                        child: Material(
                          color: scheme.surfaceContainerLow,
                          child: _upNextPanel(),
                        ),
                      ),
                    ],
                  )
                : _mainStage(),
          ),
          MediaPlayerBar(
            controller: _c,
            title: detail.displayTitle,
            subtitle: subtitle.isEmpty ? null : subtitle,
            leading: ClipRRect(
              borderRadius: BorderRadius.circular(6),
              child: DangoImage(
                widget.show.thumbnail,
                width: 40,
                height: 40,
                placeholderIcon: Icons.music_note,
              ),
            ),
            loading: _loading,
            isPlaying: _c?.value.isPlaying ?? false,
            onTogglePlay: _togglePlay,
            canPrev: _index > 0,
            onPrev: () => _selectEpisode(_index - 1),
            canNext: _index < _details.length - 1,
            onNext: () => _selectEpisode(_index + 1),
            volume: _volume,
            onVolumeChange: _setVolume,
            onToggleMute: _toggleMute,
            actions: [
              IconButton(
                icon: const Icon(Icons.tune),
                tooltip: 'Playback settings',
                onPressed: _loading && _streams == null ? null : _showSettings,
              ),
              IconButton(
                icon: const Icon(Icons.queue_music),
                tooltip: 'Up Next',
                onPressed: _showQueue,
              ),
            ],
          ),
        ],
      ),
    );
  }
}
