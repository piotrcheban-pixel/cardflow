// REDESIGN-20 · AUD-18-02 — воспроизводимый замер ширины формулы.
//
//   fvm flutter test --no-pub tool/redesign20_spike/measure_test.dart
//
// Только измерение: не входит в CI и не меняет `lib/`. Печатает фактическую
// ширину формулы (в координатах `WidgetSpan`) при разных масштабах — на этих
// числах построены тесты `test/widget/cards/latex_overflow_test.dart` и
// решение AUD-18-02 (колонка 240 px, кегль 150 % → формула шире на 9.9 px).
import 'package:flutter_math_fork/flutter_math.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' hide Card;

import 'package:tezo/ui/cards/content/latex_text.dart';

import '../../test/helpers/pump_app.dart';
import '../../test/helpers/test_fonts.dart';

void main() {
  setUpAll(() async {
    await loadTestFonts();
    await loadMathFonts();
  });

  Future<void> measure(
    WidgetTester tester,
    String source, {
    required double width,
    required double scale,
    double fontSize = 22,
  }) async {
    tester.view.physicalSize = const Size(320, 720) * 2;
    tester.view.devicePixelRatio = 2;
    tester.platformDispatcher.textScaleFactorTestValue = scale;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

    await tester.pumpWidget(
      appWithHome(
        overrides: const [],
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: width,
              child: DefaultTextStyle(
                style: TextStyle(
                  fontSize: fontSize,
                  height: 1.5,
                  color: const Color(0xFF111111),
                ),
                child: LatexText(source: source, revealed: true),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    Object? error = tester.takeException();
    final StringBuffer errors = StringBuffer();
    while (error != null) {
      errors.write('${error.toString().split('\n').first} | ');
      error = tester.takeException();
    }
    final Finder math = find.byType(Math).first;
    final Size mathSize = tester.getSize(math);
    debugPrint(
      'MEASURE width=$width scale=$scale source=$source '
      'math=(${mathSize.width.toStringAsFixed(1)},'
      '${mathSize.height.toStringAsFixed(1)}) '
      'errors=${errors.isEmpty ? 'none' : errors.toString().trim()}',
    );
  }

  testWidgets('замер: репро', (WidgetTester tester) async {
    for (final double scale in <double>[1, 1.3, 1.5]) {
      await measure(
        tester,
        r'$T = 2\pi\sqrt{\dfrac{l}{g}}$',
        width: 240,
        scale: scale,
      );
    }
  });

  testWidgets('замер: короткая', (WidgetTester tester) async {
    await measure(tester, r'$E=mc^2$', width: 240, scale: 1.5);
  });

  testWidgets('замер: длинная', (WidgetTester tester) async {
    await measure(
      tester,
      r'$S = \sum_{i=1}^{n}\dfrac{a_i+b_i}{c_i-d_i}\cdot'
      r'\sqrt{\dfrac{x_i^2+y_i^2}{z_i^2}}$',
      width: 240,
      scale: 1.5,
    );
  });

  testWidgets('замер: display', (WidgetTester tester) async {
    await measure(
      tester,
      r'$$\int_0^\infty e^{-x^2}dx=\dfrac{\sqrt\pi}{2}$$',
      width: 240,
      scale: 1.5,
    );
  });
}
