// TG-09 (дополнение) / RM-16: Undo после Retry в одном сценарии на реальной
// drift-БД — initial-результат, журнал, дневной расход и статистика.
//
// До RM-16 части проверялись по отдельности:
//  * `study_retry_undo_flow_test` — Undo Retry удаляет practice-строку и не
//    меняет `initialResult`/расход дня;
//  * `statistics_flow_test` — Retry не меняет FSRS-статистику (без Undo).
// Здесь один сценарий: снимок статистики до Retry → Retry → снимок после →
// Undo → снимок после Undo. Так ловится расхождение, при котором Undo
// восстанавливает журнал, но оставляет изменённым агрегат (или наоборот).
import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';

import 'package:tezo/data/db/app_database.dart';
import 'package:tezo/data/transfer/media_store.dart';
import 'package:tezo/domain/review/daily_limits.dart';
import 'package:tezo/domain/scheduling/rating.dart';
import 'package:tezo/domain/scheduling/scheduling_card.dart';
import 'package:tezo/domain/statistics/statistics.dart';
import 'package:tezo/domain/study/study_mode.dart';
import 'package:tezo/ui/state/app_providers.dart';
import 'package:tezo/ui/study/study_session_controller.dart';

import '../helpers/review_fakes.dart';
import '../unit/data/db/test_support.dart';

