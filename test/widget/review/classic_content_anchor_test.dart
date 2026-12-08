import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:tezo/ui/review/classic/classic_study_card.dart';
import 'package:tezo/ui/review/classic/classic_study_theme.dart';

/// CF-22: контракт верхней привязки короткого содержимого.
///
/// Проверяет сам критерий «короткое/длинное»: решение принимается по
/// фактической высоте после раскладки, а не по числу символов, поэтому
/// ширина, кегль и переносы учтены. Функция непрерывна по высоте содержимого:
/// у границы нет скачка, почти полная область остаётся центрированной, а
/// переполнение начинается от верхнего края и прокручивается.
void main() {
  const double viewport = 400;
  const double inset = ClassicStudyTheme.shortContentTopInset;
  const double width = 300;

  test('утверждённый верхний отступ — 24–32 px из регистра CF-22', () {
    expect(inset, inInclusiveRange(24, 32));
  });

  Future<_Body> pumpBody(
    WidgetTester tester, {
    required double childHeight,
    double anchorInset = inset,
    bool centerContent = false,
  }) async {
    final ScrollController controller = ScrollController();
    addTearDown(controller.dispose);
    const Key childKey = ValueKey<String>('cf22-child');
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: width,
              height: viewport,
              child: ClassicScrollBody(
                controller: controller,
                fadeColor: Colors.white,
                centerContent: centerContent,
                shortContentTopInset: anchorInset,
                child: SizedBox(key: childKey, width: 120, height: childHeight),
              ),
            ),
          ),
        ),
      ),
    );
    final Rect body = tester.getRect(find.byType(ClassicScrollBody));
    final Rect child = tester.getRect(find.byKey(childKey));
    return _Body(
      topInset: child.top - body.top,
      leftInset: child.left - body.left,
      maxScroll: controller.hasClients
          ? controller.position.maxScrollExtent
          : 0,
    );
  }

  testWidgets('короткое содержимое — верхний отступ, без прокрутки', (
    WidgetTester tester,
  ) async {
    final _Body body = await pumpBody(tester, childHeight: 80);
    expect(body.topInset, closeTo(inset, 0.01));
    expect(body.maxScroll, lessThanOrEqualTo(0.01));
    expect(
      body.leftInset,
      closeTo((width - 120) / 2, 0.01),
      reason: 'горизонтальное центрирование сохраняется',
    );
  });

  testWidgets('почти полная область сохраняет прежнее центрирование', (
    WidgetTester tester,
  ) async {
    // Запас 30 px < 2 × 32: до CF-22 такой текст центрировался, и это
    // поведение не меняется — иначе длинный вопрос «прыгнул» бы вниз.
    final _Body body = await pumpBody(tester, childHeight: viewport - 30);
    expect(body.topInset, closeTo(15, 0.01));
    expect(body.maxScroll, lessThanOrEqualTo(0.01));
  });

  testWidgets('граница 2 × отступ: ровно 32 px без скачка', (
    WidgetTester tester,
  ) async {
    final _Body atBoundary = await pumpBody(
      tester,
      childHeight: viewport - inset * 2,
    );
    expect(atBoundary.topInset, closeTo(inset, 0.01));

    await tester.pumpWidget(const SizedBox.shrink());
    final _Body belowBoundary = await pumpBody(
      tester,
      childHeight: viewport - inset * 2 + 1,
    );
    expect(belowBoundary.topInset, closeTo(inset - 0.5, 0.01));
    expect(
      (belowBoundary.topInset - atBoundary.topInset).abs(),
      lessThanOrEqualTo(0.5),
      reason: 'на границе нет скачка: соседние вопросы не «прыгают»',
    );
  });

  testWidgets('переполнение: содержимое у верхнего края и прокрутка', (
    WidgetTester tester,
  ) async {
    final _Body body = await pumpBody(tester, childHeight: viewport + 60);
    expect(body.topInset, closeTo(0, 0.01));
    expect(body.maxScroll, closeTo(60, 0.01));
  });

  testWidgets('без флага (Practice/изображение) — прежнее центрирование', (
    WidgetTester tester,
  ) async {
    final _Body body = await pumpBody(
      tester,
      childHeight: 80,
      anchorInset: 0,
      centerContent: true,
    );
    expect(body.topInset, closeTo((viewport - 80) / 2, 0.01));
    expect(body.maxScroll, lessThanOrEqualTo(0.01));
  });
}

class _Body {
  const _Body({
    required this.topInset,
    required this.leftInset,
    required this.maxScroll,
  });

  final double topInset;
  final double leftInset;
  final double maxScroll;
}
