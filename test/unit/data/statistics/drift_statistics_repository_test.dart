import 'dart:convert';

import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';

import 'package:tezo/data/db/app_database.dart';
import 'package:tezo/data/db/epoch.dart';
import 'package:tezo/data/statistics/drift_statistics_repository.dart';
import 'package:tezo/domain/statistics/statistics.dart';

import '../db/test_support.dart';

void main() {
  late AppDatabase db;
  late DriftStatisticsRepository repository;
  final DateTime now = DateTime(2026, 11, 14, 12);
  final DateTime today = DateTime(2026, 11, 14);

  setUp(() {
    db = AppDatabase.inMemory();
    repository = DriftStatisticsRepository(db);
  });

  tearDown(() async {
    await db.close();
  });

  Future<void> insertReview({
    required String id,
    required String cardId,
    required int rating,
    required DateTime at,
    String mode = 'classic',
    double? scheduledDays = 1.0,
    double? actualDays,
  }) {
    return db
        .into(db.reviewLogs)
        .insert(
          ReviewLogsCompanion.insert(
            id: id,
            cardId: cardId,
            rating: rating,
            reviewedAt: toEpochMs(at),
            mode: mode,
            recognitionFlag: const Value<int>(0),
            scheduledDays: Value<double?>(scheduledDays),
            actualDays: Value<double?>(actualDays),
          ),
        );
  }

  /// Тренировочная запись без FSRS-планирования (`DriftPracticeRepository`):
  /// Practice, Retry, future-due Test/Typing/TrueFalse.
  Future<void> insertTraining({
    required String id,
    required String cardId,
    required int rating,
    required DateTime at,
    String mode = 'practice',
    double? actualDays,
  }) {
    return insertReview(
      id: id,
      cardId: cardId,
      rating: rating,
      at: at,
      mode: mode,
      scheduledDays: null,
      actualDays: actualDays,
    );
  }

  Future<void> insertGenerationJob({
    required String id,
    required DateTime at,
    int? tokensUsed,
  }) {
    return db
        .into(db.generationJobs)
        .insert(
          GenerationJobsCompanion.insert(
            id: id,
            status: 'done',
            createdAt: toEpochMs(at),
            tokensUsed: Value<int?>(tokensUsed),
          ),
        );
  }

  group('DriftStatisticsRepository — пустая БД', () {
    test('нулевой снимок без исключений', () async {
      final StatisticsSnapshot snapshot = await repository.load(now: now);
      expect(snapshot.isEmpty, isTrue);
      expect(snapshot.retention30, isNull);
      expect(snapshot.heatmap.length, 365);
      expect(snapshot.weakTopics, isEmpty);
      expect(await repository.tokensUsedSince(now), 0);
    });
  });

  group('DriftStatisticsRepository — данные', () {
    setUp(() async {
      await insertDeckRow(
        db,
        id: 'deck-1',
        name: 'Колода',
        createdAt: 0,
        updatedAt: 0,
      );
      await insertCardRow(
        db,
        id: 'card-math',
        deckId: 'deck-1',
        tagsJson: jsonEncode(<String>['математика', 'экзамен']),
        state: 'review',
        due: toEpochMs(DateTime(2026, 11, 16, 9)),
      );
      await insertCardRow(
        db,
        id: 'card-bio',
        deckId: 'deck-1',
        tagsJson: jsonEncode(<String>['биология']),
        state: 'review',
        due: toEpochMs(DateTime(2026, 11, 11, 9)),
      );
      await insertCardRow(db, id: 'card-new', deckId: 'deck-1', state: 'new');
      await insertCardRow(
        db,
        id: 'card-suspended',
        deckId: 'deck-1',
        state: 'review',
        due: toEpochMs(DateTime(2026, 11, 15, 9)),
        suspended: 1,
      );

      // Удержание за 30 дней: 3 из 4 вспомнены.
      await insertReview(id: 'r1', cardId: 'card-math', rating: 3, at: today);
      await insertReview(
        id: 'r2',
        cardId: 'card-math',
        rating: 1,
        at: DateTime(2026, 11, 13, 9),
      );
      await insertReview(
        id: 'r3',
        cardId: 'card-bio',
        rating: 4,
        at: DateTime(2026, 11, 12, 9),
      );
      await insertReview(
        id: 'r4',
        cardId: 'card-bio',
        rating: 2,
        at: DateTime(2026, 11, 10, 9),
      );
      // Старше окна года — не попадает никуда.
      await insertReview(
        id: 'r-old',
        cardId: 'card-math',
        rating: 1,
        at: DateTime(2025, 1, 1, 9),
      );
      // Слабые темы: 5+ повторов и >= 20 % ошибок.
      for (int index = 0; index < 4; index++) {
        await insertReview(
          id: 'r-bio-$index',
          cardId: 'card-bio',
          rating: index < 2 ? 1 : 3,
          at: DateTime(2026, 11, 9 - index, 9),
        );
      }

      await insertGenerationJob(
        id: 'job-1',
        at: now.subtract(const Duration(days: 2)),
        tokensUsed: 1200,
      );
      await insertGenerationJob(
        id: 'job-2',
        at: now.subtract(const Duration(days: 20)),
        tokensUsed: 5000,
      );
    });

    test('удержание, тепловая карта и прогноз', () async {
      final StatisticsSnapshot snapshot = await repository.load(now: now);

      expect(snapshot.totalReviewsYear, 8);
      expect(snapshot.reviews30, 8);
      expect(snapshot.remembered30, 5);
      expect(snapshot.retention30, closeTo(5 / 8, 1e-9));
      expect(snapshot.heatmap.last.count, 1);
      expect(snapshot.heatmap[363].count, 1);
      expect(snapshot.week.last.count, 1);

      expect(snapshot.forecast.length, 7);
      expect(snapshot.forecast[0].due, 1); // card-bio просрочена
      expect(snapshot.forecast[2].due, 1); // card-math today + 2
      expect(snapshot.forecast[1].due, 0); // suspended/new исключены
    });

    test('слабые темы считаются по карточкам и тегам', () async {
      final StatisticsSnapshot snapshot = await repository.load(now: now);
      expect(snapshot.weakTopics, isNotEmpty);
      final WeakTopic bio = snapshot.weakTopics.firstWhere(
        (WeakTopic topic) => topic.tag == 'биология',
      );
      expect(bio.reviews, 6);
      expect(bio.errors, 2);
      expect(bio.errorRate, closeTo(1 / 3, 1e-9));
    });

    test('токены за неделю — только окно since', () async {
      expect(
        await repository.tokensUsedSince(now.subtract(const Duration(days: 7))),
        1200,
      );
    });
  });

  group('DriftStatisticsRepository — устойчивость', () {
    test('битый tags_json не ломает загрузку и не даёт слабых тем', () async {
      await insertDeckRow(
        db,
        id: 'deck-1',
        name: 'Колода',
        createdAt: 0,
        updatedAt: 0,
      );
      await insertCardRow(
        db,
        id: 'card-1',
        deckId: 'deck-1',
        tagsJson: '{broken',
        state: 'review',
      );
      for (int index = 0; index < 5; index++) {
        await insertReview(
          id: 'review-$index',
          cardId: 'card-1',
          rating: 1,
          at: today,
        );
      }

      final StatisticsSnapshot snapshot = await repository.load(now: now);
      expect(snapshot.totalReviewsYear, 5);
      expect(snapshot.weakTopics, isEmpty);
    });

    test('пустой tags_json и теги-не-строки игнорируются', () async {
      await insertDeckRow(
        db,
        id: 'deck-1',
        name: 'Колода',
        createdAt: 0,
        updatedAt: 0,
      );
      await insertCardRow(
        db,
        id: 'card-1',
        deckId: 'deck-1',
        tagsJson: '[]',
        state: 'review',
      );
      await insertCardRow(
        db,
        id: 'card-2',
        deckId: 'deck-1',
        tagsJson: '["", 5, null, "ok"]',
        state: 'review',
      );
      for (int index = 0; index < 5; index++) {
        await insertReview(
          id: 'review-1-$index',
          cardId: 'card-1',
          rating: 1,
          at: today,
        );
        await insertReview(
          id: 'review-2-$index',
          cardId: 'card-2',
          rating: 1,
          at: today,
        );
      }

      final StatisticsSnapshot snapshot = await repository.load(now: now);
      expect(
        snapshot.weakTopics.map((WeakTopic topic) => topic.tag).toList(),
        <String>['ok'],
      );
    });
  });

  group('DriftStatisticsRepository — SM-006: FSRS и тренировка', () {
    setUp(() async {
      await insertDeckRow(
        db,
        id: 'deck-1',
        name: 'Колода',
        createdAt: 0,
        updatedAt: 0,
      );
      await insertCardRow(
        db,
        id: 'card-topic',
        deckId: 'deck-1',
        tagsJson: jsonEncode(<String>['тема']),
        state: 'review',
        due: toEpochMs(DateTime(2026, 11, 16, 9)),
      );
      await insertCardRow(
        db,
        id: 'card-plain',
        deckId: 'deck-1',
        tagsJson: '[]',
        state: 'review',
        due: toEpochMs(DateTime(2026, 11, 16, 9)),
      );
    });

    test(
      'тренировки Test/Typing/TrueFalse не попадают в FSRS-метрики',
      () async {
        // Настоящее событие Scheduler + тренировочные future-due записи тех же
        // режимов: mode не классификатор.
        await insertReview(
          id: 'fsrs-1',
          cardId: 'card-topic',
          rating: 1,
          at: today,
        );
        await insertTraining(
          id: 'train-test',
          cardId: 'card-topic',
          rating: 1,
          at: today,
          mode: 'test',
        );
        await insertTraining(
          id: 'train-typing',
          cardId: 'card-topic',
          rating: 1,
          at: today,
          mode: 'typing',
        );
        await insertTraining(
          id: 'train-true-false',
          cardId: 'card-topic',
          rating: 1,
          at: today,
          mode: 'true_false',
        );

        final StatisticsSnapshot snapshot = await repository.load(now: now);

        expect(snapshot.totalReviewsYear, 4, reason: 'активность — все записи');
        expect(snapshot.heatmap.last.count, 4);
        expect(snapshot.reviews30, 1, reason: 'только настоящее FSRS-событие');
        expect(snapshot.remembered30, 0);
        expect(snapshot.retention30, 0.0);
        expect(
          snapshot.weakTopics,
          isEmpty,
          reason: 'тренировочные Again не создают FSRS-слабость',
        );
      },
    );

    test('настоящие FSRS-события Test/Typing/TrueFalse учитываются', () async {
      await insertReview(
        id: 'fsrs-test',
        cardId: 'card-plain',
        rating: 3,
        at: today,
        mode: 'test',
      );
      await insertReview(
        id: 'fsrs-typing',
        cardId: 'card-plain',
        rating: 3,
        at: today,
        mode: 'typing',
      );
      await insertReview(
        id: 'fsrs-true-false',
        cardId: 'card-plain',
        rating: 1,
        at: today,
        mode: 'true_false',
      );

      final StatisticsSnapshot snapshot = await repository.load(now: now);

      expect(snapshot.reviews30, 3);
      expect(snapshot.remembered30, 2);
      expect(snapshot.retention30, closeTo(2 / 3, 1e-9));
      expect(snapshot.totalReviewsYear, 3);
    });

    test('историческое событие Ленты с scheduled_days остаётся FSRS', () async {
      await insertReview(
        id: 'fsrs-feed',
        cardId: 'card-plain',
        rating: 3,
        at: today,
        mode: 'feed',
        scheduledDays: 21,
      );

      final StatisticsSnapshot snapshot = await repository.load(now: now);

      expect(snapshot.reviews30, 1);
      expect(snapshot.retention30, 1.0);
      expect(snapshot.totalReviewsYear, 1);
    });

    test('Practice и Retry не меняют удержание и слабые темы', () async {
      // Пять настоящих FSRS-ошибок дают слабую тему 5/5.
      for (int index = 0; index < 5; index++) {
        await insertReview(
          id: 'fsrs-$index',
          cardId: 'card-topic',
          rating: 1,
          at: today.subtract(Duration(days: index)),
        );
      }
      // Practice и Retry (обе — строки PracticeRepository, mode=practice).
      await insertTraining(
        id: 'practice-good',
        cardId: 'card-topic',
        rating: 3,
        at: today,
      );
      await insertTraining(
        id: 'practice-again',
        cardId: 'card-topic',
        rating: 1,
        at: today,
      );
      await insertTraining(
        id: 'retry-again',
        cardId: 'card-topic',
        rating: 1,
        at: today,
      );
      await insertTraining(
        id: 'retry-good',
        cardId: 'card-topic',
        rating: 3,
        at: today.subtract(const Duration(days: 1)),
      );

      final StatisticsSnapshot snapshot = await repository.load(now: now);

      expect(snapshot.totalReviewsYear, 9);
      expect(snapshot.heatmap.last.count, 4);
      expect(snapshot.reviews30, 5);
      expect(snapshot.remembered30, 0);
      expect(snapshot.retention30, 0.0);
      final WeakTopic topic = snapshot.weakTopics.single;
      expect(topic.reviews, 5);
      expect(topic.errors, 5);
      expect(topic.errorRate, 1.0);
    });

    test('scheduled_days = 0 — настоящее FSRS-событие', () async {
      await insertReview(
        id: 'fsrs-now',
        cardId: 'card-plain',
        rating: 1,
        at: today,
        scheduledDays: 0,
      );
      await insertTraining(
        id: 'train-1',
        cardId: 'card-plain',
        rating: 3,
        at: today,
      );

      final StatisticsSnapshot snapshot = await repository.load(now: now);

      expect(snapshot.reviews30, 1);
      expect(snapshot.remembered30, 0);
      expect(snapshot.retention30, 0.0);
      expect(snapshot.totalReviewsYear, 2);
    });

    test(
      'scheduled_days NULL при actual_days не считается FSRS-событием',
      () async {
        await insertTraining(
          id: 'damaged-row',
          cardId: 'card-plain',
          rating: 3,
          at: today,
          actualDays: 10,
        );

        final StatisticsSnapshot snapshot = await repository.load(now: now);

        expect(snapshot.reviews30, 0);
        expect(snapshot.retention30, isNull);
        expect(snapshot.totalReviewsYear, 1);
        expect(snapshot.weakTopics, isEmpty);
      },
    );

    test('каждый шаг Learning/Relearning — отдельное FSRS-событие', () async {
      await insertReview(
        id: 'step-1',
        cardId: 'card-plain',
        rating: 3,
        at: today,
        scheduledDays: 1 / 144,
      );
      await insertReview(
        id: 'step-2',
        cardId: 'card-plain',
        rating: 3,
        at: today.add(const Duration(minutes: 10)),
        scheduledDays: 1 / 144,
      );

      final StatisticsSnapshot snapshot = await repository.load(now: now);

      expect(snapshot.reviews30, 2);
      expect(snapshot.remembered30, 2);
      expect(snapshot.retention30, 1.0);
      expect(snapshot.heatmap.last.count, 2);
    });

    test('смешанная история: FSRS по всем режимам и тренировки', () async {
      // FSRS: classic (Good), test (Good), feed (Good), typing (Again),
      // true_false (Again) — настоящие события Scheduler из разных режимов.
      await insertReview(
        id: 'm-classic',
        cardId: 'card-topic',
        rating: 3,
        at: today,
        mode: 'classic',
      );
      await insertReview(
        id: 'm-test',
        cardId: 'card-topic',
        rating: 3,
        at: today,
        mode: 'test',
      );
      await insertReview(
        id: 'm-feed',
        cardId: 'card-topic',
        rating: 3,
        at: today,
        mode: 'feed',
        scheduledDays: 21,
      );
      await insertReview(
        id: 'm-typing',
        cardId: 'card-topic',
        rating: 1,
        at: today,
        mode: 'typing',
      );
      await insertReview(
        id: 'm-true-false',
        cardId: 'card-topic',
        rating: 1,
        at: today,
        mode: 'true_false',
      );
      // Тренировки всех видов: practice, retry (practice), future-due Test,
      // Typing, TrueFalse.
      await insertTraining(
        id: 'm-practice',
        cardId: 'card-topic',
        rating: 1,
        at: today,
        mode: 'practice',
      );
      await insertTraining(
        id: 'm-retry',
        cardId: 'card-topic',
        rating: 1,
        at: today,
        mode: 'practice',
      );
      await insertTraining(
        id: 'm-train-test',
        cardId: 'card-topic',
        rating: 1,
        at: today,
        mode: 'test',
      );
      await insertTraining(
        id: 'm-train-typing',
        cardId: 'card-topic',
        rating: 1,
        at: today,
        mode: 'typing',
      );
      await insertTraining(
        id: 'm-train-true-false',
        cardId: 'card-topic',
        rating: 1,
        at: today,
        mode: 'true_false',
      );

      final StatisticsSnapshot snapshot = await repository.load(now: now);

      expect(snapshot.totalReviewsYear, 10);
      expect(snapshot.reviews30, 5);
      expect(snapshot.remembered30, 3);
      expect(snapshot.retention30, closeTo(3 / 5, 1e-9));
      final WeakTopic topic = snapshot.weakTopics.single;
      expect(topic.reviews, 5);
      expect(topic.errors, 2);
      expect(topic.errorRate, closeTo(2 / 5, 1e-9));
    });
  });
}
