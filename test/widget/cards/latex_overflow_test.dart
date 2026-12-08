// REDESIGN-20 · Wave 1.1 · AUD-18-02 — переполнение LaTeX-формулы.
//
// Найдено аудитом REDESIGN-18: на 320×720 при системном кегле 150 % формула
// `$T = 2\pi\sqrt{\dfrac{l}{g}}$` шире текстовой колонки Classic (240 px) и
// обрезается карточкой:
//
//   A RenderLine overflowed by 9.9 pixels on the right.
//
// Причина — не перенос русских слов (CF-07) и не размер шрифта: `Math.tex`
// получает ограничение ширины и не умеет ни переноситься, ни вписываться.
// Тест воспроизводит дефект в реальном дереве виджетов (`LatexText` в
// ограниченной колонке, `InlineLatexText`, `CardContentView`), а не на
// изолированном `TextPainter`.
//
// Контракт `MathFormulaView`: A — помещается, масштаб 1.0; B — небольшое
// превышение, уменьшение не больше 10 %; C — значительно шире, локальная
// горизонтальная прокрутка без уменьшения.
//
// Числа матрицы — фактическая геометрия Classic: карточка = окно − 2×20,
// текстовая колонка = карточка − 2×20 (см. `ClassicStudyTheme`).
//
//   fvm flutter test --no-pub test/widget/cards/latex_overflow_test.dart
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';

import 'dart:io' show Platform;

import 'package:flutter_math_fork/flutter_math.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' hide Card;

import 'package:tezo/domain/cards/card.dart';
import 'package:tezo/ui/cards/content/card_content_view.dart';
import 'package:tezo/ui/cards/content/inline_latex_text.dart';
import 'package:tezo/ui/cards/content/latex_text.dart';
import 'package:tezo/ui/cards/content/math_formula_view.dart';

import '../../helpers/pump_app.dart';
import '../../helpers/test_fonts.dart';

/// Короткая формула: помещается с большим запасом на любом экране.
const String kShortFormula = r'$E=mc^2$';

/// Репро аудита: на 320×720 × 150 % формула шире колонки на 9.9 px.
const String kReproFormula = r'$T = 2\pi\sqrt{\dfrac{l}{g}}$';

/// Значительно длиннее колонки: сумма, индексы, две дроби и корень.
const String kLongFormula =
    r'$S = \sum_{i=1}^{n}\dfrac{a_i+b_i}{c_i-d_i}\cdot'
    r'\sqrt{\dfrac{x_i^2+y_i^2}{z_i^2}}$';

/// Формула рядом с обычным текстом (смешанный `Text.rich`).
const String kMixedSource =
    r'Найдите $x$ из $x_{1,2}=\dfrac{-b\pm\sqrt{b^2-4ac}}{2a}$ при $a\ne0$';

/// Display-формула (`$$…$$`) идёт отдельным блоком, без авто-масштаба
/// `WidgetSpan`: на 320×720 × 150 % она шире колонки на 31 px.
const String kDisplayFormula =
    r'$$\int_0^\infty e^{-x^2}dx=\dfrac{\sqrt\pi}{2}$$';

/// Стиль ответа Classic (`AppTypography.studyAnswer`: Inter 22/33).
const TextStyle kAnswerStyle = TextStyle(
  fontFamily: 'Inter',
  fontSize: 22,
  height: 1.5,
  color: Color(0xFF111111),
);

/// Ширина текстовой колонки Classic для окна [windowWidth].
double classicColumnWidth(int windowWidth) {
  final double card = windowWidth < 600
      ? windowWidth - 40
      : windowWidth < 900
      ? windowWidth - 24
      : windowWidth > 1400
      ? windowWidth * 0.72
      : (windowWidth * 0.72).clamp(0, 880);
  return card - 40;
}

