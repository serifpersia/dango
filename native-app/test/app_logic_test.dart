import 'dart:ui' show Size;

import 'package:flutter_test/flutter_test.dart';

import 'package:dango/core/breakpoints.dart';
import 'package:dango/core/models.dart';
import 'package:dango/core/update_service.dart';

void main() {
  test('title preference selects the requested title', () {
    final show = Show(
      id: '1',
      name: 'Romaji',
      nativeName: 'Native',
      englishName: 'English',
    );
    TitlePrefs.current = TitlePreference.name;
    expect(show.displayTitle, 'Romaji');
    TitlePrefs.current = TitlePreference.nativeName;
    expect(show.displayTitle, 'Native');
    TitlePrefs.current = TitlePreference.englishName;
    expect(show.displayTitle, 'English');
  });

  test('title preference falls back to romaji when missing', () {
    final show = Show(id: '1', name: 'Romaji');
    TitlePrefs.current = TitlePreference.englishName;
    expect(show.displayTitle, 'Romaji');
    TitlePrefs.current = TitlePreference.nativeName;
    expect(show.displayTitle, 'Romaji');
    TitlePrefs.current = TitlePreference.englishName;
  });

  test('title preference parsing', () {
    expect(TitlePrefs.parse('name'), TitlePreference.name);
    expect(TitlePrefs.parse('nativeName'), TitlePreference.nativeName);
    expect(TitlePrefs.parse('englishName'), TitlePreference.englishName);
    expect(TitlePrefs.parse('unknown'), TitlePreference.englishName);
  });

  test('ui scale is capped so the logical viewport stays usable', () {
    expect(Breakpoints.maxUiScale(const Size(1920, 1080)), closeTo(2.7, 1e-9));
    expect(Breakpoints.maxUiScale(const Size(400, 600)), closeTo(1.111, 1e-3));
    expect(Breakpoints.maxUiScale(const Size(200, 200)), 1.0);
  });

  test('version comparison handles tags and build numbers', () {
    expect(UpdateService.compareVersions('1.0.2', '1.0.1+2'), greaterThan(0));
    expect(UpdateService.compareVersions('1.0.1', '1.0.1+2'), lessThan(0));
    expect(UpdateService.compareVersions('v2.0.0', '1.9.9'), greaterThan(0));
  });

  test('music media links split video and audio across sources', () {
    final sources = [
      const MusicSource(
        sourceName: 'Source v2',
        links: [
          MusicSourceLink(resolutionStr: '1080p', link: 'video-1', hls: true),
          MusicSourceLink(resolutionStr: 'audio', link: 'audio-1'),
        ],
      ),
      const MusicSource(
        sourceName: 'Backup',
        links: [MusicSourceLink(resolutionStr: '720p', link: 'video-2')],
      ),
    ];
    final video = collectMusicMediaLinks(sources, audio: false);
    expect(video.map((o) => o.link.link), ['video-1', 'video-2']);
    expect(video.first.sourceIndex, 0);
    expect(video.last.sourceIndex, 1);
    expect(video.first.link.hls, isTrue);
    final audio = collectMusicMediaLinks(sources, audio: true);
    expect(audio.single.link.link, 'audio-1');
    expect(musicVersionLabel(0, 'Source v2'), 'Version 2');
    expect(musicVersionLabel(1, 'Backup'), 'Version 2');
  });

  test('radio stations fall back to a homepage favicon', () {
    const station = RadioStation(
      id: '1',
      name: 'Station',
      streamUrl: 'https://stream.example.com/live',
      homepage: 'https://radio.example.com/',
    );
    expect(station.imageUrl, contains('domain=radio.example.com'));
    const withIcon = RadioStation(
      id: '2',
      name: 'Station',
      streamUrl: 'https://stream.example.com/live',
      favicon: 'https://cdn.example.com/icon.png',
    );
    expect(withIcon.imageUrl, 'https://cdn.example.com/icon.png');
  });

  test('listen.moe now playing resolves song cover and artist', () {
    final np = ListenMoeNowPlaying.fromJson({
      'song': {
        'title': 'Blue',
        'artists': [
          {'name': 'Artist A'},
          {'name': 'Artist B', 'nameRomaji': 'Artist B Romaji'},
        ],
        'albums': [
          {'image': 'album.jpg'},
        ],
        'sources': [
          {'image': 'https://cdn.example.com/source.jpg'},
        ],
      },
      'listeners': 42,
      'startTime': '2026-01-01T00:00:00.000Z',
    });
    expect(np.song?.title, 'Blue');
    expect(np.song?.artist, 'Artist A, Artist B Romaji');
    expect(np.song?.label, 'Artist A, Artist B Romaji - Blue');
    expect(np.song?.artUrl, 'https://cdn.listen.moe/covers/album.jpg');
    expect(np.listeners, 42);
    expect(np.startTime, isNotNull);
  });
}
