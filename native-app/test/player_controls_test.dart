import 'package:flutter_test/flutter_test.dart';

import 'package:dango/widgets/player/dango_player_controls.dart';

void main() {
  test('edge swipes inward reveal the center control', () {
    expect(
      isEdgeRevealSwipe(const Offset(20, 100), const Offset(90, 105), 400),
      isTrue,
    );
    expect(
      isEdgeRevealSwipe(const Offset(380, 100), const Offset(310, 105), 400),
      isTrue,
    );
    expect(
      isEdgeRevealSwipe(const Offset(200, 100), const Offset(270, 105), 400),
      isFalse,
    );
    expect(
      isEdgeRevealSwipe(const Offset(20, 100), const Offset(20, 170), 400),
      isFalse,
    );
    expect(
      isEdgeRevealSwipe(const Offset(20, 100), const Offset(50, 100), 400),
      isFalse,
    );
  });
}
