// REDESIGN-29 · AUD-18-05 — реальные Flutter-рендеры спорных состояний.
//
// Служебный harness (не входит в CI, тег `golden`). Сценарии:
// * Classic complete 320×720@130 % — три колонки;
// * Classic Time Up 320×720@130 % — «Пройдено» в сетке, три колонки;
// * Classic Time Up 320×720@150 % — две колонки.
//
// Запуск:
//   fvm flutter test tool/audit29/renders_test.dart --no-pub \
//       --update-goldens --tags golden
//
// PNG → Redesign/audit/final/integration/audit29/

@Tags(<String>['golden'])
library;

import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:tezo/ui/review/completion/session_completion_data.dart';
import 'package:tezo/ui/review/completion/session_completion_view.dart';

import '../../test/helpers/pump_app.dart';
import '../../test/helpers/test_fonts.dart';

void main() {
  setUpAll(loadTestFonts);

  const ClassicCompletion classicFull = ClassicCompletion(
    ratedCount: 12,
    totalCount: 12,
    ratingCounts: SessionRatingCounts(again: 3, hard: 2, good: 5, easy: 2),
    elapsed: Duration(minutes: 4, seconds: 12),
    origin: SessionCompletionOrigin.deck,
  );

  const ClassicTimeUpCompletion timeUp = ClassicTimeUpCompletion(
    ratedCount: 7,
    totalCount: 20,
    ratingCounts: SessionRatingCounts(again: 2, hard: 1, good: 3, easy: 1),
    elapsed: Duration(minutes: 3),
    origin: SessionCompletionOrigin.constructor,
  );

  Future<void> pump(
    WidgetTester tester,
    SessionCompletionData data,
    double scale,
  ) async {
    tester.view.physicalSize = const Size(320, 720) * 2;
    tester.view.devicePixelRatio = 2;
    tester.platformDispatcher.textScaleFactorTestValue = scale;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      appWithHome(
        overrides: const <Override>[],
        home: Scaffold(
          body: SafeArea(
            child: SessionCompletionView(data: data, onPrimary: () {}),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> shot(WidgetTester tester, String name) async {
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile(
        '../../Redesign/audit/final/integration/audit29/$name.png',
      ),
    );
  }

  testWidgets('renders AUD-18-05', (WidgetTester tester) async {
    await pump(tester, classicFull, 1.3);
    await shot(tester, 'classic_320x720_130');
    await pump(tester, timeUp, 1.3);
    await shot(tester, 'timeup_320x720_130');
    await pump(tester, timeUp, 1.5);
    await shot(tester, 'timeup_320x720_150');
  });
}
