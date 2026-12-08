// SM-012 · Контракт игрового поля «Подбор пар» (ADR-033).
//
// Проверяется не «существуют ли плитки», а фактическая механика:
// - приостановленная карточка не становится игровой парой (находка SM-012);
// - пара определяется устойчивой идентичностью (cardId + сторона), а не
//   совпадением текстов, поэтому одинаковые вопросы/ответы и полностью
//   одинаковые карточки не дают ложных совпадений;
// - перемешивание — перестановка обоих сторон с сохранением идентичности,
//   детерминированная seed-ом;
// - недостаточное число подходящих карточек не запускает игру;
// - совпадение/промах/завершение меняют состояние строго один раз.
library;

import 'package:flutter_test/flutter_test.dart';

import 'package:tezo/domain/cards/card.dart';
import 'package:tezo/domain/study/match_game.dart';

import '../../../helpers/decks_fakes.dart';

/// Карточка-фикстура игрового поля.
Card card(
  int index, {
  String? front,
  String? back,
  bool suspended = false,
  CardType cardType = CardType.basic,
}) {
  return makeCard(
    id: 'card-$index',
    deckId: 'deck-1',
    front: front ?? 'Вопрос $index',
    back: back ?? 'Ответ $index',
    suspended: suspended,
    cardType: cardType,
  );
}

List<Card> deck({int count = 6}) {
  return <Card>[for (var index = 0; index < count; index++) card(index)];
}

/// Плитка конкретной карточки и стороны.
MatchTile tileOf(MatchGame game, String cardId, {required bool front}) {
  return game.tiles.singleWhere(
    (MatchTile tile) => tile.cardId == cardId && tile.isFront == front,
  );
}

