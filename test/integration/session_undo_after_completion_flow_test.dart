import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';

import 'package:tezo/data/db/app_database.dart';
import 'package:tezo/data/db/epoch.dart';
import 'package:tezo/data/transfer/media_store.dart';
import 'package:tezo/domain/cards/card.dart';
import 'package:tezo/domain/cards/card_draft.dart';
import 'package:tezo/domain/cards/card_scheduling.dart';
import 'package:tezo/domain/review/daily_limits.dart';
import 'package:tezo/domain/review/review.dart';
import 'package:tezo/domain/review/review_repository.dart';
import 'package:tezo/domain/scheduling/rating.dart';
import 'package:tezo/domain/scheduling/scheduling_card.dart';
import 'package:tezo/ui/review/practice_session_engine.dart';
import 'package:tezo/ui/review/review_session_engine.dart';
import 'package:tezo/ui/state/app_providers.dart';

/// SM-013 на **реальной drift-БД** и production-графе провайдеров:
/// отмена последней оценки после завершения Classic/Practice.
///
/// Проверяется точность отмены (именно последняя строка журнала), сохранность
/// более ранних записей, восстановление `fsrs_json`/`due`/`state` карточки,
/// пересчёт дневного расхода (только настоящие FSRS-события) и отсутствие
/// побочных эффектов тренировки на расписание.
void main() {
  late AppDatabase db;
  late Directory mediaDirectory;
  late ProviderContainer container;

  /// Полдень локального дня — «сегодня» не зависит от часа прогона.
  final DateTime now = DateTime(2026, 12, 6, 12);
  final DateTime created = now.subtract(const Duration(days: 30));
  late DateTime clockNow;

  setUp(() {
    clockNow = now;
    db = AppDatabase.inMemory();
    mediaDirectory = Directory.systemTemp.createTempSync('cardflow_sm013_');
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
            createdAt: created.millisecondsSinceEpoch,
            updatedAt: created.millisecondsSinceEpoch,
          ),
        );
  }

  Future<Card> seedCard({
    required String front,
    Duration createdOffset = Duration.zero,
  }) async {
    return (await container
            .read(cardRepositoryProvider)
            .createCards(
              deckId: 'deck-1',
              draft: CardDraft(front: front, back: 'Ответ $front'),
              now: created.add(createdOffset),
            ))
        .single;
  }

  Future<List<Card>> deckCards() =>
      container.read(cardRepositoryProvider).cardsByDeck('deck-1');

  Future<CardRow> cardRow(String id) =>
      (db.select(db.cards)..where((table) => table.id.equals(id))).getSingle();

  Future<DailyReviewUsage> usageNow() =>
      container.read(dailyUsageRepositoryProvider).usageOnDay(now);

  Future<List<ReviewLogRow>> logs() => db.select(db.reviewLogs).get();

  ReviewSessionEngine startClassic(List<Card> cards) {
    final ReviewSessionEngine engine = ReviewSessionEngine(
      cards: cards,
      scheduler: container.read(schedulerProvider),
      reviewRepository: container.read(reviewRepositoryProvider),
      clock: () => clockNow,
    )..start();
    addTearDown(engine.dispose);
    return engine;
  }

  PracticeSessionEngine startPractice(List<Card> cards) {
    final PracticeSessionEngine engine = PracticeSessionEngine(
      cards: cards,
      practiceRepository: container.read(practiceRepositoryProvider),
      clock: () => clockNow,
    )..start();
    addTearDown(engine.dispose);
    return engine;
  }

  group('Classic', () {
    test('Undo после completion отменяет последнюю FSRS-запись и восстанавливает поля', () async {
      await seedDeck();
      final Card first = await seedCard(front: 'Первый');
      final Card second = await seedCard(
        front: 'Второй',
        createdOffset: const Duration(minutes: 1),
      );
      final List<Card> cards = await deckCards();
      final ReviewSessionEngine engine = startClassic(cards);
      final CardRow secondBefore = await cardRow(second.id);
      final CardRow firstBefore = await cardRow(first.id);

      engine.reveal();
      expect(await engine.rate(Rating.easy), isTrue);
      engine.reveal();
      expect(await engine.rate(Rating.easy), isTrue);
      expect(engine.state.isCompleted, isTrue);
      expect(await logs(), hasLength(2));
      final CardRow secondAfterRating = await cardRow(second.id);
      expect(secondAfterRating.fsrsJson, isNot(secondBefore.fsrsJson));

      expect(await engine.undo(), isTrue);

      final List<ReviewLogRow> rows = await logs();
      expect(rows, hasLength(1));
      expect(
        rows.single.cardId,
        first.id,
        reason: 'отменена именно последняя запись второй карточки',
      );
      final CardRow secondRestored = await cardRow(second.id);
      expect(secondRestored.fsrsJson, secondBefore.fsrsJson);
      expect(secondRestored.due, secondBefore.due);
      expect(secondRestored.state, secondBefore.state);
      expect(secondRestored.updatedAt, secondBefore.updatedAt);
      // Первая карточка не затронута отменой второй оценки.
      final CardRow firstAfterUndo = await cardRow(first.id);
      expect(firstAfterUndo.fsrsJson, isNot(firstBefore.fsrsJson));

      expect(engine.state.isCompleted, isFalse);
      expect(engine.state.current!.card.id, second.id);
      expect(
        engine.state.current!.scheduling,
        CardSchedulingMapper.toSchedulingCard(
          (await container.read(cardRepositoryProvider).cardById(second.id))!,
          now: clockNow,
        ),
      );

      // Удалённая запись больше не расходует дневной лимит.
      expect(
        await usageNow(),
        const DailyReviewUsage(newCards: 1),
        reason: 'осталась только запись первой карточки',
      );
      expect(
        RemainingReviewLimits.of(
          newLimit: 2,
          reviewLimit: 2,
          usage: await usageNow(),
        ),
        const RemainingReviewLimits(newCards: 1, reviews: 2),
      );

      // Повторная оценка создаёт одну новую корректную запись.
      engine.reveal();
      expect(await engine.rate(Rating.easy), isTrue);
      expect(engine.state.isCompleted, isTrue);
      final List<ReviewLogRow> afterReRate = await logs();
      expect(afterReRate, hasLength(2));
      expect(afterReRate.where((row) => row.cardId == second.id), hasLength(1));
      expect((await cardRow(second.id)).fsrsJson, isNotNull);
      expect(
        await usageNow(),
        const DailyReviewUsage(newCards: 2),
        reason: 'повторная запись учитывается ровно один раз',
      );
    });

    test(
      'Undo последнего повторного шага сохраняет более раннюю FSRS-запись',
      () async {
        await seedDeck();
        final Card card = await seedCard(front: 'Повтор');
        final CardRow before = await cardRow(card.id);
        final ReviewSessionEngine engine = startClassic(await deckCards());

        engine.reveal();
        expect(await engine.rate(Rating.again), isTrue);
        final List<ReviewLogRow> firstStep = await logs();
        expect(firstStep, hasLength(1));
        final SchedulingCard learningSnapshot =
            engine.state.repeats.single.scheduling;

        clockNow = engine.state.nextDueAt!;
        engine.refresh();
        engine.reveal();
        expect(await engine.rate(Rating.easy), isTrue);
        expect(engine.state.isCompleted, isTrue);
        expect(await logs(), hasLength(2));

        expect(await engine.undo(), isTrue);

        final List<ReviewLogRow> rows = await logs();
        expect(rows, hasLength(1), reason: 'ранняя запись сохранена');
        expect(rows.single.id, firstStep.single.id);
        final CardRow restored = await cardRow(card.id);
        expect(
          jsonDecode(restored.fsrsJson!) as Map<String, dynamic>,
          learningSnapshot.toJson(),
        );
        expect(restored.due, toEpochMs(learningSnapshot.due));
        expect(restored.state, CardState.learning.wireName);
        expect(restored.fsrsJson, isNot(before.fsrsJson));
        expect(engine.state.isCompleted, isFalse);
        expect(engine.state.phase, ReviewSessionPhase.repeats);
        expect(engine.state.current!.scheduling, learningSnapshot);
      },
    );

    test(
      'ошибка БД при Undo из completion не оставляет частичное состояние',
      () async {
        await seedDeck();
        final Card first = await seedCard(front: 'Первый');
        final Card second = await seedCard(
          front: 'Второй',
          createdOffset: const Duration(minutes: 1),
        );
        final ReviewRepository real = container.read(reviewRepositoryProvider);
        final ReviewSessionEngine engine = ReviewSessionEngine(
          cards: await deckCards(),
          scheduler: container.read(schedulerProvider),
          reviewRepository: _FailingUndoRepository(real),
          clock: () => clockNow,
        )..start();
        addTearDown(engine.dispose);
        engine.reveal();
        await engine.rate(Rating.easy);
        engine.reveal();
        await engine.rate(Rating.easy);
        final CardRow secondRated = await cardRow(second.id);
        final List<String> logIds = (await logs())
            .map((row) => row.id)
            .toList();
        expect(logIds, hasLength(2));

        await expectLater(engine.undo(), throwsStateError);

        expect(engine.state.isCompleted, isTrue);
        expect(engine.state.undoCount, 2);
        expect(engine.state.busy, isFalse);
        expect(
          (await logs()).map((row) => row.id),
          logIds,
          reason: 'транзакция не удалила запись без восстановления карточки',
        );
        expect((await cardRow(second.id)).fsrsJson, secondRated.fsrsJson);
        expect((await cardRow(first.id)).fsrsJson, isNotNull);
      },
    );
  });

  group('Practice', () {
    test('Undo после completion удаляет только последнюю тренировочную запись, FSRS не меняется', () async {
      await seedDeck();
      final Card first = await seedCard(front: 'Первый');
      final Card second = await seedCard(
        front: 'Второй',
        createdOffset: const Duration(minutes: 1),
      );
      // Более ранняя попытка той же карточки: отмена не должна её задеть.
      await db
          .into(db.reviewLogs)
          .insert(
            ReviewLogsCompanion.insert(
              id: 'old-practice-log',
              cardId: first.id,
              rating: Rating.hard.value,
              reviewedAt: toEpochMs(now.subtract(const Duration(days: 1))),
              mode: reviewModePractice,
            ),
          );
      final CardRow firstBefore = await cardRow(first.id);
      final CardRow secondBefore = await cardRow(second.id);
      final PracticeSessionEngine engine = startPractice(await deckCards());

      engine.reveal();
      expect(await engine.rate(Rating.good), isTrue);
      engine.reveal();
      expect(await engine.rate(Rating.easy), isTrue);
      expect(engine.state.isCompleted, isTrue);
      final List<ReviewLogRow> practiceLogs = (await logs())
          .where((row) => row.mode == reviewModePractice)
          .toList();
      expect(practiceLogs, hasLength(3));
      expect(
        practiceLogs.where((row) => row.cardId == second.id),
        hasLength(1),
      );

      expect(await engine.undo(), isTrue);

      final List<ReviewLogRow> afterUndo = (await logs())
          .where((row) => row.mode == reviewModePractice)
          .toList();
      expect(afterUndo, hasLength(2));
      expect(
        afterUndo.map((row) => row.id),
        containsAll(<String>['old-practice-log']),
        reason: 'более ранняя попытка сохранена',
      );
      expect(
        afterUndo.where((row) => row.cardId == second.id),
        isEmpty,
        reason: 'удалена последняя запись второй карточки',
      );
      expect(afterUndo.where((row) => row.cardId == first.id), hasLength(2));
      // FSRS-поля не менялись ни до, ни после отмены.
      final CardRow firstAfter = await cardRow(first.id);
      final CardRow secondAfter = await cardRow(second.id);
      expect(firstAfter.fsrsJson, firstBefore.fsrsJson);
      expect(firstAfter.due, firstBefore.due);
      expect(firstAfter.state, firstBefore.state);
      expect(firstAfter.updatedAt, firstBefore.updatedAt);
      expect(secondAfter.fsrsJson, secondBefore.fsrsJson);
      expect(secondAfter.due, secondBefore.due);
      expect(secondAfter.state, secondBefore.state);
      expect(secondAfter.updatedAt, secondBefore.updatedAt);

      // Тренировка не расходует дневной FSRS-лимит ни до, ни после отмены.
      expect(await usageNow(), DailyReviewUsage.empty);
      expect(
        RemainingReviewLimits.of(
          newLimit: 1,
          reviewLimit: 1,
          usage: await usageNow(),
        ),
        const RemainingReviewLimits(newCards: 1, reviews: 1),
      );

      expect(engine.state.isCompleted, isFalse);
      expect(engine.state.index, 1);
      expect(engine.state.current!.id, second.id);
      expect(engine.state.revealed, isTrue);

      // Повторный ответ создаёт ровно одну новую тренировочную запись.
      engine.reveal();
      expect(await engine.rate(Rating.easy), isTrue);
      final List<ReviewLogRow> afterReRate = (await logs())
          .where((row) => row.mode == reviewModePractice)
          .toList();
      expect(afterReRate, hasLength(3));
      expect(afterReRate.where((row) => row.cardId == second.id), hasLength(1));
      expect(await usageNow(), DailyReviewUsage.empty);
      expect((await cardRow(second.id)).fsrsJson, secondBefore.fsrsJson);
    });

    test('Undo тренировки не удаляет настоящие FSRS-записи', () async {
      await seedDeck();
      final Card card = await seedCard(front: 'Карточка');
      final ReviewSessionEngine classic = startClassic(await deckCards());
      classic.reveal();
      expect(await classic.rate(Rating.easy), isTrue);
      expect((await logs()).single.mode, reviewModeClassic);

      final PracticeSessionEngine practice = startPractice(await deckCards());
      practice.reveal();
      expect(await practice.rate(Rating.again), isTrue);
      expect(await practice.undo(), isTrue);

      final List<ReviewLogRow> rows = await logs();
      expect(rows, hasLength(1));
      expect(rows.single.mode, reviewModeClassic);
      expect(rows.single.cardId, card.id);
      expect(
        await usageNow(),
        const DailyReviewUsage(newCards: 1),
        reason: 'отменённая тренировка не влияла на FSRS-расход',
      );
    });
  });
}

/// Обёртка, имитирующая недоступную БД на этапе компенсации: запись проходит
/// настоящим репозиторием, отмена падает до какой-либо мутации.
class _FailingUndoRepository implements ReviewRepository {
  _FailingUndoRepository(this._delegate);

  final ReviewRepository _delegate;

  @override
  Future<ReviewUndo> recordReview({
    required String cardId,
    required Rating rating,
    required DateTime reviewedAt,
    required SchedulingCard outcome,
    required String mode,
    Duration? elapsed,
  }) => _delegate.recordReview(
    cardId: cardId,
    rating: rating,
    reviewedAt: reviewedAt,
    outcome: outcome,
    mode: mode,
    elapsed: elapsed,
  );

  @override
  Future<void> undoReview(ReviewUndo undo) async {
    throw StateError('БД недоступна');
  }
}
