import 'package:flutter_test/flutter_test.dart';

import 'package:tezo/domain/cards/card.dart';
import 'package:tezo/domain/review/practice_queue.dart';
import 'package:tezo/domain/review/review_queue.dart';
import 'package:tezo/domain/session/session_builder.dart';
import 'package:tezo/domain/session/session_config.dart';
import 'package:tezo/domain/session/session_seed.dart';
import 'package:tezo/domain/study/study_queue.dart';

import '../../../helpers/decks_fakes.dart';

/// P5 (ADR-088): порядок карточек новой сессии перемешивается во всех режимах,
/// перемешивание идёт после фильтрации eligibility и управляется seed-ом.
void main() {
  final DateTime now = DateTime.utc(2026, 12, 8, 12);

  List<Card> deck({int count = 8}) => <Card>[
    for (var index = 0; index < count; index++)
      makeCard(
        id: 'card-$index',
        deckId: 'deck-1',
        front: 'Вопрос $index',
        createdAt: DateTime.utc(2026, 11, 1, 10, index),
      ),
  ];

  List<String> ids(Iterable<Card> cards) => <String>[
    for (final Card card in cards) card.id,
  ];

  group('shuffleForSession', () {
    test('детерминирован по seed и является перестановкой', () {
      final List<Card> cards = deck();
      final List<Card> first = shuffleForSession(cards, 42);
      final List<Card> second = shuffleForSession(cards, 42);
      expect(ids(first), ids(second), reason: 'один seed — один порядок');
      expect(ids(first).toSet(), ids(cards).toSet(), reason: 'та же выборка');
      expect(ids(first).length, cards.length);
    });

    test('разные seed-ы дают разные порядки', () {
      final List<Card> cards = deck();
      expect(
        ids(shuffleForSession(cards, 1)),
        isNot(ids(shuffleForSession(cards, 2))),
      );
      expect(
        ids(shuffleForSession(cards, 7)),
        isNot(ids(shuffleForSession(cards, 8))),
      );
    });

    test('null — без перемешивания, исходный порядок сохраняется', () {
      final List<Card> cards = deck();
      expect(ids(shuffledBySeed(cards, null)), ids(cards));
      expect(ids(shuffledBySeed(cards, 5)), isNot(ids(cards)));
    });

    test('одна карточка и пустой список не ломаются', () {
      expect(shuffleForSession(deck(count: 1), 1), hasLength(1));
      expect(shuffleForSession(const <Card>[], 1), isEmpty);
    });
  });

  group('SessionSeedSource', () {
    test('production-источник не повторяет seed и не отдаёт null', () {
      final SessionSeedSource source = RandomSessionSeedSource();
      final List<int> seeds = <int>[
        for (var index = 0; index < 20; index++) source.nextSeed()!,
      ];
      expect(seeds.every((int seed) => seed >= 0), isTrue);
      expect(seeds.toSet(), hasLength(20), reason: 'новый seed на сессию');
    });

    test('тестовый источник идёт по списку и повторяет последний', () {
      final FixedSessionSeedSource source = FixedSessionSeedSource(<int?>[
        null,
        7,
        8,
      ]);
      expect(source.nextSeed(), isNull);
      expect(source.nextSeed(), 7);
      expect(source.nextSeed(), 8);
      expect(source.nextSeed(), 8);
      expect(source.calls, 4);
    });
  });

  group('ReviewQueue (Classic)', () {
    List<Card> dueDeck() => <Card>[
      for (var index = 0; index < 8; index++)
        makeCard(
          id: 'due-$index',
          deckId: 'deck-1',
          front: 'Просроченный $index',
          state: CardState.review,
          due: now.subtract(Duration(hours: index + 1)),
        ),
    ];

    test('без seed — базовый порядок ADR-008 (due ASC)', () {
      final List<Card> queue = ReviewQueue.build(dueDeck(), now: now);
      // due-7 просрочен сильнее всех — он первый, due-0 — последний.
      expect(ids(queue).first, 'due-7');
      expect(ids(queue).last, 'due-0');
    });

    test('seed перемешивает итоговую очередь, выборка не меняется', () {
      final List<Card> cards = dueDeck();
      final List<Card> base = ReviewQueue.build(cards, now: now);
      final List<Card> one = ReviewQueue.build(cards, now: now, shuffleSeed: 1);
      final List<Card> two = ReviewQueue.build(cards, now: now, shuffleSeed: 2);
      expect(ids(one).toSet(), ids(base).toSet());
      expect(ids(one), isNot(ids(base)));
      expect(ids(one), isNot(ids(two)));
    });
  });

  group('buildStudyQueue (Тест/Ввод/Верно-Неверно)', () {
    test('перемешивает и не берёт suspended', () {
      final List<Card> cards = <Card>[
        ...deck(),
        makeCard(
          id: 'suspended',
          deckId: 'deck-1',
          front: 'Приостановленная',
          suspended: true,
        ),
      ];
      final List<Card> base = buildStudyQueue(cards, now: now);
      final List<Card> one = buildStudyQueue(cards, now: now, shuffleSeed: 1);
      expect(ids(base), isNot(contains('suspended')));
      expect(ids(one), isNot(contains('suspended')));
      expect(ids(one).toSet(), ids(base).toSet());
      expect(ids(one), isNot(ids(base)));
    });
  });

  group('PracticeQueue (Тренировка)', () {
    test('перемешивает и не берёт suspended', () {
      final List<Card> cards = <Card>[
        ...deck(),
        makeCard(
          id: 'suspended',
          deckId: 'deck-1',
          front: 'Приостановленная',
          suspended: true,
        ),
      ];
      final List<Card> base = PracticeQueue.build(cards);
      final List<Card> one = PracticeQueue.build(cards, shuffleSeed: 3);
      final List<Card> two = PracticeQueue.build(cards, shuffleSeed: 4);
      expect(ids(base), isNot(contains('suspended')));
      expect(ids(one).toSet(), ids(base).toSet());
      expect(ids(one), isNot(ids(base)));
      expect(ids(one), isNot(ids(two)));
    });
  });

  // P5 (ADR-088): конструктор сессии перемешивает по умолчанию; seed новой
  // сессии приходит снаружи, `null` — базовый порядок ADR-008.
  group('SessionBuilder (конструктор)', () {
    SessionConfig config({bool shuffle = true}) => SessionConfig(
      deckIds: const <String>['deck-1'],
      limit: const SessionLimit.cards(50),
      shuffle: shuffle,
    );

    List<String> planIds(int? seed, {bool shuffle = true}) => ids(
      SessionBuilder.plan(
        cards: deck(),
        config: config(shuffle: shuffle),
        failureCounts: const <String, int>{},
        now: now,
        seed: seed,
      ).cards,
    );

    test('новый seed — новый порядок, выборка та же', () {
      final List<String> base = planIds(null);
      final List<String> one = planIds(1);
      final List<String> two = planIds(2);
      expect(one.toSet(), base.toSet(), reason: 'состав плана не меняется');
      expect(one, isNot(base), reason: 'seed перемешивает план');
      expect(one, isNot(two), reason: 'новая сессия — новый порядок');
    });

    test('shuffle=false оставляет базовый порядок даже с seed', () {
      expect(planIds(5, shuffle: false), planIds(null, shuffle: false));
    });
  });
}