void main() {
  group('SM-012 · eligibility: приостановленные и непригодные карточки', () {
    test('приостановленная карточка не входит в игровое поле', () {
      final List<Card> cards = <Card>[
        for (var index = 0; index < 7; index++)
          card(index, suspended: index == 0),
      ];
      final MatchGame game = MatchGame.build(cards: cards, seed: 1);

      expect(
        game.tiles.where((MatchTile tile) => tile.cardId == 'card-0'),
        isEmpty,
        reason: 'suspended не участвует в игре (как Classic/Feed/Practice)',
      );
      expect(
        game.tiles.any(
          (MatchTile tile) => tile.text == 'Вопрос 0' || tile.text == 'Ответ 0',
        ),
        isFalse,
      );
      expect(game.tiles, hasLength(12));
      expect(game.isPlayable, isTrue);
    });

    test('шесть доступных карточек после исключения suspended играбельны', () {
      final List<Card> cards = <Card>[
        for (var index = 0; index < 7; index++)
          card(index, suspended: index == 3),
      ];
      final MatchGame game = MatchGame.build(cards: cards, seed: 2);

      expect(game.tiles, hasLength(12));
      expect(game.isPlayable, isTrue);
      expect(
        <String>{for (final MatchTile tile in game.tiles) tile.cardId},
        <String>{'card-0', 'card-1', 'card-2', 'card-4', 'card-5', 'card-6'},
        reason: 'играются первые шесть доступных, а не приостановленная',
      );
    });

    test('меньше шести доступных — игра недоступна', () {
      final List<Card> five = <Card>[
        ...deck(count: 5),
        card(5, suspended: true),
      ];
      final MatchGame game = MatchGame.build(cards: five, seed: 3);

      expect(game.tiles, hasLength(10));
      expect(game.isPlayable, isFalse);
    });

    test('одна карточка — две плитки, игра недоступна', () {
      final MatchGame game = MatchGame.build(cards: deck(count: 1), seed: 31);

      expect(game.tiles, hasLength(2));
      expect(game.isPlayable, isFalse);
      expect(game.tiles.map((MatchTile tile) => tile.cardId).toSet(), <String>{
        'card-0',
      });
    });

    test('пустая колода: ни плиток, ни завершения, ни игры', () {
      final MatchGame game = MatchGame.build(cards: const <Card>[], seed: 4);

      expect(game.tiles, isEmpty);
      expect(game.isPlayable, isFalse);
      expect(game.isCompleted, isFalse);
      expect(game.select(0), MatchSelectionResult.ignored);
    });

    test('cloze и пустые/пробельные стороны не участвуют', () {
      final List<Card> cards = <Card>[
        ...deck(),
        card(6, cardType: CardType.cloze, back: ''),
        card(7, front: '   ', back: 'Ответ'),
        card(8, front: 'Вопрос', back: '  '),
      ];
      final MatchGame game = MatchGame.build(cards: cards, seed: 5);

      expect(game.tiles, hasLength(12));
      expect(game.tiles.map((MatchTile tile) => tile.cardId).toSet(), <String>{
        for (var index = 0; index < 6; index++) 'card-$index',
      });
    });
  });

  group('SM-012 · идентичность пары, а не текст', () {
    test('одинаковый ответ не делает чужую плитку корректной парой', () {
      final List<Card> cards = <Card>[
        card(0, back: 'Общий ответ'),
        card(1, back: 'Общий ответ'),
        ...deck().skip(2),
      ];
      final MatchGame game = MatchGame.build(cards: cards, seed: 6);
      final MatchTile question = tileOf(game, 'card-0', front: true);
      final MatchTile foreignAnswer = tileOf(game, 'card-1', front: false);
      final MatchTile ownAnswer = tileOf(game, 'card-0', front: false);

      expect(foreignAnswer.text, ownAnswer.text, reason: 'тексты одинаковы');

      expect(game.select(question.index), MatchSelectionResult.selected);
      expect(
        game.select(foreignAnswer.index),
        MatchSelectionResult.mismatch,
        reason: 'текст не является идентичностью пары',
      );
      expect(game.matched, isEmpty);
      expect(game.moves, 1);

      game.clearMismatch();
      expect(game.select(question.index), MatchSelectionResult.selected);
      expect(game.select(ownAnswer.index), MatchSelectionResult.matched);
      expect(game.matched, <int>{question.index, ownAnswer.index});
    });

    test('одинаковый вопрос не делает чужую плитку корректной парой', () {
      final List<Card> cards = <Card>[
        card(0, front: 'Общий вопрос'),
        card(1, front: 'Общий вопрос'),
        ...deck().skip(2),
      ];
      final MatchGame game = MatchGame.build(cards: cards, seed: 7);
      final MatchTile foreignQuestion = tileOf(game, 'card-1', front: true);
      final MatchTile answer = tileOf(game, 'card-0', front: false);

      game.select(foreignQuestion.index);
      expect(game.select(answer.index), MatchSelectionResult.mismatch);
      expect(game.matched, isEmpty);

      game.clearMismatch();
      game.select(tileOf(game, 'card-0', front: true).index);
      expect(game.select(answer.index), MatchSelectionResult.matched);
    });

    test('полностью одинаковые карточки остаются разными парами', () {
      final List<Card> cards = <Card>[
        card(0, front: 'Дубль', back: 'Копия'),
        card(1, front: 'Дубль', back: 'Копия'),
        ...deck().skip(2),
      ];
      final MatchGame game = MatchGame.build(cards: cards, seed: 8);

      // Перекрёстный выбор текстово идентичных плиток — не пара.
      game.select(tileOf(game, 'card-0', front: true).index);
      expect(
        game.select(tileOf(game, 'card-1', front: false).index),
        MatchSelectionResult.mismatch,
      );
      game.clearMismatch();

      // Собственная пара второй карточки по-прежнему играбельна.
      final MatchTile first = tileOf(game, 'card-1', front: true);
      final MatchTile second = tileOf(game, 'card-1', front: false);
      game.select(first.index);
      expect(game.select(second.index), MatchSelectionResult.matched);
      expect(
        game.tiles.where((MatchTile tile) => tile.cardId == 'card-0'),
        hasLength(2),
        reason: 'совпадение чужой пары не удаляет карточку',
      );
    });

    test('правильная пара — две стороны одной карточки', () {
      final MatchGame game = MatchGame.build(cards: deck(), seed: 9);
      final MatchTile front = tileOf(game, 'card-2', front: true);
      final MatchTile back = tileOf(game, 'card-2', front: false);
      // Выбор двух «вопросов» одной карточки недостижим в UI (плитка одна),
      // но контракт домена — разные стороны одной карточки.
      expect(front.cardId, back.cardId);
      expect(front.isFront, isNot(back.isFront));
      game.select(front.index);
      expect(game.select(back.index), MatchSelectionResult.matched);
    });

    test('совпавшая пара не засчитывается повторно и не меняет ходы', () {
      final MatchGame game = MatchGame.build(cards: deck(), seed: 10);
      final MatchTile first = tileOf(game, 'card-0', front: true);
      final MatchTile second = tileOf(game, 'card-0', front: false);

      game.select(first.index);
      expect(game.select(second.index), MatchSelectionResult.matched);
      expect(game.moves, 1);
      final Set<int> matched = game.matched;

      expect(game.select(first.index), MatchSelectionResult.ignored);
      expect(game.select(second.index), MatchSelectionResult.ignored);
      expect(game.moves, 1);
      expect(game.matched, matched);
      expect(game.selected, isNull);
    });

    test(
      'несколько карточек из разных колод с одинаковым текстом не коллизят',
      () {
        final List<Card> cards = <Card>[
          makeCard(id: 'a', deckId: 'deck-1', front: 'Вопрос', back: 'Ответ'),
          makeCard(id: 'b', deckId: 'deck-2', front: 'Вопрос', back: 'Ответ'),
          ...deck().skip(2),
        ];
        final MatchGame game = MatchGame.build(cards: cards, seed: 11);

        game.select(tileOf(game, 'a', front: true).index);
        expect(
          game.select(tileOf(game, 'b', front: false).index),
          MatchSelectionResult.mismatch,
        );
      },
    );
  });

  group('SM-012 · перемешивание', () {
    test('обе стороны каждой карточки на месте, идентичность не потеряна', () {
      final MatchGame game = MatchGame.build(cards: deck(), seed: 12);

      expect(game.tiles, hasLength(12));
      for (var index = 0; index < 6; index++) {
        final List<MatchTile> tiles = game.tiles
            .where((MatchTile tile) => tile.cardId == 'card-$index')
            .toList();
        expect(tiles, hasLength(2));
        expect(tiles.where((MatchTile tile) => tile.isFront), hasLength(1));
        expect(tiles.where((MatchTile tile) => !tile.isFront), hasLength(1));
      }
      expect(
        game.tiles
            .map((MatchTile tile) => '${tile.cardId}:${tile.isFront}')
            .toSet(),
        hasLength(12),
        reason: 'дублей плиток нет',
      );
    });

    test('порядок плиток — перестановка, а не исходные пары подряд', () {
      final MatchGame game = MatchGame.build(cards: deck(), seed: 0);
      final List<String> shuffled = game.tiles
          .map((MatchTile tile) => '${tile.cardId}:${tile.isFront}')
          .toList();
      final List<String> unshuffled = <String>[
        for (var index = 0; index < 6; index++) ...<String>[
          'card-$index:true',
          'card-$index:false',
        ],
      ];
      expect(
        shuffled,
        isNot(unshuffled),
        reason: 'исходный порядок вопроса/ответа не показывается как есть',
      );
    });

    test('одинаковый seed воспроизводим, другой seed меняет порядок', () {
      List<String> order(int seed) => MatchGame.build(cards: deck(), seed: seed)
          .tiles
          .map((MatchTile tile) => '${tile.cardId}:${tile.isFront}')
          .toList();

      expect(order(21), order(21));
      expect(order(21), isNot(order(22)));
    });

    test('перемешивание не меняет правильную пару', () {
      final MatchGame game = MatchGame.build(cards: deck(), seed: 13);
      final MatchTile first = tileOf(game, 'card-4', front: true);
      final MatchTile second = tileOf(game, 'card-4', front: false);
      game.select(first.index);
      expect(game.select(second.index), MatchSelectionResult.matched);
    });
  });

  group('SM-012 · состояния игры', () {
    test('первый выбор не считается ходом, второй считает ровно один', () {
      final MatchGame game = MatchGame.build(cards: deck(), seed: 14);
      final MatchTile a = tileOf(game, 'card-0', front: true);
      final MatchTile b = tileOf(game, 'card-1', front: false);

      expect(game.select(a.index), MatchSelectionResult.selected);
      expect(game.moves, 0);
      expect(game.selected, a.index);

      expect(game.select(b.index), MatchSelectionResult.mismatch);
      expect(game.moves, 1);
      expect(game.mismatch, <int>{a.index, b.index});
    });

    test('повторный тап по выбранной плитке снимает выбор без хода', () {
      final MatchGame game = MatchGame.build(cards: deck(), seed: 15);
      final MatchTile tile = game.tiles.first;

      expect(game.select(tile.index), MatchSelectionResult.selected);
      expect(game.select(tile.index), MatchSelectionResult.ignored);
      expect(game.selected, isNull);
      expect(game.moves, 0);
      expect(game.matched, isEmpty);
    });

    test('завершение: ровно шесть ходов, терминальное состояние', () {
      final MatchGame game = MatchGame.build(cards: deck(), seed: 16);

      for (var index = 0; index < 6; index++) {
        final MatchTile first = tileOf(game, 'card-$index', front: true);
        final MatchTile second = tileOf(game, 'card-$index', front: false);
        expect(game.select(first.index), MatchSelectionResult.selected);
        expect(game.select(second.index), MatchSelectionResult.matched);
      }

      expect(game.moves, 6);
      expect(game.matched, hasLength(12));
      expect(game.isCompleted, isTrue);

      final Set<int> matched = game.matched;
      expect(game.select(game.tiles.first.index), MatchSelectionResult.ignored);
      expect(game.matched, matched);
      expect(game.moves, 6);
      expect(game.isCompleted, isTrue);
    });

    test('два прогона не делят состояние', () {
      final MatchGame first = MatchGame.build(cards: deck(), seed: 17);
      final MatchGame second = MatchGame.build(cards: deck(), seed: 17);

      first.select(tileOf(first, 'card-0', front: true).index);
      expect(first.selected, isNotNull);
      expect(second.selected, isNull);
      expect(second.matched, isEmpty);
      expect(second.moves, 0);
    });
  });
}
