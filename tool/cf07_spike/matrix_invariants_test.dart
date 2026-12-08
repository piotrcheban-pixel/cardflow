// CF-07 spike: полная матрица инвариантов переноса (без PNG).
//
// Раскладка выполняется тем же кодом, что и painter (`analyzeHyphenLayout`),
// поэтому цифры совпадают с виджетами.
//
//   fvm flutter test tool/cf07_spike/matrix_invariants_test.dart --no-pub
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'hyphenating_text_prototype.dart';
import 'soft_hyphenator_prototype.dart';
import 'spike_content.dart';
import 'spike_support.dart';

const List<double> _windows = <double>[320, 360, 390, 430, 800];
const List<double> _scales = <double>[1, 1.3, 1.5];
const List<String> _families = <String>['Manrope', 'Inter', 'OpenDyslexic'];

InlineSpan _richSpan() {
  final List<InlineSpan> spans = <InlineSpan>[];
  for (final (String text, bool bold, bool italic) in kEmphasisSpans) {
    spans.add(
      TextSpan(
        text: text,
        style: TextStyle(
          fontWeight: bold ? FontWeight.w800 : FontWeight.w400,
          fontStyle: italic ? FontStyle.italic : FontStyle.normal,
        ),
      ),
    );
  }
  return TextSpan(children: spans);
}

String _plainTextOf(SpikeCase item) {
  if (item.kind == SpikeContentKind.rich) {
    return kEmphasisSpans.map(((String, bool, bool) e) => e.$1).join();
  }
  return item.text;
}

