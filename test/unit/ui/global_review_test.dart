import 'package:flutter_test/flutter_test.dart';

import 'package:tezo/domain/cards/card.dart';
import 'package:tezo/domain/review/daily_limits.dart';
import 'package:tezo/domain/session/session_origin.dart';
import 'package:tezo/domain/session/session_plan.dart';
import 'package:tezo/ui/decks/global_review.dart';

import '../../helpers/decks_fakes.dart';

void main() {
  final DateTime now = DateTime(2026, 12, 5, 12);
  Card due(String id, String deckId, DateTime date) => makeCard(
    id: id,
    deckId: deckId,
    front: 'Вопрос $id',
    state: CardState.review,
    due: date,
  );

  test(
    'due-only, общий порядок ReviewQueue, новые и suspended исключены',
    () async {
      final FakeCardRepository cards = FakeCardRepository(
        cards: <Card>[
          makeCard(
            id: 'new',
            deckId: 'd1',
            front: 'Новая',
            state: CardState.newCard,
            due: now.subtract(const Duration(days: 3)),
          ),
          due('late', 'd1', now.subtract(const Duration(days: 1))),
          due('early', 'd2', now.subtract(const Duration(days: 5))),
          makeCard(
            id: 'suspended',
            deckId: 'd2',
            front: 'Приостановлена',
            state: CardState.review,
            due: now.subtract(const Duration(days: 9)),
            suspended: true,
          ),
        ],
      );
      final GlobalReviewPlanner planner = GlobalReviewPlanner(
        cardRepository: cards,
        readLimits: () async => const RemainingReviewLimits(),
      );

      final SessionPlan? plan = await planner.build(
        deckIds: <String>['d1', 'd2'],
        now: now,
      );
      expect(plan, isNotNull);
      expect(
        plan!.origin,
        SessionOrigin.globalReview,
        reason: 'глобальная очередь — не конструктор и не отдельная колода',
      );
      expect(plan.cards.map((Card card) => card.id), <String>[
        'early',
        'late',
      ], reason: 'сначала самый старый due; новые не входят');
    },
  );

  test('reviewLimit ограничивает общий план; 0 → null', () async {
    final FakeCardRepository cards = FakeCardRepository(
      cards: <Card>[
        due('a', 'd1', now.subtract(const Duration(days: 1))),
        due('b', 'd1', now.subtract(const Duration(days: 2))),
      ],
    );
    final GlobalReviewPlanner one = GlobalReviewPlanner(
      cardRepository: cards,
      readLimits: () async => const RemainingReviewLimits(reviews: 1),
    );
    final SessionPlan? limited = await one.build(
      deckIds: <String>['d1'],
      now: now,
    );
    expect(limited?.cards.single.id, 'b');
    expect(limited?.origin, SessionOrigin.globalReview);

    final GlobalReviewPlanner zero = GlobalReviewPlanner(
      cardRepository: cards,
      readLimits: () async => const RemainingReviewLimits(reviews: 0),
    );
    expect(await zero.build(deckIds: <String>['d1'], now: now), isNull);
  });

  test('пустой список колод и отсутствие due → null', () async {
    final GlobalReviewPlanner empty = GlobalReviewPlanner(
      cardRepository: FakeCardRepository(),
      readLimits: () async => const RemainingReviewLimits(),
    );
    expect(await empty.build(deckIds: const <String>[], now: now), isNull);

    final FakeCardRepository onlyNew = FakeCardRepository(
      cards: <Card>[
        makeCard(id: 'new', deckId: 'd1', front: 'Новая', due: now),
      ],
    );
    final GlobalReviewPlanner planner = GlobalReviewPlanner(
      cardRepository: onlyNew,
      readLimits: () async => const RemainingReviewLimits(),
    );
    expect(await planner.build(deckIds: <String>['d1'], now: now), isNull);
  });
}
