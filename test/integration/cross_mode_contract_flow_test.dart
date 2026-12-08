// TG-08 / RM-16: единый сквозной сценарий «Тест → Retry → Classic →
// статистика → дневные лимиты» на реальной drift-БД и production-графе
// провайдеров.
//
// Пробел из `TEST_COVERAGE_REVIEW.md`: отдельные наборы проверяют каждый режим
// по отдельности, но ни один тест не прогоняет одну историю через несколько
// режимов и не сверяет её одновременно с `review_logs`, `StatisticsSnapshot` и
// `DailyReviewUsage`. Именно расхождение между этими потребителями (SM-003 /
// SM-006 / RM-09) здесь и ловится.
//
// Сценарий:
//  1. «Тест»: просроченная карточка — настоящий FSRS Again; future-due
//     карточка — тренировочная запись (FSRS не меняется).
//  2. Retry ошибочной карточки: `mode='practice'`, Scheduler не вызывается,
//     дневной расход не растёт.
//  3. «Классика»: plan-eligibility отсекает карточки, ушедшие в Learning и
//     future-due; новая карточка оценивается Easy — `1 new`.
//  4. Статистика: FSRS-метрики видят только две FSRS-оценки, активность — все
//     четыре записи, лимиты — `1 new + 1 repeat`.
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
import 'package:tezo/domain/review/daily_limits.dart';
import 'package:tezo/domain/scheduling/rating.dart';
import 'package:tezo/domain/scheduling/scheduling_card.dart';
import 'package:tezo/domain/statistics/statistics.dart';
import 'package:tezo/domain/study/study_mode.dart';
import 'package:tezo/ui/review/review_session_engine.dart';
import 'package:tezo/ui/state/app_providers.dart';
import 'package:tezo/ui/study/study_session_controller.dart';

import '../unit/data/db/test_support.dart';

