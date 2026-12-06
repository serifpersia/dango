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
}
