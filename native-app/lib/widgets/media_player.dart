import 'package:material_ui/material_ui.dart';
import 'package:video_player/video_player.dart';

import '../core/api.dart';
import '../core/format.dart';

const _defaultUserAgent =
    'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 '
    '(KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36';

Uri _absoluteUri(String raw, String base) {
  if (raw.startsWith('http://') || raw.startsWith('https://')) {
    return Uri.parse(raw);
  }
  return Uri.parse('$base${raw.startsWith('/') ? '' : '/'}$raw');
}

Future<VideoPlayerController> loadMediaController({
  required String rawUrl,
  bool hls = false,
  double volume = 1.0,
  Duration? seekTo,
  bool proxyFallback = true,
}) async {
  final raw = rawUrl.trim();
  if (raw.isEmpty) throw Exception('No media URL');
  final base = DangoApi.I.baseUrl ?? '';
  final abs = _absoluteUri(raw, base);
  final proxied =
      raw.startsWith('/api/') ||
      (base.isNotEmpty && raw.startsWith('$base/api/'));
  final candidates = <({Uri uri, VideoFormat? hint})>[
    (uri: abs, hint: hls ? VideoFormat.hls : null),
    (uri: abs, hint: hls ? VideoFormat.hls : VideoFormat.other),
    if (proxyFallback && !proxied)
      (
        uri: Uri.parse('$base/api/proxy?url=${Uri.encodeComponent(raw)}'),
        hint: null,
      ),
  ];
  Object? lastErr;
  for (final candidate in candidates) {
    final controller = VideoPlayerController.networkUrl(
      candidate.uri,
      httpHeaders: {
        'User-Agent': _defaultUserAgent,
        'Accept': '*/*',
        ...DangoApi.I.authHeaders,
      },
      formatHint: candidate.hint,
    );
    controller.setLooping(false);
    try {
      await controller.initialize();
      await controller.setVolume(volume.clamp(0.0, 1.0));
      if (seekTo != null && seekTo > Duration.zero) {
        final duration = controller.value.duration;
        final target = duration > Duration.zero && seekTo > duration
            ? duration
            : seekTo;
        await controller.seekTo(target);
      }
      return controller;
    } catch (e) {
      lastErr = e;
      await controller.dispose();
    }
  }
  throw lastErr ?? Exception('No playable source');
}

class MediaPlayerBar extends StatefulWidget {
  final VideoPlayerController? controller;
  final String title;
  final String? subtitle;
  final Widget? leading;
  final bool loading;
  final bool live;
  final bool isPlaying;
  final VoidCallback? onTogglePlay;
  final VoidCallback? onPrev;
  final VoidCallback? onNext;
  final bool canPrev;
  final bool canNext;
  final List<Widget> actions;
  final double volume;
  final ValueChanged<double>? onVolumeChange;
  final VoidCallback? onToggleMute;

  const MediaPlayerBar({
    super.key,
    required this.controller,
    required this.title,
    this.subtitle,
    this.leading,
    this.loading = false,
    this.live = false,
    this.isPlaying = false,
    this.onTogglePlay,
    this.onPrev,
    this.onNext,
    this.canPrev = true,
    this.canNext = true,
    this.actions = const [],
    this.volume = 1,
    this.onVolumeChange,
    this.onToggleMute,
  });

  @override
  State<MediaPlayerBar> createState() => _MediaPlayerBarState();
}

class _MediaPlayerBarState extends State<MediaPlayerBar> {
  double? _dragMs;

  void _seekBy(VideoPlayerController controller, Duration delta) {
    if (!controller.value.isInitialized) return;
    final duration = controller.value.duration;
    var target = controller.value.position + delta;
    if (target < Duration.zero) target = Duration.zero;
    if (duration > Duration.zero && target > duration) target = duration;
    controller.seekTo(target);
  }