void main() {
  late AppDatabase db;
  late Directory mediaDirectory;
  late ProviderContainer container;
  late DateTime now;
  late DateTime created;

  setUp(() {
    db = AppDatabase.inMemory();
    mediaDirectory = Directory.systemTemp.createTempSync('cardflow_cross_');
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
    createdAt: toEpochMs(created),
    updatedAt: toEpochMs(created),
  );

  /// Карточка `review` с согласованными `fsrs_json` и `due`.
  Future<void> seedReviewCard({
    required String id,
    required DateTime due,
    required DateTime lastReview,
    List<String> tags = const <String>[],
  }) async {
    final SchedulingCard scheduling = SchedulingCard(
      cardId: id,
      state: CardState.review,
      stability: 60,
      difficulty: 5,
      due: due.toUtc(),
      lastReview: lastReview.toUtc(),
    );
    await insertCardRow(
      db,
      id: id,
      deckId: 'deck-1',
      front: 'Вопрос $id',
      back: 'Ответ $id',
      tagsJson: jsonEncode(tags),
      state: CardState.review.wireName,
      due: toEpochMs(due),
      fsrsJson: jsonEncode(scheduling.toJson()),
      createdAt: toEpochMs(created),
      updatedAt: toEpochMs(created),
    );
  }

  Future<List<Card>> deckCards() =>
      container.read(cardRepositoryProvider).cardsByDeck('deck-1');

  Future<List<ReviewLogRow>> logs() => db.select(db.reviewLogs).get();

  List<ReviewLogRow> fsrsRows(List<ReviewLogRow> rows) =>
      rows.where((ReviewLogRow row) => row.scheduledDays != null).toList();

  List<ReviewLogRow> trainingRows(List<ReviewLogRow> rows) =>
      rows.where((ReviewLogRow row) => row.scheduledDays == null).toList();

  Future<DailyReviewUsage> usage() =>
      container.read(dailyUsageRepositoryProvider).usageOnDay(now);

  Future<StatisticsSnapshot> statistics() async {
    container.invalidate(statisticsProvider);
    return container.read(statisticsProvider.future);
  }

  Future<CardRow> cardRow(String id) =>
      (db.select(db.cards)..where((table) => table.id.equals(id))).getSingle();

  StudySessionController studySession(List<Card> cards) {
    return StudySessionController(
      cards: cards,
      mode: StudyMode.test,
      scheduler: container.read(schedulerProvider),
      reviewRepository: container.read(reviewRepositoryProvider),
      practiceRepository: container.read(practiceRepositoryProvider),
      clock: () => now,
    )..start();
  }

  test(
    'Тест → Retry → Classic: одна история в журнале, статистике и лимитах',
    () async {
      await seedDeck();
      final DateTime due = now.subtract(const Duration(hours: 5));
      final DateTime lastReview = due.subtract(const Duration(days: 10));
      await seedReviewCard(
        id: 'due-card',
        due: due,
        lastReview: lastReview,
        tags: <String>['тема'],
      );
      final DateTime futureDue = now.add(const Duration(days: 2));
      await seedReviewCard(
        id: 'future-card',
        due: futureDue,
        lastReview: now.subtract(const Duration(days: 12)),
        tags: <String>['тема'],
      );

      // --- 1. «Тест»: FSRS для due, тренировка для future-due ---------------
      final StudySessionController study = studySession(await deckCards());
      expect(study.state.total, 2);

      await study.answer(rating: Rating.again, wasCorrect: false);
      await study.answer(rating: Rating.good, wasCorrect: true);
      expect(study.initialResult.wrongCount, 1);
      expect(study.initialResult.correctCount, 1);

      expect(fsrsRows(await logs()), hasLength(1));
      expect(fsrsRows(await logs()).single.cardId, 'due-card');
      expect(fsrsRows(await logs()).single.mode, StudyMode.test.wireName);
      expect(trainingRows(await logs()), hasLength(1));
      expect(trainingRows(await logs()).single.cardId, 'future-card');
      expect(
        trainingRows(await logs()).single.mode,
        StudyMode.test.wireName,
        reason: 'future-due Test — тренировочная запись с mode режима',
      );
      final CardRow futureAfterStudy = await cardRow('future-card');
      expect(futureAfterStudy.fsrsJson, isNotNull);
      expect(futureAfterStudy.due, toEpochMs(futureDue));
      expect(await usage(), const DailyReviewUsage(repeats: 1));

      // --- 2. Retry: practice-запись, FSRS и расход не меняются -------------
      study.repeatMistakes();
      expect(study.phase, StudySessionPhase.retry);
      await study.answer(rating: Rating.good, wasCorrect: true);

      expect(study.retryResult?.correctCount, 1);
      expect(fsrsRows(await logs()), hasLength(1), reason: 'Retry без FSRS');
      final List<ReviewLogRow> trainingAfterRetry = trainingRows(await logs());
      expect(trainingAfterRetry, hasLength(2));
      expect(
        trainingAfterRetry.where((ReviewLogRow row) => row.mode == 'practice'),
        hasLength(1),
        reason: 'Retry пишется mode=practice',
      );
      expect(await usage(), const DailyReviewUsage(repeats: 1));

      // --- 3. Classic: только новая карточка, Easy => 1 new -----------------
      // Новая карточка создаётся production-репозиторием уже после Study.
      final List<Card> createdCards = await container
          .read(cardRepositoryProvider)
          .createCards(
            deckId: 'deck-1',
            draft: const CardDraft(front: 'Новая', back: 'Ответ'),
            now: now.subtract(const Duration(hours: 1)),
          );
      final List<Card> allCards = await deckCards();
      expect(allCards, hasLength(3));

      final ReviewSessionEngine classic = ReviewSessionEngine(
        cards: allCards,
        scheduler: container.read(schedulerProvider),
        reviewRepository: container.read(reviewRepositoryProvider),
        clock: () => now,
      )..start();
      addTearDown(classic.dispose);

      expect(
        classic.state.total,
        1,
        reason: 'Learning-карточка и future-due в Classic не входят',
      );
      expect(classic.state.current!.card.id, createdCards.single.id);
      classic.reveal();
      expect(await classic.rate(Rating.easy), isTrue);

      // --- 4. Статистика и дневные лимиты ----------------------------------
      final StatisticsSnapshot stats = await statistics();
      expect(
        fsrsRows(await logs()),
        hasLength(2),
        reason: 'два настоящих FSRS-события: Тест и Classic',
      );
      expect(trainingRows(await logs()), hasLength(2));
      expect(
        stats.totalReviewsYear,
        4,
        reason: 'активность — все четыре записи журнала',
      );
      expect(stats.reviews30, 2, reason: 'только FSRS: Again и Easy');
      expect(stats.remembered30, 1, reason: 'Again не вспомнил, Easy — да');
      expect(stats.retention30, closeTo(0.5, 1e-9));
      expect(stats.weakTopics, isEmpty, reason: 'меньше 5 FSRS-повторов');
      expect(
        stats.heatmap.fold<int>(0, (int sum, DayCount day) => sum + day.count),
        4,
        reason: 'тренировки видны в общей активности',
      );
      expect(await usage(), const DailyReviewUsage(newCards: 1, repeats: 1));

      // Состояние карточек: due — Relearning, future — не тронута, новая — Review.
      final CardRow dueAfter = await cardRow('due-card');
      expect(dueAfter.state, CardState.relearning.wireName);
      expect(dueAfter.due, greaterThan(toEpochMs(now)));
      expect(
        (await cardRow('future-card')).fsrsJson,
        futureAfterStudy.fsrsJson,
      );
      final CardRow newAfter = await cardRow(createdCards.single.id);
      expect(newAfter.state, CardState.review.wireName);

      study.dispose();
    },
  );
}
