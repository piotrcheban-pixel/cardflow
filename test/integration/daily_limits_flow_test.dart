import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' show Value;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';

import 'package:tezo/data/db/app_database.dart';
import 'package:tezo/data/db/epoch.dart';
import 'package:tezo/data/review/drift_daily_usage_repository.dart';
import 'package:tezo/data/transfer/media_store.dart';
import 'package:tezo/domain/cards/card.dart';
import 'package:tezo/domain/cards/card_draft.dart';
import 'package:tezo/domain/review/daily_limits.dart';
import 'package:tezo/domain/scheduling/rating.dart';
import 'package:tezo/domain/scheduling/scheduling_card.dart';
import 'package:tezo/domain/settings/app_settings.dart';
import 'package:tezo/domain/study/study_mode.dart';
import 'package:tezo/ui/review/practice_session_engine.dart';
import 'package:tezo/ui/review/review_session_engine.dart';
import 'package:tezo/ui/state/app_providers.dart';
import 'package:tezo/ui/study/study_session_controller.dart';

/// L45 закрыт: дневные лимиты A6.6 считаются за локальный календарный день по
/// истории `review_logs` (ADR-019 §8).
///
/// Сквозной сценарий на **реальной drift-БД** и production-графе провайдеров
/// (ретроспективы итераций 1–2: фикс слоя обязан работать на боевой проводке,
/// а не только в unit-тестах). Проверяется именно разрыв L45 — вторая сессия
/// того же дня не получает свежий лимит.
void main() {
  late AppDatabase db;
  late Directory mediaDirectory;
  late ProviderContainer container;

  /// Полдень локального дня — чтобы «сегодня» не зависело от часа прогона.
  final DateTime now = DateTime(2026, 11, 14, 12);
  final DateTime created = now.subtract(const Duration(days: 30));

  setUp(() {
    db = AppDatabase.inMemory();
    mediaDirectory = Directory.systemTemp.createTempSync('cardflow_daily_');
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

  /// Просроченная карточка в состоянии `review` (`fsrs_json` + `due` согласованы).
  Future<void> seedDueCard({required String id, required int hoursAgo}) async {
    final DateTime due = now.subtract(Duration(hours: hoursAgo)).toUtc();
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

  Future<void> seedNewCards(int count) async {
    for (int index = 0; index < count; index++) {
      await container
          .read(cardRepositoryProvider)
          .createCards(
            deckId: 'deck-1',
            draft: CardDraft(front: 'Новая $index', back: 'Ответ $index'),
            now: created.add(Duration(minutes: index)),
          );
    }
  }

  /// Пишет [count] «новых» оценок за локальный день [day].
  ///
  /// Строка изображает настоящую FSRS-запись `DriftReviewRepository`
  /// (`mode=classic`, `scheduled_days` всегда заполнен, `actual_days` пуст —
  /// карточка введена впервые).
  Future<void> seedNewReviews(DateTime day, int count) async {
    for (int index = 0; index < count; index++) {
      await db
          .into(db.reviewLogs)
          .insert(
            ReviewLogsCompanion.insert(
              id: 'log-$index',
              cardId: 'log-card-$index',
              rating: 3,
              reviewedAt: toEpochMs(day),
              mode: 'classic',
              scheduledDays: const Value<double?>(1),
              actualDays: const Value<double?>(null),
            ),
          );
    }
  }

  /// Карточка `review` со сроком в будущем: FSRS меняться не должен (SM-003).
  Future<void> seedFutureDueCard({required String id}) async {
    final DateTime due = now.add(const Duration(days: 2)).toUtc();
    final SchedulingCard scheduling = SchedulingCard(
      cardId: id,
      state: CardState.review,
      stability: 60,
      difficulty: 5,
      due: due,
      lastReview: now.toUtc().subtract(const Duration(days: 12)),
    );
    await db
        .into(db.cards)
        .insert(
          CardsCompanion.insert(
            id: id,
            deckId: 'deck-1',
            front: 'Будущая $id',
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

  /// Снимок карточки в БД — для проверки «FSRS не менялся».
  Future<CardRow> cardRow(String id) =>
      (db.select(db.cards)..where((table) => table.id.equals(id))).getSingle();

  Future<List<Card>> deckCards() =>
      container.read(cardRepositoryProvider).cardsByDeck('deck-1');

  Future<DailyReviewUsage> usageNow() =>
      container.read(dailyUsageRepositoryProvider).usageOnDay(now);

  /// Расход дня на произвольный момент — для тестов с управляемыми часами.
  Future<DailyReviewUsage> usageOn(DateTime at) =>
      container.read(dailyUsageRepositoryProvider).usageOnDay(at);

  /// Сессия режима Study на production-репозиториях (SM-003).
  StudySessionController studySession(StudyMode mode, List<Card> cards) {
    return StudySessionController(
      cards: cards,
      mode: mode,
      scheduler: container.read(schedulerProvider),
      reviewRepository: container.read(reviewRepositoryProvider),
      practiceRepository: container.read(practiceRepositoryProvider),
      clock: () => now,
    )..start();
  }

  /// Остаток дневных лимитов так, как его считает экран сессии (ADR-019 §8).
  Future<RemainingReviewLimits> limitsAt(
    DateTime at, {
    required AppSettings settings,
  }) async {
    final DailyReviewUsage usage = await container
        .read(dailyUsageRepositoryProvider)
        .usageOnDay(at);
    return RemainingReviewLimits.of(
      newLimit: settings.dailyNewLimit,
      reviewLimit: settings.dailyReviewLimit,
      usage: usage,
    );
  }

  Future<ReviewSessionEngine> startSession(
    DateTime at, {
    required AppSettings settings,
  }) async {
    final List<Card> cards = await container
        .read(cardRepositoryProvider)
        .cardsByDeck('deck-1');
    final RemainingReviewLimits limits = await limitsAt(at, settings: settings);
    final ReviewSessionEngine engine = ReviewSessionEngine(
      cards: cards,
      scheduler: container.read(schedulerProvider),
      reviewRepository: container.read(reviewRepositoryProvider),
      clock: () => at,
      newLimit: limits.newCards,
      reviewLimit: limits.reviews,
    );
    engine.start();
    return engine;
  }

  /// Classic-сессия с управляемыми часами (без дневных лимитов).
  ReviewSessionEngine startSessionWithClock(
    List<Card> cards,
    DateTime Function() clock,
  ) {
    final ReviewSessionEngine engine = ReviewSessionEngine(
      cards: cards,
      scheduler: container.read(schedulerProvider),
      reviewRepository: container.read(reviewRepositoryProvider),
      clock: clock,
    );
    engine.start();
    return engine;
  }

  test('граф провайдеров: расход дня читается из drift', () {
    expect(
      container.read(dailyUsageRepositoryProvider),
      isA<DriftDailyUsageRepository>(),
    );
  });

  test(
    'L45: вторая сессия того же дня не получает новых сверх лимита',
    () async {
      await seedDeck();
      await seedNewCards(5);
      final AppSettings settings = AppSettings.defaults.copyWith(
        dailyNewLimit: 2,
        dailyReviewLimit: 0,
      );

      final RemainingReviewLimits first = await limitsAt(
        now,
        settings: settings,
      );
      expect(first.newCards, 2, reason: 'в начале дня доступно 2 новых');

      final ReviewSessionEngine session1 = await startSession(
        now,
        settings: settings,
      );
      expect(
        session1.state.total,
        2,
        reason: 'первая сессия дня берёт 2 новых',
      );
      session1.reveal();
      expect(await session1.rate(Rating.good), isTrue);
      session1.reveal();
      expect(await session1.rate(Rating.good), isTrue);
      expect(await db.select(db.reviewLogs).get(), hasLength(2));

      // Повторное открытие сессии в тот же день — остаток дня уже израсходован.
      final RemainingReviewLimits second = await limitsAt(
        now,
        settings: settings,
      );
      expect(
        second.newCards,
        0,
        reason: 'L45: расход дня (2 из 2) должен уменьшать остаток',
      );

      final ReviewSessionEngine session2 = await startSession(
        now,
        settings: settings,
      );
      expect(
        session2.state.total,
        0,
        reason: 'L45: до этого две сессии подряд давали по 20 новых каждая',
      );
    },
  );

  test('новый календарный день — полный лимит снова', () async {
    await seedDeck();
    await seedNewCards(5);
    final AppSettings settings = AppSettings.defaults.copyWith(
      dailyNewLimit: 2,
      dailyReviewLimit: 0,
    );

    final ReviewSessionEngine session1 = await startSession(
      now,
      settings: settings,
    );
    expect(session1.state.total, 2);
    session1.reveal();
    await session1.rate(Rating.good);
    session1.reveal();
    await session1.rate(Rating.good);

    final DateTime tomorrow = now.add(const Duration(days: 1));
    final RemainingReviewLimits limits = await limitsAt(
      tomorrow,
      settings: settings,
    );
    expect(
      limits.newCards,
      2,
      reason: 'вчерашние оценки не расходуют новый день',
    );

    final ReviewSessionEngine session2 = await startSession(
      tomorrow,
      settings: settings,
    );
    final List<Card> newInQueue = session2.state.items
        .map((ReviewSessionItem item) => item.card)
        .where((Card card) => card.state == CardState.newCard)
        .toList(growable: false);
    expect(
      newInQueue,
      hasLength(2),
      reason: 'новых в очереди — ровно лимит дня',
    );
  });

  test('дневной лимит повторных накапливается между сессиями', () async {
    await seedDeck();
    await seedDueCard(id: 'due-1', hoursAgo: 3);
    await seedDueCard(id: 'due-2', hoursAgo: 2);
    await seedDueCard(id: 'due-3', hoursAgo: 1);
    final AppSettings settings = AppSettings.defaults.copyWith(
      dailyNewLimit: 0,
      dailyReviewLimit: 1,
    );

    final ReviewSessionEngine session1 = await startSession(
      now,
      settings: settings,
    );
    expect(session1.state.total, 1, reason: 'лимит повторных — 1 за сессию');
    session1.reveal();
    expect(await session1.rate(Rating.good), isTrue);

    final RemainingReviewLimits limits = await limitsAt(
      now,
      settings: settings,
    );
    expect(limits.reviews, 0, reason: 'повторные дня израсходованы');

    final ReviewSessionEngine session2 = await startSession(
      now,
      settings: settings,
    );
    expect(
      session2.state.total,
      0,
      reason: 'остальные due ждут следующих суток',
    );
  });

  test('undo возвращает расход дня (журнал — источник истины)', () async {
    await seedDeck();
    await seedNewCards(3);
    final AppSettings settings = AppSettings.defaults.copyWith(
      dailyNewLimit: 1,
      dailyReviewLimit: 0,
    );

    final ReviewSessionEngine session = await startSession(
      now,
      settings: settings,
    );
    expect(session.state.total, 1);
    session.reveal();
    expect(await session.rate(Rating.good), isTrue);
    expect(
      (await limitsAt(now, settings: settings)).newCards,
      0,
      reason: 'новая карточка израсходовала лимит дня',
    );

    expect(await session.undo(), isTrue);
    expect(
      (await limitsAt(now, settings: settings)).newCards,
      1,
      reason: 'откат удалил лог — расход дня вернулся',
    );
  });

  test('0 в настройках — без лимита: очередь не зависит от журнала', () async {
    await seedDeck();
    await seedNewCards(4);
    final AppSettings settings = AppSettings.defaults.copyWith(
      dailyNewLimit: 0,
      dailyReviewLimit: 0,
    );

    final RemainingReviewLimits limits = await limitsAt(
      now,
      settings: settings,
    );
    expect(limits.newCards, isNull, reason: '0 — лимита нет, а не «исчерпан»');
    expect(limits.reviews, isNull);

    final ReviewSessionEngine session = await startSession(
      now,
      settings: settings,
    );
    expect(session.state.total, 4);
    session.reveal();
    await session.rate(Rating.good);

    final ReviewSessionEngine again = await startSession(
      now,
      settings: settings,
    );
    expect(
      again.state.total,
      3,
      reason: 'без лимита очередь не обрезается, но оценённая карточка ушла',
    );
  });

  // ADR-028 (итерация 7.12, owner-note): пак карточек, созданный сегодня,
  // должен открываться сразу после исчерпания дневного лимита.
  test(
    'боевой граф: сегодняшние карточки не блокируются исчерпанным лимитом',
    () async {
      await seedDeck();
      await seedNewReviews(now, 20);
      final AppSettings settings = AppSettings.defaults.copyWith(
        dailyNewLimit: 20,
        dailyReviewLimit: 0,
      );

      // Карточки созданы «сейчас» — в текущий локальный день.
      for (int index = 0; index < 2; index++) {
        await container
            .read(cardRepositoryProvider)
            .createCards(
              deckId: 'deck-1',
              draft: CardDraft(front: 'Свежая $index', back: 'Ответ $index'),
              now: now.add(Duration(seconds: index)),
            );
      }
      final RemainingReviewLimits limits = await limitsAt(
        now,
        settings: settings,
      );
      expect(limits.newCards, 0, reason: 'дневной лимит новых израсходован');

      final ReviewSessionEngine session = await startSession(
        now,
        settings: settings,
      );
      expect(
        session.state.total,
        2,
        reason: 'только что созданные карточки доступны сразу',
      );
      expect(
        session.state.items.every(
          (ReviewSessionItem item) => item.card.state == CardState.newCard,
        ),
        isTrue,
      );

      // Оценка расходует лимит дня, но карточка уже в сессии.
      session.reveal();
      expect(await session.rate(Rating.good), isTrue);
      expect((await limitsAt(now, settings: settings)).newCards, 0);
    },
  );

  test(
    'боевой граф: вчерашние новые при исчерпанном лимите по-прежнему ждут',
    () async {
      await seedDeck();
      await seedNewReviews(now, 20);
      await seedNewCards(2); // созданы 30 дней назад
      final AppSettings settings = AppSettings.defaults.copyWith(
        dailyNewLimit: 20,
        dailyReviewLimit: 0,
      );

      final ReviewSessionEngine session = await startSession(
        now,
        settings: settings,
      );
      expect(
        session.state.total,
        0,
        reason: 'лимит новых для старых невыученных карточек действует',
      );
    },
  );

  test('продолжение без лимита: очередь не обрезается (ADR-028)', () async {
    await seedDeck();
    await seedNewReviews(now, 20);
    await seedNewCards(3);
    final List<Card> cards = await container
        .read(cardRepositoryProvider)
        .cardsByDeck('deck-1');

    // Пользователь подтвердил «Продолжить без лимита»: лимиты не читаются.
    final ReviewSessionEngine engine = ReviewSessionEngine(
      cards: cards,
      scheduler: container.read(schedulerProvider),
      reviewRepository: container.read(reviewRepositoryProvider),
      clock: () => now,
      newLimit: null,
      reviewLimit: null,
    );
    engine.start();
    expect(engine.state.total, 3);
  });

  // ── SM-003 ──────────────────────────────────────────────────────────────
  // Дневной лимит расходуют только настоящие FSRS-события. Тренировочные
  // строки Test/Typing/TrueFalse (`DriftPracticeRepository`, `scheduled_days`
  // NULL) расписание не меняют и остаток дня не уменьшают.
  for (final StudyMode mode in <StudyMode>[
    StudyMode.test,
    StudyMode.typing,
    StudyMode.trueFalse,
  ]) {
    test(
      'SM-003: ${mode.wireName} по future-due не расходует лимит дня',
      () async {
        await seedDeck();
        await seedFutureDueCard(id: 'future-1');
        final AppSettings settings = AppSettings.defaults.copyWith(
          dailyNewLimit: 1,
          dailyReviewLimit: 1,
        );

        final CardRow before = await cardRow('future-1');
        final StudySessionController session = studySession(
          mode,
          await deckCards(),
        );
        expect(
          session.state.current!.writesFsrs,
          isFalse,
          reason: 'due в будущем — тренировка, FSRS не пишется (ADR-032)',
        );
        expect(
          await session.answer(rating: Rating.good, wasCorrect: true),
          isTrue,
        );

        final ReviewLogRow log = (await db.select(db.reviewLogs).get()).single;
        expect(log.mode, mode.wireName);
        expect(log.scheduledDays, isNull, reason: 'FSRS не планировался');
        expect(log.actualDays, isNull);

        final CardRow after = await cardRow('future-1');
        expect(
          after.fsrsJson,
          before.fsrsJson,
          reason: 'расписание не менялось',
        );
        expect(after.due, before.due);
        expect(after.state, before.state);

        expect(
          await usageNow(),
          DailyReviewUsage.empty,
          reason: 'тренировка не входит в расход дня',
        );
        final RemainingReviewLimits limits = await limitsAt(
          now,
          settings: settings,
        );
        expect(limits.newCards, 1, reason: 'лимит новых не тронут');
        expect(limits.reviews, 1, reason: 'лимит повторных не тронут');

        // Классика того же дня по-прежнему получает свою новую карточку.
        await seedNewCards(1); // создана 30 дней назад — под лимитом
        final ReviewSessionEngine classic = await startSession(
          now,
          settings: settings,
        );
        expect(
          classic.state.total,
          1,
          reason: 'тренировка не должна «съедать» дневной лимит',
        );
      },
    );
  }

  test('SM-003: FSRS-событие из Теста по due-карточке — повторение', () async {
    await seedDeck();
    await seedDueCard(id: 'due-1', hoursAgo: 3);
    final AppSettings settings = AppSettings.defaults.copyWith(
      dailyNewLimit: 0,
      dailyReviewLimit: 1,
    );

    final StudySessionController session = studySession(
      StudyMode.test,
      await deckCards(),
    );
    expect(session.state.current!.writesFsrs, isTrue);
    expect(await session.answer(rating: Rating.good, wasCorrect: true), isTrue);

    final ReviewLogRow log = (await db.select(db.reviewLogs).get()).single;
    expect(log.mode, 'test');
    expect(log.scheduledDays, isNotNull, reason: 'настоящее FSRS-событие');
    expect(log.actualDays, isNotNull, reason: 'карточка уже планировалась');

    final DailyReviewUsage usage = await usageNow();
    expect(usage.newCards, 0);
    expect(usage.repeats, 1);
    expect((await limitsAt(now, settings: settings)).reviews, 0);
  });

  test('SM-003: FSRS-ввод новой карточки из Теста — новая', () async {
    await seedDeck();
    await seedNewCards(1); // создана 30 дней назад
    final AppSettings settings = AppSettings.defaults.copyWith(
      dailyNewLimit: 1,
      dailyReviewLimit: 0,
    );

    final StudySessionController session = studySession(
      StudyMode.test,
      await deckCards(),
    );
    expect(session.state.current!.writesFsrs, isTrue);
    expect(await session.answer(rating: Rating.good, wasCorrect: true), isTrue);

    final ReviewLogRow log = (await db.select(db.reviewLogs).get()).single;
    expect(log.scheduledDays, isNotNull);
    expect(log.actualDays, isNull, reason: 'первое планирование карточки');

    final DailyReviewUsage usage = await usageNow();
    expect(usage.newCards, 1);
    expect(usage.repeats, 0);
    expect((await limitsAt(now, settings: settings)).newCards, 0);
  });

  test('SM-003: Тренировка не расходует лимит и не двигает due', () async {
    await seedDeck();
    await seedDueCard(id: 'due-1', hoursAgo: 3);
    final AppSettings settings = AppSettings.defaults.copyWith(
      dailyNewLimit: 1,
      dailyReviewLimit: 1,
    );
    final CardRow before = await cardRow('due-1');

    final PracticeSessionEngine practice = PracticeSessionEngine(
      cards: await deckCards(),
      practiceRepository: container.read(practiceRepositoryProvider),
      clock: () => now,
    )..start();
    expect(practice.state.total, 1);
    practice.reveal();
    expect(await practice.rate(Rating.good), isTrue);

    final ReviewLogRow log = (await db.select(db.reviewLogs).get()).single;
    expect(log.mode, 'practice');
    expect(log.scheduledDays, isNull);

    expect(await usageNow(), DailyReviewUsage.empty);
    final RemainingReviewLimits limits = await limitsAt(
      now,
      settings: settings,
    );
    expect(limits.newCards, 1);
    expect(limits.reviews, 1);

    // Тренировка не трогает расписание — карточка ждёт классику как due.
    final CardRow after = await cardRow('due-1');
    expect(after.fsrsJson, before.fsrsJson);
    expect(after.due, before.due);
    final ReviewSessionEngine classic = await startSession(
      now,
      settings: settings,
    );
    expect(classic.state.total, 1);
  });

  test(
    'SM-003: смешанная история дня — считаются только FSRS-события',
    () async {
      await seedDeck();
      await seedDueCard(id: 'due-1', hoursAgo: 3);
      await seedFutureDueCard(id: 'future-1');
      final AppSettings settings = AppSettings.defaults.copyWith(
        dailyNewLimit: 2,
        dailyReviewLimit: 2,
      );

      // Тренировки будущей карточки в трёх режимах — ни одна не расходует день.
      final List<Card> futureOnly = <Card>[
        for (final Card card in await deckCards())
          if (card.id == 'future-1') card,
      ];
      for (final StudyMode mode in <StudyMode>[
        StudyMode.test,
        StudyMode.typing,
        StudyMode.trueFalse,
      ]) {
        final StudySessionController session = studySession(mode, futureOnly);
        await session.answer(rating: Rating.good, wasCorrect: true);
      }
      expect(await usageNow(), DailyReviewUsage.empty);
      expect(await db.select(db.reviewLogs).get(), hasLength(3));

      // Настоящее FSRS-повторение due-карточки в тот же день.
      final ReviewSessionEngine classic = await startSession(
        now,
        settings: settings,
      );
      expect(classic.state.total, 1);
      classic.reveal();
      expect(await classic.rate(Rating.good), isTrue);

      final DailyReviewUsage usage = await usageNow();
      expect(usage.newCards, 0);
      expect(
        usage.repeats,
        1,
        reason: 'только классика, а не 4 строки журнала',
      );
      final RemainingReviewLimits limits = await limitsAt(
        now,
        settings: settings,
      );
      expect(limits.newCards, 2);
      expect(limits.reviews, 1);
    },
  );

  test('SM-003: повтор тренировочной ошибки не расходует лимит', () async {
    // Retry (этап 4, SM-002): первоначальная future-due карточка — тренировка
    // режима (`mode=test`), повтор ошибки — тренировочная запись `mode=practice`.
    // Обе строки без `scheduled_days`, поэтому день не расходуется.
    await seedDeck();
    await seedFutureDueCard(id: 'future-1');

    final StudySessionController session = studySession(
      StudyMode.test,
      await deckCards(),
    );
    await session.answer(rating: Rating.again, wasCorrect: false);
    expect(session.wrongCards, hasLength(1));
    expect(await usageNow(), DailyReviewUsage.empty);

    session.repeatMistakes();
    expect(session.state.total, 1);
    expect(session.state.current!.writesFsrs, isFalse);
    await session.answer(rating: Rating.good, wasCorrect: true);

    final List<ReviewLogRow> logs = await db.select(db.reviewLogs).get();
    expect(logs, hasLength(2));
    expect(
      logs.every((ReviewLogRow row) => row.scheduledDays == null),
      isTrue,
      reason: 'обе строки — тренировка (без FSRS-интервала)',
    );
    expect(logs.map((ReviewLogRow row) => row.mode), <String>[
      'test',
      'practice',
    ], reason: 'первоначальная — режима, Retry — тренировочная (ADR-025)');
    expect(await usageNow(), DailyReviewUsage.empty);
  });

  // ── TG-03 / F-09 (решение владельца A) ──────────────────────────────────
  // Одна новая карточка проходит Learning: каждая фактическая FSRS-оценка —
  // отдельная строка `review_logs`. Первая оценка — `new`, последующие —
  // `repeat`; дневной расход считает события, а не уникальные карточки
  // (ADR-019 §10, RM-09). Тест идёт через production-движок, Drift-репозиторий
  // и production-граф провайдеров: регрессия SQL-предиката или классификации
  // new/repeat ломает именно эти ожидания.
  group('TG-03 / F-09: Learning-шаги одной карточки (решение A)', () {
    test(
      'одна новая карточка с двумя Learning-шагами — 1 new + 2 repeat',
      () async {
        await seedDeck();
        await seedNewCards(1);
        final List<Card> cards = await deckCards();
        expect(cards, hasLength(1));
        final String cardId = cards.single.id;

        DateTime clock = now;
        final ReviewSessionEngine engine = startSessionWithClock(
          cards,
          () => clock,
        );
        expect(engine.state.total, 1);

        engine.reveal();
        expect(await engine.rate(Rating.again), isTrue);
        expect(
          (await usageOn(clock)).newCards,
          1,
          reason: 'первая FSRS-оценка новой карточки — new',
        );

        // Два повтора Learning той же карточки: каждый — отдельное событие.
        for (int step = 2; step <= 3; step++) {
          clock = clock.add(const Duration(minutes: 2));
          engine.refresh();
          expect(
            engine.state.current?.card.id,
            cardId,
            reason: 'шаг $step должен предъявить ту же карточку',
          );
          engine.reveal();
          expect(await engine.rate(Rating.again), isTrue);
          expect(
            (await usageOn(clock)).repeats,
            step - 1,
            reason: 'шаг $step — repeat, а не новая карточка',
          );
        }

        final List<ReviewLogRow> logs =
            (await db.select(db.reviewLogs).get()).toList()..sort(
              (ReviewLogRow a, ReviewLogRow b) =>
                  a.reviewedAt.compareTo(b.reviewedAt),
            );
        expect(logs, hasLength(3), reason: 'одна оценка — одна FSRS-строка');
        expect(logs.every((ReviewLogRow row) => row.cardId == cardId), isTrue);
        expect(
          logs.every((ReviewLogRow row) => row.scheduledDays != null),
          isTrue,
          reason: 'все три записи — настоящие FSRS-события',
        );
        expect(logs.every((ReviewLogRow row) => row.mode == 'classic'), isTrue);
        expect(
          logs.first.actualDays,
          isNull,
          reason: 'только первое событие вводит карточку',
        );
        expect(
          logs.skip(1).every((ReviewLogRow row) => row.actualDays != null),
          isTrue,
          reason: 'Learning-шаги — повторные события',
        );
        expect(
          logs.where((ReviewLogRow row) => row.actualDays == null),
          hasLength(1),
          reason: 'три события не превращаются в три новые карточки',
        );

        expect(
          await usageOn(clock),
          const DailyReviewUsage(newCards: 1, repeats: 2),
        );
        expect(engine.state.repeatSteps, 2);
        final CardRow row = await cardRow(cardId);
        expect(row.state, CardState.learning.wireName);
      },
    );

    test(
      'история первой карточки не смешивается с другой новой карточкой',
      () async {
        await seedDeck();
        await seedNewCards(2);
        final List<Card> cards = await deckCards();
        expect(cards, hasLength(2));

        DateTime clock = now;
        final ReviewSessionEngine engine = startSessionWithClock(
          cards,
          () => clock,
        );
        expect(engine.state.total, 2);

        // Первая — Again (new + Learning), вторая — Easy (new + Review).
        final String firstId = engine.state.current!.card.id;
        engine.reveal();
        expect(await engine.rate(Rating.again), isTrue);
        final String secondId = engine.state.current!.card.id;
        expect(secondId, isNot(firstId));
        engine.reveal();
        expect(await engine.rate(Rating.easy), isTrue);
        expect(engine.state.pendingRepeatCount, 1);

        // Два Learning-шага только первой карточки.
        for (int step = 1; step <= 2; step++) {
          clock = clock.add(const Duration(minutes: 2));
          engine.refresh();
          expect(engine.state.current?.card.id, firstId);
          engine.reveal();
          expect(await engine.rate(Rating.again), isTrue);
        }

        final List<ReviewLogRow> logs = await db.select(db.reviewLogs).get();
        final List<ReviewLogRow> firstLogs = logs
            .where((ReviewLogRow row) => row.cardId == firstId)
            .toList();
        final List<ReviewLogRow> secondLogs = logs
            .where((ReviewLogRow row) => row.cardId == secondId)
            .toList();
        expect(firstLogs, hasLength(3));
        expect(secondLogs, hasLength(1));
        expect(
          firstLogs.where((ReviewLogRow row) => row.actualDays == null),
          hasLength(1),
          reason: 'у первой карточки ровно одно new-событие',
        );
        expect(
          secondLogs.single.actualDays,
          isNull,
          reason: 'вторая карточка остаётся новой в своей истории',
        );
        expect(
          firstLogs.where((ReviewLogRow row) => row.actualDays != null),
          hasLength(2),
        );
        expect(
          await usageOn(clock),
          const DailyReviewUsage(newCards: 2, repeats: 2),
          reason: '2 карточки new, 2 Learning-шага первой — repeat',
        );
      },
    );
  });
}
