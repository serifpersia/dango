import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:dango/widgets/player/dango_player_controls.dart';

void main() {
  test(
    'coarse pointers show center play with controls, fine pointers need hover',
    () {
      bool show({
        required bool coarse,
        required bool near,
        bool visible = true,
      }) => showCenterPlayButton(
        visible: visible,
        coarsePointer: coarse,
        nearCenter: near,
        initialized: true,
        buffering: false,
        durationMs: 1000,
      );

      expect(show(coarse: true, near: false), isTrue);
      expect(show(coarse: false, near: true), isTrue);
      expect(show(coarse: false, near: false), isFalse);
      expect(show(coarse: true, near: true, visible: false), isFalse);
    },
  );

  test('pointer kinds map to coarse and fine input', () {
    expect(isCoarsePointerKind(PointerDeviceKind.touch), isTrue);
    expect(isCoarsePointerKind(PointerDeviceKind.stylus), isTrue);
    expect(isCoarsePointerKind(PointerDeviceKind.mouse), isFalse);
    expect(isCoarsePointerKind(PointerDeviceKind.trackpad), isFalse);
  });
}
