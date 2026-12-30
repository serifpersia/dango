import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart' show kPrimaryButton;
import 'package:flutter/services.dart';
import 'package:fvp/fvp.dart' show FVPControllerExtensions;
import 'package:material_ui/material_ui.dart';
import 'package:video_player/video_player.dart';

import '../../core/api.dart';
import '../../core/breakpoints.dart';
import '../../core/format.dart';
import '../../core/models.dart';
import 'subtitle_overlay.dart';

class SubtitleStyleConfig {
  final double fontSize;
  final FontWeight fontWeight;
  final double bgAlpha;
  const SubtitleStyleConfig({
    this.fontSize = 46,
    this.fontWeight = FontWeight.normal,
    this.bgAlpha = 0.67,
  });
  Map<String, dynamic> toMap() => {
    'fontSize': fontSize,
    'fontWeight': fontWeight == FontWeight.bold ? 'bold' : 'normal',
    'bgAlpha': bgAlpha,
  };
  String toJson() => jsonEncode(toMap());
  static SubtitleStyleConfig fromJson(String? raw) {
    if (raw == null || raw.isEmpty) return const SubtitleStyleConfig();
    try {
      final m = jsonDecode(raw) as Map<String, dynamic>;
      return SubtitleStyleConfig(
        fontSize: (m['fontSize'] as num?)?.toDouble() ?? 46,
        fontWeight: m['fontWeight'] == 'bold'
            ? FontWeight.bold
            : FontWeight.normal,
        bgAlpha: ((m['bgAlpha'] as num?)?.toDouble() ?? 0.67).clamp(0.0, 1.0),
      );
    } catch (_) {
      return const SubtitleStyleConfig();
    }
  }

  SubtitleStyleConfig copyWith({
    double? fontSize,
    FontWeight? fontWeight,
    double? bgAlpha,
  }) => SubtitleStyleConfig(
    fontSize: fontSize ?? this.fontSize,
    fontWeight: fontWeight ?? this.fontWeight,
    bgAlpha: bgAlpha ?? this.bgAlpha,
  );
  TextStyle get textStyle => TextStyle(
    height: 1.4,
    fontSize: fontSize,
    letterSpacing: 0,
    wordSpacing: 0,
    color: Colors.white,
    fontWeight: fontWeight,
    backgroundColor: Colors.black.withValues(alpha: bgAlpha),
    shadows: const [Shadow(blurRadius: 2, color: Colors.black)],
  );
}

class AudioTrackOption {
  final int index;
  final String label;
  final String language;

  const AudioTrackOption(this.index, this.label, {this.language = ''});
}

bool isEdgeRevealSwipe(Offset start, Offset pos, double width) {
  if (width <= 0) return false;
  final d = pos - start;
  if (d.dx.abs() < 48 || d.dx.abs() < d.dy.abs() * 1.5) return false;
  return (start.dx <= width * 0.35 && d.dx > 0) ||
      (start.dx >= width * 0.65 && d.dx < 0);
}

class DangoPlayerControls extends StatefulWidget {
  final VideoPlayerController? controller;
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
  final List<AudioTrackOption> audioTracks;
  final int? activeAudio;
  final ValueChanged<int>? onAudio;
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
  final SubtitleStyleConfig subtitleConfig;
  final ValueChanged<SubtitleStyleConfig> onSubtitleConfig;
  final double subtitlePosition;
  final ValueChanged<double> onSubtitlePosition;
  final int subtitleDelayMs;
  final ValueChanged<int> onSubtitleDelayMs;
  final String? subtitleReferer;
  final Future<List<OpenSubLanguage>> Function()? fetchOpenSubLanguages;
  final Future<List<OpenSubFile>> Function(String langId)? fetchOpenSubFiles;

  const DangoPlayerControls({
    super.key,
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
    this.audioTracks = const [],
    this.activeAudio,
    this.onAudio,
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
    required this.subtitleConfig,
    required this.onSubtitleConfig,
    required this.subtitlePosition,
    required this.onSubtitlePosition,
    required this.subtitleDelayMs,
    required this.onSubtitleDelayMs,
    this.subtitleReferer,
    this.fetchOpenSubLanguages,
    this.fetchOpenSubFiles,
  });

  @override
  State<DangoPlayerControls> createState() => _DangoPlayerControlsState();
}

class _DangoPlayerControlsState extends State<DangoPlayerControls> {
  bool _visible = true;
  bool _hoverHold = false;
  Timer? _hide;
  Timer? _speedHoldTimer;
  Timer? _spaceTimer;
  bool _spaceHeld = false;
  bool _spaceBoosted = false;
  bool _speedBoosting = false;
  double _baseRate = 1.0;
  bool _scrubbing = false;
  bool _seekHover = false;
  double _scrub = 0;
  double? _seekHoverX;
  int? _holdPointer;
  Offset? _holdStart;
  Duration? _downAt;
  bool _holdBoosting = false;
  bool _suppressTap = false;
  bool _nearCenter = false;
  int? _edgePointer;
  Offset? _edgeStart;
  bool _edgeSwiped = false;
  Timer? _seekChainTimer;
  Timer? _seekFlashTimer;
  Timer? _seekToggleTimer;
  int _seekSide = 0;
  int _seekStreak = 0;
  int _seekTotal = 0;
  Duration? _seekPending;
  bool _seekFlashOn = false;
  Future<void> _seekOp = Future.value();
  double _volume = 1.0;
  double _lastVolume = 1.0;
  bool _volumeExpanded = false;
  bool _volumeHover = false;
  Timer? _volumeHide;
  final FocusNode _focus = FocusNode();
  VideoPlayerController? _attached;
  ui.Image? _freezeImage;
  bool _freezeActive = false;
  Timer? _freezeTimer;
  int _freezeGen = 0;
  bool _wasPlaying = false;

  VideoPlayerController? get c => widget.controller;
  VideoPlayerValue? get v => c?.value;

  @override
  void initState() {
    super.initState();
    _attach();
    _poke();
    _restoreVolume();
  }