void main() {
  setUpAll(loadSpikeFonts);

  test('матрица: ширины × масштабы × шрифты × 13 типов содержимого', () {
    final List<String> rows = <String>[
      tsvRow(<Object?>[
        'family',
        'window',
        'textWidth',
        'scale',
        'case',
        'kind',
        'plainLines',
        'plainCharBreaks',
        'softBreaks',
        'marks',
        'tightMarks',
        'overhangMax',
        'hyphenatedLines',
        'charBreaksAfter',
        'lineOverflow',
        'shCount',
        'dashAdvance',
        'overhangP50',
        'ok',
      ]),
    ];
    int totalBreaks = 0;
    int totalMarks = 0;
    int totalTight = 0;
    int totalCharBreaksBefore = 0;
    int totalPlainLines = 0;
    int totalHyphenatedLines = 0;
    int totalCharBreaksAfter = 0;
    int lineOverflows = 0;
    int violations = 0;
    double worstOverhang = 0;
    final List<double> allOverhangs = <double>[];

    for (final String family in _families) {
      final TextStyle style = spikeStyleFor(family);
      for (final double scale in _scales) {
        final TextScaler scaler = TextScaler.linear(scale);
        for (final double window in _windows) {
          final double width = spikeTextWidth(window);
          for (final SpikeCase item in allCases()) {
            final String text = _plainTextOf(item);
            final String hyphenated = insertSoftHyphens(text);
            final int shCount = softHyphenPositions(hyphenated).length;
            final bool hyphenatable =
                item.kind == SpikeContentKind.plain ||
                item.kind == SpikeContentKind.rich;
            final InlineSpan plainSpan = item.kind == SpikeContentKind.rich
                ? _richSpan()
                : TextSpan(text: text, style: style);
            final InlineSpan shSpan = item.kind == SpikeContentKind.rich
                ? (insertSoftHyphensInSpan(plainSpan) ?? plainSpan)
                : TextSpan(text: hyphenated, style: style);

            // Исходное поведение: разрывы по символам внутри слов.
            final List<SpikeLine> plainLines = probeLines(
              text: text,
              style: style,
              maxWidth: width,
              textScaler: scaler,
              textAlign: TextAlign.start,
            );
            final int plainCharBreaks = _characterBreaks(plainLines);

            int softBreaks = 0;
            int marks = 0;
            int tightMarks = 0;
            double overhangMax = 0;
            int charBreaksAfter = 0;
            int hyphenatedLines = 0;
            int lineOverflow = 0;
            double dash = 0;
            double overhangP50 = 0;
            if (hyphenatable) {
              final HyphenLayout layout = analyzeHyphenLayout(
                span: shSpan,
                dashStyle: style,
                maxWidth: width,
                textScaler: scaler,
                textAlign: TextAlign.start,
                textDirection: TextDirection.ltr,
                locale: const Locale('ru'),
              );
              softBreaks = layout.softBreaks;
              marks = layout.marks.length;
              tightMarks = layout.tightMarks;
              overhangMax = layout.overhangMax;
              dash = layout.dashAdvance;
              hyphenatedLines = layout.lineCount;
              if (layout.overhangs.isNotEmpty) {
                final List<double> sorted = <double>[...layout.overhangs]
                  ..sort();
                overhangP50 = sorted[sorted.length ~/ 2];
                allOverhangs.addAll(layout.overhangs);
              }
              expect(marks, softBreaks, reason: 'каждый перенос — с дефисом');
              for (final HyphenMark mark in layout.marks) {
                expect(mark.x, greaterThanOrEqualTo(0));
                expect(mark.x, lessThanOrEqualTo(width + 0.01));
                // Дефис не может выходить за колонку более чем на свой advance.
                expect(mark.x, lessThanOrEqualTo(width + 0.01));
              }
              // Остались ли разрывы по символам после включения U+00AD.
              final List<SpikeLine> shLines = probeLines(
                text: hyphenated,
                style: style,
                maxWidth: width,
                textScaler: scaler,
                textAlign: TextAlign.start,
              );
              charBreaksAfter = _characterBreaks(shLines);
              for (final SpikeLine line in shLines) {
                if (line.left + line.width > width + 0.01) lineOverflow++;
              }
            }
            if (lineOverflow > 0) lineOverflows++;
            totalBreaks += softBreaks;
            totalMarks += marks;
            totalTight += tightMarks;
            totalCharBreaksBefore += plainCharBreaks;
            if (hyphenatable) {
              totalPlainLines += plainLines.length;
              totalHyphenatedLines += hyphenatedLines;
            }
            totalCharBreaksAfter += charBreaksAfter;
            if (overhangMax > worstOverhang) worstOverhang = overhangMax;
            final bool ok = marks == softBreaks && lineOverflow == 0;
            if (!ok) violations++;
            rows.add(
              tsvRow(<Object?>[
                family,
                window,
                width,
                scale,
                item.id,
                item.kind.name,
                plainLines.length,
                plainCharBreaks,
                softBreaks,
                marks,
                tightMarks,
                overhangMax.toStringAsFixed(2),
                hyphenatedLines,
                charBreaksAfter,
                lineOverflow,
                shCount,
                dash.toStringAsFixed(2),
                overhangP50.toStringAsFixed(2),
                ok,
              ]),
            );
          }
        }
      }
    }

    final File file = writeData('matrix_invariants.tsv', rows.join('\n'));
    spikeLog('TSV: ${file.path} (${rows.length - 1} строк)');
    spikeLog('Всего переносов: $totalBreaks, из них с дефисом: $totalMarks');
    spikeLog(
      'Дефис не влезает в колонку: $totalTight '
      '(${(100 * totalTight / (totalBreaks == 0 ? 1 : totalBreaks)).toStringAsFixed(1)} %), '
      'макс. выход: ${worstOverhang.toStringAsFixed(2)} px',
    );
    allOverhangs.sort();
    String pct(double p) {
      if (allOverhangs.isEmpty) return '0';
      final int index = ((allOverhangs.length - 1) * p).round();
      return allOverhangs[index].toStringAsFixed(2);
    }

    spikeLog(
      'Выход дефиса за колонку: p50=${pct(0.5)} p90=${pct(0.9)} '
      'p95=${pct(0.95)} p99=${pct(0.99)} max=${pct(1)} px '
      '(n=${allOverhangs.length})',
    );
    int over(double threshold) =>
        allOverhangs.where((double value) => value > threshold).length;
    spikeLog(
      'Выход > 0: ${over(0)}; > 5 px: ${over(5)}; > 10 px: ${over(10)}; '
      '> 15 px: ${over(15)}; > 20 px: ${over(20)}',
    );
    spikeLog('Строк: plain=$totalPlainLines, с U+00AD=$totalHyphenatedLines');
    spikeLog(
      'Разрывы по символам: до=$totalCharBreaksBefore, после U+00AD=$totalCharBreaksAfter',
    );
    spikeLog(
      'Строк шире колонки: $lineOverflows; нарушений инвариантов: $violations',
    );
    expect(violations, 0);
    expect(totalBreaks, greaterThan(0));
  });

  test('U+00AD не попадает в LaTeX, cloze, URL, email и числа', () {
    const String latex =
        r'Формула $E = mc^2$ и $\frac{a}{b}$, ещё \(x+y\) и \[z=1\].';
    final String afterLatex = insertSoftHyphens(latex);
    for (final String formula in <String>[
      r'$E = mc^2$',
      r'$\frac{a}{b}$',
      r'\(x+y\)',
      r'\[z=1\]',
    ]) {
      expect(
        afterLatex.contains(formula),
        isTrue,
        reason: 'формула должна остаться без U+00AD: $formula',
      );
    }

    const String cloze = 'Скорость {{c1::света в вакууме}} постоянна.';
    expect(
      insertSoftHyphens(cloze).contains('{{c1::света в вакууме}}'),
      isTrue,
    );

    const String link =
        'См. https://example.ru/очень/длинный/путь и lab@example.ru.';
    final String afterLink = insertSoftHyphens(link);
    expect(afterLink.contains('https://example.ru/очень/длинный/путь'), isTrue);
    expect(afterLink.contains('lab@example.ru'), isTrue);
    expect(
      softHyphenPositions(afterLink),
      isEmpty,
      reason: 'URL/email не переносятся',
    );

    const String numbers = 'Значения 1234567890 и 3,1415926535 не переносятся.';
    final String afterNumbers = insertSoftHyphens(numbers);
    expect(afterNumbers.contains('1234567890'), isTrue);
    expect(afterNumbers.contains('3,1415926535'), isTrue);
  });

  test('идемпотентность и аббревиатуры', () {
    const String text =
        'Сверхпроводимость ГОСТ 12345 ЭВМ и высокотемпературная.';
    final String once = insertSoftHyphens(text);
    final String twice = insertSoftHyphens(once);
    expect(twice, once);
    expect(once.contains('ГОСТ'), isTrue);
    expect(once.contains('ЭВМ'), isTrue);
    expect(softHyphenPositions(once), isNotEmpty);
  });
}

int _characterBreaks(List<SpikeLine> lines) {
  int count = 0;
  for (int index = 0; index < lines.length; index++) {
    final SpikeLine line = lines[index];
    if (index == lines.length - 1) continue;
    final String before = line.charBefore;
    final String after = line.charAfter;
    if (after.isEmpty) continue;
    final bool afterLetter = RegExp(r'[А-Яа-яЁёA-Za-z]').hasMatch(after);
    if (!afterLetter) continue;
    final bool beforeIsSpace = before.trim().isEmpty;
    if (beforeIsSpace) continue;
    // Перенос уже на мягком дефисе — это не «по символам».
    if (line.endsWithSoftHyphen || line.startsWithSoftHyphen) continue;
    count++;
  }
  return count;
}
