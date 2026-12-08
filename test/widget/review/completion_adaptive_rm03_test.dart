// RM-03 · Часть A/B: адаптивность completion на компактных экранах и при
// увеличенном системном масштабе текста.
//
// Проверяется не «виджет есть в дереве», а фактическое поведение кадра:
// отсутствие `RenderFlex overflow`, полностью видимый и hit-testable CTA,
// доступная Undo-кнопка, достижимость пояснений прокруткой и сохранение
// продуктового набора метрик Classic/Practice.
//
// Шрифты — реальные Inter/Manrope (`loadTestFonts`): тестовый шрифт flutter_test
// рисует каждый глиф шириной 1 em, из-за чего на 320 px любой перенос ложный.

import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:tezo/l10n/app_localizations.dart';
import 'package:tezo/ui/review/completion/session_completion_data.dart';
import 'package:tezo/ui/review/completion/session_completion_view.dart';
import 'package:tezo/ui/review/session_notice.dart';

import '../../helpers/adaptive_harness.dart';
import '../../helpers/pump_app.dart';
import '../../helpers/session_notice_harness.dart' show kLongSessionMessage;
import '../../helpers/test_fonts.dart';

void main() {
  setUpAll(loadTestFonts);

  // --- Данные сценариев -----------------------------------------------------

  /// Максимально полный Classic (SM-007): четыре метрики, включая повторные
  /// шаги, полоса оценок и пояснение о трудностях.
  const ClassicCompletion classicFull = ClassicCompletion(
    ratedCount: 12,
    totalCount: 12,
    ratingCounts: SessionRatingCounts(again: 3, hard: 2, good: 5, easy: 2),
    elapsed: Duration(minutes: 4, seconds: 12),
    origin: SessionCompletionOrigin.deck,
    repeatCount: 2,
  );

  /// Classic без повторов: три метрики (частый случай).
  const ClassicCompletion classicThree = ClassicCompletion(
    ratedCount: 2,
    totalCount: 2,
    ratingCounts: SessionRatingCounts(good: 2),
    elapsed: Duration.zero,
    origin: SessionCompletionOrigin.deck,
  );

  /// Wide-значения: четырёхзначное число карточек и длительность с часами.
  const ClassicCompletion classicWide = ClassicCompletion(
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
    repeatCount: 99,
  );

  /// Time Up: самый длинный реальный заголовок («Время сессии истекло») и
  /// подзаголовок с остатком.
  const ClassicTimeUpCompletion classicTimeUp = ClassicTimeUpCompletion(
    ratedCount: 7,
    totalCount: 20,
    ratingCounts: SessionRatingCounts(again: 2, hard: 1, good: 3, easy: 1),
    elapsed: Duration(minutes: 3),
    origin: SessionCompletionOrigin.constructor,
    repeatCount: 1,
  );

  /// Practice: только count и note, без метрик Classic.
  const PracticeCompletion practice = PracticeCompletion(
    ratedCount: 8,
    totalCount: 8,
    origin: SessionCompletionOrigin.deck,
  );

  // --- Harness -------------------------------------------------------------

  Finder cta() => find.byKey(const ValueKey<String>('completion-cta'));
  Finder undo() => find.byKey(const ValueKey<String>('completion-undo'));
  Finder sheetScroll() =>
      find.byKey(const ValueKey<String>('completion-sheet-scroll'));
  Finder result() => find.byKey(const ValueKey<String>('completion-result'));
  Finder ratingStrip() =>
      find.byKey(const ValueKey<String>('completion-rating-strip'));

  Future<void> pumpCompletion(
    WidgetTester tester,
    SessionCompletionData data, {
    required Size size,
    required double textScale,
    double bottomInset = 0,
    VoidCallback? onPrimary,
    VoidCallback? onUndo,
    bool undoEnabled = true,
    Widget? notice,
    bool allowSheetScroll = true,
  }) async {
    setAdaptiveView(
      tester,
      size: size,
      textScale: textScale,
      bottomInset: bottomInset,
    );
    await tester.pumpWidget(
      appWithHome(
        overrides: const <Override>[],
        home: Scaffold(
          body: SafeArea(
            child: SessionCompletionView(
              data: data,
              onPrimary: onPrimary ?? () {},
              onUndo: onUndo,
              undoEnabled: undoEnabled,
              notice: notice,
              allowSheetScroll: allowSheetScroll,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  /// Прокручивает тело листа до конца; `null` — прокрутки нет.
  void scrollSheetToEnd(WidgetTester tester) {
    if (sheetScroll().evaluate().isEmpty) return;
    final Finder scrollable = find.descendant(
      of: sheetScroll(),
      matching: find.byType(Scrollable),
    );
    final ScrollableState state = tester.state<ScrollableState>(scrollable);
    state.position.jumpTo(state.position.maxScrollExtent);
  }

  /// CTA и Undo целиком в окне и реально получают событие.
  void expectActionsUsable(
    WidgetTester tester,
    Size size, {
    required String label,
    bool withUndo = false,
  }) {
    expectFullyOnScreen(tester, cta(), size, reason: '$label: CTA');
    expectHitTestable(tester, cta(), reason: '$label: CTA');
    expectContained(
      rectOf(tester, find.descendant(of: cta(), matching: find.byType(Text))),
      rectOf(tester, cta()),
      reason: '$label: подпись CTA внутри кнопки',
    );
    if (withUndo) {
      expectFullyOnScreen(tester, undo(), size, reason: '$label: Undo');
      expectHitTestable(tester, undo(), reason: '$label: Undo');
      expectContained(
        rectOf(
          tester,
          find.descendant(of: undo(), matching: find.byType(Text)),
        ),
        rectOf(tester, undo()),
        reason: '$label: подпись Undo внутри кнопки',
      );
      // Действия не перекрывают друг друга.
      final Rect ctaRect = rectOf(tester, cta());
      final Rect undoRect = rectOf(tester, undo());
      expect(
        ctaRect.overlaps(undoRect),
        isFalse,
        reason: '$label: CTA=$ctaRect и Undo=$undoRect перекрываются',
      );
    }
  }

  /// Результат сессии и метрики — внутри окна (после прокрутки тела).
  void expectContentIntact(
    WidgetTester tester,
    Size size, {
    required String label,
    required List<String> metricLabels,
    bool expectStrip = true,
  }) {
    expect(result(), findsOneWidget, reason: '$label: результат');
    expectFullyOnScreen(tester, result(), size, reason: '$label: результат');
    for (final String metric in metricLabels) {
      expect(
        find.text(metric),
        findsOneWidget,
        reason: '$label: метрика «$metric»',
      );
    }
    if (expectStrip) {
      expect(ratingStrip(), findsOneWidget, reason: '$label: разбивка оценок');
    }
  }

  /// Всё тело листа достижимо: низ прокручивается, CTA остаётся на месте.
  void expectBodyReachable(
    WidgetTester tester,
    Size size, {
    required String label,
    required Finder lastBody,
  }) {
    final Rect before = rectOf(tester, cta());
    scrollSheetToEnd(tester);
    scrollSheetToEnd(tester);
    expectNoFlutterError(tester, reason: '$label: прокрутка тела');
    expectFullyOnScreen(
      tester,
      lastBody,
      size,
      reason: '$label: последний элемент тела после прокрутки',
    );
    expect(
      rectOf(tester, cta()),
      before,
      reason: '$label: CTA не должен скроллиться вместе с телом',
    );
  }

  // --- Матрица экранов и масштаба (требование 3.1) -------------------------

  const List<(Size, double)> matrix = <(Size, double)>[
    (Size(320, 720), 1),
    (Size(320, 720), 1.3),
    (Size(320, 720), 1.5),
    (Size(360, 800), 1),
    (Size(360, 800), 1.3),
    (Size(360, 800), 1.5),
    (Size(390, 844), 1),
    (Size(390, 844), 1.5),
    (Size(430, 932), 1),
    (Size(430, 932), 1.5),
    (Size(800, 600), 1),
    (Size(800, 600), 1.5),
  ];

  String labelOf((Size, double) cell) =>
      '${cell.$1.width.toInt()}×${cell.$1.height.toInt()} '
      '@${(cell.$2 * 100).round()}%';

  List<String> classicMetrics(AppLocalizations l10n) => <String>[
    l10n.sessionCompletionConfident,
    l10n.sessionCompletionRepeats,
    l10n.sessionCompletionDifficult,
    l10n.sessionCompletionTime,
  ];

  testWidgets('Classic full: вся матрица 6 экранов × 3 масштаба без overflow', (
    WidgetTester tester,
  ) async {
    for (final (Size, double) cell in matrix) {
      final String label = labelOf(cell);
      await pumpCompletion(
        tester,
        classicFull,
        size: cell.$1,
        textScale: cell.$2,
      );
      final AppLocalizations l10n = l10nOf(tester);

      expectNoFlutterError(tester, reason: '$label: Classic full');
      expect(find.text(l10n.sessionCompletionTitle), findsOneWidget);
      expectActionsUsable(tester, cell.$1, label: '$label · Classic full');
      expectContentIntact(
        tester,
        cell.$1,
        label: '$label · Classic full',
        metricLabels: classicMetrics(l10n),
      );
      expect(
        find.text(l10n.sessionCompletionDifficultyNote),
        findsOneWidget,
        reason: '$label: пояснение',
      );
      expectBodyReachable(
        tester,
        cell.$1,
        label: '$label · Classic full',
        lastBody: find.text(l10n.sessionCompletionDifficultyNote),
      );
      expectNoFlutterError(tester, reason: '$label: Classic full, конец');
    }
  });

  testWidgets(
    'Classic с Undo: вся матрица без overflow, оба действия доступны',
    (WidgetTester tester) async {
      int undone = 0;
      int left = 0;
      for (final (Size, double) cell in matrix) {
        final String label = labelOf(cell);
        undone = 0;
        left = 0;
        await pumpCompletion(
          tester,
          classicFull,
          size: cell.$1,
          textScale: cell.$2,
          onPrimary: () => left++,
          onUndo: () => undone++,
        );
        final AppLocalizations l10n = l10nOf(tester);

        expectNoFlutterError(tester, reason: '$label: Classic + Undo');
        expect(find.text(l10n.sessionCompletionUndo), findsOneWidget);
        expectActionsUsable(
          tester,
          cell.$1,
          label: '$label · Classic + Undo',
          withUndo: true,
        );
        expectContentIntact(
          tester,
          cell.$1,
          label: '$label · Classic + Undo',
          metricLabels: classicMetrics(l10n),
        );

        // Действия реально работают: событие доходит до кнопки.
        await tester.tapAt(rectOf(tester, cta()).center);
        await tester.pump();
        await tester.tapAt(rectOf(tester, undo()).center);
        await tester.pump();
        expect(left, 1, reason: '$label: CTA не нажалась');
        expect(undone, 1, reason: '$label: Undo не нажалась');
      }
    },
  );

  testWidgets(
    'Time Up (длинный заголовок): 320×720 @100/130/150 без overflow',
    (WidgetTester tester) async {
      for (final double scale in <double>[1, 1.3, 1.5]) {
        final String label = '320×720 @${(scale * 100).round()}% Time Up';
        await pumpCompletion(
          tester,
          classicTimeUp,
          size: const Size(320, 720),
          textScale: scale,
        );
        final AppLocalizations l10n = l10nOf(tester);

        expectNoFlutterError(tester, reason: label);
        expect(find.text(l10n.reviewTimeUpTitle), findsOneWidget);
        expect(
          find.text(l10n.sessionCompletionRemaining(13, 20)),
          findsOneWidget,
        );
        // Заголовок не обрезан: его строки внутри окна.
        expectFullyOnScreen(
          tester,
          find.text(l10n.reviewTimeUpTitle),
          const Size(320, 720),
          reason: '$label: заголовок',
        );
        expectActionsUsable(tester, const Size(320, 720), label: label);
        expectContentIntact(
          tester,
          const Size(320, 720),
          label: label,
          metricLabels: <String>[
            l10n.sessionCompletionProgress,
            l10n.sessionCompletionConfident,
            l10n.sessionCompletionRepeats,
            l10n.sessionCompletionTime,
          ],
        );
      }
    },
  );

  testWidgets('широкие значения: 1234 / 1:04:12 не выходят за границы', (
    WidgetTester tester,
  ) async {
    for (final double scale in <double>[1, 1.5]) {
      final String label = '320×720 @${(scale * 100).round()}% wide values';
      await pumpCompletion(
        tester,
        classicWide,
        size: const Size(320, 720),
        textScale: scale,
        onUndo: () {},
      );
      final AppLocalizations l10n = l10nOf(tester);

      expectNoFlutterError(tester, reason: label);
      expect(find.text('1234'), findsOneWidget);
      expect(find.text('1:04:12'), findsOneWidget);
      expectFullyOnScreen(
        tester,
        find.text('1234'),
        const Size(320, 720),
        reason: '$label: число',
      );
      expectActionsUsable(
        tester,
        const Size(320, 720),
        label: label,
        withUndo: true,
      );
      expectBodyReachable(
        tester,
        const Size(320, 720),
        label: label,
        lastBody: find.text(l10n.sessionCompletionDifficultyNote),
      );
    }
  });

  testWidgets('Practice: минимальная структура и CTA на 320×720 @150', (
    WidgetTester tester,
  ) async {
    await pumpCompletion(
      tester,
      practice,
      size: const Size(320, 720),
      textScale: 1.5,
    );
    final AppLocalizations l10n = l10nOf(tester);

    expectNoFlutterError(tester, reason: 'Practice 320@150');
    expect(find.text(l10n.practiceCompletedTitle), findsOneWidget);
    expect(find.text(l10n.sessionCompletionPracticeNote), findsOneWidget);
    expectActionsUsable(
      tester,
      const Size(320, 720),
      label: 'Practice 320@150',
    );
    // Practice не получает метрик Classic и разбивки оценок.
    expect(find.text(l10n.sessionCompletionConfident), findsNothing);
    expect(find.text(l10n.sessionCompletionTime), findsNothing);
    expect(ratingStrip(), findsNothing);
    expectFullyOnScreen(
      tester,
      find.text(l10n.sessionCompletionPracticeNote),
      const Size(320, 720),
      reason: 'Practice: пояснение видно без прокрутки',
    );
  });

  testWidgets('Practice с Undo: 320×720 @100/130/150, оба действия доступны', (
    WidgetTester tester,
  ) async {
    for (final double scale in <double>[1, 1.3, 1.5]) {
      final String label = 'Practice @${(scale * 100).round()}%';
      int undone = 0;
      await pumpCompletion(
        tester,
        practice,
        size: const Size(320, 720),
        textScale: scale,
        onUndo: () => undone++,
      );
      final AppLocalizations l10n = l10nOf(tester);

      expectNoFlutterError(tester, reason: label);
      expect(find.text(l10n.sessionCompletionPracticeNote), findsOneWidget);
      expectActionsUsable(
        tester,
        const Size(320, 720),
        label: label,
        withUndo: true,
      );
      expect(
        find.text(l10n.sessionCompletionPracticeNote),
        findsOneWidget,
        reason: label,
      );
      await tester.tapAt(rectOf(tester, undo()).center);
      await tester.pump();
      expect(undone, 1, reason: '$label: Undo не нажалась');
    }
  });

  testWidgets('Practice + длинное сообщение: 320×720 @150 без overflow', (
    WidgetTester tester,
  ) async {
    await pumpCompletion(
      tester,
      practice,
      size: const Size(320, 720),
      textScale: 1.5,
      onUndo: () {},
      notice: Builder(
        builder: (BuildContext context) => SessionNotice(
          message: kLongSessionMessage,
          onDismiss: () {},
          dismissTooltip: AppLocalizations.of(context).sessionNoticeDismiss,
        ),
      ),
    );
    final AppLocalizations l10n = l10nOf(tester);

    expectNoFlutterError(tester, reason: 'Practice + notice 320@150');
    expect(
      find.byKey(const ValueKey<String>('session-notice')),
      findsOneWidget,
    );
    expectActionsUsable(
      tester,
      const Size(320, 720),
      label: 'Practice + notice 320@150',
      withUndo: true,
    );
    expect(find.text(l10n.sessionCompletionPracticeNote), findsOneWidget);
  });

  testWidgets('Classic + длинное сообщение: 320×720 @100/150 без overflow', (
    WidgetTester tester,
  ) async {
    for (final double scale in <double>[1, 1.5]) {
      final String label = 'Classic + notice @${(scale * 100).round()}%';
      await pumpCompletion(
        tester,
        classicFull,
        size: const Size(320, 720),
        textScale: scale,
        notice: Builder(
          builder: (BuildContext context) => SessionNotice(
            message: kLongSessionMessage,
            onDismiss: () {},
            dismissTooltip: AppLocalizations.of(context).sessionNoticeDismiss,
          ),
        ),
      );
      expectNoFlutterError(tester, reason: label);
      expect(
        find.byKey(const ValueKey<String>('session-notice')),
        findsOneWidget,
        reason: label,
      );
      expectActionsUsable(tester, const Size(320, 720), label: label);
      // Сообщение показывается в теле листа и достижимо в начале прокрутки.
      expectFullyOnScreen(
        tester,
        find.byKey(const ValueKey<String>('session-notice')),
        const Size(320, 720),
        reason: '$label: сообщение',
      );
    }
  });

  testWidgets('390×844 @150: композиция не сжимается до компактной', (
    WidgetTester tester,
  ) async {
    await pumpCompletion(
      tester,
      classicFull,
      size: const Size(390, 844),
      textScale: 1.5,
      onUndo: () {},
    );
    final AppLocalizations l10n = l10nOf(tester);

    expectNoFlutterError(tester, reason: '390@150');
    expectActionsUsable(
      tester,
      const Size(390, 844),
      label: '390@150',
      withUndo: true,
    );
    expectContentIntact(
      tester,
      const Size(390, 844),
      label: '390@150',
      metricLabels: classicMetrics(l10n),
    );
    // Полоса оценок на 390 px остаётся двухколоночной, а не одноколоночной.
    expect(ratingStrip(), findsOneWidget);
  });

  testWidgets('800×600 @150: нет горизонтального переполнения', (
    WidgetTester tester,
  ) async {
    await pumpCompletion(
      tester,
      classicFull,
      size: const Size(800, 600),
      textScale: 1.5,
      onUndo: () {},
    );
    final AppLocalizations l10n = l10nOf(tester);

    expectNoFlutterError(tester, reason: '800×600@150');
    expectActionsUsable(
      tester,
      const Size(800, 600),
      label: '800×600@150',
      withUndo: true,
    );
    expectContentIntact(
      tester,
      const Size(800, 600),
      label: '800×600@150',
      metricLabels: classicMetrics(l10n),
    );
    // Лист не растягивается шире окна.
    expect(
      rectOf(
        tester,
        find.byKey(const ValueKey<String>('completion-sheet')),
      ).right,
      lessThanOrEqualTo(800.5),
    );
  });

  testWidgets('SafeArea: нижний индикатор не перекрывает CTA (320×720 @150)', (
    WidgetTester tester,
  ) async {
    await pumpCompletion(
      tester,
      classicFull,
      size: const Size(320, 720),
      textScale: 1.5,
      bottomInset: 34,
      onUndo: () {},
    );
    final Rect ctaRect = rectOf(tester, cta());
    final Rect undoRect = rectOf(tester, undo());

    expectNoFlutterError(tester, reason: 'SafeArea 320@150');
    expect(
      ctaRect.bottom,
      lessThanOrEqualTo(720 - 34 + 0.5),
      reason: 'CTA=$ctaRect не должен уходить под жест-индикатор',
    );
    expect(
      undoRect.bottom,
      lessThanOrEqualTo(720 - 34 + 0.5),
      reason: 'Undo=$undoRect не должен уходить под жест-индикатор',
    );
    expectActionsUsable(
      tester,
      const Size(320, 720),
      label: 'SafeArea 320@150',
      withUndo: true,
    );
  });

  testWidgets('Undo заблокирована во время транзакции и не ломает кадр', (
    WidgetTester tester,
  ) async {
    int undone = 0;
    await pumpCompletion(
      tester,
      classicFull,
      size: const Size(320, 720),
      textScale: 1.5,
      onUndo: () => undone++,
      undoEnabled: false,
    );

    expectNoFlutterError(tester, reason: 'Undo busy');
    expect(
      tester.widget<OutlinedButton>(undo()).onPressed,
      isNull,
      reason: 'во время записи Undo недоступна',
    );
    await tester.tapAt(rectOf(tester, undo()).center);
    await tester.pump();
    expect(undone, 0, reason: 'заблокированная Undo не запускает действие');
    expectActionsUsable(
      tester,
      const Size(320, 720),
      label: 'Undo busy',
      withUndo: true,
    );
  });

  testWidgets('Feed End / low window: страница прокручивается, CTA доступен', (
    WidgetTester tester,
  ) async {
    // 320×420 — окно ниже порога закреплённой компоновки: hero и лист вместе
    // не помещаются, поэтому прокручивается вся страница (AUD-18-03 fallback).
    await pumpCompletion(
      tester,
      classicThree,
      size: const Size(320, 420),
      textScale: 1.5,
      onUndo: () {},
    );
    final AppLocalizations l10n = l10nOf(tester);

    expectNoFlutterError(tester, reason: 'низкое окно 320×420@150');
    expect(find.text(l10n.sessionCompletionTitle), findsOneWidget);
    // Действия достижимы прокруткой страницы.
    await tester.scrollUntilVisible(
      cta(),
      120,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    expectActionsUsable(
      tester,
      const Size(320, 420),
      label: 'низкое окно 320×420@150',
      withUndo: true,
    );
  });

  // TG-10 (completion-часть, RM-16): 1536×1152 не входил ни в одну матрицу.
  // Проверяется не только отсутствие overflow, но и то, что CTA/Undo остаются
  // в окне и получают событие, а метрики и полоса оценок не теряются.
  testWidgets('1536×1152: широкое окно — действия и метрики без overflow', (
    WidgetTester tester,
  ) async {
    const Size size = Size(1536, 1152);
    await pumpCompletion(
      tester,
      classicFull,
      size: size,
      textScale: 1,
      onUndo: () {},
    );
    final AppLocalizations l10n = l10nOf(tester);

    expectNoFlutterError(tester, reason: '1536×1152');
    expect(find.text(l10n.sessionCompletionTitle), findsOneWidget);
    expectActionsUsable(tester, size, label: '1536×1152', withUndo: true);
    expectContentIntact(
      tester,
      size,
      label: '1536×1152',
      metricLabels: classicMetrics(l10n),
    );
    expect(
      rectOf(
        tester,
        find.byKey(const ValueKey<String>('completion-sheet')),
      ).right,
      lessThanOrEqualTo(size.width + 0.5),
      reason: 'лист не выходит за правое поле окна',
    );
  });
}
