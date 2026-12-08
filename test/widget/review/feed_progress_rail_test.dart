import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:tezo/ui/review/feed/feed_progress_rail.dart';

import '../../helpers/pump_app.dart';

/// Q2 + ADR-080 §5.4: вертикальная рейка с зонами 44 px, только индикатор —
/// прогресс цикла не является кнопкой перехода.
void main() {
  Widget host({required int total, required int current, double height = 720}) {
    return appWithHome(
      overrides: const <Override>[],
      home: Scaffold(
        body: SizedBox(
          height: height,
          child: FeedProgressRail(total: total, currentIndex: current),
        ),
      ),
    );
  }

  testWidgets('сегменты и зоны нажатия не меньше 44 px', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(host(total: 9, current: 1));
    await tester.pumpAndSettle();

    for (int index = 0; index < 9; index++) {
      final Finder segment = find.byKey(
        ValueKey<String>('feed-progress-rail-$index'),
      );
      expect(segment, findsOneWidget);
      expect(tester.getSize(segment).height, greaterThanOrEqualTo(44));
      expect(tester.getSize(segment).width, greaterThanOrEqualTo(44));
    }
    expect(find.byType(FeedProgressRail), findsOneWidget);
  });

  testWidgets('рейка не является кнопкой: тап ничего не меняет', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(host(total: 5, current: 0));
    await tester.pumpAndSettle();

    await tester.tap(
      find.byKey(const ValueKey<String>('feed-progress-rail-3')),
    );
    await tester.pumpAndSettle();
    expect(find.byType(FeedProgressRail), findsOneWidget);
    expect(
      find.descendant(
        of: find.byType(FeedProgressRail),
        matching: find.byType(GestureDetector),
      ),
      findsNothing,
      reason: 'у рейки нет интерактивных зон',
    );
  });

  testWidgets('длинная колода: не больше 12 групп', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(host(total: 40, current: 0));
    await tester.pumpAndSettle();

    expect(
      find.byKey(const ValueKey<String>('feed-progress-rail-11')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey<String>('feed-progress-rail-12')),
      findsNothing,
    );
  });

  testWidgets('нет постоянной анимации', (WidgetTester tester) async {
    await tester.pumpWidget(host(total: 3, current: 1));
    await tester.pumpAndSettle();
    expect(tester.hasRunningAnimations, isFalse);
  });
}
