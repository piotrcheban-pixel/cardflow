import 'package:flutter_test/flutter_test.dart';

import 'package:tezo/domain/cards/card.dart';
import 'package:tezo/domain/feed/shuffle_bag.dart';
import 'package:tezo/domain/session/session_config.dart';
import 'package:tezo/domain/session/session_origin.dart';
import 'package:tezo/domain/session/session_plan.dart';
import 'package:tezo/ui/review/feed_session_engine.dart';

import '../../helpers/decks_fakes.dart';

/// Движок «Ленты» — бесконечная последовательность посещений (SM-008/009,
/// ADR-044, ADR-080).
///
/// Проверяются: стабильная последовательность Shuffle Bag, идентичность
/// посещения, независимое раскрытие ответа у каждой встречи карточки,
/// фиксированный пул и отсутствие конечного завершения.
void main() {
  List<Card> cards(int count) => <Card>[
    for (int index = 0; index < count; index++)
      makeCard(
        id: 'card-$index',
        deckId: 'deck-1',
        front: 'Вопрос $index',
        back: 'Ответ $index',
        createdAt: DateTime.utc(2026, 11, 14, 10, index),
      ),
  ];

  ShuffleBag bagFor(List<Card> pool, {int seed = 7}) =>
      ShuffleBag(pool: pool, seed: seed);

  group('последовательность', () {
    test('первый индекс — первая карточка первого цикла', () {
      final List<Card> pool = cards(5);
      final FeedSessionEngine engine = FeedSessionEngine(cards: pool, seed: 7)
        ..start();

      expect(engine.state.poolSize, 5);
      expect(engine.state.index, 0);
      expect(engine.state.current!.card.id, bagFor(pool).cardAt(0).id);
      expect(engine.state.cycleNumber, 1);
      expect(engine.state.positionInCycle, 1);
    });

    test('вперёд/назад сохраняют ту же последовательность', () {
      final List<Card> pool = cards(5);
      final ShuffleBag bag = bagFor(pool);
      final FeedSessionEngine engine = FeedSessionEngine(cards: pool, seed: 7)
        ..start();

      for (final int index in <int>[1, 2, 3, 4, 5, 6]) {
        engine.visit(index);
        expect(engine.state.index, index);
        expect(engine.state.current!.card.id, bag.cardAt(index).id);
        expect(engine.visitAt(index)!.card.id, bag.cardAt(index).id);
      }
      for (final int index in <int>[5, 3, 0]) {
        engine.visit(index);
        expect(engine.state.current!.card.id, bag.cardAt(index).id);
      }
    });

    test('повторный visit того же индекса не двигает последовательность', () {
      final List<Card> pool = cards(4);
      final FeedSessionEngine engine = FeedSessionEngine(cards: pool, seed: 3)
        ..start();
      final String cardId = engine.state.current!.card.id;
      int notifications = 0;
      engine.addListener(() => notifications++);

      engine.visit(0);
      expect(notifications, 0, reason: 'тот же индекс — без rebuild');
      engine.visitAt(0);
      expect(engine.state.current!.card.id, cardId);
      expect(notifications, 0);
    });

    test('переход через границу цикла: номер цикла и позиция', () {
      final List<Card> pool = cards(5);
      final FeedSessionEngine engine = FeedSessionEngine(cards: pool, seed: 7)
        ..start();

      engine.visit(4);
      expect(engine.state.cycleNumber, 1);
      expect(engine.state.positionInCycle, 5);

      engine.visit(5);
      expect(engine.state.cycleNumber, 2);
      expect(engine.state.positionInCycle, 1);
      expect(engine.state.canGoNext, isTrue, reason: 'лента не заканчивается');
      expect(engine.state.canGoPrevious, isTrue);

      engine.visit(9);
      expect(engine.state.cycleNumber, 2);
      expect(engine.state.positionInCycle, 5);

      engine.visit(10);
      expect(engine.state.cycleNumber, 3);
      expect(engine.state.positionInCycle, 1);
    });

    test('на границе цикла карточка не повторяется при пуле > 1', () {
      final FeedSessionEngine engine = FeedSessionEngine(
        cards: cards(5),
        seed: 7,
      )..start();
      String previous = engine.visitAt(0)!.card.id;
      for (int index = 1; index < 60; index++) {
        final String current = engine.visitAt(index)!.card.id;
        expect(
          current,
          isNot(previous),
          reason: 'посещения ${index - 1}→$index',
        );
        previous = current;
      }
    });

    test('запросы visitAt в случайном порядке не меняют ленту', () {
      final List<Card> pool = cards(4);
      final FeedSessionEngine engine = FeedSessionEngine(cards: pool, seed: 9)
        ..start();
      final List<String> forward = <String>[
        for (int index = 0; index < 20; index++) engine.visitAt(index)!.card.id,
      ];
      for (final int index in <int>[15, 2, 19, 0, 7]) {
        expect(engine.visitAt(index)!.card.id, forward[index]);
      }
      expect(<String>[
        for (int index = 0; index < 20; index++) engine.visitAt(index)!.card.id,
      ], forward);
    });

    test('seed фиксирует последовательность двух движков', () {
      final List<Card> pool = cards(5);
      final FeedSessionEngine a = FeedSessionEngine(cards: pool, seed: 17)
        ..start();
      final FeedSessionEngine b = FeedSessionEngine(cards: pool, seed: 17)
        ..start();
      for (int index = 0; index < 20; index++) {
        expect(a.visitAt(index)!.card.id, b.visitAt(index)!.card.id);
      }
    });
  });

  group('фиксированный пул', () {
    test('размер пула не меняется в активной сессии', () {
      final List<Card> source = cards(3);
      final FeedSessionEngine engine = FeedSessionEngine(cards: source, seed: 1)
        ..start();
      expect(engine.state.poolSize, 3);
      source.add(
        makeCard(
          id: 'new-after-start',
          deckId: 'deck-1',
          front: 'Новая',
          createdAt: DateTime.utc(2026, 11, 14, 12),
        ),
      );
      expect(engine.state.poolSize, 3);
      expect(
        <String>{
          for (int index = 0; index < 6; index++)
            engine.visitAt(index)!.card.id,
        },
        <String>{'card-0', 'card-1', 'card-2'},
      );
    });

    test('новый цикл не добавляет карточки из источника', () {
      final List<Card> source = cards(2);
      final FeedSessionEngine engine = FeedSessionEngine(cards: source, seed: 1)
        ..start();
      engine.visit(2);
      source.add(
        makeCard(
          id: 'late',
          deckId: 'deck-1',
          front: 'Поздняя',
          createdAt: DateTime.utc(2026, 11, 14, 12),
        ),
      );
      expect(engine.state.positionInCycle, 1);
      expect(engine.state.cycleNumber, 2);
      expect(
        <String>{
          for (int index = 0; index < 6; index++)
            engine.visitAt(index)!.card.id,
        },
        <String>{'card-0', 'card-1'},
      );
    });

    test('prebuilt исключает suspended из пула', () {
      final List<Card> source = <Card>[
        makeCard(id: 'b', deckId: 'deck-1', front: 'Б'),
        makeCard(id: 'a', deckId: 'deck-1', front: 'А', suspended: true),
        makeCard(id: 'c', deckId: 'deck-1', front: 'В'),
      ];
      final FeedSessionEngine engine = FeedSessionEngine(
        cards: source,
        prebuilt: true,
        seed: 2,
      )..start();
      expect(engine.state.poolSize, 2);
      expect(
        <String>{engine.visitAt(0)!.card.id, engine.visitAt(1)!.card.id},
        <String>{'b', 'c'},
      );
    });

    test(
      'очередь свободного просмотра: все, кроме suspended, createdAt/id',
      () {
        final List<Card> source = <Card>[
          makeCard(
            id: 'b',
            deckId: 'deck-1',
            front: 'Б',
            createdAt: DateTime.utc(2026, 11, 14, 10, 2),
          ),
          makeCard(
            id: 'a',
            deckId: 'deck-1',
            front: 'А',
            createdAt: DateTime.utc(2026, 11, 14, 10, 1),
            suspended: true,
          ),
          makeCard(
            id: 'c',
            deckId: 'deck-1',
            front: 'В',
            createdAt: DateTime.utc(2026, 11, 14, 10, 1),
            due: DateTime.utc(2030),
            state: CardState.review,
          ),
        ];
        expect(
          FeedSessionEngine.buildBrowseQueue(source)
              .map((Card card) => card.id),
          <String>['c', 'b'],
          reason: 'future-due в свободном просмотре доступна',
        );
      },
    );

    test('пустой пул: нет текущего посещения и навигации', () {
      final FeedSessionEngine engine = FeedSessionEngine(
        cards: const <Card>[],
        seed: 1,
      )..start();
      expect(engine.state.poolSize, 0);
      expect(engine.state.isEmpty, isTrue);
      expect(engine.state.current, isNull);
      expect(engine.state.visit, isNull);
      expect(engine.state.canGoNext, isFalse);
      expect(engine.state.canGoPrevious, isFalse);
      engine.visit(3);
      expect(engine.state.index, 0);
      engine.toggleReveal();
      expect(engine.revealedAt(0), isFalse);
      expect(engine.visitAt(0), isNull);
    });
  });

  group('раскрытие по посещению', () {
    test('новое посещение закрыто по умолчанию', () {
      final FeedSessionEngine engine = FeedSessionEngine(
        cards: cards(3),
        seed: 5,
      )..start();
      expect(engine.state.current!.revealed, isFalse);
      expect(engine.visitAt(0)!.revealed, isFalse);
      expect(engine.visitAt(1)!.revealed, isFalse);
    });

    test('тап переключает состояние конкретного посещения', () {
      final FeedSessionEngine engine = FeedSessionEngine(
        cards: cards(3),
        seed: 5,
      )..start();
      engine.toggleReveal();
      expect(engine.state.current!.revealed, isTrue);
      expect(engine.revealedAt(0), isTrue);
      expect(engine.revealedAt(1), isFalse, reason: 'сосед не раскрыт');
      expect(engine.visitAt(1)!.revealed, isFalse);

      engine.toggleReveal();
      expect(engine.state.current!.revealed, isFalse);
      expect(engine.revealedAt(0), isFalse);
    });

    test('вторая встреча карточки начинается закрытой', () {
      // Пул из двух карточек: посещение 2 — та же карточка, что посещение 0.
      final FeedSessionEngine engine = FeedSessionEngine(
        cards: cards(2),
        seed: 5,
      )..start();
      final String firstCard = engine.state.current!.card.id;

      engine.toggleReveal();
      expect(engine.revealedAt(0), isTrue);

      engine.visit(1);
      engine.visit(2);
      expect(
        engine.state.current!.card.id,
        firstCard,
        reason: 'новый цикл начинается с той же карточки (пул 2)',
      );
      expect(engine.state.cycleNumber, 2);
      expect(
        engine.state.current!.revealed,
        isFalse,
        reason: 'новое посещение не наследует раскрытие',
      );
    });

    test('возврат к прошлому посещению восстанавливает его состояние', () {
      final FeedSessionEngine engine = FeedSessionEngine(
        cards: cards(2),
        seed: 5,
      )..start();
      engine.toggleReveal();
      engine.visit(1);
      engine.toggleReveal();
      engine.visit(2);

      engine.visit(0);
      expect(engine.state.current!.revealed, isTrue);
      engine.visit(1);
      expect(engine.state.current!.revealed, isTrue);
      engine.visit(2);
      expect(engine.state.current!.revealed, isFalse);
    });

    test('повторное скрытие сохраняется после перехода', () {
      final FeedSessionEngine engine = FeedSessionEngine(
        cards: cards(2),
        seed: 5,
      )..start();
      engine.toggleReveal();
      engine.toggleReveal();
      engine.visit(2);
      engine.visit(0);
      expect(engine.state.current!.revealed, isFalse);
    });

    test('повторное чтение state не теряет раскрытие (rebuild)', () {
      final FeedSessionEngine engine = FeedSessionEngine(
        cards: cards(3),
        seed: 5,
      )..start();
      engine.toggleRevealAt(1);
      for (int index = 0; index < 3; index++) {
        expect(engine.visitAt(1)!.revealed, isTrue, reason: 'rebuild $index');
      }
      expect(engine.state.current!.revealed, isFalse);
    });

    test('пул из одной карточки: независимые посещения', () {
      final FeedSessionEngine engine = FeedSessionEngine(
        cards: cards(1),
        seed: 5,
      )..start();
      engine.toggleReveal();
      engine.visit(1);
      expect(engine.state.current!.card.id, 'card-0');
      expect(engine.state.current!.revealed, isFalse);
      expect(engine.state.cycleNumber, 2);
      engine.toggleReveal();
      engine.visit(0);
      expect(engine.state.current!.revealed, isTrue);
      engine.visit(1);
      expect(engine.state.current!.revealed, isTrue);
    });

    test('hideAnswer закрывает только текущее посещение', () {
      final FeedSessionEngine engine = FeedSessionEngine(
        cards: cards(3),
        seed: 5,
      )..start();
      engine.toggleRevealAt(0);
      engine.visit(1);
      engine.toggleReveal();
      engine.hideAnswer();
      expect(engine.revealedAt(1), isFalse);
      expect(engine.revealedAt(0), isTrue);
      engine.hideAnswer();
      expect(engine.revealedAt(0), isTrue, reason: 'текущее уже закрыто');
    });

    test('toggleRevealAt: будущий индекс допустим, отрицательный — нет', () {
      final FeedSessionEngine engine = FeedSessionEngine(
        cards: cards(2),
        seed: 5,
      )..start();
      engine.toggleRevealAt(-1);
      expect(engine.revealedAt(-1), isFalse);
      engine.toggleRevealAt(999);
      expect(engine.revealedAt(999), isTrue);
      expect(engine.state.poolSize, 2, reason: 'пул не изменился');
    });
  });

  group('план конструктора', () {
    test('fromPlan принимает seed, warm-up и interleave', () {
      final List<Card> pool = <Card>[
        makeCard(
          id: 'new',
          deckId: 'deck-1',
          front: 'Новая',
          createdAt: DateTime.utc(2026, 11, 14, 10),
        ),
        makeCard(
          id: 'learned',
          deckId: 'deck-2',
          front: 'Выученная',
          state: CardState.review,
          createdAt: DateTime.utc(2026, 11, 14, 10, 1),
        ),
      ];
      final SessionPlan plan = SessionPlan(
        cards: pool,
        origin: SessionOrigin.constructor,
        mode: SessionMode.feed,
        feedSeed: 4,
        feedWarmupIds: const <String>['learned'],
        feedInterleave: true,
      );
      final FeedSessionEngine engine = FeedSessionEngine.fromPlan(plan)
        ..start();
      expect(engine.state.poolSize, 2);
      expect(
        engine.state.current!.card.id,
        'learned',
        reason: 'warm-up префикс',
      );
    });

    test('visit до start не двигает состояние', () {
      final FeedSessionEngine engine = FeedSessionEngine(cards: cards(2));
      engine.visit(5);
      expect(engine.state.index, 0);
      expect(engine.state.poolSize, 0);
      expect(engine.state.current, isNull);
    });
  });

  // TG-07 (RM-16, Feed-часть): «очень длинная сессия» — 100+ циклов,
  // раскрытие принадлежит посещению, граница циклов не даёт повтора.
  // TG-17 (RM-16, Feed-часть): структурный инвариант памяти — пул хранится
  // один раз, посещения адресуются индексами, копий `Card` не появляется.
  group('TG-07/TG-17: долгая лента (125 циклов)', () {
    const int poolSize = 20;
    const int cycles = 125;
    const int visits = poolSize * cycles;

    test('125 циклов: последовательность не заканчивается и не даёт повтора '
        'на границе', () {
      final FeedSessionEngine engine = FeedSessionEngine(
        cards: cards(poolSize),
        seed: 13,
      )..start();

      for (int visit = 0; visit < visits; visit++) {
        final FeedVisit? current = engine.visitAt(visit);
        expect(current, isNotNull);
        expect(current!.index, visit);
        expect(current.cycleNumber, visit ~/ poolSize + 1);
        expect(current.position, visit % poolSize + 1);
        expect(current.card.id, isNotEmpty);
      }

      // Каждый цикл — перестановка всего пула: в пределах цикла нет повторов.
      for (int cycle = 0; cycle < cycles; cycle++) {
        final Set<String> inCycle = <String>{
          for (int position = 0; position < poolSize; position++)
            engine.visitAt(cycle * poolSize + position)!.card.id,
        };
        expect(
          inCycle,
          hasLength(poolSize),
          reason: 'цикл $cycle — перестановка',
        );

        // Граница циклов: последняя карточка цикла ≠ первая карточка
        // следующего (пул > 1) — то же правило, что проверяет ShuffleBag.
        if (cycle + 1 < cycles) {
          expect(
            engine.visitAt((cycle + 1) * poolSize)!.card.id,
            isNot(engine.visitAt(cycle * poolSize + poolSize - 1)!.card.id),
            reason: 'граница циклов $cycle/${cycle + 1}',
          );
        }
      }
    });

    test('раскрытие на 1234-м посещении не зависит от соседних циклов', () {
      final FeedSessionEngine engine = FeedSessionEngine(
        cards: cards(poolSize),
        seed: 13,
      )..start();
      const int target = 1234;
      engine.visit(target);
      engine.toggleReveal();
      expect(engine.revealedAt(target), isTrue);

      // Та же карточка в следующем цикле — другое посещение со своим
      // состоянием. Позиция в цикле не совпадает (цикл — новая перестановка),
      // поэтому повтор ищется по id среди посещений следующего цикла.
      final String targetId = engine.visitAt(target)!.card.id;
      final int nextCycleStart = (target ~/ poolSize + 1) * poolSize;
      int? repeat;
      for (
        int visit = nextCycleStart;
        visit < nextCycleStart + poolSize;
        visit++
      ) {
        if (engine.visitAt(visit)!.card.id == targetId) {
          repeat = visit;
          break;
        }
      }
      expect(
        repeat,
        isNotNull,
        reason: 'карточка повторяется в следующем цикле',
      );
      expect(engine.revealedAt(repeat!), isFalse);
      expect(engine.revealedAt(target - poolSize), isFalse);

      // Возврат на посещение восстанавливает его состояние.
      engine.visit(target);
      expect(engine.state.current!.revealed, isTrue);
      expect(engine.state.current!.cycleNumber, target ~/ poolSize + 1);
    });

    test('TG-17: копий карточек нет — пул хранится один раз', () {
      final List<Card> pool = cards(poolSize);
      final FeedSessionEngine engine = FeedSessionEngine(cards: pool, seed: 13)
        ..start();
      expect(engine.cards, same(pool), reason: 'снимок пула, не копия');

      final Map<String, Card> byId = <String, Card>{
        for (final Card card in pool) card.id: card,
      };
      final Set<Card> seen = <Card>{};
      for (int visit = 0; visit < visits; visit++) {
        final Card card = engine.visitAt(visit)!.card;
        seen.add(card);
        expect(
          identical(card, byId[card.id]),
          isTrue,
          reason: 'посещение $visit ссылается на карточку из пула',
        );
      }
      expect(seen, hasLength(poolSize), reason: 'объектов карточек ровно пул');
    });

    test('TG-17: раскрытые посещения не растут от простых листаний', () {
      final FeedSessionEngine engine = FeedSessionEngine(
        cards: cards(poolSize),
        seed: 13,
      )..start();
      const Set<int> revealedVisits = <int>{5, 63, 1249, 2499};
      for (final int visit in revealedVisits) {
        engine.toggleRevealAt(visit);
      }

      // Прокрутка всей сессии не добавляет раскрытий.
      for (int visit = 0; visit < visits; visit++) {
        engine.visit(visit);
      }
      for (int visit = 0; visit < visits; visit++) {
        final bool expected = revealedVisits.contains(visit);
        if (expected != engine.revealedAt(visit)) {
          fail('раскрытие посещения $visit изменилось листанием');
        }
      }
    });
  });

  /// F-10 / RM-12, решение владельца A (2026-12-07): лента — самостоятельный
  /// режим свободного просмотра, поэтому `buriedUntil` **не** ограничивает
  /// показ карточек. Правило одинаково для обоих входов ленты: из колоды
  /// ([FeedSessionEngine.buildBrowseQueue]) и из prebuilt-плана конструктора
  /// ([FeedSessionEngine] с `prebuilt: true`).
  ///
  /// На момент решения A оба входа уже фильтровали только `suspended`, поэтому
  /// тесты ниже — **characterization/regression**: они фиксируют действующее
  /// поведение, а не исправляют дефект. RED был только у входа из конструктора
  /// (`session_builder_test`, F10-2).
  group('F-10 (решение A): buried не ограничивает ленту', () {
    final DateTime now = DateTime.utc(2026, 12, 7, 12);

    Card buried(String id, Duration offset) => makeCard(
      id: id,
      deckId: 'deck-1',
      front: id,
      buriedUntil: now.add(offset),
    );

    test('F10-1: лента из колоды показывает будущий и истёкший buried', () {
      final List<Card> source = <Card>[
        makeCard(
          id: 'plain',
          deckId: 'deck-1',
          front: 'P',
          createdAt: DateTime.utc(2026, 11, 14, 10, 1),
        ),
        makeCard(
          id: 'buried-future',
          deckId: 'deck-1',
          front: 'BF',
          createdAt: DateTime.utc(2026, 11, 14, 10, 2),
          buriedUntil: now.add(const Duration(hours: 1)),
        ),
        makeCard(
          id: 'buried-past',
          deckId: 'deck-1',
          front: 'BP',
          createdAt: DateTime.utc(2026, 11, 14, 10, 3),
          buriedUntil: now.subtract(const Duration(hours: 1)),
        ),
      ];

      expect(
        FeedSessionEngine.buildBrowseQueue(source).map((Card card) => card.id),
        <String>['plain', 'buried-future', 'buried-past'],
        reason: 'buried — не причина исключения из ленты',
      );

      final FeedSessionEngine engine = FeedSessionEngine(cards: source, seed: 1)
        ..start();
      expect(engine.state.poolSize, 3);
      expect(
        <String>{for (int i = 0; i < 3; i++) engine.visitAt(i)!.card.id},
        <String>{'plain', 'buried-future', 'buried-past'},
      );
    });

    test('F10-3: prebuilt-план с buried доходит до ленты целиком', () {
      final List<Card> pool = <Card>[
        buried('buried-future', const Duration(hours: 1)),
        makeCard(id: 'plain', deckId: 'deck-1', front: 'P'),
      ];
      final FeedSessionEngine engine = FeedSessionEngine(
        cards: pool,
        prebuilt: true,
        seed: 2,
      )..start();

      expect(engine.state.poolSize, 2);
      expect(
        <String>{engine.visitAt(0)!.card.id, engine.visitAt(1)!.card.id},
        <String>{'buried-future', 'plain'},
      );
    });

    test('F10-4: пул только из buried-карточек — лента полна', () {
      final List<Card> pool = <Card>[
        buried('b1', const Duration(hours: 1)),
        buried('b2', const Duration(days: 3)),
      ];

      // Вход из колоды.
      final FeedSessionEngine fromDeck = FeedSessionEngine(cards: pool, seed: 3)
        ..start();
      expect(fromDeck.state.isEmpty, isFalse);
      expect(fromDeck.state.poolSize, 2);

      // Вход из конструктора (prebuilt).
      final FeedSessionEngine fromPlan = FeedSessionEngine(
        cards: pool,
        prebuilt: true,
        seed: 3,
      )..start();
      expect(fromPlan.state.isEmpty, isFalse);
      expect(fromPlan.state.poolSize, 2);
      expect(fromPlan.state.canGoNext, isTrue);
    });

    test('F10-6: buried-карточка появляется в следующем цикле', () {
      final List<Card> pool = <Card>[
        buried('buried-future', const Duration(hours: 1)),
        makeCard(id: 'plain', deckId: 'deck-1', front: 'P'),
      ];
      final FeedSessionEngine engine = FeedSessionEngine(cards: pool, seed: 4)
        ..start();

      final Set<String> firstCycle = <String>{
        for (int i = 0; i < 2; i++) engine.visitAt(i)!.card.id,
      };
      final Set<String> secondCycle = <String>{
        for (int i = 2; i < 4; i++) engine.visitAt(i)!.card.id,
      };
      expect(firstCycle, contains('buried-future'));
      expect(secondCycle, contains('buried-future'));
      expect(engine.visitAt(2)!.cycleNumber, 2);
    });

    test('F10-7: граница buriedUntil == now доступна в обоих входах', () {
      final List<Card> pool = <Card>[
        buried('at-boundary', Duration.zero),
        buried('after-boundary', const Duration(microseconds: 1)),
        buried('before-boundary', const Duration(microseconds: -1)),
      ];

      expect(
        FeedSessionEngine.buildBrowseQueue(pool)
            .map((Card card) => card.id)
            .toSet(),
        <String>{'at-boundary', 'after-boundary', 'before-boundary'},
      );
      expect(
        (FeedSessionEngine(
          cards: pool,
          prebuilt: true,
          seed: 5,
        )..start()).state.poolSize,
        3,
      );
    });

    test('F10-5: смена buriedUntil во время сессии не меняет снимок пула', () {
      final List<Card> source = <Card>[
        makeCard(id: 'card-0', deckId: 'deck-1', front: 'A'),
        makeCard(id: 'card-1', deckId: 'deck-1', front: 'B'),
      ];
      final FeedSessionEngine engine = FeedSessionEngine(cards: source, seed: 6)
        ..start();

      final List<String> before = <String>[
        for (int i = 0; i < 4; i++) engine.visitAt(i)!.card.id,
      ];

      // Пул — снимок на старте (ADR-080 §4): правка источника и установка
      // buried не пересобирают активную сессию и не сдвигают посещения.
      source[0] = makeCard(
        id: 'card-0',
        deckId: 'deck-1',
        front: 'A',
        buriedUntil: now.add(const Duration(days: 1)),
      );
      source.add(buried('late', const Duration(hours: 1)));

      expect(engine.state.poolSize, 2);
      expect(<String>[
        for (int i = 0; i < 4; i++) engine.visitAt(i)!.card.id,
      ], before);
      // Идентичность посещения не сдвинулась: индекс остаётся ключом визита.
      expect(engine.visitAt(0)!.id, 'visit-0');
      expect(engine.visitAt(2)!.id, 'visit-2');
      expect(engine.visitAt(2)!.card.id, before[0]);
    });

    test('buried не подменяет остальные ограничения: suspended исключён', () {
      final List<Card> pool = <Card>[
        buried('buried', const Duration(hours: 1)),
        makeCard(
          id: 'suspended',
          deckId: 'deck-1',
          front: 'S',
          suspended: true,
        ),
        makeCard(
          id: 'suspended-buried',
          deckId: 'deck-1',
          front: 'SB',
          suspended: true,
          buriedUntil: now.add(const Duration(hours: 1)),
        ),
      ];

      expect(
        FeedSessionEngine.buildBrowseQueue(pool).map((Card card) => card.id),
        <String>['buried'],
      );
      expect(
        (FeedSessionEngine(
          cards: pool,
          prebuilt: true,
          seed: 7,
        )..start()).state.poolSize,
        1,
      );
    });
  });
}
