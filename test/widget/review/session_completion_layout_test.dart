import 'dart:ui' as ui;

import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' hide Card;

import 'package:tezo/domain/cards/card.dart';
import 'package:tezo/domain/decks/deck_summary.dart';
import 'package:tezo/l10n/app_localizations.dart';
import 'package:tezo/ui/review/completion/session_completion_data.dart';
import 'package:tezo/ui/review/completion/session_completion_view.dart';

import '../../helpers/decks_fakes.dart';
import '../../helpers/pump_app.dart';
import '../../helpers/review_fakes.dart';
import '../../helpers/test_fonts.dart';

/// REDESIGN-23 · Wave 1.3: адаптивная компоновка завершения сессии.
///
/// Два независимых дефекта интеграционного аудита REDESIGN-18:
///
/// * AUD-18-03 — CTA «К колоде» частично ниже сгиба (320×150, 320×130,
///   800×600 при 100–150 %): в compact-ветке лист не имел своей прокрутки,
///   а CTA стоял в конце прокручиваемого содержимого;
/// * AUD-18-05 — подписи «Уверенно»/«Сложные» рвались по буквам: сетка
///   метрик всегда была трёхколоночной и не измеряла подписи.
///
/// Контракт: CTA виден целиком и не скроллится; подписи метрик измеряются
/// тем же `TextStyle`/`TextScaler`, что и рендер; Practice и Feed End
/// остаются на своих ветках.
///
/// Существующий `session_completion_view_test.dart` остаётся регрессионным
/// контрактом пяти сценариев и не переписывается.
void main() {
  // Метрики и переносы проверяются теми же Inter/Manrope, что и в приложении:
  // тестовый шрифт (1 em на глиф) даёт другую ширину подписей и другую высоту
  // экрана, и дефект AUD-18-05 не воспроизводится в исходных числах аудита.
  setUpAll(loadTestFonts);

  /// Сценарий аудита R4: Classic из двух карточек, обе оценены «Знаю».
  const ClassicCompletion classicTwoRated = ClassicCompletion(
    ratedCount: 2,
    totalCount: 2,
    ratingCounts: SessionRatingCounts(good: 2),
    elapsed: Duration.zero,
    origin: SessionCompletionOrigin.deck,
  );

  /// Максимально полный Classic: три метрики, полоса оценок и note.
  const ClassicCompletion classicFull = ClassicCompletion(
    ratedCount: 12,
    totalCount: 12,
    ratingCounts: SessionRatingCounts(again: 3, hard: 2, good: 5, easy: 2),
    elapsed: Duration(minutes: 4, seconds: 12),
    origin: SessionCompletionOrigin.deck,
  );

  /// Classic с самыми широкими значениями (широкие числа и длительность).
  const ClassicCompletion classicWideValues = ClassicCompletion(
    ratedCount: 1234,
    totalCount: 1234,
    ratingCounts: SessionRatingCounts(
      again: 312,
      hard: 89,
      good: 500,
      easy: 333,
    ),
    elapsed: Duration(hours: 1, minutes: 4, seconds: 12),
    origin: SessionCompletionOrigin.deck,
  );

  /// Classic, завершённая по времени: три метрики без note.
  const ClassicTimeUpCompletion classicTimeUp = ClassicTimeUpCompletion(
    ratedCount: 7,
    totalCount: 20,
    ratingCounts: SessionRatingCounts(again: 2, hard: 1, good: 3, easy: 1),
    elapsed: Duration(minutes: 3),
    origin: SessionCompletionOrigin.constructor,
  );

  const PracticeCompletion practice = PracticeCompletion(
    ratedCount: 8,
    totalCount: 8,
    origin: SessionCompletionOrigin.deck,
  );

  const FeedEndCompletion feedEnd = FeedEndCompletion(
    totalCount: 9,
    origin: SessionCompletionOrigin.constructor,
  );

  Future<void> pumpCompletion(
    WidgetTester tester,
    SessionCompletionData data, {
    required Size size,
    required double textScale,
    bool allowSheetScroll = true,
    bool wrapSafeArea = true,
    double bottomPadding = 0,
    VoidCallback? onPrimary,
  }) async {
    tester.view.physicalSize = size * 2;
    tester.view.devicePixelRatio = 2;
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    if (bottomPadding > 0) {
      tester.view.padding = FakeViewPadding(bottom: bottomPadding * 2);
      addTearDown(tester.view.resetPadding);
    }
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    addTearDown(tester.view.reset);
    final Widget view = SessionCompletionView(
      data: data,
      onPrimary: onPrimary ?? () {},
      allowSheetScroll: allowSheetScroll,
    );
    await tester.pumpWidget(
      appWithHome(
        overrides: const <Override>[],
        home: Scaffold(body: wrapSafeArea ? SafeArea(child: view) : view),
      ),
    );
    await tester.pumpAndSettle();
  }

  /// Число строк, реально занятых текстом [textFinder].
  ///
  /// `RenderParagraph.getBoxesForSelection` публичен; строки различаются
  /// координатой top (боксов столько же, сколько слов).
  int lineCount(WidgetTester tester, Finder textFinder) {
    final RenderParagraph paragraph = tester.renderObject<RenderParagraph>(
      textFinder,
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

  Finder cta() => find.byKey(const ValueKey<String>('completion-cta'));

  Finder sheetScroll() =>
      find.byKey(const ValueKey<String>('completion-sheet-scroll'));

  Finder metricsGrid() =>
      find.byKey(const ValueKey<String>('completion-metrics-grid'));

  /// Число колонок по фактическим прямоугольникам подписей (первый ряд).
  int columnsOf(WidgetTester tester, List<String> labels) {
    final List<Rect> rects = <Rect>[
      for (final String label in labels)
        if (find.text(label).evaluate().isNotEmpty)
          tester.getRect(find.text(label)),
    ];
    if (rects.isEmpty) return 0;
    final double firstTop = rects.first.top;
    return rects.where((Rect rect) => (rect.top - firstTop).abs() < 0.5).length;
  }

  /// Подписи метрик Classic complete в порядке отображения.
  List<String> metricLabels(AppLocalizations l10n) => <String>[
    l10n.sessionCompletionConfident,
    l10n.sessionCompletionDifficult,
    l10n.sessionCompletionTime,
  ];

  /// Подписи метрик Classic Time Up в порядке отображения.
  ///
  /// REDESIGN-29: «Пройдено» — реальная метрика того же `CompletionMetricsGrid`,
  /// а не подпись другого компонента; она участвует в выборе колонок.
  List<String> timeUpLabels(AppLocalizations l10n) => <String>[
    l10n.sessionCompletionProgress,
    l10n.sessionCompletionConfident,
    l10n.sessionCompletionTime,
  ];

  /// Подписи метрик целы: одна строка на подпись, без переноса по буквам.
  void expectMetricLabelsIntact(WidgetTester tester, AppLocalizations l10n) {
    for (final String label in metricLabels(l10n)) {
      expect(find.text(label), findsOneWidget, reason: 'метрика «$label»');
      expect(
        lineCount(tester, find.text(label)),
        1,
        reason: 'подпись «$label» не должна дробиться по буквам',
      );
    }
  }

  /// Фактическая геометрия сетки метрик (REDESIGN-29).
  ///
  /// Проверяет не только число колонок, но и:
  /// * ширину каждой ячейки по формуле `(available − gap × (n − 1)) / n`;
  /// * реальную ширину подписи из `RenderParagraph`;
  /// * соблюдение safety gap (`cell >= label + 4`);
  /// * фактическое число строк подписи.
  void expectMetricGeometry(
    WidgetTester tester, {
    required List<String> labels,
    required int columns,
    String reason = '',
  }) {
    final Rect grid = tester.getRect(metricsGrid());
    expect(grid.width, greaterThan(0), reason: '$reason: ширина сетки');
    final double cellWidth = (grid.width - 12 * (columns - 1)) / columns;
    expect(cellWidth, greaterThan(0), reason: '$reason: ширина ячейки');
    expect(
      columnsOf(tester, labels),
      columns,
      reason: '$reason: фактическое число колонок',
    );
    // Порядок метрик — исходный: первые `columns` в одном ряду, остальные
    // переносятся ниже (без перестановки).
    final double firstTop = tester.getRect(find.text(labels.first)).top;
    for (int index = 0; index < labels.length; index++) {
      final double top = tester.getRect(find.text(labels[index])).top;
      if (index < columns) {
        expect(
          top,
          closeTo(firstTop, 0.5),
          reason: '$reason: ряд ${index + 1}',
        );
      } else {
        expect(
          top,
          greaterThan(firstTop),
          reason: '$reason: «${labels[index]}» должна переноситься ниже',
        );
      }
    }
    for (int index = 0; index < labels.length; index++) {
      final String label = labels[index];
      final Finder labelFinder = find.text(label);
      expect(labelFinder, findsOneWidget, reason: '$reason: «$label»');
      final Rect cell = tester.getRect(
        find.byKey(ValueKey<String>('completion-metric-$index')),
      );
      expect(
        cell.width,
        closeTo(cellWidth, 0.01),
        reason: '$reason: ширина ячейки ${index + 1}',
      );
      expect(
        lineCount(tester, labelFinder),
        1,
        reason: '$reason: «$label» должно остаться в одной строке',
      );
      final double renderedWidth = tester.getRect(labelFinder).width;
      expect(
        cell.width,
        greaterThanOrEqualTo(renderedWidth + 4 - 0.01),
        reason:
            '$reason: «$label» rendered=$renderedWidth, cell=${cell.width}, '
            'нужен запас 4 px',
      );

      // Измерение и рендер используют один и тот же TextStyle/TextScaler:
      // TextPainter по стилю из RenderParagraph должен дать ту же ширину.
      final RenderParagraph paragraph = tester.renderObject<RenderParagraph>(
        labelFinder,
      );
      final TextPainter painter = TextPainter(
        text: TextSpan(text: label, style: paragraph.text.style),
        textDirection: paragraph.textDirection,
        textScaler: paragraph.textScaler,
        maxLines: 1,
      )..layout();
      expect(
        painter.width,
        closeTo(renderedWidth, 0.01),
        reason: '$reason: измерение «$label» не совпало с рендером',
      );
      painter.dispose();
    }
  }

  /// Общая проверка метрик Classic full: подписи целиком и значения на месте.
  void expectMetricsIntact(WidgetTester tester, AppLocalizations l10n) {
    expectMetricLabelsIntact(tester, l10n);
    expect(find.text(l10n.sessionCompletionPercent(58)), findsOneWidget);
    expect(find.text('5'), findsWidgets);
    expect(find.text('4:12'), findsOneWidget);
  }

  // --- RED 1 / регрессия · AUD-18-03 ---------------------------------------
  testWidgets('AUD-18-03: CTA «К колоде» виден целиком при 320×720 и 150 %', (
    WidgetTester tester,
  ) async {
    await pumpCompletion(
      tester,
      classicTwoRated,
      size: const Size(320, 720),
      textScale: 1.5,
    );

    final Rect rect = tester.getRect(cta());
    expect(
      rect.bottom,
      lessThanOrEqualTo(720.5),
      reason:
          'CTA завершения должен быть полностью в видимой области: '
          'bottom=${rect.bottom.toStringAsFixed(1)} при высоте 720',
    );
    expect(rect.top, greaterThanOrEqualTo(-0.5), reason: 'CTA=$rect');
    expect(tester.takeException(), isNull);
  });

  // --- RED 2 / регрессия · AUD-18-05 ---------------------------------------
  testWidgets(
    'AUD-18-05: подписи метрик не рвутся по буквам при 320×720 и 150 %',
    (WidgetTester tester) async {
      await pumpCompletion(
        tester,
        classicTwoRated,
        size: const Size(320, 720),
        textScale: 1.5,
      );
      final AppLocalizations l10n = l10nOf(tester);

      for (final String label in <String>[
        l10n.sessionCompletionConfident,
        l10n.sessionCompletionDifficult,
        l10n.sessionCompletionTime,
      ]) {
        final Finder finder = find.text(label);
        expect(finder, findsOneWidget, reason: 'метрика «$label» отсутствует');
        expect(
          lineCount(tester, finder),
          1,
          reason: 'подпись «$label» разбита на несколько строк (по буквам)',
        );
      }
      expect(
        find.text(l10n.sessionCompletionPercent(100)),
        findsOneWidget,
        reason: 'значение метрики «Уверенно» сохранено',
      );
      final Rect grid = tester.getRect(metricsGrid());
      expect(grid.width, closeTo(288, 0.01), reason: '320 − 2×16');
      expect(
        (grid.width - 12) / 2,
        closeTo(138, 0.01),
        reason: 'ячейка при двух колонках',
      );
      expectMetricGeometry(
        tester,
        labels: metricLabels(l10n),
        columns: 2,
        reason: '320×720@150 complete',
      );
      expect(tester.takeException(), isNull);
    },
  );

  // --- Матрица 6 viewport × 3 масштаба -------------------------------------
  testWidgets('матрица 18: CTA в SafeArea, подписи и значения целы', (
    WidgetTester tester,
  ) async {
    const List<Size> viewports = <Size>[
      Size(320, 720),
      Size(360, 800),
      Size(390, 844),
      Size(430, 932),
      Size(800, 600),
      Size(1280, 800),
    ];
    const List<double> scales = <double>[1, 1.3, 1.5];
    for (final Size size in viewports) {
      for (final double scale in scales) {
        final String reason =
            '${size.width.toInt()}×${size.height.toInt()} '
            '@${(scale * 100).round()}%';
        await pumpCompletion(tester, classicFull, size: size, textScale: scale);
        final AppLocalizations l10n = l10nOf(tester);
        final Rect rect = tester.getRect(cta());
        expect(rect.top, greaterThanOrEqualTo(-0.5), reason: reason);
        expect(
          rect.bottom,
          lessThanOrEqualTo(size.height + 0.5),
          reason: '$reason: CTA bottom=${rect.bottom}',
        );
        expect(rect.left, greaterThanOrEqualTo(-0.5), reason: reason);
        expect(rect.right, lessThanOrEqualTo(size.width + 0.5), reason: reason);
        expectMetricsIntact(tester, l10n);
        expect(
          find.byKey(const ValueKey<String>('completion-rating-strip')),
          findsOneWidget,
          reason: reason,
        );
        expect(
          find.text(l10n.sessionCompletionDifficultyNote),
          findsOneWidget,
          reason: reason,
        );
        // 320×720@150 — единственная точка матрицы, где трём колонкам не
        // хватает ширины («Уверенно» ≈ 92 px при ячейке 88 px).
        final int expectedColumns = size == const Size(320, 720) && scale == 1.5
            ? 2
            : 3;
        expectMetricGeometry(
          tester,
          labels: metricLabels(l10n),
          columns: expectedColumns,
          reason: reason,
        );
        expect(tester.takeException(), isNull, reason: reason);
      }
    }
  });

  // --- Classic Time Up: те же метрики, другой набор -----------------------
  testWidgets('Time Up: три метрики целы, CTA виден на 320×720 и 150 %', (
    WidgetTester tester,
  ) async {
    await pumpCompletion(
      tester,
      classicTimeUp,
      size: const Size(320, 720),
      textScale: 1.5,
    );
    final AppLocalizations l10n = l10nOf(tester);
    final List<String> labels = timeUpLabels(l10n);

    expect(find.text(l10n.reviewTimeUpTitle), findsOneWidget);
    expect(find.text(l10n.sessionCompletionProgress), findsOneWidget);
    expect(find.text(l10n.sessionCompletionRemaining(13, 20)), findsOneWidget);
    for (final String label in labels) {
      expect(lineCount(tester, find.text(label)), 1, reason: label);
    }
    final Rect grid = tester.getRect(metricsGrid());
    expect(grid.width, closeTo(288, 0.01), reason: '320 − 2×16');
    expect(
      (grid.width - 12) / 2,
      closeTo(138, 0.01),
      reason: 'ячейка при двух колонках',
    );
    expectMetricGeometry(
      tester,
      labels: labels,
      columns: 2,
      reason: '320×720@150 Time Up',
    );
    final Rect rect = tester.getRect(cta());
    expect(rect.bottom, lessThanOrEqualTo(720.5));
    expect(
      find.text(l10n.sessionCompletionToConstructor),
      findsOneWidget,
      reason: 'текст CTA зависит от источника запуска и не меняется',
    );
    expect(tester.takeException(), isNull);
  });

  // --- REDESIGN-29 · AUD-18-05: спорная точка 320×130 с «Пройдено» --------
  testWidgets(
    'AUD-18-05: Time Up на 320×720@130 % — «Пройдено» входит в сетку, '
    'ячейка 88 px и запас 4,68 px',
    (WidgetTester tester) async {
      await pumpCompletion(
        tester,
        classicTimeUp,
        size: const Size(320, 720),
        textScale: 1.3,
      );
      final AppLocalizations l10n = l10nOf(tester);
      final List<String> labels = timeUpLabels(l10n);

      // «Пройдено» — метрика именно этой сетки (не легенда и не KPI).
      expect(metricsGrid(), findsOneWidget);
      expect(find.text(l10n.sessionCompletionProgress), findsOneWidget);
      expect(
        find.byKey(const ValueKey<String>('completion-metric-0')),
        findsOneWidget,
      );

      final Rect grid = tester.getRect(metricsGrid());
      expect(grid.width, closeTo(288, 0.01), reason: '320 − 2×16');
      final Rect cell = tester.getRect(
        find.byKey(const ValueKey<String>('completion-metric-0')),
      );
      expect(cell.width, closeTo(88, 0.01), reason: '(288 − 2×12) / 3');
      final double progressWidth = tester
          .getRect(find.text(l10n.sessionCompletionProgress))
          .width;
      // Фактическая ширина из RenderParagraph, а не эвристика отчёта.
      expect(progressWidth, closeTo(83.32, 0.05));
      expect(cell.width - progressWidth, greaterThanOrEqualTo(4));
      expect(
        cell.width - progressWidth,
        closeTo(4.68, 0.15),
        reason: 'ячейка 88 − подпись 83,32',
      );

      expectMetricGeometry(
        tester,
        labels: labels,
        columns: 3,
        reason: '320×720@130 Time Up',
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('Time Up: матрица 5 контрольных сочетаний с «Пройдено»', (
    WidgetTester tester,
  ) async {
    const List<(Size, double, int, double)> matrix =
        <(Size, double, int, double)>[
          (Size(320, 720), 1, 3, 280),
          (Size(320, 720), 1.3, 3, 288),
          (Size(320, 720), 1.5, 2, 288),
          (Size(360, 800), 1.5, 3, 328),
          (Size(390, 844), 1.5, 3, 358),
        ];
    for (final (Size size, double scale, int columns, double gridWidth)
        in matrix) {
      final String reason =
          '${size.width.toInt()}×${size.height.toInt()} '
          '@${(scale * 100).round()}% Time Up';
      await pumpCompletion(tester, classicTimeUp, size: size, textScale: scale);
      final AppLocalizations l10n = l10nOf(tester);
      final List<String> labels = timeUpLabels(l10n);
      expect(
        tester.getRect(metricsGrid()).width,
        closeTo(gridWidth, 0.01),
        reason: '$reason: доступная ширина листа',
      );
      expectMetricGeometry(
        tester,
        labels: labels,
        columns: columns,
        reason: reason,
      );
      // Значения и порядок метрик не меняются.
      expect(find.text(l10n.sessionCompletionPercent(35)), findsOneWidget);
      expect(find.text(l10n.sessionCompletionPercent(57)), findsOneWidget);
      expect(find.text('3:00'), findsOneWidget);
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets('Time Up без оценок: сетка из «Пройдено» и «Время» не ломается', (
    WidgetTester tester,
  ) async {
    const ClassicTimeUpCompletion noRatings = ClassicTimeUpCompletion(
      ratedCount: 0,
      totalCount: 20,
      ratingCounts: SessionRatingCounts(),
      elapsed: Duration.zero,
      origin: SessionCompletionOrigin.constructor,
    );
    for (final double scale in <double>[1.3, 1.5]) {
      await pumpCompletion(
        tester,
        noRatings,
        size: const Size(320, 720),
        textScale: scale,
      );
      final AppLocalizations l10n = l10nOf(tester);
      final List<String> labels = <String>[
        l10n.sessionCompletionProgress,
        l10n.sessionCompletionTime,
      ];
      expect(find.text(l10n.sessionCompletionConfident), findsNothing);
      expectMetricGeometry(
        tester,
        labels: labels,
        columns: 2,
        reason: 'Time Up без оценок @$scale',
      );
      expect(tester.takeException(), isNull);
    }
  });

  // --- CTA: нажатие, прокрутка без ложных нажатий -------------------------
  testWidgets('CTA нажимается без прокрутки; прокрутка не нажимает кнопку', (
    WidgetTester tester,
  ) async {
    int primary = 0;
    await pumpCompletion(
      tester,
      classicFull,
      size: const Size(320, 720),
      textScale: 1.5,
      onPrimary: () => primary++,
    );

    // Прокрутка тела листа не должна приводить к нажатию CTA.
    await tester.drag(sheetScroll(), const Offset(0, -160));
    await tester.pumpAndSettle();
    expect(primary, 0);
    expect(tester.getRect(sheetScroll()).height, greaterThan(0));

    await tester.tap(cta());
    await tester.pump();
    expect(primary, 1);
    expect(tester.takeException(), isNull);
  });

  // --- Прокрутка: начало, конец, закреплённый CTA --------------------------
  testWidgets('прокрутка тела: CTA не двигается, низ содержимого доступен', (
    WidgetTester tester,
  ) async {
    await pumpCompletion(
      tester,
      classicFull,
      size: const Size(320, 720),
      textScale: 1.5,
    );
    final AppLocalizations l10n = l10nOf(tester);
    final Finder scroll = sheetScroll();
    expect(scroll, findsOneWidget);

    final ScrollableState state = tester.state<ScrollableState>(
      find.descendant(of: scroll, matching: find.byType(Scrollable)),
    );
    expect(
      state.position.maxScrollExtent,
      greaterThan(0),
      reason: 'на 320×150 содержимое листа обязано прокручиваться',
    );

    final Rect ctaBefore = tester.getRect(cta());
    final Rect metricBefore = tester.getRect(
      find.text(l10n.sessionCompletionConfident),
    );
    expect(metricBefore.top, greaterThanOrEqualTo(0));

    await tester.drag(scroll, const Offset(0, -600));
    await tester.pumpAndSettle();

    final Rect ctaAfter = tester.getRect(cta());
    expect(ctaAfter, ctaBefore, reason: 'CTA закреплён и не скроллится');
    final Rect noteRect = tester.getRect(
      find.text(l10n.sessionCompletionDifficultyNote),
    );
    expect(
      noteRect.bottom,
      lessThanOrEqualTo(ctaAfter.top + 0.5),
      reason: 'note доступен после прокрутки до конца',
    );
    expect(noteRect.top, greaterThanOrEqualTo(0));

    // Назад к началу: верхняя часть содержимого снова видна, без скачков.
    await tester.drag(scroll, const Offset(0, 900));
    await tester.pumpAndSettle();
    final Rect metricTop = tester.getRect(
      find.text(l10n.sessionCompletionConfident),
    );
    expect(metricTop.top, closeTo(metricBefore.top, 0.5));
    expect(tester.getRect(cta()), ctaBefore);
    expect(tester.takeException(), isNull);
  });

  // --- Широкие значения не ломают раскладку --------------------------------
  testWidgets('широкие значения: 1234 / 401 / 1:04:12 без разрыва подписей', (
    WidgetTester tester,
  ) async {
    await pumpCompletion(
      tester,
      classicWideValues,
      size: const Size(320, 720),
      textScale: 1.5,
    );
    final AppLocalizations l10n = l10nOf(tester);

    expect(find.text(l10n.sessionCompletionPercent(68)), findsOneWidget);
    expect(find.text('401'), findsOneWidget);
    expect(find.text('1:04:12'), findsOneWidget);
    expectMetricLabelsIntact(tester, l10n);
    expect(tester.getRect(cta()).bottom, lessThanOrEqualTo(720.5));
  });

  /// Фактическая потребность листа в прокрутке (RM-03).
  ///
  /// С RM-03 лист завершения использует одну компоновку «тело + закреплённый
  /// CTA» на всех размерах, поэтому виджет прокрутки присутствует всегда.
  /// Контракт проверяется по существу: лист не прокручивается тогда и только
  /// тогда, когда `maxScrollExtent == 0`.
  double sheetScrollExtent(WidgetTester tester) {
    final Finder scroll = sheetScroll();
    if (scroll.evaluate().isEmpty) return 0;
    final ScrollableState state = tester.state<ScrollableState>(
      find.descendant(of: scroll, matching: find.byType(Scrollable)),
    );
    return state.position.maxScrollExtent;
  }

  // --- Non-compact: прежний лист без внутренней прокрутки ------------------
  testWidgets('1280×800 и 320×720 @100 %: прежний лист, прокрутка не нужна', (
    WidgetTester tester,
  ) async {
    for (final Size size in <Size>[
      const Size(1280, 800),
      const Size(320, 720),
    ]) {
      await pumpCompletion(tester, classicFull, size: size, textScale: 1);
      expect(
        sheetScrollExtent(tester),
        0,
        reason: '$size: содержимое листа помещается без прокрутки',
      );
      final Rect sheetRect = tester.getRect(
        find.byKey(const ValueKey<String>('completion-sheet')),
      );
      expect(
        sheetRect.bottom,
        closeTo(size.height, 0.5),
        reason: '$size: лист прижат к низу экрана',
      );
      final Rect rect = tester.getRect(cta());
      expect(rect.bottom, lessThanOrEqualTo(size.height + 0.5));
      expect(tester.takeException(), isNull);
    }
  });

  // --- Practice: метрик нет, раскладка прежняя ----------------------------
  testWidgets('Practice: без блока метрик и без прокрутки, CTA виден', (
    WidgetTester tester,
  ) async {
    for (final (Size size, double scale) in <(Size, double)>[
      (const Size(320, 720), 1.5),
      (const Size(390, 844), 1),
    ]) {
      await pumpCompletion(tester, practice, size: size, textScale: scale);
      final AppLocalizations l10n = l10nOf(tester);
      expect(metricsGrid(), findsNothing, reason: '$size@$scale');
      expect(
        sheetScrollExtent(tester),
        0,
        reason: '$size@$scale: короткому листу Practice прокрутка не нужна',
      );
      expect(
        find.text(l10n.sessionCompletionConfident),
        findsNothing,
        reason: 'Practice не получает искусственный блок метрик',
      );
      expect(find.text(l10n.practiceCompletedTitle), findsOneWidget);
      expect(find.text(l10n.sessionCompletionPracticeNote), findsOneWidget);
      final Rect rect = tester.getRect(cta());
      expect(rect.bottom, lessThanOrEqualTo(size.height + 0.5));
      expect(tester.takeException(), isNull);
    }
  });

  // --- Feed End: allowSheetScroll: false сохраняется ----------------------
  testWidgets('Feed End: allowSheetScroll=false, без вложенной прокрутки', (
    WidgetTester tester,
  ) async {
    for (final (Size size, double scale) in <(Size, double)>[
      (const Size(320, 720), 1.5),
      (const Size(390, 844), 1),
      (const Size(800, 600), 1),
    ]) {
      await pumpCompletion(
        tester,
        feedEnd,
        size: size,
        textScale: scale,
        allowSheetScroll: false,
      );
      final AppLocalizations l10n = l10nOf(tester);
      expect(metricsGrid(), findsNothing, reason: '$size@$scale');
      expect(
        sheetScroll(),
        findsNothing,
        reason: '$size@$scale: PageView сохраняет вертикальный свайп',
      );
      expect(
        find.descendant(
          of: find.byKey(const ValueKey<String>('session-completion')),
          matching: find.byType(Scrollable),
        ),
        findsNothing,
        reason: '$size@$scale: вложенной прокрутки быть не должно',
      );
      expect(find.text(l10n.sessionCompletionFeedTitle), findsOneWidget);
      expect(find.text(l10n.sessionCompletionFeedUnit(9)), findsOneWidget);
      final Rect rect = tester.getRect(cta());
      expect(rect.bottom, lessThanOrEqualTo(size.height + 0.5));
      expect(tester.takeException(), isNull);
    }
  });

  // --- SafeArea: CTA не уходит под системный индикатор --------------------
  testWidgets('SafeArea: нижний индикатор не перекрывает CTA', (
    WidgetTester tester,
  ) async {
    await pumpCompletion(
      tester,
      classicFull,
      size: const Size(320, 720),
      textScale: 1.5,
      wrapSafeArea: false,
      bottomPadding: 34,
    );
    final Rect rect = tester.getRect(cta());
    expect(
      rect.bottom,
      lessThanOrEqualTo(720 - 34 + 0.5),
      reason: 'CTA=$rect должен оставаться над нижним индикатором',
    );
    expect(tester.takeException(), isNull);
  });

  // --- Смена доступной высоты ---------------------------------------------
  testWidgets('изменение высоты: CTA остаётся виден, итог не меняется', (
    WidgetTester tester,
  ) async {
    await pumpCompletion(
      tester,
      classicFull,
      size: const Size(320, 720),
      textScale: 1.5,
    );
    expect(tester.getRect(cta()).bottom, lessThanOrEqualTo(720.5));

    tester.view.physicalSize = const Size(320, 480) * 2;
    await tester.pumpAndSettle();
    final AppLocalizations l10n = l10nOf(tester);
    expect(
      tester.getRect(cta()).bottom,
      lessThanOrEqualTo(480.5),
      reason: 'после уменьшения высоты CTA обязан остаться видимым',
    );
    expect(find.text('12'), findsOneWidget);
    expect(
      find.text(l10n.sessionCompletionConfident),
      findsOneWidget,
      reason: 'состояние завершения не теряется при перестроении',
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'ниже матрицы (альбом 720×320, 150 %): без overflow, CTA доступен '
    'прокруткой страницы',
    (WidgetTester tester) async {
      for (final Size size in <Size>[
        const Size(320, 400),
        const Size(720, 320),
      ]) {
        await pumpCompletion(tester, classicFull, size: size, textScale: 1.5);
        expect(tester.takeException(), isNull, reason: '$size');
        expect(cta(), findsOneWidget, reason: '$size');
        // hero не сжимается и не обрезается: мятная сцена сохраняет высоту.
        expect(find.text('12'), findsOneWidget, reason: '$size');
      }
    },
  );

  // --- Интеграция на production-проводке: ReviewSessionScreen ---------------
  testWidgets('Classic через реальный экран: 320×720@150, CTA виден и ведёт '
      'обратно в колоду', (WidgetTester tester) async {
    tester.view.physicalSize = const Size(320, 720) * 2;
    tester.view.devicePixelRatio = 2;
    tester.platformDispatcher.textScaleFactorTestValue = 1.5;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    addTearDown(tester.view.reset);

    final List<Card> deckCards = <Card>[
      makeCard(
        id: 'card-1',
        deckId: 'deck-1',
        front: 'Первый вопрос',
        back: 'Первый ответ',
        createdAt: DateTime.utc(2026, 11, 13, 10),
      ),
      makeCard(
        id: 'card-2',
        deckId: 'deck-1',
        front: 'Второй вопрос',
        back: 'Второй ответ',
        createdAt: DateTime.utc(2026, 11, 13, 10, 1),
      ),
    ];
    final FakeReviewRepository reviews = FakeReviewRepository();
    await tester.pumpWidget(
      appWithAppRouter(
        overrides: decksOverrides(
          deckRepository: FakeDeckRepository(
            summaries: <DeckSummary>[
              makeSummary(
                id: 'deck-1',
                name: 'Биология клетки',
                totalCards: deckCards.length,
                newCards: deckCards.length,
              ),
            ],
          ),
          cardRepository: FakeCardRepository(cards: deckCards),
          reviewRepository: reviews,
        ),
        initialLocation: '/decks/deck-1',
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey<String>('deck-start-session')));
    await tester.pumpAndSettle();
    final Finder classicMode = find.byKey(
      const ValueKey<String>('review-mode-classic'),
    );
    await tester.ensureVisible(classicMode);
    await tester.pumpAndSettle();
    await tester.tap(classicMode);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 700));
    debugPrint(
      'DEBUG reveal=${find.byKey(const ValueKey<String>('review-reveal')).evaluate().length} '
      'texts=${find.byType(Text).evaluate().map((Element e) => (e.widget as Text).data).where((String? t) => t != null).join(" | ")}',
    );

    for (final Card card in deckCards) {
      // `FakeReviewRepository` требует снимок карточки для undo — как в
      // существующих тестах Classic.
      reviews.previousCard = card;
      await tester.tap(find.byKey(const ValueKey<String>('review-reveal')));
      await tester.pumpAndSettle();
      // Easy переводит карточку в Review: иначе SM-007 оставляет её в
      // Learning и сессия переходит в ожидание повтора, а не в итог.
      await tester.tap(
        find.byKey(const ValueKey<String>('review-rating-easy')),
      );
      await tester.pumpAndSettle();
    }

    expect(
      find.byKey(const ValueKey<String>('session-completion')),
      findsOneWidget,
    );
    final Rect rect = tester.getRect(cta());
    expect(
      rect.bottom,
      lessThanOrEqualTo(720.5),
      reason: 'CTA=$rect: верхний экран не должен требовать прокрутки',
    );

    await tester.tap(cta());
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey<String>('deck-start-session')),
      findsOneWidget,
      reason: 'CTA завершения возвращает в колоду тем же context.pop()',
    );
    expect(
      find.byKey(const ValueKey<String>('session-completion')),
      findsNothing,
    );
    expect(tester.takeException(), isNull);
  });
}
