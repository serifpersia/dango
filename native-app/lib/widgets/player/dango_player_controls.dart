import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

import '../../core/api.dart';
import '../../core/models.dart';

class DangoPlayerControls extends StatefulWidget {
  final Player player;
  final VideoController controller;
  final String title;
  final String episode;
  final String mode;
  final String? server;
  final List<SkipInterval> skips;
  final bool showNext;
  final VoidCallback onNext;
  final VoidCallback onBack;
  final List<SubTrack> subs;
  final SubTrack? activeSub;
  final bool subsOff;
  final ValueChanged<SubTrack?> onSub;
  final List<VideoSource> sources;
  final VideoSource? selectedSource;
  final ValueChanged<VideoSource> onSource;
  final List<String> qualities;
  final String quality;
  final ValueChanged<String> onQuality;
  final bool needsAuth;
  final VoidCallback onAuth;
  final bool isFullscreen;
  final VoidCallback onToggleFullscreen;
  final double speedBoostRate;
  final ValueChanged<double> onSpeedBoostRate;
  final SubtitleViewConfiguration subtitleViewConfiguration;
  final ValueChanged<SubtitleViewConfiguration> onSubtitleConfig;
  final double subtitlePosition;
  final ValueChanged<double> onSubtitlePosition;

  const DangoPlayerControls({
    super.key,
    required this.player,
    required this.controller,
    required this.title,
    required this.episode,
    required this.mode,
    this.server,
    required this.skips,
    required this.showNext,
    required this.onNext,
    required this.onBack,
    required this.subs,
    this.activeSub,
    required this.subsOff,
    required this.onSub,
    required this.sources,
    this.selectedSource,
    required this.onSource,
    required this.qualities,
    required this.quality,
    required this.onQuality,
    required this.needsAuth,
    required this.onAuth,
    required this.isFullscreen,
    required this.onToggleFullscreen,
    required this.speedBoostRate,
    required this.onSpeedBoostRate,
    required this.subtitleViewConfiguration,
    required this.onSubtitleConfig,
    required this.subtitlePosition,
    required this.onSubtitlePosition,
  });

  @override
  State<DangoPlayerControls> createState() => _DangoPlayerControlsState();
}

class _DangoPlayerControlsState extends State<DangoPlayerControls> {
  bool _visible = true;
  Timer? _hide;
  final _subs = <StreamSubscription>[];
  bool _playing = false;
  bool _buffering = false;
  Duration _pos = Duration.zero;
  Duration _dur = Duration.zero;
  Duration _buf = Duration.zero;
  bool _scrubbing = false;
  double _scrub = 0;
  double _volume = 100;
  bool _volumeExpanded = false;
  Timer? _volumeHide;
  final FocusNode _focus = FocusNode();
  Timer? _speedHoldTimer;
  bool _speedBoosting = false;
  double _baseRate = 1.0;
  final GlobalKey<VideoState> _videoKey = GlobalKey<VideoState>();