  @override
  void didUpdateWidget(covariant DangoPlayerControls oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) _attach();
  }

  void _attach() {
    if (_attached == widget.controller) return;
    _attached?.removeListener(_onTick);
    _attached = widget.controller;
    _attached?.addListener(_onTick);
    _wasPlaying = _attached?.value.isPlaying ?? false;
    _resetSeekChain();
    _seekOp = Future.value();
    _unfreeze();
    if (_attached != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _attached?.setVolume(_volume);
      });
    }
  }

  void _onTick() {
    if (!mounted) return;
    final playing = c?.value.isPlaying ?? false;
    if (Platform.isAndroid && c != null) {
      if (_wasPlaying && !playing) {
        _freezeNow(autoHide: false);
      } else if (!_wasPlaying && playing) {
        _unfreeze();
      }
    }
    if (_wasPlaying && !playing && _speedBoosting) _stopSpeedBoost();
    _wasPlaying = playing;
    if (!_scrubbing) setState(() {});
  }

  Future<void> _captureFreeze() async {
    final ctl = c;
    final gen = _freezeGen;
    if (!Platform.isAndroid || ctl == null || !ctl.value.isInitialized) return;
    final src = ctl.value.size;
    if (src.width <= 0 || src.height <= 0) return;
    const width = 720;
    final height = (width * src.height / src.width).round().clamp(1, 5000);
    try {
      final bytes = await ctl.snapshot(width: width, height: height);
      if (bytes == null || !mounted) return;
      final image = await _rgbaToImage(bytes, width, height);
      if (image == null || !mounted || gen != _freezeGen || ctl != c) {
        image?.dispose();
        return;
      }
      final old = _freezeImage;
      setState(() {
        _freezeImage = image;
        _freezeActive = true;
      });
      if (old != null) {
        WidgetsBinding.instance.addPostFrameCallback((_) => old.dispose());
      }
    } catch (_) {}
  }

  Future<ui.Image?> _rgbaToImage(Uint8List bytes, int width, int height) {
    final done = Completer<ui.Image?>();
    ui.decodeImageFromPixels(
      bytes,
      width,
      height,
      ui.PixelFormat.rgba8888,
      done.complete,
    );
    return done.future;
  }

  Future<void> _freezeNow({bool autoHide = true}) async {
    if (!_freezeActive) await _captureFreeze();
    if (!_freezeActive) return;
    _freezeTimer?.cancel();
    if (autoHide) {
      _freezeTimer = Timer(const Duration(milliseconds: 700), () {
        if (c?.value.isPlaying ?? false) _unfreeze();
      });
    }
  }

  void _unfreeze() {
    _freezeGen++;
    _freezeTimer?.cancel();
    final image = _freezeImage;
    if (!_freezeActive && image == null) return;
    if (mounted) {
      setState(() {
        _freezeActive = false;
        _freezeImage = null;
      });
    } else {
      _freezeActive = false;
      _freezeImage = null;
    }
    image?.dispose();
  }

  Future<void> _seekTo(Duration to) async {
    final ctl = c;
    if (ctl == null) return;
    final wasPlaying = ctl.value.isPlaying;
    if (Platform.isAndroid) await _freezeNow(autoHide: wasPlaying);
    await ctl.seekTo(to);
    if (Platform.isAndroid && !wasPlaying) {
      await Future<void>.delayed(const Duration(milliseconds: 400));
      await _captureFreeze();
    }
  }

  @override
  void dispose() {
    _hide?.cancel();
    _speedHoldTimer?.cancel();
    _spaceTimer?.cancel();
    _volumeHide?.cancel();
    _seekChainTimer?.cancel();
    _seekFlashTimer?.cancel();
    _seekToggleTimer?.cancel();
    _freezeTimer?.cancel();
    _freezeImage?.dispose();
    _attached?.removeListener(_onTick);
    _focus.dispose();
    super.dispose();
  }

  Future<void> _restoreVolume() async {
    final raw = await DangoApi.I.getPref('player.volume');
    final v = double.tryParse(raw ?? '');
    if (v != null) {
      _volume = (v > 1 ? v / 100 : v).clamp(0.0, 1.0);
      if (_volume > 0) _lastVolume = _volume;
      c?.setVolume(_volume);
      if (mounted) setState(() {});
    }
  }

  void _poke() {
    _hide?.cancel();
    if (!_visible && mounted) setState(() => _visible = true);
    if (_hoverHold) return;
    _hide = Timer(const Duration(milliseconds: 3500), () {
      if (mounted && (v?.isPlaying ?? false) && !_scrubbing) {
        setState(() => _visible = false);
      }
    });
  }

  void _setHoverHold(bool hold) {
    _hoverHold = hold;
    if (hold) {
      _hide?.cancel();
      _hide = null;
    } else {
      _poke();
    }
  }

  Widget _holdOnHover(Widget child) => MouseRegion(
    onEnter: (_) => _setHoverHold(true),
    onExit: (_) => _setHoverHold(false),
    child: child,
  );

  void _toggle() {
    if (_visible) {
      _hide?.cancel();
      setState(() => _visible = false);
    } else {
      _poke();
    }
  }

  void _pokeVolume() {
    _volumeHide?.cancel();
    if (!_volumeExpanded && mounted) setState(() => _volumeExpanded = true);
    if (_volumeHover) return;
    _volumeHide = Timer(const Duration(seconds: 2), () {
      if (mounted) setState(() => _volumeExpanded = false);
    });
  }

  bool _startSpeedBoost() {
    final ctl = c;
    if (_speedBoosting || ctl == null || !ctl.value.isPlaying) return false;
    _baseRate = ctl.value.playbackSpeed;
    _speedBoosting = true;
    ctl.setPlaybackSpeed(widget.speedBoostRate);
    return true;
  }

  void _stopSpeedBoost() {
    _speedHoldTimer?.cancel();
    _speedHoldTimer = null;
    if (!_speedBoosting) return;
    _speedBoosting = false;
    c?.setPlaybackSpeed(_baseRate);
  }

  void _onPointerDown(PointerDownEvent e) {
    _suppressTap = false;
    if (c?.value.isInitialized != true) return;
    if ((e.buttons & kPrimaryButton) == 0) return;
    if (_holdPointer != null) return;
    _holdPointer = e.pointer;
    _holdStart = e.position;
    _downAt = e.timeStamp;
    _edgePointer = e.pointer;
    _edgeStart = e.position;
    _edgeSwiped = false;
    _speedHoldTimer?.cancel();
    _speedHoldTimer = Timer(const Duration(milliseconds: 250), () {
      if (!mounted || _holdPointer == null) return;
      _holdBoosting = true;
      _suppressTap = true;
      _startSpeedBoost();
    });
  }

  void _onPointerMove(PointerMoveEvent e) {
    if (e.pointer == _edgePointer) _checkEdgeSwipe(e.position);
    if (e.pointer != _holdPointer) return;
    final start = _holdStart;
    if (start != null && (e.position - start).distance > 20) _endHold();
  }

  void _checkEdgeSwipe(Offset pos) {
    if (_edgeSwiped) return;
    final start = _edgeStart;
    final box = context.findRenderObject() as RenderBox?;
    if (start == null || box == null || !box.hasSize) return;
    if (!isEdgeRevealSwipe(start, pos, box.size.width)) return;
    _edgeSwiped = true;
    _suppressTap = true;
    _endHold();
    if (!mounted) return;
    setState(() => _nearCenter = true);
    _poke();
  }

  void _clearEdgeSwipe(int pointer) {
    if (pointer != _edgePointer) return;
    _edgePointer = null;
    _edgeStart = null;
    _edgeSwiped = false;
  }

  void _onPointerUp(PointerUpEvent e) {
    _clearEdgeSwipe(e.pointer);
    if (e.pointer != _holdPointer) return;
    final downAt = _downAt;
    final start = _holdStart;
    final isTap =
        !_holdBoosting &&
        downAt != null &&
        start != null &&
        e.timeStamp - downAt <= const Duration(milliseconds: 300) &&
        (e.position - start).distance <= 20;
    _endHold();
    if (isTap) _handleSideTap(e.position);
  }

  void _onPointerCancel(PointerCancelEvent e) {
    _clearEdgeSwipe(e.pointer);
    if (e.pointer == _holdPointer) _endHold();
  }

  void _endHold() {
    _speedHoldTimer?.cancel();
    _speedHoldTimer = null;
    _holdPointer = null;
    _holdStart = null;
    _downAt = null;
    if (_holdBoosting) {
      _holdBoosting = false;
      _stopSpeedBoost();
    }
  }

  void _resetSeekChain() {
    _seekChainTimer?.cancel();
    _seekChainTimer = null;
    _seekToggleTimer?.cancel();
    _seekToggleTimer = null;
    _seekFlashTimer?.cancel();
    _seekFlashTimer = null;
    _seekSide = 0;
    _seekStreak = 0;
    _seekTotal = 0;
    _seekPending = null;
    _seekFlashOn = false;
  }

  void _handleSideTap(Offset globalPos) {
    final ctl = c;
    if (ctl == null || !ctl.value.isInitialized || _scrubbing) return;
    final box = context.findRenderObject() as RenderBox?;
    if (box == null || !box.hasSize) return;
    final w = box.size.width;
    if (w <= 0) return;
    final dx = box.globalToLocal(globalPos).dx;
    final side = dx < w * 0.35
        ? -1
        : dx > w * 0.65
        ? 1
        : 0;
    if (side == 0) return;
    _suppressTap = true;
    _seekToggleTimer?.cancel();
    _seekToggleTimer = null;
    if (side != _seekSide) {
      _seekStreak = 0;
      _seekTotal = 0;
      _seekPending = null;
      _seekSide = side;
    }
    _seekStreak++;
    _seekChainTimer?.cancel();
    _seekChainTimer = Timer(const Duration(milliseconds: 650), _resetSeekChain);
    if (_seekStreak == 1) {
      _seekToggleTimer = Timer(const Duration(milliseconds: 300), () {
        if (mounted) _toggle();
      });
      return;
    }
    final amount = (5 * (1 + (_seekStreak - 2) ~/ 2)).clamp(5, 15);
    final nextTotal = (_seekTotal + side * amount).clamp(-60, 60).toInt();
    final step = (nextTotal - _seekTotal).abs();
    _seekTotal = nextTotal;
    if (step > 0) {
      final base = _seekPending ?? ctl.value.position;
      final target = Duration(
        milliseconds: (base.inMilliseconds + side * step * 1000).clamp(
          0,
          ctl.value.duration.inMilliseconds,
        ),
      );
      _seekPending = target;
      _seekOp = _seekOp.then((_) => _seekTo(target)).catchError((_) {});
    }
    setState(() => _seekFlashOn = true);
    _seekFlashTimer?.cancel();
    _seekFlashTimer = Timer(const Duration(milliseconds: 400), () {
      if (mounted) setState(() => _seekFlashOn = false);
    });
  }

  Widget _seekFlashPanel(int side) {
    final active = _seekSide == side && _seekTotal != 0;
    return IgnorePointer(
      child: AnimatedOpacity(
        opacity: active && _seekFlashOn ? 1 : 0,
        duration: const Duration(milliseconds: 250),
        curve: Curves.easeOut,
        child: Container(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: side < 0 ? Alignment.centerLeft : Alignment.centerRight,
              end: side < 0 ? Alignment.centerRight : Alignment.centerLeft,
              colors: const [Colors.black54, Colors.transparent],
            ),
          ),
          child: Center(
            child: TweenAnimationBuilder<double>(
              key: ValueKey(_seekTotal),
              tween: Tween(begin: 0.75, end: 1),
              duration: const Duration(milliseconds: 150),
              curve: Curves.easeOut,
              builder: (ctx, t, child) =>
                  Transform.scale(scale: t, child: child),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    side < 0 ? Icons.fast_rewind : Icons.fast_forward,
                    size: 48,
                    color: Colors.white,
                  ),
                  const SizedBox(height: 6),
                  Text(
                    _seekTotal > 0 ? '+${_seekTotal}s' : '${_seekTotal}s',
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 20,
                      fontWeight: FontWeight.bold,
                      shadows: [Shadow(blurRadius: 6, color: Colors.black)],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  String _fmt(Duration d) => formatDuration(d.inSeconds);

  Widget _metaPill(String text, {IconData? icon}) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
    decoration: BoxDecoration(
      color: Colors.black.withValues(alpha: 0.18),
      borderRadius: BorderRadius.circular(6),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (icon != null) ...[
          Icon(icon, size: 12, color: Colors.white),
          const SizedBox(width: 4),
        ],
        Flexible(
          child: Text(
            text,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 12,
              fontWeight: FontWeight.w700,
              shadows: [Shadow(blurRadius: 3, color: Colors.black87)],
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ],
    ),
  );

  SkipInterval? get _activeSkip {
    final s = (v?.position.inMilliseconds ?? 0) / 1000;
    for (final i in widget.skips) {
      if (s >= i.startTime && s < i.endTime) return i;
    }
    return null;
  }

  KeyEventResult _onSpace(KeyEvent e, VideoPlayerController ctl) {
    if (e is KeyDownEvent) {
      _poke();
      _spaceHeld = true;
      _spaceBoosted = false;
      _spaceTimer?.cancel();
      _spaceTimer = Timer(const Duration(milliseconds: 500), () {
        if (!mounted || !_spaceHeld) return;
        if (_startSpeedBoost()) _spaceBoosted = true;
      });
      return KeyEventResult.handled;
    }
    if (e is KeyRepeatEvent) return KeyEventResult.handled;
    _spaceHeld = false;
    _spaceTimer?.cancel();
    _spaceTimer = null;
    if (_spaceBoosted) {
      _spaceBoosted = false;
      _stopSpeedBoost();
    } else {
      ctl.value.isPlaying ? ctl.pause() : ctl.play();
    }
    _poke();
    return KeyEventResult.handled;
  }

  KeyEventResult _onKey(FocusNode _, KeyEvent e) {
    final k = e.logicalKey;
    final ctl = c;
    if (ctl == null) return KeyEventResult.ignored;
    if (k == LogicalKeyboardKey.space) return _onSpace(e, ctl);
    if (e is! KeyDownEvent && e is! KeyRepeatEvent) {
      return KeyEventResult.ignored;
    }
    _poke();
    if (k == LogicalKeyboardKey.keyK && e is KeyDownEvent) {
      ctl.value.isPlaying ? ctl.pause() : ctl.play();
      return KeyEventResult.handled;
    }
    if (k == LogicalKeyboardKey.arrowLeft || k == LogicalKeyboardKey.keyJ) {
      _seekTo(ctl.value.position - const Duration(seconds: 10));
      return KeyEventResult.handled;
    }
    if (k == LogicalKeyboardKey.arrowRight || k == LogicalKeyboardKey.keyL) {
      _seekTo(ctl.value.position + const Duration(seconds: 10));
      return KeyEventResult.handled;
    }
    if (k == LogicalKeyboardKey.arrowUp) {
      _setVolume((_volume + 0.05).clamp(0.0, 1.0));
      return KeyEventResult.handled;
    }
    if (k == LogicalKeyboardKey.arrowDown) {
      _setVolume((_volume - 0.05).clamp(0.0, 1.0));
      return KeyEventResult.handled;
    }
    if (k == LogicalKeyboardKey.keyM) {
      _setVolume(_volume > 0 ? 0 : _lastVolume);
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
    if (k == LogicalKeyboardKey.escape) {
      if (widget.isFullscreen) {
        widget.onToggleFullscreen();
      } else {
        widget.onBack();
      }
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  void _setVolume(double v) {
    final next = v.clamp(0.0, 1.0);
    setState(() {
      _volume = next;
      if (next > 0) _lastVolume = next;
    });
    c?.setVolume(_volume);
    DangoApi.I.setPref('player.volume', _volume.toString());
    _pokeVolume();
    _poke();
  }

  Future<void> _openSettings([String view = 'main']) async {
    _hide?.cancel();
    final width = MediaQuery.sizeOf(context).width;
    await showGeneralDialog<void>(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'Close settings',
      barrierColor: Colors.black54,
      transitionDuration: const Duration(milliseconds: 200),
      pageBuilder: (ctx, _, _) => Align(
        alignment: Alignment.centerRight,
        child: SafeArea(
          child: SizedBox(
            width: width < Breakpoints.phone ? width : Breakpoints.phone,
            height: double.infinity,
            child: Material(
              color: Theme.of(context).colorScheme.surfaceContainerHigh,
              elevation: 8,
              child: _SettingsSheet(widget: widget, initialView: view),
            ),
          ),
        ),
      ),
      transitionBuilder: (ctx, animation, _, child) => SlideTransition(
        position: Tween<Offset>(begin: const Offset(1, 0), end: Offset.zero)
            .animate(
              CurvedAnimation(parent: animation, curve: Curves.easeOutCubic),
            ),
        child: child,
      ),
    );
    if (mounted) _poke();
  }

  @override
  Widget build(BuildContext context) {
    final val = v;
    final durMs = val?.duration.inMilliseconds ?? 0;
    final posMs =
        (_scrubbing
                ? _scrub * durMs
                : (val?.position.inMilliseconds ?? 0).toDouble())
            .clamp(0.0, durMs > 0 ? durMs.toDouble() : 0.0);
    final bufMs =
        (val?.buffered.isNotEmpty == true
                ? val!.buffered.last.end.inMilliseconds
                : 0)
            .clamp(0, durMs > 0 ? durMs : 0);
    final showCenterPlay =
        _visible &&
        _nearCenter &&
        val?.isInitialized == true &&
        val?.isBuffering != true &&
        durMs > 0;
    final activeSkip = _activeSkip;
    final hasSub = !widget.subsOff && widget.activeSub != null;
    final portraitMobile =
        !widget.isFullscreen &&
        (Platform.isAndroid || Platform.isIOS) &&
        MediaQuery.of(context).size.height > MediaQuery.of(context).size.width;
    return MouseRegion(
      cursor: !_visible && widget.isFullscreen
          ? SystemMouseCursors.none
          : SystemMouseCursors.basic,
      onHover: (e) {
        _poke();
        final box = context.findRenderObject() as RenderBox?;
        if (box == null || !box.hasSize || box.size.isEmpty) return;
        final p = box.globalToLocal(e.position);
        final x = p.dx / box.size.width;
        final y = p.dy / box.size.height;
        final near = x >= 0.35 && x <= 0.65 && y >= 0.25 && y <= 0.75;
        if (near != _nearCenter) setState(() => _nearCenter = near);
      },
      onExit: (_) {
        if (_nearCenter) setState(() => _nearCenter = false);
      },
      child: Focus(
        focusNode: _focus,
        autofocus: true,
        onKeyEvent: _onKey,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () {
            _focus.requestFocus();
            if (_suppressTap) return;
            _toggle();
          },
          child: Stack(
            children: [
              Positioned(
                left: 0,
                right: 0,
                top: 0,
                bottom: portraitMobile ? 132 : 0,
                child: Listener(
                  behavior: HitTestBehavior.translucent,
                  onPointerDown: _onPointerDown,
                  onPointerMove: _onPointerMove,
                  onPointerUp: _onPointerUp,
                  onPointerCancel: _onPointerCancel,
                  child: c != null && c!.value.isInitialized
                      ? Center(
                          child: AspectRatio(
                            aspectRatio: c!.value.aspectRatio == 0
                                ? 16 / 9
                                : c!.value.aspectRatio,
                            child: Stack(
                              fit: StackFit.expand,
                              children: [
                                VideoPlayer(c!),
                                if (_freezeActive && _freezeImage != null)
                                  Positioned.fill(
                                    child: RawImage(
                                      image: _freezeImage,
                                      fit: BoxFit.contain,
                                    ),
                                  ),
                                SubtitleOverlay(
                                  controller: c,
                                  track: widget.activeSub,
                                  referer: widget.subtitleReferer,
                                  visible: hasSub,
                                  config: widget.subtitleConfig,
                                  position: widget.subtitlePosition,
                                  delayMs: widget.subtitleDelayMs,
                                ),
                              ],
                            ),
                          ),
                        )
                      : const SizedBox.shrink(),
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
              if (val?.isBuffering == true)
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
              Center(
                child: IgnorePointer(
                  ignoring: !showCenterPlay,
                  child: ExcludeFocus(
                    excluding: !showCenterPlay,
                    child: AnimatedOpacity(
                      opacity: showCenterPlay ? 1 : 0,
                      duration: const Duration(milliseconds: 180),
                      curve: Curves.easeOut,
                      child: Listener(
                        behavior: HitTestBehavior.translucent,
                        onPointerDown: _onPointerDown,
                        onPointerMove: _onPointerMove,
                        onPointerUp: _onPointerUp,
                        onPointerCancel: _onPointerCancel,
                        child: _CircleBtn(
                          icon: val?.isPlaying == true
                              ? Icons.pause
                              : Icons.play_arrow,
                          label: val?.isPlaying == true ? 'Pause' : 'Play',
                          size: 64,
                          onTap: () {
                            if (_suppressTap) return;
                            _suppressTap = true;
                            val?.isPlaying == true ? c?.pause() : c?.play();
                            _poke();
                          },
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              if (_speedBoosting)
                Positioned(
                  top: MediaQuery.paddingOf(context).top + 60,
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
              if (_seekTotal != 0)
                Positioned.fill(
                  child: Row(
                    children: [
                      Expanded(flex: 35, child: _seekFlashPanel(-1)),
                      const Expanded(flex: 30, child: SizedBox.shrink()),
                      Expanded(flex: 35, child: _seekFlashPanel(1)),
                    ],
                  ),
                ),
              Positioned(
                top: 0,
                left: 0,
                right: 0,
                child: _holdOnHover(
                  IgnorePointer(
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
                              _HoverIconButton(
                                icon: Icons.arrow_back,
                                tooltip: 'Back',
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
                                    if (widget.episode.isNotEmpty ||
                                        widget.mode.isNotEmpty ||
                                        (widget.server?.isNotEmpty ?? false))
                                      Padding(
                                        padding: const EdgeInsets.only(top: 2),
                                        child: Wrap(
                                          spacing: 6,
                                          runSpacing: 4,
                                          children: [
                                            if (widget.episode.isNotEmpty)
                                              _metaPill(
                                                widget.episode.startsWith('S')
                                                    ? widget.episode
                                                    : 'EP ${widget.episode}',
                                              ),
                                            if (widget.mode.isNotEmpty)
                                              _metaPill(
                                                widget.mode.toUpperCase(),
                                              ),
                                            if (widget.server?.isNotEmpty ??
                                                false)
                                              _metaPill(
                                                widget.server!,
                                                icon: Icons.dns,
                                              ),
                                          ],
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                child: _holdOnHover(
                  IgnorePointer(
                    ignoring: !_visible,
                    child: AnimatedOpacity(
                      opacity: _visible ? 1 : 0,
                      duration: const Duration(milliseconds: 200),
                      child: SafeArea(
                        top: false,
                        bottom: true,
                        minimum: const EdgeInsets.only(bottom: 8),
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(12, 0, 12, 0),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              if (activeSkip != null)
                                Align(
                                  alignment: Alignment.centerRight,
                                  child: Padding(
                                    padding: const EdgeInsets.only(bottom: 6),
                                    child: FilledButton(
                                      onPressed: () {
                                        _seekTo(
                                          Duration(
                                            milliseconds:
                                                (activeSkip.endTime * 1000)
                                                    .round(),
                                          ),
                                        );
                                        _poke();
                                      },
                                      child: Text(
                                        'Skip ${activeSkip.skipType.toUpperCase()}',
                                      ),
                                    ),
                                  ),
                                ),
                              MouseRegion(
                                onEnter: (_) =>
                                    setState(() => _seekHover = true),
                                onExit: (_) =>
                                    setState(() => _seekHover = false),
                                child: SizedBox(
                                  height: 32,
                                  child: LayoutBuilder(
                                    builder: (ctx, cons) {
                                      final w = cons.maxWidth;
                                      final scheme = Theme.of(context)
                                          .colorScheme;
                                      final active = _seekHover || _scrubbing;
                                      final h = active ? 6.0 : 4.0;
                                      double x(Duration d) => durMs <= 0
                                          ? 0
                                          : (d.inMilliseconds / durMs * w)
                                                .clamp(0.0, w);
                                      final thumbX = x(
                                        Duration(milliseconds: posMs.round()),
                                      );
                                      return Semantics(
                                        slider: true,
                                        label: 'Seek',
                                        value: _fmt(
                                          Duration(milliseconds: posMs.round()),
                                        ),
                                        child: MouseRegion(
                                          onHover: (e) => setState(
                                            () => _seekHoverX = e
                                                .localPosition
                                                .dx
                                                .clamp(0.0, w),
                                          ),
                                          onExit: (_) => setState(
                                            () => _seekHoverX = null,
                                          ),
                                          child: GestureDetector(
                                            behavior: HitTestBehavior.opaque,
                                            onHorizontalDragStart: (d) {
                                              setState(() {
                                                _scrubbing = true;
                                                _scrub =
                                                    (d.localPosition.dx / w)
                                                        .clamp(0.0, 1.0);
                                              });
                                              _poke();
                                            },
                                            onHorizontalDragUpdate: (d) {
                                              setState(
                                                () => _scrub =
                                                    (d.localPosition.dx / w)
                                                        .clamp(0.0, 1.0),
                                              );
                                              _poke();
                                            },
                                            onHorizontalDragEnd: (_) {
                                              _seekTo(
                                                Duration(
                                                  milliseconds: (_scrub * durMs)
                                                      .round(),
                                                ),
                                              );
                                              setState(
                                                () => _scrubbing = false,
                                              );
                                              _poke();
                                            },
                                            onTapUp: (d) {
                                              final p = (d.localPosition.dx / w)
                                                  .clamp(0.0, 1.0);
                                              _seekTo(
                                                Duration(
                                                  milliseconds: (p * durMs)
                                                      .round(),
                                                ),
                                              );
                                              _poke();
                                            },
                                            child: Stack(
                                              alignment: Alignment.centerLeft,
                                              clipBehavior: Clip.none,
                                              children: [
                                                Container(
                                                  height: h,
                                                  decoration: BoxDecoration(
                                                    color: Colors.white24,
                                                    borderRadius:
                                                        BorderRadius.circular(
                                                          3,
                                                        ),
                                                  ),
                                                ),
                                                Container(
                                                  width: x(
                                                    Duration(
                                                      milliseconds: bufMs,
                                                    ),
                                                  ),
                                                  height: h,
                                                  decoration: BoxDecoration(
                                                    color: Colors.white38,
                                                    borderRadius:
                                                        BorderRadius.circular(
                                                          3,
                                                        ),
                                                  ),
                                                ),
                                                Container(
                                                  width: thumbX,
                                                  height: h,
                                                  decoration: BoxDecoration(
                                                    gradient: LinearGradient(
                                                      colors: [
                                                        scheme.primary,
                                                        Color.lerp(
                                                          scheme.primary,
                                                          Colors.white,
                                                          0.35,
                                                        )!,
                                                      ],
                                                    ),
                                                    boxShadow: [
                                                      BoxShadow(
                                                        color: scheme.primary
                                                            .withValues(
                                                              alpha: 0.5,
                                                            ),
                                                        blurRadius: 12,
                                                      ),
                                                    ],
                                                    borderRadius:
                                                        BorderRadius.circular(
                                                          3,
                                                        ),
                                                  ),
                                                ),
                                                Positioned(
                                                  left: (thumbX - 7).clamp(
                                                    0.0,
                                                    w - 14,
                                                  ),
                                                  child: AnimatedScale(
                                                    scale: active ? 1 : 0,
                                                    duration: const Duration(
                                                      milliseconds: 150,
                                                    ),
                                                    curve: Curves.easeOutBack,
                                                    child: Container(
                                                      width: 14,
                                                      height: 14,
                                                      decoration: BoxDecoration(
                                                        color: Colors.white,
                                                        shape: BoxShape.circle,
                                                        boxShadow: const [
                                                          BoxShadow(
                                                            color:
                                                                Colors.black54,
                                                            blurRadius: 6,
                                                          ),
                                                        ],
                                                      ),
                                                    ),
                                                  ),
                                                ),
                                                if (_seekHoverX != null ||
                                                    _scrubbing)
                                                  Positioned(
                                                    left:
                                                        (((_seekHoverX ??
                                                                    _scrub *
                                                                        w)) -
                                                                34)
                                                            .clamp(0.0, w - 68),
                                                    bottom: 32,
                                                    child: IgnorePointer(
                                                      child: Container(
                                                        width: 68,
                                                        padding:
                                                            const EdgeInsets.symmetric(
                                                              vertical: 3,
                                                            ),
                                                        alignment:
                                                            Alignment.center,
                                                        decoration: BoxDecoration(
                                                          color: Colors.black87,
                                                          borderRadius:
                                                              BorderRadius.circular(
                                                                6,
                                                              ),
                                                        ),
                                                        child: Text(
                                                          formatDuration(
                                                            w <= 0
                                                                ? 0
                                                                : (((_seekHoverX ?? _scrub * w) /
                                                                              w) *
                                                                          durMs /
                                                                          1000)
                                                                      .round(),
                                                          ),
                                                          style:
                                                              const TextStyle(
                                                                color: Colors
                                                                    .white,
                                                                fontSize: 11,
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
                                    },
                                  ),
                                ),
                              ),
                              Row(
                                children: [
                                  _HoverIconButton(
                                    icon: val?.isPlaying == true
                                        ? Icons.pause
                                        : Icons.play_arrow,
                                    tooltip: val?.isPlaying == true
                                        ? 'Pause'
                                        : 'Play',
                                    onPressed: () {
                                      val?.isPlaying == true
                                          ? c?.pause()
                                          : c?.play();
                                      _poke();
                                    },
                                  ),
                                  _volumeControl(),
                                  const SizedBox(width: 8),
                                  Text(
                                    '${_fmt(Duration(milliseconds: posMs.round()))} / ${_fmt(val?.duration ?? Duration.zero)}',
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 12,
                                    ),
                                  ),
                                  const Spacer(),
                                  _HoverIconButton(
                                    icon: Icons.replay_10,
                                    tooltip: 'Rewind 10 seconds',
                                    onPressed: () {
                                      _seekTo(
                                        (c?.value.position ?? Duration.zero) -
                                            const Duration(seconds: 10),
                                      );
                                      _poke();
                                    },
                                  ),
                                  _HoverIconButton(
                                    icon: Icons.forward_10,
                                    tooltip: 'Forward 10 seconds',
                                    onPressed: () {
                                      _seekTo(
                                        (c?.value.position ?? Duration.zero) +
                                            const Duration(seconds: 10),
                                      );
                                      _poke();
                                    },
                                  ),
                                  if (widget.showNext)
                                    _HoverIconButton(
                                      icon: Icons.skip_next,
                                      tooltip: 'Next episode',
                                      onPressed: widget.onNext,
                                    ),
                                  _HoverIconButton(
                                    icon: Icons.subtitles,
                                    tooltip: 'Subtitles',
                                    color: hasSub
                                        ? Colors.white
                                        : Colors.white38,
                                    onPressed: () => _openSettings('subtitles'),
                                  ),
                                  _HoverIconButton(
                                    icon: Icons.settings,
                                    tooltip: 'Settings',
                                    onPressed: () => _openSettings('main'),
                                  ),
                                  _HoverIconButton(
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
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _volumeControl() {
    final scheme = Theme.of(context).colorScheme;
    final muted = _volume <= 0;
    final icon = muted
        ? Icons.volume_off
        : _volume < 0.5
        ? Icons.volume_down
        : Icons.volume_up;
    return MouseRegion(
      onEnter: (_) {
        _volumeHover = true;
        _setHoverHold(true);
        _volumeHide?.cancel();
        if (!_volumeExpanded) setState(() => _volumeExpanded = true);
      },
      onExit: (_) {
        _volumeHover = false;
        _setHoverHold(false);
        _volumeHide?.cancel();
        _volumeHide = Timer(const Duration(milliseconds: 300), () {
          if (mounted) setState(() => _volumeExpanded = false);
        });
      },
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _HoverIconButton(
            icon: icon,
            onPressed: () {
              if (_volumeExpanded) {
                _setVolume(muted ? _lastVolume : 0.0);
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
                      activeTrackColor: scheme.primary,
                      inactiveTrackColor: Colors.white24,
                      thumbColor: Colors.white,
                    ),
                    child: Slider(
                      value: _volume.clamp(0.0, 1.0),
                      min: 0,
                      max: 1,
                      onChanged: _setVolume,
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
  late String _quality = widget.widget.quality;
  late VideoSource? _source = widget.widget.selectedSource;
  late bool _subsOff = widget.widget.subsOff;
  late SubTrack? _activeSub = widget.widget.activeSub;
  late int? _audio = widget.widget.activeAudio;
  late SubtitleStyleConfig _subConfig = widget.widget.subtitleConfig;
  late double _subPos = widget.widget.subtitlePosition;
  late int _subDelay = widget.widget.subtitleDelayMs;
  late double _speedBoost = widget.widget.speedBoostRate;
  List<OpenSubLanguage> _openLangs = const [];
  List<OpenSubFile> _openFiles = const [];
  bool _openLoading = false;
  String? _openError;
  DangoPlayerControls get w => widget.widget;

  @override
  Widget build(BuildContext context) => SafeArea(
    child: Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
      child: Column(
        children: [
          Row(
            children: [
              if (_view != 'main')
                TextButton.icon(
                  onPressed: () => setState(
                    () => _view = _view == 'opensub-files'
                        ? 'opensub-langs'
                        : 'main',
                  ),
                  icon: const Icon(Icons.arrow_back),
                  label: const Text('Back'),
                ),
              const Spacer(),
              IconButton(
                icon: const Icon(Icons.close),
                onPressed: () => Navigator.of(context).pop(),
              ),
            ],
          ),
          Expanded(
            child: SingleChildScrollView(
              child: switch (_view) {
                'quality' => _qualityView(),
                'source' => _sourceView(),
                'subtitles' => _subtitles(),
                'opensub-langs' => _openSubLangsView(),
                'opensub-files' => _openSubFilesView(),
                'audio' => _audioView(),
                'style' => _style(),
                'timing' => _timing(),
                'speed' => _speed(),
                _ => _main(),
              },
            ),
          ),
        ],
      ),
    ),
  );

  Widget _tile(String title, String value, String view) => ListTile(
    title: Text(title),
    trailing: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Flexible(
          child: Text(
            value,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
        ),
        const Icon(Icons.chevron_right),
      ],
    ),
    onTap: () => setState(() => _view = view),
  );
  Widget _main() => Column(
    children: [
      _tile(
        'Quality',
        _quality.toLowerCase() == 'auto' ? 'Auto' : _quality,
        'quality',
      ),
      _tile('Source', _source?.sourceName ?? 'None', 'source'),
      _tile(
        'Subtitles',
        _subsOff ? 'Off' : (_activeSub?.label ?? _activeSub?.language ?? 'On'),
        'subtitles',
      ),
      if (w.audioTracks.isNotEmpty) _tile('Audio', _audioValue, 'audio'),
      _tile('Subtitle style', 'Customize', 'style'),
      if (w.mode == 'TV' || w.mode == 'Movie')
        _tile('Subtitle timing', _formatSubDelay(_subDelay), 'timing'),
      _tile('Speed boost (hold)', '${_speedBoost}x', 'speed'),
    ],
  );
  Widget _option(
    String title,
    bool selected,
    VoidCallback onTap, {
    String? subtitle,
  }) => ListTile(
    title: Text(title),
    subtitle: subtitle != null ? Text(subtitle) : null,
    trailing: selected
        ? Icon(Icons.check, color: Theme.of(context).colorScheme.primary)
        : null,
    selected: selected,
    onTap: onTap,
  );
  String get _audioValue {
    final tracks = w.audioTracks;
    for (final t in tracks) {
      if (t.index == _audio) return t.label;
    }
    if (tracks.length == 1) return tracks.first.label;
    return 'Auto';
  }

  Widget _audioView() => Column(
    children: [
      for (final t in w.audioTracks)
        _option(t.label, t.index == _audio, () {
          w.onAudio?.call(t.index);
          setState(() => _audio = t.index);
        }),
      if (w.audioTracks.isEmpty) const ListTile(title: Text('No audio tracks')),
    ],
  );

  Widget _qualityView() => Column(
    children: [
      for (final q in w.qualities)
        _option(
          q.toLowerCase() == 'auto' ? 'Auto (best)' : q,
          _quality == q,
          () {
            w.onQuality(q);
            setState(() => _quality = q);
          },
        ),
    ],
  );
  Widget _sourceView() => Column(
    children: [
      if (w.needsAuth)
        _option('Provider authentication', false, () {
          Navigator.pop(context);
          w.onAuth();
        }, subtitle: 'Set cookie / UA for this provider'),
      for (final s in w.sources)
        _option(s.sourceName, s == _source, () {
          w.onSource(s);
          setState(() => _source = s);
        }),
      if (w.sources.isEmpty) const ListTile(title: Text('No sources')),
    ],
  );
  Future<void> _loadOpenLangs() async {
    setState(() {
      _view = 'opensub-langs';
      _openLoading = true;
      _openError = null;
      _openLangs = const [];
      _openFiles = const [];
    });
    try {
      final langs = await w.fetchOpenSubLanguages!.call();
      if (!mounted) return;
      setState(() => _openLangs = langs);
    } catch (e) {
      if (!mounted) return;
      setState(() => _openError = e.toString());
    } finally {
      if (mounted) setState(() => _openLoading = false);
    }
  }

  Future<void> _loadOpenFiles(String langId) async {
    setState(() {
      _view = 'opensub-files';
      _openLoading = true;
      _openError = null;
      _openFiles = const [];
    });
    try {
      final files = await w.fetchOpenSubFiles!.call(langId);
      if (!mounted) return;
      setState(() => _openFiles = files);
    } catch (e) {
      if (!mounted) return;
      setState(() => _openError = e.toString());
    } finally {
      if (mounted) setState(() => _openLoading = false);
    }
  }

  Widget _openNote(String text) => ListTile(title: Text(text));

  Widget _openSubLangsView() => Column(
    children: [
      if (_openLoading) _openNote('Loading languages...'),
      if (!_openLoading && _openError != null) _openNote(_openError!),
      if (!_openLoading && _openError == null && _openLangs.isEmpty)
        _openNote('No languages found'),
      for (var i = 0; i < _openLangs.length; i++)
        _option(
          '${_openLangs[i].label.isNotEmpty ? _openLangs[i].label : (_openLangs[i].language.isNotEmpty ? _openLangs[i].language : _openLangs[i].id)}'
          '${_openLangs[i].count > 0 ? ' (${_openLangs[i].count})' : ''}',
          false,
          () => _loadOpenFiles(
            _openLangs[i].id.isNotEmpty
                ? _openLangs[i].id
                : (_openLangs[i].language.isNotEmpty
                      ? _openLangs[i].language
                      : '$i'),
          ),
        ),
    ],
  );

  Widget _openSubFilesView() => Column(
    children: [
      if (_openLoading) _openNote('Loading files...'),
      if (!_openLoading && _openError != null) _openNote(_openError!),
      if (!_openLoading && _openError == null && _openFiles.isEmpty)
        _openNote('No files found'),
      for (final f in _openFiles)
        _option(f.label, false, () {
          w.onSub(openSubTrackForFile(f));
          Navigator.of(context).pop();
        }),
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
      if (w.fetchOpenSubLanguages != null && w.fetchOpenSubFiles != null)
        _option('Open Subtitles...', false, _loadOpenLangs),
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
  Widget _style() => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Container(
        margin: const EdgeInsets.fromLTRB(16, 8, 16, 8),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 28),
        decoration: BoxDecoration(
          color: Theme.of(context).colorScheme.surfaceContainerHighest,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Center(
          child: Text(
            'Subtitle preview',
            textAlign: TextAlign.center,
            style: _subConfig.textStyle,
          ),
        ),
      ),
      const Padding(
        padding: EdgeInsets.fromLTRB(16, 8, 16, 0),
        child: Text('Font size'),
      ),
      Slider(
        value: _subConfig.fontSize.clamp(24, 72),
        min: 24,
        max: 72,
        divisions: 24,
        label: '${_subConfig.fontSize.round()}',
        onChanged: (v) {
          final n = _subConfig.copyWith(fontSize: v);
          w.onSubtitleConfig(n);
          setState(() => _subConfig = n);
        },
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 0),
        child: Text('Subtitle position: ${(_subPos * 100).round()}%'),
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
        value: _subConfig.bgAlpha.clamp(0, 1),
        min: 0,
        max: 1,
        divisions: 20,
        label: '${(_subConfig.bgAlpha * 100).round()}%',
        onChanged: (v) {
          final n = _subConfig.copyWith(bgAlpha: v);
          w.onSubtitleConfig(n);
          setState(() => _subConfig = n);
        },
      ),
      SwitchListTile(
        title: const Text('Bold'),
        value: _subConfig.fontWeight == FontWeight.bold,
        onChanged: (v) {
          final n = _subConfig.copyWith(
            fontWeight: v ? FontWeight.bold : FontWeight.normal,
          );
          w.onSubtitleConfig(n);
          setState(() => _subConfig = n);
        },
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
        child: Align(
          alignment: Alignment.centerLeft,
          child: TextButton(
            onPressed: () {
              const def = SubtitleStyleConfig();
              w.onSubtitleConfig(def);
              w.onSubtitlePosition(0.1);
              setState(() {
                _subConfig = def;
                _subPos = 0.1;
              });
            },
            child: const Text('Reset to default'),
          ),
        ),
      ),
    ],
  );
  static String _formatSubDelay(int ms) {
    final seconds = (ms.abs() / 1000).toStringAsFixed(1);
    if (ms > 0) return '+${seconds}s';
    if (ms < 0) return '-${seconds}s';
    return '0.0s';
  }

  Widget _timing() {
    void setDelay(int value) {
      final next = value.clamp(-60000, 60000);
      w.onSubtitleDelayMs(next);
      setState(() => _subDelay = next);
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
          child: Text(
            'Subtitle timing: ${_formatSubDelay(_subDelay)}',
            style: const TextStyle(fontWeight: FontWeight.bold),
          ),
        ),
        Row(
          children: [
            Expanded(
              child: TextButton(
                onPressed: () => setDelay(_subDelay - 500),
                child: const Text('-0.5s'),
              ),
            ),
            Expanded(
              child: TextButton(
                onPressed: _subDelay == 0 ? null : () => setDelay(0),
                child: const Text('Reset'),
              ),
            ),
            Expanded(
              child: TextButton(
                onPressed: () => setDelay(_subDelay + 500),
                child: const Text('+0.5s'),
              ),
            ),
          ],
        ),
        Slider(
          value: _subDelay.toDouble(),
          min: -60000,
          max: 60000,
          label: _formatSubDelay(_subDelay),
          onChanged: (v) => setDelay((v / 100).round() * 100),
        ),
        const Padding(
          padding: EdgeInsets.fromLTRB(16, 0, 16, 12),
          child: Text(
            'Positive delays subtitles (show later). Negative shows them earlier. 0.0s is default.',
          ),
        ),
      ],
    );
  }

  Widget _speed() => Column(
    children: [
      const ListTile(title: Text('Hold-press speed multiplier')),
      for (final s in [2.0, 4.0, 8.0])
        _option('${s.toInt()}x', _speedBoost == s, () {
          w.onSpeedBoostRate(s);
          DangoApi.I.setPref('player.speedBoost', s.toString());
          setState(() => _speedBoost = s);
        }),
    ],
  );
}

class _HoverIconButton extends StatefulWidget {
  final IconData icon;
  final Color color;
  final VoidCallback? onPressed;
  final String? tooltip;
  const _HoverIconButton({
    required this.icon,
    required this.onPressed,
    this.color = Colors.white,
    this.tooltip,
  });
  @override
  State<_HoverIconButton> createState() => _HoverIconButtonState();
}

class _HoverIconButtonState extends State<_HoverIconButton> {
  bool _hover = false;
  @override
  Widget build(BuildContext context) => MouseRegion(
    onEnter: (_) => setState(() => _hover = true),
    onExit: (_) => setState(() => _hover = false),
    cursor: SystemMouseCursors.click,
    child: AnimatedContainer(
      duration: const Duration(milliseconds: 120),
      curve: Curves.easeOut,
      transform: Matrix4.translationValues(0, _hover ? -2 : 0, 0),
      width: 40,
      height: 40,
      decoration: BoxDecoration(
        color: _hover
            ? Colors.white.withValues(alpha: 0.1)
            : Colors.transparent,
        shape: BoxShape.circle,
      ),
      child: IconButton(
        padding: EdgeInsets.zero,
        iconSize: 20,
        tooltip: widget.tooltip,
        constraints: const BoxConstraints.tightFor(width: 40, height: 40),
        icon: Icon(widget.icon, color: widget.color),
        onPressed: widget.onPressed,
      ),
    ),
  );
}

class _CircleBtn extends StatefulWidget {
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final double size;
  const _CircleBtn({
    required this.icon,
    required this.label,
    required this.onTap,
    this.size = 56,
  });
  @override
  State<_CircleBtn> createState() => _CircleBtnState();
}

class _CircleBtnState extends State<_CircleBtn> {
  bool _hover = false;
  bool _down = false;
  @override
  Widget build(BuildContext context) {
    final base = widget.size >= 64 ? 0.24 : 0.18;
    return MouseRegion(
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      cursor: SystemMouseCursors.click,
      child: Semantics(
        button: true,
        label: widget.label,
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: widget.onTap,
          onHighlightChanged: (v) => setState(() => _down = v),
          focusColor: Colors.white24,
          child: AnimatedScale(
            scale: _down ? 0.96 : 1,
            duration: const Duration(milliseconds: 100),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 150),
              width: widget.size,
              height: widget.size,
              decoration: BoxDecoration(
                color: Colors.black.withValues(
                  alpha: _hover ? base + 0.08 : base,
                ),
                shape: BoxShape.circle,
              ),
              child: Icon(
                widget.icon,
                color: Colors.white,
                size: widget.size * 0.55,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
