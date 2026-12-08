import 'package:flutter_math_fork/flutter_math.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:tezo/ui/cards/content/math_formula_view.dart';

import '../../helpers/pump_app.dart';
import '../../helpers/test_fonts.dart';

/// P3-07 (REDESIGN-30): горизонтальная прокрутка формулы должна быть заметна.
///
/// Контракт: индикатор появляется **только** когда формула шире видимой
/// области; в начале подсказывает продолжение справа, в середине — в обе
/// стороны, в конце — слева. Короткие формулы (состояния A и B) не меняются:
/// маски нет вовсе, размеры и высота формулы те же.
void main() {
  setUpAll(() async {
    await loadTestFonts();
    await loadMathFonts();
  });

  const String longTex =
      r'\frac{a_1 + a_2 + a_3 + a_4}{b_1 + b_2 + b_3} = \sum_{i=1}^{n} x_i^2 '
      r'+ \int_{0}^{1} f(x)\,dx + \sqrt{\alpha^2 + \beta^2 + \gamma^2}';

  Future<void> pumpFormula(
    WidgetTester tester, {
    required String tex,
    double width = 240,
  }) async {
    tester.view.physicalSize = const Size(600, 400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      appWithHome(
        overrides: const [],
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: width,
              child: MathFormulaView(
                child: Math.tex(tex, textStyle: const TextStyle(fontSize: 20)),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Finder fade() =>
      find.byKey(const ValueKey<String>('math-formula-scroll-fade'));

  MathFormulaScrollFade maskOf(WidgetTester tester) =>
      tester.widget<MathFormulaScrollFade>(find.byType(MathFormulaScrollFade));

  Finder horizontalScrollable() => find
      .descendant(
        of: find.byType(MathFormulaView),
        matching: find.byType(SingleChildScrollView),
      )
      .first;

  group('mathFormulaFadeFractions', () {
    test('прокручивать нечего — индикатора нет', () {
      expect(mathFormulaFadeFractions(pixels: 0, maxScrollExtent: 0), (
        leading: 1.0,
        trailing: 1.0,
      ));
      expect(
        mathFormulaFadeFractions(pixels: 0, maxScrollExtent: double.infinity),
        (leading: 1.0, trailing: 1.0),
      );
    });

    test('начало: продолжение справа', () {
      expect(mathFormulaFadeFractions(pixels: 0, maxScrollExtent: 120), (
        leading: 1.0,
        trailing: 0.0,
      ));
    });

    test('середина: продолжение в обе стороны', () {
      expect(mathFormulaFadeFractions(pixels: 60, maxScrollExtent: 120), (
        leading: 0.0,
        trailing: 0.0,
      ));
    });

    test('конец: продолжение слева', () {
      expect(mathFormulaFadeFractions(pixels: 120, maxScrollExtent: 120), (
        leading: 0.0,
        trailing: 1.0,
      ));
    });

    test('переход плавный, без скачка на первых пикселях', () {
      final (leading: double l1, trailing: _) = mathFormulaFadeFractions(
        pixels: 12,
        maxScrollExtent: 120,
      );
      expect(l1, closeTo(0.5, 1e-9));
      final (leading: double l2, trailing: _) = mathFormulaFadeFractions(
        pixels: 120,
        maxScrollExtent: 120,
      );
      expect(l2, 0);
      // Смещение за пределы диапазона не даёт отрицательных значений.
      expect(
        mathFormulaFadeFractions(pixels: 500, maxScrollExtent: 120).leading,
        0,
      );
    });
  });

  testWidgets('короткая формула: индикатора нет, состояние A не изменилось', (
    WidgetTester tester,
  ) async {
    await pumpFormula(tester, tex: r'\alpha + \beta = \gamma');
    expect(fade(), findsNothing);
    expect(horizontalScrollable(), findsOneWidget);
    final ScrollPosition position = tester
        .state<ScrollableState>(
          find
              .descendant(
                of: find.byType(MathFormulaView),
                matching: find.byType(Scrollable),
              )
              .first,
        )
        .position;
    expect(position.maxScrollExtent, 0);
  });

  testWidgets('длинная формула: края подсказывают прокрутку', (
    WidgetTester tester,
  ) async {
    await pumpFormula(tester, tex: longTex);
    // После первого кадра компонент знает о прокручиваемости.
    await tester.pumpAndSettle();
    expect(fade(), findsOneWidget, reason: 'нет индикатора у длинной формулы');
    expect(
      maskOf(tester).trailing,
      0,
      reason: 'в начале справа есть продолжение',
    );
    expect(maskOf(tester).leading, 1, reason: 'слева прокручивать некуда');

    final Finder scrollable = horizontalScrollable();
    await tester.drag(scrollable, const Offset(-80, 0));
    await tester.pumpAndSettle();
    expect(maskOf(tester).trailing, 0);
    expect(
      maskOf(tester).leading,
      0,
      reason: 'после прокрутки слева тоже есть содержимое',
    );

    await tester.drag(scrollable, const Offset(-2000, 0));
    await tester.pumpAndSettle();
    expect(maskOf(tester).leading, 0, reason: 'в конце слева есть продолжение');
    expect(maskOf(tester).trailing, 1, reason: 'справа содержимого больше нет');

    await tester.drag(scrollable, const Offset(2000, 0));
    await tester.pumpAndSettle();
    expect(maskOf(tester).leading, 1, reason: 'возврат в начало');
    expect(maskOf(tester).trailing, 0);
  });

  testWidgets('индикатор не меняет размер формулы и не перехватывает тап', (
    WidgetTester tester,
  ) async {
    await pumpFormula(tester, tex: longTex);
    await tester.pumpAndSettle();
    final Size withFade = tester.getSize(find.byType(MathFormulaView));

    // Тап по формуле доходит до дерева (маска не создаёт hit-test преграду).
    await tester.tap(find.byType(MathFormulaView), warnIfMissed: false);
    expect(tester.takeException(), isNull);

    // Прокрутка не пересобирает высоту: тот же размер после сдвига.
    await tester.drag(horizontalScrollable(), const Offset(-60, 0));
    await tester.pumpAndSettle();
    expect(fade(), findsOneWidget);
    expect(tester.getSize(find.byType(MathFormulaView)), withFade);
  });

  testWidgets('вертикальный жест над формулой прокручивает страницу', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(400, 600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      appWithHome(
        overrides: const [],
        home: Scaffold(
          body: SingleChildScrollView(
            child: Column(
              children: <Widget>[
                SizedBox(
                  width: 240,
                  child: MathFormulaView(
                    child: Math.tex(
                      longTex,
                      textStyle: const TextStyle(fontSize: 20),
                    ),
                  ),
                ),
                const SizedBox(height: 1200),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(fade(), findsOneWidget);
    final ScrollPosition page = tester
        .state<ScrollableState>(find.byType(Scrollable).first)
        .position;
    expect(page.pixels, 0);
    // Жест начинается на формуле; вертикальная прокрутка принадлежит странице.
    await tester.drag(find.byType(MathFormulaView), const Offset(0, -200));
    await tester.pumpAndSettle();
    expect(
      page.pixels,
      greaterThan(0),
      reason: 'вертикальный жест должен достаться странице',
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('тёмная тема: маска строится и не падает', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(600, 400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData.dark(),
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 240,
              child: MathFormulaView(
                child: Math.tex(
                  longTex,
                  textStyle: const TextStyle(fontSize: 20),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(fade(), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
