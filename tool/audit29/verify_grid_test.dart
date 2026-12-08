// REDESIGN-29 · AUD-18-05 — контрольные измерения адаптивной сетки метрик
// завершения сессии.
//
// Служебный harness (не входит в CI, тег `golden`). Печатает фактическую
// геометрию: доступную ширину, выбранные колонки, ширину ячейки, ширину
// подписи, запас до safety gap и реальное число строк RenderParagraph.
//
// Запуск:
//   fvm flutter test tool/audit29/verify_grid_test.dart --no-pub --tags golden

@Tags(<String>['golden'])
library;

import 'dart:ui' as ui;

import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:tezo/l10n/app_localizations.dart';
import 'package:tezo/ui/review/completion/session_completion_data.dart';
import 'package:tezo/ui/review/completion/session_completion_view.dart';

import '../../test/helpers/pump_app.dart';
import '../../test/helpers/test_fonts.dart';

void main() {
  setUpAll(loadTestFonts);

  const ClassicCompletion classicFull = ClassicCompletion(
    ratedCount: 12,
    totalCount: 12,
    ratingCounts: SessionRatingCounts(again: 3, hard: 2, good: 5, easy: 2),
    elapsed: Duration(minutes: 4, seconds: 12),
    origin: SessionCompletionOrigin.deck,
  );

  const ClassicTimeUpCompletion timeUp = ClassicTimeUpCompletion(
    ratedCount: 7,
    totalCount: 20,
    ratingCounts: SessionRatingCounts(again: 2, hard: 1, good: 3, easy: 1),
    elapsed: Duration(minutes: 3),
    origin: SessionCompletionOrigin.constructor,
  );

  Future<void> pump(
    WidgetTester tester,
    SessionCompletionData data,
    Size size,
    double scale,
  ) async {
    tester.view.physicalSize = size * 2;
    tester.view.devicePixelRatio = 2;
    tester.platformDispatcher.textScaleFactorTestValue = scale;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      appWithHome(
        overrides: const <Override>[],
        home: Scaffold(
          body: SafeArea(
            child: SessionCompletionView(data: data, onPrimary: () {}),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  List<String> labelsOf(AppLocalizations l10n, SessionCompletionData data) =>
      switch (data.kind) {
        SessionCompletionKind.classic => <String>[
          l10n.sessionCompletionConfident,
          l10n.sessionCompletionDifficult,
          l10n.sessionCompletionTime,
        ],
        SessionCompletionKind.timedOut => <String>[
          l10n.sessionCompletionProgress,
          l10n.sessionCompletionConfident,
          l10n.sessionCompletionTime,
        ],
        _ => throw StateError('not in grid'),
      };

  int lineCount(WidgetTester tester, Finder finder) {
    final RenderParagraph paragraph = tester.renderObject<RenderParagraph>(
      finder,
    );
    final String text = paragraph.text.toPlainText();
    if (text.isEmpty) return 0;
    return paragraph
        .getBoxesForSelection(
          TextSelection(baseOffset: 0, extentOffset: text.length),
        )
        .map((ui.TextBox box) => box.top.roundToDouble())
        .toSet()
        .length;
  }

  double measuredWidth(WidgetTester tester, Finder finder, String label) {
    final RenderParagraph paragraph = tester.renderObject<RenderParagraph>(
      finder,
    );
    final InlineSpan span = paragraph.text;
    final TextPainter painter = TextPainter(
      text: TextSpan(text: label, style: span.style),
      textDirection: paragraph.textDirection,
      textScaler: paragraph.textScaler,
      maxLines: 1,
    )..layout();
    final double width = painter.width;
    painter.dispose();
    return width;
  }

  void dumpScenario(
    WidgetTester tester,
    String name,
    SessionCompletionData data,
  ) {
    final AppLocalizations l10n = l10nOf(tester);
    final List<String> labels = labelsOf(l10n, data);
    final Finder grid = find.byKey(
      const ValueKey<String>('completion-metrics-grid'),
    );
    final Rect gridRect = tester.getRect(grid);
    final List<Rect> labelRects = <Rect>[];
    for (final String label in labels) {
      labelRects.add(tester.getRect(find.text(label)));
    }
    final int columns = labelRects
        .where((Rect r) => (r.top - labelRects.first.top).abs() < 0.5)
        .length;
    final List<Rect> cells = <Rect>[
      for (int i = 0; i < labels.length; i++)
        tester.getRect(find.byKey(ValueKey<String>('completion-metric-$i'))),
    ];
    final RenderParagraph first = tester.renderObject<RenderParagraph>(
      find.text(labels.first),
    );
    final TextStyle? style = first.text.style;
    debugPrint(
      'SCENARIO $name labels=${labels.join(",")} '
      'gridWidth=${gridRect.width.toStringAsFixed(2)} '
      'columns=$columns '
      'style=family:${style?.fontFamily} size:${style?.fontSize} '
      'weight:${style?.fontWeight} ls:${style?.letterSpacing} '
      'scaler:${first.textScaler.scale(12).toStringAsFixed(3)}',
    );
    for (int i = 0; i < labels.length; i++) {
      final Finder finder = find.text(labels[i]);
      final RenderParagraph paragraph = tester.renderObject<RenderParagraph>(
        finder,
      );
      final double measured = measuredWidth(tester, finder, labels[i]);
      final double cell = cells[i].width;
      final Rect labelRect = tester.getRect(finder);
      debugPrint(
        '  LABEL "${labels[i]}" lines=${lineCount(tester, finder)} '
        'cell=${cell.toStringAsFixed(2)} '
        'measured=${measured.toStringAsFixed(2)} '
        'required=${(measured + 4).toStringAsFixed(2)} '
        'margin=${(cell - measured).toStringAsFixed(2)} '
        'fits=${cell >= measured + 4} '
        'labelRect=${labelRect.width.toStringAsFixed(2)} '
        'intrinsic=${paragraph.getMaxIntrinsicWidth(double.infinity).toStringAsFixed(2)}',
      );
    }
    debugPrint(
      '  SLACK ${(gridRect.width - (cells.map((Rect r) => r.width).reduce((a, b) => a + b) + 12.0 * (columns - 1))).toStringAsFixed(2)}',
    );
  }

  testWidgets('матрица AUD-18-05: Complete и Time Up', (
    WidgetTester tester,
  ) async {
    const List<(Size, double)> matrix = <(Size, double)>[
      (Size(320, 720), 1),
      (Size(320, 720), 1.3),
      (Size(320, 720), 1.5),
      (Size(360, 800), 1.5),
      (Size(390, 844), 1.5),
    ];
    for (final (Size size, double scale) in matrix) {
      final String suffix =
          '${size.width.toInt()}x${size.height.toInt()}@${(scale * 100).round()}';
      await pump(tester, classicFull, size, scale);
      dumpScenario(tester, 'complete-$suffix', classicFull);
      await pump(tester, timeUp, size, scale);
      dumpScenario(tester, 'timeup-$suffix', timeUp);
    }
  });
}
