import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:tezo/ui/study/match_grid.dart';

import '../../helpers/test_fonts.dart';

Future<void> _loadDyslexiaFont() async {
  final Uint8List bytes = File('assets/fonts/OpenDyslexic-Regular.otf')
      .readAsBytesSync();
  final FontLoader loader = FontLoader('OpenDyslexic')
    ..addFont(Future<ByteData>.value(ByteData.view(bytes.buffer)));
  await loader.load();
}

/// Геометрия сетки «Подбора пар» (REDESIGN-17, CF-17, MA-01).
void main() {
  setUpAll(() async {
    await loadTestFonts();
    await _loadDyslexiaFont();
  });

  group('MatchGridMetrics: колонки', () {
    test('360/390/430 — две колонки при любом масштабе', () {
      for (final double width in <double>[320, 350, 390]) {
        expect(MatchGridMetrics.columnsFor(width), 2, reason: 'ширина $width');
      }
    });

    test('800×600 — четыре колонки, 1280×800 — пять', () {
      expect(MatchGridMetrics.columnsFor(768), 4);
      expect(MatchGridMetrics.columnsFor(880), 5);
    });

    test('никогда не меньше двух и не больше шести', () {
      for (final double width in <double>[0, 100, 200, 260, 2000, 4000]) {
        expect(
          MatchGridMetrics.columnsFor(width),
          inInclusiveRange(
            MatchGridMetrics.minColumns,
            MatchGridMetrics.maxColumns,
          ),
          reason: 'ширина $width',
        );
      }
    });
  });

  group('MatchGridMetrics: плитка', () {
    const List<double> widths = <double>[320, 350, 390, 768, 880];

    test('высота ≤ 170 и ≥ 128 на 100/130/150 %', () {
      for (final double width in widths) {
        final int columns = MatchGridMetrics.columnsFor(width);
        for (final double scale in <double>[1, 1.3, 1.5]) {
          final double height = MatchGridMetrics.tileHeightFor(
            contentWidth: width,
            columns: columns,
            textScale: scale,
          );
          expect(
            height,
            inInclusiveRange(
              MatchGridMetrics.minTileHeight,
              MatchGridMetrics.maxTileHeight,
            ),
            reason: '$width @ $scale',
          );
        }
      }
    });

    test('100 %: отношение ширины к высоте 1,15–1,35 (план 1,2–1,35)', () {
      for (final double width in widths) {
        final int columns = MatchGridMetrics.columnsFor(width);
        final double height = MatchGridMetrics.tileHeightFor(
          contentWidth: width,
          columns: columns,
          textScale: 1,
        );
        final double tileWidth = MatchGridMetrics.tileWidthFor(width, columns);
        expect(tileWidth / height, inInclusiveRange(1.15, 1.35));
      }
    });

    test('360 × 150 %: плитка остаётся шире 140 px', () {
      final int columns = MatchGridMetrics.columnsFor(320);
      expect(columns, 2);
      expect(MatchGridMetrics.tileWidthFor(320, columns), greaterThan(140));
    });

    testWidgets('кегль плитки: Inter 14 на 150 % влезает в две колонки', (
      WidgetTester tester,
    ) async {
      final TextStyle style = TextStyle(
        fontFamily: 'Inter',
        fontSize: 14,
        fontWeight: FontWeight.w600,
      );
      final double size = MatchGridMetrics.fitFontSize(
        texts: <String>['Понятие 1', 'Определение 5'],
        style: style,
        maxWidth: 148,
        textScaler: const TextScaler.linear(1.5),
      );
      expect(size, 14, reason: 'пользовательский масштаб не уменьшается');
    });

    testWidgets('кегль плитки: OpenDyslexic на 150 % не рвёт слово', (
      WidgetTester tester,
    ) async {
      final TextStyle style = TextStyle(
        fontFamily: 'OpenDyslexic',
        fontSize: 14,
        fontWeight: FontWeight.w600,
      );
      final double size = MatchGridMetrics.fitFontSize(
        texts: <String>['Определение 5'],
        style: style,
        maxWidth: 148,
        textScaler: const TextScaler.linear(1.5),
      );
      expect(size, lessThan(14));
      expect(size, greaterThanOrEqualTo(10.5));
    });

    test('при 130–150 % внутренние отступы уменьшаются', () {
      expect(MatchGridMetrics.paddingFor(1).horizontal, 24);
      expect(MatchGridMetrics.paddingFor(1.3).horizontal, 12);
      expect(MatchGridMetrics.paddingFor(1.5).horizontal, 8);
    });

    test('самое длинное слово плитки', () {
      expect(
        MatchGridMetrics.longestWord(<String>[
          'Понятие 1',
          'Определение 5',
          'Ядро',
        ]),
        'Определение',
      );
      expect(MatchGridMetrics.longestWord(const <String>[]), '');
    });
  });
}
