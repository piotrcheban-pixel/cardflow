// SM-012 · «Подбор пар» на реальной Drift-БД: игровой режим не касается FSRS.
//
// Проверяется фактическая проводка production-репозиториев, а не только память
// контроллера:
// - приостановленная карточка не попадает в игру и в результат;
// - серия правильных/неправильных совпадений и завершение не меняют
//   `due`/`fsrs_json`/`state`/`suspended`, не создают `review_logs`
//   (включая тренировочные) и не расходуют дневной лимит;
// - меняются только игровые данные — `app_settings.study.match.best`
//   (JSON v1, ключ колоды); схема БД не меняется;
// - экран Match на реальных репозиториях завершает игру и пишет рекорд один раз.
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart' hide Card;

import 'package:tezo/data/db/app_database.dart';
import 'package:tezo/data/study/drift_match_best_store.dart';
import 'package:tezo/data/transfer/media_store.dart';
import 'package:tezo/domain/cards/card.dart';
import 'package:tezo/domain/cards/card_draft.dart';
import 'package:tezo/domain/review/daily_limits.dart';
import 'package:tezo/domain/scheduling/scheduling_card.dart';
import 'package:tezo/domain/study/match_best_store.dart';
import 'package:tezo/domain/study/match_game.dart';
import 'package:tezo/ui/state/app_providers.dart';
import 'package:tezo/ui/study/match_screen.dart';

import '../helpers/decks_fakes.dart';
import '../helpers/fake_stopwatch.dart';
import '../helpers/pump_app.dart';
import '../helpers/review_fakes.dart';
import '../unit/data/db/test_support.dart';

