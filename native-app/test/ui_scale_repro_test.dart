import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:dango/core/api.dart';
import 'package:dango/core/app_scope.dart';
import 'package:dango/core/theme.dart';
import 'package:dango/screens/you_screen.dart';

Widget _app(double scale, Widget home) => MaterialApp(
  theme: DangoTheme.taro.build(),
  builder: (context, child) {
    final mq = MediaQuery.of(context);
    final c = child ?? const SizedBox.shrink();
    if (scale == 1.0) return c;
    return MediaQuery(
      data: mq.copyWith(
        size: mq.size / scale,
        devicePixelRatio: mq.devicePixelRatio * scale,
        padding: mq.padding / scale,
        viewPadding: mq.viewPadding / scale,
        viewInsets: mq.viewInsets / scale,
      ),
      child: Align(
        alignment: Alignment.topLeft,
        child: Transform.scale(
          scale: scale,
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: mq.size.width / scale,
            height: mq.size.height / scale,
            child: c,
          ),
        ),
      ),
    );
  },
  home: home,
);

class _Harness extends StatefulWidget {
  const _Harness();

  @override
  State<_Harness> createState() => _HarnessState();
}

class _HarnessState extends State<_Harness> {
  double scale = 1.0;

  @override
  Widget build(BuildContext context) => _app(
    scale,
    AppContentScope(
      contentType: AppContentType.anime,
      setContentType: (_) {},
      searchQuery: '',
      setSearchQuery: (_) {},
      child: YouScreen(
        theme: DangoTheme.taro,
        onThemeChanged: (_) {},
        uiScale: scale,
        onUiScaleChanged: (v) => setState(() => scale = v),
        matureConsent: false,
        onMatureConsentChanged: (_) {},
      ),
    ),
  );
}

void main() {
  testWidgets('You page tab strip lays out at the smallest portrait size', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    DangoApi.I.setBaseUrl('http://127.0.0.1:1');

    await tester.pumpWidget(const _Harness());
    await tester.pump(const Duration(milliseconds: 50));

  });

  testWidgets('display scale slider keeps the You page layout valid', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 720);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    DangoApi.I.setBaseUrl('http://127.0.0.1:1');

    await tester.pumpWidget(const _Harness());
    await tester.pump(const Duration(milliseconds: 50));
    expect(tester.takeException(), isNull);

    await tester.tap(find.text('Appearance'));
    await tester.pump(const Duration(milliseconds: 50));
    expect(tester.takeException(), isNull);

    await tester.drag(find.byType(Slider).first, const Offset(4000, 0));
    await tester.pump(const Duration(milliseconds: 100));
    expect(tester.takeException(), isNull);

    final state = tester.state<_HarnessState>(find.byType(_Harness));
    expect(state.scale, greaterThan(1.7));
  });
}
