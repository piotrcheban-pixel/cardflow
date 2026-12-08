// RM-05 (F-03): итоги Study показывают обе фазы, Undo называет свою фазу.
//
// RED-контракт (до production-исправления):
// - после Retry видны два различимых блока: «Основной проход» и «Повторение»;
//   лицевой результат остаётся результатом основного прохода, а не Retry;
// - когда повтор не выполнялся, второй блок прямо говорит об этом;
// - Undo всегда показывает, ответ какого прохода будет отменён (в пустом
//   Retry — основного), и индикатор обновляется после каждой отмены;
// - результаты пересчитываются из фактической истории, а не из UI-состояния.
library;

import 'dart:async';

import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' hide Card;

import 'package:tezo/domain/cards/card.dart';
import 'package:tezo/l10n/app_localizations.dart';
import 'package:tezo/ui/study/study_session_chrome.dart';
import 'package:tezo/ui/study/study_session_controller.dart';

import '../../helpers/adaptive_harness.dart';
import '../../helpers/decks_fakes.dart';
import '../../helpers/pump_app.dart';
import '../../helpers/review_fakes.dart';
import '../../helpers/test_fonts.dart';

void main() {
  setUpAll(loadTestFonts);

  final DateTime now = DateTime.utc(2026, 12, 6, 12);
  const List<String> answers = <String>[
    'Митохондрия',
    'Рибосома',
    'Хлоропласт',
    'Лизосома',
    'Гольджи',
  ];

  List<Card> deck(int count) => <Card>[
    for (var index = 0; index < count; index++)
      makeCard(
        id: 'card-$index',
        deckId: 'deck-1',
        front: 'Вопрос $index?',
        back: answers[index],
        state: CardState.newCard,
        createdAt: now,
        updatedAt: now,
      ),
  ];

  Future<({FakeReviewRepository reviews, FakePracticeRepository practice})>
  pumpScreen(WidgetTester tester, {required List<Card> cards}) async {
    final FakeReviewRepository reviews = FakeReviewRepository();
    if (cards.isNotEmpty) reviews.previousCard = cards.first;
    final FakePracticeRepository practice = FakePracticeRepository();
    await tester.pumpWidget(
      appWithRouter(
        overrides: decksOverrides(
          deckRepository: FakeDeckRepository(),
          cardRepository: FakeCardRepository(cards: cards),
          reviewRepository: reviews,
          practiceRepository: practice,
        ),
        routes: decksRoutes(),
        initialLocation: '/decks/deck-1/test',
      ),
    );
    await tester.pumpAndSettle();
    return (reviews: reviews, practice: practice);
  }

  /// Индекс варианта с текстом [answer].
  int optionOf(WidgetTester tester, String answer) {
    for (var index = 0; index < 4; index++) {
      final Finder option = find.byKey(ValueKey<String>('study-option-$index'));
      if (find
          .descendant(of: option, matching: find.text(answer))
          .evaluate()
          .isNotEmpty) {
        return index;
      }
    }
    fail('вариант «$answer» не найден');
  }

  /// Верный ответ текущего вопроса определяется по тексту вопроса «Теста».
  String currentAnswer(WidgetTester tester) {
    for (var index = 0; index < answers.length; index++) {
      if (find.text('Вопрос $index?').evaluate().isNotEmpty) {
        return answers[index];
      }
    }
    fail('вопрос «Теста» не найден');
  }

  Future<void> tapAndSettle(WidgetTester tester, Finder finder) async {
    await tester.tap(finder);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
  }

  /// Отвечает на текущий вопрос «Теста»; [correct] — выбрать верный вариант.
  Future<void> answer(WidgetTester tester, {required bool correct}) async {
    final int right = optionOf(tester, currentAnswer(tester));
    final int option = correct ? right : (right + 1) % 4;
    await tapAndSettle(
      tester,
      find.byKey(ValueKey<String>('study-option-tap-$option')),
    );
    await tapAndSettle(tester, find.byKey(const ValueKey<String>('test-next')));
  }

  Future<void> answerSequence(
    WidgetTester tester,
    List<bool> correctness,
  ) async {
    for (final bool correct in correctness) {
      await answer(tester, correct: correct);
    }
  }

  /// Основной проход 1 из 4; ошибки — card-1, card-2, card-3.
  const List<bool> initialOneOfFour = <bool>[true, false, false, false];

  group('Результаты фаз', () {
    testWidgets('без повтора: два блока, повторение не выполнялось', (
      WidgetTester tester,
    ) async {
      await pumpScreen(tester, cards: deck(4));
      final AppLocalizations l10n = l10nOf(tester);
      await answerSequence(tester, initialOneOfFour);

      expect(
        find.byKey(const ValueKey<String>('study-results')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey<String>('study-results-phase-initial')),
        findsOneWidget,
        reason: 'блок основного прохода обязателен',
      );
      expect(
        find.byKey(const ValueKey<String>('study-results-phase-retry')),
        findsOneWidget,
        reason: 'блок повторения обязателен даже без повтора',
      );
      expect(find.text(l10n.studyPhaseInitialTitle), findsOneWidget);
      expect(find.text(l10n.studyPhaseRetryTitle), findsOneWidget);
      expect(find.text(l10n.studyPhaseSummary(25, 1, 4)), findsOneWidget);
      expect(
        find.text(l10n.studyPhaseNotPerformed),
        findsOneWidget,
        reason: 'пустой повтор должен быть назван явно',
      );
      expect(
        find.text(l10n.testAccuracy(25)),
        findsOneWidget,
        reason: 'лицевой результат — итог основного прохода',
      );
    });

    testWidgets('после повтора: оба блока, Initial не подменяется Retry', (
      WidgetTester tester,
    ) async {
      await pumpScreen(tester, cards: deck(4));
      final AppLocalizations l10n = l10nOf(tester);
      await answerSequence(tester, initialOneOfFour);
      expect(
        find.byKey(const ValueKey<String>('study-repeat-mistakes')),
        findsOneWidget,
      );

      await tapAndSettle(
        tester,
        find.byKey(const ValueKey<String>('study-repeat-mistakes')),
      );
      // Повторение: 2 из 3 (67 %), ошибка остаётся одна — card-3.
      await answerSequence(tester, const <bool>[true, true, false]);

      expect(
        find.byKey(const ValueKey<String>('study-results')),
        findsOneWidget,
      );
      expect(
        find.text(l10n.studyPhaseSummary(25, 1, 4)),
        findsOneWidget,
        reason: 'результат основного прохода не исчезает после повтора',
      );
      expect(
        find.text(l10n.studyPhaseSummary(67, 2, 3)),
        findsOneWidget,
        reason: 'результат повторения считается отдельно',
      );
      expect(
        find.text(l10n.testAccuracy(25)),
        findsOneWidget,
        reason: 'лицевой результат — основной проход',
      );
      expect(
        find.text(l10n.testAccuracy(67)),
        findsNothing,
        reason: 'точность Retry не должна выглядеть результатом теста',
      );
      expect(
        find.text(l10n.studyWrongListTitleRetry),
        findsOneWidget,
        reason: 'ошибки активной фазы подписаны как ошибки повторения',
      );
      expect(
        find.byKey(const ValueKey<String>('study-mistakes-list')),
        findsOneWidget,
      );
    });

    testWidgets('повторное построение итогов не меняет статистику', (
      WidgetTester tester,
    ) async {
      final AppLocalizations l10n = await pumpResultsHost(
        tester,
        retry: const StudySessionResult(
          phase: StudySessionPhase.retry,
          total: 2,
          answeredCount: 2,
          correctCount: 1,
          wrongCount: 1,
          wrongCards: <Card>[],
        ),
      );
      for (var index = 0; index < 3; index++) {
        await tester.tap(find.byKey(const ValueKey<String>('rebuild')));
        await tester.pump();
        expect(find.text(l10n.studyPhaseSummary(25, 1, 4)), findsOneWidget);
        expect(find.text(l10n.studyPhaseSummary(50, 1, 2)), findsOneWidget);
      }
      expect(
        find.byKey(const ValueKey<String>('study-results-phase-initial')),
        findsOneWidget,
        reason: 'rebuild не дублирует блок основного прохода',
      );
      expect(
        find.byKey(const ValueKey<String>('study-results-phase-retry')),
        findsOneWidget,
        reason: 'rebuild не дублирует блок повторения',
      );
    });

    testWidgets('частичный повтор показывает фактическое число ответов', (
      WidgetTester tester,
    ) async {
      final AppLocalizations l10n = await pumpResultsHost(
        tester,
        retry: const StudySessionResult(
          phase: StudySessionPhase.retry,
          total: 3,
          answeredCount: 1,
          correctCount: 0,
          wrongCount: 1,
          wrongCards: <Card>[],
        ),
      );
      expect(
        find.text(l10n.studyPhaseSummary(0, 0, 1)),
        findsOneWidget,
        reason: 'знаменатель — фактические ответы, а не план повтора',
      );
      expect(
        find.text(l10n.studyPhaseSummary(25, 1, 4)),
        findsOneWidget,
        reason: 'результат основного прохода не меняется',
      );
    });

    testWidgets('после Undo итоги соответствуют фактическим записям', (
      WidgetTester tester,
    ) async {
      final ({FakeReviewRepository reviews, FakePracticeRepository practice})
      state = await pumpScreen(tester, cards: deck(4));
      final AppLocalizations l10n = l10nOf(tester);
      await answerSequence(tester, initialOneOfFour);
      await tapAndSettle(
        tester,
        find.byKey(const ValueKey<String>('study-repeat-mistakes')),
      );
      // Один ответ повтора, затем отмена.
      await answer(tester, correct: true);
      await tapAndSettle(
        tester,
        find.byKey(const ValueKey<String>('review-undo')),
      );
      expect(state.practice.undoneLogIds, hasLength(1));

      // Вторая отмена возвращает в основной проход и снимает последний ответ.
      await tapAndSettle(
        tester,
        find.byKey(const ValueKey<String>('review-undo')),
      );
      expect(state.reviews.undone, hasLength(1));

      // Завершаем основной проход: последняя карточка отвечена верно → 2 из 4.
      await answer(tester, correct: true);
      expect(find.text(l10n.studyPhaseSummary(50, 2, 4)), findsOneWidget);
      expect(
        find.text(l10n.studyPhaseNotPerformed),
        findsOneWidget,
        reason: 'раунд повтора отменён вместе с ответом основного прохода',
      );
    });
  });

  group('Фаза цели Undo', () {
    testWidgets('без истории Undo и индикатор отсутствуют', (
      WidgetTester tester,
    ) async {
      await pumpScreen(tester, cards: deck(4));
      final AppLocalizations l10n = l10nOf(tester);
      expect(find.byKey(const ValueKey<String>('review-undo')), findsNothing);
      expect(
        find.byKey(const ValueKey<String>('study-undo-target')),
        findsNothing,
      );
      expect(find.text(l10n.studyUndoIndicatorInitial), findsNothing);
    });

    testWidgets('ответ основного прохода: индикатор называет основной проход', (
      WidgetTester tester,
    ) async {
      await pumpScreen(tester, cards: deck(4));
      final AppLocalizations l10n = l10nOf(tester);

      await answer(tester, correct: false);

      expect(
        find.text(l10n.studyUndoIndicatorInitial),
        findsOneWidget,
        reason: 'цель отмены — ответ основного прохода',
      );
      final IconButton undo = tester.widget<IconButton>(
        find.byKey(const ValueKey<String>('review-undo')),
      );
      expect(undo.tooltip, l10n.studyUndoTargetInitial);
    });

    testWidgets('пустой повтор: индикатор явно указывает основной проход', (
      WidgetTester tester,
    ) async {
      await pumpScreen(tester, cards: deck(4));
      final AppLocalizations l10n = l10nOf(tester);
      await answerSequence(tester, const <bool>[false, true, true, true]);
      await tapAndSettle(
        tester,
        find.byKey(const ValueKey<String>('study-repeat-mistakes')),
      );

      expect(
        find.text(l10n.studyUndoIndicatorInitial),
        findsOneWidget,
        reason: 'в пустом Retry отменяется ответ основного прохода',
      );
      expect(find.text(l10n.studyUndoIndicatorRetry), findsNothing);
      final IconButton undo = tester.widget<IconButton>(
        find.byKey(const ValueKey<String>('review-undo')),
      );
      expect(
        undo.tooltip,
        l10n.studyUndoTargetInitial,
        reason: 'кнопка обязана называть свою фазу, а не «оценку» вообще',
      );
    });

    testWidgets(
      'ответ повтора: индикатор называет повторение; после Undo — снова основной проход',
      (WidgetTester tester) async {
        final ({FakeReviewRepository reviews, FakePracticeRepository practice})
        state = await pumpScreen(tester, cards: deck(4));
        final AppLocalizations l10n = l10nOf(tester);
        // Три ошибки → в повторе три карточки: после первого ответа экран
        // остаётся в фазе повтора (а не переходит сразу к итогам).
        await answerSequence(tester, initialOneOfFour);
        await tapAndSettle(
          tester,
          find.byKey(const ValueKey<String>('study-repeat-mistakes')),
        );

        await answer(tester, correct: true);

        expect(find.text(l10n.studyUndoIndicatorRetry), findsOneWidget);
        expect(find.text(l10n.studyUndoIndicatorInitial), findsNothing);
        expect(
          tester
              .widget<IconButton>(
                find.byKey(const ValueKey<String>('review-undo')),
              )
              .tooltip,
          l10n.studyUndoTargetRetry,
        );

        await tapAndSettle(
          tester,
          find.byKey(const ValueKey<String>('review-undo')),
        );

        expect(state.practice.undoneLogIds, hasLength(1));
        expect(
          find.text(l10n.studyUndoIndicatorInitial),
          findsOneWidget,
          reason: 'после отмены повтора цель — основной проход',
        );
        expect(find.text(l10n.studyUndoIndicatorRetry), findsNothing);
      },
    );

    testWidgets('после отмены всей истории индикатор исчезает', (
      WidgetTester tester,
    ) async {
      await pumpScreen(tester, cards: deck(4));
      final AppLocalizations l10n = l10nOf(tester);
      await answer(tester, correct: false);
      expect(find.text(l10n.studyUndoIndicatorInitial), findsOneWidget);

      await tapAndSettle(
        tester,
        find.byKey(const ValueKey<String>('review-undo')),
      );

      expect(
        find.byKey(const ValueKey<String>('study-undo-target')),
        findsNothing,
      );
      expect(find.byKey(const ValueKey<String>('review-undo')), findsNothing);
      expect(find.text(l10n.studyUndoIndicatorInitial), findsNothing);
    });

    testWidgets('во время записи Undo недоступен и повторно не отменяет', (
      WidgetTester tester,
    ) async {
      final ({FakeReviewRepository reviews, FakePracticeRepository practice})
      state = await pumpScreen(tester, cards: deck(4));
      await answer(tester, correct: true);
      await answer(tester, correct: true);
      state.reviews.undoGate = Completer<void>();

      await tester.tap(find.byKey(const ValueKey<String>('review-undo')));
      await tester.pump();
      expect(
        find.byKey(const ValueKey<String>('review-undo')),
        findsNothing,
        reason: 'во время записи действие недоступно',
      );

      state.reviews.undoGate!.complete();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(state.reviews.undone, hasLength(1));

      await tester.tap(find.byKey(const ValueKey<String>('review-undo')));
      await tester.pump();
      expect(
        state.reviews.undone,
        hasLength(2),
        reason: 'повторное нажатие отменяет следующую запись, а не ту же',
      );
      expect(
        find.byKey(const ValueKey<String>('study-undo-target')),
        findsNothing,
        reason: 'история пуста — индикатор не висит',
      );
    });

    testWidgets('320×720 @150 %: индикатор виден, читается и не обрезается', (
      WidgetTester tester,
    ) async {
      const Size size = Size(320, 720);
      setAdaptiveView(tester, size: size, textScale: 1.5);
      await pumpScreen(tester, cards: deck(4));
      final AppLocalizations l10n = l10nOf(tester);

      final Finder option = find.byKey(
        const ValueKey<String>('study-option-tap-1'),
      );
      await tester.ensureVisible(option);
      await tester.pump();
      await tester.tap(option);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      expectNoFlutterError(
        tester,
        reason: '320×720 @150 %: индикатор фазы Undo',
      );
      final Finder hint = find.byKey(
        const ValueKey<String>('study-undo-target'),
      );
      expect(hint, findsOneWidget);
      expectFullyOnScreen(
        tester,
        hint,
        size,
        reason: 'индикатор фазы Undo целиком в окне',
      );
      final Finder label = find.text(l10n.studyUndoIndicatorInitial);
      expect(label, findsOneWidget);
      final Text text = tester.widget<Text>(label);
      expect(text.maxLines, isNull, reason: 'текст не обрезается');
      expect(text.overflow, isNull, reason: 'без ellipsis');
      expect(
        tester.getSize(label).height,
        greaterThan(20),
        reason: 'текст не уменьшен и занимает реальную строку',
      );
    });
  });

  group('Адаптивность итогов', () {
    testWidgets('320×720 @150 %: два блока без переполнений', (
      WidgetTester tester,
    ) async {
      const Size size = Size(320, 720);
      setAdaptiveView(tester, size: size, textScale: 1.5);
      final AppLocalizations l10n = await pumpResultsHost(
        tester,
        retry: const StudySessionResult(
          phase: StudySessionPhase.retry,
          total: 3,
          answeredCount: 3,
          correctCount: 2,
          wrongCount: 1,
          wrongCards: <Card>[],
        ),
      );
      expectNoFlutterError(tester, reason: '320×720 @150 %: итоги двух фаз');
      expect(find.text(l10n.studyPhaseSummary(25, 1, 4)), findsOneWidget);
      expect(find.text(l10n.studyPhaseSummary(67, 2, 3)), findsOneWidget);
      expect(
        find.byKey(const ValueKey<String>('study-results-done')),
        findsOneWidget,
      );
    });
  });
}

/// Хост итогов с кнопкой rebuild: проверяет устойчивость к повторной сборке.
Future<AppLocalizations> pumpResultsHost(
  WidgetTester tester, {
  StudySessionResult? retry,
}) async {
  await tester.pumpWidget(
    appWithHome(
      overrides: const <Override>[],
      home: Scaffold(
        body: StatefulBuilder(
          builder: (BuildContext context, StateSetter setState) {
            return Column(
              children: <Widget>[
                TextButton(
                  key: const ValueKey<String>('rebuild'),
                  onPressed: () => setState(() {}),
                  child: const Text('rebuild'),
                ),
                Expanded(
                  child: StudyResultsView(
                    accuracy: 25,
                    correct: 1,
                    total: 4,
                    mistakes: const <Card>[],
                    retryResult: retry,
                    onRepeatMistakes: () {},
                    onDone: () {},
                  ),
                ),
              ],
            );
          },
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return l10nOf(tester);
}
