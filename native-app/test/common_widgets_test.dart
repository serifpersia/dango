import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:dango/core/format.dart';
import 'package:dango/widgets/common.dart';
import 'package:dango/widgets/media_player.dart';

void main() {
  group('formatDuration', () {
    test('formats minutes and hours', () {
      expect(formatDuration(0), '0:00');
      expect(formatDuration(65), '1:05');
      expect(formatDuration(3661), '1:01:01');
    });
  });

  group('languageName', () {
    test('maps codes to full names', () {
      expect(languageName('ja'), 'Japanese');
      expect(languageName('jpn'), 'Japanese');
      expect(languageName('en-US'), 'English');
      expect(languageName('ita'), 'Italian');
      expect(languageName('xx'), 'xx');
      expect(languageName(''), 'Unknown');
    });
  });

  group('FilterDropdown', () {
    testWidgets('shows options and reports changes', (tester) async {
      String value = 'tv';
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: StatefulBuilder(
              builder: (context, setState) => FilterDropdown<String>(
                label: 'Type',
                value: value,
                options: const {'tv': 'TV Shows', 'movie': 'Movies'},
                onChanged: (v) => setState(() => value = v),
              ),
            ),
          ),
        ),
      );
      expect(find.text('TV Shows'), findsOneWidget);
      await tester.tap(find.text('TV Shows'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Movies').last);
      await tester.pumpAndSettle();
      expect(value, 'movie');
      expect(find.text('Movies'), findsOneWidget);
    });
  });

  group('WatchlistStatusButton', () {
    Widget wrap(Widget child) => MaterialApp(home: Scaffold(body: child));

    testWidgets('adds when not in watchlist', (tester) async {
      var added = false;
      await tester.pumpWidget(
        wrap(
          WatchlistStatusButton(
            status: null,
            statuses: const ['Watching', 'Completed'],
            addLabel: 'Add to Watchlist',
            onAdd: () => added = true,
            onStatus: (_) {},
            onRemove: () {},
          ),
        ),
      );
      await tester.tap(find.text('Add to Watchlist'));
      expect(added, isTrue);
    });

    testWidgets('changes status and removes from the menu', (tester) async {
      String? status;
      var removed = false;
      await tester.pumpWidget(
        wrap(
          WatchlistStatusButton(
            status: 'Watching',
            statuses: const ['Watching', 'Completed'],
            addLabel: 'Add to Watchlist',
            onAdd: () {},
            onStatus: (s) => status = s,
            onRemove: () => removed = true,
          ),
        ),
      );
      expect(find.text('Watching'), findsOneWidget);
      await tester.tap(find.byType(OutlinedButton));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Completed'));
      await tester.pumpAndSettle();
      expect(status, 'Completed');
      await tester.tap(find.byType(OutlinedButton));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Remove from Watchlist'));
      await tester.pumpAndSettle();
      expect(removed, isTrue);
    });
  });

  group('SectionHeader', () {
    testWidgets('long title with trailing fits narrow width', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: Center(
              child: SizedBox(
                width: 300,
                child: SectionHeader(
                  'Recommended for you based on everything you watched',
                  trailing: Text('See all'),
                ),
              ),
            ),
          ),
        ),
      );
      expect(tester.takeException(), isNull);
    });
  });

  group('MediaPlayerBar', () {
    testWidgets('shows live metadata and fires transport actions', (
      tester,
    ) async {
      var toggled = false;
      var next = false;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: MediaPlayerBar(
              controller: null,
              title: 'Track title',
              subtitle: 'Station',
              live: true,
              isPlaying: false,
              onTogglePlay: () => toggled = true,
              canPrev: false,
              onPrev: () {},
              canNext: true,
              onNext: () => next = true,
            ),
          ),
        ),
      );
      expect(find.text('Track title'), findsOneWidget);
      expect(find.text('Station'), findsOneWidget);
      expect(find.text('LIVE'), findsOneWidget);
      await tester.tap(find.byTooltip('Play'));
      expect(toggled, isTrue);
      await tester.tap(find.byTooltip('Next'));
      expect(next, isTrue);
    });
  });

  group('ExpandableText', () {
    testWidgets('toggles long text', (tester) async {
      final long = List.filled(20, 'Lorem ipsum dolor sit amet.').join(' ');
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 300,
              child: ExpandableText(long, maxLines: 3),
            ),
          ),
        ),
      );
      expect(find.text('Read more'), findsOneWidget);
      await tester.tap(find.text('Read more'));
      await tester.pump();
      expect(find.text('Show less'), findsOneWidget);
    });

    testWidgets('hides the toggle for short text', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(home: Scaffold(body: ExpandableText('short'))),
      );
      expect(find.text('Read more'), findsNothing);
    });
  });
}
