import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';

import 'package:tezo/domain/cards/card.dart';
import 'package:tezo/domain/scheduling/scheduler.dart';
import 'package:tezo/ui/review/review_session_engine.dart';

import '../../helpers/decks_fakes.dart';
import '../../helpers/review_fakes.dart';

/// RED-фаза SM-007: динамическая очередь Learning/Relearning классической
/// сессии. Источник решения — фактическое состояние, которое вернул Scheduler
/// (`outcome.card.state`), а не название нажатой кнопки.
void main() {
  final DateTime start = DateTime.utc(2026, 12, 6, 12);

  late DateTime clockNow;
  late FakeReviewRepository repository;
  late _RecordingScheduler scheduler;

  DateTime now() => clockNow;
  void advance(Duration duration) => clockNow = clockNow.add(duration);

  setUp(() {
    clockNow = start;
    repository = FakeReviewRepository();
    scheduler = _RecordingScheduler();
  });

  Card newCard(String id, {int createdAtOffset = 0}) => makeCard(
    id: id,
    deckId: 'deck-1',
    front: 'Вопрос $id',
    back: 'Ответ $id',
    createdAt: start.add(Duration(seconds: createdAtOffset)),
  );

  /// Карточка с согласованными `state`/`due`/`fsrs_json`.
  Card scheduledCard(
    String id, {
    required CardState state,
    required DateTime due,
    int? step,
    double stability = 10,
    double difficulty = 5,
  }) {
    final SchedulingCard snapshot = SchedulingCard(
      cardId: id,
      state: state,
      step: step,
      stability: stability,
      difficulty: difficulty,
      due: due.toUtc(),
      lastReview: due.toUtc().subtract(const Duration(days: 1)),
    );
    return makeCard(
      id: id,
      deckId: 'deck-1',
      front: 'Вопрос $id',
      back: 'Ответ $id',
      state: state,
      due: due,
      fsrsJson: jsonEncode(snapshot.toJson()),
    );
  }

  ReviewSessionEngine startEngine(List<Card> cards, {bool prebuilt = false}) {
    repository.previousCard = cards.isEmpty ? null : cards.first;
    final ReviewSessionEngine engine = ReviewSessionEngine(
      cards: cards,
      scheduler: scheduler,
      reviewRepository: repository,
      clock: now,
      prebuilt: prebuilt,
    )..start();
    addTearDown(engine.dispose);
    return engine;
  }

  List<String> pendingIds(ReviewSessionEngine engine) => engine.state.repeats
      .map((ReviewSessionItem item) => item.card.id)
      .toList(growable: false);

  group('необходимость повтора определяется результатом Scheduler', () {
    test('new + Again оставляет Learning — карточка ждёт повтора', () async {
      final engine = startEngine(<Card>[newCard('a')]);

      engine.reveal();
      expect(await engine.rate(Rating.again), isTrue);

      final SchedulingCard outcome = repository.outcomes.single;
      expect(outcome.state, CardState.learning);
      final ReviewSessionState state = engine.state;
      expect(state.phase, ReviewSessionPhase.waiting);
      expect(state.pendingRepeatCount, 1);
      expect(pendingIds(engine), <String>['a']);
      expect(state.current, isNull);
      expect(state.nextDueAt, outcome.due);
      expect(state.untilNextDue, const Duration(minutes: 1));
    });

    test('new + Easy переводит в Review — повтора нет', () async {
      final engine = startEngine(<Card>[newCard('a')]);

      engine.reveal();
      await engine.rate(Rating.easy);

      expect(repository.outcomes.single.state, CardState.review);
      expect(engine.state.phase, ReviewSessionPhase.completed);
      expect(engine.state.pendingRepeatCount, 0);
      expect(engine.state.current, isNull);
    });

    test('new + Good оставляет Learning на шаге 1 — повтор ждёт', () async {
      final engine = startEngine(<Card>[newCard('a')]);

      engine.reveal();
      await engine.rate(Rating.good);

      expect(repository.outcomes.single.state, CardState.learning);
      expect(repository.outcomes.single.step, 1);
      expect(engine.state.phase, ReviewSessionPhase.waiting);
      expect(engine.state.pendingRepeatCount, 1);
      expect(engine.state.untilNextDue, const Duration(minutes: 10));
    });

    test('due review + Again переводит в Relearning — повтор ждёт', () async {
      final engine = startEngine(<Card>[
        scheduledCard(
          'r',
          state: CardState.review,
          due: start.subtract(const Duration(hours: 1)),
        ),
      ]);

      engine.reveal();
      await engine.rate(Rating.again);

      expect(repository.outcomes.single.state, CardState.relearning);
      expect(engine.state.phase, ReviewSessionPhase.waiting);
      expect(engine.state.pendingRepeatCount, 1);
      expect(engine.state.untilNextDue, const Duration(minutes: 10));
    });

    test(
      'due review + Hard остаётся Review — карточка не возвращается',
      () async {
        final engine = startEngine(<Card>[
          scheduledCard(
            'r',
            state: CardState.review,
            due: start.subtract(const Duration(hours: 1)),
          ),
        ]);

        engine.reveal();
        await engine.rate(Rating.hard);

        expect(repository.outcomes.single.state, CardState.review);
        expect(engine.state.phase, ReviewSessionPhase.completed);
        expect(engine.state.pendingRepeatCount, 0);
      },
    );

    test('Learning + Good переводит в Review — элемент удаляется', () async {
      final engine = startEngine(<Card>[
        scheduledCard('l', state: CardState.learning, due: start, step: 1),
      ]);

      engine.reveal();
      await engine.rate(Rating.good);

      expect(repository.outcomes.single.state, CardState.review);
      expect(engine.state.phase, ReviewSessionPhase.completed);
      expect(engine.state.pendingRepeatCount, 0);
      expect(engine.state.repeatSteps, 0);
    });

    test('Hard в Learning возвращает карточку', () async {
      final engine = startEngine(<Card>[newCard('a')]);

      engine.reveal();
      await engine.rate(Rating.hard);

      expect(repository.outcomes.single.state, CardState.learning);
      expect(engine.state.phase, ReviewSessionPhase.waiting);
      expect(engine.state.pendingRepeatCount, 1);
    });

    test(
      'одна и та же кнопка даёт разный результат для разных карточек',
      () async {
        // План конструктора сохраняет порядок: сначала новая карточка.
        final engine = startEngine(<Card>[
          newCard('fresh'),
          scheduledCard(
            'mature',
            state: CardState.review,
            due: start.subtract(const Duration(hours: 1)),
          ),
        ], prebuilt: true);

        engine.reveal();
        await engine.rate(Rating.hard);
        expect(repository.outcomes.last.state, CardState.learning);
        expect(engine.state.current!.card.id, 'mature');

        engine.reveal();
        await engine.rate(Rating.hard);
        expect(repository.outcomes.last.state, CardState.review);
        expect(engine.state.phase, ReviewSessionPhase.waiting);
        expect(pendingIds(engine), <String>['fresh']);
      },
    );
  });

  group('основной проход имеет приоритет', () {
    test('доступный повтор не прерывает основной проход', () async {
      final engine = startEngine(<Card>[
        newCard('a'),
        newCard('b', createdAtOffset: 1),
      ]);

      engine.reveal();
      await engine.rate(Rating.again); // a: Learning, due через 1 мин
      advance(const Duration(minutes: 2));
      engine.refresh();

      expect(
        engine.state.phase,
        ReviewSessionPhase.main,
        reason: 'основной проход ещё не завершён',
      );
      expect(engine.state.current!.card.id, 'b');
      expect(pendingIds(engine), <String>['a']);
    });

    test(
      'карточки, чей due наступил, обрабатываются после завершения прохода',
      () async {
        final engine = startEngine(<Card>[
          newCard('a'),
          newCard('b', createdAtOffset: 1),
        ]);

        engine.reveal();
        await engine.rate(Rating.again);
        advance(const Duration(minutes: 2));
        engine.refresh();
        expect(engine.state.current!.card.id, 'b');

        engine.reveal();
        await engine.rate(Rating.easy); // b -> Review

        expect(engine.state.phase, ReviewSessionPhase.repeats);
        expect(engine.state.current!.card.id, 'a');
        expect(engine.state.isMainPassComplete, isTrue);
      },
    );

    test('весь основной проход выполняется до конца', () async {
      final engine = startEngine(<Card>[
        newCard('a'),
        newCard('b', createdAtOffset: 1),
        newCard('c', createdAtOffset: 2),
      ]);

      engine.reveal();
      await engine.rate(Rating.easy);
      engine.reveal();
      await engine.rate(Rating.easy);
      engine.reveal();
      await engine.rate(Rating.easy);

      expect(repository.cardIds, <String>['a', 'b', 'c']);
      expect(engine.state.phase, ReviewSessionPhase.completed);
      expect(engine.state.ratedCount, 3);
      expect(engine.state.ratedCount, engine.state.total);
    });

    test('карточка, оставшаяся в Review, не возвращается', () async {
      final engine = startEngine(<Card>[newCard('a')]);

      engine.reveal();
      await engine.rate(Rating.easy);
      advance(const Duration(days: 30));
      engine.refresh();

      expect(engine.state.current, isNull);
      expect(engine.state.phase, ReviewSessionPhase.completed);
    });

    test('пустая очередь не создаёт бесконечный цикл', () {
      final engine = startEngine(const <Card>[]);

      expect(engine.state.phase, ReviewSessionPhase.completed);
      expect(engine.state.total, 0);
      expect(engine.state.current, isNull);
      engine.refresh();
      engine.refresh();
      expect(engine.state.phase, ReviewSessionPhase.completed);
      expect(scheduler.reviewInputs, isEmpty);
      expect(repository.cardIds, isEmpty);
    });

    test('ожидание не вызывает Scheduler и не пишет review log', () async {
      final engine = startEngine(<Card>[newCard('a')]);
      engine.reveal();
      await engine.rate(Rating.again);
      final int reviewCalls = scheduler.reviewInputs.length;
      final int logCalls = repository.cardIds.length;

      advance(const Duration(seconds: 30));
      engine.refresh();
      expect(engine.state.phase, ReviewSessionPhase.waiting);
      expect(scheduler.reviewInputs, hasLength(reviewCalls));
      expect(repository.cardIds, hasLength(logCalls));

      advance(const Duration(seconds: 30)); // due наступил
      engine.refresh();
      expect(engine.state.phase, ReviewSessionPhase.repeats);
      expect(scheduler.reviewInputs, hasLength(reviewCalls));
      expect(repository.cardIds, hasLength(logCalls));
    });
  });

  group('выбор и порядок повторов', () {
    Future<ReviewSessionEngine> twoPending() async {
      final engine = startEngine(<Card>[
        newCard('a'),
        newCard('b', createdAtOffset: 1),
      ]);
      engine.reveal();
      await engine.rate(Rating.again); // a: +1 мин
      engine.reveal();
      await engine.rate(Rating.hard); // b: +5.5 мин
      return engine;
    }

    test('доступные повторы выбираются по due', () async {
      final engine = await twoPending();
      advance(const Duration(minutes: 6));
      engine.refresh();

      expect(engine.state.current!.card.id, 'a');
    });

    test(
      'при одинаковом due порядок стабилен (время добавления, затем id)',
      () async {
        final engine = startEngine(<Card>[
          newCard('a'),
          newCard('b', createdAtOffset: 1),
        ]);
        engine.reveal();
        await engine.rate(Rating.again);
        engine.reveal();
        await engine.rate(Rating.again);
        final List<DateTime?> dues = engine.state.repeats
            .map((ReviewSessionItem item) => item.scheduling.due)
            .toList();
        expect(dues.first, dues.last);

        advance(const Duration(minutes: 1));
        engine.refresh();
        expect(engine.state.current!.card.id, 'a');

        engine.reveal();
        await engine.rate(Rating.easy);
        expect(engine.state.current!.card.id, 'b');
      },
    );

    test('будущий повтор не предъявляется раньше времени', () async {
      final engine = await twoPending();
      advance(const Duration(seconds: 59));
      engine.refresh();

      expect(engine.state.current, isNull);
      expect(engine.state.phase, ReviewSessionPhase.waiting);
      expect(engine.state.untilNextDue, const Duration(seconds: 1));
    });

    test('due == now считается доступным', () async {
      final engine = await twoPending();
      advance(const Duration(minutes: 1));
      engine.refresh();

      expect(engine.state.current!.card.id, 'a');
      expect(engine.state.phase, ReviewSessionPhase.repeats);
    });

    test('из нескольких будущих выбирается ближайший', () async {
      final engine = await twoPending();
      final DateTime nearest = engine.state.nextDueAt!;
      final Duration remaining = nearest.difference(clockNow);

      expect(remaining, const Duration(minutes: 1));
      expect(engine.state.untilNextDue, remaining);
    });

    test(
      'один доступный повтор обрабатывается независимо от остальных',
      () async {
        final engine = await twoPending();
        advance(const Duration(minutes: 1));
        engine.refresh();
        expect(engine.state.current!.card.id, 'a');

        engine.reveal();
        await engine.rate(Rating.easy); // a -> Review

        expect(engine.state.pendingRepeatCount, 1);
        expect(pendingIds(engine), <String>['b']);
        expect(engine.state.current, isNull);
        expect(engine.state.phase, ReviewSessionPhase.waiting);
      },
    );

    test('после нового шага countdown пересчитывается', () async {
      final engine = startEngine(<Card>[newCard('a')]);
      engine.reveal();
      await engine.rate(Rating.again);
      advance(const Duration(minutes: 1));
      engine.refresh();
      expect(engine.state.current!.card.id, 'a');

      engine.reveal();
      await engine.rate(Rating.again);

      expect(repository.outcomes.last.state, CardState.learning);
      expect(engine.state.phase, ReviewSessionPhase.waiting);
      expect(engine.state.untilNextDue, const Duration(minutes: 1));
      expect(engine.state.nextDueAt, repository.outcomes.last.due);
    });

    test(
      'несколько Learning-шагов одной карточки и завершение в Review',
      () async {
        final engine = startEngine(<Card>[newCard('a')]);

        engine.reveal();
        await engine.rate(Rating.again); // learning step 0, +1 мин
        advance(const Duration(minutes: 1));
        engine.refresh();
        engine.reveal();
        await engine.rate(Rating.good); // learning step 1, +10 мин
        expect(engine.state.pendingRepeatCount, 1);
        expect(engine.state.repeatSteps, 1);

        advance(const Duration(minutes: 10));
        engine.refresh();
        engine.reveal();
        await engine.rate(Rating.good); // -> review
        expect(repository.outcomes.last.state, CardState.review);
        expect(engine.state.phase, ReviewSessionPhase.completed);
        expect(engine.state.pendingRepeatCount, 0);
        expect(engine.state.repeatSteps, 2);
      },
    );
  });

  group('актуальное FSRS-состояние повтора', () {
    test('в ожидании хранится результат Scheduler, а не кнопка', () async {
      final engine = startEngine(<Card>[newCard('a')]);
      engine.reveal();
      await engine.rate(Rating.again);

      final ReviewSessionItem pending = engine.state.repeats.single;
      expect(pending.scheduling, repository.outcomes.single);
      expect(pending.card.state, CardState.learning);
      expect(pending.card.due, repository.outcomes.single.due);
      expect(pending.card.fsrsJson, contains('"step":0'));
    });

    test('повторная оценка получает актуальный SchedulingCard', () async {
      final engine = startEngine(<Card>[newCard('a')]);
      engine.reveal();
      await engine.rate(Rating.good); // learning step 1
      final SchedulingCard firstOutcome = repository.outcomes.single;

      advance(const Duration(minutes: 10));
      engine.refresh();
      expect(engine.state.current!.scheduling, firstOutcome);

      engine.reveal();
      await engine.rate(Rating.good);

      expect(scheduler.reviewInputs.last, firstOutcome);
      expect(repository.outcomes.last.state, CardState.review);
    });

    test('не более одного ожидающего элемента на карточку', () async {
      final engine = startEngine(<Card>[newCard('a')]);
      engine.reveal();
      await engine.rate(Rating.again);
      advance(const Duration(minutes: 1));
      engine.refresh();
      engine.reveal();
      await engine.rate(Rating.again);
      advance(const Duration(minutes: 1));
      engine.refresh();
      engine.reveal();
      await engine.rate(Rating.again);

      expect(engine.state.pendingRepeatCount, 1);
      expect(pendingIds(engine), <String>['a']);
    });

    test(
      'due повтора после второй оценки соответствует новому результату',
      () async {
        final engine = startEngine(<Card>[newCard('a')]);
        engine.reveal();
        await engine.rate(Rating.again);
        advance(const Duration(minutes: 1));
        engine.refresh();
        engine.reveal();
        await engine.rate(Rating.hard);

        final SchedulingCard outcome = repository.outcomes.last;
        expect(outcome.state, CardState.learning);
        expect(engine.state.nextDueAt, outcome.due);
        expect(engine.state.repeats.single.scheduling, outcome);
      },
    );
  });

  // F-06 (RM-11): `review_logs.elapsed_ms` — время от показа карточки до
  // оценки (ReviewRepository, ADR-008 §Решение). Для повтора Learning/
  // Relearning моментом показа является предъявление после ожидания, а не
  // предыдущая оценка: время ожидания в elapsed не входит.
  group('F-06/RM-11: elapsed повторного шага не включает ожидание', () {
    test('ожидание до due не входит в elapsed повторной оценки', () async {
      final engine = startEngine(<Card>[newCard('a')]);

      engine.reveal();
      expect(await engine.rate(Rating.again), isTrue);
      expect(
        repository.elapsedTimes.single,
        Duration.zero,
        reason: 'первая карточка показана в момент старта сессии',
      );

      advance(const Duration(minutes: 1)); // срок Learning-шага наступил
      engine.refresh(); // повтор предъявлен
      expect(engine.state.phase, ReviewSessionPhase.repeats);
      expect(engine.state.current!.card.id, 'a');

      advance(const Duration(seconds: 7)); // пользователь читает повтор
      engine.reveal();
      expect(await engine.rate(Rating.good), isTrue);

      expect(
        repository.elapsedTimes.last,
        const Duration(seconds: 7),
        reason: 'минута ожидания не входит в elapsed предъявленного повтора',
      );
    });

    test('повторный refresh не сбрасывает время предъявления', () async {
      final engine = startEngine(<Card>[newCard('a')]);
      engine.reveal();
      await engine.rate(Rating.again);

      advance(const Duration(minutes: 1));
      engine.refresh(); // повтор предъявлен
      advance(const Duration(seconds: 10));
      engine.refresh(); // возврат из фона/повторный тик: карточка та же
      advance(const Duration(seconds: 5));

      engine.reveal();
      expect(await engine.rate(Rating.good), isTrue);

      expect(
        repository.elapsedTimes.last,
        const Duration(seconds: 15),
        reason: 'отсчёт идёт от первого предъявления, refresh его не сдвигает',
      );
    });

    test(
      'Undo повторной оценки сохраняет время предъявления повтора',
      () async {
        final engine = startEngine(<Card>[newCard('a')]);
        engine.reveal();
        await engine.rate(Rating.again);

        advance(const Duration(minutes: 1));
        engine.refresh();
        advance(const Duration(seconds: 10));
        engine.reveal();
        expect(await engine.rate(Rating.good), isTrue);
        expect(repository.elapsedTimes.last, const Duration(seconds: 10));

        expect(await engine.undo(), isTrue);
        expect(engine.state.current!.card.id, 'a');
        expect(engine.state.revealed, isTrue, reason: 'ответ уже показывали');

        advance(const Duration(seconds: 5));
        expect(await engine.rate(Rating.good), isTrue);

        expect(
          repository.elapsedTimes.last,
          const Duration(seconds: 15),
          reason: 'после Undo отсчёт продолжается от предъявления повтора',
        );
      },
    );
  });

  group('Undo динамической очереди', () {
    test('Undo добавления в Learning', () async {
      final engine = startEngine(<Card>[
        newCard('a'),
        newCard('b', createdAtOffset: 1),
      ]);
      engine.reveal();
      await engine.rate(Rating.again);
      expect(engine.state.pendingRepeatCount, 1);

      expect(await engine.undo(), isTrue);

      expect(repository.undone, hasLength(1));
      expect(engine.state.phase, ReviewSessionPhase.main);
      expect(engine.state.index, 0);
      expect(engine.state.current!.card.id, 'a');
      expect(engine.state.pendingRepeatCount, 0);
      expect(engine.state.revealed, isTrue);
    });

    test('Undo добавления в Relearning', () async {
      final engine = startEngine(<Card>[
        scheduledCard(
          'r',
          state: CardState.review,
          due: start.subtract(const Duration(hours: 1)),
        ),
      ]);
      engine.reveal();
      await engine.rate(Rating.again);
      expect(engine.state.phase, ReviewSessionPhase.waiting);

      expect(await engine.undo(), isTrue);

      expect(engine.state.phase, ReviewSessionPhase.main);
      expect(engine.state.current!.card.id, 'r');
      expect(engine.state.pendingRepeatCount, 0);
      expect(engine.state.repeatSteps, 0);
    });

    test('Undo перехода Learning → Review', () async {
      final engine = startEngine(<Card>[newCard('a')]);
      engine.reveal();
      await engine.rate(Rating.again);
      advance(const Duration(minutes: 1));
      engine.refresh();
      engine.reveal();
      await engine.rate(Rating.easy);
      expect(engine.state.phase, ReviewSessionPhase.completed);

      expect(await engine.undo(), isTrue);

      expect(engine.state.phase, ReviewSessionPhase.repeats);
      expect(engine.state.current!.card.id, 'a');
      expect(engine.state.pendingRepeatCount, 1);
      expect(engine.state.repeatSteps, 0);
      expect(engine.state.repeats.single.scheduling, repository.outcomes.first);
    });

    test('Undo после нескольких карточек основного прохода', () async {
      final engine = startEngine(<Card>[
        newCard('a'),
        newCard('b', createdAtOffset: 1),
        newCard('c', createdAtOffset: 2),
      ]);
      engine.reveal();
      await engine.rate(Rating.again);
      engine.reveal();
      await engine.rate(Rating.again);
      engine.reveal();
      await engine.rate(Rating.easy);
      expect(engine.state.isMainPassComplete, isTrue);
      expect(pendingIds(engine), <String>['a', 'b']);

      expect(await engine.undo(), isTrue);

      expect(engine.state.phase, ReviewSessionPhase.main);
      expect(engine.state.index, 2);
      expect(engine.state.current!.card.id, 'c');
      expect(pendingIds(engine), <String>['a', 'b']);
    });

    test('Undo повторной оценки не меняет другую ожидающую карточку', () async {
      final engine = startEngine(<Card>[
        newCard('a'),
        newCard('b', createdAtOffset: 1),
      ]);
      engine.reveal();
      await engine.rate(Rating.again);
      engine.reveal();
      await engine.rate(Rating.again);
      final ReviewSessionItem pendingB = engine.state.repeats.last;
      advance(const Duration(minutes: 1));
      engine.refresh();
      engine.reveal();
      await engine.rate(Rating.easy);
      expect(engine.state.pendingRepeatCount, 1);

      expect(await engine.undo(), isTrue);

      expect(engine.state.pendingRepeatCount, 2);
      final ReviewSessionItem restoredB = engine.state.repeats.firstWhere(
        (ReviewSessionItem item) => item.card.id == 'b',
      );
      expect(restoredB.scheduling, pendingB.scheduling);
      expect(restoredB.card.due, pendingB.card.due);
    });

    test('последовательные Undo соблюдают LIFO', () async {
      final engine = startEngine(<Card>[
        newCard('a'),
        newCard('b', createdAtOffset: 1),
      ]);
      engine.reveal();
      await engine.rate(Rating.again);
      engine.reveal();
      await engine.rate(Rating.again);
      final SchedulingCard dueAFirst = engine.state.repeats.first.scheduling;
      final SchedulingCard dueBFirst = engine.state.repeats.last.scheduling;
      advance(const Duration(minutes: 1));
      engine.refresh();
      engine.reveal();
      await engine.rate(Rating.again); // a второй раз
      final SchedulingCard dueASecond = repository.outcomes.last;
      expect(dueASecond.due, isNot(dueAFirst.due));
      advance(const Duration(minutes: 1));
      engine.refresh();
      engine.reveal();
      await engine.rate(Rating.again); // b второй раз

      expect(await engine.undo(), isTrue); // отмена b
      expect(
        engine.state.repeats
            .firstWhere((ReviewSessionItem item) => item.card.id == 'a')
            .scheduling,
        dueASecond,
        reason: 'отмена b не трогает более раннюю оценку a',
      );
      expect(
        engine.state.repeats
            .firstWhere((ReviewSessionItem item) => item.card.id == 'b')
            .scheduling,
        dueBFirst,
      );

      expect(await engine.undo(), isTrue); // отмена a

      expect(engine.state.phase, ReviewSessionPhase.repeats);
      expect(engine.state.repeatSteps, 0);
      expect(engine.state.repeats, hasLength(2));
      expect(
        engine.state.repeats
            .firstWhere((ReviewSessionItem item) => item.card.id == 'a')
            .scheduling,
        dueAFirst,
      );
      expect(
        engine.state.repeats
            .firstWhere((ReviewSessionItem item) => item.card.id == 'b')
            .scheduling,
        dueBFirst,
      );
    });

    test('Undo из ожидания восстанавливает фазу и очередь', () async {
      final engine = startEngine(<Card>[
        newCard('a'),
        newCard('b', createdAtOffset: 1),
      ]);
      engine.reveal();
      await engine.rate(Rating.again);
      engine.reveal();
      await engine.rate(Rating.again);
      expect(engine.state.phase, ReviewSessionPhase.waiting);

      expect(await engine.undo(), isTrue);

      expect(engine.state.phase, ReviewSessionPhase.main);
      expect(engine.state.index, 1);
      expect(engine.state.current!.card.id, 'b');
      expect(pendingIds(engine), <String>['a']);
    });

    test('ошибка БД при Undo не изменяет память', () async {
      final engine = startEngine(<Card>[newCard('a')]);
      engine.reveal();
      await engine.rate(Rating.again);
      repository.undoError = StateError('нет связи');

      await expectLater(engine.undo(), throwsStateError);

      expect(engine.state.phase, ReviewSessionPhase.waiting);
      expect(engine.state.pendingRepeatCount, 1);
      expect(engine.state.undoCount, 1);
      expect(engine.state.busy, isFalse);
    });

    test(
      'повторная оценка после Undo использует предыдущий SchedulingCard',
      () async {
        final engine = startEngine(<Card>[newCard('a')]);
        engine.reveal();
        await engine.rate(Rating.good);
        final SchedulingCard learningSnapshot = repository.outcomes.single;
        advance(const Duration(minutes: 10));
        engine.refresh();
        engine.reveal();
        await engine.rate(Rating.good);
        expect(scheduler.reviewInputs.last, learningSnapshot);

        expect(await engine.undo(), isTrue);
        engine.reveal();
        await engine.rate(Rating.easy);

        expect(
          scheduler.reviewInputs.last,
          learningSnapshot,
          reason: 'после отмены движок обязан взять снимок до последней оценки',
        );
      },
    );

    test('Undo не оставляет дублирующих элементов в очереди', () async {
      final engine = startEngine(<Card>[newCard('a'), newCard('b')]);
      engine.reveal();
      await engine.rate(Rating.again);
      engine.reveal();
      await engine.rate(Rating.again);
      await engine.undo();
      await engine.undo();
      engine.reveal();
      await engine.rate(Rating.again);

      final List<String> ids = pendingIds(engine);
      expect(ids.length, ids.toSet().length);
    });

    test('Undo обновляет счётчик выполненных повторов', () async {
      final engine = startEngine(<Card>[newCard('a')]);
      engine.reveal();
      await engine.rate(Rating.again);
      advance(const Duration(minutes: 1));
      engine.refresh();
      engine.reveal();
      await engine.rate(Rating.good); // повторный шаг: learning step 1

      expect(engine.state.repeatSteps, 1);
      expect(engine.state.pendingRepeatCount, 1);

      expect(await engine.undo(), isTrue);

      expect(engine.state.repeatSteps, 0);
      expect(engine.state.ratedCount, 1);
      expect(engine.state.phase, ReviewSessionPhase.repeats);
    });
  });

  group('прогресс сессии', () {
    test('основной прогресс не уменьшается из-за повторов', () async {
      final engine = startEngine(<Card>[
        newCard('a'),
        newCard('b', createdAtOffset: 1),
      ]);
      engine.reveal();
      await engine.rate(Rating.again);
      engine.reveal();
      await engine.rate(Rating.again);
      expect(engine.state.ratedCount, 2);
      expect(engine.state.total, 2);

      advance(const Duration(minutes: 1));
      engine.refresh();
      engine.reveal();
      await engine.rate(Rating.good);

      expect(engine.state.ratedCount, 2);
      expect(engine.state.repeatSteps, 1);
      expect(engine.state.pendingRepeatCount, 2);
    });

    test('ожидание сохраняет прогресс основного прохода', () async {
      final engine = startEngine(<Card>[newCard('a'), newCard('b')]);
      engine.reveal();
      await engine.rate(Rating.again);
      engine.reveal();
      await engine.rate(Rating.again);

      expect(engine.state.phase, ReviewSessionPhase.waiting);
      expect(engine.state.ratedCount, 2);
      expect(engine.state.isMainPassComplete, isTrue);
      expect(engine.state.repeatSteps, 0);
      expect(engine.state.pendingRepeatCount, 2);
    });
  });

  group('конструктор и prebuilt', () {
    test(
      'prebuilt: future-due не входит, а повтор текущей сессии — входит',
      () async {
        final engine = startEngine(<Card>[
          scheduledCard(
            'future',
            state: CardState.review,
            due: start.add(const Duration(days: 2)),
          ),
          scheduledCard(
            'due',
            state: CardState.review,
            due: start.subtract(const Duration(hours: 1)),
          ),
        ], prebuilt: true);

        expect(engine.state.total, 1);
        expect(engine.state.current!.card.id, 'due');

        engine.reveal();
        await engine.rate(Rating.again);

        expect(engine.state.pendingRepeatCount, 1);
        expect(pendingIds(engine), <String>['due']);
        expect(
          scheduler.reviewInputs.map((SchedulingCard card) => card.cardId),
          <String>['due'],
        );
      },
    );

    test(
      'лимит основного прохода не увеличивается динамической очередью',
      () async {
        final engine = startEngine(<Card>[newCard('a')]);

        engine.reveal();
        await engine.rate(Rating.again);
        advance(const Duration(minutes: 1));
        engine.refresh();
        engine.reveal();
        await engine.rate(Rating.again);
        advance(const Duration(minutes: 1));
        engine.refresh();
        engine.reveal();
        await engine.rate(Rating.easy);

        expect(engine.state.total, 1);
        expect(engine.state.ratedCount, 1);
        expect(engine.state.repeatSteps, 2);
      },
    );
  });
}

/// Планировщик с журналом входа: доказывает, какой именно снимок FSRS получает
/// Scheduler при повторной оценке (SM-007).
class _RecordingScheduler implements Scheduler {
  final FsrsScheduler _delegate = FsrsScheduler();

  /// Снимки, переданные в [review], в порядке вызовов.
  final List<SchedulingCard> reviewInputs = <SchedulingCard>[];

  @override
  Map<Rating, Duration> previewIntervals(
    SchedulingCard card, {
    DateTime? now,
  }) => _delegate.previewIntervals(card, now: now);

  @override
  ReviewOutcome review(SchedulingCard card, Rating rating, {DateTime? now}) {
    reviewInputs.add(card);
    return _delegate.review(card, rating, now: now);
  }
}
