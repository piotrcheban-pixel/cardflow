import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';

import 'package:tezo/domain/cards/card.dart';
import 'package:tezo/domain/scheduling/scheduling_card.dart';
import 'package:tezo/domain/session/session_builder.dart';
import 'package:tezo/domain/session/session_config.dart';
import 'package:tezo/domain/session/session_origin.dart';
import 'package:tezo/domain/session/session_plan.dart';
import 'package:tezo/ui/review/feed_session_engine.dart';

import '../../helpers/decks_fakes.dart';

/// Красная фаза итерации 6: сборка выборки конструктора (SPEC A6.7, A7.19,
/// A7.20, ADR-018) — фильтры, базовый порядок, разминка, интерливинг,
/// перемешивание, лимит карточек/минут.
void main() {
  final DateTime now = DateTime.utc(2026, 11, 14, 12);

  const SessionConfig twoDecks = SessionConfig(
    deckIds: <String>['deck-1', 'deck-2'],
    limit: SessionLimit.cards(100),
  );

  /// Снимок FSRS для карточки в состоянии `review` с заданной стабильностью.
  String reviewFsrs(String cardId, {double stability = 10, DateTime? due}) {
    return jsonEncode(
      SchedulingCard(
        cardId: cardId,
        state: CardState.review,
        stability: stability,
        difficulty: 5,
        due: (due ?? now).toUtc(),
        lastReview: now.subtract(const Duration(days: 3)).toUtc(),
      ).toJson(),
    );
  }

  List<String> ids(List<Card> cards) => <String>[
    for (final Card card in cards) card.id,
  ];

  List<Card> build(
    List<Card> cards, {
    SessionConfig config = twoDecks,
    Map<String, int> failureCounts = const <String, int>{},
    int? seed,
  }) {
    return SessionBuilder.build(
      cards: cards,
      config: config,
      failureCounts: failureCounts,
      now: now,
      seed: seed,
    );
  }

  group('фильтры', () {
    test(
      'колоды: только выбранные; приостановленные и отложенные исключены',
      () {
        final List<Card> cards = <Card>[
          makeCard(id: 'a', deckId: 'deck-1', front: 'A'),
          makeCard(id: 'b', deckId: 'deck-2', front: 'B'),
          makeCard(id: 'c', deckId: 'deck-3', front: 'C'),
          makeCard(
            id: 'suspended',
            deckId: 'deck-1',
            front: 'S',
            suspended: true,
          ),
          makeCard(
            id: 'buried-future',
            deckId: 'deck-1',
            front: 'BF',
            buriedUntil: now.add(const Duration(hours: 1)),
          ),
          makeCard(
            id: 'buried-past',
            deckId: 'deck-1',
            front: 'BP',
            buriedUntil: now.subtract(const Duration(hours: 1)),
          ),
        ];

        expect(ids(build(cards)), <String>[
          'a',
          'b',
          'buried-past',
        ], reason: 'без due: createdAt (равны) → id ASC');
      },
    );

    test('теги: карточка проходит по любому выбранному тегу (OR)', () {
      final List<Card> cards = <Card>[
        makeCard(id: 'a', deckId: 'deck-1', front: 'A', tags: <String>['даты']),
        makeCard(id: 'b', deckId: 'deck-1', front: 'B', tags: <String>['язык']),
        makeCard(id: 'c', deckId: 'deck-1', front: 'C'),
      ];

      final List<Card> selected = build(
        cards,
        config: twoDecks.copyWith(tags: <String>{'даты', 'язык'}),
      );

      expect(ids(selected), <String>['a', 'b']);
      expect(
        ids(build(cards, config: twoDecks.copyWith(tags: <String>{'даты'}))),
        <String>['a'],
      );
      expect(
        ids(build(cards, config: twoDecks.copyWith(tags: <String>{'нет'}))),
        isEmpty,
      );
    });

    test('типы карточек: любой из выбранных', () {
      final List<Card> cards = <Card>[
        makeCard(id: 'a', deckId: 'deck-1', front: 'A'),
        makeCard(
          id: 'b',
          deckId: 'deck-1',
          front: 'B',
          cardType: CardType.cloze,
        ),
        makeCard(
          id: 'c',
          deckId: 'deck-1',
          front: 'C',
          cardType: CardType.basicReversed,
        ),
      ];

      expect(
        ids(
          build(
            cards,
            config: twoDecks.copyWith(
              cardTypes: <CardType>{CardType.cloze, CardType.basicReversed},
            ),
          ),
        ),
        <String>['b', 'c'],
      );
    });

    test('состояния: новые / в процессе / повторение', () {
      final List<Card> cards = <Card>[
        makeCard(id: 'new', deckId: 'deck-1', front: 'N'),
        makeCard(
          id: 'learning',
          deckId: 'deck-1',
          front: 'L',
          state: CardState.learning,
          due: now.subtract(const Duration(hours: 2)),
        ),
        makeCard(
          id: 'relearning',
          deckId: 'deck-1',
          front: 'R',
          state: CardState.relearning,
          due: now.subtract(const Duration(hours: 1)),
        ),
        makeCard(
          id: 'review-due',
          deckId: 'deck-1',
          front: 'V',
          state: CardState.review,
          due: now.subtract(const Duration(minutes: 30)),
        ),
        makeCard(
          id: 'review-future',
          deckId: 'deck-1',
          front: 'VF',
          state: CardState.review,
          due: now.add(const Duration(days: 2)),
        ),
      ];

      expect(
        ids(
          build(
            cards,
            config: twoDecks.copyWith(
              states: <SessionStateFilter>{SessionStateFilter.newCards},
            ),
          ),
        ),
        <String>['new'],
      );
      expect(
        ids(
          build(
            cards,
            config: twoDecks.copyWith(
              states: <SessionStateFilter>{SessionStateFilter.inProgress},
            ),
          ),
        ),
        <String>['learning', 'relearning'],
      );
      expect(
        ids(
          build(
            cards,
            config: twoDecks.copyWith(
              states: <SessionStateFilter>{SessionStateFilter.review},
            ),
          ),
        ),
        <String>['review-due'],
        reason: 'Classic: будущий due не входит даже в фильтр «Повторение»',
      );
      expect(
        ids(
          build(
            cards,
            config: twoDecks.copyWith(
              states: <SessionStateFilter>{SessionStateFilter.review},
              mode: SessionMode.feed,
            ),
          ),
        ),
        <String>['review-due', 'review-future'],
        reason: 'Лента — свободный просмотр: due не ограничивает (ADR-044)',
      );
    });

    test('пиявки: только карточки с 8+ провалами (порог A7.17)', () {
      final List<Card> cards = <Card>[
        makeCard(id: 'leech', deckId: 'deck-1', front: 'A'),
        makeCard(id: 'almost', deckId: 'deck-1', front: 'B'),
        makeCard(id: 'clean', deckId: 'deck-1', front: 'C'),
      ];
      final Map<String, int> counts = <String, int>{'leech': 8, 'almost': 7};

      final List<Card> leeches = build(
        cards,
        config: twoDecks.copyWith(
          states: <SessionStateFilter>{SessionStateFilter.leeches},
        ),
        failureCounts: counts,
      );

      expect(ids(leeches), <String>['leech']);
      expect(
        ids(
          build(
            cards,
            config: twoDecks.copyWith(
              states: <SessionStateFilter>{SessionStateFilter.leeches},
            ),
          ),
        ),
        isEmpty,
        reason: 'без счётчиков провалов пиявок нет',
      );
    });

    test('пустой набор фильтров — все карточки выбранных колод', () {
      // Итерация 7.11: различие «запланированная/новая» — по `state`, поэтому
      // у изучаемой карточки фикстуры есть `due` (инвариант новых карточек:
      // due = момент создания).
      final List<Card> cards = <Card>[
        makeCard(id: 'a', deckId: 'deck-1', front: 'A', tags: <String>['x']),
        makeCard(
          id: 'b',
          deckId: 'deck-2',
          front: 'B',
          cardType: CardType.cloze,
          state: CardState.learning,
          due: now,
        ),
      ];

      expect(ids(build(cards)), <String>['b', 'a']);
    });

    test('пустой список колод — пустая выборка', () {
      final List<Card> cards = <Card>[
        makeCard(id: 'a', deckId: 'deck-1', front: 'A'),
      ];

      expect(
        build(cards, config: twoDecks.copyWith(deckIds: const <String>[])),
        isEmpty,
      );
    });
  });

  group('базовый порядок', () {
    test('due ASC, затем новые по createdAt, тай-брек id ASC', () {
      final List<Card> cards = <Card>[
        makeCard(
          id: 'new-late',
          deckId: 'deck-1',
          front: 'NL',
          createdAt: now.add(const Duration(minutes: 5)),
        ),
        makeCard(
          id: 'due-late',
          deckId: 'deck-1',
          front: 'F',
          state: CardState.review,
          due: now.subtract(const Duration(minutes: 30)),
        ),
        makeCard(
          id: 'overdue-2',
          deckId: 'deck-1',
          front: 'O2',
          state: CardState.review,
          due: now.subtract(const Duration(hours: 1)),
        ),
        makeCard(
          id: 'overdue-1',
          deckId: 'deck-1',
          front: 'O1',
          state: CardState.learning,
          due: now.subtract(const Duration(hours: 2)),
        ),
        makeCard(
          id: 'new-early',
          deckId: 'deck-1',
          front: 'NE',
          createdAt: now.subtract(const Duration(minutes: 5)),
        ),
      ];

      expect(ids(build(cards)), <String>[
        'overdue-1',
        'overdue-2',
        'due-late',
        'new-early',
        'new-late',
      ]);
    });
  });

  group('разминка (A7.19)', () {
    test('до 4 выученных карточек с максимальной stability — в начале', () {
      final List<Card> cards = <Card>[
        makeCard(
          id: 'r-100',
          deckId: 'deck-1',
          front: 'A',
          state: CardState.learning,
          due: now.subtract(const Duration(minutes: 30)),
        ),
        makeCard(
          id: 'r-30',
          deckId: 'deck-1',
          front: 'B',
          state: CardState.learning,
          due: now.subtract(const Duration(minutes: 20)),
        ),
        makeCard(
          id: 'r-5',
          deckId: 'deck-1',
          front: 'C',
          state: CardState.learning,
          due: now.subtract(const Duration(minutes: 10)),
        ),
        makeCard(
          id: 'learned-100',
          deckId: 'deck-1',
          front: 'D',
          state: CardState.review,
          due: now.subtract(const Duration(minutes: 5)),
          fsrsJson: reviewFsrs(
            'learned-100',
            stability: 100,
            due: now.subtract(const Duration(minutes: 5)),
          ),
        ),
        makeCard(
          id: 'learned-30',
          deckId: 'deck-1',
          front: 'E',
          state: CardState.review,
          due: now.subtract(const Duration(minutes: 4)),
          fsrsJson: reviewFsrs(
            'learned-30',
            stability: 30,
            due: now.subtract(const Duration(minutes: 4)),
          ),
        ),
        makeCard(
          id: 'learned-5',
          deckId: 'deck-1',
          front: 'F',
          state: CardState.review,
          due: now.subtract(const Duration(minutes: 3)),
          fsrsJson: reviewFsrs(
            'learned-5',
            stability: 5,
            due: now.subtract(const Duration(minutes: 3)),
          ),
        ),
        makeCard(id: 'new', deckId: 'deck-1', front: 'G'),
      ];

      final List<String> base = ids(build(cards));
      expect(base.take(3), <String>['r-100', 'r-30', 'r-5']);

      final List<String> warmed = ids(
        build(cards, config: twoDecks.copyWith(warmup: true)),
      );

      expect(warmed, <String>[
        'learned-100',
        'learned-30',
        'learned-5',
        'r-100',
        'r-30',
        'r-5',
        'new',
      ]);
    });

    test('разминка не обходит FSRS-eligibility: future-due не в разминке', () {
      final List<Card> cards = <Card>[
        makeCard(
          id: 'learned-future',
          deckId: 'deck-1',
          front: 'Future',
          state: CardState.review,
          due: now.add(const Duration(days: 1)),
          fsrsJson: reviewFsrs(
            'learned-future',
            stability: 100,
            due: now.add(const Duration(days: 1)),
          ),
        ),
        makeCard(
          id: 'learned-due',
          deckId: 'deck-1',
          front: 'Due',
          state: CardState.review,
          due: now.subtract(const Duration(hours: 1)),
          fsrsJson: reviewFsrs(
            'learned-due',
            stability: 1,
            due: now.subtract(const Duration(hours: 1)),
          ),
        ),
      ];

      final List<String> warmed = ids(
        build(cards, config: twoDecks.copyWith(warmup: true)),
      );

      expect(warmed, <String>[
        'learned-due',
      ], reason: 'разминка выбирает только карточки с наступившим due');
    });

    test('не больше 4 карточек разминки', () {
      final List<Card> cards = <Card>[
        for (int index = 0; index < 6; index++)
          makeCard(
            id: 'learned-$index',
            deckId: 'deck-1',
            front: 'L$index',
            state: CardState.review,
            due: now.subtract(Duration(minutes: index + 1)),
            fsrsJson: reviewFsrs(
              'learned-$index',
              stability: 100 - index.toDouble(),
              due: now.subtract(Duration(minutes: index + 1)),
            ),
          ),
      ];

      final List<String> warmed = ids(
        build(cards, config: twoDecks.copyWith(warmup: true)),
      );

      expect(warmed.take(4), <String>[
        'learned-0',
        'learned-1',
        'learned-2',
        'learned-3',
      ]);
      expect(warmed, hasLength(6));
    });

    test('битый fsrs_json не роняет сборку и не делает карточку лёгкой', () {
      final List<Card> cards = <Card>[
        makeCard(
          id: 'broken',
          deckId: 'deck-1',
          front: 'X',
          state: CardState.review,
          due: now,
          fsrsJson: '{не json',
        ),
        makeCard(
          id: 'learned',
          deckId: 'deck-1',
          front: 'Y',
          state: CardState.review,
          due: now.subtract(const Duration(minutes: 1)),
          fsrsJson: reviewFsrs(
            'learned',
            stability: 42,
            due: now.subtract(const Duration(minutes: 1)),
          ),
        ),
      ];

      final List<String> warmed = ids(
        build(cards, config: twoDecks.copyWith(warmup: true)),
      );

      expect(warmed, <String>['learned', 'broken']);
    });

    test('без выученных карточек разминка не меняет порядок', () {
      final List<Card> cards = <Card>[
        makeCard(id: 'a', deckId: 'deck-1', front: 'A'),
        makeCard(
          id: 'b',
          deckId: 'deck-1',
          front: 'B',
          createdAt: now.add(const Duration(minutes: 1)),
        ),
      ];

      expect(
        ids(build(cards, config: twoDecks.copyWith(warmup: true))),
        ids(build(cards)),
      );
    });
  });

  group('интерливинг (A7.19)', () {
    test('round-robin по колодам, ≈50/50', () {
      final List<Card> cards = <Card>[
        makeCard(
          id: 'a1',
          deckId: 'deck-1',
          front: 'A1',
          createdAt: now.add(const Duration(minutes: 1)),
        ),
        makeCard(
          id: 'a2',
          deckId: 'deck-1',
          front: 'A2',
          createdAt: now.add(const Duration(minutes: 2)),
        ),
        makeCard(
          id: 'b1',
          deckId: 'deck-2',
          front: 'B1',
          createdAt: now.add(const Duration(minutes: 3)),
        ),
        makeCard(
          id: 'b2',
          deckId: 'deck-2',
          front: 'B2',
          createdAt: now.add(const Duration(minutes: 4)),
        ),
      ];

      expect(ids(build(cards)), <String>['a1', 'a2', 'b1', 'b2']);
      expect(
        ids(build(cards, config: twoDecks.copyWith(interleave: true))),
        <String>['a1', 'b1', 'a2', 'b2'],
      );
    });

    test('одна колода — интерливинг ничего не меняет', () {
      final List<Card> cards = <Card>[
        makeCard(id: 'a', deckId: 'deck-1', front: 'A'),
        makeCard(
          id: 'b',
          deckId: 'deck-1',
          front: 'B',
          createdAt: now.add(const Duration(minutes: 1)),
        ),
      ];

      expect(
        ids(
          build(
            cards,
            config: twoDecks.copyWith(
              deckIds: <String>['deck-1'],
              interleave: true,
            ),
          ),
        ),
        <String>['a', 'b'],
      );
    });

    test('перемешивание + интерливинг: колоды чередуются', () {
      final List<Card> cards = <Card>[
        makeCard(
          id: 'a1',
          deckId: 'deck-1',
          front: 'A1',
          createdAt: now.add(const Duration(minutes: 1)),
        ),
        makeCard(
          id: 'a2',
          deckId: 'deck-1',
          front: 'A2',
          createdAt: now.add(const Duration(minutes: 2)),
        ),
        makeCard(
          id: 'a3',
          deckId: 'deck-1',
          front: 'A3',
          createdAt: now.add(const Duration(minutes: 3)),
        ),
        makeCard(
          id: 'b1',
          deckId: 'deck-2',
          front: 'B1',
          createdAt: now.add(const Duration(minutes: 4)),
        ),
        makeCard(
          id: 'b2',
          deckId: 'deck-2',
          front: 'B2',
          createdAt: now.add(const Duration(minutes: 5)),
        ),
      ];

      final List<Card> ordered = build(
        cards,
        config: twoDecks.copyWith(shuffle: true, interleave: true),
        seed: 11,
      );

      expect(ordered.map((Card card) => card.deckId), <String>[
        'deck-1',
        'deck-2',
        'deck-1',
        'deck-2',
        'deck-1',
      ], reason: 'интерливинг выполняется после перемешивания (ADR-018 §2)');
      expect(ordered.map((Card card) => card.id).toSet(), <String>{
        'a1',
        'a2',
        'a3',
        'b1',
        'b2',
      });
    });
  });

  group('перемешивание', () {
    test('детерминировано по seed и меняет порядок', () {
      final List<Card> cards = <Card>[
        for (int index = 0; index < 8; index++)
          makeCard(
            id: 'card-$index',
            deckId: 'deck-1',
            front: 'C$index',
            createdAt: now.add(Duration(minutes: index)),
          ),
      ];
      final SessionConfig shuffled = twoDecks.copyWith(shuffle: true);

      final List<String> first = ids(build(cards, config: shuffled, seed: 7));
      final List<String> second = ids(build(cards, config: shuffled, seed: 7));
      final List<String> base = ids(build(cards));

      expect(first, second, reason: 'seed фиксирует порядок');
      expect(first, isNot(base));
      expect(first.toSet(), base.toSet(), reason: 'состав тот же');
    });

    test('разминка остаётся в начале при перемешивании', () {
      final List<Card> cards = <Card>[
        makeCard(
          id: 'learned',
          deckId: 'deck-1',
          front: 'L',
          state: CardState.review,
          due: now.subtract(const Duration(minutes: 5)),
          fsrsJson: reviewFsrs(
            'learned',
            stability: 50,
            due: now.subtract(const Duration(minutes: 5)),
          ),
        ),
        for (int index = 0; index < 6; index++)
          makeCard(
            id: 'new-$index',
            deckId: 'deck-1',
            front: 'N$index',
            createdAt: now.add(Duration(minutes: index)),
          ),
      ];

      final List<String> shuffled = ids(
        build(
          cards,
          config: twoDecks.copyWith(warmup: true, shuffle: true),
          seed: 3,
        ),
      );

      expect(shuffled.first, 'learned');
      expect(shuffled, hasLength(7));
    });
  });

  group('лимит', () {
    test('лимит карточек режет выборку после порядка', () {
      final List<Card> cards = <Card>[
        for (int index = 0; index < 5; index++)
          makeCard(
            id: 'card-$index',
            deckId: 'deck-1',
            front: 'C$index',
            createdAt: now.add(Duration(minutes: index)),
          ),
      ];

      expect(
        ids(
          build(
            cards,
            config: twoDecks.copyWith(limit: const SessionLimit.cards(3)),
          ),
        ),
        <String>['card-0', 'card-1', 'card-2'],
      );
    });

    test('лимит минут не режет карточки и задаёт бюджет плана', () {
      final List<Card> cards = <Card>[
        for (int index = 0; index < 5; index++)
          makeCard(
            id: 'card-$index',
            deckId: 'deck-1',
            front: 'C$index',
            createdAt: now.add(Duration(minutes: index)),
          ),
      ];
      final SessionConfig config = twoDecks.copyWith(
        limit: const SessionLimit.minutes(10),
      );

      final SessionPlan plan = SessionBuilder.plan(
        cards: cards,
        config: config,
        failureCounts: const <String, int>{},
        now: now,
      );

      expect(plan.cards, hasLength(5));
      expect(plan.timeBudget, const Duration(minutes: 10));
      expect(plan.mode, SessionMode.classic);
      expect(plan.origin, SessionOrigin.constructor);
    });

    test(
      'план с лимитом карточек: бюджет времени не задан, режим из конфига',
      () {
        final List<Card> cards = <Card>[
          makeCard(id: 'a', deckId: 'deck-1', front: 'A'),
        ];

        final SessionPlan plan = SessionBuilder.plan(
          cards: cards,
          config: twoDecks.copyWith(
            limit: const SessionLimit.cards(1),
            mode: SessionMode.feed,
          ),
          failureCounts: const <String, int>{},
          now: now,
        );

        expect(plan.timeBudget, isNull);
        expect(plan.mode, SessionMode.feed);
        expect(ids(plan.cards), <String>['a']);
      },
    );
  });

  group('select (доступность для UI)', () {
    test('select не применяет лимит и отдаёт базовый порядок', () {
      final List<Card> cards = <Card>[
        for (int index = 0; index < 4; index++)
          makeCard(
            id: 'card-$index',
            deckId: 'deck-1',
            front: 'C$index',
            createdAt: now.add(Duration(minutes: index)),
          ),
      ];

      final List<Card> selected = SessionBuilder.select(
        cards: cards,
        config: twoDecks.copyWith(
          limit: const SessionLimit.cards(2),
          shuffle: true,
        ),
        failureCounts: const <String, int>{},
        now: now,
      );

      expect(ids(selected), <String>['card-0', 'card-1', 'card-2', 'card-3']);
    });
  });

  group('FSRS-eligibility Classic (SM-001)', () {
    /// Пул: future-due из deck-2, наступивший due и due == now из deck-1,
    /// новая карточка из deck-2.
    List<Card> pool() => <Card>[
      makeCard(
        id: 'future',
        deckId: 'deck-2',
        front: 'F',
        state: CardState.review,
        due: now.add(const Duration(days: 3)),
      ),
      makeCard(
        id: 'due',
        deckId: 'deck-1',
        front: 'D',
        state: CardState.review,
        due: now.subtract(const Duration(hours: 1)),
      ),
      makeCard(
        id: 'boundary',
        deckId: 'deck-1',
        front: 'B',
        state: CardState.learning,
        due: now,
      ),
      makeCard(id: 'new', deckId: 'deck-2', front: 'N'),
    ];

    test('select: новые и наступившие due, future-due — нет', () {
      final List<Card> selected = SessionBuilder.select(
        cards: pool(),
        config: twoDecks,
        failureCounts: const <String, int>{},
        now: now,
      );

      expect(ids(selected), <String>['due', 'boundary', 'new']);
    });

    test('plan: future-due не входит независимо от колод', () {
      final SessionPlan plan = SessionBuilder.plan(
        cards: pool(),
        config: twoDecks,
        failureCounts: const <String, int>{},
        now: now,
      );

      expect(plan.cards.map((Card card) => card.id), <String>[
        'due',
        'boundary',
        'new',
      ]);
      expect(plan.mode, SessionMode.classic);
    });

    test('граница: due == now доступен, на микросекунду позже — нет', () {
      final List<Card> cards = <Card>[
        makeCard(
          id: 'at',
          deckId: 'deck-1',
          front: 'A',
          state: CardState.review,
          due: now,
        ),
        makeCard(
          id: 'after',
          deckId: 'deck-1',
          front: 'B',
          state: CardState.review,
          due: now.add(const Duration(microseconds: 1)),
        ),
      ];

      expect(ids(build(cards)), <String>['at']);
    });

    test('недоступность не зависит от состояния карточки', () {
      final List<Card> cards = <Card>[
        makeCard(
          id: 'learning',
          deckId: 'deck-1',
          front: 'L',
          state: CardState.learning,
          due: now.add(const Duration(hours: 1)),
        ),
        makeCard(
          id: 'relearning',
          deckId: 'deck-1',
          front: 'R',
          state: CardState.relearning,
          due: now.add(const Duration(hours: 2)),
        ),
        makeCard(
          id: 'no-due',
          deckId: 'deck-1',
          front: 'X',
          state: CardState.review,
        ),
      ];

      expect(build(cards), isEmpty);
    });

    test('лимит карточек не расходуется future-due', () {
      final List<Card> cards = <Card>[
        makeCard(
          id: 'future',
          deckId: 'deck-1',
          front: 'F',
          state: CardState.review,
          due: now.add(const Duration(minutes: 1)),
        ),
        makeCard(
          id: 'due',
          deckId: 'deck-1',
          front: 'D',
          state: CardState.review,
          due: now.subtract(const Duration(hours: 1)),
        ),
      ];

      expect(
        ids(
          build(
            cards,
            config: twoDecks.copyWith(limit: const SessionLimit.cards(1)),
          ),
        ),
        <String>['due'],
      );
    });

    test('все карточки в будущем — пустая очередь и пустой план', () {
      final List<Card> cards = <Card>[
        makeCard(
          id: 'f1',
          deckId: 'deck-1',
          front: 'F1',
          state: CardState.review,
          due: now.add(const Duration(days: 1)),
        ),
        makeCard(
          id: 'f2',
          deckId: 'deck-1',
          front: 'F2',
          state: CardState.review,
          due: now.add(const Duration(days: 2)),
        ),
      ];

      expect(build(cards), isEmpty);
      expect(
        SessionBuilder.plan(
          cards: cards,
          config: twoDecks,
          failureCounts: const <String, int>{},
          now: now,
        ).cards,
        isEmpty,
        reason: 'кнопка «Начать» опирается на пустой план (ADR-018 §3)',
      );
    });

    test('feed оставляет future-due в пуле просмотра (ADR-044)', () {
      final List<String> viewed = ids(
        build(pool(), config: twoDecks.copyWith(mode: SessionMode.feed)),
      );

      expect(viewed, <String>['due', 'boundary', 'future', 'new']);
    });
  });

  group('Feed: пул, warm-up, interleave, Time Budget (SM-010, ADR-080)', () {
    SessionPlan feedPlan(
      List<Card> cards, {
      SessionConfig? config,
      int? seed,
      Map<String, int> failureCounts = const <String, int>{},
    }) {
      return SessionBuilder.plan(
        cards: cards,
        config: (config ?? twoDecks).copyWith(mode: SessionMode.feed),
        failureCounts: failureCounts,
        now: now,
        seed: seed,
      );
    }

    List<Card> many(int count, {String deckId = 'deck-1'}) => <Card>[
      for (int index = 0; index < count; index++)
        makeCard(
          id: 'card-$index',
          deckId: deckId,
          front: 'C$index',
          createdAt: now.add(Duration(minutes: index)),
        ),
    ];

    test('N cards — размер пула, а не число посещений', () {
      final SessionPlan plan = feedPlan(
        many(7),
        config: twoDecks.copyWith(limit: const SessionLimit.cards(3)),
        seed: 5,
      );

      expect(plan.mode, SessionMode.feed);
      expect(plan.cards, hasLength(3));
      expect(plan.timeBudget, isNull);

      final FeedSessionEngine engine = FeedSessionEngine.fromPlan(plan)
        ..start();
      expect(engine.state.poolSize, 3);
      engine.visit(4);
      expect(engine.state.poolSize, 3, reason: 'N не ограничивает посещения');
      expect(engine.state.cycleNumber, 2);
      expect(engine.state.canGoNext, isTrue);
    });

    test('второй цикл содержит тот же набор карточек', () {
      final SessionPlan plan = feedPlan(many(5), seed: 11);
      final FeedSessionEngine engine = FeedSessionEngine.fromPlan(plan)
        ..start();
      final Set<String> firstCycle = <String>{};
      for (int index = 0; index < plan.cards.length; index++) {
        firstCycle.add(engine.visitAt(index)!.card.id);
      }
      final Set<String> secondCycle = <String>{};
      for (
        int index = plan.cards.length;
        index < plan.cards.length * 2;
        index++
      ) {
        secondCycle.add(engine.visitAt(index)!.card.id);
      }
      expect(firstCycle, secondCycle);
      expect(firstCycle, plan.cards.map((Card card) => card.id).toSet());
    });

    test('фильтры применяются до генерации циклов', () {
      final List<Card> cards = <Card>[
        makeCard(
          id: 'tagged',
          deckId: 'deck-1',
          front: 'T',
          tags: <String>['даты'],
        ),
        makeCard(id: 'plain', deckId: 'deck-1', front: 'P'),
      ];
      final SessionPlan plan = feedPlan(
        cards,
        config: twoDecks.copyWith(tags: <String>{'даты'}),
        seed: 1,
      );
      expect(ids(plan.cards), <String>['tagged']);
      final FeedSessionEngine engine = FeedSessionEngine.fromPlan(plan)
        ..start();
      expect(
        <String>{
          for (int index = 0; index < 4; index++)
            engine.visitAt(index)!.card.id,
        },
        <String>{'tagged'},
      );
    });

    test('suspended исключается из пула Feed', () {
      final List<Card> cards = <Card>[
        makeCard(id: 'ok', deckId: 'deck-1', front: 'OK'),
        makeCard(
          id: 'suspended',
          deckId: 'deck-1',
          front: 'S',
          suspended: true,
        ),
      ];
      final SessionPlan plan = feedPlan(cards, seed: 1);
      expect(ids(plan.cards), <String>['ok']);
      final FeedSessionEngine engine = FeedSessionEngine.fromPlan(plan)
        ..start();
      expect(engine.state.poolSize, 1);
    });

    test(
      'future-due остаётся доступной: due и лимиты не ограничивают Feed',
      () {
        final List<Card> cards = <Card>[
          makeCard(
            id: 'future',
            deckId: 'deck-1',
            front: 'Будущая',
            state: CardState.review,
            due: now.add(const Duration(days: 30)),
          ),
          makeCard(
            id: 'fresh',
            deckId: 'deck-1',
            front: 'Новая',
            createdAt: now.subtract(const Duration(minutes: 1)),
          ),
        ];
        final SessionPlan plan = feedPlan(
          cards,
          config: twoDecks.copyWith(limit: const SessionLimit.cards(100)),
          seed: 1,
        );
        expect(ids(plan.cards).toSet(), <String>{'future', 'fresh'});
        expect(feedPlan(cards, seed: 1).mode, SessionMode.feed);
      },
    );

    test('пустой набор — пустой план без циклов', () {
      final SessionPlan plan = feedPlan(const <Card>[], seed: 1);
      expect(plan.cards, isEmpty);
      expect(plan.mode, SessionMode.feed);
      final FeedSessionEngine engine = FeedSessionEngine.fromPlan(plan)
        ..start();
      expect(engine.state.poolSize, 0);
      expect(engine.state.current, isNull);
    });

    test('несколько колод формируют общий пул', () {
      final List<Card> cards = <Card>[
        for (int index = 0; index < 3; index++)
          makeCard(
            id: 'a$index',
            deckId: 'deck-1',
            front: 'A$index',
            createdAt: now.add(Duration(minutes: index * 2)),
          ),
        for (int index = 0; index < 3; index++)
          makeCard(
            id: 'b$index',
            deckId: 'deck-2',
            front: 'B$index',
            createdAt: now.add(Duration(minutes: index * 2 + 1)),
          ),
      ];
      final SessionPlan plan = feedPlan(cards, seed: 1);
      expect(plan.cards, hasLength(6));
      expect(ids(plan.cards).toSet(), <String>{
        'a0',
        'a1',
        'a2',
        'b0',
        'b1',
        'b2',
      });
    });

    test('минуты: пул не режется, бюджет времени задаёт конец сессии', () {
      final SessionPlan plan = feedPlan(
        many(7),
        config: twoDecks.copyWith(limit: const SessionLimit.minutes(10)),
        seed: 1,
      );
      expect(plan.cards, hasLength(7));
      expect(plan.timeBudget, const Duration(minutes: 10));
      final FeedSessionEngine engine = FeedSessionEngine.fromPlan(plan)
        ..start();
      expect(engine.state.poolSize, 7);
    });

    test('warm-up действует только в первом цикле и не меняет пул', () {
      final List<Card> cards = <Card>[
        makeCard(
          id: 'learned-0',
          deckId: 'deck-1',
          front: 'L0',
          state: CardState.review,
          due: now,
          fsrsJson: reviewFsrs('learned-0', stability: 40),
          createdAt: now.subtract(const Duration(days: 2)),
        ),
        makeCard(
          id: 'learned-1',
          deckId: 'deck-1',
          front: 'L1',
          state: CardState.review,
          due: now,
          fsrsJson: reviewFsrs('learned-1', stability: 10),
          createdAt: now.subtract(const Duration(days: 2)),
        ),
        for (int index = 0; index < 5; index++)
          makeCard(
            id: 'new-$index',
            deckId: 'deck-1',
            front: 'N$index',
            createdAt: now.add(Duration(minutes: index)),
          ),
      ];
      final SessionPlan plan = feedPlan(
        cards,
        config: twoDecks.copyWith(
          warmup: true,
          limit: const SessionLimit.cards(100),
        ),
        seed: 21,
      );

      expect(plan.cards, hasLength(7), reason: 'warm-up не увеличивает пул');
      expect(ids(plan.cards).toSet(), hasLength(7), reason: 'без дубликатов');
      expect(plan.feedWarmupIds, <String>['learned-0', 'learned-1']);

      final FeedSessionEngine engine = FeedSessionEngine.fromPlan(plan)
        ..start();
      expect(ids(plan.cards).take(2), plan.feedWarmupIds);
      expect(
        <String>{
          for (int index = 0; index < 2; index++)
            engine.visitAt(index)!.card.id,
        },
        <String>{'learned-0', 'learned-1'},
        reason: 'первый цикл начинается с разминки',
      );
      final List<String> secondCycle = <String>[
        for (int index = 7; index < 14; index++) engine.visitAt(index)!.card.id,
      ];
      expect(secondCycle.toSet(), hasLength(7), reason: 'пул тот же');
      // Разминка — только префикс первого цикла. Если бы она применялась в
      // каждом цикле, все следующие циклы начинались бы с тех же двух
      // карточек; проверяем, что это не так хотя бы в одном из пяти циклов.
      final List<List<String>> followingCycles = <List<String>>[
        for (int cycle = 1; cycle <= 5; cycle++)
          <String>[
            for (int position = 0; position < 2; position++)
              engine.visitAt(cycle * 7 + position)!.card.id,
          ],
      ];
      expect(
        followingCycles.any(
          (List<String> prefix) =>
              prefix[0] != 'learned-0' || prefix[1] != 'learned-1',
        ),
        isTrue,
        reason: 'во втором и следующих циклах разминки нет',
      );
    });

    test('warm-up не превышает размер пула при малом N', () {
      final List<Card> cards = <Card>[
        for (int index = 0; index < 5; index++)
          makeCard(
            id: 'learned-$index',
            deckId: 'deck-1',
            front: 'L$index',
            state: CardState.review,
            due: now,
            fsrsJson: reviewFsrs('learned-$index', stability: 10.0 + index),
          ),
      ];
      final SessionPlan plan = feedPlan(
        cards,
        config: twoDecks.copyWith(
          warmup: true,
          limit: const SessionLimit.cards(2),
        ),
        seed: 3,
      );
      expect(plan.cards, hasLength(2));
      expect(plan.feedWarmupIds, hasLength(2));
      expect(plan.feedWarmupIds.toSet(), ids(plan.cards).toSet());
      final FeedSessionEngine engine = FeedSessionEngine.fromPlan(plan)
        ..start();
      expect(engine.state.poolSize, 2);
    });

    test('interleave фиксируется в плане и чередует колоды в каждом цикле', () {
      final List<Card> cards = <Card>[
        for (int index = 0; index < 3; index++)
          makeCard(
            id: 'a$index',
            deckId: 'deck-1',
            front: 'A$index',
            createdAt: now.add(Duration(minutes: index * 2)),
          ),
        for (int index = 0; index < 3; index++)
          makeCard(
            id: 'b$index',
            deckId: 'deck-2',
            front: 'B$index',
            createdAt: now.add(Duration(minutes: index * 2 + 1)),
          ),
      ];
      final SessionPlan plan = feedPlan(
        cards,
        config: twoDecks.copyWith(
          interleave: true,
          limit: const SessionLimit.cards(100),
        ),
        seed: 8,
      );
      expect(plan.feedInterleave, isTrue);

      final FeedSessionEngine engine = FeedSessionEngine.fromPlan(plan)
        ..start();
      for (int cycle = 0; cycle < 3; cycle++) {
        final List<String> decks = <String>[
          for (int position = 0; position < 6; position++)
            engine.visitAt(cycle * 6 + position)!.card.deckId,
        ];
        expect(decks, <String>[
          'deck-1',
          'deck-2',
          'deck-1',
          'deck-2',
          'deck-1',
          'deck-2',
        ]);
      }
    });

    test('shuffle не меняет пул Feed: порядок циклов всегда случайный', () {
      final List<Card> cards = many(5);
      final SessionPlan shuffled = feedPlan(
        cards,
        config: twoDecks.copyWith(
          shuffle: true,
          limit: const SessionLimit.cards(100),
        ),
        seed: 13,
      );
      final SessionPlan plain = feedPlan(cards, seed: 13);

      expect(ids(shuffled.cards), ids(plain.cards));
      expect(shuffled.feedSeed, plain.feedSeed);

      final FeedSessionEngine a = FeedSessionEngine.fromPlan(shuffled)..start();
      final FeedSessionEngine b = FeedSessionEngine.fromPlan(plain)..start();
      for (int index = 0; index < 15; index++) {
        expect(a.visitAt(index)!.card.id, b.visitAt(index)!.card.id);
      }
      final List<String> poolOrder = ids(plain.cards);
      final bool anyCycleShuffled = <int>[0, 1, 2, 3].any((int cycle) {
        final List<String> order = <String>[
          for (int position = 0; position < poolOrder.length; position++)
            b.visitAt(cycle * poolOrder.length + position)!.card.id,
        ];
        return order.join(',') != poolOrder.join(',');
      });
      expect(
        anyCycleShuffled,
        isTrue,
        reason: 'циклы ленты всегда перемешиваются независимо от shuffle',
      );
    });

    test('seed фиксирует циклы плана', () {
      final List<Card> cards = many(5);
      final SessionPlan a = feedPlan(cards, seed: 31);
      final SessionPlan b = feedPlan(cards, seed: 31);
      final FeedSessionEngine ea = FeedSessionEngine.fromPlan(a)..start();
      final FeedSessionEngine eb = FeedSessionEngine.fromPlan(b)..start();
      for (int index = 0; index < 20; index++) {
        expect(ea.visitAt(index)!.card.id, eb.visitAt(index)!.card.id);
      }
    });

    test(
      'Classic сохраняет прежнюю семантику N/shuffle/warm-up/interleave',
      () {
        final SessionPlan plan = SessionBuilder.plan(
          cards: many(7),
          config: twoDecks.copyWith(
            limit: const SessionLimit.cards(3),
            shuffle: true,
            warmup: true,
            interleave: true,
          ),
          failureCounts: const <String, int>{},
          now: now,
          seed: 5,
        );
        expect(plan.mode, SessionMode.classic);
        expect(plan.cards, hasLength(3));
        expect(plan.feedWarmupIds, isEmpty);
        expect(plan.feedSeed, isNull);
        expect(plan.feedInterleave, isFalse);
      },
    );
  });

  /// F-10 / RM-12, решение владельца A (2026-12-07): лента — самостоятельный
  /// режим свободного просмотра, `buriedUntil` не ограничивает показ карточек.
  /// Правило действует для **обоих** входов ленты, поэтому пул конструктора
  /// (`SessionBuilder`, `SessionMode.feed`) обязан сохранять buried-карточки —
  /// ровно как `FeedSessionEngine.buildBrowseQueue` для ленты из колоды.
  ///
  /// Плановое изучение не меняется: Classic исключает buried по-прежнему
  /// (ADR-008/ADR-018, RM-12 defense в `ReviewSessionEngine.start`).
  group('F-10 (решение A): buried в пуле ленты', () {
    SessionPlan feedPlan(List<Card> cards, {SessionConfig? config, int? seed}) {
      return SessionBuilder.plan(
        cards: cards,
        config: (config ?? twoDecks).copyWith(mode: SessionMode.feed),
        failureCounts: const <String, int>{},
        now: now,
        seed: seed ?? 3,
      );
    }

    /// Карточка, отложенная до [offset] относительно [now].
    Card buried(String id, Duration offset) => makeCard(
      id: id,
      deckId: 'deck-1',
      front: id,
      buriedUntil: now.add(offset),
    );

    test('F10-2: Feed-план из конструктора сохраняет будущий buried', () {
      // RED до решения A: `SessionBuilder._matches` фильтровал buried для
      // обоих режимов, поэтому лента из конструктора теряла карточку,
      // которую лента из колоды показывала.
      final List<Card> cards = <Card>[
        makeCard(id: 'ok', deckId: 'deck-1', front: 'OK'),
        buried('buried-future', const Duration(hours: 1)),
      ];

      final SessionPlan plan = feedPlan(cards);

      expect(plan.mode, SessionMode.feed);
      expect(ids(plan.cards).toSet(), <String>{
        'ok',
        'buried-future',
      }, reason: 'решение A: buried не ограничивает пул ленты');

      // Пул доходит до движка без повторной фильтрации buried.
      final FeedSessionEngine engine = FeedSessionEngine.fromPlan(plan)
        ..start();
      expect(engine.state.poolSize, 2);
      expect(
        <String>{engine.visitAt(0)!.card.id, engine.visitAt(1)!.card.id},
        <String>{'ok', 'buried-future'},
      );
    });

    test('F10-1/F10-2: источник Feed не создаёт различий по buried', () {
      // Одна и та же колода: лента из колоды (`buildBrowseQueue`) и лента из
      // конструктора (пул плана) дают одинаковый состав.
      final List<Card> cards = <Card>[
        makeCard(id: 'plain', deckId: 'deck-1', front: 'P'),
        buried('buried-past', const Duration(hours: -1)),
        buried('buried-future', const Duration(hours: 1)),
      ];

      final Set<String> fromDeck = <String>{
        for (final Card card in FeedSessionEngine.buildBrowseQueue(cards))
          card.id,
      };
      final Set<String> fromConstructor = ids(feedPlan(cards).cards).toSet();

      expect(fromConstructor, fromDeck);
      expect(fromConstructor, <String>{
        'plain',
        'buried-past',
        'buried-future',
      });
    });

    test('F10-4: пул только из buried-карточек не пуст', () {
      final List<Card> cards = <Card>[
        buried('b1', const Duration(hours: 1)),
        buried('b2', const Duration(days: 2)),
        buried('b3', const Duration(hours: -1)),
      ];

      final SessionPlan plan = feedPlan(cards);
      expect(ids(plan.cards).toSet(), <String>{'b1', 'b2', 'b3'});

      final FeedSessionEngine engine = FeedSessionEngine.fromPlan(plan)
        ..start();
      expect(engine.state.poolSize, 3);
      expect(engine.state.isEmpty, isFalse);
      expect(engine.state.canGoNext, isTrue);
    });

    test('F10-7: граница buriedUntil == now доступна в пуле ленты', () {
      final List<Card> cards = <Card>[
        buried('at-boundary', Duration.zero),
        buried('after-boundary', const Duration(microseconds: 1)),
      ];

      expect(ids(feedPlan(cards).cards).toSet(), <String>{
        'at-boundary',
        'after-boundary',
      }, reason: 'лента не использует buried как фильтр вообще');
    });

    test(
      'Classic сохраняет ограничение buried (решение A его не отменяет)',
      () {
        final List<Card> cards = <Card>[
          makeCard(id: 'ok', deckId: 'deck-1', front: 'OK'),
          buried('buried-future', const Duration(hours: 1)),
          buried('buried-past', const Duration(hours: -1)),
        ];

        // Характеризация: плановое изучение исключает будущий buried и раньше,
        // и после решения A — фильтр просто перестал распространяться на Feed.
        expect(ids(build(cards)).toSet(), <String>{'ok', 'buried-past'});
        expect(
          ids(
            SessionBuilder.select(
              cards: cards,
              config: twoDecks,
              failureCounts: const <String, int>{},
              now: now,
            ),
          ).toSet(),
          <String>{'ok', 'buried-past'},
          reason: 'счётчик «Доступно» в Classic не должен учитывать buried',
        );
      },
    );

    test('Feed: счётчик доступности учитывает buried-карточки', () {
      final List<Card> cards = <Card>[
        makeCard(id: 'ok', deckId: 'deck-1', front: 'OK'),
        buried('buried-future', const Duration(hours: 1)),
      ];

      expect(
        ids(
          SessionBuilder.select(
            cards: cards,
            config: twoDecks.copyWith(mode: SessionMode.feed),
            failureCounts: const <String, int>{},
            now: now,
          ),
        ).toSet(),
        <String>{'ok', 'buried-future'},
      );
    });

    test('Feed по-прежнему исключает suspended (buried ≠ suspended)', () {
      final List<Card> cards = <Card>[
        buried('buried-future', const Duration(hours: 1)),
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

      expect(ids(feedPlan(cards).cards), <String>[
        'buried-future',
      ], reason: 'suspended остаётся исключённым, buried — нет');
    });

    test('прочие фильтры конструктора продолжают действовать на buried', () {
      final List<Card> cards = <Card>[
        makeCard(
          id: 'buried-wrong-tag',
          deckId: 'deck-1',
          front: 'WT',
          tags: <String>['язык'],
          buriedUntil: now.add(const Duration(hours: 1)),
        ),
        makeCard(
          id: 'buried-right-tag',
          deckId: 'deck-1',
          front: 'RT',
          tags: <String>['даты'],
          buriedUntil: now.add(const Duration(hours: 1)),
        ),
        makeCard(
          id: 'buried-other-deck',
          deckId: 'deck-3',
          front: 'OD',
          tags: <String>['даты'],
          buriedUntil: now.add(const Duration(hours: 1)),
        ),
      ];

      // Вариант A относится только к buried: теги и колоды фильтруют как раньше.
      final SessionPlan plan = feedPlan(
        cards,
        config: twoDecks.copyWith(tags: <String>{'даты'}),
      );
      expect(ids(plan.cards), <String>['buried-right-tag']);
    });
  });
}
