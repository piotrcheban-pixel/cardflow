import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' hide Card;

import 'package:tezo/domain/cards/card.dart';
import 'package:tezo/domain/decks/deck_summary.dart';
import 'package:tezo/domain/scheduling/rating.dart';
import 'package:tezo/l10n/app_localizations.dart';
import 'package:tezo/ui/review/practice_session_screen.dart';

import '../../helpers/adaptive_harness.dart';
import '../../helpers/decks_fakes.dart';
import '../../helpers/pump_app.dart';
import '../../helpers/review_fakes.dart';

/// Экран «Тренировка» (ADR-025, итерация 7.11): любые карточки вне FSRS,
/// оценки в журнал practice, undo, завершение.
void main() {
  late FakePracticeRepository practice;
  late FakeCardRepository cards;

  List<Override> overridesFor(List<Card> deckCards) {
    cards = FakeCardRepository(cards: deckCards);
    practice = FakePracticeRepository();
    return decksOverrides(
      deckRepository: FakeDeckRepository(
        summaries: <DeckSummary>[
          makeSummary(
            id: 'deck-1',
            name: 'Испанский',
            totalCards: deckCards.length,
          ),
        ],
      ),
      cardRepository: cards,
      practiceRepository: practice,
    );
  }

  Future<void> pumpPractice(
    WidgetTester tester, {
    required List<Override> overrides,
    Size? size,
    double textScale = 1,
  }) async {
    if (size != null) {
      setAdaptiveView(tester, size: size, textScale: textScale);
    }
    await tester.pumpWidget(
      appWithRouter(
        overrides: overrides,
        routes: decksRoutes(),
        initialLocation: '/decks/deck-1/practice',
      ),
    );
    await tester.pumpAndSettle();
  }

  List<Card> cardsToPractice() => <Card>[
    makeCard(
      id: 'card-1',
      deckId: 'deck-1',
      front: 'Первый вопрос',
      back: 'Первый ответ',
      createdAt: DateTime.utc(2026, 11, 10),
    ),
    makeCard(
      id: 'card-2',
      deckId: 'deck-1',
      front: 'Второй вопрос',
      back: 'Второй ответ',
      state: CardState.review,
      // due в будущем: тренировка игнорирует FSRS.
      due: DateTime.now().add(const Duration(days: 10)),
      createdAt: DateTime.utc(2026, 11, 11),
    ),
  ];

  /// Раскрывает ответ текущей карточки (F1: без ответа оценка запрещена).
  Future<void> reveal(WidgetTester tester) async {
    await tester.tap(find.byKey(const ValueKey<String>('practice-card')));
    await tester.pumpAndSettle();
  }

  testWidgets('карточка с due в будущем доступна; ответ скрыт до тапа', (
    WidgetTester tester,
  ) async {
    await pumpPractice(tester, overrides: overridesFor(cardsToPractice()));
    final AppLocalizations l10n = l10nOf(tester);

    expect(find.byType(PracticeSessionScreen), findsOneWidget);
    expect(find.text(l10n.practiceTitle), findsOneWidget);
    // TASK 04 (M-10): постоянной подписи на две строки над карточкой больше
    // нет; смысл режима — в подсказке «i» в шапке.
    expect(find.text(l10n.practiceSubtitle), findsNothing);
    expect(find.byKey(const ValueKey<String>('review-info')), findsOneWidget);
    expect(find.text('Первый вопрос'), findsOneWidget);
    expect(find.text('Первый ответ'), findsNothing);
    // Аудит v7 (G1): до раскрытия ответа панели оценок нет в дереве вообще —
    // ни активной, ни серой, ни с подсказкой.
    expect(find.text(l10n.ratingAgain), findsNothing);
    expect(find.text(l10n.ratingGood), findsNothing);
    expect(
      find.byKey(const ValueKey<String>('review-rating-good')),
      findsNothing,
    );
    expect(
      find.byKey(const ValueKey<String>('practice-reveal')),
      findsOneWidget,
      reason: 'единственное действие лицевой стороны',
    );
    expect(
      find.byKey(const ValueKey<String>('review-interval-good')),
      findsNothing,
      reason: 'в тренировке нет прогноза интервалов',
    );

    await tester.tap(find.byKey(const ValueKey<String>('practice-card')));
    await tester.pumpAndSettle();
    expect(find.text('Первый ответ'), findsOneWidget);
    expect(find.text(l10n.ratingGood), findsOneWidget);
    // ADR-045: в тренировке нет прогноза интервалов — ни до, ни после ответа.
    for (final String rating in <String>['again', 'hard', 'good', 'easy']) {
      expect(
        find.byKey(ValueKey<String>('review-interval-$rating')),
        findsNothing,
      );
    }
    expect(
      find.byKey(const ValueKey<String>('practice-reveal')),
      findsNothing,
      reason: 'после раскрытия действие «Показать ответ» исчезает',
    );
  });

  testWidgets(
    'оценок до раскрытия нет в дереве, после раскрытия — четыре (G1)',
    (WidgetTester tester) async {
      await pumpPractice(tester, overrides: overridesFor(cardsToPractice()));

      for (final String name in <String>['again', 'hard', 'good', 'easy']) {
        expect(
          find.byKey(ValueKey<String>('review-rating-$name')),
          findsNothing,
          reason: 'тренировка: панели оценок до ответа нет («$name»)',
        );
      }
      await tester.sendKeyEvent(LogicalKeyboardKey.digit3);
      await tester.pumpAndSettle();
      expect(practice.ratings, isEmpty);

      await reveal(tester);
      for (final String name in <String>['again', 'hard', 'good', 'easy']) {
        final FilledButton button = tester.widget<FilledButton>(
          find.byKey(ValueKey<String>('review-rating-$name')),
        );
        expect(
          button.onPressed,
          isNotNull,
          reason: 'после раскрытия «$name» активна',
        );
      }
    },
  );

  testWidgets('оценка пишется как practice и ведёт к следующей карточке', (
    WidgetTester tester,
  ) async {
    await pumpPractice(tester, overrides: overridesFor(cardsToPractice()));

    await tester.tap(find.byKey(const ValueKey<String>('practice-card')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey<String>('review-rating-good')));
    await tester.pumpAndSettle();

    expect(practice.cardIds, <String>['card-1']);
    expect(practice.ratings, <Rating>[Rating.good]);
    expect(find.text('Второй вопрос'), findsOneWidget);

    await reveal(tester);
    await tester.tap(find.byKey(const ValueKey<String>('review-rating-easy')));
    await tester.pumpAndSettle();

    final AppLocalizations l10n = l10nOf(tester);
    expect(find.text(l10n.practiceCompletedTitle), findsOneWidget);
    expect(
      find.byKey(const ValueKey<String>('completion-result')),
      findsOneWidget,
    );
    expect(find.text(l10n.sessionCompletionPracticeUnit(2)), findsOneWidget);
    expect(find.text(l10n.sessionCompletionPracticeNote), findsOneWidget);
    expect(find.text(l10n.sessionCompletionToDeck), findsOneWidget);
    expect(find.text(l10n.sessionCompletionTime), findsNothing);
    expect(practice.ratings, <Rating>[Rating.good, Rating.easy]);
  });

  testWidgets('undo возвращает карточку и удаляет запись тренировки', (
    WidgetTester tester,
  ) async {
    await pumpPractice(tester, overrides: overridesFor(cardsToPractice()));

    await reveal(tester);
    await tester.tap(find.byKey(const ValueKey<String>('review-rating-hard')));
    await tester.pumpAndSettle();
    expect(find.text('Второй вопрос'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey<String>('review-undo')));
    await tester.pumpAndSettle();

    final AppLocalizations l10n = l10nOf(tester);
    expect(practice.undoneLogIds, <String>['practice-log-1']);
    expect(
      find.text('Первый ответ'),
      findsOneWidget,
      reason: 'после undo карточка возвращается раскрытой',
    );
    expect(find.text(l10n.reviewUndoneMessage), findsOneWidget);
  });

  testWidgets('ошибка записи: сообщение из ARB, карточка та же', (
    WidgetTester tester,
  ) async {
    final List<Override> overrides = overridesFor(cardsToPractice());
    await pumpPractice(tester, overrides: overrides);
    practice.recordError = StateError('БД недоступна');
    await reveal(tester);

    await tester.tap(find.byKey(const ValueKey<String>('review-rating-good')));
    await tester.pumpAndSettle();

    final AppLocalizations l10n = l10nOf(tester);
    expect(find.text(l10n.reviewSaveError), findsOneWidget);
    expect(find.textContaining('БД недоступна'), findsNothing);
    expect(find.text('Первый вопрос'), findsOneWidget);
  });

  testWidgets('пустая колода — пустое состояние тренировки', (
    WidgetTester tester,
  ) async {
    await pumpPractice(tester, overrides: overridesFor(const <Card>[]));
    final AppLocalizations l10n = l10nOf(tester);

    expect(find.text(l10n.practiceEmptyTitle), findsOneWidget);
    expect(find.text(l10n.practiceEmptyMessage), findsOneWidget);
    expect(find.text(l10n.reviewBack), findsOneWidget);
  });

  testWidgets('ошибка загрузки карточек — сообщение из ARB и повтор', (
    WidgetTester tester,
  ) async {
    final List<Override> overrides = overridesFor(cardsToPractice());
    cards.cardsByDeckError = StateError('boom');
    await pumpPractice(tester, overrides: overrides);
    final AppLocalizations l10n = l10nOf(tester);

    expect(find.text(l10n.reviewLoadError), findsOneWidget);
    expect(find.textContaining('boom'), findsNothing);

    cards.cardsByDeckError = null;
    // F07: повтор в состоянии ошибки — основное действие (filled).
    await tester.tap(find.widgetWithText(FilledButton, l10n.retry));
    await tester.pumpAndSettle();
    expect(find.text('Первый вопрос'), findsOneWidget);
  });

  // SM-013: Undo последней тренировочной оценки после завершения Practice.
  //
  // Тренировка не пишет FSRS и не расходует дневной лимит: отмена удаляет
  // только последнюю строку `review_logs` с `mode = 'practice'`, более ранние
  // попытки и расписание карточек остаются нетронутыми.
  group('SM-013: Undo последней оценки после завершения (Practice)', () {
    Finder undoAction() =>
        find.byKey(const ValueKey<String>('completion-undo'));

    Future<void> completePractice(WidgetTester tester) async {
      await reveal(tester);
      await tester.tap(
        find.byKey(const ValueKey<String>('review-rating-good')),
      );
      await tester.pumpAndSettle();
      await reveal(tester);
      await tester.tap(
        find.byKey(const ValueKey<String>('review-rating-easy')),
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey<String>('session-completion')),
        findsOneWidget,
      );
    }

    testWidgets(
      'завершение: Undo удаляет последнюю запись и возвращает карточку',
      (WidgetTester tester) async {
        await pumpPractice(tester, overrides: overridesFor(cardsToPractice()));
        await completePractice(tester);
        final AppLocalizations l10n = l10nOf(tester);

        expect(undoAction(), findsOneWidget);
        expect(find.text(l10n.sessionCompletionUndo), findsOneWidget);

        await tester.tap(undoAction());
        await tester.pumpAndSettle();

        expect(
          find.byKey(const ValueKey<String>('session-completion')),
          findsNothing,
        );
        expect(find.text(l10n.practiceCompletedTitle), findsNothing);
        expect(practice.undoneLogIds, <String>['practice-log-2']);
        expect(practice.undoModes, <String>[
          'practice',
        ], reason: 'отменяется только тренировочная запись');
        // Последняя карточка снова доступна и раскрыта.
        expect(find.text('Второй вопрос'), findsOneWidget);
        expect(find.text('Второй ответ'), findsOneWidget);
        expect(
          tester
              .widget<FilledButton>(
                find.byKey(const ValueKey<String>('review-rating-good')),
              )
              .onPressed,
          isNotNull,
        );
        expect(find.text(l10n.reviewUndoneMessage), findsOneWidget);
        expect(practice.cardIds, <String>['card-1', 'card-2']);
      },
    );

    testWidgets('повторная оценка после Undo снова завершает тренировку', (
      WidgetTester tester,
    ) async {
      await pumpPractice(tester, overrides: overridesFor(cardsToPractice()));
      await completePractice(tester);
      await tester.tap(undoAction());
      await tester.pumpAndSettle();

      await tester.tap(
        find.byKey(const ValueKey<String>('review-rating-hard')),
      );
      await tester.pumpAndSettle();

      final AppLocalizations l10n = l10nOf(tester);
      expect(
        find.byKey(const ValueKey<String>('session-completion')),
        findsOneWidget,
      );
      expect(find.text(l10n.sessionCompletionPracticeUnit(2)), findsOneWidget);
      expect(practice.ratings, <Rating>[Rating.good, Rating.easy, Rating.hard]);
      expect(practice.undoneLogIds, <String>['practice-log-2']);
    });

    testWidgets('клавиша ← на экране завершения отменяет последнюю оценку', (
      WidgetTester tester,
    ) async {
      await pumpPractice(tester, overrides: overridesFor(cardsToPractice()));
      await completePractice(tester);

      await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey<String>('session-completion')),
        findsNothing,
      );
      expect(find.text('Второй ответ'), findsOneWidget);
      expect(practice.undoneLogIds, <String>['practice-log-2']);
    });

    testWidgets('во время транзакции Undo заблокирован один раз', (
      WidgetTester tester,
    ) async {
      await pumpPractice(tester, overrides: overridesFor(cardsToPractice()));
      await completePractice(tester);
      final Completer<void> gate = Completer<void>();
      practice.undoGate = gate;

      await tester.tap(undoAction());
      await tester.pump();
      expect(tester.widget<OutlinedButton>(undoAction()).onPressed, isNull);
      await tester.tap(undoAction());
      await tester.pump();

      gate.complete();
      await tester.pumpAndSettle();

      expect(practice.undoneLogIds, <String>['practice-log-2']);
      expect(
        find.byKey(const ValueKey<String>('session-completion')),
        findsNothing,
      );
    });

    testWidgets('ошибка БД при Undo оставляет завершение', (
      WidgetTester tester,
    ) async {
      await pumpPractice(tester, overrides: overridesFor(cardsToPractice()));
      await completePractice(tester);
      practice.undoError = StateError('нет связи');

      await tester.tap(undoAction());
      await tester.pumpAndSettle();

      final AppLocalizations l10n = l10nOf(tester);
      expect(find.text(l10n.reviewUndoError), findsOneWidget);
      expect(
        find.byKey(const ValueKey<String>('session-completion')),
        findsOneWidget,
      );
      expect(practice.undoneLogIds, isEmpty);

      practice.undoError = null;
      await tester.tap(undoAction());
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey<String>('session-completion')),
        findsNothing,
      );
      expect(practice.undoneLogIds, <String>['practice-log-2']);
    });
  });

  // RM-07 (F-04): экран тренировки закрывается, пока запись оценки ждёт БД.
  // После dispose экран не трогает `ref` (haptics) и не показывает ошибку
  // сохранения; сама practice-запись остаётся в журнале.
  group('RM-07: экран закрыт во время записи оценки', () {
    late List<Object?> haptics;

    /// Перехватывает платформенные haptics так же, как тесты Classic.
    void countHaptics(WidgetTester tester) {
      haptics = <Object?>[];
      final TestWidgetsFlutterBinding harness = tester.binding;
      harness.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (MethodCall call) async {
          if (call.method == 'HapticFeedback.vibrate') {
            haptics.add(call.arguments);
          }
          return null;
        },
      );
      addTearDown(
        () => harness.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          null,
        ),
      );
    }

    /// Раскрывает ответ и начинает запись, задерживая её на `recordGate`.
    Future<Completer<void>> startGatedRating(WidgetTester tester) async {
      await pumpPractice(tester, overrides: overridesFor(cardsToPractice()));
      await reveal(tester);
      final Completer<void> gate = Completer<void>();
      practice.recordGate = gate;
      await tester.tap(
        find.byKey(const ValueKey<String>('review-rating-good')),
      );
      await tester.pump();
      expect(practice.ratings, isEmpty, reason: 'запись ещё ждёт БД');
      return gate;
    }

    testWidgets('нет исключения и haptic, practice-запись остаётся', (
      WidgetTester tester,
    ) async {
      countHaptics(tester);
      final Completer<void> gate = await startGatedRating(tester);

      await tester.pumpWidget(const SizedBox());
      haptics.clear();

      gate.complete();
      await tester.pump();
      await tester.pump();

      expect(tester.takeException(), isNull);
      expect(practice.ratings, <Rating>[
        Rating.good,
      ], reason: 'запись уже в журнале и не откатывается экраном');
      expect(practice.cardIds, <String>['card-1']);
      expect(haptics, isEmpty, reason: 'haptic не играется на disposed экране');
    });

    testWidgets('ошибка записи после закрытия экрана не всплывает', (
      WidgetTester tester,
    ) async {
      countHaptics(tester);
      final Completer<void> gate = await startGatedRating(tester);

      await tester.pumpWidget(const SizedBox());
      haptics.clear();

      gate.completeError(StateError('БД недоступна'));
      await tester.pump();
      await tester.pump();

      expect(tester.takeException(), isNull);
      expect(practice.ratings, isEmpty);
      expect(haptics, isEmpty);
    });

    testWidgets('живой экран: haptic оценки по-прежнему играется', (
      WidgetTester tester,
    ) async {
      countHaptics(tester);
      await pumpPractice(tester, overrides: overridesFor(cardsToPractice()));
      await reveal(tester);

      await tester.tap(
        find.byKey(const ValueKey<String>('review-rating-good')),
      );
      await tester.pumpAndSettle();

      expect(
        haptics,
        contains('HapticFeedbackType.lightImpact'),
        reason: 'нормальный путь: haptic «Знаю» не потерян',
      );
      expect(practice.ratings, <Rating>[Rating.good]);
    });
  });

  // TG-11 (Practice-часть, RM-16): 320×720 не входил ни в один тест экрана
  // тренировки (матрица начиналась с 360; 320 встречался только в
  // latex-сценарии широкой формулы). Проверяется фактическая геометрия и
  // нажатия, а не наличие виджетов.
  group('TG-11 · Тренировка 320×720', () {
    for (final double scale in <double>[1, 1.3, 1.5]) {
      testWidgets('${(scale * 100).round()} %: карточка, раскрытие и оценки', (
        WidgetTester tester,
      ) async {
        const Size size = Size(320, 720);
        final List<Override> overrides = overridesFor(cardsToPractice());
        await pumpPractice(
          tester,
          overrides: overrides,
          size: size,
          textScale: scale,
        );
        final AppLocalizations l10n = l10nOf(tester);

        expect(tester.takeException(), isNull, reason: '320 @$scale');
        expect(find.byType(PracticeSessionScreen), findsOneWidget);
        expect(find.text(l10n.practiceTitle), findsOneWidget);

        final Finder card = find.byKey(const ValueKey<String>('practice-card'));
        expectFullyOnScreen(
          tester,
          card,
          size,
          reason: '320 @$scale: карточка',
        );
        final Finder revealButton = find.byKey(
          const ValueKey<String>('practice-reveal'),
        );
        expectHitTestable(
          tester,
          revealButton,
          reason: '320 @$scale: «Показать ответ»',
        );
        await tester.tap(revealButton);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull, reason: '320 @$scale: ответ');

        expect(find.text('Первый ответ'), findsOneWidget);
        final Finder good = find.byKey(
          const ValueKey<String>('review-rating-good'),
        );
        expectFullyOnScreen(
          tester,
          good,
          size,
          reason: '320 @$scale: панель оценок',
        );
        expectHitTestable(tester, good, reason: '320 @$scale: «Знаю»');

        await tester.tap(good);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull, reason: '320 @$scale: оценка');
        expect(practice.ratings, <Rating>[Rating.good]);
        expect(find.byType(PracticeSessionScreen), findsOneWidget);
      });
    }
  });
}
