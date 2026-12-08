import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' hide Card;

import 'package:tezo/domain/cards/card.dart';
import 'package:tezo/domain/review/review.dart';
import 'package:tezo/ui/study/multiple_choice_screen.dart';
import 'package:tezo/ui/study/typing_screen.dart';

import '../../helpers/decks_fakes.dart';
import '../../helpers/pump_app.dart';
import '../../helpers/review_fakes.dart';

/// SM-002 / SM-004 / SM-005 на экранах Тест / Ввод / Верно-Неверно:
/// Retry пишется тренировкой (Scheduler не вызывается второй раз), Undo
/// убирает карточку из ошибок, override «Я был прав» не оставляет ошибку.
void main() {
  final DateTime now = DateTime.utc(2026, 12, 6, 12);
  final List<String> answers = <String>[
    'Митохондрия',
    'Рибосома',
    'Хлоропласт',
    'Лизосома',
    'Гольджи',
  ];

  List<Card> cards() {
    return <Card>[
      for (var index = 0; index < answers.length; index++)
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
  }

  Future<
    ({
      CountingScheduler scheduler,
      FakeReviewRepository reviews,
      FakePracticeRepository practice,
    })
  >
  pumpScreen(
    WidgetTester tester, {
    required String location,
    required List<Card> deck,
  }) async {
    final CountingScheduler scheduler = CountingScheduler();
    final FakeReviewRepository reviewRepository = FakeReviewRepository()
      ..previousCard = deck.first;
    final FakePracticeRepository practiceRepository = FakePracticeRepository();
    await tester.pumpWidget(
      appWithRouter(
        overrides: decksOverrides(
          deckRepository: FakeDeckRepository(),
          cardRepository: FakeCardRepository(cards: deck),
          reviewRepository: reviewRepository,
          practiceRepository: practiceRepository,
          scheduler: scheduler,
        ),
        routes: decksRoutes(),
        initialLocation: location,
      ),
    );
    await tester.pumpAndSettle();
    return (
      scheduler: scheduler,
      reviews: reviewRepository,
      practice: practiceRepository,
    );
  }

  Future<void> tapAndSettle(WidgetTester tester, Finder finder) async {
    await tester.tap(finder);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
  }

  int wrongOptionIndex(WidgetTester tester, String correct) {
    for (var index = 0; index < 4; index++) {
      final Finder key = find.byKey(ValueKey<String>('study-option-$index'));
      final Finder text = find.descendant(of: key, matching: find.byType(Text));
      if (text.evaluate().isEmpty) continue;
      final String? label = tester.widget<Text>(text.first).data;
      if (label != null && label != correct) return index;
    }
    return -1;
  }

  int correctOptionIndex(WidgetTester tester, String correct) {
    for (var index = 0; index < 4; index++) {
      final Finder key = find.byKey(ValueKey<String>('study-option-$index'));
      if (find
          .descendant(of: key, matching: find.text(correct))
          .evaluate()
          .isNotEmpty) {
        return index;
      }
    }
    return -1;
  }

  group('Тест', () {
    testWidgets('Retry пишется тренировкой, Scheduler не вызывается', (
      tester,
    ) async {
      final state = await pumpScreen(
        tester,
        location: '/decks/deck-1/test',
        deck: cards(),
      );
      for (var attempt = 0; attempt < answers.length; attempt++) {
        final int wrong = wrongOptionIndex(tester, answers[attempt]);
        await tapAndSettle(
          tester,
          find.byKey(ValueKey<String>('study-option-$wrong')),
        );
        await tapAndSettle(
          tester,
          find.byKey(const ValueKey<String>('test-next')),
        );
      }
      expect(
        find.byKey(const ValueKey<String>('study-results')),
        findsOneWidget,
      );
      final int fsrsBeforeRetry = state.scheduler.reviewCalls;
      expect(state.reviews.cardIds, hasLength(answers.length));

      await tapAndSettle(
        tester,
        find.byKey(const ValueKey<String>('study-repeat-mistakes')),
      );
      final int correct = correctOptionIndex(tester, answers.first);
      await tapAndSettle(
        tester,
        find.byKey(ValueKey<String>('study-option-$correct')),
      );

      expect(state.scheduler.reviewCalls, fsrsBeforeRetry);
      expect(state.reviews.cardIds, hasLength(answers.length));
      expect(state.practice.cardIds, <String>['card-0']);
      expect(state.practice.modes, <String>[reviewModePractice]);
    });

    testWidgets('Undo ошибки убирает карточку из итогового списка', (
      tester,
    ) async {
      final state = await pumpScreen(
        tester,
        location: '/decks/deck-1/test',
        deck: cards(),
      );
      final int wrong = wrongOptionIndex(tester, answers.first);
      await tapAndSettle(
        tester,
        find.byKey(ValueKey<String>('study-option-$wrong')),
      );
      await tapAndSettle(
        tester,
        find.byKey(const ValueKey<String>('review-undo')),
      );
      expect(state.reviews.undone, hasLength(1));

      for (var attempt = 0; attempt < answers.length; attempt++) {
        final int correct = correctOptionIndex(tester, answers[attempt]);
        await tapAndSettle(
          tester,
          find.byKey(ValueKey<String>('study-option-$correct')),
        );
        await tapAndSettle(
          tester,
          find.byKey(const ValueKey<String>('test-next')),
        );
      }

      final l10n = l10nOf(tester);
      expect(find.text(l10n.testAccuracy(100)), findsOneWidget);
      expect(
        find.byKey(const ValueKey<String>('study-repeat-mistakes')),
        findsNothing,
        reason: 'отменённая ошибка не должна предлагаться к повтору',
      );
      expect(
        find.byKey(const ValueKey<String>('study-mistakes-list')),
        findsNothing,
      );
    });
  });

  group('Ввод ответа', () {
    testWidgets('«Я был прав» удаляет карточку из ошибок', (tester) async {
      final state = await pumpScreen(
        tester,
        location: '/decks/deck-1/typing',
        deck: cards().take(1).toList(),
      );
      await tester.enterText(
        find.byKey(const ValueKey<String>('typing-input')),
        'Блк',
      );
      await tapAndSettle(
        tester,
        find.byKey(const ValueKey<String>('typing-check')),
      );
      await tapAndSettle(
        tester,
        find.byKey(const ValueKey<String>('typing-i-was-right')),
      );
      await tapAndSettle(
        tester,
        find.byKey(const ValueKey<String>('typing-next')),
      );

      final l10n = l10nOf(tester);
      expect(find.text(l10n.testAccuracy(100)), findsOneWidget);
      expect(
        find.byKey(const ValueKey<String>('study-repeat-mistakes')),
        findsNothing,
        reason: 'ошибка исправлена через «Я был прав»',
      );
      expect(state.reviews.undone, hasLength(1));
    });

    testWidgets('Retry не вызывает Scheduler и пишет mode practice', (
      tester,
    ) async {
      final state = await pumpScreen(
        tester,
        location: '/decks/deck-1/typing',
        deck: cards(),
      );
      for (var attempt = 0; attempt < answers.length; attempt++) {
        await tapAndSettle(
          tester,
          find.byKey(const ValueKey<String>('typing-show-answer')),
        );
        await tapAndSettle(
          tester,
          find.byKey(const ValueKey<String>('typing-next')),
        );
      }
      expect(find.byType(TypingScreen), findsOneWidget);
      final int fsrsBeforeRetry = state.scheduler.reviewCalls;
      expect(state.reviews.cardIds, hasLength(answers.length));

      await tapAndSettle(
        tester,
        find.byKey(const ValueKey<String>('study-repeat-mistakes')),
      );
      await tester.enterText(
        find.byKey(const ValueKey<String>('typing-input')),
        answers.first,
      );
      await tapAndSettle(
        tester,
        find.byKey(const ValueKey<String>('typing-check')),
      );

      expect(state.scheduler.reviewCalls, fsrsBeforeRetry);
      expect(state.reviews.cardIds, hasLength(answers.length));
      expect(state.practice.cardIds, <String>['card-0']);
      expect(state.practice.modes, <String>[reviewModePractice]);
    });
  });

  group('Верно/Неверно', () {
    testWidgets('Retry не вызывает Scheduler и пишет mode practice', (
      tester,
    ) async {
      final state = await pumpScreen(
        tester,
        location: '/decks/deck-1/true-false',
        deck: cards(),
      );
      final l10n = l10nOf(tester);
      for (var attempt = 0; attempt < answers.length; attempt++) {
        final String statement = plainTextUnder(
          tester,
          find.byKey(const ValueKey<String>('tf-statement')),
        );
        final bool isTrue =
            statement == l10n.trueFalseStatement(answers[attempt]);
        await tapAndSettle(
          tester,
          find.byKey(ValueKey<String>(isTrue ? 'tf-false' : 'tf-true')),
        );
        await tapAndSettle(
          tester,
          find.byKey(const ValueKey<String>('tf-next')),
        );
      }
      expect(
        find.byKey(const ValueKey<String>('study-results')),
        findsOneWidget,
      );
      final int fsrsBeforeRetry = state.scheduler.reviewCalls;
      expect(state.reviews.cardIds, hasLength(answers.length));

      await tapAndSettle(
        tester,
        find.byKey(const ValueKey<String>('study-repeat-mistakes')),
      );
      final String statement = plainTextUnder(
        tester,
        find.byKey(const ValueKey<String>('tf-statement')),
      );
      final bool isTrue = statement == l10n.trueFalseStatement(answers.first);
      await tapAndSettle(
        tester,
        find.byKey(ValueKey<String>(isTrue ? 'tf-true' : 'tf-false')),
      );

      expect(state.scheduler.reviewCalls, fsrsBeforeRetry);
      expect(state.reviews.cardIds, hasLength(answers.length));
      expect(state.practice.cardIds, <String>['card-0']);
      expect(state.practice.modes, <String>[reviewModePractice]);
      expect(find.byType(MultipleChoiceScreen), findsNothing);
    });
  });
}
