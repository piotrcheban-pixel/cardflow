import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';

import 'package:tezo/data/db/app_database.dart';
import 'package:tezo/data/transfer/media_store.dart';
import 'package:tezo/domain/cards/card.dart';
import 'package:tezo/domain/cards/card_draft.dart';
import 'package:tezo/ui/review/feed_session_engine.dart';
import 'package:tezo/ui/state/app_providers.dart';

import '../unit/data/db/test_support.dart';

/// Сквозной сценарий ленты на реальной in-memory drift-БД (ADR-044, ADR-080).
///
/// Лента — свободный просмотр бесконечными циклами: ни листание, ни раскрытие
/// ответа, ни переход между циклами не создают `review_logs` и не меняют
/// `due`/`fsrs_json`/`state` карточек.
void main() {
  late AppDatabase db;
  late Directory mediaDirectory;
  late ProviderContainer container;
  final DateTime createdTime = DateTime.utc(2026, 11, 14, 10);

  setUp(() {
    db = AppDatabase.inMemory();
    mediaDirectory = Directory.systemTemp.createTempSync('cardflow_feed_');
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

  test('циклы ленты не пишут review_logs и не меняют расписание', () async {
    await db
        .into(db.decks)
        .insert(
          DecksCompanion.insert(
            id: 'deck-1',
            name: 'Электротехника',
            createdAt: createdTime.millisecondsSinceEpoch,
            updatedAt: createdTime.millisecondsSinceEpoch,
          ),
        );

    final cardRepository = container.read(cardRepositoryProvider);
    final first = (await cardRepository.createCards(
      deckId: 'deck-1',
      draft: const CardDraft(front: 'Что такое ток?', back: 'Движение заряда'),
      now: createdTime,
    )).single;
    final second = (await cardRepository.createCards(
      deckId: 'deck-1',
      draft: const CardDraft(front: 'Единица напряжения', back: 'Вольт'),
      now: createdTime.add(const Duration(minutes: 1)),
    )).single;

    final cards = await cardRepository.cardsByDeck('deck-1');
    final before = <String, Card>{for (final Card card in cards) card.id: card};

    final FeedSessionEngine engine = FeedSessionEngine(cards: cards, seed: 7)
      ..start();
    expect(engine.state.poolSize, 2);
    expect(
      <String>{engine.visitAt(0)!.card.id, engine.visitAt(1)!.card.id},
      <String>{first.id, second.id},
    );

    // Первый цикл: листание и раскрытие ответа конкретного посещения.
    engine.visit(1);
    engine.toggleReveal();
    expect(engine.state.current!.revealed, isTrue);
    engine.visit(0);
    expect(
      engine.visitAt(1)!.revealed,
      isTrue,
      reason: 'раскрытие хранится по посещению',
    );
    engine.toggleReveal();
    expect(engine.visitAt(0)!.revealed, isTrue);

    // Второй цикл: та же карточка — новое посещение с закрытым ответом.
    final String firstVisitCard = engine.visitAt(0)!.card.id;
    engine.visit(2);
    expect(engine.state.cycleNumber, 2);
    expect(engine.state.current!.card.id, firstVisitCard);
    expect(
      engine.state.current!.revealed,
      isFalse,
      reason: 'новое посещение начинается закрытым',
    );
    engine.visit(0);
    expect(engine.visitAt(0)!.revealed, isTrue);
    expect(engine.visitAt(2)!.revealed, isFalse);

    // Ни одной записи повторения: лента не является классическим повторением.
    expect(await db.select(db.reviewLogs).get(), isEmpty);
    for (final Card original in before.values) {
      final Card after = (await cardRepository.cardById(original.id))!;
      expect(after.due, original.due, reason: 'due не меняется');
      expect(after.fsrsJson, original.fsrsJson, reason: 'FSRS не меняется');
      expect(after.state, original.state, reason: 'состояние не меняется');
      expect(after.suspended, original.suspended);
    }
  });

  test('приостановленная карточка не входит в пул ленты', () async {
    await insertDeckRow(
      db,
      id: 'deck-1',
      name: 'Электротехника',
      createdAt: createdTime.millisecondsSinceEpoch,
      updatedAt: createdTime.millisecondsSinceEpoch,
    );
    await insertCardRow(
      db,
      id: 'active',
      deckId: 'deck-1',
      front: 'Активная',
      createdAt: createdTime.millisecondsSinceEpoch,
      updatedAt: createdTime.millisecondsSinceEpoch,
    );
    await insertCardRow(
      db,
      id: 'paused',
      deckId: 'deck-1',
      front: 'Пауза',
      suspended: 1,
      createdAt: createdTime
          .add(const Duration(minutes: 1))
          .millisecondsSinceEpoch,
      updatedAt: createdTime
          .add(const Duration(minutes: 1))
          .millisecondsSinceEpoch,
    );

    final cards = await container
        .read(cardRepositoryProvider)
        .cardsByDeck('deck-1');
    expect(cards, hasLength(2), reason: 'чтение карточек не фильтрует паузу');

    final FeedSessionEngine engine = FeedSessionEngine(cards: cards, seed: 1)
      ..start();

    expect(engine.state.poolSize, 1);
    expect(engine.state.current!.card.id, 'active');
    final CardRow pausedRow = await (db.select(
      db.cards,
    )..where((t) => t.id.equals('paused'))).getSingle();
    expect(pausedRow.suspended, 1);
    expect(await db.select(db.reviewLogs).get(), isEmpty);
  });

  /// F-10 / RM-12, решение A (2026-12-07): `buriedUntil` не ограничивает
  /// ленту, и лента остаётся свободным просмотром **без FSRS** (SM-011):
  /// показ отложенной карточки не создаёт событий и не трогает расписание.
  test('F10-1/F10-8: buried-карточка в ленте не пишет FSRS', () async {
    await insertDeckRow(
      db,
      id: 'deck-1',
      name: 'Электротехника',
      createdAt: createdTime.millisecondsSinceEpoch,
      updatedAt: createdTime.millisecondsSinceEpoch,
    );
    final int buriedAt = DateTime.utc(2026, 12, 7, 13).millisecondsSinceEpoch;
    await insertCardRow(
      db,
      id: 'buried-future',
      deckId: 'deck-1',
      front: 'Отложенная',
      due: createdTime.millisecondsSinceEpoch,
      buriedUntil: buriedAt,
      createdAt: createdTime.millisecondsSinceEpoch,
      updatedAt: createdTime.millisecondsSinceEpoch,
    );
    await insertCardRow(
      db,
      id: 'plain',
      deckId: 'deck-1',
      front: 'Обычная',
      createdAt: createdTime
          .add(const Duration(minutes: 1))
          .millisecondsSinceEpoch,
      updatedAt: createdTime
          .add(const Duration(minutes: 1))
          .millisecondsSinceEpoch,
    );

    final cards = await container
        .read(cardRepositoryProvider)
        .cardsByDeck('deck-1');
    expect(cards.map((Card card) => card.id).toSet(), <String>{
      'buried-future',
      'plain',
    }, reason: 'чтение карточек не фильтрует buried');

    final FeedSessionEngine engine = FeedSessionEngine(cards: cards, seed: 4)
      ..start();
    expect(engine.state.poolSize, 2);
    expect(
      <String>{engine.visitAt(0)!.card.id, engine.visitAt(1)!.card.id},
      <String>{'buried-future', 'plain'},
      reason: 'решение A: buried-карточка видна в ленте',
    );

    // Листание, раскрытие и переход в следующий цикл — без FSRS-событий.
    engine.toggleReveal();
    engine.visit(1);
    engine.visit(2);
    expect(engine.state.cycleNumber, 2);

    expect(await db.select(db.reviewLogs).get(), isEmpty);
    final CardRow buriedRow = await (db.select(
      db.cards,
    )..where((t) => t.id.equals('buried-future'))).getSingle();
    expect(buriedRow.buriedUntil, buriedAt, reason: 'buried не сбрасывается');
    expect(buriedRow.state, 'new', reason: 'состояние не изменилось');
    expect(buriedRow.fsrsJson, isNull, reason: 'FSRS-состояние не создано');
    expect(
      buriedRow.due,
      createdTime.millisecondsSinceEpoch,
      reason: 'due не пересчитан',
    );
  });
}
