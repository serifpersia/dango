import 'dart:math' as math;
import 'dart:ui' show Size;

abstract final class Breakpoints {
  static const phone = 420.0;
  static const compact = 520.0;
  static const mobile = 600.0;
  static const tablet = 700.0;
  static const desktop = 900.0;
  static const wide = 1024.0;

  static const minLogicalWidth = 360.0;
  static const minLogicalHeight = 400.0;

  static double maxUiScale(Size size) => math.max(
    1.0,
    math.min(
      3.0,
      math.min(size.width / minLogicalWidth, size.height / minLogicalHeight),
    ),
  );
}
