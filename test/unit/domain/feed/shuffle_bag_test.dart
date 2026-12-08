import 'package:flutter_test/flutter_test.dart';

import 'package:tezo/domain/cards/card.dart';
import 'package:tezo/domain/feed/shuffle_bag.dart';

import '../../../helpers/decks_fakes.dart';

/// Shuffle Bag бесконечной ленты (SM-008, ADR-080).
///
/// Инварианты: цикл — перестановка фиксированного пула; повтор внутри цикла
/// невозможен; на границе циклов нет одной и той же карточки подряд (пул > 1);
/// пул из одной карточки повторяется; генерация ленивая и детерминирована
/// seed-ом; порядок запросов не влияет на последовательность.
void main() {
  List<Card> pool(int count, {String deckId = 'deck-1'}) => <Card>[
    for (int index = 0; index < count; index++)
      makeCard(
        id: 'card-$index',
        deckId: deckId,
        front: 'Вопрос $index',
        back: 'Ответ $index',
        createdAt: DateTime.utc(2026, 11, 14, 10, index),
      ),
  ];

  List<String> ids(Iterable<Card> cards) => <String>[
    for (final Card card in cards) card.id,
  ];

  List<String> visits(ShuffleBag bag, int count) => <String>[
    for (int index = 0; index < count; index++) bag.cardAt(index).id,
  ];

  group('перестановка пула', () {
    test('цикл содержит все карточки пула ровно по одному разу', () {
      final ShuffleBag bag = ShuffleBag(pool: pool(5), seed: 1);
      final List<String> first = ids(bag.cycleOrder(0));
      expect(first, hasLength(5));
      expect(first.toSet(), hasLength(5), reason: 'без повторов внутри цикла');
      expect(first.toSet(), ids(pool(5)).toSet(), reason: 'ничего не потеряно');
    });

    test('размер цикла равен размеру пула', () {
      final ShuffleBag bag = ShuffleBag(pool: pool(7), seed: 2);
      for (int cycle = 0; cycle < 4; cycle++) {
        expect(bag.cycleOrder(cycle), hasLength(7));
      }
    });

    test('второй цикл использует тот же пул', () {
      final ShuffleBag bag = ShuffleBag(pool: pool(6), seed: 3);
      expect(
        ids(bag.cycleOrder(1)).toSet(),
        ids(bag.cycleOrder(0)).toSet(),
        reason: 'состав цикла не меняется',
      );
      expect(bag.cycleOrder(1), hasLength(6));
    });

    test('второй цикл имеет новый порядок', () {
      final ShuffleBag bag = ShuffleBag(pool: pool(5), seed: 7);
      expect(ids(bag.cycleOrder(1)), isNot(ids(bag.cycleOrder(0))));
      expect(ids(bag.cycleOrder(2)), isNot(ids(bag.cycleOrder(1))));
    });
  });

  group('детерминированность', () {
    test('одинаковый seed даёт одинаковые циклы', () {
      final ShuffleBag a = ShuffleBag(pool: pool(6), seed: 42);
      final ShuffleBag b = ShuffleBag(pool: pool(6), seed: 42);
      for (int cycle = 0; cycle < 5; cycle++) {
        expect(ids(a.cycleOrder(cycle)), ids(b.cycleOrder(cycle)));
      }
      expect(visits(a, 20), visits(b, 20));
    });

    test('разные seed дают разные порядки', () {
      final ShuffleBag a = ShuffleBag(pool: pool(6), seed: 1);
      final ShuffleBag b = ShuffleBag(pool: pool(6), seed: 2);
      expect(ids(a.cycleOrder(0)), isNot(ids(b.cycleOrder(0))));
    });

    test('повторный запрос индекса возвращает тот же элемент', () {
      final ShuffleBag bag = ShuffleBag(pool: pool(5), seed: 9);
      for (final int index in <int>[0, 3, 4, 5, 13]) {
        final String first = bag.cardAt(index).id;
        expect(bag.cardAt(index).id, first);
        expect(bag.cardAt(index).id, first);
      }
      expect(ids(bag.cycleOrder(2)), ids(bag.cycleOrder(2)));
    });

    test('порядок запросов не меняет последовательность', () {
      final ShuffleBag sequential = ShuffleBag(pool: pool(4), seed: 11);
      final List<String> forward = visits(sequential, 24);

      final ShuffleBag reversed = ShuffleBag(pool: pool(4), seed: 11);
      final List<String> backward = <String>[
        for (int index = 23; index >= 0; index--) reversed.cardAt(index).id,
      ].reversed.toList();
      expect(backward, forward);

      final ShuffleBag shuffledQueries = ShuffleBag(pool: pool(4), seed: 11);
      for (final int index in <int>[9, 2, 17, 0, 23, 5]) {
        expect(shuffledQueries.cardAt(index).id, forward[index]);
      }
      expect(<String>[
        for (int index = 0; index < 24; index++) sequential.cardAt(index).id,
      ], forward);
    });
  });

  group('граница циклов', () {
    test('нет одинаковой карточки подряд на границе (пул > 1)', () {
      final ShuffleBag bag = ShuffleBag(pool: pool(5), seed: 13);
      final List<String> all = visits(bag, 80);
      for (int index = 1; index < all.length; index++) {
        expect(
          all[index],
          isNot(all[index - 1]),
          reason: 'соседние посещения ${index - 1}→$index совпали',
        );
      }
      expect(bag.generatedCycles, greaterThan(10));
    });

    test('пул из двух карточек чередуется через границы циклов', () {
      final ShuffleBag bag = ShuffleBag(pool: pool(2), seed: 5);
      final List<String> all = visits(bag, 12);
      expect(all.toSet(), <String>{'card-0', 'card-1'});
      for (int index = 1; index < all.length; index++) {
        expect(all[index], isNot(all[index - 1]));
      }
    });

    test('пул из одной карточки повторяется корректно', () {
      final ShuffleBag bag = ShuffleBag(pool: pool(1), seed: 5);
      expect(<String>[...visits(bag, 5)], everyElement('card-0'));
      expect(bag.cycleOrder(0), hasLength(1));
      expect(
        bag.generatedCycles,
        0,
        reason: 'циклы для одного элемента не нужны',
      );
    });
  });

  group('ленивая генерация и память', () {
    test('циклы не генерируются заранее', () {
      final ShuffleBag bag = ShuffleBag(pool: pool(5), seed: 1);
      expect(bag.generatedCycles, 0);
      bag.cardAt(0);
      expect(bag.generatedCycles, 1);
      bag.cardAt(4);
      expect(bag.generatedCycles, 1, reason: 'тот же цикл — новых нет');
      bag.cardAt(5);
      expect(bag.generatedCycles, 2);
      bag.cardAt(13);
      expect(bag.generatedCycles, 3);
    });

    test('очень длинная последовательность не создаёт лишних циклов', () {
      final ShuffleBag bag = ShuffleBag(pool: pool(8), seed: 3);
      expect(bag.generatedCycles, 0);
      expect(bag.cardAt(1000).id, isNotEmpty);
      expect(
        bag.generatedCycles,
        1001 ~/ 8 + 1,
        reason: 'созданы только нужные для индекса циклы',
      );
      expect(bag.poolSize, 8);
    });

    test('пустой пул не запускает генерацию', () {
      final ShuffleBag bag = ShuffleBag(pool: const <Card>[], seed: 1);
      expect(bag.isEmpty, isTrue);
      expect(bag.poolSize, 0);
      expect(bag.generatedCycles, 0);
      expect(() => bag.cardAt(0), throwsStateError);
      expect(() => bag.cycleOrder(0), throwsStateError);
    });
  });

  group('интерливинг', () {
    /// Деки A/B/C: 3 + 3 + 2 карточки.
    List<Card> threeDecks() => <Card>[
      for (int index = 0; index < 3; index++)
        makeCard(
          id: 'a$index',
          deckId: 'deck-a',
          front: 'A$index',
          createdAt: DateTime.utc(2026, 11, 14, 10, index),
        ),
      for (int index = 0; index < 3; index++)
        makeCard(
          id: 'b$index',
          deckId: 'deck-b',
          front: 'B$index',
          createdAt: DateTime.utc(2026, 11, 14, 10, 10 + index),
        ),
      for (int index = 0; index < 2; index++)
        makeCard(
          id: 'c$index',
          deckId: 'deck-c',
          front: 'C$index',
          createdAt: DateTime.utc(2026, 11, 14, 10, 20 + index),
        ),
    ];

    test('каждый цикл — round-robin по колодам без потерь', () {
      final ShuffleBag bag = ShuffleBag(
        pool: threeDecks(),
        seed: 21,
        interleave: true,
      );
      for (int cycle = 0; cycle < 3; cycle++) {
        final List<Card> order = bag.cycleOrder(cycle);
        expect(order, hasLength(8));
        expect(ids(order).toSet(), <String>{
          'a0',
          'a1',
          'a2',
          'b0',
          'b1',
          'b2',
          'c0',
          'c1',
        });
        final List<String> decks = <String>[
          for (final Card card in order) card.deckId,
        ];
        // Round-robin: A,B,C,A,B,C,A,B для 3/3/2.
        expect(decks, <String>[
          'deck-a',
          'deck-b',
          'deck-c',
          'deck-a',
          'deck-b',
          'deck-c',
          'deck-a',
          'deck-b',
        ]);
      }
    });

    test('внутри колоды порядок перемешивается', () {
      final ShuffleBag bag = ShuffleBag(
        pool: threeDecks(),
        seed: 21,
        interleave: true,
      );
      final List<String> a = <String>[
        for (final Card card in bag.cycleOrder(0))
          if (card.deckId == 'deck-a') card.id,
      ];
      // Пул A идёт a0,a1,a2; перемешивание обязано изменить хотя бы один цикл.
      final Set<String> orders = <String>{
        for (int cycle = 0; cycle < 6; cycle++)
          <String>[
            for (final Card card in bag.cycleOrder(cycle))
              if (card.deckId == 'deck-a') card.id,
          ].join(','),
      };
      expect(orders.length, greaterThan(1));
      expect(a.toSet(), <String>{'a0', 'a1', 'a2'});
    });

    test('чередование колод сохраняется и на границе циклов', () {
      final ShuffleBag bag = ShuffleBag(
        pool: threeDecks(),
        seed: 21,
        interleave: true,
      );
      for (int cycle = 0; cycle < 15; cycle++) {
        final List<String> decks = <String>[
          for (final Card card in bag.cycleOrder(cycle)) card.deckId,
        ];
        for (int index = 1; index < decks.length; index++) {
          expect(
            decks[index],
            isNot(decks[index - 1]),
            reason: 'цикл $cycle: подряд две карточки одной колоды',
          );
        }
      }
    });

    test('одна колода: интерливинг не меняет правило перестановки', () {
      final ShuffleBag bag = ShuffleBag(
        pool: pool(4),
        seed: 33,
        interleave: true,
      );
      expect(ids(bag.cycleOrder(0)).toSet(), ids(pool(4)).toSet());
      expect(bag.cycleOrder(0), hasLength(4));
    });
  });

  group('разминка', () {
    List<Card> upool() => <Card>[
      makeCard(
        id: 'new-0',
        deckId: 'deck-1',
        front: 'N0',
        createdAt: DateTime.utc(2026, 11, 14, 10, 0),
      ),
      makeCard(
        id: 'new-1',
        deckId: 'deck-1',
        front: 'N1',
        createdAt: DateTime.utc(2026, 11, 14, 10, 1),
      ),
      makeCard(
        id: 'learned-0',
        deckId: 'deck-1',
        front: 'L0',
        state: CardState.review,
        createdAt: DateTime.utc(2026, 11, 14, 10, 2),
      ),
      makeCard(
        id: 'learned-1',
        deckId: 'deck-1',
        front: 'L1',
        state: CardState.review,
        createdAt: DateTime.utc(2026, 11, 14, 10, 3),
      ),
    ];

    test('разминка действует только в первом цикле', () {
      final ShuffleBag bag = ShuffleBag(
        pool: upool(),
        seed: 4,
        warmupCardIds: const <String>['learned-0', 'learned-1'],
      );
      final List<Card> first = bag.cycleOrder(0);
      expect(ids(first).take(2), <String>['learned-0', 'learned-1']);
      final List<Card> second = bag.cycleOrder(1);
      expect(second, hasLength(4));
      expect(ids(second).take(2), isNot(<String>['learned-0', 'learned-1']));
    });

    test('разминка не добавляет дубликаты и не увеличивает пул', () {
      final ShuffleBag bag = ShuffleBag(
        pool: upool(),
        seed: 4,
        warmupCardIds: const <String>['learned-0', 'learned-1'],
      );
      final List<Card> first = bag.cycleOrder(0);
      expect(first, hasLength(4));
      expect(first.map((Card card) => card.id).toSet(), hasLength(4));
      expect(ids(first).toSet(), ids(upool()).toSet());
    });

    test('разминка с интерливингом: префикс, затем чередование', () {
      final List<Card> cards = <Card>[
        for (int index = 0; index < 3; index++)
          makeCard(
            id: 'a$index',
            deckId: 'deck-a',
            front: 'A$index',
            createdAt: DateTime.utc(2026, 11, 14, 10, index),
          ),
        for (int index = 0; index < 3; index++)
          makeCard(
            id: 'b$index',
            deckId: 'deck-b',
            front: 'B$index',
            createdAt: DateTime.utc(2026, 11, 14, 10, 10 + index),
          ),
      ];
      final ShuffleBag bag = ShuffleBag(
        pool: cards,
        seed: 8,
        interleave: true,
        warmupCardIds: const <String>['a0'],
      );
      final List<Card> first = bag.cycleOrder(0);
      expect(first.first.id, 'a0');
      expect(first, hasLength(6));
      expect(first.map((Card card) => card.id).toSet(), hasLength(6));
      final List<String> restDecks = <String>[
        for (final Card card in first.skip(1)) card.deckId,
      ];
      expect(restDecks, <String>[
        'deck-a',
        'deck-b',
        'deck-a',
        'deck-b',
        'deck-b',
      ], reason: 'warm-up — префикс, остаток — round-robin A(2)/B(3)');
    });
  });
}
