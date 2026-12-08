// RM-05 (F-03): раздельные результаты фаз Study и фаза цели Undo на реальной
// Drift-БД и production-репозиториях.
//
// Проверяется не только память контроллера, но и фактическая история:
// - основной проход остаётся своей фазой (FSRS-строка при due-карточке);
// - повторение накапливается отдельно (тренировочная строка `mode='practice'`);
// - Undo повтора пересчитывает только повторение, Undo основного прохода —
//   только основной проход и снимает раунд повтора (LIFO через фазы);
// - `state.undoPhase` называет фазу следующей отменяемой записи.
library;

import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' show Value;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';

import 'package:tezo/data/db/app_database.dart';
import 'package:tezo/data/transfer/media_store.dart';
import 'package:tezo/domain/cards/card.dart';
import 'package:tezo/domain/review/daily_limits.dart';
import 'package:tezo/domain/review/review.dart';
import 'package:tezo/domain/scheduling/rating.dart';
import 'package:tezo/domain/scheduling/scheduling_card.dart';
import 'package:tezo/domain/study/study_mode.dart';
import 'package:tezo/ui/state/app_providers.dart';
import 'package:tezo/ui/study/study_session_controller.dart';

import '../helpers/review_fakes.dart';

void main() {
  late AppDatabase db;
  late Directory mediaDirectory;
  late ProviderContainer container;

  final DateTime now = DateTime(2026, 12, 6, 12);
  final DateTime created = now.subtract(const Duration(days: 30));

  setUp(() {
    db = AppDatabase.inMemory();
    mediaDirectory = Directory.systemTemp.createTempSync('cardflow_phases_');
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
            name: 'Колода',
            createdAt: created.millisecondsSinceEpoch,
            updatedAt: created.millisecondsSinceEpoch,
          ),
        );
  }

  /// Просроченная карточка в состоянии `review` (`fsrs_json` + `due` согласованы).
  Future<void> seedDueCard({String id = 'due-1'}) async {
    final DateTime due = now.subtract(const Duration(hours: 5)).toUtc();
    final SchedulingCard scheduling = SchedulingCard(
      cardId: id,
      state: CardState.review,
      stability: 60,
      difficulty: 5,
      due: due,
      lastReview: due.subtract(const Duration(days: 10)),
    );
    await db
        .into(db.cards)
        .insert(
          CardsCompanion.insert(
            id: id,
            deckId: 'deck-1',
            front: 'Вопрос $id',
            back: 'Ответ $id',
            cardType: 'basic',
            state: CardState.review.wireName,
            createdAt: created.millisecondsSinceEpoch,
            updatedAt: created.millisecondsSinceEpoch,
            fsrsJson: Value<String>(jsonEncode(scheduling.toJson())),
            due: Value<int>(due.millisecondsSinceEpoch),
          ),
        );
  }

  Future<List<Card>> deckCards() =>
      container.read(cardRepositoryProvider).cardsByDeck('deck-1');

  Future<List<ReviewLogRow>> logs() => db.select(db.reviewLogs).get();

  Future<DailyReviewUsage> usageNow() =>
      container.read(dailyUsageRepositoryProvider).usageOnDay(now);

  Future<CardRow> cardRow(String id) =>
      (db.select(db.cards)..where((table) => table.id.equals(id))).getSingle();

  StudySessionController session(
    List<Card> cards,
    CountingScheduler scheduler,
  ) {
    return StudySessionController(
      cards: cards,
      mode: StudyMode.test,
      scheduler: scheduler,
      reviewRepository: container.read(reviewRepositoryProvider),
      practiceRepository: container.read(practiceRepositoryProvider),
      clock: () => now,
    )..start();
  }

  List<ReviewLogRow> fsrsRows(List<ReviewLogRow> rows) =>
      rows.where((ReviewLogRow row) => row.scheduledDays != null).toList();

  List<ReviewLogRow> trainingRows(List<ReviewLogRow> rows) =>
      rows.where((ReviewLogRow row) => row.scheduledDays == null).toList();

  test('повтор: основной проход и повторение считаются отдельно', () async {
    await seedDeck();
    await seedDueCard();
    final CountingScheduler scheduler = CountingScheduler();
    final StudySessionController study = session(await deckCards(), scheduler);

    await study.answer(rating: Rating.again, wasCorrect: false);
    expect(study.initialResult.answeredCount, 1);
    expect(study.initialResult.accuracy, 0);
    expect(study.retryPhaseResult, isNull);
    expect(study.state.undoPhase, StudySessionPhase.initial);

    study.repeatMistakes();
    await study.answer(rating: Rating.good, wasCorrect: true);

    expect(study.initialResult.answeredCount, 1);
    expect(study.initialResult.correctCount, 0);
    expect(study.initialResult.accuracy, 0);
    final StudySessionResult retry = study.retryPhaseResult!;
    expect(retry.phase, StudySessionPhase.retry);
    expect(retry.answeredCount, 1);
    expect(retry.correctCount, 1);
    expect(retry.accuracy, 100);
    expect(study.state.undoPhase, StudySessionPhase.retry);

    final List<ReviewLogRow> all = await logs();
    expect(
      fsrsRows(all),
      hasLength(1),
      reason: 'FSRS только у основного прохода',
    );
    expect(fsrsRows(all).single.mode, StudyMode.test.wireName);
    expect(trainingRows(all), hasLength(1));
    expect(trainingRows(all).single.mode, reviewModePractice);
    expect(await usageNow(), const DailyReviewUsage(repeats: 1));
  });

  test('Undo повтора пересчитывает только повторение', () async {
    await seedDeck();
    await seedDueCard();
    final CountingScheduler scheduler = CountingScheduler();
    final StudySessionController study = session(await deckCards(), scheduler);
    await study.answer(rating: Rating.again, wasCorrect: false);
    study.repeatMistakes();
    await study.answer(rating: Rating.good, wasCorrect: true);

    expect(await study.undo(), isTrue);

    expect(study.phase, StudySessionPhase.retry);
    expect(study.retryPhaseResult!.answeredCount, 0);
    expect(study.retryPhaseResult!.correctCount, 0);
    expect(study.initialResult.answeredCount, 1);
    expect(study.initialResult.accuracy, 0);
    expect(
      study.state.undoPhase,
      StudySessionPhase.initial,
      reason:
          'стек повтора пуст — следующая отмена относится к основному проходу',
    );

    final List<ReviewLogRow> all = await logs();
    expect(trainingRows(all), isEmpty, reason: 'тренировочная строка удалена');
    expect(fsrsRows(all), hasLength(1), reason: 'FSRS-строка цела');
    expect(await usageNow(), const DailyReviewUsage(repeats: 1));
  });

  test('Undo основного прохода после повтора снимает раунд повтора', () async {
    await seedDeck();
    await seedDueCard();
    final CardRow before = await cardRow('due-1');
    final CountingScheduler scheduler = CountingScheduler();
    final StudySessionController study = session(await deckCards(), scheduler);
    await study.answer(rating: Rating.again, wasCorrect: false);
    study.repeatMistakes();
    await study.answer(rating: Rating.good, wasCorrect: true);

    expect(await study.undo(), isTrue);
    expect(study.phase, StudySessionPhase.retry);
    expect(await study.undo(), isTrue);

    expect(study.phase, StudySessionPhase.initial);
    expect(study.initialResult.answeredCount, 0);
    expect(
      study.retryPhaseResult,
      isNull,
      reason: 'раунд повтора снят вместе с ответом основного прохода',
    );
    expect(study.state.undoPhase, isNull);
    expect(await logs(), isEmpty);
    final CardRow restored = await cardRow('due-1');
    expect(restored.fsrsJson, before.fsrsJson);
    expect(restored.due, before.due);
    expect(await usageNow(), DailyReviewUsage.empty);
    expect(scheduler.reviewCalls, 1);
  });
}
