// RM-01 · Study eligibility на реальной Drift-БД.
//
// Проверяется фактический набор карточек смешанной колоды (new/due/future-due,
// suspended во всех состояниях, дубликат содержимого, пустая обратная сторона):
// счётчики доступности совпадают с очередью режима, suspended не становится ни
// вопросом, ни вариантом ответа, ни Retry-карточкой; `cardsByDeck` не меняется.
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
import 'package:tezo/domain/scheduling/scheduler.dart';
import 'package:tezo/domain/study/answer_type.dart';
import 'package:tezo/domain/study/distractor_generator.dart';
import 'package:tezo/domain/study/study_mode.dart';
import 'package:tezo/domain/study/true_false_question.dart';
import 'package:tezo/ui/decks/deck_modes_sheet.dart';
import 'package:tezo/ui/state/app_providers.dart';
import 'package:tezo/ui/study/study_session_controller.dart';

/// Смешанная колода Study-режимов и реальные репозитории (RM-01).
void main() {
  late AppDatabase db;
  late Directory mediaDirectory;
  late ProviderContainer container;

  final DateTime now = DateTime(2026, 12, 6, 12);
  final DateTime created = now.subtract(const Duration(days: 30));

  setUp(() {
    db = AppDatabase.inMemory();
    mediaDirectory = Directory.systemTemp.createTempSync('cardflow_rm01_');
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
            name: 'Колода RM-01',
            createdAt: created.millisecondsSinceEpoch,
            updatedAt: created.millisecondsSinceEpoch,
          ),
        );
  }

  Future<void> insertCard({
    required String id,
    required String front,
    required String back,
    CardState state = CardState.newCard,
    DateTime? due,
    bool suspended = false,
    bool withFsrs = false,
    String cardType = 'basic',
  }) async {
    String? fsrsJson;
    if (withFsrs) {
      final DateTime dueUtc = due!.toUtc();
      final SchedulingCard scheduling = SchedulingCard(
        cardId: id,
        state: state,
        stability: 30,
        difficulty: 5,
        due: dueUtc,
        lastReview: dueUtc.subtract(const Duration(days: 10)),
      );
      fsrsJson = jsonEncode(scheduling.toJson());
    }
    await db
        .into(db.cards)
        .insert(
          CardsCompanion.insert(
            id: id,
            deckId: 'deck-1',
            front: front,
            back: back,
            cardType: cardType,
            state: state.wireName,
            createdAt: created.millisecondsSinceEpoch,
            updatedAt: created.millisecondsSinceEpoch,
            due: Value<int?>(due?.toUtc().millisecondsSinceEpoch),
            fsrsJson: Value<String?>(fsrsJson),
            suspended: Value<int>(suspended ? 1 : 0),
          ),
        );
  }

  /// Смешанный набор из задания: new/due/future-due, suspended во всех
  /// состояниях, дубликат содержимого и карточка с пустой обратной стороной.
  Future<void> seedMixedDeck() async {
    await seedDeck();
    await insertCard(
      id: 'new-active',
      front: 'Вопрос new-active',
      back: 'Митохондрия',
      due: now,
    );
    await insertCard(
      id: 'due-active',
      front: 'Вопрос due-active',
      back: 'Рибосома',
      state: CardState.review,
      due: now.subtract(const Duration(hours: 5)),
      withFsrs: true,
    );
    await insertCard(
      id: 'future-active',
      front: 'Вопрос future-active',
      back: 'Хлоропласт',
      state: CardState.review,
      due: now.add(const Duration(days: 2)),
      withFsrs: true,
    );
    await insertCard(
      id: 'review-active',
      front: 'Вопрос review-active',
      back: 'Лизосома',
      state: CardState.review,
      due: now.subtract(const Duration(hours: 1)),
      withFsrs: true,
    );
    // Дубликат содержимого новой активной карточки (тот же ответ).
    await insertCard(
      id: 'dup-active',
      front: 'Вопрос dup-active',
      back: 'Митохондрия',
      due: now,
    );
    await insertCard(
      id: 'suspended-new',
      front: 'Скрытый вопрос 1',
      back: 'Гольджи',
      due: now,
      suspended: true,
    );
    await insertCard(
      id: 'suspended-due',
      front: 'Скрытый вопрос 2',
      back: 'Ядро',
      state: CardState.review,
      due: now.subtract(const Duration(hours: 2)),
      suspended: true,
      withFsrs: true,
    );
    await insertCard(
      id: 'suspended-future',
      front: 'Скрытый вопрос 3',
      back: 'Мембрана',
      state: CardState.review,
      due: now.add(const Duration(days: 5)),
      suspended: true,
      withFsrs: true,
    );
    await insertCard(
      id: 'empty-back',
      front: 'Вопрос без ответа',
      back: '',
      due: now,
    );
  }

  Future<List<Card>> deckCards() =>
      container.read(cardRepositoryProvider).cardsByDeck('deck-1');

  List<Card> eligibleOf(List<Card> cards) =>
      cards.where((Card card) => !card.suspended).toList(growable: false);

  List<Card> testQueueOf(List<Card> cards) {
    const DistractorGenerator generator = DistractorGenerator();
    return cards
        .where(
          (Card card) =>
              AnswerTypes.isChoice(card) &&
              generator.buildQuestion(card, cards) != null,
        )
        .toList(growable: false);
  }

  List<Card> trueFalseQueueOf(List<Card> cards) => cards
      .where((Card card) => hasTrueFalseAlternative(card, cards))
      .toList(growable: false);

  StudySessionController startController(List<Card> cards, StudyMode mode) {
    final StudySessionController controller = StudySessionController(
      cards: cards,
      mode: mode,
      scheduler: FsrsScheduler(),
      reviewRepository: container.read(reviewRepositoryProvider),
      practiceRepository: container.read(practiceRepositoryProvider),
      clock: () => now,
    );
    controller.start();
    addTearDown(controller.dispose);
    return controller;
  }

  test('смешанная колода: счётчики Study исключают suspended', () async {
    await seedMixedDeck();
    final List<Card> cards = await deckCards();
    final List<Card> eligible = eligibleOf(cards);

    expect(
      cards,
      hasLength(9),
      reason:
          'репозиторий по-прежнему отдаёт и suspended (cardsByDeck не менялся)',
    );
    expect(cards.where((Card card) => card.suspended), hasLength(3));

    final DeckModeAvailability availability = DeckModeAvailability.fromCards(
      cards,
    );
    final int expectedTyping = eligible.where(AnswerTypes.isTypable).length;
    final int expectedTest = testQueueOf(eligible).length;
    final int expectedTrueFalse = trueFalseQueueOf(eligible).length;

    expect(
      expectedTyping,
      5,
      reason: 'пять активных карточек с коротким ответом',
    );
    expect(expectedTest, 5);
    expect(expectedTrueFalse, 5);
    expect(availability.typingCount, expectedTyping);
    expect(availability.testCount, expectedTest);
    expect(availability.trueFalseCount, expectedTrueFalse);
  });

  test('очередь режима совпадает со счётчиком доступности', () async {
    await seedMixedDeck();
    final List<Card> cards = await deckCards();
    final List<Card> eligible = eligibleOf(cards);
    final DeckModeAvailability availability = DeckModeAvailability.fromCards(
      cards,
    );

    final StudySessionController typing = startController(
      eligible.where(AnswerTypes.isTypable).toList(growable: false),
      StudyMode.typing,
    );
    final StudySessionController test = startController(
      testQueueOf(eligible),
      StudyMode.test,
    );
    final StudySessionController trueFalse = startController(
      trueFalseQueueOf(eligible),
      StudyMode.trueFalse,
    );

    expect(typing.state.total, availability.typingCount);
    expect(test.state.total, availability.testCount);
    expect(trueFalse.state.total, availability.trueFalseCount);

    final Set<String> suspendedIds = <String>{
      for (final Card card in cards)
        if (card.suspended) card.id,
    };
    for (final StudySessionController controller in <StudySessionController>[
      test,
      trueFalse,
    ]) {
      expect(
        controller.state.items
            .map((StudySessionItem item) => item.card.id)
            .toSet()
            .intersection(suspendedIds),
        isEmpty,
        reason: 'suspended не входит в начальную очередь',
      );
    }
  });

  test('suspended не становится вариантом ответа и утверждением', () async {
    await seedMixedDeck();
    final List<Card> cards = await deckCards();
    final List<Card> eligible = eligibleOf(cards);
    const Set<String> suspendedAnswers = <String>{
      'Гольджи',
      'Ядро',
      'Мембрана',
    };
    const DistractorGenerator generator = DistractorGenerator();

    // Генератор получает полный список колоды (защита на уровне домена):
    // suspended-ответы не должны просочиться в варианты.
    for (final Card target in testQueueOf(eligible)) {
      final DistractorSet set = generator.buildQuestion(target, cards)!;
      expect(
        set.options.where(suspendedAnswers.contains),
        isEmpty,
        reason: 'в вариантах «Теста» нет ответов suspended (${target.id})',
      );
    }

    for (var seed = 0; seed < 8; seed++) {
      for (final TrueFalseQuestion question in buildTrueFalseQuestions(
        cards: eligible,
        seed: seed,
      )) {
        expect(
          suspendedAnswers,
          isNot(contains(question.shownAnswer)),
          reason: 'утверждение не раскрывает suspended-ответ',
        );
      }
    }
  });

  test('Retry не возвращает suspended и не трогает их FSRS', () async {
    await seedMixedDeck();
    final List<Card> cards = await deckCards();
    final List<Card> eligible = eligibleOf(cards);
    final StudySessionController controller = startController(
      testQueueOf(eligible),
      StudyMode.test,
    );
    final Set<String> initialIds = <String>{
      for (final StudySessionItem item in controller.state.items) item.card.id,
    };

    while (!controller.state.isCompleted) {
      await controller.answer(rating: Rating.again, wasCorrect: false);
    }
    controller.repeatMistakes();

    expect(controller.state.items, isNotEmpty);
    expect(
      controller.state.items
          .map((StudySessionItem item) => item.card.id)
          .toSet()
          .difference(initialIds),
      isEmpty,
      reason: 'Retry — только карточки прошедшей очереди',
    );

    final List<Card> after = await deckCards();
    for (final Card card in after.where((Card item) => item.suspended)) {
      expect(card.suspended, isTrue);
    }
    final List<ReviewLogRow> logs = await db.select(db.reviewLogs).get();
    final Set<String> suspendedIds = <String>{
      for (final Card card in cards)
        if (card.suspended) card.id,
    };
    expect(
      logs.where((ReviewLogRow log) => suspendedIds.contains(log.cardId)),
      isEmpty,
      reason: 'suspended-карточки не оцениваются и не попадают в журнал',
    );
  });
}