  Widget _liveBadge(ColorScheme scheme) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
    decoration: BoxDecoration(
      color: scheme.primaryContainer,
      borderRadius: BorderRadius.circular(999),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(Icons.podcasts, size: 10, color: scheme.onPrimaryContainer),
        const SizedBox(width: 3),
        Text(
          'LIVE',
          style: TextStyle(
            fontSize: 9,
            fontWeight: FontWeight.w700,
            letterSpacing: 0.4,
            color: scheme.onPrimaryContainer,
          ),
        ),
      ],
    ),
  );

  Widget _header(ColorScheme scheme) => Row(
    children: [
      if (widget.leading != null) ...[
        widget.leading!,
        const SizedBox(width: 12),
      ],
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                if (widget.live) ...[
                  _liveBadge(scheme),
                  const SizedBox(width: 8),
                ],
                Expanded(
                  child: Text(
                    widget.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
              ],
            ),
            if (widget.subtitle?.isNotEmpty == true)
              Text(
                widget.subtitle!,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.bodySmall
                    ?.copyWith(color: scheme.onSurfaceVariant),
              ),
          ],
        ),
      ),
    ],
  );

  Widget _progress(VideoPlayerController? controller) {
    if (widget.live) return const SizedBox.shrink();
    if (controller == null) {
      return Column(
        children: [
          const Slider(value: 0, max: 1, onChanged: null),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(formatDuration(0), style: _timeStyle()),
              Text(formatDuration(0), style: _timeStyle()),
            ],
          ),
        ],
      );
    }
    return ValueListenableBuilder<VideoPlayerValue>(
      valueListenable: controller,
      builder: (_, value, _) {
        final durationMs = value.duration.inMilliseconds;
        final max = durationMs <= 0 ? 1.0 : durationMs.toDouble();
        final posMs = value.position.inMilliseconds.clamp(
          0,
          durationMs <= 0 ? 0 : durationMs,
        );
        final current = (_dragMs ?? posMs.toDouble()).clamp(0.0, max);
        return Column(
          children: [
            Slider(
              value: current,
              max: max,
              onChanged: durationMs <= 0
                  ? null
                  : (x) => setState(() => _dragMs = x),
              onChangeEnd: durationMs <= 0
                  ? null
                  : (x) {
                      controller.seekTo(Duration(milliseconds: x.toInt()));
                      setState(() => _dragMs = null);
                    },
            ),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  formatDuration(
                    _dragMs != null
                        ? (_dragMs! / 1000).round()
                        : value.position.inSeconds,
                  ),
                  style: _timeStyle(),
                ),
                Text(
                  formatDuration(value.duration.inSeconds),
                  style: _timeStyle(),
                ),
              ],
            ),
          ],
        );
      },
    );
  }

  TextStyle? _timeStyle() =>
      Theme.of(context).textTheme.bodySmall
          ?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant);

  Widget _transport(VideoPlayerController? controller, bool playing) {
    final canPlay = !widget.loading && widget.onTogglePlay != null;
    final controls = <Widget>[
      if (widget.onPrev != null)
        IconButton(
          icon: const Icon(Icons.skip_previous),
          tooltip: 'Previous',
          onPressed: widget.canPrev ? widget.onPrev : null,
        ),
      if (!widget.live)
        IconButton(
          icon: const Icon(Icons.replay_10),
          tooltip: 'Back 10 seconds',
          onPressed: controller == null
              ? null
              : () => _seekBy(controller, const Duration(seconds: -10)),
        ),
      if (widget.loading)
        const SizedBox(
          width: 48,
          height: 48,
          child: Padding(
            padding: EdgeInsets.all(12),
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
        )
      else
        IconButton.filled(
          icon: Icon(playing ? Icons.pause : Icons.play_arrow),
          tooltip: playing ? 'Pause' : 'Play',
          onPressed: canPlay ? widget.onTogglePlay : null,
        ),
      if (!widget.live)
        IconButton(
          icon: const Icon(Icons.forward_10),
          tooltip: 'Forward 10 seconds',
          onPressed: controller == null
              ? null
              : () => _seekBy(controller, const Duration(seconds: 10)),
        ),
      if (widget.onNext != null)
        IconButton(
          icon: const Icon(Icons.skip_next),
          tooltip: 'Next',
          onPressed: widget.canNext ? widget.onNext : null,
        ),
      ...widget.actions,
    ];
    return Wrap(
      alignment: WrapAlignment.center,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 2,
      children: controls,
    );
  }

  Widget _volume() {
    final scheme = Theme.of(context).colorScheme;
    final muted = widget.volume <= 0;
    return Row(
      children: [
        IconButton(
          icon: Icon(muted ? Icons.volume_off : Icons.volume_up),
          tooltip: muted ? 'Unmute' : 'Mute',
          onPressed: widget.onToggleMute,
        ),
        Expanded(
          child: Slider(
            value: widget.volume.clamp(0.0, 1.0),
            onChanged: widget.onVolumeChange,
          ),
        ),
        SizedBox(
          width: 44,
          child: Text(
            '${(widget.volume.clamp(0.0, 1.0) * 100).round()}%',
            style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 12),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final controller = widget.controller;
    final transport = controller == null
        ? _transport(null, widget.isPlaying)
        : ValueListenableBuilder<VideoPlayerValue>(
            valueListenable: controller,
            builder: (_, value, _) => _transport(controller, value.isPlaying),
          );
    return Container(
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLow,
        border: Border(
          top: BorderSide(color: scheme.outlineVariant.withValues(alpha: 0.3)),
        ),
      ),
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (widget.loading)
            const Padding(
              padding: EdgeInsets.only(bottom: 6),
              child: LinearProgressIndicator(minHeight: 2),
            ),
          _header(scheme),
          const SizedBox(height: 6),
          _progress(controller),
          transport,
          if (widget.onVolumeChange != null) _volume(),
        ],
      ),
    );
  }
}
