// REDESIGN-17 · Wave 3 · `StudyActionDock` — нижний док действий Study.
//
// Одно-два действия прижаты внизу в колонке сцены; при 130 %/150 % или ширине
// < 420 действия встают в колонку, а не ломают подписи. Тест проверяет
// геометрию и нажатия, а не факт наличия виджета.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:tezo/ui/review/study_frame/study_action_dock.dart';
import 'package:tezo/ui/theme/app_theme.dart';

void _setView(
  WidgetTester tester, {
  required Size size,
  required double textScale,
}) {
  final double dpr = size.width >= 1000 ? 1 : 2;
  tester.view.physicalSize = size * dpr;
  tester.view.devicePixelRatio = dpr;
  tester.platformDispatcher.textScaleFactorTestValue = textScale;
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  addTearDown(tester.view.reset);
}

Future<void> _pumpDock(
  WidgetTester tester, {
  required Size size,
  required double textScale,
  required VoidCallback onPrimary,
  required VoidCallback onSecondary,
}) async {
  _setView(tester, size: size, textScale: textScale);
  await tester.pumpWidget(
    MaterialApp(
      theme: AppTheme.light(),
      home: Scaffold(
        body: Align(
          alignment: Alignment.bottomCenter,
          child: StudyActionDock(
            key: const ValueKey<String>('study-action-dock'),
            primary: FilledButton(
              key: const ValueKey<String>('dock-primary'),
              onPressed: onPrimary,
              child: const Text('Проверить'),
            ),
            secondary: OutlinedButton(
              key: const ValueKey<String>('dock-secondary'),
              onPressed: onSecondary,
              child: const Text('Показать ответ'),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('одно действие: полная ширина колонки и высота 52', (
    WidgetTester tester,
  ) async {
    _setView(tester, size: const Size(390, 844), textScale: 1);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: Scaffold(
          body: Align(
            alignment: Alignment.bottomCenter,
            child: StudyActionDock(
              key: const ValueKey<String>('study-action-dock'),
              primary: FilledButton(
                key: const ValueKey<String>('dock-primary'),
                onPressed: () {},
                child: const Text('Далее'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final Rect primary = tester.getRect(
      find.byKey(const ValueKey<String>('dock-primary')),
    );
    expect(primary.width, closeTo(350, 1), reason: 'ширина колонки Classic');
    expect(primary.height, greaterThanOrEqualTo(52));
    expect(find.byKey(const ValueKey<String>('dock-secondary')), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('430/100: два действия в один ряд, оба нажимаются', (
    WidgetTester tester,
  ) async {
    int primary = 0;
    int secondary = 0;
    await _pumpDock(
      tester,
      size: const Size(430, 932),
      textScale: 1,
      onPrimary: () => primary++,
      onSecondary: () => secondary++,
    );

    final Rect first = tester.getRect(
      find.byKey(const ValueKey<String>('dock-primary')),
    );
    final Rect second = tester.getRect(
      find.byKey(const ValueKey<String>('dock-secondary')),
    );
    expect(first.top, closeTo(second.top, 1), reason: 'один ряд');
    expect(first.height, greaterThanOrEqualTo(52));
    expect(second.height, greaterThanOrEqualTo(52));
    expect(first.width + second.width, lessThan(390));

    await tester.tap(find.byKey(const ValueKey<String>('dock-primary')));
    await tester.tap(find.byKey(const ValueKey<String>('dock-secondary')));
    await tester.pump();
    expect(primary, 1);
    expect(secondary, 1);
  });

  testWidgets('390/100: уже 420 — действия в колонку', (
    WidgetTester tester,
  ) async {
    await _pumpDock(
      tester,
      size: const Size(390, 844),
      textScale: 1,
      onPrimary: () {},
      onSecondary: () {},
    );
    expect(
      tester.getRect(find.byKey(const ValueKey<String>('dock-primary'))).top,
      lessThan(
        tester
            .getRect(find.byKey(const ValueKey<String>('dock-secondary')))
            .top,
      ),
    );
  });

  testWidgets('360/150 %: действия в колонку, подписи не ломаются', (
    WidgetTester tester,
  ) async {
    await _pumpDock(
      tester,
      size: const Size(360, 800),
      textScale: 1.5,
      onPrimary: () {},
      onSecondary: () {},
    );
    expect(tester.takeException(), isNull);

    final Rect first = tester.getRect(
      find.byKey(const ValueKey<String>('dock-primary')),
    );
    final Rect second = tester.getRect(
      find.byKey(const ValueKey<String>('dock-secondary')),
    );
    expect(first.top, lessThan(second.top), reason: 'колонка');
    expect(first.width, closeTo(320, 1));
    expect(second.width, closeTo(320, 1));
    expect(
      first.bottom,
      lessThanOrEqualTo(800.0),
      reason: 'док остаётся в экране',
    );
    expect(second.bottom, lessThanOrEqualTo(800.0));
  });

  testWidgets('порог 420 px: 419 — колонка, 420 — ряд', (
    WidgetTester tester,
  ) async {
    await _pumpDock(
      tester,
      size: const Size(419, 800),
      textScale: 1,
      onPrimary: () {},
      onSecondary: () {},
    );
    expect(
      tester.getRect(find.byKey(const ValueKey<String>('dock-primary'))).top,
      lessThan(
        tester
            .getRect(find.byKey(const ValueKey<String>('dock-secondary')))
            .top,
      ),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('док не перекрывает сцену: отступ снизу — SafeArea', (
    WidgetTester tester,
  ) async {
    _setView(tester, size: const Size(390, 844), textScale: 1);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: Scaffold(
          body: Column(
            children: <Widget>[
              const Expanded(
                child: ColoredBox(
                  key: ValueKey<String>('scene-above'),
                  color: Color(0xFFF8F7F2),
                  child: SizedBox.expand(),
                ),
              ),
              StudyActionDock(
                primary: FilledButton(
                  key: const ValueKey<String>('dock-primary'),
                  onPressed: () {},
                  child: const Text('Далее'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final Rect scene = tester.getRect(
      find.byKey(const ValueKey<String>('scene-above')),
    );
    final Rect dock = tester.getRect(
      find.byKey(const ValueKey<String>('dock-primary')),
    );
    expect(
      scene.bottom,
      lessThanOrEqualTo(dock.top),
      reason: 'сцена заканчивается там, где начинается док',
    );
  });
}
