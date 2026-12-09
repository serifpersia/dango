import 'package:flutter_test/flutter_test.dart';
import 'package:dango/core/models.dart';
import 'package:dango/widgets/player/subtitle_overlay.dart';

void main() {
  const vtt = '''WEBVTT

00:00:01.000 --> 00:00:03.000
First line

00:00:02.000 --> 00:00:04.000
Overlap A
Overlap B

00:00:05.000 --> 00:00:06.000
Later
''';

  test('parses vtt cues including multi-line bodies', () {
    final cues = parseSubtitles(vtt);
    expect(cues.length, 3);
    expect(cues[0].text, 'First line');
    expect(cues[1].text, 'Overlap A\nOverlap B');
    expect(cues[1].end, const Duration(seconds: 4));
  });

  test('returns every overlapping cue at a timestamp', () {
    final cues = parseSubtitles(vtt);
    expect(activeSubtitleLines(cues, const Duration(milliseconds: 2500)), [
      'First line',
      'Overlap A\nOverlap B',
    ]);
    expect(
      activeSubtitleLines(cues, const Duration(milliseconds: 4500)),
      isEmpty,
    );
    expect(activeSubtitleLines(cues, const Duration(milliseconds: 5500)), [
      'Later',
    ]);
    expect(activeSubtitleLines(cues, const Duration(seconds: 10)), isEmpty);
  });

  test('opensub track replaces previous opensub and keeps provider subs', () {
    final base = [
      SubTrack('en', 'English', 'https://x/en.vtt'),
      SubTrack('es', 'Old', 'https://x/old.srt', source: 'opensub'),
    ];
    final track = openSubTrackForFile(
      const OpenSubFile(
        id: '1',
        language: 'fr',
        label: 'French',
        url: 'https://x/fr.srt',
        encoding: 'windows-1251',
      ),
    );
    final next = withOpenSubTrack(base, track);
    expect(next.length, 2);
    expect(next.first.url, 'https://x/en.vtt');
    expect(next.last.label, '[Open Subs] French');
    expect(next.last.isOpenSub, isTrue);
    expect(next.last.encoding, 'windows-1251');
    expect(
      openSubTrackForFile(const OpenSubFile(label: '[Open Subs] DE', url: 'u'))
          .label,
      '[Open Subs] DE',
    );
  });
}
