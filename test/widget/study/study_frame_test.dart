// REDESIGN-17 · Wave 3 · Study-каркас: сцена и геометрия (компонентные тесты).
//
// `StudyScene` задаёт тёплый canvas, колонку шириной Classic, верхнюю привязку
// содержимого (а не вертикальное центрирование) и слот нижнего дока, который
// не перекрывает прокручиваемую сцену. `StudyFrameMetrics` — единственный
// источник порогов 130 %/420 px и ширины колонки.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:tezo/ui/review/study_frame/study_frame_metrics.dart';
import 'package:tezo/ui/review/study_frame/study_scene.dart';
import 'package:tezo/ui/theme/app_theme.dart';
import 'package:tezo/ui/theme/app_tokens.dart';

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

Future<void> _pumpScene(
  WidgetTester tester, {
  required Widget child,
  Widget? dock,
  bool scrollable = true,
  Size size = const Size(390, 844),
  double textScale = 1,
}) async {
  _setView(tester, size: size, textScale: textScale);
  await tester.pumpWidget(
    MaterialApp(
      theme: AppTheme.light(),
      home: Scaffold(
        appBar: AppBar(toolbarHeight: 56, title: const Text('Study')),
        body: StudyScene(dock: dock, scrollable: scrollable, child: child),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  group('StudyFrameMetrics', () {
    test('ширина колонки = ширине сцены Classic (350 на телефоне, ≤ 880)', () {
      expect(StudyFrameMetrics.contentWidthFor(360), 320);
      expect(StudyFrameMetrics.contentWidthFor(390), 350);
      expect(StudyFrameMetrics.contentWidthFor(800), 768);
      expect(StudyFrameMetrics.contentWidthFor(1280), 880);
      expect(StudyFrameMetrics.contentWidthFor(2000), 880);
      expect(StudyFrameMetrics.maxContentWidth, 880);
    });

    test('порог колонки действий: 130 % или уже 420 px', () {
      expect(
        StudyFrameMetrics.stacksActions(textScale: 1.29, width: 430),
        isFalse,
      );
      expect(
        StudyFrameMetrics.stacksActions(textScale: 1.3, width: 430),
        isTrue,
      );
      expect(StudyFrameMetrics.stacksActions(textScale: 1, width: 419), isTrue);
      expect(
        StudyFrameMetrics.stacksActions(textScale: 1, width: 420),
        isFalse,
      );
      expect(StudyFrameMetrics.buttonHeight, 52);
      expect(StudyFrameMetrics.pagePadding, 20);
    });

    test('верхний отступ сцены 16, при 130–150 % — 12', () {
      expect(StudyFrameMetrics.topGap, 16);
      expect(StudyFrameMetrics.compactTopGap, 12);
    });
  });

  group('StudyScene', () {
    testWidgets('тёплый canvas сцены', (WidgetTester tester) async {
      await _pumpScene(tester, child: const SizedBox(height: 40));
      final ColorScheme scheme = Theme.of(tester.element(find.byType(Scaffold)))
          .colorScheme;
      final ColoredBox canvas = tester.widget<ColoredBox>(
        find.byKey(const ValueKey<String>('study-scene')),
      );
      expect(canvas.color, AppColors.deckCanvas(scheme));
    });

    testWidgets('содержимое прижато вверх, а не центрировано', (
      WidgetTester tester,
    ) async {
      await _pumpScene(
        tester,
        child: const SizedBox(key: ValueKey<String>('probe'), height: 40),
      );
      final Rect probe = tester.getRect(
        find.byKey(const ValueKey<String>('probe')),
      );
      expect(probe.top, closeTo(56 + StudyFrameMetrics.topGap, 1));
      expect(probe.top, lessThan(844 * 0.4));
    });

    testWidgets('колонка ограничена шириной сцены Classic', (
      WidgetTester tester,
    ) async {
      await _pumpScene(
        tester,
        size: const Size(800, 600),
        child: const SizedBox(key: ValueKey<String>('probe'), height: 40),
      );
      expect(
        tester.getSize(find.byKey(const ValueKey<String>('probe'))).width,
        closeTo(768, 1),
      );
    });

    testWidgets('сцена прокручивается, когда контент выше экрана', (
      WidgetTester tester,
    ) async {
      await _pumpScene(
        tester,
        child: Column(
          children: <Widget>[
            for (int index = 0; index < 40; index++)
              SizedBox(
                key: ValueKey<String>('probe-$index'),
                height: 40,
                child: Text('Строка $index'),
              ),
          ],
        ),
      );
      expect(
        tester.getRect(find.byKey(const ValueKey<String>('probe-0'))).top,
        closeTo(72, 1),
      );
      await tester.drag(
        find.byKey(const ValueKey<String>('study-scene-scroll')),
        const Offset(0, -600),
      );
      await tester.pumpAndSettle();
      final ScrollableState scrollable = tester.state<ScrollableState>(
        find.descendant(
          of: find.byKey(const ValueKey<String>('study-scene')),
          matching: find.byType(Scrollable),
        ),
      );
      expect(scrollable.position.pixels, greaterThan(0));
    });

    testWidgets('scrollable: false не создаёт прокрутку', (
      WidgetTester tester,
    ) async {
      await _pumpScene(
        tester,
        scrollable: false,
        child: const SizedBox(height: 40),
      );
      expect(
        find.descendant(
          of: find.byKey(const ValueKey<String>('study-scene')),
          matching: find.byType(Scrollable),
        ),
        findsNothing,
      );
    });

    testWidgets('док забирает высоту и не перекрывает сцену', (
      WidgetTester tester,
    ) async {
      await _pumpScene(
        tester,
        child: const SizedBox(height: 1200),
        dock: const SizedBox(key: ValueKey<String>('probe-dock'), height: 100),
      );
      final Rect dock = tester.getRect(
        find.byKey(const ValueKey<String>('probe-dock')),
      );
      final Rect viewport = tester.getRect(
        find.byKey(const ValueKey<String>('study-scene-scroll')),
      );
      expect(viewport.bottom, lessThanOrEqualTo(dock.top + 1));
      expect(dock.bottom, closeTo(844, 1));
    });

    testWidgets('360×150 %: верхняя привязка сохраняется, без overflow', (
      WidgetTester tester,
    ) async {
      await _pumpScene(
        tester,
        size: const Size(360, 800),
        textScale: 1.5,
        child: const Text('Вопрос, который должен читаться сверху вниз'),
      );
      expect(tester.takeException(), isNull);
      final Rect text = tester.getRect(find.textContaining('Вопрос'));
      expect(
        text.top,
        closeTo(56 + StudyFrameMetrics.compactTopGap, 1),
        reason: 'на 150 % верхний отступ сжимается до 12, но не центрируется',
      );
    });
  });
}
