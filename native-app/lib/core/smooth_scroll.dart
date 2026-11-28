import 'package:material_ui/material_ui.dart';

class SmoothScrollController extends ScrollController {
  SmoothScrollController({
    super.initialScrollOffset,
    super.keepScrollOffset,
    super.debugLabel,
  });

  @override
  ScrollPosition createScrollPosition(
    ScrollPhysics physics,
    ScrollContext context,
    ScrollPosition? oldPosition,
  ) {
    return _SmoothScrollPosition(
      physics: physics,
      context: context,
      initialPixels: initialScrollOffset,
      keepScrollOffset: keepScrollOffset,
      oldPosition: oldPosition,
      debugLabel: debugLabel,
    );
  }
}

class _SmoothScrollPosition extends ScrollPositionWithSingleContext {
  _SmoothScrollPosition({
    required super.physics,
    required super.context,
    super.initialPixels,
    super.keepScrollOffset,
    super.oldPosition,
    super.debugLabel,
  });

  static const _duration = Duration(milliseconds: 140);
  double? _target;

  @override
  void pointerScroll(double delta) {
    if (delta == 0.0) {
      _target = null;
      goBallistic(0.0);
      return;
    }
    final base = _target ?? pixels;
    final target = (base + delta).clamp(minScrollExtent, maxScrollExtent);
    _target = target;
    animateTo(
      target,
      duration: _duration,
      curve: Curves.easeOutCubic,
    ).whenComplete(() {
      if (_target == target && (pixels - target).abs() < 0.5) _target = null;
    });
  }
}

class SmoothScrollScope extends StatefulWidget {
  final Widget child;

  const SmoothScrollScope({super.key, required this.child});

  @override
  State<SmoothScrollScope> createState() => _SmoothScrollScopeState();
}

class _SmoothScrollScopeState extends State<SmoothScrollScope> {
  final _controller = SmoothScrollController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => PrimaryScrollController(
    controller: _controller,
    automaticallyInheritForPlatforms: TargetPlatform.values.toSet(),
    child: widget.child,
  );
}
