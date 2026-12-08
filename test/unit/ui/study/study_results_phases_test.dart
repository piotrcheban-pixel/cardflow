// RM-05 (F-03): раздельные результаты фаз Study и фаза цели Undo.
//
// Контракт, который фиксирует этот файл:
// - `initialResult` — итог основного прохода; Retry его не меняет;
// - `retryPhaseResult` — совокупный итог всех раундов повторения (`null`, если
//   повторения не было); результаты одного раунда не теряются при следующем;
// - `study.state.undoPhase` — фаза записи, которую отменит следующий Undo
//   (`null`, когда история пуста). Это типизированная информация о целевой
//   записи, а не вывод из позиции UI.
//
// До реализации эти проверки падают assertion-level: `undoPhase` всегда `null`,
// а `retryPhaseResult` отдаёт только активный раунд повтора.
library;

import 'package:flutter_test/flutter_test.dart';

import 'package:tezo/domain/cards/card.dart';
import 'package:tezo/domain/scheduling/rating.dart';
import 'package:tezo/domain/study/study_mode.dart';
import 'package:tezo/ui/study/study_session_controller.dart';

import '../../../helpers/decks_fakes.dart';
import '../../../helpers/review_fakes.dart';

void main() {
  final DateTime now = DateTime.utc(2026, 12, 6, 12);

  Card card(String id) {
    return makeCard(
      id: id,
      deckId: 'deck-1',
      front: 'Вопрос $id?',
      back: 'Ответ $id',
      state: CardState.newCard,
      createdAt: DateTime.utc(2026, 11, 1),
      updatedAt: DateTime.utc(2026, 11, 1),
    );
  }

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

  Future<void> right(StudySessionController controller) =>
      controller.answer(rating: Rating.good, wasCorrect: true);

  Future<void> wrong(StudySessionController controller) =>
      controller.answer(rating: Rating.again, wasCorrect: false);

  group('RM-05: результаты фаз раздельны', () {
    test(
      'повторения не было: retryPhaseResult == null, initial заполнен',
      () async {
        final _Harness h = harness(<Card>[card('a'), card('b')]);
        await right(h.controller);
        await wrong(h.controller);

        expect(h.controller.phase, StudySessionPhase.initial);
        expect(h.controller.initialResult.answeredCount, 2);
        expect(h.controller.initialResult.correctCount, 1);
        expect(h.controller.initialResult.wrongCount, 1);
        expect(h.controller.initialResult.accuracy, 50);
        expect(
          h.controller.retryPhaseResult,
          isNull,
          reason: 'повторения не было — второй фазы нет',
        );
      },
    );

    test('один раунд повтора: итог повтора совпадает с раундом', () async {
      final _Harness h = harness(<Card>[card('a'), card('b')]);
      await right(h.controller);
      await wrong(h.controller);
      h.controller.repeatMistakes();
      await right(h.controller);

      final StudySessionResult retry = h.controller.retryPhaseResult!;
      expect(retry.phase, StudySessionPhase.retry);
      expect(retry.total, 1);
      expect(retry.answeredCount, 1);
      expect(retry.correctCount, 1);
      expect(retry.accuracy, 100);
      expect(h.controller.initialResult.accuracy, 50);
    });

    test('два раунда повтора накапливаются, initial не меняется', () async {
      final _Harness h = harness(<Card>[card('a'), card('b'), card('c')]);
      await right(h.controller);
      await wrong(h.controller);
      await wrong(h.controller);
      expect(h.controller.initialResult.accuracy, 33);
      expect(h.controller.initialResult.wrongCount, 2);

      h.controller.repeatMistakes();
      await wrong(h.controller);
      await right(h.controller);
      expect(h.controller.retryResult!.accuracy, 50);

      h.controller.repeatMistakes();
      await right(h.controller);

      final StudySessionResult retry = h.controller.retryPhaseResult!;
      expect(
        retry.total,
        3,
        reason: '2 карточки первого повтора + 1 карточка второго',
      );
      expect(retry.answeredCount, 3);
      expect(retry.correctCount, 2);
      expect(retry.wrongCount, 1);
      expect(retry.accuracy, 67);
      expect(
        h.controller.initialResult.total,
        3,
        reason: 'повтор не добавляет вопросы в основной проход',
      );
      expect(h.controller.initialResult.correctCount, 1);
      expect(h.controller.initialResult.answeredCount, 3);
      expect(h.controller.initialResult.accuracy, 33);
      expect(
        h.controller.retryResult!.total,
        1,
        reason: 'активный раунд не суммируется с предыдущим',
      );
    });

    test(
      'частичный повтор: total — план, answered — фактические ответы',
      () async {
        final _Harness h = harness(<Card>[card('a'), card('b'), card('c')]);
        await wrong(h.controller);
        await wrong(h.controller);
        await right(h.controller);

        h.controller.repeatMistakes();
        await wrong(h.controller);
        await right(h.controller);
        h.controller.repeatMistakes();

        final StudySessionResult retry = h.controller.retryPhaseResult!;
        expect(retry.total, 3, reason: 'две карточки первого + одна второго');
        expect(retry.answeredCount, 2, reason: 'второй повтор ещё не отвечен');
        expect(retry.correctCount, 1);
        expect(retry.isCompleted, isFalse);
        expect(h.controller.initialResult.accuracy, 33);
      },
    );

    test(
      'Undo повтора пересчитывает повторение и не трогает initial',
      () async {
        final _Harness h = harness(<Card>[card('a'), card('b')]);
        await wrong(h.controller);
        await right(h.controller);
        h.controller.repeatMistakes();
        await right(h.controller);
        expect(h.controller.retryPhaseResult!.answeredCount, 1);
        expect(h.controller.retryPhaseResult!.correctCount, 1);

        expect(await h.controller.undo(), isTrue);

        expect(h.controller.initialResult.answeredCount, 2);
        expect(h.controller.initialResult.accuracy, 50);
        expect(h.controller.retryPhaseResult!.answeredCount, 0);
        expect(h.controller.retryPhaseResult!.correctCount, 0);
        expect(h.controller.phase, StudySessionPhase.retry);
        expect(h.practice.undoneLogIds, hasLength(1));
        expect(h.reviews.undone, isEmpty);
      },
    );

    test('Undo основного прохода пересчитывает initial', () async {
      final _Harness h = harness(<Card>[card('a'), card('b')]);
      await wrong(h.controller);
      await right(h.controller);
      expect(h.controller.initialResult.accuracy, 50);

      expect(await h.controller.undo(), isTrue);

      expect(h.controller.initialResult.answeredCount, 1);
      expect(h.controller.initialResult.correctCount, 0);
      expect(h.controller.initialResult.wrongCount, 1);
      expect(h.controller.initialResult.accuracy, 0);
      expect(h.reviews.undone, hasLength(1));
    });

    test(
      'кросс-фазовый Undo из пустого повтора убирает раунд повтора',
      () async {
        final _Harness h = harness(<Card>[card('a')]);
        await wrong(h.controller);
        h.controller.repeatMistakes();
        expect(h.controller.phase, StudySessionPhase.retry);
        expect(h.controller.retryPhaseResult, isNotNull);

        expect(await h.controller.undo(), isTrue);

        expect(h.controller.phase, StudySessionPhase.initial);
        expect(h.controller.retryPhaseResult, isNull);
        expect(h.controller.initialResult.answeredCount, 0);
        expect(h.reviews.undone, hasLength(1));
        expect(h.practice.undoneLogIds, isEmpty);
      },
    );

    test(
      'повторное чтение итогов не меняет ни статистику, ни историю',
      () async {
        final _Harness h = harness(<Card>[card('a'), card('b')]);
        await wrong(h.controller);
        await right(h.controller);
        h.controller.repeatMistakes();
        await right(h.controller);
        final int reviewWrites = h.reviews.cardIds.length;
        final int practiceWrites = h.practice.cardIds.length;

        final StudySessionResult firstInitial = h.controller.initialResult;
        final StudySessionResult firstRetry = h.controller.retryPhaseResult!;
        for (var index = 0; index < 5; index++) {
          expect(h.controller.initialResult.accuracy, firstInitial.accuracy);
          expect(h.controller.retryPhaseResult!.accuracy, firstRetry.accuracy);
          expect(h.controller.state.undoCount, 3);
        }
        expect(h.reviews.cardIds, hasLength(reviewWrites));
        expect(h.practice.cardIds, hasLength(practiceWrites));
        expect(h.controller.retryPhaseResult!.answeredCount, 1);
      },
    );
  });

  group('RM-05: фаза цели Undo', () {
    test('до ответов истории нет — undoPhase == null', () {
      final _Harness h = harness(<Card>[card('a')]);
      expect(h.controller.state.undoPhase, isNull);
      expect(h.controller.state.undoCount, 0);
    });

    test('после ответа основного прохода цель — initial', () async {
      final _Harness h = harness(<Card>[card('a'), card('b')]);
      await right(h.controller);
      expect(h.controller.state.undoPhase, StudySessionPhase.initial);
      await wrong(h.controller);
      expect(h.controller.state.undoPhase, StudySessionPhase.initial);
    });

    test('в пустом повторе цель всё ещё initial', () async {
      final _Harness h = harness(<Card>[card('a')]);
      await wrong(h.controller);
      h.controller.repeatMistakes();
      expect(h.controller.phase, StudySessionPhase.retry);
      expect(h.controller.state.undoCount, 1);
      expect(
        h.controller.state.undoPhase,
        StudySessionPhase.initial,
        reason: 'стек повтора пуст: следующая отмена — ответ основного прохода',
      );
    });

    test('после ответа повтора цель — retry', () async {
      final _Harness h = harness(<Card>[card('a')]);
      await wrong(h.controller);
      h.controller.repeatMistakes();
      await right(h.controller);
      expect(h.controller.state.undoPhase, StudySessionPhase.retry);
    });

    test('после отмены ответа повтора цель снова initial', () async {
      final _Harness h = harness(<Card>[card('a')]);
      await wrong(h.controller);
      h.controller.repeatMistakes();
      await right(h.controller);
      expect(h.controller.state.undoPhase, StudySessionPhase.retry);

      expect(await h.controller.undo(), isTrue);

      expect(h.controller.phase, StudySessionPhase.retry);
      expect(h.controller.state.undoPhase, StudySessionPhase.initial);
    });

    test('после отмены последнего ответа истории нет — null', () async {
      final _Harness h = harness(<Card>[card('a')]);
      await wrong(h.controller);
      expect(h.controller.state.undoPhase, StudySessionPhase.initial);

      expect(await h.controller.undo(), isTrue);

      expect(h.controller.state.undoCount, 0);
      expect(h.controller.state.undoPhase, isNull);
    });

    test('LIFO через границы фаз не меняет порядок записей', () async {
      final _Harness h = harness(<Card>[card('a'), card('b')]);
      await wrong(h.controller);
      await right(h.controller);
      h.controller.repeatMistakes();
      await right(h.controller);
      expect(h.controller.state.undoPhase, StudySessionPhase.retry);

      // 1) отменяется ответ повтора.
      expect(await h.controller.undo(), isTrue);
      expect(h.practice.undoneLogIds, hasLength(1));
      expect(h.reviews.undone, isEmpty);
      expect(h.controller.phase, StudySessionPhase.retry);
      expect(h.controller.state.undoPhase, StudySessionPhase.initial);

      // 2) отменяется последний ответ основного прохода — карточка «b».
      expect(await h.controller.undo(), isTrue);
      expect(h.reviews.undone, hasLength(1));
      expect(h.controller.phase, StudySessionPhase.initial);
      expect(h.controller.state.index, 1);
      expect(h.controller.state.current!.card.id, 'b');
      expect(h.controller.state.undoPhase, StudySessionPhase.initial);

      // 3) отменяется первый ответ основного прохода — карточка «a».
      expect(await h.controller.undo(), isTrue);
      expect(h.reviews.undone, hasLength(2));
      expect(h.controller.state.index, 0);
      expect(h.controller.state.current!.card.id, 'a');
      expect(h.controller.state.undoPhase, isNull);
      expect(await h.controller.undo(), isFalse);
    });

    test('двойное нажатие Undo не отменяет две записи', () async {
      final _Harness h = harness(<Card>[card('a'), card('b')]);
      await right(h.controller);
      await wrong(h.controller);
      expect(h.controller.state.undoCount, 2);

      final List<bool> results = await Future.wait(<Future<bool>>[
        h.controller.undo(),
        h.controller.undo(),
      ]);

      expect(
        results.where((bool undone) => undone),
        hasLength(1),
        reason: 'второй вызов пришёл во время записи и должен быть отклонён',
      );
      expect(h.controller.state.undoCount, 1);
      expect(h.controller.state.answeredCount, 1);
      expect(h.reviews.undone, hasLength(1));
      expect(h.controller.state.undoPhase, StudySessionPhase.initial);
    });

    test('ошибка БД не меняет фазу цели и историю', () async {
      final _Harness h = harness(<Card>[card('a')]);
      await wrong(h.controller);
      h.reviews.undoError = StateError('БД недоступна');

      await expectLater(h.controller.undo(), throwsStateError);

      expect(h.controller.state.undoCount, 1);
      expect(h.controller.state.undoPhase, StudySessionPhase.initial);
      expect(h.controller.state.busy, isFalse);
      expect(h.controller.initialResult.answeredCount, 1);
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
