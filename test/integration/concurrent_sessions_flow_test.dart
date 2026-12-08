// TG-18 / RM-16: одновременная запись двух сессий в одной БД.
//
// Пробел из `TEST_COVERAGE_REVIEW.md`: «архитектурно невозможно в UI, но
// контракт БД не закреплён». Продуктового контракта на две одновременные
// сессии в ADR нет, поэтому тест НЕ изобретает его. Он закрепляет только ту
// часть, которая следует из уже принятой транзакционности каждой оценки
// (ADR-008): две независимые сессии по разным карточкам не теряют записи друг
// друга, дневной расход и статистика видят оба события, Undo одной сессии не
// трогает карточку и журнал другой.
//
// Семантика одновременной оценки ОДНОЙ карточки двумя сессиями продуктово не
// определена (в UI недостижима) и здесь намеренно не проверяется — см.
// `IMPLEMENTATION_RM16_RESIDUAL_TG.md` §TG-18.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';

import 'package:tezo/data/db/app_database.dart';
import 'package:tezo/data/transfer/media_store.dart';
import 'package:tezo/domain/cards/card.dart';
import 'package:tezo/domain/review/daily_limits.dart';
import 'package:tezo/domain/scheduling/rating.dart';
import 'package:tezo/domain/scheduling/scheduling_card.dart';
import 'package:tezo/domain/statistics/statistics.dart';
import 'package:tezo/domain/study/study_mode.dart';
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
    mediaDirectory = Directory.systemTemp.createTempSync(
      'cardflow_concurrent_',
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

  Future<void> seedDueCard(String id) async {
    final DateTime due = now.subtract(const Duration(hours: 5)).toUtc();
    final SchedulingCard scheduling = SchedulingCard(
      cardId: id,
      state: CardState.review,
      stability: 60,
      difficulty: 5,
      due: due,
      lastReview: due.subtract(const Duration(days: 10)),
    );
    await insertCardRow(
      db,
      id: id,
      deckId: 'deck-1',
      front: 'Вопрос $id',
      back: 'Ответ $id',
      state: CardState.review.wireName,
      due: due.millisecondsSinceEpoch,
      fsrsJson: jsonEncode(scheduling.toJson()),
      createdAt: created.millisecondsSinceEpoch,
      updatedAt: created.millisecondsSinceEpoch,
    );
  }

  Future<Card> card(String id) async {
    final List<Card> cards = await container
        .read(cardRepositoryProvider)
        .cardsByDeck('deck-1');
    return cards.singleWhere((Card value) => value.id == id);
  }

  Future<List<ReviewLogRow>> logs() => db.select(db.reviewLogs).get();

  Future<DailyReviewUsage> usage() =>
      container.read(dailyUsageRepositoryProvider).usageOnDay(now);

  Future<StatisticsSnapshot> statistics() async {
    container.invalidate(statisticsProvider);
    return container.read(statisticsProvider.future);
  }

  StudySessionController session(
    String cardId,
    StudyMode mode,
    List<Card> cards,
  ) {
    return StudySessionController(
      cards: cards,
      mode: mode,
      scheduler: container.read(schedulerProvider),
      reviewRepository: container.read(reviewRepositoryProvider),
      practiceRepository: container.read(practiceRepositoryProvider),
      clock: () => now,
    )..start();
  }

  test(
    'две сессии по разным карточкам: обе записи целы, Undo изолирован',
    () async {
      await seedDeck();
      await seedDueCard('card-1');
      await seedDueCard('card-2');
      final Card previous1 = await card('card-1');
      final Card previous2 = await card('card-2');

      final StudySessionController first = session(
        'card-1',
        StudyMode.test,
        <Card>[previous1],
      );
      final StudySessionController second = session(
        'card-2',
        StudyMode.typing,
        <Card>[previous2],
      );

      // Обе сессии пишут одновременно; транзакции Drift сериализуются.
      final List<bool> written = await Future.wait<bool>(<Future<bool>>[
        first.answer(rating: Rating.good, wasCorrect: true),
        second.answer(rating: Rating.again, wasCorrect: false),
      ]);
      expect(written, <bool>[true, true]);

      final List<ReviewLogRow> concurrentLogs = await logs();
      expect(concurrentLogs, hasLength(2));
      expect(
        concurrentLogs.where((ReviewLogRow row) => row.scheduledDays != null),
        hasLength(2),
        reason: 'обе оценки — настоящие FSRS-события',
      );
      expect(
        concurrentLogs.map((ReviewLogRow row) => row.cardId).toSet(),
        <String>{'card-1', 'card-2'},
        reason: 'запись одной сессии не подменила запись другой',
      );
      expect(
        concurrentLogs.map((ReviewLogRow row) => row.mode).toSet(),
        <String>{StudyMode.test.wireName, StudyMode.typing.wireName},
      );

      final Card after1 = await card('card-1');
      final Card after2 = await card('card-2');
      expect(after1.fsrsJson, isNot(previous1.fsrsJson));
      expect(after2.fsrsJson, isNot(previous2.fsrsJson));
      expect(after1.state, CardState.review);
      expect(after2.state, CardState.relearning);

      expect(await usage(), const DailyReviewUsage(repeats: 2));
      final StatisticsSnapshot concurrentStats = await statistics();
      expect(concurrentStats.totalReviewsYear, 2);
      expect(concurrentStats.reviews30, 2);
      expect(concurrentStats.remembered30, 1);
      expect(concurrentStats.retention30, closeTo(0.5, 1e-9));

      // Undo первой сессии не должен затронуть вторую карточку и её журнал.
      final Card secondBeforeUndo = after2;
      expect(await first.undo(), isTrue);
      expect(await card('card-1'), previous1);
      expect(await card('card-2'), equals(secondBeforeUndo));
      expect(await logs(), hasLength(1));
      expect((await logs()).single.cardId, 'card-2');
      expect(await usage(), const DailyReviewUsage(repeats: 1));
      expect((await statistics()).reviews30, 1);

      // Undo второй возвращает исходное состояние обеих карточек.
      expect(await second.undo(), isTrue);
      expect(await logs(), isEmpty);
      expect(await card('card-1'), previous1);
      expect(await card('card-2'), previous2);
      expect(await usage(), DailyReviewUsage.empty);
      final StatisticsSnapshot emptyStats = await statistics();
      expect(emptyStats.reviews30, 0);
      expect(emptyStats.totalReviewsYear, 0);

      first.dispose();
      second.dispose();
    },
  );
}