  @override
  void initState() {
    super.initState();
    final s = widget.player.state;
    _playing = s.playing;
    _buffering = s.buffering;
    _pos = s.position;
    _dur = s.duration;
    _buf = s.buffer;
    _volume = s.volume;
    _subs.addAll([
      widget.player.stream.playing.listen((v) {
        if (mounted) setState(() => _playing = v);
      }),
      widget.player.stream.buffering.listen((v) {
        if (mounted) setState(() => _buffering = v);
      }),
      widget.player.stream.position.listen((v) {
        if (mounted && !_scrubbing) setState(() => _pos = v);
      }),
      widget.player.stream.duration.listen((v) {
        if (mounted) setState(() => _dur = v);
      }),
      widget.player.stream.buffer.listen((v) {
        if (mounted) setState(() => _buf = v);
      }),
      widget.player.stream.volume.listen((v) {
        if (mounted) setState(() => _volume = v);
        DangoApi.I.setPref('player.volume', v.toString());
      }),
    ]);
    _poke();
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => _applySubtitlePosition(),
    );
  }

  @override
  void dispose() {
    _hide?.cancel();
    _volumeHide?.cancel();
    _speedHoldTimer?.cancel();
    for (final s in _subs) {
      s.cancel();
    }
    _focus.dispose();
    super.dispose();
  }

  void _startSpeedBoost() {
    if (_speedBoosting) return;
    _baseRate = widget.player.state.rate;
    _speedBoosting = true;
    widget.player.setRate(widget.speedBoostRate);
  }

  void _stopSpeedBoost() {
    _speedHoldTimer?.cancel();
    _speedHoldTimer = null;
    if (!_speedBoosting) return;
    _speedBoosting = false;
    widget.player.setRate(_baseRate);
  }

  @override
  void didUpdateWidget(covariant DangoPlayerControls oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.subtitlePosition != widget.subtitlePosition ||
        oldWidget.subtitleViewConfiguration !=
            widget.subtitleViewConfiguration) {
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => _applySubtitlePosition(),
      );
    }
  }

  void _applySubtitlePosition() {
    final box = _videoKey.currentContext?.findRenderObject() as RenderBox?;
    if (box == null || !box.hasSize) return;
    final h = box.size.height;
    final pad = (h * widget.subtitlePosition.clamp(0.0, 1.0)).clamp(
      0.0,
      h - 24.0,
    );
    _videoKey.currentState?.setSubtitleViewPadding(
      EdgeInsets.fromLTRB(16, 0, 16, pad),
    );
  }

  void _poke() {
    _hide?.cancel();
    if (!_visible && mounted) setState(() => _visible = true);
    _hide = Timer(const Duration(seconds: 3), () {
      if (mounted && _playing && !_scrubbing) setState(() => _visible = false);
    });
  }

  void _toggle() {
    if (_visible) {
      _hide?.cancel();
      setState(() {
        _visible = false;
        _volumeExpanded = false;
      });
    } else {
      _poke();
    }
  }

  void _pokeVolume() {
    _volumeHide?.cancel();
    if (!_volumeExpanded && mounted) setState(() => _volumeExpanded = true);
    _volumeHide = Timer(const Duration(seconds: 2), () {
      if (mounted) setState(() => _volumeExpanded = false);
    });
  }

  String _fmt(Duration d) {
    final s = d.inSeconds.clamp(0, 1 << 30);
    final h = s ~/ 3600;
    final m = (s % 3600) ~/ 60;
    final sec = s % 60;
    final mm = m.toString().padLeft(2, '0');
    final ss = sec.toString().padLeft(2, '0');
    return h > 0 ? '$h:$mm:$ss' : '$mm:$ss';
  }

  SkipInterval? get _activeSkip {
    final s = _pos.inMilliseconds / 1000;
    for (final i in widget.skips) {
      if (s >= i.startTime && s < i.endTime) return i;
    }
    return null;
  }

  KeyEventResult _onKey(FocusNode _, KeyEvent e) {
    if (e is! KeyDownEvent && e is! KeyRepeatEvent) {
      return KeyEventResult.ignored;
    }
    final k = e.logicalKey;
    _poke();
    if (k == LogicalKeyboardKey.space || k == LogicalKeyboardKey.keyK) {
      widget.player.playOrPause();
      return KeyEventResult.handled;
    }
    if (k == LogicalKeyboardKey.arrowLeft || k == LogicalKeyboardKey.keyJ) {
      widget.player.seek(_pos - const Duration(seconds: 10));
      return KeyEventResult.handled;
    }
    if (k == LogicalKeyboardKey.arrowRight || k == LogicalKeyboardKey.keyL) {
      widget.player.seek(_pos + const Duration(seconds: 10));
      return KeyEventResult.handled;
    }
    if (k == LogicalKeyboardKey.arrowUp) {
      widget.player.setVolume((_volume + 5).clamp(0, 100));
      return KeyEventResult.handled;
    }
    if (k == LogicalKeyboardKey.arrowDown) {
      widget.player.setVolume((_volume - 5).clamp(0, 100));
      return KeyEventResult.handled;
    }
    if (k == LogicalKeyboardKey.keyM) {
      widget.player.setVolume(_volume > 0 ? 0 : 100);
      return KeyEventResult.handled;
    }
    if (k == LogicalKeyboardKey.keyF) {
      widget.onToggleFullscreen();
      return KeyEventResult.handled;
    }
    if (k == LogicalKeyboardKey.keyN && widget.showNext) {
      widget.onNext();
      return KeyEventResult.handled;
    }
    if (k == LogicalKeyboardKey.escape && widget.isFullscreen) {
      widget.onToggleFullscreen();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  void _openSettings([String view = 'main']) {
    _poke();
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: const Color(0xFF1A1A1A),
      builder: (ctx) => _SettingsSheet(widget: widget, initialView: view),
    );
  }

  @override
  Widget build(BuildContext context) {
    final durMs = _dur.inMilliseconds;
    final posMs = (_scrubbing ? _scrub * durMs : _pos.inMilliseconds.toDouble())
        .clamp(0.0, durMs > 0 ? durMs.toDouble() : 0.0);
    final bufMs = _buf.inMilliseconds.clamp(0, durMs > 0 ? durMs : 0);
    final activeSkip = _activeSkip;
    final hasSub = !widget.subsOff && widget.activeSub != null;
    return Focus(
      focusNode: _focus,
      autofocus: true,
      onKeyEvent: _onKey,
      child: MouseRegion(
        onHover: (_) => _poke(),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () {
            _focus.requestFocus();
            _toggle();
          },
          child: Stack(
            children: [
              Positioned.fill(
                child: GestureDetector(
                  behavior: HitTestBehavior.translucent,
                  onLongPressStart: (_) {
                    _speedHoldTimer?.cancel();
                    _speedHoldTimer = Timer(
                      const Duration(milliseconds: 180),
                      _startSpeedBoost,
                    );
                  },
                  onLongPressEnd: (_) => _stopSpeedBoost(),
                  onLongPressCancel: _stopSpeedBoost,
                  child: Video(
                    key: _videoKey,
                    controller: widget.controller,
                    controls: NoVideoControls,
                    subtitleViewConfiguration: widget.subtitleViewConfiguration,
                  ),
                ),
              ),
              Positioned.fill(
                child: IgnorePointer(
                  child: AnimatedOpacity(
                    opacity: _visible ? 1 : 0,
                    duration: const Duration(milliseconds: 200),
                    child: const DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [
                            Colors.black54,
                            Colors.transparent,
                            Colors.transparent,
                            Colors.black87,
                          ],
                          stops: [0, 0.25, 0.7, 1],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              if (_buffering)
                const Center(
                  child: SizedBox(
                    width: 56,
                    height: 56,
                    child: CircularProgressIndicator(
                      strokeWidth: 4,
                      color: Colors.white,
                    ),
                  ),
                ),
              if (_speedBoosting)
                Positioned(
                  top: 60,
                  left: 0,
                  right: 0,
                  child: Center(
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 6,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.black54,
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Text(
                        '${widget.speedBoostRate}x',
                        style: const TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  ),
                ),
              Positioned(
                top: 0,
                left: 0,
                right: 0,
                child: IgnorePointer(
                  ignoring: !_visible,
                  child: AnimatedOpacity(
                    opacity: _visible ? 1 : 0,
                    duration: const Duration(milliseconds: 200),
                    child: SafeArea(
                      bottom: false,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 4,
                        ),
                        child: Row(
                          children: [
                            IconButton(
                              icon: const Icon(
                                Icons.arrow_back,
                                color: Colors.white,
                              ),
                              onPressed: widget.onBack,
                            ),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    widget.title,
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontWeight: FontWeight.w600,
                                    ),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                  Text(
                                    [
                                      if (widget.episode.isNotEmpty)
                                        widget.episode.startsWith('S')
                                            ? widget.episode
                                            : 'EP ${widget.episode}',
                                      if (widget.mode.isNotEmpty)
                                        widget.mode.toUpperCase(),
                                      if (widget.server != null &&
                                          widget.server!.isNotEmpty)
                                        widget.server!,
                                    ].join(' · '),
                                    style: const TextStyle(
                                      color: Colors.white70,
                                      fontSize: 12,
                                    ),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ],
                              ),
                            ),
                            IconButton(
                              icon: const Icon(
                                Icons.settings,
                                color: Colors.white,
                              ),
                              tooltip: 'Settings',
                              onPressed: _openSettings,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              Center(
                child: IgnorePointer(
                  ignoring: !_visible,
                  child: AnimatedOpacity(
                    opacity: _visible ? 1 : 0,
                    duration: const Duration(milliseconds: 200),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        _CircleBtn(
                          icon: Icons.replay_10,
                          onTap: () {
                            widget.player.seek(
                              _pos - const Duration(seconds: 10),
                            );
                            _poke();
                          },
                        ),
                        const SizedBox(width: 24),
                        _CircleBtn(
                          icon: _playing ? Icons.pause : Icons.play_arrow,
                          size: 64,
                          onTap: () {
                            widget.player.playOrPause();
                            _poke();
                          },
                        ),
                        const SizedBox(width: 24),
                        _CircleBtn(
                          icon: Icons.forward_10,
                          onTap: () {
                            widget.player.seek(
                              _pos + const Duration(seconds: 10),
                            );
                            _poke();
                          },
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              if (activeSkip != null)
                Positioned(
                  right: 16,
                  bottom: 110,
                  child: IgnorePointer(
                    ignoring: !_visible,
                    child: FilledButton(
                      onPressed: () {
                        widget.player.seek(
                          Duration(
                            milliseconds: (activeSkip.endTime * 1000).round(),
                          ),
                        );
                        _poke();
                      },
                      child: Text('Skip ${activeSkip.skipType.toUpperCase()}'),
                    ),
                  ),
                ),
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                child: IgnorePointer(
                  ignoring: !_visible,
                  child: AnimatedOpacity(
                    opacity: _visible ? 1 : 0,
                    duration: const Duration(milliseconds: 200),
                    child: SafeArea(
                      top: false,
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            SizedBox(
                              height: 24,
                              child: LayoutBuilder(
                                builder: (ctx, c) {
                                  final w = c.maxWidth;
                                  double x(Duration d) => durMs <= 0
                                      ? 0
                                      : (d.inMilliseconds / durMs * w).clamp(
                                          0.0,
                                          w,
                                        );
                                  return GestureDetector(
                                    behavior: HitTestBehavior.opaque,
                                    onHorizontalDragStart: (d) {
                                      setState(() {
                                        _scrubbing = true;
                                        _scrub = (d.localPosition.dx / w).clamp(
                                          0.0,
                                          1.0,
                                        );
                                      });
                                      _poke();
                                    },
                                    onHorizontalDragUpdate: (d) {
                                      setState(
                                        () => _scrub = (d.localPosition.dx / w)
                                            .clamp(0.0, 1.0),
                                      );
                                      _poke();
                                    },
                                    onHorizontalDragEnd: (_) {
                                      widget.player.seek(
                                        Duration(
                                          milliseconds: (_scrub * durMs)
                                              .round(),
                                        ),
                                      );
                                      setState(() => _scrubbing = false);
                                      _poke();
                                    },
                                    onTapDown: (d) {
                                      final p = (d.localPosition.dx / w).clamp(
                                        0.0,
                                        1.0,
                                      );
                                      widget.player.seek(
                                        Duration(
                                          milliseconds: (p * durMs).round(),
                                        ),
                                      );
                                      _poke();
                                    },
                                    child: Stack(
                                      alignment: Alignment.centerLeft,
                                      children: [
                                        Container(
                                          height: 4,
                                          decoration: BoxDecoration(
                                            color: Colors.white24,
                                            borderRadius: BorderRadius.circular(
                                              2,
                                            ),
                                          ),
                                        ),
                                        Container(
                                          width: x(
                                            Duration(milliseconds: bufMs),
                                          ),
                                          height: 4,
                                          decoration: BoxDecoration(
                                            color: Colors.white38,
                                            borderRadius: BorderRadius.circular(
                                              2,
                                            ),
                                          ),
                                        ),
                                        for (final s in widget.skips)
                                          if (durMs > 0)
                                            Positioned(
                                              left: x(
                                                Duration(
                                                  milliseconds:
                                                      (s.startTime * 1000)
                                                          .round(),
                                                ),
                                              ),
                                              width:
                                                  ((s.endTime - s.startTime) *
                                                          1000 /
                                                          durMs *
                                                          w)
                                                      .clamp(2.0, w),
                                              child: Container(
                                                height: 4,
                                                color: s.skipType == 'op'
                                                    ? Colors.cyanAccent
                                                          .withValues(
                                                            alpha: 0.8,
                                                          )
                                                    : Colors.amber.withValues(
                                                        alpha: 0.8,
                                                      ),
                                              ),
                                            ),
                                        Container(
                                          width: x(
                                            Duration(
                                              milliseconds: posMs.round(),
                                            ),
                                          ),
                                          height: 4,
                                          decoration: BoxDecoration(
                                            color: Theme.of(context)
                                                .colorScheme
                                                .primary,
                                            borderRadius: BorderRadius.circular(
                                              2,
                                            ),
                                          ),
                                        ),
                                        Positioned(
                                          left:
                                              (x(
                                                        Duration(
                                                          milliseconds: posMs
                                                              .round(),
                                                        ),
                                                      ) -
                                                      6)
                                                  .clamp(0.0, w - 12),
                                          child: Container(
                                            width: 12,
                                            height: 12,
                                            decoration: BoxDecoration(
                                              color: Theme.of(context)
                                                  .colorScheme
                                                  .primary,
                                              shape: BoxShape.circle,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  );
                                },
                              ),
                            ),
                            Row(
                              children: [
                                _iconBtn(
                                  icon: _playing
                                      ? Icons.pause
                                      : Icons.play_arrow,
                                  tooltip: _playing ? 'Pause' : 'Play',
                                  onPressed: () {
                                    widget.player.playOrPause();
                                    _poke();
                                  },
                                ),
                                _volumeControl(),
                                const SizedBox(width: 8),
                                Text(
                                  '${_fmt(Duration(milliseconds: posMs.round()))} / ${_fmt(_dur)}',
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 12,
                                  ),
                                ),
                                const Spacer(),
                                if (widget.showNext)
                                  _iconBtn(
                                    icon: Icons.skip_next,
                                    tooltip: 'Next',
                                    onPressed: widget.onNext,
                                  ),
                                _iconBtn(
                                  icon: Icons.subtitles,
                                  tooltip: 'Subtitles',
                                  active: hasSub,
                                  onPressed: () => _openSettings('subtitles'),
                                ),
                                _iconBtn(
                                  icon: Icons.settings,
                                  tooltip: 'Settings',
                                  onPressed: () => _openSettings('main'),
                                ),
                                _iconBtn(
                                  icon: widget.isFullscreen
                                      ? Icons.fullscreen_exit
                                      : Icons.fullscreen,
                                  tooltip: widget.isFullscreen
                                      ? 'Exit fullscreen'
                                      : 'Fullscreen',
                                  onPressed: widget.onToggleFullscreen,
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _iconBtn({
    required IconData icon,
    required String tooltip,
    required VoidCallback onPressed,
    bool active = true,
  }) {
    return IconButton(
      icon: Icon(icon, color: active ? Colors.white : Colors.white38),
      tooltip: tooltip,
      onPressed: () {
        _poke();
        onPressed();
      },
      style: ButtonStyle(
        overlayColor: WidgetStateProperty.resolveWith(
          (s) =>
              s.contains(WidgetState.hovered) || s.contains(WidgetState.pressed)
              ? Colors.white24
              : null,
        ),
        shape: WidgetStatePropertyAll(
          RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
        ),
      ),
    );
  }

  Widget _volumeControl() {
    final muted = _volume <= 0;
    final icon = muted
        ? Icons.volume_off
        : _volume < 50
        ? Icons.volume_down
        : Icons.volume_up;
    return MouseRegion(
      onEnter: (_) {
        _volumeHide?.cancel();
        if (!_volumeExpanded) setState(() => _volumeExpanded = true);
      },
      onExit: (_) {
        _volumeHide?.cancel();
        _volumeHide = Timer(const Duration(milliseconds: 300), () {
          if (mounted) setState(() => _volumeExpanded = false);
        });
      },
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _iconBtn(
            icon: icon,
            tooltip: muted ? 'Unmute' : 'Mute',
            onPressed: () {
              if (_volumeExpanded) {
                widget.player.setVolume(muted ? 100 : 0);
              } else {
                _pokeVolume();
              }
            },
          ),
          AnimatedContainer(
            duration: const Duration(milliseconds: 150),
            width: _volumeExpanded ? 88 : 0,
            height: 40,
            curve: Curves.easeOut,
            child: ClipRect(
              child: Align(
                alignment: Alignment.centerLeft,
                child: SizedBox(
                  width: 88,
                  height: 40,
                  child: SliderTheme(
                    data: SliderTheme.of(context).copyWith(
                      thumbShape: const RoundSliderThumbShape(
                        enabledThumbRadius: 6,
                      ),
                      overlayShape: const RoundSliderOverlayShape(
                        overlayRadius: 14,
                      ),
                      trackHeight: 4,
                      activeTrackColor: Colors.white,
                      inactiveTrackColor: Colors.white24,
                      thumbColor: Colors.white,
                    ),
                    child: Slider(
                      value: _volume.clamp(0, 100),
                      min: 0,
                      max: 100,
                      onChanged: (v) {
                        widget.player.setVolume(v);
                        _pokeVolume();
                        _poke();
                      },
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _SettingsSheet extends StatefulWidget {
  final DangoPlayerControls widget;
  final String initialView;
  const _SettingsSheet({required this.widget, this.initialView = 'main'});
  @override
  State<_SettingsSheet> createState() => _SettingsSheetState();
}

class _SettingsSheetState extends State<_SettingsSheet> {
  late String _view = widget.initialView;
  late String _quality;
  late VideoSource? _source;
  late bool _subsOff;
  late SubTrack? _activeSub;
  late SubtitleViewConfiguration _subConfig;
  late double _subPos;
  late double _speedBoost;

  DangoPlayerControls get w => widget.widget;

  @override
  void initState() {
    super.initState();
    final c = w;
    _quality = c.quality;
    _source = c.selectedSource;
    _subsOff = c.subsOff;
    _activeSub = c.activeSub;
    _subConfig = c.subtitleViewConfiguration;
    _subPos = c.subtitlePosition;
    _speedBoost = c.speedBoostRate;
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
        child: SizedBox(
          width: 520,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 40,
                height: 4,
                margin: const EdgeInsets.only(bottom: 12),
                decoration: BoxDecoration(
                  color: Colors.white24,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              if (_view != 'main')
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    onPressed: () => setState(() => _view = 'main'),
                    icon: const Icon(Icons.arrow_back),
                    label: const Text('Back'),
                  ),
                ),
              ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 420),
                child: SingleChildScrollView(child: _buildView()),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildView() => switch (_view) {
    'quality' => _qualityView(),
    'source' => _sourceView(),
    'subtitles' => _subtitles(),
    'style' => _style(),
    'speed' => _speed(),
    _ => _main(),
  };

  Widget _tile(String title, String value, String view) => ListTile(
    title: Text(title),
    trailing: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(value, style: const TextStyle(color: Colors.white70)),
        const Icon(Icons.chevron_right),
      ],
    ),
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
    hoverColor: Colors.white10,
    onTap: () => setState(() => _view = view),
  );

  Widget _main() => Column(
    children: [
      _tile('Quality', _quality == 'auto' ? 'Auto' : '${_quality}p', 'quality'),
      _tile('Source', _source?.sourceName ?? 'None', 'source'),
      _tile(
        'Subtitles',
        _subsOff ? 'Off' : (_activeSub?.label ?? _activeSub?.language ?? 'On'),
        'subtitles',
      ),
      _tile('Subtitle style', 'Customize', 'style'),
      _tile('Speed boost (hold)', '${_speedBoost}x', 'speed'),
    ],
  );

  Widget _option(
    String title,
    bool selected,
    VoidCallback onTap, {
    String? subtitle,
    Widget? leading,
  }) => ListTile(
    leading: leading,
    title: Text(title),
    subtitle: subtitle != null ? Text(subtitle) : null,
    trailing: selected
        ? Icon(Icons.check, color: Theme.of(context).colorScheme.primary)
        : null,
    selected: selected,
    selectedTileColor: Colors.white10,
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
    hoverColor: Colors.white10,
    onTap: onTap,
  );

  Widget _qualityView() => Column(
    children: [
      for (final q in w.qualities)
        _option(q == 'auto' ? 'Auto (best)' : '${q}p', _quality == q, () {
          w.onQuality(q);
          setState(() => _quality = q);
        }),
    ],
  );

  Widget _sourceView() => Column(
    children: [
      if (w.needsAuth)
        _option(
          'Provider authentication',
          false,
          () {
            Navigator.pop(context);
            w.onAuth();
          },
          subtitle: 'Set cookie / UA for this provider',
          leading: const Icon(Icons.vpn_key),
        ),
      for (final s in w.sources)
        _option(s.sourceName, s == _source, () {
          w.onSource(s);
          setState(() => _source = s);
        }),
      if (w.sources.isEmpty) const ListTile(title: Text('No sources')),
    ],
  );

  Widget _subtitles() => Column(
    children: [
      _option('Off', _subsOff, () {
        w.onSub(null);
        setState(() {
          _subsOff = true;
          _activeSub = null;
        });
      }),
      for (final s in w.subs)
        _option(
          s.label.isNotEmpty ? s.label : s.language,
          !_subsOff && _activeSub?.url == s.url,
          () {
            w.onSub(s);
            setState(() {
              _subsOff = false;
              _activeSub = s;
            });
          },
          subtitle: s.language.isNotEmpty && s.label.isNotEmpty
              ? s.language
              : null,
        ),
    ],
  );

  Widget _style() {
    final cfg = _subConfig;
    final style = cfg.style;
    const defStyle = TextStyle(
      height: 1.4,
      fontSize: 46,
      letterSpacing: 0,
      wordSpacing: 0,
      color: Color(0xffffffff),
      fontWeight: FontWeight.normal,
      backgroundColor: Color(0xaa000000),
    );
    const defCfg = SubtitleViewConfiguration(
      style: defStyle,
      textAlign: TextAlign.center,
      padding: EdgeInsets.fromLTRB(16, 0, 16, 24),
    );
    SubtitleViewConfiguration copy({TextStyle? style}) =>
        SubtitleViewConfiguration(
          visible: cfg.visible,
          style: style ?? cfg.style,
          textAlign: cfg.textAlign,
          textScaler: cfg.textScaler,
          padding: cfg.padding,
        );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Padding(
          padding: EdgeInsets.fromLTRB(16, 8, 16, 0),
          child: Text('Font size'),
        ),
        Slider(
          value: (style.fontSize ?? 46).clamp(24, 72),
          min: 24,
          max: 72,
          divisions: 24,
          label: '${(style.fontSize ?? 46).round()}',
          onChanged: (v) {
            final next = copy(style: style.copyWith(fontSize: v));
            w.onSubtitleConfig(next);
            setState(() => _subConfig = next);
          },
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 0),
          child: Text(
            'Subtitle position: ${(_subPos * 100).round()}% (${_subPos <= 0.05
                ? 'bottom'
                : _subPos >= 0.95
                ? 'top'
                : 'middle'})',
          ),
        ),
        Slider(
          value: _subPos.clamp(0.0, 1.0),
          min: 0.0,
          max: 1.0,
          divisions: 20,
          label: '${(_subPos * 100).round()}%',
          onChanged: (v) {
            w.onSubtitlePosition(v);
            setState(() => _subPos = v);
          },
        ),
        const Padding(
          padding: EdgeInsets.fromLTRB(16, 0, 16, 0),
          child: Text('Background opacity'),
        ),
        Slider(
          value: (style.backgroundColor?.a ?? 0.7).clamp(0, 1),
          min: 0,
          max: 1,
          divisions: 20,
          label: '${((style.backgroundColor?.a ?? 0.7) * 100).round()}%',
          onChanged: (v) {
            final next = copy(
              style: style.copyWith(
                backgroundColor: Colors.black.withValues(alpha: v),
              ),
            );
            w.onSubtitleConfig(next);
            setState(() => _subConfig = next);
          },
        ),
        SwitchListTile(
          title: const Text('Bold'),
          value: style.fontWeight == FontWeight.bold,
          onChanged: (v) {
            final next = copy(
              style: style.copyWith(
                fontWeight: v ? FontWeight.bold : FontWeight.normal,
              ),
            );
            w.onSubtitleConfig(next);
            setState(() => _subConfig = next);
          },
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
          child: Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
              onPressed: () {
                w.onSubtitleConfig(defCfg);
                w.onSubtitlePosition(0.1);
                setState(() {
                  _subConfig = defCfg;
                  _subPos = 0.1;
                });
              },
              child: const Text('Reset to default'),
            ),
          ),
        ),
      ],
    );
  }

  Widget _speed() => Column(
    children: [
      const ListTile(
        title: Text('Hold-press speed multiplier'),
        subtitle: Text(
          'Press and hold video to temporarily boost playback speed',
        ),
      ),
      for (final s in [2.0, 4.0, 8.0])
        _option('${s.toInt()}x', _speedBoost == s, () {
          w.onSpeedBoostRate(s);
          DangoApi.I.setPref('player.speedBoost', s.toString());
          setState(() => _speedBoost = s);
        }),
    ],
  );
}

class _CircleBtn extends StatelessWidget {
  final IconData icon;
  final VoidCallback onTap;
  final double size;
  const _CircleBtn({required this.icon, required this.onTap, this.size = 48});
  @override
  Widget build(BuildContext context) => InkResponse(
    onTap: onTap,
    radius: size * 0.7,
    child: Icon(icon, color: Colors.white, size: size),
  );
}

class FullscreenPlayerPage extends StatelessWidget {
  final DangoPlayerControls Function(bool isFullscreen, VoidCallback onToggle)
  builder;
  const FullscreenPlayerPage({super.key, required this.builder});
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      body: builder(true, () => Navigator.of(context).pop()),
    );
  }
}
