import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' show Value;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';

import 'package:tezo/data/cards/drift_card_repository.dart';
import 'package:tezo/data/db/app_database.dart';
import 'package:tezo/data/review/drift_review_repository.dart';
import 'package:tezo/data/transfer/media_store.dart';
import 'package:tezo/domain/cards/card.dart';
import 'package:tezo/domain/cards/card_draft.dart';
import 'package:tezo/domain/cards/card_scheduling.dart';
import 'package:tezo/domain/review/review.dart';
import 'package:tezo/domain/review/review_queue.dart';
import 'package:tezo/domain/scheduling/scheduler.dart';
import 'package:tezo/ui/review/review_session_engine.dart';
import 'package:tezo/ui/state/app_providers.dart';

/// Красная фаза итерации 2: сквозной сценарий классической сессии на реальной
/// in-memory drift-БД и production-графе провайдеров (урок итерации 1: фикс
/// должен быть подтверждён на боевой проводке, а не только unit-тестами).
void main() {
  late AppDatabase db;
  late Directory mediaDirectory;
  late ProviderContainer container;
  final reviewTime = DateTime.utc(2026, 11, 13, 12);
  final createdTime = DateTime.utc(2026, 11, 13, 10);

  setUp(() {
    db = AppDatabase.inMemory();
    mediaDirectory = Directory.systemTemp.createTempSync('cardflow_review_');
    container = ProviderContainer(
      overrides: <Override>[
        appDatabaseProvider.overrideWithValue(db),
        mediaStoreProvider.overrideWithValue(MediaStore(mediaDirectory)),
      ],
    );
  });

  tearDown(() async {
    container.dispose();
    await db.close();
    if (mediaDirectory.existsSync()) {
      mediaDirectory.deleteSync(recursive: true);
    }
  });

  Future<void> seedDeck() async {
    await db
        .into(db.decks)
        .insert(
          DecksCompanion.insert(
            id: 'deck-1',
            name: 'Испанский',
            createdAt: createdTime.millisecondsSinceEpoch,
            updatedAt: createdTime.millisecondsSinceEpoch,
          ),
        );
  }

  test('граф провайдеров итерации 2: реальные реализации', () {
    expect(container.read(cardRepositoryProvider), isA<DriftCardRepository>());
    expect(
      container.read(reviewRepositoryProvider),
      isA<DriftReviewRepository>(),
    );
    expect(container.read(schedulerProvider), isA<FsrsScheduler>());
  });

  test('создание карточек → очередь → оценка → undo на реальной БД', () async {
    await seedDeck();
    final cardRepository = container.read(cardRepositoryProvider);
    final reviewRepository = container.read(reviewRepositoryProvider);
    final scheduler = container.read(schedulerProvider);

    final first = (await cardRepository.createCards(
      deckId: 'deck-1',
      draft: const CardDraft(
        front: '¿Cómo estás?',
        back: 'Как дела?',
        tags: <String>['приветствие'],
      ),
      now: createdTime,
    )).single;
    final second = (await cardRepository.createCards(
      deckId: 'deck-1',
      draft: const CardDraft(front: 'Глагол ser', back: 'быть'),
      now: createdTime.add(const Duration(minutes: 1)),
    )).single;

    // Вторую карточку делаем просроченной (состояние review, как после
    // прошлых повторений): fsrs_json + due согласованы.
    final seededReview = SchedulingCard(
      cardId: second.id,
      state: CardState.review,
      stability: 10,
      difficulty: 5,
      due: reviewTime.subtract(const Duration(hours: 1)),
      lastReview: reviewTime.subtract(const Duration(days: 10)),
    );
    await (db.update(db.cards)..where((t) => t.id.equals(second.id))).write(
      CardsCompanion(
        state: Value(seededReview.state.wireName),
        fsrsJson: Value(jsonEncode(seededReview.toJson())),
        due: Value(seededReview.due.millisecondsSinceEpoch),
      ),
    );

    final cards = await cardRepository.cardsByDeck('deck-1');
    expect(cards, hasLength(2));
    final queue = ReviewQueue.build(cards, now: reviewTime);
    expect(queue.map((Card card) => card.id), <String>[
      second.id,
      first.id,
    ], reason: 'сначала просроченная, затем новая (ADR-008)');

    final target = queue.first;
    final before = cards.singleWhere((Card card) => card.id == target.id);
    final scheduling = CardSchedulingMapper.toSchedulingCard(
      target,
      now: reviewTime,
    );
    final outcome = scheduler
        .review(scheduling, Rating.good, now: reviewTime)
        .card;
    final undo = await reviewRepository.recordReview(
      cardId: target.id,
      rating: Rating.good,
      reviewedAt: reviewTime,
      outcome: outcome,
      mode: reviewModeClassic,
      elapsed: const Duration(seconds: 4),
    );

    final logRows = await db.select(db.reviewLogs).get();
    expect(logRows, hasLength(1));
    expect(logRows.single.cardId, target.id);
    expect(logRows.single.rating, 3);
    expect(logRows.single.mode, reviewModeClassic);
    expect(logRows.single.elapsedMs, 4000);

    final updated = (await cardRepository.cardById(target.id))!;
    expect(updated.state.wireName, outcome.state.wireName);
    expect(updated.due, outcome.due);
    expect(updated.fsrsJson, isNotNull);

    await reviewRepository.undoReview(undo);
    expect(await db.select(db.reviewLogs).get(), isEmpty);
    final restored = (await cardRepository.cardById(target.id))!;
    expect(restored.state, before.state);
    expect(restored.due, before.due);
    expect(restored.fsrsJson, before.fsrsJson);
  });

  test(
    'H1: оценка → export → import → сессия импортированной колоды работает',
    () async {
      await seedDeck();
      final cardRepository = container.read(cardRepositoryProvider);
      final reviewRepository = container.read(reviewRepositoryProvider);
      final scheduler = container.read(schedulerProvider);
      final transfer = container.read(deckTransferServiceProvider);

      final card = (await cardRepository.createCards(
        deckId: 'deck-1',
        draft: const CardDraft(front: 'Вопрос', back: 'Ответ'),
        now: createdTime,
      )).single;
      final scheduling = CardSchedulingMapper.toSchedulingCard(
        card,
        now: reviewTime,
      );
      await reviewRepository.recordReview(
        cardId: card.id,
        rating: Rating.good,
        reviewedAt: reviewTime,
        outcome: scheduler
            .review(scheduling, Rating.good, now: reviewTime)
            .card,
        mode: reviewModeClassic,
      );

      final bytes = await transfer.exportDeckZip('deck-1');
      final imported = await transfer.importZip(bytes);

      final importedCards = await cardRepository.cardsByDeck(imported.deckId);
      expect(importedCards, hasLength(1));
      final importedCard = importedCards.single;
      expect(importedCard.id, isNot(card.id));
      final importedScheduling = CardSchedulingMapper.toSchedulingCard(
        importedCard,
        now: reviewTime.add(const Duration(days: 1)),
      );
      expect(
        importedScheduling.cardId,
        importedCard.id,
        reason: 'fsrs_json перепривязан к новому id (H1 ревью)',
      );

      // Сессия на импортированной колоде: карточка due (learning через 10 мин)
      // при часах на сутки позже — очередь берёт её, движок стартует и пишет.
      final later = reviewTime.add(const Duration(days: 1));
      final importedCardsLater = await cardRepository.cardsByDeck(
        imported.deckId,
      );
      final queue = ReviewQueue.build(importedCardsLater, now: later);
      expect(queue.map((Card item) => item.id), <String>[importedCard.id]);

      final engine = ReviewSessionEngine(
        cards: importedCardsLater,
        scheduler: scheduler,
        reviewRepository: reviewRepository,
        clock: () => later,
      );
      engine.start();
      expect(engine.state.total, 1);
      engine.reveal();
      expect(await engine.rate(Rating.good), isTrue);
      expect(await db.select(db.reviewLogs).get(), hasLength(2));
    },
  );

  group('SM-007: динамическая очередь Learning/Relearning на реальной БД', () {
    late DateTime fakeNow;

    Future<Card> seedNewCard({String id = 'learning-card'}) async {
      final cardRepository = container.read(cardRepositoryProvider);
      final Card card = (await cardRepository.createCards(
        deckId: 'deck-1',
        draft: CardDraft(front: 'Вопрос $id', back: 'Ответ $id'),
        now: createdTime,
      )).single;
      return card;
    }

    Future<ReviewSessionEngine> startEngine(List<Card> cards) async {
      final engine = ReviewSessionEngine(
        cards: cards,
        scheduler: container.read(schedulerProvider),
        reviewRepository: container.read(reviewRepositoryProvider),
        clock: () => fakeNow,
      )..start();
      addTearDown(engine.dispose);
      return engine;
    }

    setUp(() {
      fakeNow = reviewTime;
    });

    test(
      'Learning создаёт FSRS-запись и актуальный снимок расписания',
      () async {
        await seedDeck();
        await seedNewCard();
        final cardRepository = container.read(cardRepositoryProvider);
        final List<Card> cards = await cardRepository.cardsByDeck('deck-1');
        final engine = await startEngine(cards);

        engine.reveal();
        expect(await engine.rate(Rating.again), isTrue);

        final rows = await db.select(db.reviewLogs).get();
        expect(rows, hasLength(1));
        expect(rows.single.mode, reviewModeClassic);
        expect(rows.single.scheduledDays, isNotNull);
        final Card updated = (await cardRepository.cardById(cards.single.id))!;
        final SchedulingCard snapshot = engine.state.repeats.single.scheduling;
        expect(updated.state, CardState.learning);
        expect(
          jsonDecode(updated.fsrsJson!) as Map<String, dynamic>,
          snapshot.toJson(),
          reason: 'fsrs_json в БД совпадает со снимком движка',
        );
        expect(updated.due, snapshot.due);
        expect(engine.state.phase, ReviewSessionPhase.waiting);
      },
    );

    test('повторный шаг — отдельная FSRS-запись и новый снимок', () async {
      await seedDeck();
      await seedNewCard();
      final cardRepository = container.read(cardRepositoryProvider);
      final List<Card> cards = await cardRepository.cardsByDeck('deck-1');
      final engine = await startEngine(cards);
      engine.reveal();
      await engine.rate(Rating.again);
      final SchedulingCard first = engine.state.repeats.single.scheduling;
      expect(engine.state.nextDueAt, first.due);

      fakeNow = first.due;
      engine.refresh();
      expect(engine.state.current!.scheduling, first);
      engine.reveal();
      expect(await engine.rate(Rating.good), isTrue);

      final rows = await db.select(db.reviewLogs).get();
      expect(rows, hasLength(2));
      expect(rows.every((row) => row.scheduledDays != null), isTrue);
      final Card updated = (await cardRepository.cardById(cards.single.id))!;
      final SchedulingCard second = engine.state.repeats.single.scheduling;
      expect(second, isNot(first));
      expect(
        jsonDecode(updated.fsrsJson!) as Map<String, dynamic>,
        second.toJson(),
      );
      expect(engine.state.repeatSteps, 1);
    });

    test('Undo повторного шага отменяет именно последнюю запись', () async {
      await seedDeck();
      await seedNewCard();
      final cardRepository = container.read(cardRepositoryProvider);
      final List<Card> cards = await cardRepository.cardsByDeck('deck-1');
      final engine = await startEngine(cards);
      engine.reveal();
      await engine.rate(Rating.again);
      final SchedulingCard first = engine.state.repeats.single.scheduling;
      fakeNow = first.due;
      engine.refresh();
      engine.reveal();
      await engine.rate(Rating.good);

      expect(await engine.undo(), isTrue);

      final rows = await db.select(db.reviewLogs).get();
      expect(rows, hasLength(1), reason: 'отменена только последняя запись');
      final Card restored = (await cardRepository.cardById(cards.single.id))!;
      expect(
        jsonDecode(restored.fsrsJson!) as Map<String, dynamic>,
        first.toJson(),
        reason: 'расписание восстановлено на состояние до повторной оценки',
      );
      expect(engine.state.repeats.single.scheduling, first);
      expect(engine.state.repeatSteps, 0);
    });

    test('Undo первого шага восстанавливает исходное расписание', () async {
      await seedDeck();
      final Card seeded = await seedNewCard();
      final cardRepository = container.read(cardRepositoryProvider);
      final List<Card> cards = await cardRepository.cardsByDeck('deck-1');
      final engine = await startEngine(cards);
      engine.reveal();
      await engine.rate(Rating.again);

      expect(await engine.undo(), isTrue);

      expect(await db.select(db.reviewLogs).get(), isEmpty);
      final Card restored = (await cardRepository.cardById(seeded.id))!;
      expect(restored.state, seeded.state);
      expect(restored.due, seeded.due);
      expect(restored.fsrsJson, seeded.fsrsJson);
      expect(engine.state.phase, ReviewSessionPhase.main);
    });

    test('ожидание не пишет review log и не меняет due', () async {
      await seedDeck();
      await seedNewCard();
      final cardRepository = container.read(cardRepositoryProvider);
      final List<Card> cards = await cardRepository.cardsByDeck('deck-1');
      final engine = await startEngine(cards);
      engine.reveal();
      await engine.rate(Rating.again);
      final DateTime due = engine.state.nextDueAt!;

      fakeNow = due.subtract(const Duration(seconds: 1));
      engine.refresh();
      expect(engine.state.phase, ReviewSessionPhase.waiting);
      fakeNow = due.subtract(const Duration(milliseconds: 500));
      engine.refresh();

      expect(await db.select(db.reviewLogs).get(), hasLength(1));
      final Card current = (await cardRepository.cardById(cards.single.id))!;
      expect(current.due, due, reason: 'ожидание не меняет расписание');
    });

    test('переход в Review удаляет pending-элемент', () async {
      await seedDeck();
      await seedNewCard();
      final cardRepository = container.read(cardRepositoryProvider);
      final List<Card> cards = await cardRepository.cardsByDeck('deck-1');
      final engine = await startEngine(cards);

      engine.reveal();
      expect(await engine.rate(Rating.easy), isTrue);

      expect(engine.state.phase, ReviewSessionPhase.completed);
      expect(engine.state.pendingRepeatCount, 0);
      expect(await db.select(db.reviewLogs).get(), hasLength(1));
      final Card updated = (await cardRepository.cardById(cards.single.id))!;
      expect(updated.state, CardState.review);
    });

    test(
      'досрочное завершение не меняет расписание ожидающих карточек',
      () async {
        await seedDeck();
        await seedNewCard(id: 'a');
        await seedNewCard(id: 'b');
        final cardRepository = container.read(cardRepositoryProvider);
        final List<Card> cards = await cardRepository.cardsByDeck('deck-1');
        final engine = await startEngine(cards);
        engine.reveal();
        await engine.rate(Rating.again);
        engine.reveal();
        await engine.rate(Rating.again);
        expect(engine.state.phase, ReviewSessionPhase.waiting);
        final Map<String, DateTime> dues = <String, DateTime>{
          for (final Card card in await cardRepository.cardsByDeck('deck-1'))
            card.id: card.due!,
        };

        // Пользователь завершает сессию: экран уходит, движок больше не
        // вызывается; расписание ожидающих карточек остаётся в БД.
        fakeNow = fakeNow.add(const Duration(hours: 1));

        final List<Card> after = await cardRepository.cardsByDeck('deck-1');
        expect(<String, DateTime>{
          for (final Card card in after) card.id: card.due!,
        }, dues);
        expect(await db.select(db.reviewLogs).get(), hasLength(2));
      },
    );
  });
}
