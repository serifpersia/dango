import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:dango/widgets/episode_picker.dart';

void main() {
  testWidgets('episode picker paginates ranges and selects episodes', (
    tester,
  ) async {
    final selected = <String>[];
    final ranges = <(int, int)>[];
    final eps = [for (var i = 1; i <= 250; i++) '$i'];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            height: 600,
            child: EpisodePicker(
              items: stringEpisodeItems(eps, watched: const {'3'}),
              currentId: '150',
              onVisibleRangeChange: ranges.add,
              onSelect: selected.add,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('1-100'), findsOneWidget);
    expect(find.text('101-200'), findsOneWidget);
    expect(find.text('201-250'), findsOneWidget);
    expect(find.text('Episode 150'), findsOneWidget);
    expect(ranges.last, (101, 200));

    await tester.tap(find.text('1-100'));
    await tester.pumpAndSettle();
    expect(find.text('Episode 1'), findsOneWidget);
    expect(find.text('Watched'), findsOneWidget);
    expect(ranges.last, (1, 100));

    await tester.tap(find.text('Episode 1'));
    expect(selected, ['1']);
  });
}
