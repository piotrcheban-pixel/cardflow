import 'package:flutter_test/flutter_test.dart';

import 'package:tezo/domain/cards/card.dart';
import 'package:tezo/domain/review/review.dart';
import 'package:tezo/domain/scheduling/rating.dart';
import 'package:tezo/domain/scheduling/scheduling_card.dart';
import 'package:tezo/domain/study/study_mode.dart';
import 'package:tezo/ui/study/study_session_controller.dart';

import '../../../helpers/decks_fakes.dart';
import '../../../helpers/review_fakes.dart';

/// SM-002 / SM-004 / SM-005: Retry без FSRS, Undo и раздельные результаты.
void main() {
  final DateTime now = DateTime.utc(2026, 12, 6, 12);

  Card card(String id, {CardState state = CardState.newCard, DateTime? due}) {
    return makeCard(
      id: id,
      deckId: 'deck-1',
      front: 'Вопрос $id?',
      back: 'Ответ $id',
      state: state,
      due: due,
      createdAt: DateTime.utc(2026, 11, 1),
      updatedAt: DateTime.utc(2026, 11, 1),
    );
  }

  /// Карточка, которую пора повторять (due в прошлом).
  Card dueCard(String id) => card(
    id,
    state: CardState.review,
    due: now.subtract(const Duration(hours: 5)),
  );

  /// Карточка с due в будущем: FSRS ей не положен и в initial-фазе.
  Card futureCard(String id) =>
      card(id, state: CardState.review, due: now.add(const Duration(days: 3)));

  _Harness harness(List<Card> cards, {StudyMode mode = StudyMode.test}) {
    final CountingScheduler scheduler = CountingScheduler();
    final FakeReviewRepository reviews = FakeReviewRepository();
    if (cards.isNotEmpty) reviews.previousCard = cards.first;
    final FakePracticeRepository practice = FakePracticeRepository();
    final StudySessionController controller = StudySessionController(
      cards: cards,
      mode: mode,
      scheduler: scheduler,
      reviewRepository: reviews,
      practiceRepository: practice,
      clock: () => now,
    )..start();
    return _Harness(controller, scheduler, reviews, practice);
  }

  Future<void> answerWrong(StudySessionController controller) =>
      controller.answer(rating: Rating.again, wasCorrect: false);

  Future<void> answerCorrect(StudySessionController controller) =>
      controller.answer(rating: Rating.good, wasCorrect: true);

  group('SM-002: Retry не вызывает Scheduler', () {
    for (final StudyMode mode in <StudyMode>[
      StudyMode.test,
      StudyMode.typing,
      StudyMode.trueFalse,
    ]) {
      test('${mode.name}: due-карточка — FSRS только в initial', () async {
        final _Harness h = harness(<Card>[dueCard('a')], mode: mode);
        expect(h.controller.state.current!.writesFsrs, isTrue);

        await answerWrong(h.controller);
        expect(h.scheduler.reviewCalls, 1);
        expect(h.reviews.cardIds, <String>['a']);
        expect(h.practice.cardIds, isEmpty);

        h.controller.repeatMistakes();
        expect(
          h.controller.state.current!.writesFsrs,
          isFalse,
          reason: 'Retry не может включить FSRS по старому due',
        );
        await answerCorrect(h.controller);

        expect(h.scheduler.reviewCalls, 1, reason: 'Scheduler в Retry — 0');
        expect(h.reviews.cardIds, <String>[
          'a',
        ], reason: 'новой FSRS-записи нет');
        expect(h.practice.cardIds, <String>['a']);
        expect(h.practice.modes, <String>[
          reviewModePractice,
        ], reason: 'Retry — тренировочная запись');
      });

      test('${mode.name}: новая карточка — Retry без FSRS', () async {
        final _Harness h = harness(<Card>[card('a')], mode: mode);
        await answerWrong(h.controller);
        expect(h.scheduler.reviewCalls, 1);

        h.controller.repeatMistakes();
        expect(h.controller.state.current!.writesFsrs, isFalse);
        await answerWrong(h.controller);

        expect(h.scheduler.reviewCalls, 1);
        expect(h.reviews.cardIds, <String>['a']);
        expect(h.practice.cardIds, <String>['a']);
        expect(h.practice.modes, <String>[reviewModePractice]);
      });
    }

    test('несколько ошибок: массовый Retry не повторяет FSRS', () async {
      final _Harness h = harness(<Card>[
        dueCard('a'),
        dueCard('b'),
        dueCard('c'),
      ]);
      await answerWrong(h.controller);
      await answerWrong(h.controller);
      await answerWrong(h.controller);
      expect(h.scheduler.reviewCalls, 3);

      h.controller.repeatMistakes();
      expect(
        h.controller.state.items.map((StudySessionItem item) => item.card.id),
        <String>['a', 'b', 'c'],
      );
      await answerCorrect(h.controller);
      await answerWrong(h.controller);
      await answerCorrect(h.controller);

      expect(h.scheduler.reviewCalls, 3);
      expect(h.reviews.cardIds, <String>['a', 'b', 'c']);
      expect(h.practice.cardIds, <String>['a', 'b', 'c']);
      expect(h.practice.modes, <String>[
        reviewModePractice,
        reviewModePractice,
        reviewModePractice,
      ]);
    });

    test('повторная ошибка внутри Retry: Scheduler не вызывается', () async {
      final _Harness h = harness(<Card>[dueCard('a')]);
      await answerWrong(h.controller);
      h.controller.repeatMistakes();
      await answerWrong(h.controller);

      expect(h.controller.wrongCards.map((Card c) => c.id), <String>['a']);
      expect(h.scheduler.reviewCalls, 1);
      expect(h.reviews.cardIds, <String>['a']);
      expect(h.practice.cardIds, <String>['a']);
    });

    test('правильный ответ внутри Retry: Scheduler не вызывается', () async {
      final _Harness h = harness(<Card>[dueCard('a')]);
      await answerWrong(h.controller);
      h.controller.repeatMistakes();
      await answerCorrect(h.controller);

      expect(h.scheduler.reviewCalls, 1);
      expect(h.practice.ratings, <Rating>[Rating.good]);
      expect(h.controller.state.correctCount, 1);
      expect(h.controller.state.accuracy, 100);
    });

    test(
      'Retry после устаревшего снимка Card не запускает Scheduler',
      () async {
        final _Harness h = harness(<Card>[dueCard('a')]);
        await answerWrong(h.controller);
        expect(h.scheduler.reviewCalls, 1);

        h.controller.repeatMistakes();
        final StudySessionItem item = h.controller.state.current!;
        expect(
          item.scheduling.due.isBefore(now),
          isTrue,
          reason: 'снимок ошибки — с due до первоначальной оценки',
        );
        await answerCorrect(h.controller);

        expect(h.scheduler.reviewCalls, 1);
        expect(h.reviews.cardIds, <String>['a']);
        expect(h.practice.cardIds, <String>['a']);
      },
    );

    test('повторная инициализация Retry не включает FSRS', () async {
      final _Harness h = harness(<Card>[dueCard('a'), dueCard('b')]);
      await answerWrong(h.controller);
      await answerWrong(h.controller);
      h.controller.repeatMistakes();
      expect(
        h.controller.state.items.every(
          (StudySessionItem item) => !item.writesFsrs,
        ),
        isTrue,
      );
      await answerWrong(h.controller);
      await answerWrong(h.controller);

      // Второй Retry (повтор уже повторённых ошибок) тоже без FSRS.
      h.controller.repeatMistakes();
      expect(h.controller.state.total, 2);
      expect(
        h.controller.state.items.every(
          (StudySessionItem item) => !item.writesFsrs,
        ),
        isTrue,
      );
      await answerCorrect(h.controller);
      await answerCorrect(h.controller);

      expect(h.scheduler.reviewCalls, 2);
      expect(h.reviews.cardIds, <String>['a', 'b']);
      expect(h.practice.cardIds, hasLength(4));
      expect(
        h.practice.modes.every((String mode) => mode == reviewModePractice),
        isTrue,
      );
    });

    test('повторная попытка не меняет снимок FSRS-полей', () async {
      final _Harness h = harness(<Card>[dueCard('a')]);
      final StudySessionItem before = h.controller.state.current!;
      final SchedulingCard original = before.scheduling;
      await answerWrong(h.controller);

      h.controller.repeatMistakes();
      final StudySessionItem retry = h.controller.state.current!;
      expect(retry.scheduling.state, original.state);
      expect(retry.scheduling.due, original.due);
      expect(retry.scheduling.stability, original.stability);
      expect(retry.scheduling.difficulty, original.difficulty);
      expect(retry.scheduling.step, original.step);
      expect(retry.scheduling.lastReview, original.lastReview);

      await answerCorrect(h.controller);
      expect(h.scheduler.reviewCalls, 1);
      final StudySessionItem after = h.controller.state.items.single;
      expect(after.scheduling.due, original.due);
      expect(after.scheduling.state, original.state);
    });
  });

  group('SM-004: Undo и список ошибок', () {
    test('неверный ответ добавляет карточку в ошибки, Undo убирает', () async {
      final _Harness h = harness(<Card>[dueCard('a')]);
      await answerWrong(h.controller);

      expect(h.controller.wrongCards.map((Card c) => c.id), <String>['a']);
      expect(h.controller.state.wrongCount, 1);

      expect(await h.controller.undo(), isTrue);
      expect(h.controller.wrongCards, isEmpty);
      expect(h.controller.state.wrongCount, 0);
      expect(h.controller.state.correctCount, 0);
      expect(h.controller.state.index, 0);
      expect(h.reviews.undone, hasLength(1));
    });

    test(
      'верный ответ не добавляет ошибку, Undo восстанавливает итог',
      () async {
        final _Harness h = harness(<Card>[dueCard('a')]);
        await answerCorrect(h.controller);
        expect(h.controller.wrongCards, isEmpty);
        expect(h.controller.state.correctCount, 1);
        expect(h.controller.state.accuracy, 100);

        expect(await h.controller.undo(), isTrue);
        expect(h.controller.state.correctCount, 0);
        expect(h.controller.state.accuracy, 0);
        expect(h.controller.wrongCards, isEmpty);
        expect(h.controller.state.index, 0);
      },
    );

    test('последовательный Undo двух карточек — обратный порядок', () async {
      final _Harness h = harness(<Card>[dueCard('a'), dueCard('b')]);
      await answerCorrect(h.controller);
      await answerWrong(h.controller);
      expect(h.controller.state.isCompleted, isTrue);

      expect(await h.controller.undo(), isTrue);
      expect(h.controller.state.index, 1);
      expect(h.controller.state.current!.card.id, 'b');
      expect(h.controller.state.correctCount, 1);
      expect(h.controller.state.wrongCount, 0);

      expect(await h.controller.undo(), isTrue);
      expect(h.controller.state.index, 0);
      expect(h.controller.state.current!.card.id, 'a');
      expect(h.controller.state.correctCount, 0);
      expect(h.reviews.undone, hasLength(2));
    });

    test('повтор ошибки не создаёт дубль в списке ошибок', () async {
      final _Harness h = harness(<Card>[dueCard('a')]);
      await answerWrong(h.controller);
      h.controller.repeatMistakes();
      await answerWrong(h.controller);

      expect(h.controller.wrongCards, hasLength(1));
      expect(h.controller.wrongCards.single.id, 'a');
      expect(h.controller.initialResult.wrongCards, hasLength(1));
      expect(h.controller.state.wrongCount, 1);
    });

    test('Undo ошибочной FSRS-записи возвращает токен и ошибку', () async {
      final _Harness h = harness(<Card>[dueCard('a')]);
      await answerWrong(h.controller);
      expect(h.reviews.undone, isEmpty);

      expect(await h.controller.undo(), isTrue);
      expect(h.reviews.undone.single.logId, 'log-1');
      expect(h.practice.undoneLogIds, isEmpty);
      expect(h.controller.wrongCards, isEmpty);
    });

    test('Undo Retry удаляет тренировочную запись, а не FSRS', () async {
      final _Harness h = harness(<Card>[dueCard('a')]);
      await answerWrong(h.controller);
      h.controller.repeatMistakes();
      await answerWrong(h.controller);
      expect(h.practice.cardIds, <String>['a']);
      expect(h.reviews.undone, isEmpty);

      expect(await h.controller.undo(), isTrue);
      expect(h.practice.undoneLogIds, <String>['practice-log-1']);
      expect(h.practice.undoModes, <String>[reviewModePractice]);
      expect(h.reviews.undone, isEmpty, reason: 'FSRS-запись initial цела');
      expect(h.controller.phase, StudySessionPhase.retry);
      expect(h.controller.state.index, 0);
      expect(h.controller.state.current!.card.id, 'a');
      expect(h.controller.state.wrongCount, 0);
      expect(h.controller.initialResult.wrongCount, 1);
      expect(h.scheduler.reviewCalls, 1);
    });

    test('ошибка practice-undo не оставляет частичное состояние', () async {
      final _Harness h = harness(<Card>[futureCard('a')]);
      await answerCorrect(h.controller);
      h.practice.undoError = StateError('БД недоступна');

      await expectLater(h.controller.undo(), throwsStateError);
      expect(h.controller.state.index, 1);
      expect(h.controller.state.correctCount, 1);
      expect(h.controller.state.undoCount, 1);
      expect(h.controller.state.busy, isFalse);
      expect(h.controller.wrongCards, isEmpty);
    });

    test('ошибка FSRS-undo не оставляет частичное состояние', () async {
      final _Harness h = harness(<Card>[dueCard('a')]);
      await answerWrong(h.controller);
      h.reviews.undoError = StateError('БД недоступна');

      await expectLater(h.controller.undo(), throwsStateError);
      expect(h.controller.state.index, 1);
      expect(h.controller.state.wrongCount, 1);
      expect(h.controller.state.undoCount, 1);
      expect(h.controller.wrongCards.map((Card c) => c.id), <String>['a']);
      expect(h.controller.state.busy, isFalse);
    });
  });

  group('SM-005: первоначальный результат не теряется', () {
    test('результат initial сохраняется после repeatMistakes', () async {
      final _Harness h = harness(<Card>[card('a'), card('b'), card('c')]);
      await answerCorrect(h.controller);
      await answerWrong(h.controller);
      await answerWrong(h.controller);
      final StudySessionResult initial = h.controller.initialResult;
      expect(initial.phase, StudySessionPhase.initial);
      expect(initial.answeredCount, 3);
      expect(initial.correctCount, 1);
      expect(initial.wrongCount, 2);
      expect(initial.accuracy, 33);
      expect(initial.isCompleted, isTrue);

      h.controller.repeatMistakes();
      expect(h.controller.phase, StudySessionPhase.retry);
      expect(h.controller.initialResult.correctCount, 1);
      expect(h.controller.initialResult.wrongCount, 2);
      expect(h.controller.initialResult.accuracy, 33);
      expect(
        h.controller.initialResult.wrongCards.map((Card c) => c.id),
        <String>['b', 'c'],
      );
      expect(
        h.controller.state.correctCount,
        0,
        reason: 'активный Retry считается заново',
      );
      expect(
        h.controller.state.total,
        2,
        reason: 'в Retry только ошибочные карточки',
      );
    });

    test('успешный Retry не меняет первоначальную точность', () async {
      final _Harness h = harness(<Card>[card('a'), card('b'), card('c')]);
      await answerCorrect(h.controller);
      await answerWrong(h.controller);
      await answerWrong(h.controller);
      h.controller.repeatMistakes();
      await answerCorrect(h.controller);
      await answerCorrect(h.controller);

      expect(h.controller.initialResult.accuracy, 33);
      expect(h.controller.initialResult.correctCount, 1);
      expect(h.controller.initialResult.wrongCount, 2);
      final StudySessionResult retry = h.controller.retryResult!;
      expect(retry.phase, StudySessionPhase.retry);
      expect(retry.answeredCount, 2);
      expect(retry.correctCount, 2);
      expect(retry.accuracy, 100);
      expect(h.controller.state.accuracy, 100);
    });

    test('неуспешный Retry не меняет первоначальную точность', () async {
      final _Harness h = harness(<Card>[card('a'), card('b')]);
      await answerCorrect(h.controller);
      await answerWrong(h.controller);
      h.controller.repeatMistakes();
      await answerWrong(h.controller);

      expect(h.controller.initialResult.accuracy, 50);
      expect(h.controller.initialResult.wrongCount, 1);
      final StudySessionResult retry = h.controller.retryResult!;
      expect(retry.accuracy, 0);
      expect(retry.wrongCount, 1);
      expect(retry.wrongCards.map((Card c) => c.id), <String>['b']);
    });

    test('результаты Retry считаются отдельно от initial', () async {
      final _Harness h = harness(<Card>[card('a'), card('b'), card('c')]);
      await answerCorrect(h.controller);
      await answerWrong(h.controller);
      await answerWrong(h.controller);
      h.controller.repeatMistakes();
      await answerCorrect(h.controller);

      final StudySessionResult initial = h.controller.initialResult;
      final StudySessionResult retry = h.controller.retryResult!;
      expect(initial.total, 3);
      expect(initial.answeredCount, 3);
      expect(retry.total, 2);
      expect(retry.answeredCount, 1);
      expect(h.controller.state.total, 2);
      expect(
        h.controller.state.answeredCount,
        1,
        reason: 'счётчик активного прохода не суммируется с initial',
      );
    });

    test('Undo Retry не изменяет исходные outcomes', () async {
      final _Harness h = harness(<Card>[card('a'), card('b')]);
      await answerCorrect(h.controller);
      await answerWrong(h.controller);
      h.controller.repeatMistakes();
      await answerCorrect(h.controller);
      expect(h.controller.retryResult!.correctCount, 1);

      expect(await h.controller.undo(), isTrue);
      expect(h.controller.initialResult.answeredCount, 2);
      expect(h.controller.initialResult.correctCount, 1);
      expect(h.controller.initialResult.wrongCount, 1);
      expect(h.controller.initialResult.accuracy, 50);
      expect(h.controller.retryResult!.answeredCount, 0);
      expect(h.controller.retryResult!.correctCount, 0);
    });

    test(
      'Undo initial после Retry пересчитывает initial и возвращает фазу',
      () async {
        final _Harness h = harness(<Card>[card('a'), card('b')]);
        await answerCorrect(h.controller);
        await answerWrong(h.controller);
        expect(h.controller.initialResult.accuracy, 50);

        h.controller.repeatMistakes();
        await answerCorrect(h.controller);
        expect(h.controller.retryResult!.accuracy, 100);

        // 1) отменяем попытку Retry, остаёмся в Retry.
        expect(await h.controller.undo(), isTrue);
        expect(h.controller.phase, StudySessionPhase.retry);
        expect(h.controller.retryResult!.answeredCount, 0);
        expect(h.practice.undoneLogIds, hasLength(1));

        // 2) следующая отмена возвращает в initial и снимает неверный ответ.
        expect(await h.controller.undo(), isTrue);
        expect(h.controller.phase, StudySessionPhase.initial);
        expect(h.controller.retryResult, isNull);
        expect(h.controller.state.index, 1);
        expect(h.controller.state.current!.card.id, 'b');
        expect(h.controller.initialResult.answeredCount, 1);
        expect(h.controller.initialResult.correctCount, 1);
        expect(h.controller.initialResult.wrongCount, 0);
        expect(h.controller.initialResult.accuracy, 100);
        expect(h.reviews.undone, hasLength(1));
      },
    );

    test('список ошибок соответствует первоначальным ответам', () async {
      final _Harness h = harness(<Card>[card('a'), card('b'), card('c')]);
      await answerCorrect(h.controller);
      await answerWrong(h.controller);
      await answerWrong(h.controller);

      expect(
        h.controller.initialResult.wrongCards.map((Card c) => c.id),
        <String>['b', 'c'],
      );
      expect(h.controller.wrongCards.map((Card c) => c.id), <String>['b', 'c']);

      h.controller.repeatMistakes();
      expect(
        h.controller.initialResult.wrongCards.map((Card c) => c.id),
        <String>['b', 'c'],
      );
      expect(
        h.controller.state.items.map((StudySessionItem item) => item.card.id),
        <String>['b', 'c'],
        reason: 'в Retry очередь те же ошибки',
      );
    });

    test('Retry не очищает Undo-историю первоначального прохода', () async {
      final _Harness h = harness(<Card>[card('a'), card('b'), card('c')]);
      await answerCorrect(h.controller);
      await answerWrong(h.controller);
      await answerCorrect(h.controller);
      expect(h.controller.state.undoCount, 3);

      h.controller.repeatMistakes();
      expect(
        h.controller.state.undoCount,
        3,
        reason: 'переход в Retry не сбрасывает стек',
      );

      expect(await h.controller.undo(), isTrue);
      expect(h.controller.phase, StudySessionPhase.initial);
      expect(h.controller.state.index, 2);
      expect(h.controller.initialResult.answeredCount, 2);
      expect(h.reviews.undone, hasLength(1));
    });

    test(
      'повторная инициализация Retry не дублирует и не теряет результаты',
      () async {
        final _Harness h = harness(<Card>[card('a')]);
        await answerWrong(h.controller);
        expect(h.controller.initialResult.answeredCount, 1);

        h.controller.repeatMistakes();
        expect(h.controller.retryResult!.total, 1);
        // Повторный вызов до завершения Retry — no-op.
        h.controller.repeatMistakes();
        expect(h.controller.retryResult!.total, 1);
        expect(h.controller.initialResult.answeredCount, 1);

        await answerWrong(h.controller);
        h.controller.repeatMistakes();
        expect(h.controller.retryResult!.total, 1);
        expect(h.controller.state.index, 0);
        expect(h.controller.initialResult.answeredCount, 1);
        expect(h.controller.initialResult.wrongCount, 1);

        await answerCorrect(h.controller);
        expect(h.controller.retryResult!.correctCount, 1);
        expect(h.controller.initialResult.correctCount, 0);
        expect(h.scheduler.reviewCalls, 1);
        expect(h.practice.cardIds, <String>['a', 'a']);
      },
    );

    test('попытка Retry не считается вопросом первоначального теста', () async {
      final _Harness h = harness(<Card>[dueCard('a')]);
      await answerWrong(h.controller);
      expect(h.controller.initialResult.total, 1);
      expect(h.controller.initialResult.accuracy, 0);

      h.controller.repeatMistakes();
      await answerCorrect(h.controller);

      expect(h.controller.initialResult.total, 1);
      expect(h.controller.initialResult.answeredCount, 1);
      expect(h.controller.initialResult.accuracy, 0);
      expect(h.controller.state.total, 1);
      expect(h.controller.state.answeredCount, 1);
      expect(h.controller.state.accuracy, 100);
    });
  });
}

/// Все зависимости одного прогона контроллера.
class _Harness {
  _Harness(this.controller, this.scheduler, this.reviews, this.practice);

  final StudySessionController controller;
  final CountingScheduler scheduler;
  final FakeReviewRepository reviews;
  final FakePracticeRepository practice;
}
