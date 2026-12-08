import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:tezo/domain/session/session_origin.dart';
import 'package:tezo/l10n/app_localizations.dart';
import 'package:tezo/ui/review/completion/review_completion_empty_view.dart';
import 'package:tezo/ui/review/completion/session_completion_data.dart';
import 'package:tezo/ui/review/completion/session_completion_view.dart';

import '../../helpers/pump_app.dart';
import '../../helpers/test_fonts.dart';

/// REDESIGN-13: общий completion C, его данные, CTA и адаптивность.
void main() {
  // RM-03 (D-20): реальные Inter/Manrope. Без них `flutter_test` рисует каждый
  // глиф шириной 1 em — почти вдвое шире продакшена, и «overflow на 320×720
  // при 150 %» из отчёта SM-013 (26 px) был артефактом тестового шрифта, а не
  // дефектом экрана.
  setUpAll(loadTestFonts);

  Future<void> pump(
    WidgetTester tester,
    Widget child, {
    Size size = const Size(390, 844),
    double textScale = 1,
  }) async {
    tester.view.physicalSize = size * 2;
    tester.view.devicePixelRatio = 2;
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      appWithHome(
        overrides: const <Override>[],
        home: Scaffold(body: SafeArea(child: child)),
      ),
    );
    await tester.pumpAndSettle();
  }

  const ClassicCompletion classic = ClassicCompletion(
    ratedCount: 12,
    totalCount: 12,
    ratingCounts: SessionRatingCounts(again: 3, hard: 2, good: 5, easy: 2),
    elapsed: Duration(minutes: 4, seconds: 12),
    origin: SessionCompletionOrigin.deck,
  );

  testWidgets('Classic: результат, метрики, разбивка и CTA', (
    WidgetTester tester,
  ) async {
    await pump(tester, SessionCompletionView(data: classic, onPrimary: () {}));
    final AppLocalizations l10n = l10nOf(tester);

    expect(find.text(l10n.sessionCompletionTitle), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('completion-result')), findsOne);
    expect(find.text(l10n.sessionCompletionRatedUnit(12)), findsOneWidget);
    expect(find.text(l10n.sessionCompletionConfident), findsOneWidget);
    expect(find.text(l10n.sessionCompletionPercent(58)), findsOneWidget);
    expect(find.text(l10n.sessionCompletionDifficult), findsOneWidget);
    expect(find.text('5'), findsWidgets);
    expect(find.text(l10n.sessionCompletionTime), findsOneWidget);
    expect(find.text('4:12'), findsOneWidget);
    expect(
      find.byKey(const ValueKey<String>('completion-rating-strip')),
      findsOneWidget,
    );
    expect(find.text(l10n.ratingHard), findsOneWidget);
    expect(find.text(l10n.sessionCompletionToDeck), findsOneWidget);
    expect(
      find.byKey(const ValueKey<String>('review-completed-again')),
      findsNothing,
    );
  });

  testWidgets('Classic Time Up: progress, остаток и CTA конструктора', (
    WidgetTester tester,
  ) async {
    const ClassicTimeUpCompletion data = ClassicTimeUpCompletion(
      ratedCount: 7,
      totalCount: 20,
      ratingCounts: SessionRatingCounts(again: 2, hard: 1, good: 3, easy: 1),
      elapsed: Duration(minutes: 3),
      origin: SessionCompletionOrigin.constructor,
    );
    await pump(tester, SessionCompletionView(data: data, onPrimary: () {}));
    final AppLocalizations l10n = l10nOf(tester);

    expect(find.text(l10n.reviewTimeUpTitle), findsOneWidget);
    expect(find.text(l10n.sessionCompletionPercent(35)), findsOneWidget);
    expect(find.text(l10n.sessionCompletionRemaining(13, 20)), findsOneWidget);
    expect(find.text(l10n.sessionCompletionProgress), findsOneWidget);
    expect(find.text(l10n.sessionCompletionConfident), findsOneWidget);
    expect(find.text(l10n.sessionCompletionTime), findsOneWidget);
    expect(find.text(l10n.sessionCompletionToConstructor), findsOneWidget);
  });

  testWidgets('глобальная очередь: единственный CTA «К колодам»', (
    WidgetTester tester,
  ) async {
    // REDESIGN-28: completion получает доменный SessionOrigin.globalReview и
    // показывает возврат на главную библиотеку, а не в конструктор.
    const ClassicCompletion data = ClassicCompletion(
      ratedCount: 2,
      totalCount: 2,
      ratingCounts: SessionRatingCounts(good: 2),
      elapsed: Duration(minutes: 1),
      origin: SessionOrigin.globalReview,
    );
    await pump(tester, SessionCompletionView(data: data, onPrimary: () {}));
    final AppLocalizations l10n = l10nOf(tester);

    expect(find.text(l10n.sessionCompletionToDecks), findsOneWidget);
    expect(find.text(l10n.sessionCompletionToDeck), findsNothing);
    expect(find.text(l10n.sessionCompletionToConstructor), findsNothing);
  });

  testWidgets('глобальная очередь, Time Up: тот же CTA «К колодам»', (
    WidgetTester tester,
  ) async {
    const ClassicTimeUpCompletion data = ClassicTimeUpCompletion(
      ratedCount: 1,
      totalCount: 3,
      ratingCounts: SessionRatingCounts(good: 1),
      elapsed: Duration(minutes: 1),
      origin: SessionOrigin.globalReview,
    );
    await pump(tester, SessionCompletionView(data: data, onPrimary: () {}));
    final AppLocalizations l10n = l10nOf(tester);

    expect(find.text(l10n.sessionCompletionToDecks), findsOneWidget);
    expect(find.text(l10n.sessionCompletionToConstructor), findsNothing);
  });

  testWidgets('Practice: только count и note, без скрытых метрик', (
    WidgetTester tester,
  ) async {
    const PracticeCompletion data = PracticeCompletion(
      ratedCount: 2,
      totalCount: 2,
      origin: SessionCompletionOrigin.deck,
    );
    await pump(tester, SessionCompletionView(data: data, onPrimary: () {}));
    final AppLocalizations l10n = l10nOf(tester);

    expect(find.text(l10n.practiceCompletedTitle), findsOneWidget);
    expect(find.text(l10n.sessionCompletionPracticeUnit(2)), findsOneWidget);
    expect(find.text(l10n.sessionCompletionPracticeNote), findsOneWidget);
    expect(find.text(l10n.sessionCompletionToDeck), findsOneWidget);
    expect(find.text(l10n.sessionCompletionConfident), findsNothing);
    expect(find.text(l10n.sessionCompletionTime), findsNothing);
    expect(
      find.byKey(const ValueKey<String>('completion-rating-strip')),
      findsNothing,
    );
  });

  testWidgets('Feed End: total ленты не подписан как просмотры', (
    WidgetTester tester,
  ) async {
    const FeedEndCompletion data = FeedEndCompletion(
      totalCount: 9,
      origin: SessionCompletionOrigin.constructor,
    );
    await pump(tester, SessionCompletionView(data: data, onPrimary: () {}));
    final AppLocalizations l10n = l10nOf(tester);

    expect(find.text(l10n.sessionCompletionFeedTitle), findsOneWidget);
    expect(find.text(l10n.sessionCompletionFeedUnit(9)), findsOneWidget);
    expect(find.text(l10n.sessionCompletionFeedNote), findsOneWidget);
    expect(find.text(l10n.sessionCompletionToConstructor), findsOneWidget);
    expect(find.textContaining('Просмотрено'), findsNothing);
    expect(find.text(l10n.sessionCompletionConfident), findsNothing);
    expect(find.text(l10n.sessionCompletionTime), findsNothing);
  });

  testWidgets('Feed Time Up: только позиция, без процентов и времени', (
    WidgetTester tester,
  ) async {
    const FeedTimeUpCompletion data = FeedTimeUpCompletion(
      currentPosition: 3,
      totalCount: 9,
      origin: SessionCompletionOrigin.deck,
    );
    await pump(tester, SessionCompletionView(data: data, onPrimary: () {}));
    final AppLocalizations l10n = l10nOf(tester);

    expect(find.text(l10n.reviewTimeUpTitle), findsOneWidget);
    expect(find.text(l10n.sessionCompletionFeedPosition(3, 9)), findsOneWidget);
    expect(find.textContaining('Просмотрено'), findsNothing);
    expect(find.text(l10n.sessionCompletionConfident), findsNothing);
    expect(find.text(l10n.sessionCompletionTime), findsNothing);
    expect(find.text(l10n.sessionCompletionProgress), findsNothing);
    expect(
      find.byKey(const ValueKey<String>('completion-rating-strip')),
      findsNothing,
    );
    expect(find.text(l10n.sessionCompletionToDeck), findsOneWidget);
  });

  testWidgets('адаптивность: 360/390/430 и 130–150 % без overflow', (
    WidgetTester tester,
  ) async {
    final List<(Size, double)> variants = <(Size, double)>[
      (const Size(360, 800), 1),
      (const Size(390, 844), 1),
      (const Size(430, 932), 1),
      (const Size(390, 844), 1.3),
      (const Size(390, 844), 1.5),
      (const Size(360, 800), 1.5),
    ];
    for (final (Size size, double scale) in variants) {
      await pump(
        tester,
        SessionCompletionView(data: classic, onPrimary: () {}),
        size: size,
        textScale: scale,
      );
      expect(
        tester.takeException(),
        isNull,
        reason: 'no overflow at $size / $scale',
      );
      expect(
        find.byKey(const ValueKey<String>('completion-cta')),
        findsOneWidget,
        reason: 'CTA exists at $size / $scale',
      );
      expect(find.text(l10nOf(tester).ratingHard), findsOneWidget);
    }
  });

  testWidgets('empty: все действия дневного лимита сохранены', (
    WidgetTester tester,
  ) async {
    int back = 0;
    int practice = 0;
    int continueWithoutLimit = 0;
    await pump(
      tester,
      ReviewCompletionEmptyView(
        title: 'Дневной лимит исчерпан',
        message: 'Лимит исчерпан, но можно продолжить.',
        onBack: () => back++,
        onPractice: () => practice++,
        onContinue: () => continueWithoutLimit++,
      ),
    );

    expect(
      find.byKey(const ValueKey<String>('review-empty-continue')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey<String>('review-empty-practice')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey<String>('review-empty-back')),
      findsOneWidget,
    );
    await tester.tap(
      find.byKey(const ValueKey<String>('review-empty-continue')),
    );
    await tester.tap(
      find.byKey(const ValueKey<String>('review-empty-practice')),
    );
    await tester.tap(find.byKey(const ValueKey<String>('review-empty-back')));
    await tester.pump();
    expect(continueWithoutLimit, 1);
    expect(practice, 1);
    expect(back, 1);
  });

  testWidgets('empty: 150 % без overflow, все действия доступны', (
    WidgetTester tester,
  ) async {
    for (final Size size in <Size>[
      const Size(360, 800),
      const Size(390, 844),
    ]) {
      await pump(
        tester,
        ReviewCompletionEmptyView(
          title: 'Дневной лимит исчерпан',
          message:
              'Дневной лимит на сегодня исчерпан. Можно продолжить без лимита '
              'или пройти карточки в режиме «Тренировка».',
          onBack: () {},
          onPractice: () {},
          onContinue: () {},
        ),
        size: size,
        textScale: 1.5,
      );
      expect(
        tester.takeException(),
        isNull,
        reason: 'empty overflow at $size / 150%',
      );
      expect(
        find.byKey(const ValueKey<String>('review-empty-continue')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey<String>('review-empty-practice')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey<String>('review-empty-back')),
        findsOneWidget,
      );
    }
  });

  testWidgets('empty all done: одно действие «Назад»', (
    WidgetTester tester,
  ) async {
    await pump(
      tester,
      ReviewCompletionEmptyView(
        title: 'Нет карточек к повторению',
        message: 'На сегодня всё повторено.',
        onBack: () {},
      ),
    );

    expect(
      find.byKey(const ValueKey<String>('review-empty-back')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey<String>('review-empty-continue')),
      findsNothing,
    );
    expect(
      find.byKey(const ValueKey<String>('review-empty-practice')),
      findsNothing,
    );
  });

  // SM-013: Undo последней оценки в общем экране завершения.
  group('Undo последней оценки (SM-013)', () {
    testWidgets('без onUndo действия отмены нет (Feed/Time Up)', (
      WidgetTester tester,
    ) async {
      await pump(
        tester,
        SessionCompletionView(data: classic, onPrimary: () {}),
      );

      expect(
        find.byKey(const ValueKey<String>('completion-undo')),
        findsNothing,
      );
    });

    testWidgets('onUndo добавляет действие, CTA остаётся основным', (
      WidgetTester tester,
    ) async {
      int undone = 0;
      int left = 0;
      await pump(
        tester,
        SessionCompletionView(
          data: classic,
          onPrimary: () => left++,
          onUndo: () => undone++,
        ),
      );
      final AppLocalizations l10n = l10nOf(tester);

      expect(
        find.byKey(const ValueKey<String>('completion-undo')),
        findsOneWidget,
      );
      expect(find.text(l10n.sessionCompletionUndo), findsOneWidget);
      expect(
        find.byKey(const ValueKey<String>('completion-cta')),
        findsOneWidget,
      );

      await tester.tap(find.byKey(const ValueKey<String>('completion-undo')));
      await tester.pump();
      expect(undone, 1);
      expect(left, 0);

      await tester.tap(find.byKey(const ValueKey<String>('completion-cta')));
      await tester.pump();
      expect(left, 1);
    });

    testWidgets('undoEnabled=false блокирует действие на время транзакции', (
      WidgetTester tester,
    ) async {
      await pump(
        tester,
        SessionCompletionView(
          data: classic,
          onPrimary: () {},
          onUndo: () {},
          undoEnabled: false,
        ),
      );

      expect(
        tester
            .widget<OutlinedButton>(
              find.byKey(const ValueKey<String>('completion-undo')),
            )
            .onPressed,
        isNull,
      );
    });

    testWidgets('compact 320×720 / 360×640: два действия без overflow', (
      WidgetTester tester,
    ) async {
      // RM-03 (D-20): раньше этот комментарий утверждал, что 320×720@150
      // переполняет hero «и без Undo», и точка не проверялась. На реальных
      // Inter/Manrope (см. `completion_adaptive_rm03_test.dart`) это неверно:
      // в compact-ветке hero закреплён на 380–410 px и укладывается, а
      // переполнялась полная ветка при 100–115 % с четвёртой метрикой, Undo
      // или сообщением — она исправлена. Поэтому 320×720@150 проверяется
      // наравне с остальными размерами.
      for (final (Size size, double scale) in <(Size, double)>[
        (const Size(320, 720), 1.5),
        (const Size(320, 720), 1.3),
        (const Size(360, 640), 1.5),
        (const Size(320, 480), 1),
        (const Size(390, 844), 1),
      ]) {
        await pump(
          tester,
          SessionCompletionView(data: classic, onPrimary: () {}, onUndo: () {}),
          size: size,
          textScale: scale,
        );
        expect(
          tester.takeException(),
          isNull,
          reason: 'overflow с Undo at $size / $scale',
        );
        expect(
          find.byKey(const ValueKey<String>('completion-undo')),
          findsOneWidget,
          reason: '$size / $scale',
        );
        expect(
          find.byKey(const ValueKey<String>('completion-cta')),
          findsOneWidget,
          reason: '$size / $scale',
        );
      }
    });
  });
}