void main() {
  late AppDatabase db;
  late Directory mediaDirectory;
  late ProviderContainer container;
  late DateTime now;
  late DateTime created;

  setUp(() {
    db = AppDatabase.inMemory();
    mediaDirectory = Directory.systemTemp.createTempSync(
      'cardflow_retry_stats_',
    );
    container = ProviderContainer(
      overrides: <Override>[
        appDatabaseProvider.overrideWithValue(db),
        mediaStoreProvider.overrideWithValue(MediaStore(mediaDirectory)),
      ],
    );
    now = DateTime.now();
    created = now.subtract(const Duration(days: 30));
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

  Future<void> seedDueCard() async {
    final DateTime due = now.subtract(const Duration(hours: 5)).toUtc();
    final SchedulingCard scheduling = SchedulingCard(
      cardId: 'due-1',
      state: CardState.review,
      stability: 60,
      difficulty: 5,
      due: due,
      lastReview: due.subtract(const Duration(days: 10)),
    );
    await insertCardRow(
      db,
      id: 'due-1',
      deckId: 'deck-1',
      front: 'Вопрос',
      back: 'Ответ',
      tagsJson: jsonEncode(<String>['тема']),
      state: CardState.review.wireName,
      due: due.millisecondsSinceEpoch,
      fsrsJson: jsonEncode(scheduling.toJson()),
      createdAt: created.millisecondsSinceEpoch,
      updatedAt: created.millisecondsSinceEpoch,
    );
  }

  Future<CardRow> cardRow() => (db.select(
    db.cards,
  )..where((table) => table.id.equals('due-1'))).getSingle();

  Future<List<ReviewLogRow>> logs() => db.select(db.reviewLogs).get();

  Future<DailyReviewUsage> usage() =>
      container.read(dailyUsageRepositoryProvider).usageOnDay(now);

  Future<StatisticsSnapshot> statistics() async {
    container.invalidate(statisticsProvider);
    return container.read(statisticsProvider.future);
  }

  /// FSRS-часть снимка: именно она не должна меняться от Retry и его Undo.
  ({int reviews30, int remembered30, double? retention30}) fsrsPart(
    StatisticsSnapshot stats,
  ) => (
    reviews30: stats.reviews30,
    remembered30: stats.remembered30,
    retention30: stats.retention30,
  );

  test(
    'Undo Retry не меняет initial-результат, статистику и дневной расход',
    () async {
      await seedDeck();
      await seedDueCard();
      final CountingScheduler scheduler = CountingScheduler();
      final StudySessionController study = StudySessionController(
        cards: await container
            .read(cardRepositoryProvider)
            .cardsByDeck('deck-1'),
        mode: StudyMode.test,
        scheduler: scheduler,
        reviewRepository: container.read(reviewRepositoryProvider),
        practiceRepository: container.read(practiceRepositoryProvider),
        clock: () => now,
      )..start();

      // Первоначальный FSRS-ответ: Again — карточка попадает в ошибки.
      await study.answer(rating: Rating.again, wasCorrect: false);
      expect(scheduler.reviewCalls, 1);
      final CardRow afterInitial = await cardRow();
      final StatisticsSnapshot beforeRetry = await statistics();
      expect(beforeRetry.reviews30, 1);
      expect(beforeRetry.remembered30, 0);
      expect(beforeRetry.totalReviewsYear, 1);
      expect(await usage(), const DailyReviewUsage(repeats: 1));

      // Retry пишет только тренировочную строку.
      study.repeatMistakes();
      expect(study.phase, StudySessionPhase.retry);
      await study.answer(rating: Rating.good, wasCorrect: true);

      expect(scheduler.reviewCalls, 1, reason: 'Scheduler в Retry — 0 вызовов');
      expect(study.retryResult?.answeredCount, 1);
      expect(study.initialResult.answeredCount, 1);
      expect(study.initialResult.wrongCount, 1);
      expect(study.initialResult.accuracy, 0);
      final List<ReviewLogRow> withRetry = await logs();
      expect(
        withRetry.where((ReviewLogRow row) => row.scheduledDays != null),
        hasLength(1),
      );
      expect(
        withRetry.where((ReviewLogRow row) => row.scheduledDays == null),
        hasLength(1),
      );
      expect((await cardRow()).fsrsJson, afterInitial.fsrsJson);

      final StatisticsSnapshot afterRetry = await statistics();
      expect(
        fsrsPart(afterRetry),
        fsrsPart(beforeRetry),
        reason: 'Retry не меняет FSRS-метрики',
      );
      expect(afterRetry.weakTopics, beforeRetry.weakTopics);
      expect(
        afterRetry.totalReviewsYear,
        beforeRetry.totalReviewsYear + 1,
        reason: 'тренировка видна как активность',
      );
      expect(await usage(), const DailyReviewUsage(repeats: 1));

      // Undo Retry: компенсирующая транзакция удаляет только practice-строку.
      expect(await study.undo(), isTrue);
      expect(scheduler.reviewCalls, 1, reason: 'Undo не вызывает Scheduler');

      final List<ReviewLogRow> rowsAfterUndo = await logs();
      expect(
        rowsAfterUndo.where((ReviewLogRow row) => row.scheduledDays != null),
        hasLength(1),
        reason: 'FSRS initial цела',
      );
      expect(
        rowsAfterUndo.where((ReviewLogRow row) => row.scheduledDays == null),
        isEmpty,
        reason: 'тренировочная попытка Retry удалена',
      );
      expect((await cardRow()).fsrsJson, afterInitial.fsrsJson);
      expect((await cardRow()).due, afterInitial.due);

      // initial-результат не пересчитан и после Undo.
      expect(study.initialResult.answeredCount, 1);
      expect(study.initialResult.correctCount, 0);
      expect(study.initialResult.wrongCount, 1);
      expect(study.initialResult.accuracy, 0);
      expect(study.phase, StudySessionPhase.retry);
      expect(study.state.current!.card.id, 'due-1');
      expect(study.state.index, 0);
      expect(study.wrongCards, isEmpty);
      expect(study.retryResult?.answeredCount, 0);

      final StatisticsSnapshot afterUndo = await statistics();
      expect(
        fsrsPart(afterUndo),
        fsrsPart(beforeRetry),
        reason: 'FSRS-статистика вернулась к снимку до Retry',
      );
      expect(afterUndo.weakTopics, beforeRetry.weakTopics);
      expect(
        afterUndo.totalReviewsYear,
        beforeRetry.totalReviewsYear,
        reason: 'активность Retry отменена вместе с записью',
      );
      expect(await usage(), const DailyReviewUsage(repeats: 1));

      study.dispose();
    },
  );
}
