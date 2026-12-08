import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' show Value;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';

import 'package:tezo/data/db/app_database.dart';
import 'package:tezo/data/transfer/media_store.dart';
import 'package:tezo/domain/cards/card.dart';
import 'package:tezo/domain/cards/card_draft.dart';
import 'package:tezo/domain/review/daily_limits.dart';
import 'package:tezo/domain/review/review.dart';
import 'package:tezo/domain/scheduling/rating.dart';
import 'package:tezo/domain/scheduling/scheduling_card.dart';
import 'package:tezo/domain/study/study_mode.dart';
import 'package:tezo/ui/state/app_providers.dart';
import 'package:tezo/ui/study/study_session_controller.dart';

import '../helpers/review_fakes.dart';

/// SM-002 / SM-004 / SM-005 на реальной Drift-БД и production-репозиториях.
///
/// Проверяется не только память контроллера, но и фактическая история:
/// - первоначальная FSRS-попытка — ровно одна строка `review_logs` с
///   `scheduled_days != NULL`;
/// - Retry — тренировочная строка (`mode='practice'`, `scheduled_days = NULL`);
/// - Undo Retry удаляет тренировочную строку и не трогает FSRS-строку;
/// - Undo первоначальной попытки удаляет FSRS-строку и восстанавливает карточку;
/// - дневной расход после Retry не растёт (SM-003).
void main() {
  late AppDatabase db;
  late Directory mediaDirectory;
  late ProviderContainer container;

  final DateTime now = DateTime(2026, 12, 6, 12);
  final DateTime created = now.subtract(const Duration(days: 30));

  setUp(() {
    db = AppDatabase.inMemory();
    mediaDirectory = Directory.systemTemp.createTempSync('cardflow_retry_');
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

  /// Новая карточка, созданная production-репозиторием (due = now, state = new).
  Future<Card> seedNewCard({String front = 'Новая'}) async {
    final List<Card> createdCards = await container
        .read(cardRepositoryProvider)
        .createCards(
          deckId: 'deck-1',
          draft: CardDraft(front: front, back: 'Ответ'),
          now: now,
        );
    return createdCards.single;
  }

  Future<List<Card>> deckCards() =>
      container.read(cardRepositoryProvider).cardsByDeck('deck-1');

  Future<CardRow> cardRow(String id) =>
      (db.select(db.cards)..where((table) => table.id.equals(id))).getSingle();

  Future<List<ReviewLogRow>> logs() => db.select(db.reviewLogs).get();

  Future<DailyReviewUsage> usageNow() =>
      container.read(dailyUsageRepositoryProvider).usageOnDay(now);

  StudySessionController session(
    StudyMode mode,
    List<Card> cards,
    CountingScheduler scheduler,
  ) {
    return StudySessionController(
      cards: cards,
      mode: mode,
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

  test(
    'due-карточка: Retry — одна FSRS-строка, тренировка и тот же расход дня',
    () async {
      await seedDeck();
      await seedDueCard();
      final CardRow before = await cardRow('due-1');
      final CountingScheduler scheduler = CountingScheduler();
      final StudySessionController study = session(
        StudyMode.test,
        await deckCards(),
        scheduler,
      );

      await study.answer(rating: Rating.again, wasCorrect: false);
      expect(scheduler.reviewCalls, 1);
      final CardRow afterInitial = await cardRow('due-1');
      expect(afterInitial.fsrsJson, isNot(before.fsrsJson));
      expect(afterInitial.due, isNot(before.due));
      expect(fsrsRows(await logs()), hasLength(1));
      expect(fsrsRows(await logs()).single.mode, StudyMode.test.wireName);
      final DailyReviewUsage usageAfterInitial = await usageNow();
      expect(
        usageAfterInitial,
        const DailyReviewUsage(newCards: 0, repeats: 1),
      );

      study.repeatMistakes();
      expect(study.phase, StudySessionPhase.retry);
      expect(study.state.current!.writesFsrs, isFalse);
      await study.answer(rating: Rating.good, wasCorrect: true);

      expect(scheduler.reviewCalls, 1, reason: 'Scheduler в Retry — 0');
      final List<ReviewLogRow> all = await logs();
      expect(fsrsRows(all), hasLength(1), reason: 'второй FSRS-записи нет');
      final List<ReviewLogRow> training = trainingRows(all);
      expect(training, hasLength(1));
      expect(training.single.mode, reviewModePractice);
      expect(training.single.scheduledDays, isNull);
      expect(training.single.actualDays, isNull);

      final CardRow afterRetry = await cardRow('due-1');
      expect(afterRetry.fsrsJson, afterInitial.fsrsJson);
      expect(afterRetry.due, afterInitial.due);
      expect(afterRetry.state, afterInitial.state);
      expect(afterRetry.updatedAt, afterInitial.updatedAt);
      expect(await usageNow(), usageAfterInitial, reason: 'лимит не растёт');
      expect(study.initialResult.wrongCount, 1);
      expect(study.retryResult!.correctCount, 1);
    },
  );

  for (final StudyMode mode in <StudyMode>[
    StudyMode.test,
    StudyMode.typing,
    StudyMode.trueFalse,
  ]) {
    test('${mode.name}: Retry пишет mode practice и не трогает FSRS', () async {
      await seedDeck();
      await seedDueCard();
      final CountingScheduler scheduler = CountingScheduler();
      final StudySessionController study = session(
        mode,
        await deckCards(),
        scheduler,
      );
      await study.answer(rating: Rating.again, wasCorrect: false);
      final String? fsrsJsonAfterInitial = (await cardRow('due-1')).fsrsJson;

      study.repeatMistakes();
      await study.answer(rating: Rating.good, wasCorrect: true);

      expect(scheduler.reviewCalls, 1);
      final List<ReviewLogRow> all = await logs();
      expect(fsrsRows(all), hasLength(1));
      expect(fsrsRows(all).single.mode, mode.wireName);
      expect(trainingRows(all), hasLength(1));
      expect(trainingRows(all).single.mode, reviewModePractice);
      expect((await cardRow('due-1')).fsrsJson, fsrsJsonAfterInitial);
      expect(await usageNow(), const DailyReviewUsage(repeats: 1));
    });
  }

  test('новая карточка: Retry не создаёт вторую FSRS-запись', () async {
    await seedDeck();
    final Card fresh = await seedNewCard();
    final CountingScheduler scheduler = CountingScheduler();
    final StudySessionController study = session(
      StudyMode.test,
      await deckCards(),
      scheduler,
    );
    await study.answer(rating: Rating.again, wasCorrect: false);
    final CardRow afterInitial = await cardRow(fresh.id);
    expect(fsrsRows(await logs()), hasLength(1));
    expect(await usageNow(), const DailyReviewUsage(newCards: 1));

    study.repeatMistakes();
    await study.answer(rating: Rating.good, wasCorrect: true);

    expect(scheduler.reviewCalls, 1);
    expect(fsrsRows(await logs()), hasLength(1));
    expect(trainingRows(await logs()), hasLength(1));
    final CardRow afterRetry = await cardRow(fresh.id);
    expect(afterRetry.fsrsJson, afterInitial.fsrsJson);
    expect(afterRetry.due, afterInitial.due);
    expect(await usageNow(), const DailyReviewUsage(newCards: 1));
  });

  test('второй Retry не увеличивает количество FSRS-записей', () async {
    await seedDeck();
    await seedDueCard();
    final CountingScheduler scheduler = CountingScheduler();
    final StudySessionController study = session(
      StudyMode.test,
      await deckCards(),
      scheduler,
    );
    await study.answer(rating: Rating.again, wasCorrect: false);

    study.repeatMistakes();
    await study.answer(rating: Rating.again, wasCorrect: false);
    study.repeatMistakes();
    await study.answer(rating: Rating.good, wasCorrect: true);

    expect(scheduler.reviewCalls, 1);
    final List<ReviewLogRow> all = await logs();
    expect(fsrsRows(all), hasLength(1));
    expect(trainingRows(all), hasLength(2));
    expect(
      trainingRows(all)
          .every((ReviewLogRow row) => row.mode == reviewModePractice),
      isTrue,
    );
    expect(await usageNow(), const DailyReviewUsage(repeats: 1));
    expect(study.initialResult.accuracy, 0);
    expect(study.initialResult.wrongCount, 1);
  });

  test(
    'Undo Retry удаляет тренировочную строку, FSRS-строка остаётся',
    () async {
      await seedDeck();
      await seedDueCard();
      final CountingScheduler scheduler = CountingScheduler();
      final StudySessionController study = session(
        StudyMode.test,
        await deckCards(),
        scheduler,
      );
      await study.answer(rating: Rating.again, wasCorrect: false);
      final CardRow afterInitial = await cardRow('due-1');

      study.repeatMistakes();
      await study.answer(rating: Rating.again, wasCorrect: false);
      final List<ReviewLogRow> withRetry = await logs();
      expect(trainingRows(withRetry), hasLength(1));

      expect(await study.undo(), isTrue);

      final List<ReviewLogRow> afterUndo = await logs();
      expect(trainingRows(afterUndo), isEmpty, reason: 'тренировка удалена');
      expect(fsrsRows(afterUndo), hasLength(1), reason: 'FSRS initial цела');
      expect((await cardRow('due-1')).fsrsJson, afterInitial.fsrsJson);
      expect((await cardRow('due-1')).due, afterInitial.due);
      expect(await usageNow(), const DailyReviewUsage(repeats: 1));
      expect(study.phase, StudySessionPhase.retry);
      expect(study.state.index, 0);
      expect(study.state.current!.card.id, 'due-1');
      expect(study.wrongCards, isEmpty);
      expect(study.initialResult.wrongCount, 1);
      expect(scheduler.reviewCalls, 1);
    },
  );

  test('Undo первоначальной FSRS-попытки восстанавливает карточку и удаляет строку', () async {
    await seedDeck();
    await seedDueCard();
    final CardRow before = await cardRow('due-1');
    final CountingScheduler scheduler = CountingScheduler();
    final StudySessionController study = session(
      StudyMode.test,
      await deckCards(),
      scheduler,
    );
    await study.answer(rating: Rating.again, wasCorrect: false);
    expect(fsrsRows(await logs()), hasLength(1));
    expect(study.wrongCards.map((Card c) => c.id), <String>['due-1']);

    expect(await study.undo(), isTrue);

    expect(await logs(), isEmpty);
    final CardRow restored = await cardRow('due-1');
    expect(restored.fsrsJson, before.fsrsJson);
    expect(restored.due, before.due);
    expect(restored.state, before.state);
    expect(restored.updatedAt, before.updatedAt);
    expect(await usageNow(), DailyReviewUsage.empty);
    expect(study.wrongCards, isEmpty);
    expect(study.state.index, 0);
    expect(study.initialResult.answeredCount, 0);
    expect(scheduler.reviewCalls, 1);
  });

  test(
    'дневной расход после Retry и Undo Retry не увеличивается (SM-003)',
    () async {
      await seedDeck();
      await seedDueCard();
      final CountingScheduler scheduler = CountingScheduler();
      final StudySessionController study = session(
        StudyMode.test,
        await deckCards(),
        scheduler,
      );
      await study.answer(rating: Rating.again, wasCorrect: false);
      final DailyReviewUsage afterInitial = await usageNow();
      expect(afterInitial.repeats, 1);

      study.repeatMistakes();
      expect(study.phase, StudySessionPhase.retry);
      await study.answer(rating: Rating.good, wasCorrect: true);
      expect(await usageNow(), afterInitial);

      await study.undo();
      expect(await usageNow(), afterInitial);

      // Тренировочные строки не входят в расход, FSRS-строка initial — да.
      final List<ReviewLogRow> rows = await logs();
      expect(fsrsRows(rows), hasLength(1));
      expect(trainingRows(rows), isEmpty);
    },
  );
}
