import 'package:flutter_test/flutter_test.dart';

import 'package:dango/core/playback.dart';

void main() {
  test('finished statuses match case and whitespace', () {
    expect(isShowFinishedStatus('ended'), isTrue);
    expect(isShowFinishedStatus('  Completed '), isTrue);
    expect(isShowFinishedStatus('Returning Series'), isFalse);
    expect(isShowFinishedStatus(null), isFalse);
  });

  test('pickTvSeason prefers requested/resume season over first', () {
    expect(pickTvSeason([1, 2, 3], preferred: 3), 3);
    expect(pickTvSeason([1, 2, 3], preferred: 9, fallback: 2), 2);
    expect(pickTvSeason([1, 2, 3]), 1);
    expect(pickTvSeason([0, 2, 3], preferred: 0), 2);
    expect(pickTvSeason([], preferred: 2), isNull);
  });

  test('next season uses sorted list then total fallback', () {
    expect(nextSeasonNumber([1, 2, 3], 2, 3), 3);
    expect(nextSeasonNumber([1, 3], 1, 3), 3);
    expect(nextSeasonNumber([1, 2], 2, 2), isNull);
    expect(nextSeasonNumber([], 2, 5), 3);
    expect(nextSeasonNumber([1, 2], 2, null), isNull);
  });
}
