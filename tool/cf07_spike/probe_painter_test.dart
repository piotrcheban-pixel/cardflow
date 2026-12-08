// CF-07 spike, проба painter-а: геометрия, resize, semantics, hit testing,
// maxLines, RichText, WidgetSpan.
//
//   fvm flutter test tool/cf07_spike/probe_painter_test.dart --no-pub
import 'package:flutter/gestures.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'hyphenating_text_prototype.dart';
import 'soft_hyphenator_prototype.dart';
import 'spike_support.dart';

Widget _host(Widget child, {double textScale = 1}) {
  return MaterialApp(
    home: Scaffold(
      body: Builder(
        builder: (BuildContext context) {
          return MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: TextScaler.linear(textScale)),
            child: Directionality(
              textDirection: TextDirection.ltr,
              child: DefaultTextStyle(
                style: spikeQuestionStyle(),
                child: Align(alignment: Alignment.topLeft, child: child),
              ),
            ),
          );
        },
      ),
    ),
  );
}

void main() {
  setUpAll(loadSpikeFonts);

  testWidgets('painter: дефис на реальном переносе, координаты в колонке', (
    WidgetTester tester,
  ) async {
    HyphenLayout? captured;
    const double width = 240;
    await tester.pumpWidget(
      _host(
        SizedBox(
          width: width,
          child: HyphenatingText(
            text: 'высокотемпературная',
            onLayout: (HyphenLayout layout, Size size) => captured = layout,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final HyphenLayout layout = captured!;
    spikeLog(
      'width=$width lines=${layout.lineCount} softBreaks=${layout.softBreaks} '
      'marks=${layout.marks.length} tight=${layout.tightMarks} '
      'overhangMax=${layout.overhangMax.toStringAsFixed(2)}',
    );
    expect(layout.marks, isNotEmpty, reason: 'должен быть видимый дефис');
    expect(layout.marks.length, layout.softBreaks);
    for (final HyphenMark mark in layout.marks) {
      expect(mark.x, lessThanOrEqualTo(width + 1));
      expect(mark.top, greaterThanOrEqualTo(-0.01));
      expect(mark.baseline, greaterThan(0));
    }
  });

  testWidgets('painter: нет дефиса, если слово помещается целиком', (
    WidgetTester tester,
  ) async {
    HyphenLayout? captured;
    await tester.pumpWidget(
      _host(
        SizedBox(
          width: 400,
          child: HyphenatingText(
            text: 'высокотемпературная',
            onLayout: (HyphenLayout layout, Size size) => captured = layout,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(captured!.lineCount, 1);
    expect(captured!.marks, isEmpty);
  });

  testWidgets('painter: resize пересчитывает дефисы (нет «застрявших»)', (
    WidgetTester tester,
  ) async {
    double width = 240;
    late StateSetter setState;
    HyphenLayout? captured;
    await tester.pumpWidget(
      _host(
        StatefulBuilder(
          builder: (BuildContext context, StateSetter setter) {
            setState = setter;
            return SizedBox(
              width: width,
              child: HyphenatingText(
                text: 'высокотемпературная',
                onLayout: (HyphenLayout layout, Size size) => captured = layout,
              ),
            );
          },
        ),
      ),
    );
    await tester.pumpAndSettle();
    final int wideMarks = captured!.marks.length;
    final int wideLines = captured!.lineCount;
    expect(wideMarks, greaterThan(0));

    setState(() => width = 400);
    await tester.pumpAndSettle();
    expect(captured!.lineCount, 1, reason: 'после расширения слово целиком');
    expect(captured!.marks, isEmpty, reason: 'старые дефисы не остаются');
    expect(captured!.marks.length, isNot(wideMarks));
    spikeLog('resize: было $wideLines строк / $wideMarks дефисов, стало 1 / 0');
  });

  testWidgets('painter: 150 % масштаб', (WidgetTester tester) async {
    HyphenLayout? captured;
    const double width = 240;
    await tester.pumpWidget(
      _host(
        SizedBox(
          width: width,
          child: HyphenatingText(
            text: 'сверхпроводимость',
            onLayout: (HyphenLayout layout, Size size) => captured = layout,
          ),
        ),
        textScale: 1.5,
      ),
    );
    await tester.pumpAndSettle();
    final HyphenLayout layout = captured!;
    spikeLog(
      '150%: lines=${layout.lineCount} breaks=${layout.softBreaks} '
      'marks=${layout.marks.length} tight=${layout.tightMarks} '
      'overhang=${layout.overhangMax.toStringAsFixed(2)}',
    );
    expect(layout.marks, isNotEmpty);
    // Текст не должен вылезать за ширину колонки (кроме дефиса).
    final Size size = tester.getSize(find.byType(HyphenatingText));
    expect(size.width, lessThanOrEqualTo(width));
  });

  testWidgets('semantics: метка без U+00AD', (WidgetTester tester) async {
    final SemanticsHandle handle = tester.ensureSemantics();
    const String text = 'высокотемпературная';
    await tester.pumpWidget(
      _host(
        SizedBox(
          width: 240,
          child: HyphenatingText(text: text, key: const Key('hyphen-text')),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final SemanticsNode node = tester.getSemantics(
      find.byKey(const Key('hyphen-text')),
    );
    spikeLog('semantics label="${node.label}"');
    expect(node.label.contains(kSoftHyphen), isFalse);
    expect(node.label, contains('высокотемпературная'));
    handle.dispose();
  });

  testWidgets('semantics: без override виден U+00AD (фиксация проблемы)', (
    WidgetTester tester,
  ) async {
    final SemanticsHandle handle = tester.ensureSemantics();
    await tester.pumpWidget(
      _host(
        SizedBox(
          width: 240,
          child: HyphenatingText(
            text: 'высокотемпературная',
            semanticOverride: false,
            key: const Key('raw-text'),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final SemanticsNode node = tester.getSemantics(find.byType(Text));
    spikeLog('semantics без override: "${node.label}"');
    expect(node.label.contains(kSoftHyphen), isTrue);
    handle.dispose();
  });

  testWidgets('hit testing: тап проходит сквозь painter', (
    WidgetTester tester,
  ) async {
    int taps = 0;
    await tester.pumpWidget(
      _host(
        SizedBox(
          width: 240,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => taps++,
            child: const HyphenatingText(text: 'высокотемпературная'),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byType(HyphenatingText));
    await tester.pump();
    expect(taps, 1);
  });

  testWidgets('maxLines/ellipsis: на обрезанной строке дефиса нет', (
    WidgetTester tester,
  ) async {
    HyphenLayout? captured;
    await tester.pumpWidget(
      _host(
        SizedBox(
          width: 140,
          child: HyphenatingText(
            text: 'Сверхпроводимость наблюдается у ряда металлов при низких температурах.',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            onLayout: (HyphenLayout layout, Size size) => captured = layout,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    spikeLog(
      'maxLines=1: lines=${captured!.lineCount} marks=${captured!.marks.length}',
    );
    expect(captured!.marks, isEmpty);
  });

  testWidgets('RichText: два стиля в одном span-дереве', (
    WidgetTester tester,
  ) async {
    HyphenLayout? captured;
    const TextSpan span = TextSpan(
      children: <InlineSpan>[
        TextSpan(text: 'Сверхпроводимость '),
        TextSpan(
          text: 'высокотемпературная',
          style: TextStyle(fontWeight: FontWeight.w800),
        ),
        TextSpan(text: ' и '),
        TextSpan(
          text: 'низкотемпературная',
          style: TextStyle(fontStyle: FontStyle.italic),
        ),
        TextSpan(text: ' фазы.'),
      ],
    );
    await tester.pumpWidget(
      _host(
        SizedBox(
          width: 280,
          child: HyphenatingSpanText(
            span: span,
            onLayout: (HyphenLayout layout, Size size) => captured = layout,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    spikeLog(
      'richtext: lines=${captured!.lineCount} breaks=${captured!.softBreaks} '
      'marks=${captured!.marks.length}',
    );
    expect(captured!.marks, isNotEmpty);
    expect(find.byType(RichText), findsWidgets);
  });

  testWidgets('WidgetSpan (LaTeX/cloze): перенос не применяется', (
    WidgetTester tester,
  ) async {
    const TextSpan span = TextSpan(
      children: <InlineSpan>[
        TextSpan(text: 'высокотемпературная '),
        WidgetSpan(child: SizedBox(width: 10, height: 10)),
        TextSpan(text: ' формула'),
      ],
    );
    expect(insertSoftHyphensInSpan(span), isNull);
    await tester.pumpWidget(
      _host(SizedBox(width: 240, child: HyphenatingSpanText(span: span))),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.byType(CustomPaint), findsWidgets);
  });

  testWidgets('RichText с распознавателем: override убирает действие ссылки', (
    WidgetTester tester,
  ) async {
    final SemanticsHandle handle = tester.ensureSemantics();
    final TapGestureRecognizer recognizer = TapGestureRecognizer();
    addTearDown(recognizer.dispose);
    final TextSpan span = TextSpan(
      children: <InlineSpan>[
        const TextSpan(text: 'См. '),
        TextSpan(text: 'высокотемпературная ссылка', recognizer: recognizer),
        const TextSpan(text: ' и всё.'),
      ],
    );
    await tester.pumpWidget(
      _host(
        SizedBox(
          width: 240,
          child: HyphenatingSpanText(
            span: span,
            key: const Key('semantic-link'),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final SemanticsNode node = tester.getSemantics(
      find.byKey(const Key('semantic-link')),
    );
    final SemanticsData data = node.getSemanticsData();
    spikeLog(
      'link semantics: label="${data.label}" '
      'tap=${data.hasAction(SemanticsAction.tap)}',
    );
    expect(data.label.contains(kSoftHyphen), isFalse);
    expect(
      data.hasAction(SemanticsAction.tap),
      isFalse,
      reason: 'override исключает семантику вложенной ссылки',
    );
    handle.dispose();
  });

  test('advance U+00AD и дефиса по шрифтам', () {
    for (final String family in <String>['Manrope', 'Inter', 'OpenDyslexic']) {
      final TextStyle style = spikeStyleFor(family);
      double widthOf(String text) {
        final TextPainter painter = TextPainter(
          text: TextSpan(text: text, style: style),
          textDirection: TextDirection.ltr,
          locale: const Locale('ru'),
        )..layout();
        final double width = painter.width;
        painter.dispose();
        return width;
      }

      final double base = widthOf('высокотемпературная');
      final String sh = insertSoftHyphens('высокотемпературная');
      final double withSh = widthOf(sh);
      final double dash = widthOf('-');
      final int shCount = softHyphenPositions(sh).length;
      final double perSh = shCount == 0 ? 0 : (withSh - base) / shCount;
      spikeLog(
        '$family: base=${base.toStringAsFixed(2)} soft=${withSh.toStringAsFixed(2)} '
        'dash=${dash.toStringAsFixed(2)} SH=$shCount perSH=${perSh.toStringAsFixed(3)}',
      );
      expect(dash, greaterThan(0));
    }
  });
}
