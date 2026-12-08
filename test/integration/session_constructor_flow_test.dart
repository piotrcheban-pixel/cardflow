import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';

import 'package:tezo/data/db/app_database.dart';
import 'package:tezo/data/review/drift_leech_repository.dart';
import 'package:tezo/data/session/drift_session_preset_repository.dart';
import 'package:tezo/data/transfer/media_store.dart';
import 'package:tezo/domain/cards/card.dart';
import 'package:tezo/domain/decks/deck_query.dart';
import 'package:tezo/domain/decks/deck_summary.dart';
import 'package:tezo/domain/review/review.dart';
import 'package:tezo/domain/scheduling/rating.dart';
import 'package:tezo/domain/session/session_builder.dart';
import 'package:tezo/domain/session/session_config.dart';
import 'package:tezo/domain/session/session_origin.dart';
import 'package:tezo/domain/session/session_plan.dart';
import 'package:tezo/domain/session/session_preset.dart';
import 'package:tezo/ui/review/feed_session_engine.dart';
import 'package:tezo/ui/review/review_session_engine.dart';
import 'package:tezo/ui/state/app_providers.dart';

import '../unit/data/db/test_support.dart';

/// Интеграция итерации 6 (SPEC A6.7/A7.19/A7.20, ADR-018) на production-графе
/// `app_providers` и реальной drift-БД: счётчики провалов → сборка плана →
/// пресет в `session_presets` → запись оценок движками классики и ленты.
void main() {
  late AppDatabase db;
  late Directory mediaDirectory;
  late ProviderContainer container;
  final DateTime now = DateTime.utc(2026, 11, 14, 12);
  final int nowMs = now.millisecondsSinceEpoch;

  setUp(() async {
    db = AppDatabase.inMemory();
    mediaDirectory = Directory.systemTemp.createTempSync('cardflow_session_');
    container = ProviderContainer(
      overrides: <Override>[
        appDatabaseProvider.overrideWithValue(db),
        mediaStoreProvider.overrideWithValue(MediaStore(mediaDirectory)),
      ],
    );
    await insertDeckRow(
      db,
      id: 'deck-1',
      name: 'Испанский',
      createdAt: nowMs,
      updatedAt: nowMs,
    );
    await insertDeckRow(
      db,
      id: 'deck-2',
      name: 'Биология',
      createdAt: nowMs,
      updatedAt: nowMs,
    );
  });

  tearDown(() async {
    container.dispose();
    await db.close();
    if (mediaDirectory.existsSync()) {
      mediaDirectory.deleteSync(recursive: true);
    }
  });

  test('граф провайдеров итерации 6: реальные реализации', () {
    expect(
      container.read(sessionPresetRepositoryProvider),
      isA<DriftSessionPresetRepository>(),
    );
    expect(
      container.read(leechRepositoryProvider),
      isA<DriftLeechRepository>(),
    );
  });

  test('пиявки → фильтр плана → оценки классики в порядке плана', () async {
    await insertCardRow(
      db,
      id: 'leech',
      deckId: 'deck-1',
      front: 'Пиявка',
      state: 'review',
      due: nowMs - 3600000,
      createdAt: nowMs,
      updatedAt: nowMs,
    );
    await insertCardRow(
      db,
      id: 'fresh',
      deckId: 'deck-2',
      front: 'Новая',
      createdAt: nowMs + 1000,
      updatedAt: nowMs + 1000,
    );
    for (int index = 0; index < 8; index++) {
      await db
          .into(db.reviewLogs)
          .insert(
            ReviewLogsCompanion.insert(
              id: 'log-$index',
              cardId: 'leech',
              rating: 1,
              reviewedAt: nowMs - index * 1000,
              mode: 'classic',
            ),
          );
    }

    final Map<String, int> counts = await container
        .read(leechRepositoryProvider)
        .failureCounts(deckIds: <String>['deck-1', 'deck-2']);
    expect(counts, <String, int>{'leech': 8});

    final List<DeckSummary> summaries = await container
        .read(deckRepositoryProvider)
        .watchSummaries(query: const DeckQuery())
        .first;
    expect(summaries, hasLength(2));

    final List<Card> cards = <Card>[
      ...await container.read(cardRepositoryProvider).cardsByDeck('deck-1'),
      ...await container.read(cardRepositoryProvider).cardsByDeck('deck-2'),
    ];
    const SessionConfig config = SessionConfig(
      deckIds: <String>['deck-1', 'deck-2'],
      states: <SessionStateFilter>{SessionStateFilter.leeches},
    );
    final List<Card> leeches = SessionBuilder.select(
      cards: cards,
      config: config,
      failureCounts: counts,
      now: now,
    );
    expect(leeches.map((Card card) => card.id), <String>['leech']);

    final SessionPlan plan = SessionBuilder.plan(
      cards: cards,
      config: config.copyWith(
        states: const <SessionStateFilter>{
          SessionStateFilter.leeches,
          SessionStateFilter.newCards,
        },
      ),
      failureCounts: counts,
      now: now,
    );
    expect(plan.cards.map((Card card) => card.id), <String>['leech', 'fresh']);

    final ReviewSessionEngine engine = ReviewSessionEngine(
      cards: plan.cards,
      scheduler: container.read(schedulerProvider),
      reviewRepository: container.read(reviewRepositoryProvider),
      clock: () => now,
      prebuilt: true,
    );
    engine.start();
    expect(engine.state.total, 2);
    expect(engine.state.current!.card.id, 'leech');
    engine.reveal();
    expect(await engine.rate(Rating.good), isTrue);
    expect(engine.state.current!.card.id, 'fresh');

    final List<ReviewLogRow> logs = await db.select(db.reviewLogs).get();
    expect(logs, hasLength(9), reason: '8 провалов + 1 новая оценка');
    final ReviewLogRow latest = logs.reduce(
      (ReviewLogRow a, ReviewLogRow b) => a.reviewedAt > b.reviewedAt ? a : b,
    );
    expect(latest.cardId, 'leech');
    expect(latest.rating, 3);
    expect(latest.mode, reviewModeClassic);
  });

  test(
    'SM-001: Classic-план без future-due; устаревший план не трогает FSRS',
    () async {
      final int dueMs = nowMs - 3600000;
      final int futureMs = nowMs + 2 * 24 * 3600000;
      await insertCardRow(
        db,
        id: 'due',
        deckId: 'deck-1',
        front: 'Просроченная',
        state: 'review',
        due: dueMs,
        createdAt: nowMs,
        updatedAt: nowMs,
      );
      await insertCardRow(
        db,
        id: 'future',
        deckId: 'deck-1',
        front: 'Будущая',
        state: 'review',
        due: futureMs,
        createdAt: nowMs,
        updatedAt: nowMs,
      );
      await insertCardRow(
        db,
        id: 'fresh',
        deckId: 'deck-2',
        front: 'Новая',
        createdAt: nowMs + 1000,
        updatedAt: nowMs + 1000,
      );

      final List<Card> cards = <Card>[
        ...await container.read(cardRepositoryProvider).cardsByDeck('deck-1'),
        ...await container.read(cardRepositoryProvider).cardsByDeck('deck-2'),
      ];
      final SessionPlan plan = SessionBuilder.plan(
        cards: cards,
        config: const SessionConfig(deckIds: <String>['deck-1', 'deck-2']),
        failureCounts: const <String, int>{},
        now: now,
      );
      expect(plan.cards.map((Card card) => card.id), <String>['due', 'fresh']);

      // Устаревший/ошибочный план с future-due: движок не доверяет prebuilt и
      // повторно подтверждает доступность по своим часам.
      final Card futureCard = cards.singleWhere(
        (Card card) => card.id == 'future',
      );
      final SessionPlan stalePlan = SessionPlan(
        cards: <Card>[futureCard, ...plan.cards],
        origin: SessionOrigin.constructor,
      );
      final ReviewSessionEngine engine = ReviewSessionEngine(
        cards: stalePlan.cards,
        scheduler: container.read(schedulerProvider),
        reviewRepository: container.read(reviewRepositoryProvider),
        clock: () => now,
        prebuilt: true,
      )..start();

      expect(engine.state.total, 2);
      expect(engine.state.current!.card.id, 'due');
      // Обе карточки без `fsrs_json` планировщик считает новыми; Easy переводит
      // их в Review, поэтому динамическая очередь Learning/Relearning (SM-007)
      // не оставляет ожидающих шагов и сессия завершается.
      engine.reveal();
      expect(await engine.rate(Rating.easy), isTrue);
      expect(engine.state.current!.card.id, 'fresh');
      engine.reveal();
      expect(await engine.rate(Rating.easy), isTrue);
      expect(engine.state.isCompleted, isTrue);

      final List<ReviewLogRow> logs = await db.select(db.reviewLogs).get();
      expect(logs.map((ReviewLogRow log) => log.cardId).toSet(), <String>{
        'due',
        'fresh',
      });
      expect(
        logs.any((ReviewLogRow log) => log.cardId == 'future'),
        isFalse,
        reason: 'FSRS review log для future-due не создан',
      );
      final CardRow futureRow = await (db.select(
        db.cards,
      )..where((t) => t.id.equals('future'))).getSingle();
      expect(futureRow.due, futureMs, reason: 'due future-карточки не изменён');
      expect(futureRow.fsrsJson, isNull, reason: 'FSRS-состояние не создано');
      expect(futureRow.state, 'review', reason: 'состояние не изменено');
    },
  );

  test(
    'F-07/RM-08: устаревший план с suspended не показывает и не пишет карточку',
    () async {
      await insertCardRow(
        db,
        id: 'suspended',
        deckId: 'deck-1',
        front: 'Приостановленная',
        suspended: 1,
        createdAt: nowMs,
        updatedAt: nowMs,
      );
      await insertCardRow(
        db,
        id: 'due',
        deckId: 'deck-1',
        front: 'Просроченная',
        state: 'review',
        due: nowMs - 3600000,
        createdAt: nowMs,
        updatedAt: nowMs,
      );

      final List<Card> cards = await container
          .read(cardRepositoryProvider)
          .cardsByDeck('deck-1');
      final SessionPlan plan = SessionBuilder.plan(
        cards: cards,
        config: const SessionConfig(deckIds: <String>['deck-1']),
        failureCounts: const <String, int>{},
        now: now,
      );
      expect(plan.cards.map((Card card) => card.id), <String>[
        'due',
      ], reason: 'конструктор уже исключает suspended (ADR-018 §1)');

      // Устаревший/ошибочный план: suspended-карточка добавлена в обход
      // конструктора — движок обязан не доверять плану (F-07).
      final Card suspendedCard = cards.singleWhere(
        (Card card) => card.id == 'suspended',
      );
      final SessionPlan stalePlan = SessionPlan(
        cards: <Card>[suspendedCard, ...plan.cards],
        origin: SessionOrigin.constructor,
      );
      final ReviewSessionEngine engine = ReviewSessionEngine(
        cards: stalePlan.cards,
        scheduler: container.read(schedulerProvider),
        reviewRepository: container.read(reviewRepositoryProvider),
        clock: () => now,
        prebuilt: true,
      )..start();

      expect(engine.state.total, 1);
      expect(engine.state.current!.card.id, 'due');
      engine.reveal();
      expect(await engine.rate(Rating.easy), isTrue);
      expect(engine.state.isCompleted, isTrue);

      final List<ReviewLogRow> logs = await db.select(db.reviewLogs).get();
      expect(logs.map((ReviewLogRow log) => log.cardId), <String>[
        'due',
      ], reason: 'для suspended FSRS review log не создан');
      final CardRow suspendedRow = await (db.select(
        db.cards,
      )..where((t) => t.id.equals('suspended'))).getSingle();
      expect(suspendedRow.suspended, 1, reason: 'приостановка не снята');
      expect(suspendedRow.state, 'new', reason: 'состояние не изменено');
      expect(
        suspendedRow.fsrsJson,
        isNull,
        reason: 'FSRS-состояние не создано',
      );
    },
  );

  test('лента по плану: N — размер пула, циклы не пишут review_logs', () async {
    for (final String id in <String>['one', 'two', 'three']) {
      await insertCardRow(
        db,
        id: id,
        deckId: 'deck-1',
        front: 'Вопрос $id',
        createdAt: nowMs,
        updatedAt: nowMs,
      );
    }
    final SessionPlan plan = SessionBuilder.plan(
      cards: await container.read(cardRepositoryProvider).cardsByDeck('deck-1'),
      config: const SessionConfig(
        deckIds: <String>['deck-1'],
        mode: SessionMode.feed,
        limit: SessionLimit.cards(2),
      ),
      failureCounts: const <String, int>{},
      now: now,
      seed: 9,
    );
    expect(plan.mode, SessionMode.feed);
    expect(plan.cards, hasLength(2), reason: 'N cards — размер пула');

    final FeedSessionEngine engine = FeedSessionEngine.fromPlan(plan)..start();
    expect(engine.state.poolSize, 2);
    engine.toggleReveal();
    expect(engine.visitAt(0)!.revealed, isTrue);

    // ADR-080: карточка N участий не ограничивает — второй цикл бесконечной
    // ленты не заканчивает сессию и не пишет журнал.
    engine.visit(2);
    expect(engine.state.cycleNumber, 2);
    expect(engine.state.poolSize, 2);
    expect(engine.state.canGoNext, isTrue);
    expect(
      engine.state.current!.revealed,
      isFalse,
      reason: 'новое посещение начинается закрытым',
    );

    expect(await db.select(db.reviewLogs).get(), isEmpty);
    final CardRow one = await (db.select(
      db.cards,
    )..where((t) => t.id.equals('one'))).getSingle();
    expect(one.state, 'new', reason: 'состояние не изменилось');
    expect(one.fsrsJson, isNull, reason: 'FSRS-состояние не создано');
  });

  test('пресет: сохранение, чтение, бюджет времени и удаление', () async {
    final sessionPresetRepository = container.read(
      sessionPresetRepositoryProvider,
    );
    const SessionConfig config = SessionConfig(
      deckIds: <String>['deck-1', 'deck-2'],
      tags: <String>{'даты'},
      mode: SessionMode.feed,
      limit: SessionLimit.minutes(10),
      shuffle: true,
      interleave: true,
      warmup: true,
    );

    final SessionPreset saved = await sessionPresetRepository.savePreset(
      name: 'Вечер',
      config: config,
      createdAt: now,
    );
    expect(saved.id, isNotEmpty);

    final List<SessionPreset> presets = await sessionPresetRepository.presets();
    expect(presets.single, saved);
    expect(presets.single.config, config);

    final SessionPlan plan = SessionBuilder.plan(
      cards: const <Card>[],
      config: presets.single.config,
      failureCounts: const <String, int>{},
      now: now,
    );
    expect(plan.timeBudget, const Duration(minutes: 10));

    await sessionPresetRepository.deletePreset(saved.id);
    expect(await sessionPresetRepository.presets(), isEmpty);
  });
}