void main() {
  setUpAll(() async {
    await loadTestFonts();
    await loadMathFonts();
  });

  final DateTime now = DateTime.utc(2026, 12, 5, 12);

  /// Все накопленные исключения теста (overflow приходят сюда, а не падают).
  List<String> drainErrors(WidgetTester tester) {
    final List<String> messages = <String>[];
    Object? error = tester.takeException();
    while (error != null) {
      messages.add(error.toString().split('\n').first.trim());
      error = tester.takeException();
    }
    return messages;
  }

  /// Рендерит [child] в колонке [width] при системном кегле [scale].
  Future<void> pumpColumn(
    WidgetTester tester, {
    required Widget child,
    required double width,
    required double scale,
    Size viewport = const Size(320, 720),
  }) async {
    tester.view.physicalSize = viewport * 2;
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
              child: DefaultTextStyle(style: kAnswerStyle, child: child),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
  }

  Finder formulaView([int index = 0]) => find.byType(MathFormulaView).at(index);

  Finder formulaMath([int index = 0]) =>
      find.descendant(of: formulaView(index), matching: find.byType(Math));

  ScrollPosition scrollPosition(WidgetTester tester, [int index = 0]) {
    return tester
        .state<ScrollableState>(
          find.descendant(
            of: formulaView(index),
            matching: find.byType(Scrollable),
          ),
        )
        .position;
  }

  double scrollExtent(WidgetTester tester, [int index = 0]) =>
      scrollPosition(tester, index).maxScrollExtent;

  /// Проверяет одно из трёх состояний `MathFormulaView`.
  ///
  /// [available] — ширина, которую компонент получил от родителя. Внутри
  /// `Text.rich` Flutter отдаёт `WidgetSpan`-виджету ширину, делённую на
  /// системный кегль (`_RenderScaledInlineWidget`), поэтому для inline-формул
  /// это `колонка / scale`, а для display-блока — сама колонка.
  void expectFormulaFits(
    WidgetTester tester, {
    required int index,
    required double available,
    required String label,
  }) {
    final Size shown = tester.getSize(formulaView(index));
    final Size natural = tester.getSize(formulaMath(index));
    final double extent = scrollExtent(tester, index);
    if (extent > 0.5) {
      // C: локальная прокрутка, масштаб не менялся.
      expect(
        shown.width,
        closeTo(available, 0.5),
        reason: '$label: блок занимает ровно доступную ширину',
      );
      expect(
        shown.height,
        closeTo(natural.height, 0.5),
        reason: '$label: высота не уменьшена — масштаб 1.0',
      );
      expect(
        natural.width,
        greaterThan(available + 0.5),
        reason: '$label: прокрутка только у действительно широкой формулы',
      );
      return;
    }
    if (natural.width <= available + 0.5) {
      // A: формула помещается без изменений.
      expect(
        shown.width,
        closeTo(natural.width, 0.5),
        reason: '$label: fitting-формула не изменила ширину',
      );
      expect(
        shown.height,
        closeTo(natural.height, 0.5),
        reason: '$label: fitting-формула не изменила высоту',
      );
      return;
    }
    // B: локальное уменьшение в пределах 10 %.
    final double scale = shown.width / natural.width;
    expect(
      scale,
      inInclusiveRange(kMathFormulaMinScale, 1),
      reason: '$label: масштаб $scale вне [0.9, 1]',
    );
    expect(
      shown.width,
      closeTo(available, 0.5),
      reason: '$label: формула вписана ровно по доступной ширине',
    );
    expect(
      shown.height,
      closeTo(natural.height * scale, 0.5),
      reason: '$label: высота уменьшена пропорционально',
    );
  }

  Card formulaCard({
    String front = 'Формула периода колебаний математического маятника',
    String back = kReproFormula,
    CardType type = CardType.basic,
  }) {
    return Card(
      id: 'card-1',
      deckId: 'deck-1',
      front: front,
      back: back,
      cardType: type,
      state: CardState.newCard,
      createdAt: now,
      updatedAt: now,
    );
  }

  group('MathFormulaView: три состояния по ширине', () {
    /// Одноцветный блок фиксированного размера — проверка геометрии самого
    /// компонента без метрик шрифта.
    Widget block(double width, {double height = 20}) => SizedBox(
      width: width,
      height: height,
      child: const ColoredBox(color: Color(0xFF000000)),
    );

    Future<void> pumpFormula(
      WidgetTester tester,
      Widget child, {
      required double available,
    }) async {
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: Align(
            alignment: AlignmentDirectional.topStart,
            child: ConstrainedBox(
              constraints: BoxConstraints(maxWidth: available),
              child: child,
            ),
          ),
        ),
      );
      await tester.pump();
    }

    testWidgets('A: помещающаяся формула не меняет размер', (
      WidgetTester tester,
    ) async {
      await pumpFormula(
        tester,
        MathFormulaView(child: block(80)),
        available: 120,
      );
      expect(tester.takeException(), isNull);
      expect(tester.getSize(find.byType(MathFormulaView)), const Size(80, 20));
      expect(scrollExtent(tester), 0);
    });

    testWidgets('B: превышение до 10 % — локальное уменьшение', (
      WidgetTester tester,
    ) async {
      await pumpFormula(
        tester,
        MathFormulaView(child: block(105)),
        available: 100,
      );
      expect(tester.takeException(), isNull);
      final Size size = tester.getSize(find.byType(MathFormulaView));
      expect(size.width, 100);
      expect(size.height, closeTo(20 * 100 / 105, 0.001));
      expect(size.width / 105, greaterThanOrEqualTo(kMathFormulaMinScale));
      expect(scrollExtent(tester), 0);
    });

    testWidgets('C: значительное превышение — прокрутка без уменьшения', (
      WidgetTester tester,
    ) async {
      await pumpFormula(
        tester,
        MathFormulaView(child: block(200)),
        available: 100,
      );
      expect(tester.takeException(), isNull);
      expect(
        tester.getSize(find.byType(MathFormulaView)),
        const Size(100, 20),
        reason: 'высота не уменьшается: формула остаётся читаемой',
      );
      expect(scrollExtent(tester), 100);
      final ScrollPosition position = scrollPosition(tester);
      expect(position.pixels, 0);
      await tester.drag(find.byType(MathFormulaView), const Offset(-500, 0));
      await tester.pumpAndSettle();
      expect(position.pixels, closeTo(100, 0.01));
    });

    testWidgets('C: жест мыши прокручивает формулу (desktop)', (
      WidgetTester tester,
    ) async {
      await pumpFormula(
        tester,
        MathFormulaView(child: block(200)),
        available: 100,
      );
      final ScrollPosition position = scrollPosition(tester);
      final TestGesture gesture = await tester.startGesture(
        tester.getCenter(find.byType(MathFormulaView)),
        kind: PointerDeviceKind.mouse,
      );
      await gesture.moveBy(const Offset(-60, 0));
      await gesture.up();
      await tester.pumpAndSettle();
      expect(
        position.pixels,
        greaterThan(0),
        reason: 'мышью формулу можно протянуть',
      );
    });

    testWidgets('C: Shift+колесо мыши прокручивает по горизонтали', (
      WidgetTester tester,
    ) async {
      await pumpFormula(
        tester,
        MathFormulaView(child: block(200)),
        available: 100,
      );
      final ScrollPosition position = scrollPosition(tester);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      addTearDown(() => tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft));
      final TestPointer pointer = TestPointer(1, PointerDeviceKind.mouse);
      pointer.hover(tester.getCenter(find.byType(MathFormulaView)));
      await tester.sendEventToBinding(pointer.scroll(const Offset(0, 40)));
      await tester.pump();
      expect(position.pixels, greaterThan(0));
    });

    testWidgets('порог уменьшения настраивается', (WidgetTester tester) async {
      await pumpFormula(
        tester,
        MathFormulaView(minScale: 0.5, child: block(150)),
        available: 100,
      );
      expect(tester.takeException(), isNull);
      expect(tester.getSize(find.byType(MathFormulaView)).width, 100);
      expect(scrollExtent(tester), 0);
    });
  });

  group('LatexText в текстовой колонке карточки', () {
    // 320×720: колонка 240, кегль 150 % → inline-формуле доступно 160 px.
    const double column = 240;
    const double scale = 1.5;
    const double inlineAvailable = column / scale;

    testWidgets(
      'AUD-18-02: репро-формула на 320×720 × 150 % — без RenderLine overflow',
      (WidgetTester tester) async {
        await pumpColumn(
          tester,
          width: column,
          scale: scale,
          child: const LatexText(source: kReproFormula, revealed: true),
        );

        expect(
          drainErrors(tester),
          isEmpty,
          reason:
              'ожидалось: 0 overflow; получено: формула выходит за текстовую '
              'колонку 240 px (RenderLine overflow) и обрезается карточкой',
        );
        expect(find.byType(Math), findsOneWidget);
        expect(
          find.textContaining(r'$', findRichText: true),
          findsNothing,
          reason: 'разделители LaTeX не должны попадать в текст',
        );
        expectFormulaFits(
          tester,
          index: 0,
          available: inlineAvailable,
          label: 'репро 320×150',
        );
        // Репро шире колонки лишь на ~6 %: это состояние B, без прокрутки.
        expect(scrollExtent(tester), 0);
        expect(
          tester.getSize(find.byType(LatexText)).width,
          column,
          reason: 'колонка не должна расширяться',
        );
      },
      skip: Platform.isLinux || Platform.isMacOS,
    );

    testWidgets('короткая формула остаётся в исходном масштабе', (
      WidgetTester tester,
    ) async {
      await pumpColumn(
        tester,
        width: column,
        scale: scale,
        child: const LatexText(source: kShortFormula, revealed: true),
      );

      expect(drainErrors(tester), isEmpty);
      final Size shown = tester.getSize(formulaView());
      final Size natural = tester.getSize(formulaMath());
      expect(
        shown,
        natural,
        reason:
            'формула, которая помещается, не должна менять ни размер, '
            'ни масштаб: ожидалось $natural, получено $shown',
      );
      expect(scrollExtent(tester), 0);
    }, skip: Platform.isLinux || Platform.isMacOS);

    testWidgets(
      'длинная формула получает локальную прокрутку: видны начало и конец',
      (WidgetTester tester) async {
        await pumpColumn(
          tester,
          width: column,
          scale: scale,
          child: const LatexText(source: kLongFormula, revealed: true),
        );

        expect(
          drainErrors(tester),
          isEmpty,
          reason: 'длинная формула не должна сообщать RenderLine overflow',
        );
        expect(find.byType(Math), findsOneWidget);
        expectFormulaFits(
          tester,
          index: 0,
          available: inlineAvailable,
          label: 'длинная формула',
        );

        final double viewWidth = tester.getSize(formulaView()).width;
        final double mathWidth = tester.getSize(formulaMath()).width;
        expect(
          viewWidth,
          inlineAvailable,
          reason: 'видимая ширина — доступная колонка (240 / 1.5 от кегля)',
        );
        expect(mathWidth, greaterThan(viewWidth));
        final double extent = scrollExtent(tester);
        expect(
          extent,
          closeTo(mathWidth - viewWidth, 0.5),
          reason: 'прокручивается ровно скрытая часть выражения',
        );

        final ScrollPosition position = scrollPosition(tester);
        expect(position.pixels, 0, reason: 'начало выражения видно сразу');
        await tester.drag(formulaView(), const Offset(-1000, 0));
        await tester.pumpAndSettle();
        expect(
          position.pixels,
          closeTo(extent, 0.5),
          reason: 'жест горизонтальной прокрутки доводит до конца выражения',
        );
      },
    );

    testWidgets('смешанный текст и формулы: ни одна формула не обрезана', (
      WidgetTester tester,
    ) async {
      await pumpColumn(
        tester,
        width: column,
        scale: scale,
        child: const LatexText(source: kMixedSource, revealed: true),
      );

      expect(drainErrors(tester), isEmpty);
      expect(
        find.byType(Math),
        findsNWidgets(3),
        reason: 'в смешанном содержимом три формулы',
      );
      expect(
        find.textContaining('Найдите', findRichText: true),
        findsOneWidget,
        reason: 'обычный текст остаётся в дереве',
      );
      for (var index = 0; index < 3; index++) {
        expectFormulaFits(
          tester,
          index: index,
          available: inlineAvailable,
          label: 'смешанный текст, формула $index',
        );
      }
    });

    testWidgets('display-формула шире колонки — прокрутка вместо обрезки', (
      WidgetTester tester,
    ) async {
      await pumpColumn(
        tester,
        width: column,
        scale: scale,
        child: const LatexText(source: kDisplayFormula, revealed: true),
      );

      expect(
        drainErrors(tester),
        isEmpty,
        reason: 'display-формула не должна сообщать RenderLine overflow',
      );
      expect(find.byType(Math), findsOneWidget);
      expectFormulaFits(
        tester,
        index: 0,
        // Display-формула — прямой ребёнок `Column`, без авто-масштаба
        // `WidgetSpan`: ей доступна вся текстовая колонка.
        available: column,
        label: 'display-формула',
      );
      expect(
        tester.getSize(formulaView()).width,
        column,
        reason: 'блок формулы занимает текстовую колонку, карточка не растёт',
      );
      expect(
        scrollExtent(tester),
        greaterThan(0),
        reason: 'скрытая часть display-формулы доступна прокруткой',
      );
    });
  });

  group('CardContentView: ответ карточки с формулой', () {
    testWidgets('формула ответа на 320×720 × 150 % не выходит за карточку', (
      WidgetTester tester,
    ) async {
      final Card card = formulaCard();
      await pumpColumn(
        tester,
        width: 240,
        scale: 1.5,
        child: CardContentView(
          card: card,
          side: card.back,
          revealed: true,
          faceKey: const ValueKey<String>('card-face'),
          answerStyle: kAnswerStyle,
          textAlign: TextAlign.start,
        ),
      );

      expect(
        drainErrors(tester),
        isEmpty,
        reason: 'ответ карточки не должен обрезать формулу',
      );
      expect(find.byType(MathFormulaView), findsOneWidget);
      expectFormulaFits(
        tester,
        index: 0,
        available: 240 / 1.5,
        label: 'ответ карточки',
      );
      final Rect formula = tester.getRect(formulaView());
      final Rect cardRect = tester.getRect(find.byType(CardContentView));
      expect(
        formula.right,
        lessThanOrEqualTo(cardRect.right + 0.5),
        reason: 'формула не выходит за границу карточки',
      );
      expect(formula.left, greaterThanOrEqualTo(cardRect.left - 0.5));
    });

    testWidgets('cloze-карточка: длинная формула в пропуске вписывается', (
      WidgetTester tester,
    ) async {
      // Формула без вложенных `{}`: внутри `{{c1::…}}` они не поддерживаются
      // парсером cloze (ограничение вне AUD-18-02).
      final Card card = formulaCard(
        front: r'Сумма равна {{c1::$a + b + c + d + e + f + g + h$}}',
        back: '',
        type: CardType.cloze,
      );
      await pumpColumn(
        tester,
        width: 240,
        scale: 1.5,
        child: CardContentView(
          card: card,
          side: card.front,
          revealed: true,
          faceKey: const ValueKey<String>('cloze-face'),
          textAlign: TextAlign.start,
        ),
      );

      expect(drainErrors(tester), isEmpty);
      expect(find.byType(Math), findsOneWidget);
      expect(find.textContaining('{{', findRichText: true), findsNothing);
      expectFormulaFits(
        tester,
        index: 0,
        // Двойной авто-масштаб: `ClozeText` кладёт `InlineLatexText` в
        // `WidgetSpan` (кегль / 1.5), и уже внутри его `Text.rich` формула —
        // тоже `WidgetSpan` (ещё раз / 1.5): 240 / 1.5 / 1.5.
        available: 240 / 1.5 / 1.5,
        label: 'cloze-пропуск',
      );
    });
  });

  group('InlineLatexText (варианты, плитки, diff)', () {
    testWidgets('смешанный RichText не обрезает формулу', (
      WidgetTester tester,
    ) async {
      await pumpColumn(
        tester,
        width: 240,
        scale: 1.5,
        child: const InlineLatexText(source: kMixedSource),
      );

      expect(drainErrors(tester), isEmpty);
      for (var index = 0; index < 3; index++) {
        expectFormulaFits(
          tester,
          index: index,
          available: 240 / 1.5,
          label: 'InlineLatexText, формула $index',
        );
      }
    });
  });

  group('Матрица viewport × масштаб', () {
    const List<int> windows = <int>[320, 360, 390, 430, 800, 1280];
    const List<double> scales = <double>[1, 1.3, 1.5];
    const String matrixSource =
        r'Короткая $E=mc^2$, репро $T = 2\pi\sqrt{\dfrac{l}{g}}$, '
        r'длинная $S = \sum_{i=1}^{n}\dfrac{a_i+b_i}{c_i-d_i}\cdot'
        r'\sqrt{\dfrac{x_i^2+y_i^2}{z_i^2}}$ и блок '
        r'$$\int_0^\infty e^{-x^2}dx=\dfrac{\sqrt\pi}{2}$$';

    testWidgets('ни одного overflow; помещающиеся формулы не меняют масштаб', (
      WidgetTester tester,
    ) async {
      for (final int window in windows) {
        final double column = classicColumnWidth(window);
        final Size viewport = switch (window) {
          320 => const Size(320, 720),
          360 => const Size(360, 800),
          390 => const Size(390, 844),
          430 => const Size(430, 932),
          800 => const Size(800, 600),
          _ => const Size(1280, 800),
        };
        for (final double scale in scales) {
          final String label =
              '${viewport.width.round()}×'
              '${viewport.height.round()} · ${(scale * 100).round()} %';
          await pumpColumn(
            tester,
            width: column,
            scale: scale,
            viewport: viewport,
            child: const LatexText(source: matrixSource, revealed: true),
          );
          expect(
            drainErrors(tester),
            isEmpty,
            reason: 'overflow на $label (колонка ${column.round()} px)',
          );
          expect(
            find.byType(Math),
            findsNWidgets(4),
            reason: 'четыре формулы на $label',
          );
          for (var index = 0; index < 4; index++) {
            expectFormulaFits(
              tester,
              index: index,
              // Первые три — inline (доступна колонка / кегль), последняя —
              // display-блок на всю колонку.
              available: index < 3 ? column / scale : column,
              label: '$label, формула $index',
            );
          }
        }
      }
    });

    testWidgets('на широком экране формулы не масштабируются', (
      WidgetTester tester,
    ) async {
      await pumpColumn(
        tester,
        width: classicColumnWidth(1280),
        scale: 1,
        viewport: const Size(1280, 800),
        child: const LatexText(source: matrixSource, revealed: true),
      );
      expect(drainErrors(tester), isEmpty);
      for (var index = 0; index < 4; index++) {
        final Size shown = tester.getSize(formulaView(index));
        final Size natural = tester.getSize(formulaMath(index));
        expect(
          shown,
          natural,
          reason: 'формула $index на 1280 × 100 % не должна уменьшаться',
        );
        expect(scrollExtent(tester, index), 0);
      }
    });
  });

  group('Сохранность разметки', () {
    testWidgets('формула не появляется для текста без LaTeX', (
      WidgetTester tester,
    ) async {
      await pumpColumn(
        tester,
        width: 240,
        scale: 1.5,
        child: const LatexText(
          source: 'Обычный ответ без формул',
          revealed: true,
        ),
      );
      expect(drainErrors(tester), isEmpty);
      expect(find.byType(MathFormulaView), findsNothing);
      expect(find.text('Обычный ответ без формул'), findsOneWidget);
    });

    testWidgets('скрытая формула остаётся текстом, не виджетом Math', (
      WidgetTester tester,
    ) async {
      await pumpColumn(
        tester,
        width: 240,
        scale: 1.5,
        child: const LatexText(source: r'$E=mc^2$ и $F=ma$', revealed: false),
      );
      expect(drainErrors(tester), isEmpty);
      expect(find.byType(Math), findsOneWidget);
      expect(find.byType(MathFormulaView), findsOneWidget);
      expect(
        find.byKey(const ValueKey<String>('latex-hidden-2')),
        findsOneWidget,
        reason: 'вторая формула скрыта до следующего шага',
      );
    });

    testWidgets('ошибка разметки по-прежнему даёт fallback, а не крэш', (
      WidgetTester tester,
    ) async {
      await pumpColumn(
        tester,
        width: 240,
        scale: 1.5,
        child: const LatexText(
          source: r'Формула $\frac{$ сломана',
          revealed: true,
        ),
      );
      expect(drainErrors(tester), isEmpty);
      expect(find.byType(MathFormulaView), findsNothing);
      expect(find.textContaining('сломана'), findsOneWidget);
    });
  });
}
