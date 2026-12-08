// SM-006: статистика на production-проводке и реальной drift-БД.
//
// Проверяется не SQL-строка, а фактический результат агрегации после записей
// настоящими writer'ами (`DriftReviewRepository`/`DriftPracticeRepository` и
// `StudySessionController` на production-графе): FSRS-метрики (удержание,
// слабые темы) видят только события Scheduler, а общая учебная активность
// (карта, неделя, счётчик года) — все записи, как зафиксировано ADR-025.
import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' show OrderingTerm;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';

import 'package:tezo/data/db/app_database.dart';
import 'package:tezo/data/db/epoch.dart';
import 'package:tezo/data/decks/drift_deck_repository.dart';
import 'package:tezo/data/review/drift_practice_repository.dart';
import 'package:tezo/data/review/drift_review_repository.dart';
import 'package:tezo/data/transfer/media_store.dart';
import 'package:tezo/domain/cards/card.dart';
import 'package:tezo/domain/decks/deck_summary.dart';
import 'package:tezo/domain/review/review.dart';
import 'package:tezo/domain/scheduling/scheduler.dart';
import 'package:tezo/domain/statistics/statistics.dart';
import 'package:tezo/domain/study/study_mode.dart';
import 'package:tezo/ui/state/app_providers.dart';
import 'package:tezo/ui/study/study_session_controller.dart';

import '../unit/data/db/test_support.dart';

