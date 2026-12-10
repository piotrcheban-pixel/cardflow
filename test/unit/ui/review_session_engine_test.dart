import 'dart:async';

import 'package:flutter_test/flutter_test.dart';

import 'package:tezo/domain/cards/card.dart';
import 'package:tezo/domain/review/review_queue.dart';
import 'package:tezo/domain/scheduling/scheduler.dart';
import 'package:tezo/ui/review/review_session_engine.dart';

import '../../helpers/decks_fakes.dart';
import '../../helpers/review_fakes.dart';

/// Красная фаза итерации 2: движок классической сессии (SPEC A6.4, A7.2,
/// ADR-008) — очередь, раскрытие, оценки, undo, ошибки БД.
void main() {
  final start = DateTime.utc(2026, 11, 13, 12);

  late DateTime clockNow;
  late FakeReviewRepository repository;
  late ReviewSessionEngine engine;
  late List<Card> cards;

  DateTime now() => clockNow;

  void advance(Duration duration) => clockNow = clockNow.add(duration);

  setUp(() {
    clockNow = start;
    repository = FakeReviewRepository();
    cards = <Card>[
      makeCard(id: 'card-1', deckId: 'deck-1', front: 'Первый'),
      makeCard(
        id: 'card-2',
        deckId: 'deck-1',
        front: 'Второй',
        createdAt: start.add(const Duration(minutes: 1)),
      ),
    ];
    engine = ReviewSessionEngine(
      cards: cards,
      scheduler: FsrsScheduler(),
      reviewRepository: repository,
      clock: now,
    );
  });

  test('start строит очередь, готовит превью и первую карточку', () {
    engine.start();

    final state = engine.state;
    expect(state.total, 2);
    expect(state.index, 0);
    expect(state.current!.card.id, 'card-1');
    expect(state.revealed, isFalse);
    expect(state.busy, isFalse);
    expect(state.undoCount, 0);
    expect(state.preview, isNotNull);
    expect(state.preview!.keys.toList(), Rating.values);
    // Новые карточки: Again 1 мин, Good 10 мин (шаги обучения ADR-004).
    expect(state.preview![Rating.again], const Duration(minutes: 1));
    expect(state.preview![Rating.good], const Duration(minutes: 10));
    expect(ReviewQueue.build(cards, now: start).map((Card c) => c.id), <String>[
      'card-1',
      'card-2',
    ]);
  });

  test('повторный start не пересобирает сессию', () {
    engine.start();
    engine.reveal();
    engine.start();

    expect(engine.state.revealed, isTrue);
    expect(engine.state.current!.card.id, 'card-1');
  });

  test('reveal раскрывает ответ; повторный — no-op', () {
    engine.start();
    engine.reveal();
    expect(engine.state.revealed, isTrue);
    engine.reveal();
    expect(engine.state.revealed, isTrue);
  });

  test('rate пишет оценку и переходит к следующей карточке', () async {
    engine.start();
    engine.reveal();
    repository.previousCard = cards.first;
    advance(const Duration(seconds: 5));

    final ok = await engine.rate(Rating.good);

    expect(ok, isTrue);
    expect(repository.ratings, <Rating>[Rating.good]);
    expect(repository.cardIds, <String>['card-1']);
    expect(repository.modes, <String>['classic']);
    expect(repository.reviewedAts, <DateTime>[
      start.add(const Duration(seconds: 5)),
    ]);
    expect(repository.elapsedTimes.single, const Duration(seconds: 5));
    expect(repository.outcomes.single.state, CardState.learning);
    expect(engine.state.index, 1);
    expect(engine.state.current!.card.id, 'card-2');
    expect(engine.state.revealed, isFalse);
    expect(engine.state.undoCount, 1);
    expect(engine.state.busy, isFalse);
    // SM-007: Good на новой карточке оставил её в Learning — она ждёт повтора,
    // но основной проход не прерывается.
    expect(engine.state.phase, ReviewSessionPhase.main);
    expect(engine.state.pendingRepeatCount, 1);
    expect(
      engine.state.repeats.single.card.id,
      'card-1',
      reason: 'повтор добавлен, но пока не предъявляется',
    );
  });

  test('rate на завершённой сессии возвращает false и не пишет', () async {
    engine.start();
    engine.reveal();
    repository.previousCard = cards.first;
    // Easy переводит карточку в Review: ни одна не остаётся в Learning
    // (SM-007: повтор появляется только по результату Scheduler).
    await engine.rate(Rating.easy);
    engine.reveal();
    repository.previousCard = cards.last;
    await engine.rate(Rating.easy);

    expect(engine.state.isCompleted, isTrue);
    expect(engine.state.current, isNull);
    expect(engine.state.pendingRepeatCount, 0);
    expect(await engine.rate(Rating.good), isFalse);
    expect(repository.ratings, hasLength(2));
  });

  test('rate в ожидании повтора возвращает false и не пишет', () async {
    engine.start();
    engine.reveal();
    repository.previousCard = cards.first;
    await engine.rate(Rating.good); // Learning: шаг 1, +10 мин
    engine.reveal();
    repository.previousCard = cards.last;
    await engine.rate(Rating.good);

    expect(engine.state.phase, ReviewSessionPhase.waiting);
    expect(engine.state.current, isNull);
    expect(await engine.rate(Rating.good), isFalse);
    expect(repository.ratings, hasLength(2));
  });

  test('ошибка записи не двигает сессию и сбрасывает busy', () async {
    engine.start();
    engine.reveal();
    repository.recordError = StateError('БД недоступна');

    await expectLater(engine.rate(Rating.good), throwsStateError);

    expect(engine.state.index, 0);
    expect(engine.state.busy, isFalse);
    expect(engine.state.current!.card.id, 'card-1');
    expect(engine.state.undoCount, 0);

    repository.recordError = null;
    repository.previousCard = cards.first;
    expect(await engine.rate(Rating.again), isTrue);
    expect(engine.state.index, 1);
  });

  test('undo откатывает оценку и возвращает карточку', () async {
    engine.start();
    engine.reveal();
    repository.previousCard = cards.first;
    await engine.rate(Rating.good);
    advance(const Duration(seconds: 3));

    final ok = await engine.undo();

    expect(ok, isTrue);
    expect(repository.undone.single.previousCard, cards.first);
    expect(engine.state.index, 0);
    expect(engine.state.current!.card.id, 'card-1');
    expect(engine.state.revealed, isTrue, reason: 'ответ уже был показан');
    expect(engine.state.undoCount, 0);
  });

  test('undo без истории возвращает false', () async {
    engine.start();
    expect(await engine.undo(), isFalse);
    expect(repository.undone, isEmpty);
  });

  test('ошибка undo не меняет состояние', () async {
    engine.start();
    engine.reveal();
    repository.previousCard = cards.first;
    await engine.rate(Rating.good);
    repository.undoError = StateError('нет связи');

    await expectLater(engine.undo(), throwsStateError);

    expect(engine.state.index, 1);
    expect(engine.state.undoCount, 1);
    expect(engine.state.busy, isFalse);
  });

  test('пустая очередь — завершённая сессия', () {
    final emptyEngine = ReviewSessionEngine(
      cards: const <Card>[],
      scheduler: FsrsScheduler(),
      reviewRepository: repository,
      clock: now,
    );

    emptyEngine.start();

    expect(emptyEngine.state.total, 0);
    expect(emptyEngine.state.isCompleted, isTrue);
    expect(emptyEngine.state.preview, isNull);
    expect(emptyEngine.state.current, isNull);
  });

  test('прогноз текущей карточки совпадает с фактическим due (A7.2)', () async {
    engine.start();
    engine.reveal();
    final preview = engine.state.preview!;
    repository.previousCard = cards.first;

    await engine.rate(Rating.easy);

    final outcome = repository.outcomes.single;
    expect(
      outcome.due.difference(start),
      preview[Rating.easy],
      reason: 'прогноз и оценка — одна операция планировщика',
    );
  });

  test('очередь уважает ReviewQueue: suspended не попадает в сессию', () {
    final withSuspended = <Card>[
      cards.first,
      Card(
        id: 'suspended',
        deckId: 'deck-1',
        front: 'Не надо',
        back: 'Ответ',
        cardType: CardType.basic,
        state: CardState.newCard,
        suspended: true,
        createdAt: start,
        updatedAt: start,
      ),
    ];
    final suspendedEngine = ReviewSessionEngine(
      cards: withSuspended,
      scheduler: FsrsScheduler(),
      reviewRepository: repository,
      clock: now,
    );

    suspendedEngine.start();

    expect(suspendedEngine.state.total, 1);
    expect(suspendedEngine.state.current!.card.id, 'card-1');
  });

  test(
    'dispose во время записи не дёргает notifyListeners (L11 ревью)',
    () async {
      engine.start();
      engine.reveal();
      repository.previousCard = cards.first;

      // Подписываемся после синхронного busy-эмита начала записи: интересует
      // только завершение записи уже после dispose.
      final Future<bool> pending = engine.rate(Rating.good);
      var notifications = 0;
      engine.addListener(() => notifications++);
      engine.dispose();

      await expectLater(pending, completion(isTrue));
      expect(
        notifications,
        0,
        reason: 'после dispose слушатели не должны вызываться',
      );
    },
  );

  group(
    'очередь конструктора (prebuilt, ADR-018): FSRS-eligibility Classic',
    () {
      test('порядок плана сохраняется, future-due в очередь не входит', () {
        final DateTime future = DateTime.utc(2026, 11, 20, 12);
        final List<Card> planned = <Card>[
          makeCard(
            id: 'future',
            deckId: 'deck-1',
            front: 'Будущая',
            state: CardState.review,
            due: future,
          ),
          makeCard(id: 'fresh', deckId: 'deck-2', front: 'Новая'),
        ];
        final counting = _CountingScheduler();
        final ReviewSessionEngine prebuilt = ReviewSessionEngine(
          cards: planned,
          scheduler: counting,
          reviewRepository: repository,
          clock: now,
          prebuilt: true,
        );

        prebuilt.start();

        expect(prebuilt.state.total, 1);
        expect(prebuilt.state.current!.card.id, 'fresh');
        expect(
          counting.reviewedCardIds,
          isEmpty,
          reason: 'Scheduler не запускается для future-due',
        );
        expect(repository.cardIds, isEmpty, reason: 'review log не создан');
        expect(
          ReviewQueue.build(planned, now: start).map((Card card) => card.id),
          <String>['fresh'],
          reason: 'без плана future-due в очередь не входит (ADR-008)',
        );
      });

      test('только future-due — пустая сессия без вызовов Scheduler', () {
        final List<Card> planned = <Card>[
          makeCard(
            id: 'future',
            deckId: 'deck-1',
            front: 'Будущая',
            state: CardState.review,
            due: DateTime.utc(2026, 11, 20, 12),
          ),
        ];
        final counting = _CountingScheduler();
        final ReviewSessionEngine prebuilt = ReviewSessionEngine(
          cards: planned,
          scheduler: counting,
          reviewRepository: repository,
          clock: now,
          prebuilt: true,
        );

        prebuilt.start();

        expect(prebuilt.state.total, 0);
        expect(prebuilt.state.isCompleted, isTrue);
        expect(prebuilt.state.preview, isNull);
        expect(counting.previewCalls, 0, reason: 'ни прогноза, ни оценки');
        expect(counting.reviewedCardIds, isEmpty);
        expect(repository.cardIds, isEmpty);
      });

      test('граница: due == now допускается', () {
        final List<Card> planned = <Card>[
          makeCard(
            id: 'boundary',
            deckId: 'deck-1',
            front: 'Граница',
            state: CardState.learning,
            due: start,
          ),
        ];
        final counting = _CountingScheduler();
        final ReviewSessionEngine prebuilt = ReviewSessionEngine(
          cards: planned,
          scheduler: counting,
          reviewRepository: repository,
          clock: now,
          prebuilt: true,
        )..start();

        expect(prebuilt.state.total, 1);
        expect(prebuilt.state.current!.card.id, 'boundary');
        expect(counting.previewCalls, 1, reason: 'превью доступной карточки');
      });

      test('без prebuilt сохраняется поведение ADR-008', () {
        final List<Card> planned = <Card>[
          makeCard(
            id: 'future',
            deckId: 'deck-1',
            front: 'Будущая',
            state: CardState.review,
            due: DateTime.utc(2026, 11, 20, 12),
          ),
          makeCard(id: 'fresh', deckId: 'deck-1', front: 'Новая'),
        ];
        final ReviewSessionEngine classic = ReviewSessionEngine(
          cards: planned,
          scheduler: FsrsScheduler(),
          reviewRepository: repository,
          clock: now,
        );

        classic.start();

        expect(classic.state.total, 1);
        expect(classic.state.current!.card.id, 'fresh');
      });

      test('план до наступления due: доступность по часам запуска сессии', () {
        // К моменту сборки плана карточка была future-due, но к фактическому
        // старту сессии (start + 1 час) срок наступил — правило применяется
        // к текущему времени обработки, а не к времени плана.
        final List<Card> stalePlan = <Card>[
          makeCard(
            id: 'later',
            deckId: 'deck-1',
            front: 'Позже',
            state: CardState.review,
            due: start.add(const Duration(minutes: 30)),
          ),
        ];
        final counting = _CountingScheduler();
        final ReviewSessionEngine prebuilt = ReviewSessionEngine(
          cards: stalePlan,
          scheduler: counting,
          reviewRepository: repository,
          clock: () => start.add(const Duration(hours: 1)),
          prebuilt: true,
        )..start();

        expect(prebuilt.state.total, 1);
        expect(prebuilt.state.current!.card.id, 'later');
        expect(counting.previewCalls, 1);
      });

      test('оценка в prebuilt-сессии пишется в репозиторий (due)', () async {
        final List<Card> planned = <Card>[
          makeCard(
            id: 'due',
            deckId: 'deck-1',
            front: 'Просроченная',
            state: CardState.review,
            due: start.subtract(const Duration(hours: 1)),
          ),
        ];
        final ReviewSessionEngine prebuilt = ReviewSessionEngine(
          cards: planned,
          scheduler: FsrsScheduler(),
          reviewRepository: repository,
          clock: now,
          prebuilt: true,
        );
        repository.previousCard = planned.single;
        prebuilt.start();
        prebuilt.reveal();

        expect(await prebuilt.rate(Rating.good), isTrue);
        expect(repository.cardIds, <String>['due']);
        // Good на due review-карточке оставляет Relearning: сессия ждёт шаг,
        // а не завершается — новый контракт SM-007.
        expect(prebuilt.state.phase, ReviewSessionPhase.waiting);
        expect(prebuilt.state.pendingRepeatCount, 1);
        expect(prebuilt.state.repeatSteps, 0);
      });
    },
  );

  // F-07/RM-08: движок не доверяет `prebuilt`-плану и в части `suspended` —
  // как `FeedSessionEngine.start` (ADR-018 §4, аддендум SM-001). Пользовательских
  // путей, где план содержит приостановленную карточку, сейчас нет (конструктор
  // и `GlobalReviewPlanner` фильтруют), поэтому это defense-in-depth: ни один
  // план не доводит suspended до Scheduler и записи в журнал.
  group('F-07/RM-08: prebuilt-план с suspended не доходит до Scheduler', () {
    test(
      'suspended из плана не показывается, порядок остальных сохранён',
      () async {
        final List<Card> planned = <Card>[
          makeCard(
            id: 'suspended-new',
            deckId: 'deck-1',
            front: 'Приостановленная',
            suspended: true,
          ),
          makeCard(
            id: 'active-due',
            deckId: 'deck-1',
            front: 'Активная',
            state: CardState.review,
            due: start.subtract(const Duration(hours: 1)),
          ),
        ];
        final counting = _CountingScheduler();
        final ReviewSessionEngine prebuilt = ReviewSessionEngine(
          cards: planned,
          scheduler: counting,
          reviewRepository: repository,
          clock: now,
          prebuilt: true,
        )..start();

        expect(prebuilt.state.total, 1);
        expect(
          prebuilt.state.current!.card.id,
          'active-due',
          reason: 'suspended не предъявляется сессией',
        );
        expect(counting.reviewedCardIds, isEmpty);
        expect(repository.cardIds, isEmpty, reason: 'review log не создан');
        expect(
          counting.previewCalls,
          1,
          reason: 'прогноз запрошен только для доступной карточки',
        );

        // Нормальный путь не сломан: доступная карточка оценивается как раньше.
        repository.previousCard = planned.last;
        prebuilt.reveal();
        expect(await prebuilt.rate(Rating.easy), isTrue);
        expect(repository.cardIds, <String>['active-due']);
        expect(counting.reviewedCardIds, <String>['active-due']);
      },
    );

    test('план только с suspended — пустая сессия без вызовов Scheduler', () {
      final List<Card> planned = <Card>[
        makeCard(
          id: 'suspended-new',
          deckId: 'deck-1',
          front: 'Приостановленная новая',
          suspended: true,
        ),
        makeCard(
          id: 'suspended-due',
          deckId: 'deck-1',
          front: 'Приостановленная просроченная',
          state: CardState.review,
          due: start.subtract(const Duration(hours: 1)),
          suspended: true,
        ),
      ];
      final counting = _CountingScheduler();
      final ReviewSessionEngine prebuilt = ReviewSessionEngine(
        cards: planned,
        scheduler: counting,
        reviewRepository: repository,
        clock: now,
        prebuilt: true,
      )..start();

      expect(prebuilt.state.total, 0);
      expect(prebuilt.state.current, isNull);
      expect(prebuilt.state.isCompleted, isTrue);
      expect(counting.previewCalls, 0, reason: 'ни прогноза, ни оценки');
      expect(counting.reviewedCardIds, isEmpty);
      expect(repository.cardIds, isEmpty);
    });

    test('граница: suspended с due и future-due активный не доходят', () {
      final List<Card> planned = <Card>[
        makeCard(
          id: 'suspended-due',
          deckId: 'deck-1',
          front: 'Приостановленная просроченная',
          state: CardState.review,
          due: start.subtract(const Duration(hours: 2)),
          suspended: true,
        ),
        makeCard(
          id: 'active-future',
          deckId: 'deck-1',
          front: 'Активная будущая',
          state: CardState.review,
          due: DateTime.utc(2026, 11, 20, 12),
        ),
        makeCard(id: 'active-new', deckId: 'deck-1', front: 'Активная новая'),
      ];
      final counting = _CountingScheduler();
      final ReviewSessionEngine prebuilt = ReviewSessionEngine(
        cards: planned,
        scheduler: counting,
        reviewRepository: repository,
        clock: now,
        prebuilt: true,
      )..start();

      expect(prebuilt.state.total, 1);
      expect(prebuilt.state.current!.card.id, 'active-new');
      expect(
        counting.previewCalls,
        1,
        reason: 'suspended и future-due не доходят до планировщика',
      );
      expect(repository.cardIds, isEmpty);
    });
  });

  // F-10/RM-12 (техническая defense-часть, не зависящая от продуктового
  // решения для ленты): ADR-008 §«Состав и порядок основной очереди» требует
  // исключать `buriedUntil > now` так же, как `suspended`. `ReviewQueue.build`
  // и `SessionBuilder._matches` это делают, а prebuilt-ветка движка до RM-12
  // проверяла только `suspended` + `isDueForStudy` — как F-07 до RM-08.
  group('F-10/RM-12: prebuilt-план Classic с buried не доходит до Scheduler', () {
    test(
      'buried из плана не показывается, порядок остальных сохранён',
      () async {
        final List<Card> planned = <Card>[
          makeCard(
            id: 'buried-due',
            deckId: 'deck-1',
            front: 'Отложенная',
            state: CardState.review,
            due: start.subtract(const Duration(hours: 2)),
            buriedUntil: start.add(const Duration(hours: 1)),
          ),
          makeCard(
            id: 'active-due',
            deckId: 'deck-1',
            front: 'Активная',
            state: CardState.review,
            due: start.subtract(const Duration(hours: 1)),
          ),
        ];
        final counting = _CountingScheduler();
        final ReviewSessionEngine prebuilt = ReviewSessionEngine(
          cards: planned,
          scheduler: counting,
          reviewRepository: repository,
          clock: now,
          prebuilt: true,
        )..start();

        expect(
          prebuilt.state.total,
          1,
          reason: 'отложенная карточка не входит в очередь Classic',
        );
        expect(
          prebuilt.state.current!.card.id,
          'active-due',
          reason: 'buried не предъявляется сессией',
        );
        expect(counting.reviewedCardIds, isEmpty);
        expect(repository.cardIds, isEmpty, reason: 'review log не создан');
        expect(
          counting.previewCalls,
          1,
          reason: 'прогноз запрошен только для доступной карточки',
        );

        // Нормальный путь не сломан: доступная карточка оценивается как раньше.
        repository.previousCard = planned.last;
        prebuilt.reveal();
        expect(await prebuilt.rate(Rating.easy), isTrue);
        expect(repository.cardIds, <String>['active-due']);
        expect(counting.reviewedCardIds, <String>['active-due']);
      },
    );

    test('план только с buried — пустая сессия без вызовов Scheduler', () {
      final List<Card> planned = <Card>[
        makeCard(
          id: 'buried-new',
          deckId: 'deck-1',
          front: 'Отложенная новая',
          buriedUntil: start.add(const Duration(minutes: 30)),
        ),
        makeCard(
          id: 'buried-due',
          deckId: 'deck-1',
          front: 'Отложенная просроченная',
          state: CardState.review,
          due: start.subtract(const Duration(hours: 1)),
          buriedUntil: start.add(const Duration(days: 1)),
        ),
      ];
      final counting = _CountingScheduler();
      final ReviewSessionEngine prebuilt = ReviewSessionEngine(
        cards: planned,
        scheduler: counting,
        reviewRepository: repository,
        clock: now,
        prebuilt: true,
      )..start();

      expect(prebuilt.state.total, 0);
      expect(prebuilt.state.current, isNull);
      expect(prebuilt.state.isCompleted, isTrue);
      expect(counting.previewCalls, 0, reason: 'ни прогноза, ни оценки');
      expect(counting.reviewedCardIds, isEmpty);
      expect(repository.cardIds, isEmpty);
    });

    test('граница: buriedUntil == now доступна, buriedUntil > now — нет', () {
      final List<Card> planned = <Card>[
        makeCard(
          id: 'buried-exactly-now',
          deckId: 'deck-1',
          front: 'Освободилась ровно сейчас',
          buriedUntil: start,
        ),
        makeCard(
          id: 'buried-future',
          deckId: 'deck-1',
          front: 'Ещё отложена',
          buriedUntil: start.add(const Duration(seconds: 1)),
        ),
        makeCard(id: 'active-new', deckId: 'deck-1', front: 'Активная новая'),
      ];
      final ReviewSessionEngine prebuilt = ReviewSessionEngine(
        cards: planned,
        scheduler: _CountingScheduler(),
        reviewRepository: repository,
        clock: now,
        prebuilt: true,
      )..start();

      expect(prebuilt.state.total, 2);
      expect(
        <String>{
          prebuilt.state.items[0].card.id,
          prebuilt.state.items[1].card.id,
        },
        <String>{'buried-exactly-now', 'active-new'},
        reason:
            'граница та же, что в ReviewQueue: isAfter(now), не isAtSameMoment',
      );
    });

    test(
      'без prebuilt поведение не меняется (ReviewQueue уже исключает buried)',
      () {
        final List<Card> source = <Card>[
          makeCard(
            id: 'buried-due',
            deckId: 'deck-1',
            front: 'Отложенная',
            state: CardState.review,
            due: start.subtract(const Duration(hours: 2)),
            buriedUntil: start.add(const Duration(hours: 1)),
          ),
          makeCard(id: 'active-new', deckId: 'deck-1', front: 'Активная новая'),
        ];
        final ReviewSessionEngine engine = ReviewSessionEngine(
          cards: source,
          scheduler: _CountingScheduler(),
          reviewRepository: repository,
          clock: now,
        )..start();

        expect(engine.state.total, 1);
        expect(engine.state.current!.card.id, 'active-new');
      },
    );
  });

  // SM-013: движок уже умеет откатывать последнюю оценку из `completed` —
  // снимок очередей и фаза выводятся из восстановленных данных. Тесты
  // фиксируют контракт, на который опирается Undo на экране завершения.
  group('SM-013: Undo последней оценки после завершения', () {
    Future<void> completeMainPass() async {
      repository.previousCard = cards.first;
      engine.reveal();
      await engine.rate(Rating.easy);
      repository.previousCard = cards.last;
      engine.reveal();
      await engine.rate(Rating.easy);
    }

    test(
      'Undo переводит completed обратно в active и восстанавливает снимок',
      () async {
        engine.start();
        engine.reveal();
        repository.previousCard = cards.first;
        await engine.rate(Rating.easy);
        final SchedulingCard beforeLast = engine.state.current!.scheduling;
        engine.reveal();
        repository.previousCard = cards.last;
        await engine.rate(Rating.easy);
        expect(engine.state.isCompleted, isTrue);
        expect(engine.state.current, isNull);

        expect(await engine.undo(), isTrue);

        expect(engine.state.isCompleted, isFalse);
        expect(engine.state.phase, ReviewSessionPhase.main);
        expect(engine.state.index, 1);
        expect(engine.state.current!.card.id, 'card-2');
        expect(engine.state.current!.scheduling, beforeLast);
        expect(engine.state.revealed, isTrue);
        expect(engine.state.busy, isFalse);
        expect(engine.state.undoCount, 1);
        expect(repository.undone.single.logId, 'log-2');
        expect(repository.undone.single.previousCard.id, 'card-2');
      },
    );

    test('отменяется только последняя запись, не более ранняя', () async {
      engine.start();
      await completeMainPass();
      expect(engine.state.undoCount, 2);

      expect(await engine.undo(), isTrue);

      expect(repository.undone, hasLength(1));
      expect(repository.undone.single.logId, 'log-2');
      expect(engine.state.undoCount, 1);
    });

    test('повторная оценка после Undo снова завершает сессию', () async {
      engine.start();
      await completeMainPass();
      await engine.undo();

      repository.previousCard = cards.last;
      expect(await engine.rate(Rating.easy), isTrue);

      expect(engine.state.isCompleted, isTrue);
      expect(engine.state.ratedCount, 2);
      expect(repository.ratings, hasLength(3));
      expect(repository.undone, hasLength(1));
    });

    test(
      'Undo последнего повторного шага после completed восстанавливает очередь',
      () async {
        final List<Card> single = <Card>[
          makeCard(id: 'repeat', deckId: 'deck-1', front: 'Повтор'),
        ];
        engine = ReviewSessionEngine(
          cards: single,
          scheduler: FsrsScheduler(),
          reviewRepository: repository,
          clock: now,
        )..start();
        repository.previousCard = single.single;
        engine.reveal();
        await engine.rate(Rating.again); // Learning: шаг 1
        final SchedulingCard learningSnapshot = repository.outcomes.single;
        advance(const Duration(minutes: 1));
        engine.refresh();
        engine.reveal();
        await engine.rate(Rating.easy); // Learning -> Review, сессия завершена
        expect(engine.state.isCompleted, isTrue);

        expect(await engine.undo(), isTrue);

        expect(engine.state.isCompleted, isFalse);
        expect(engine.state.phase, ReviewSessionPhase.repeats);
        expect(engine.state.current!.card.id, 'repeat');
        expect(engine.state.current!.scheduling, learningSnapshot);
        expect(engine.state.pendingRepeatCount, 1);
        expect(engine.state.repeatSteps, 0);
        expect(repository.undone.single.logId, 'log-2');
      },
    );

    test('ошибка БД при Undo из completed не меняет состояние', () async {
      engine.start();
      await completeMainPass();
      repository.undoError = StateError('нет связи');

      await expectLater(engine.undo(), throwsStateError);

      expect(engine.state.isCompleted, isTrue);
      expect(engine.state.undoCount, 2);
      expect(engine.state.busy, isFalse);
      expect(repository.undone, isEmpty);
    });

    test(
      'повторный Undo во время транзакции не отменяет вторую запись',
      () async {
        engine.start();
        await completeMainPass();
        final Completer<void> gate = Completer<void>();
        repository.undoGate = gate;

        final Future<bool> first = engine.undo();
        expect(engine.state.busy, isTrue);
        expect(await engine.undo(), isFalse);

        gate.complete();
        expect(await first, isTrue);
        expect(repository.undone, hasLength(1));
        expect(repository.undone.single.logId, 'log-2');
        expect(engine.state.isCompleted, isFalse);
      },
    );

    test(
      'dispose во время Undo после завершения не дёргает слушателей',
      () async {
        engine.start();
        await completeMainPass();
        final Completer<void> gate = Completer<void>();
        repository.undoGate = gate;

        final Future<bool> pending = engine.undo();
        var notifications = 0;
        engine.addListener(() => notifications++);
        engine.dispose();
        gate.complete();

        await expectLater(pending, completion(isTrue));
        expect(notifications, 0);
        expect(repository.undone, hasLength(1));
        expect(repository.undone.single.logId, 'log-2');
      },
    );
  });

  // F-08 (RM-06): «оценка без раскрытого ответа не принимается» — инвариант
  // самого движка, а не только экрана. `session_keyboard.dart` и экраны уже
  // называют движок последней линией защиты; тесты фиксируют это поведение,
  // чтобы новый вызывающий код не записал FSRS-оценку по невидимому ответу.
  group('F-08/RM-06: оценка до раскрытия ответа не принимается', () {
    test('rate до reveal возвращает false и не пишет в журнал', () async {
      engine.start();
      repository.previousCard = cards.first;

      final bool blocked = await engine.rate(Rating.good);

      expect(blocked, isFalse, reason: 'ответ не раскрыт — оценки нет');
      expect(repository.ratings, isEmpty, reason: 'журнал не тронут');
      expect(repository.cardIds, isEmpty);
      expect(engine.state.index, 0, reason: 'позиция не сдвинулась');
      expect(engine.state.current!.card.id, 'card-1');
      expect(engine.state.revealed, isFalse);
      expect(engine.state.busy, isFalse);
      expect(engine.state.undoCount, 0);

      // Нормальный сценарий: после раскрытия та же оценка принимается.
      engine.reveal();
      expect(await engine.rate(Rating.good), isTrue);
      expect(repository.ratings, <Rating>[Rating.good]);
      expect(engine.state.index, 1);
    });

    test('следующая карточка снова закрыта: нужен новый reveal', () async {
      engine.start();
      engine.reveal();
      repository.previousCard = cards.first;
      expect(await engine.rate(Rating.easy), isTrue);
      repository.previousCard = cards.last;

      expect(
        await engine.rate(Rating.easy),
        isFalse,
        reason: 'новая карточка предъявлена закрытой',
      );
      expect(repository.cardIds, <String>['card-1']);
      expect(engine.state.current!.card.id, 'card-2');
      expect(engine.state.revealed, isFalse);

      engine.reveal();
      expect(await engine.rate(Rating.easy), isTrue);
      expect(engine.state.isCompleted, isTrue);
    });

    test('в очереди повторов оценка тоже требует раскрытия', () async {
      final List<Card> single = <Card>[
        makeCard(id: 'repeat-gate', deckId: 'deck-1', front: 'Повтор'),
      ];
      engine = ReviewSessionEngine(
        cards: single,
        scheduler: FsrsScheduler(),
        reviewRepository: repository,
        clock: now,
      )..start();
      repository.previousCard = single.single;
      engine.reveal();
      expect(await engine.rate(Rating.again), isTrue); // Learning, +1 мин
      advance(const Duration(minutes: 1));
      engine.refresh();

      expect(engine.state.phase, ReviewSessionPhase.repeats);
      expect(
        engine.state.revealed,
        isFalse,
        reason: 'повтор предъявлен закрытым',
      );
      expect(await engine.rate(Rating.good), isFalse);
      expect(repository.ratings, hasLength(1));

      engine.reveal();
      expect(await engine.rate(Rating.good), isTrue);
      expect(repository.ratings, hasLength(2));
    });

    test(
      'после Undo ответ раскрыт — повторная оценка разрешена (ADR-008)',
      () async {
        engine.start();
        engine.reveal();
        repository.previousCard = cards.first;
        expect(await engine.rate(Rating.good), isTrue);
        expect(await engine.undo(), isTrue);
        expect(engine.state.revealed, isTrue, reason: 'ответ уже показывали');

        expect(
          await engine.rate(Rating.easy),
          isTrue,
          reason: 'повторный reveal не требуется',
        );
        expect(repository.ratings, <Rating>[Rating.good, Rating.easy]);
      },
    );
  });

  // P5 (ADR-088): порядок новой сессии перемешивается seed-ом, а повторный
  // `start()` (продолжение той же сессии) порядок не меняет.
  group('порядок новой сессии', () {
    List<String> orderOf(int? seed) {
      final ReviewSessionEngine fresh = ReviewSessionEngine(
        cards: cards,
        scheduler: FsrsScheduler(),
        reviewRepository: repository,
        clock: now,
        seed: seed,
      )..start();
      return fresh.state.items.map((ReviewSessionItem i) => i.card.id).toList();
    }

    test('без seed — базовый порядок ADR-008', () {
      expect(orderOf(null), <String>['card-1', 'card-2']);
    });

    test('тот же seed — тот же порядок (продолжение сессии)', () {
      expect(orderOf(11), orderOf(11));
    });

    test('новый seed — новый порядок (новая сессия)', () {
      // Две карточки дают лишь два порядка: проверяем, что хотя бы один из
      // двух seed-ов переворачивает базовый.
      final List<String> base = orderOf(null);
      final bool changed =
          orderOf(1).join(',') != base.join(',') ||
          orderOf(2).join(',') != base.join(',');
      expect(changed, isTrue, reason: 'перемешивание применяется к очереди');
    });

    test('prebuilt-план сохраняет порядок конструктора при любом seed', () {
      final List<Card> planCards = <Card>[cards[1], cards[0]];
      final ReviewSessionEngine prebuilt = ReviewSessionEngine(
        cards: planCards,
        scheduler: FsrsScheduler(),
        reviewRepository: repository,
        clock: now,
        prebuilt: true,
        seed: 5,
      )..start();
      expect(
        prebuilt.state.items.map((ReviewSessionItem i) => i.card.id),
        <String>['card-2', 'card-1'],
      );
    });
  });
}

/// Планировщик с журналом обращений: доказывает, что для недоступной карточки
/// Scheduler не вызывается вовсе (SM-001).
class _CountingScheduler implements Scheduler {
  final FsrsScheduler _delegate = FsrsScheduler();

  /// Id карточек, для которых запрошено применение оценки.
  final List<String> reviewedCardIds = <String>[];

  /// Сколько раз запрашивался прогноз интервалов.
  int previewCalls = 0;

  @override
  Map<Rating, Duration> previewIntervals(SchedulingCard card, {DateTime? now}) {
    previewCalls++;
    return _delegate.previewIntervals(card, now: now);
  }

  @override
  ReviewOutcome review(SchedulingCard card, Rating rating, {DateTime? now}) {
    reviewedCardIds.add(card.cardId);
    return _delegate.review(card, rating, now: now);
  }
}