void main() {
  late AppDatabase db;
  late Directory mediaDirectory;
  late ProviderContainer container;

  final DateTime now = DateTime(2026, 12, 6, 12);
  final DateTime created = now.subtract(const Duration(days: 30));

  setUp(() {
    db = AppDatabase.inMemory();
    mediaDirectory = Directory.systemTemp.createTempSync('cardflow_match_');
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
    await insertDeckRow(
      db,
      id: 'deck-1',
      name: 'Электротехника',
      createdAt: created.millisecondsSinceEpoch,
      updatedAt: created.millisecondsSinceEpoch,
    );
  }

  /// Просроченная карточка в состоянии `review` с согласованным `fsrs_json`.
  Future<void> seedReviewedCard() async {
    final DateTime due = now.subtract(const Duration(hours: 5)).toUtc();
    final SchedulingCard scheduling = SchedulingCard(
      cardId: 'review-1',
      state: CardState.review,
      stability: 60,
      difficulty: 5,
      due: due,
      lastReview: due.subtract(const Duration(days: 10)),
    );
    await insertCardRow(
      db,
      id: 'review-1',
      deckId: 'deck-1',
      front: 'Вопрос review',
      back: 'Ответ review',
      state: CardState.review.wireName,
      fsrsJson: jsonEncode(scheduling.toJson()),
      due: due.millisecondsSinceEpoch,
      createdAt: created.millisecondsSinceEpoch,
      updatedAt: created.millisecondsSinceEpoch,
    );
  }

  /// Карточки, созданные production-репозиторием (state=new, due=now).
  Future<List<Card>> seedNewCards({int count = 5}) async {
    final List<Card> cards = <Card>[];
    for (var index = 0; index < count; index++) {
      final List<Card> createdCards = await container
          .read(cardRepositoryProvider)
          .createCards(
            deckId: 'deck-1',
            draft: CardDraft(front: 'Вопрос $index', back: 'Ответ $index'),
            now: now.add(Duration(minutes: index)),
          );
      cards.add(createdCards.single);
    }
    return cards;
  }

  Future<void> seedPausedCard() async {
    await insertCardRow(
      db,
      id: 'paused',
      deckId: 'deck-1',
      front: 'Приостановленный вопрос',
      back: 'Приостановленный ответ',
      suspended: 1,
      createdAt: now.millisecondsSinceEpoch,
      updatedAt: now.millisecondsSinceEpoch,
    );
  }

  Future<List<Card>> deckCards() =>
      container.read(cardRepositoryProvider).cardsByDeck('deck-1');

  Future<List<CardRow>> cardRows() async {
    final List<CardRow> rows = await db.select(db.cards).get();
    rows.sort((CardRow a, CardRow b) => a.id.compareTo(b.id));
    return rows;
  }

  Future<List<ReviewLogRow>> reviewLogs() => db.select(db.reviewLogs).get();

  Future<DailyReviewUsage> usageOnDay() =>
      container.read(dailyUsageRepositoryProvider).usageOnDay(now);

  Future<String?> bestJson() async {
    final AppSettingRow? row =
        await (db.select(db.appSettings)..where(
              (table) => table.key.equals(DriftMatchBestStore.settingsKey),
            ))
            .getSingleOrNull();
    return row?.valueJson;
  }

  /// Полный проход игры: промах, затем шесть верных пар.
  void playWholeGame(MatchGame game) {
    final MatchTile first = game.tiles.first;
    final MatchTile foreign = game.tiles.firstWhere(
      (MatchTile tile) => tile.cardId != first.cardId,
    );
    expect(game.select(first.index), MatchSelectionResult.selected);
    expect(game.select(foreign.index), MatchSelectionResult.mismatch);
    game.clearMismatch();

    final Set<String> cardIds = game.tiles
        .map((MatchTile tile) => tile.cardId)
        .toSet();
    for (final String cardId in cardIds) {
      final List<MatchTile> pair = game.tiles
          .where((MatchTile tile) => tile.cardId == cardId)
          .toList();
      expect(game.select(pair[0].index), MatchSelectionResult.selected);
      expect(game.select(pair[1].index), MatchSelectionResult.matched);
    }
    expect(game.isCompleted, isTrue);
  }

  test('приостановленная карточка не входит в игру и в рекорд', () async {
    await seedDeck();
    await seedReviewedCard();
    await seedNewCards();
    await seedPausedCard();

    final List<Card> cards = await deckCards();
    expect(cards, hasLength(7), reason: 'чтение колоды не фильтрует паузу');

    final MatchGame game = MatchGame.build(cards: cards, seed: 0);
    expect(game.tiles, hasLength(12));
    expect(
      game.tiles.map((MatchTile tile) => tile.cardId).toSet(),
      isNot(contains('paused')),
    );
    expect(game.isPlayable, isTrue);

    final MatchBestStore store = container.read(matchBestStoreProvider);
    expect(await store.bestMs('deck-1'), isNull);
    await store.saveIfBetter('deck-1', 12000);
    await store.saveIfBetter('deck-1', 15000);
    expect(await store.bestMs('deck-1'), 12000);

    expect(await reviewLogs(), isEmpty);
    final DailyReviewUsage usage = await usageOnDay();
    expect(usage.total, 0);
    expect(await usageOnDay(), usage);
  });

  test('серия совпадений и завершение не меняют FSRS и журнал', () async {
    await seedDeck();
    await seedReviewedCard();
    await seedNewCards();

    final List<Card> before = await deckCards();
    final List<CardRow> rowsBefore = await cardRows();
    final DailyReviewUsage usageBefore = await usageOnDay();

    final MatchGame game = MatchGame.build(cards: before, seed: 0);
    expect(game.isPlayable, isTrue);
    playWholeGame(game);

    final MatchBestStore store = container.read(matchBestStoreProvider);
    await store.saveIfBetter('deck-1', 9000);

    final List<Card> after = await deckCards();
    expect(
      after.map((Card card) => card.id).toList(),
      before.map((Card card) => card.id).toList(),
    );
    for (final Card original in before) {
      final Card current = after.firstWhere(
        (Card card) => card.id == original.id,
      );
      expect(current.due, original.due, reason: 'due не меняется');
      expect(current.fsrsJson, original.fsrsJson, reason: 'FSRS не меняется');
      expect(current.state, original.state, reason: 'state не меняется');
      expect(current.suspended, original.suspended);
      expect(current.buriedUntil, original.buriedUntil);
    }
    expect(await cardRows(), rowsBefore, reason: 'строки карточек не менялись');
    expect(
      await reviewLogs(),
      isEmpty,
      reason: 'ни FSRS-, ни practice-записей',
    );
    expect(
      await usageOnDay(),
      usageBefore,
      reason: 'дневной лимит не тратится',
    );

    expect(await store.bestMs('deck-1'), 9000);
    final String? json = await bestJson();
    expect(json, isNotNull);
    final Map<String, Object?> decoded =
        jsonDecode(json!) as Map<String, Object?>;
    expect(decoded['version'], 1);
    expect((decoded['decks']! as Map<String, Object?>)['deck-1'], 9000);
  });

  testWidgets('экран Match на реальных репозиториях: рекорд один, FSRS цел', (
    WidgetTester tester,
  ) async {
    await seedDeck();
    await seedReviewedCard();
    await seedNewCards();

    final List<Card> cards = await deckCards();
    final List<CardRow> rowsBefore = await cardRows();
    final DailyReviewUsage usageBefore = await usageOnDay();
    final MatchGame game = MatchGame.build(cards: cards, seed: 0);
    expect(game.isPlayable, isTrue);

    final CountingScheduler scheduler = CountingScheduler();
    final FakeReviewRepository reviews = FakeReviewRepository()
      ..previousCard = cards.first;
    final MatchBestStore bestStore = container.read(matchBestStoreProvider);
    final FakeStopwatch watch = FakeStopwatch();

    await tester.pumpWidget(
      appWithRouter(
        overrides: decksOverrides(
          deckRepository: FakeDeckRepository(),
          cardRepository: container.read(cardRepositoryProvider),
          reviewRepository: reviews,
          scheduler: scheduler,
          matchBestStore: bestStore,
        ),
        routes: <GoRoute>[
          GoRoute(
            path: '/decks/deck-1/match',
            builder: (BuildContext context, GoRouterState state) =>
                MatchScreen(deckId: 'deck-1', stopwatch: watch),
          ),
        ],
        initialLocation: '/decks/deck-1/match',
      ),
    );
    await tester.pumpAndSettle();

    Future<void> tap(int index) async {
      final Finder finder = find.byKey(ValueKey<String>('match-tile-$index'));
      if (finder.evaluate().isEmpty) {
        await tester.scrollUntilVisible(
          finder,
          200,
          scrollable: find.byType(GridView),
        );
      } else {
        await tester.ensureVisible(finder);
      }
      await tester.pump();
      await tester.tap(finder);
      await tester.pump();
    }

    final List<String> cardIds = game.tiles
        .map((MatchTile tile) => tile.cardId)
        .toSet()
        .toList();
    final List<MatchTile> firstPair = game.tiles
        .where((MatchTile tile) => tile.cardId == cardIds.first)
        .toList();
    await tap(firstPair[0].index);
    watch.advance(const Duration(milliseconds: 1500));
    await tester.pump(const Duration(milliseconds: 100));
    await tap(firstPair[1].index);

    for (final String cardId in cardIds.skip(1)) {
      final List<MatchTile> pair = game.tiles
          .where((MatchTile tile) => tile.cardId == cardId)
          .toList();
      await tap(pair[0].index);
      await tap(pair[1].index);
    }
    await tester.pumpAndSettle();

    expect(
      find.byKey(const ValueKey<String>('match-completed')),
      findsOneWidget,
    );
    for (var attempt = 0; attempt < 50; attempt++) {
      if (await bestStore.bestMs('deck-1') != null) break;
      await tester.pump(const Duration(milliseconds: 20));
    }
    expect(await bestStore.bestMs('deck-1'), 1500);
    expect(await reviewLogs(), isEmpty);
    expect(await cardRows(), rowsBefore);
    expect(await usageOnDay(), usageBefore);
    expect(scheduler.reviewCalls, 0, reason: 'Match не вызывает Scheduler');
    expect(reviews.ratings, isEmpty, reason: 'Match не пишет ReviewRepository');

    await tester.pumpWidget(const SizedBox.shrink());
    expect(await bestStore.bestMs('deck-1'), 1500);
  });
}