void main() {
  late AppDatabase db;
  late ProviderContainer container;
  late DriftReviewRepository reviews;
  late DriftPracticeRepository practice;
  late FsrsScheduler scheduler;
  late DateTime now;
  late Directory mediaDirectory;

  setUp(() {
    db = AppDatabase.inMemory();
    mediaDirectory = Directory.systemTemp.createTempSync('cardflow_stats_');
    container = ProviderContainer(
      overrides: <Override>[
        appDatabaseProvider.overrideWithValue(db),
        mediaStoreProvider.overrideWithValue(MediaStore(mediaDirectory)),
      ],
    );
    reviews = DriftReviewRepository(db);
    practice = DriftPracticeRepository(db);
    scheduler = FsrsScheduler();
    now = DateTime.now();
  });

  tearDown(() async {
    container.dispose();
    await db.close();
    if (mediaDirectory.existsSync()) {
      mediaDirectory.deleteSync(recursive: true);
    }
  });

  Future<void> seedDeck() => insertDeckRow(
    db,
    id: 'deck-1',
    name: 'Колода',
    createdAt: 0,
    updatedAt: 0,
  );

  Future<void> seedCard(
    String id, {
    List<String> tags = const <String>[],
    String state = 'new',
    int? due,
    String? fsrsJson,
  }) => insertCardRow(
    db,
    id: id,
    deckId: 'deck-1',
    tagsJson: jsonEncode(tags),
    state: state,
    due: due,
    fsrsJson: fsrsJson,
  );

  Future<CardRow> cardRow(String id) =>
      (db.select(db.cards)..where((table) => table.id.equals(id))).getSingle();

  /// Настоящее FSRS-событие через production-writer с реальным Scheduler.
  Future<SchedulingCard> writeFsrs({
    required String cardId,
    required Rating rating,
    required DateTime at,
    required String mode,
    SchedulingCard? before,
  }) async {
    final SchedulingCard previous =
        before ?? SchedulingCard.newCard(cardId: cardId, now: at);
    final SchedulingCard outcome = scheduler
        .review(previous, rating, now: at)
        .card;
    await reviews.recordReview(
      cardId: cardId,
      rating: rating,
      reviewedAt: at,
      outcome: outcome,
      mode: mode,
    );
    return outcome;
  }

  /// Свежий снимок статистики (autoDispose-провайдер читается заново).
  Future<StatisticsSnapshot> snapshot() async {
    container.invalidate(statisticsProvider);
    return container.read(statisticsProvider.future);
  }

  Future<DeckSummary> deckSummary() async {
    final List<DeckSummary> summaries = await DriftDeckRepository(db)
        .watchSummaries()
        .first;
    return summaries.single;
  }

  /// Момент последнего настоящего FSRS-события в журнале.
  Future<DateTime?> lastFsrsEventAt() async {
    final List<ReviewLogRow> rows =
        await (db.select(db.reviewLogs)
              ..where((table) => table.scheduledDays.isNotNull())
              ..orderBy(<OrderingTerm Function($ReviewLogsTable)>[
                (table) => OrderingTerm.desc(table.reviewedAt),
              ])
              ..limit(1))
            .get();
    return rows.isEmpty ? null : fromEpochMs(rows.single.reviewedAt);
  }

  test('writer-контракт: FSRS — scheduled_days, тренировка — NULL', () async {
    await seedDeck();
    await seedCard('card-1');
    await writeFsrs(
      cardId: 'card-1',
      rating: Rating.good,
      at: now.subtract(const Duration(minutes: 3)),
      mode: reviewModeClassic,
    );
    await practice.recordPractice(
      cardId: 'card-1',
      rating: Rating.again,
      reviewedAt: now.subtract(const Duration(minutes: 2)),
      mode: reviewModePractice,
    );
    await practice.recordPractice(
      cardId: 'card-1',
      rating: Rating.again,
      reviewedAt: now.subtract(const Duration(minutes: 1)),
      mode: StudyMode.test.wireName,
    );

    final List<ReviewLogRow> rows = await db.select(db.reviewLogs).get();
    expect(rows, hasLength(3));
    expect(
      rows.where((ReviewLogRow row) => row.scheduledDays != null),
      hasLength(1),
      reason: 'настоящее FSRS-событие пишет только recordReview',
    );
    expect(
      rows.where((ReviewLogRow row) => row.scheduledDays == null),
      hasLength(2),
      reason: 'Practice и future-due Test — тренировочные записи',
    );
    for (final ReviewLogRow row in rows) {
      if (row.scheduledDays == null) {
        expect(row.actualDays, isNull);
      }
    }
  });

  test('FSRS-события всех режимов учитываются, тренировки — только активность', () async {
    await seedDeck();
    await seedCard('card-topic', tags: <String>['тема']);
    final DateTime base = now.subtract(const Duration(minutes: 30));

    // Настоящие события Scheduler из разных режимов (mode — не классификатор).
    await writeFsrs(
      cardId: 'card-topic',
      rating: Rating.good,
      at: base,
      mode: reviewModeClassic,
    );
    await writeFsrs(
      cardId: 'card-topic',
      rating: Rating.good,
      at: base.add(const Duration(minutes: 1)),
      mode: StudyMode.test.wireName,
    );
    await writeFsrs(
      cardId: 'card-topic',
      rating: Rating.good,
      at: base.add(const Duration(minutes: 2)),
      mode: StudyMode.typing.wireName,
    );
    await writeFsrs(
      cardId: 'card-topic',
      rating: Rating.again,
      at: base.add(const Duration(minutes: 3)),
      mode: StudyMode.trueFalse.wireName,
    );
    // Историческая «Лента» до ADR-044 — настоящее событие Scheduler.
    await writeFsrs(
      cardId: 'card-topic',
      rating: Rating.again,
      at: base.add(const Duration(minutes: 4)),
      mode: StudyMode.feed.wireName,
    );
    // Тренировки: Practice, Retry (practice) и future-due трёх режимов.
    await practice.recordPractice(
      cardId: 'card-topic',
      rating: Rating.again,
      reviewedAt: base.add(const Duration(minutes: 5)),
      mode: reviewModePractice,
    );
    await practice.recordPractice(
      cardId: 'card-topic',
      rating: Rating.again,
      reviewedAt: base.add(const Duration(minutes: 6)),
      mode: reviewModePractice,
    );
    await practice.recordPractice(
      cardId: 'card-topic',
      rating: Rating.again,
      reviewedAt: base.add(const Duration(minutes: 7)),
      mode: StudyMode.test.wireName,
    );
    await practice.recordPractice(
      cardId: 'card-topic',
      rating: Rating.again,
      reviewedAt: base.add(const Duration(minutes: 8)),
      mode: StudyMode.typing.wireName,
    );
    await practice.recordPractice(
      cardId: 'card-topic',
      rating: Rating.again,
      reviewedAt: base.add(const Duration(minutes: 9)),
      mode: StudyMode.trueFalse.wireName,
    );

    final StatisticsSnapshot stats = await snapshot();

    expect(stats.totalReviewsYear, 10, reason: 'активность — все записи');
    expect(
      stats.heatmap.fold<int>(0, (int sum, DayCount d) => sum + d.count),
      10,
    );
    expect(stats.week.fold<int>(0, (int sum, DayCount d) => sum + d.count), 10);
    expect(stats.reviews30, 5, reason: 'только события Scheduler');
    expect(stats.remembered30, 3);
    expect(stats.retention30, closeTo(3 / 5, 1e-9));
    final WeakTopic topic = stats.weakTopics.single;
    expect(topic.reviews, 5, reason: 'тренировки не входят в слабую тему');
    expect(topic.errors, 2);
    expect(topic.errorRate, closeTo(2 / 5, 1e-9));
  });

  test('повторный Retry не меняет FSRS-статистику', () async {
    await seedDeck();
    await seedCard('card-1', tags: <String>['тема']);
    final DateTime base = now.subtract(const Duration(minutes: 20));
    SchedulingCard state = SchedulingCard.newCard(cardId: 'card-1', now: base);
    state = await writeFsrs(
      cardId: 'card-1',
      rating: Rating.again,
      at: base,
      mode: reviewModeClassic,
      before: state,
    );

    final StatisticsSnapshot before = await snapshot();
    final DateTime? fsrsAtBefore = await lastFsrsEventAt();
    await practice.recordPractice(
      cardId: 'card-1',
      rating: Rating.again,
      reviewedAt: now.subtract(const Duration(minutes: 10)),
      mode: reviewModePractice,
    );
    await practice.recordPractice(
      cardId: 'card-1',
      rating: Rating.again,
      reviewedAt: now.subtract(const Duration(minutes: 5)),
      mode: reviewModePractice,
    );
    final StatisticsSnapshot after = await snapshot();

    expect(after.reviews30, before.reviews30);
    expect(after.remembered30, before.remembered30);
    expect(after.retention30, before.retention30);
    expect(after.weakTopics, before.weakTopics);
    expect(
      after.totalReviewsYear,
      before.totalReviewsYear + 2,
      reason: 'тренировки видны как активность, но не как FSRS',
    );
    expect(await lastFsrsEventAt(), fsrsAtBefore);
    final CardRow card = await cardRow('card-1');
    final SchedulingCard stored = SchedulingCard.fromJson(
      jsonDecode(card.fsrsJson!) as Map<String, dynamic>,
    );
    expect(
      stored.lastReview?.millisecondsSinceEpoch,
      fsrsAtBefore?.millisecondsSinceEpoch,
      reason: 'тренировка не перезаписывает дату последнего FSRS-события',
    );
    expect(card.state, CardState.learning.wireName);
    expect(card.due, toEpochMs(stored.due));
  });

  test(
    'сводка колоды и карточка не зависят от тренировочных записей',
    () async {
      await seedDeck();
      final int due = toEpochMs(now.add(const Duration(days: 2)));
      final SchedulingCard scheduling = SchedulingCard(
        cardId: 'card-1',
        state: CardState.review,
        stability: 60,
        difficulty: 5,
        due: now.add(const Duration(days: 2)).toUtc(),
        lastReview: now.toUtc().subtract(const Duration(days: 10)),
      );
      await seedCard(
        'card-1',
        tags: <String>['тема'],
        state: CardState.review.wireName,
        due: due,
        fsrsJson: jsonEncode(scheduling.toJson()),
      );

      final DeckSummary summaryBefore = await deckSummary();
      final CardRow cardBefore = await cardRow('card-1');
      final DateTime? fsrsAtBefore = await lastFsrsEventAt();

      await practice.recordPractice(
        cardId: 'card-1',
        rating: Rating.good,
        reviewedAt: now,
        mode: reviewModePractice,
      );
      await practice.recordPractice(
        cardId: 'card-1',
        rating: Rating.again,
        reviewedAt: now.add(const Duration(seconds: 1)),
        mode: StudyMode.typing.wireName,
      );

      final DeckSummary summaryAfter = await deckSummary();
      final CardRow cardAfter = await cardRow('card-1');
      final StatisticsSnapshot stats = await snapshot();

      expect(summaryAfter, summaryBefore, reason: 'счётчики колоды — по cards');
      expect(cardAfter.state, cardBefore.state);
      expect(cardAfter.fsrsJson, cardBefore.fsrsJson);
      expect(cardAfter.due, cardBefore.due);
      expect(cardAfter.updatedAt, cardBefore.updatedAt);
      expect(await lastFsrsEventAt(), fsrsAtBefore);
      expect(stats.reviews30, 0);
      expect(stats.retention30, isNull);
      expect(stats.weakTopics, isEmpty);
      expect(stats.totalReviewsYear, 2);
    },
  );

  test(
    'StudySessionController: FSRS из Теста учитывается, future-due — нет',
    () async {
      await seedDeck();
      final DateTime due = now.subtract(const Duration(hours: 1)).toUtc();
      final SchedulingCard dueScheduling = SchedulingCard(
        cardId: 'due-card',
        state: CardState.review,
        stability: 60,
        difficulty: 5,
        due: due,
        lastReview: due.subtract(const Duration(days: 10)),
      );
      await seedCard(
        'due-card',
        tags: <String>['тема'],
        state: CardState.review.wireName,
        due: toEpochMs(due),
        fsrsJson: jsonEncode(dueScheduling.toJson()),
      );
      final SchedulingCard futureScheduling = SchedulingCard(
        cardId: 'future-card',
        state: CardState.review,
        stability: 60,
        difficulty: 5,
        due: now.add(const Duration(days: 2)).toUtc(),
        lastReview: now.toUtc().subtract(const Duration(days: 12)),
      );
      await seedCard(
        'future-card',
        tags: <String>['тема'],
        state: CardState.review.wireName,
        due: toEpochMs(now.add(const Duration(days: 2))),
        fsrsJson: jsonEncode(futureScheduling.toJson()),
      );
      final CardRow futureBefore = await cardRow('future-card');
      final List<Card> cards = await container
          .read(cardRepositoryProvider)
          .cardsByDeck('deck-1');

      for (final String cardId in <String>['due-card', 'future-card']) {
        final StudySessionController session = StudySessionController(
          cards: <Card>[cards.firstWhere((Card card) => card.id == cardId)],
          mode: StudyMode.test,
          scheduler: container.read(schedulerProvider),
          reviewRepository: container.read(reviewRepositoryProvider),
          practiceRepository: container.read(practiceRepositoryProvider),
          clock: () => now,
        )..start();
        await session.answer(rating: Rating.good, wasCorrect: true);
        session.dispose();
      }

      final StatisticsSnapshot stats = await snapshot();
      expect(stats.totalReviewsYear, 2);
      expect(stats.reviews30, 1, reason: 'FSRS-событие только у due-карточки');
      expect(stats.remembered30, 1);
      final CardRow futureAfter = await cardRow('future-card');
      expect(futureAfter.fsrsJson, futureBefore.fsrsJson);
      expect(futureAfter.due, futureBefore.due);
    },
  );
}
