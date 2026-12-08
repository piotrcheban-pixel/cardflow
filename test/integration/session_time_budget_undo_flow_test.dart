import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';

import 'package:tezo/data/db/app_database.dart';
import 'package:tezo/data/transfer/media_store.dart';
import 'package:tezo/domain/cards/card.dart';
import 'package:tezo/domain/cards/card_draft.dart';
import 'package:tezo/domain/review/daily_limits.dart';
import 'package:tezo/domain/scheduling/rating.dart';
import 'package:tezo/ui/review/review_session_engine.dart';
import 'package:tezo/ui/review/session_time_budget.dart';
import 'package:tezo/ui/state/app_providers.dart';

/// RM-02 на **реальной drift-БД** и production-графе провайдеров: Time Budget
/// Classic — абсолютный срок от старта сессии (ADR-082).
///
/// Проверяется, что пересчёт времени после Undo из сводки завершения и при
/// наступившем сроке не пишет `review_logs`, не меняет `fsrs_json`/`due`/`state`
/// карточек и дневной расход; Undo отменяет ровно последнюю запись и не
/// получает новый бюджет.
void main() {
  late AppDatabase db;
  late Directory mediaDirectory;
  late ProviderContainer container;

  /// Полдень локального дня — «сегодня» не зависит от часа прогона.
  final DateTime day = DateTime(2026, 12, 6, 12);
  final DateTime created = day.subtract(const Duration(days: 30));
  late DateTime clockNow;

  setUp(() {
    clockNow = day;
    db = AppDatabase.inMemory();
    mediaDirectory = Directory.systemTemp.createTempSync('cardflow_rm02_');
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

  Future<List<ReviewLogRow>> logs() => db.select(db.reviewLogs).get();

  Future<DailyReviewUsage> usageNow() =>
      container.read(dailyUsageRepositoryProvider).usageOnDay(day);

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

  group('RM-02: бюджет Classic и Undo из completion', () {
    test('Undo до срока не выдаёт новый бюджет и не теряет остаток', () async {
      await seedDeck();
      await seedCard(front: 'Первый');
      await seedCard(
        front: 'Второй',
        createdOffset: const Duration(minutes: 1),
      );
      final ReviewSessionEngine engine = startClassic(await deckCards());
      final SessionTimeBudget budget = SessionTimeBudget(
        startedAt: clockNow,
        limit: const Duration(minutes: 10),
      );
      final DateTime deadline = budget.deadline!;

      engine.reveal();
      expect(await engine.rate(Rating.easy), isTrue);
      engine.reveal();
      expect(await engine.rate(Rating.easy), isTrue);
      expect(engine.state.isCompleted, isTrue);
      expect(await logs(), hasLength(2));

      // Пользователь читает сводку 4 минуты. Срок тот же, остаток — 6 минут.
      clockNow = clockNow.add(const Duration(minutes: 4));
      expect(budget.isExpiredAt(clockNow), isFalse);
      expect(budget.remainingAt(clockNow), const Duration(minutes: 6));

      expect(await engine.undo(), isTrue);

      expect(await logs(), hasLength(1), reason: 'отменена одна запись');
      expect(engine.state.isCompleted, isFalse);
      expect(engine.state.current!.card.id, isNotEmpty);
      // Бюджет не перезапускается: ни новый срок, ни полный лимит.
      expect(budget.deadline, deadline);
      expect(budget.remainingAt(clockNow), const Duration(minutes: 6));
      expect(
        await usageNow(),
        const DailyReviewUsage(newCards: 1),
        reason: 'отменённая запись не расходует дневной лимит',
      );

      // Повторная оценка после Undo — снова ровно одна запись.
      engine.reveal();
      expect(await engine.rate(Rating.easy), isTrue);
      expect(engine.state.isCompleted, isTrue);
      expect(await logs(), hasLength(2));
      expect(await usageNow(), const DailyReviewUsage(newCards: 2));
      expect(budget.deadline, deadline);
    });

    test(
      'срок наступил на сводке: Undo отменяет запись, Time Up не пишет FSRS',
      () async {
        await seedDeck();
        await seedCard(front: 'Первый');
        await seedCard(
          front: 'Второй',
          createdOffset: const Duration(minutes: 1),
        );
        final ReviewSessionEngine engine = startClassic(await deckCards());
        final SessionTimeBudget budget = SessionTimeBudget(
          startedAt: clockNow,
          limit: const Duration(minutes: 10),
        );

        engine.reveal();
        expect(await engine.rate(Rating.easy), isTrue);
        engine.reveal();
        expect(await engine.rate(Rating.easy), isTrue);
        expect(await logs(), hasLength(2));

        // Сводка открыта дольше бюджета: срок наступил.
        clockNow = clockNow.add(const Duration(minutes: 11));
        expect(budget.isExpiredAt(clockNow), isTrue);
        // Возврат из фона/перерисовка не пишут журнал и не меняют расписание.
        engine.refresh();
        expect(await logs(), hasLength(2));
        expect(engine.state.isCompleted, isTrue);

        // Undo из сводки выполняется как обычно: отменяется последняя запись.
        expect(await engine.undo(), isTrue);
        expect(await logs(), hasLength(1));
        expect(engine.state.isCompleted, isFalse);
        expect(
          await usageNow(),
          const DailyReviewUsage(newCards: 1),
          reason: 'после Undo расход — только первая карточка',
        );

        // Наступивший срок — состояние экрана (Time Up), а не запись в БД:
        // повторные пересчёты времени ничего не добавляют.
        expect(budget.isExpiredAt(clockNow), isTrue);
        engine.refresh();
        expect(await logs(), hasLength(1));
        expect(await usageNow(), const DailyReviewUsage(newCards: 1));
      },
    );

    test(
      'Learning: Undo последнего шага сохраняет очередь и исходный срок',
      () async {
        await seedDeck();
        await seedCard(front: 'Повтор');
        final ReviewSessionEngine engine = startClassic(await deckCards());
        final SessionTimeBudget budget = SessionTimeBudget(
          startedAt: clockNow,
          limit: const Duration(minutes: 30),
        );
        final DateTime deadline = budget.deadline!;

        engine.reveal();
        expect(await engine.rate(Rating.again), isTrue);
        expect(engine.state.isWaiting, isTrue);
        expect(await logs(), hasLength(1));

        clockNow = engine.state.nextDueAt!;
        engine.refresh();
        expect(engine.state.current, isNotNull);
        engine.reveal();
        expect(await engine.rate(Rating.easy), isTrue);
        expect(engine.state.isCompleted, isTrue);
        expect(await logs(), hasLength(2));

        // Срок наступил, пока открыта сводка завершения Learning-сессии.
        clockNow = clockNow.add(const Duration(minutes: 30));
        expect(budget.isExpiredAt(clockNow), isTrue);

        expect(await engine.undo(), isTrue);

        expect(await logs(), hasLength(1), reason: 'отменён последний шаг');
        expect(engine.state.isCompleted, isFalse);
        expect(
          engine.state.phase,
          ReviewSessionPhase.repeats,
          reason: 'очередь повторов восстановлена снимком Undo',
        );
        expect(engine.state.current, isNotNull);
        expect(engine.state.repeatSteps, 0);
        expect(
          engine.state.pendingRepeatCount,
          1,
          reason: 'ожидающий шаг восстановлен снимком Undo',
        );
        expect(budget.deadline, deadline);
        expect(budget.isExpiredAt(clockNow), isTrue);
        engine.refresh();
        expect(await logs(), hasLength(1));
        expect(await usageNow(), const DailyReviewUsage(newCards: 1));
      },
    );

    test(
      'пересчёт времени не пишет журнал и не меняет дневной расход',
      () async {
        await seedDeck();
        await seedCard(front: 'Карточка');
        final ReviewSessionEngine engine = startClassic(await deckCards());
        final SessionTimeBudget budget = SessionTimeBudget(
          startedAt: clockNow,
          limit: const Duration(minutes: 5),
        );

        for (int second = 0; second <= 400; second += 40) {
          final DateTime now = clockNow.add(Duration(seconds: second));
          budget.remainingAt(now);
          budget.elapsedAt(now);
          budget.isExpiredAt(now);
          engine.refresh();
        }

        expect(await logs(), isEmpty);
        expect(await usageNow(), DailyReviewUsage.empty);
        expect(engine.state.isCompleted, isFalse);

        engine.reveal();
        expect(await engine.rate(Rating.good), isTrue);
        expect(await logs(), hasLength(1));
        for (int second = 0; second <= 400; second += 40) {
          budget.isExpiredAt(clockNow.add(Duration(seconds: second)));
        }
        expect(await logs(), hasLength(1));
        expect(await usageNow(), const DailyReviewUsage(newCards: 1));
      },
    );
  });
}
