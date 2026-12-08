import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';

import 'package:tezo/data/db/app_database.dart';
import 'package:tezo/data/review/drift_leech_repository.dart';
import 'package:tezo/data/review/drift_practice_repository.dart';
import 'package:tezo/data/review/drift_review_repository.dart';
import 'package:tezo/data/db/epoch.dart';
import 'package:tezo/domain/review/review.dart';
import 'package:tezo/domain/scheduling/scheduler.dart';
import 'package:tezo/domain/session/leech_repository.dart';

import '../db/test_support.dart';

/// Характеризация счётчиков провалов для фильтра «Карточки с частыми ошибками»
/// (внутреннее имя leech; SPEC A6.7/A7.17, ADR-018, F-11/RM-13) — только Again,
/// все режимы, без окна дат, только свои колоды.
void main() {
  late AppDatabase db;
  late DriftLeechRepository repository;
  final DateTime now = DateTime.utc(2026, 11, 14, 12);

  setUp(() async {
    db = AppDatabase.inMemory();
    repository = DriftLeechRepository(db);
    await insertDeckRow(
      db,
      id: 'deck-1',
      name: 'Первая',
      createdAt: 0,
      updatedAt: 0,
    );
    await insertDeckRow(
      db,
      id: 'deck-2',
      name: 'Вторая',
      createdAt: 0,
      updatedAt: 0,
    );
    for (final String id in <String>['a', 'b', 'c', 'd']) {
      await insertCardRow(
        db,
        id: id,
        deckId: id == 'd' ? 'deck-2' : 'deck-1',
        front: 'Вопрос $id',
      );
    }
  });

  tearDown(() async {
    await db.close();
  });

  Future<void> addLog(
    String cardId,
    int rating, {
    required int index,
    String mode = 'classic',
    double? scheduledDays,
    DateTime? reviewedAt,
  }) async {
    await db
        .into(db.reviewLogs)
        .insert(
          ReviewLogsCompanion.insert(
            id: 'log-$cardId-$index',
            cardId: cardId,
            rating: rating,
            reviewedAt: toEpochMs(reviewedAt ?? now),
            mode: mode,
            scheduledDays: Value<double?>(scheduledDays),
            actualDays: const Value<double?>(null),
          ),
        );
  }

  test('считает только Again и только по своим колодам', () async {
    for (int index = 0; index < 8; index++) {
      await addLog('a', 1, index: index);
    }
    for (int index = 0; index < 7; index++) {
      await addLog('b', 1, index: index);
    }
    for (int index = 0; index < 3; index++) {
      await addLog('c', 3, index: index);
    }
    for (int index = 0; index < 10; index++) {
      await addLog('d', 1, index: index);
    }

    final Map<String, int> counts = await repository.failureCounts(
      deckIds: <String>['deck-1'],
    );

    expect(counts, <String, int>{'a': 8, 'b': 7});
    expect(counts.containsKey('c'), isFalse, reason: 'Good — не провал');
    expect(counts.containsKey('d'), isFalse, reason: 'другая колода');
  });

  test('несколько колод — счётчики всех', () async {
    await addLog('a', 1, index: 0);
    await addLog('d', 1, index: 0);
    await addLog('d', 1, index: 1);

    final Map<String, int> counts = await repository.failureCounts(
      deckIds: <String>['deck-1', 'deck-2'],
    );

    expect(counts, <String, int>{'a': 1, 'd': 2});
  });

  test('пустой список колод — пустая карта', () async {
    await addLog('a', 1, index: 0);

    expect(await repository.failureCounts(deckIds: <String>[]), isEmpty);
  });

  test('учитывает все режимы и не зависит от scheduled_days', () async {
    // F-11: criterion is rating = 1 only. Mode and FSRS-sign are irrelevant.
    await addLog('a', 1, index: 0, mode: 'classic', scheduledDays: 1);
    await addLog('a', 1, index: 1, mode: 'test', scheduledDays: 1);
    await addLog('a', 1, index: 2, mode: 'practice');
    await addLog('a', 1, index: 3, mode: 'feed', scheduledDays: 0);
    await addLog('a', 3, index: 4, mode: 'typing');

    final Map<String, int> counts = await repository.failureCounts(
      deckIds: <String>['deck-1'],
    );

    expect(
      counts['a'],
      4,
      reason: 'classic/test/practice/feed Again; Good не считается',
    );
  });

  test('запись старше 365 дней учитывается: у leech нет окна дат', () async {
    await addLog(
      'a',
      1,
      index: 0,
      reviewedAt: now.subtract(const Duration(days: 400)),
    );

    final Map<String, int> counts = await repository.failureCounts(
      deckIds: <String>['deck-1'],
    );

    expect(counts['a'], 1);
  });

  test('Undo тренировки убирает её вклад из leech', () async {
    final DriftPracticeRepository practice = DriftPracticeRepository(db);
    final String logId = await practice.recordPractice(
      cardId: 'a',
      rating: Rating.again,
      reviewedAt: now,
      mode: reviewModePractice,
    );

    expect(
      (await repository.failureCounts(deckIds: <String>['deck-1']))['a'],
      1,
    );

    await practice.undoPractice(logId, mode: reviewModePractice);

    expect(
      await repository.failureCounts(deckIds: <String>['deck-1']),
      isEmpty,
    );
  });

  test('Undo FSRS-оценки убирает её вклад из leech', () async {
    final DriftReviewRepository reviews = DriftReviewRepository(db);
    final FsrsScheduler scheduler = FsrsScheduler();
    final SchedulingCard outcome = scheduler
        .review(
          SchedulingCard.newCard(cardId: 'a', now: now),
          Rating.again,
          now: now,
        )
        .card;
    final ReviewUndo undo = await reviews.recordReview(
      cardId: 'a',
      rating: Rating.again,
      reviewedAt: now,
      outcome: outcome,
      mode: reviewModeClassic,
    );

    expect(
      (await repository.failureCounts(deckIds: <String>['deck-1']))['a'],
      1,
    );

    await reviews.undoReview(undo);

    expect(
      await repository.failureCounts(deckIds: <String>['deck-1']),
      isEmpty,
    );
  });

  test('порог пиявок — 8 провалов (A7.17)', () {
    expect(leechFailureThreshold, 8);
  });
}
