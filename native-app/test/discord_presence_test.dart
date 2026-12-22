import 'package:flutter_test/flutter_test.dart';

import 'package:dango/core/discord_presence.dart';

void main() {
  test('resolveImage keeps only safe https thumbnails', () {
    expect(
      DiscordPresence.resolveImage('https://s4.anilist.co/a.png', null),
      'https://s4.anilist.co/a.png',
    );
    expect(
      DiscordPresence.resolveImage('http://s4.anilist.co/a.png', null),
      '',
    );
    expect(DiscordPresence.resolveImage('https://localhost/a.png', null), '');
    expect(DiscordPresence.resolveImage('https://127.0.0.1/a.png', null), '');
    expect(DiscordPresence.resolveImage('https://gogocdn.net/a.png', null), '');
    expect(
      DiscordPresence.resolveImage(null, ['https://example.com/b.png']),
      'https://example.com/b.png',
    );
    expect(DiscordPresence.resolveImage('', const []), '');
  });

  test('resolveImage unwraps image proxy urls before filtering', () {
    expect(
      DiscordPresence.resolveImage(
        '/api/image-proxy?url=https%3A%2F%2Fimage.tmdb.org%2Ft%2Fp%2Fw500%2Fx.jpg',
        null,
      ),
      'https://image.tmdb.org/t/p/w500/x.jpg',
    );
    expect(
      DiscordPresence.resolveImage(
        '/api/image-proxy?url=http%3A%2F%2Fexample.com%2Fx.jpg',
        null,
      ),
      '',
    );
  });
}
