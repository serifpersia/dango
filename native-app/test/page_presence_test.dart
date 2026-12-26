import 'package:flutter_test/flutter_test.dart';

import 'package:dango/core/app_scope.dart';
import 'package:dango/core/page_presence.dart';

void main() {
  test('PagePresence.pageFor maps every pageId and contentType', () {
    for (final type in AppContentType.values) {
      expect(PagePresence.pageFor('home', type), 'home-${type.name}');
      expect(PagePresence.pageFor('search', type), 'search-${type.name}');
      expect(PagePresence.pageFor('you', type), 'settings');
      expect(PagePresence.pageFor('mature', type), 'search-anime');
      expect(PagePresence.pageFor('music', type), 'music');
    }

    expect(
      PagePresence.pageFor('watchlist', AppContentType.anime),
      'watchlist',
    );
    expect(
      PagePresence.pageFor('watchlist', AppContentType.tv),
      'tv-watchlist',
    );
    expect(
      PagePresence.pageFor('watchlist', AppContentType.manga),
      'reading-list',
    );
    expect(
      PagePresence.pageFor('watchlist', AppContentType.asmr),
      'listening-list',
    );
    expect(PagePresence.pageFor('insights', AppContentType.anime), 'insights');
  });
}
