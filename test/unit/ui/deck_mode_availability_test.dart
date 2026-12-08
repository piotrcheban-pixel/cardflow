// SM-012 · Доступность «Подбора пар» в листе режимов (ADR-033).
//
// Лист режимов — точка входа в игру: он либо предлагает «Подбор пар», либо
// объясняет, почему режим недоступен. Счётчик доступных карточек обязан
// совпадать с фильтром `MatchGame.build`, иначе пользователь открывает
// «доступную» игру и сразу видит пустое состояние.
library;

import 'package:flutter_test/flutter_test.dart';

import 'package:tezo/domain/cards/card.dart';
import 'package:tezo/domain/study/answer_type.dart';
import 'package:tezo/domain/study/study_queue.dart';
import 'package:tezo/ui/decks/deck_modes_sheet.dart';

import '../../helpers/decks_fakes.dart';

Card card(
  int index, {
  bool suspended = false,
  CardType cardType = CardType.basic,
  String? front,
  String? back,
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

void main() {
  group('DeckModeAvailability · Подбор пар (SM-012)', () {
    test('приостановленные карточки не считаются доступными для пар', () {
      final List<Card> cards = <Card>[
        ...<Card>[for (var index = 0; index < 6; index++) card(index)],
        card(6, suspended: true),
      ];

      final DeckModeAvailability availability = DeckModeAvailability.fromCards(
        cards,
      );

      expect(
        availability.matchableCount,
        6,
        reason: 'suspended не участвует в игре и не обещается в листе режимов',
      );
    });

    test('шесть карточек с одной приостановленной — режим недоступен', () {
      final List<Card> cards = <Card>[
        for (var index = 0; index < 6; index++)
          card(index, suspended: index == 2),
      ];

      final DeckModeAvailability availability = DeckModeAvailability.fromCards(
        cards,
      );

      expect(availability.matchableCount, 5);
      expect(
        availability.matchableCount >= 6,
        isFalse,
        reason: 'условие доступности режима в листе — не меньше шести',
      );
    });

    test('cloze и пустые стороны, как и раньше, не считаются', () {
      final List<Card> cards = <Card>[
        ...<Card>[for (var index = 0; index < 6; index++) card(index)],
        card(6, cardType: CardType.cloze, back: ''),
        card(7, front: '   '),
        card(8, back: '  '),
      ];

      expect(DeckModeAvailability.fromCards(cards).matchableCount, 6);
    });
  });

  group('DeckModeAvailability · Study-режимы (RM-01)', () {
    final DateTime now = DateTime.utc(2026, 12, 6, 12);

    List<Card> shortAnswerDeck({
      int active = 0,
      int suspended = 0,
      int activeOffset = 0,
    }) {
      return <Card>[
        for (var index = 0; index < active; index++) card(index + activeOffset),
        for (var index = 0; index < suspended; index++)
          card(index + active + activeOffset, suspended: true),
      ];
    }

    test('9. Test count не включает suspended', () {
      final DeckModeAvailability availability = DeckModeAvailability.fromCards(
        shortAnswerDeck(active: 5, suspended: 2),
      );

      expect(
        availability.testCount,
        5,
        reason: 'приостановленные карточки не становятся вопросами «Теста»',
      );
    });

    test('10. Typing count не включает suspended', () {
      final DeckModeAvailability availability = DeckModeAvailability.fromCards(
        shortAnswerDeck(active: 5, suspended: 2),
      );

      expect(availability.typingCount, 5);
    });

    test('11. True / False count не включает suspended', () {
      final DeckModeAvailability availability = DeckModeAvailability.fromCards(
        shortAnswerDeck(active: 5, suspended: 2),
      );

      expect(
        availability.trueFalseCount,
        5,
        reason: 'suspended-карточка не даёт ни вопроса, ни альтернативы',
      );
    });

    test('12. счётчик и фактическая очередь дают одинаковый набор', () {
      final List<Card> cards = shortAnswerDeck(active: 5, suspended: 2);
      final DeckModeAvailability availability = DeckModeAvailability.fromCards(
        cards,
      );
      final List<Card> typable = cards
          .where(AnswerTypes.isTypable)
          .toList(growable: false);

      expect(
        availability.typingCount,
        buildStudyQueue(typable, now: now).length,
        reason: 'лист режимов не обещает больше, чем реально начнётся',
      );
    });

    test('13. все карточки suspended — Study-режимы недоступны', () {
      final DeckModeAvailability availability = DeckModeAvailability.fromCards(
        shortAnswerDeck(suspended: 5),
      );

      expect(availability.testCount, 0);
      expect(availability.typingCount, 0);
      expect(availability.trueFalseCount, 0);
    });

    test('14. после фильтрации недостаточно карточек — счётчик 0', () {
      final DeckModeAvailability availability = DeckModeAvailability.fromCards(
        shortAnswerDeck(active: 1, suspended: 3),
      );

      expect(
        availability.testCount,
        0,
        reason: 'без eligible-дистракторов вопрос не строится (L87)',
      );
      expect(
        availability.trueFalseCount,
        0,
        reason: 'единственная eligible-карточка не даёт альтернативы',
      );
      expect(
        availability.typingCount,
        1,
        reason: 'для «Ввода ответа» дистракторы не нужны',
      );
    });

    test('15. несколько колод не возвращают suspended в счётчики', () {
      final List<Card> cards = <Card>[
        ...shortAnswerDeck(active: 5),
        makeCard(
          id: 'other-deck-active',
          deckId: 'deck-2',
          front: 'Вопрос другой колоды',
          back: 'Ядро',
        ),
        makeCard(
          id: 'other-deck-suspended-1',
          deckId: 'deck-2',
          front: 'Скрытый вопрос 1',
          back: 'Мембрана',
          suspended: true,
        ),
        makeCard(
          id: 'other-deck-suspended-2',
          deckId: 'deck-2',
          front: 'Скрытый вопрос 2',
          back: 'Вакуоль',
          suspended: true,
        ),
      ];

      final DeckModeAvailability availability = DeckModeAvailability.fromCards(
        cards,
      );

      expect(availability.typingCount, 6);
      expect(availability.testCount, 6);
      expect(availability.trueFalseCount, 6);
    });

    test('16. отложенная карточка не увеличивает счётчик', () {
      // Та же граница `buriedUntil`, что в `buildStudyQueue`: счётчик и очередь
      // обязаны совпадать и по отложенным карточкам (RM-01).
      final List<Card> cards = <Card>[
        ...shortAnswerDeck(active: 5),
        makeCard(
          id: 'buried',
          deckId: 'deck-1',
          front: 'Отложенный вопрос',
          back: 'Вакуоль',
          buriedUntil: now.add(const Duration(hours: 1)),
        ),
      ];

      final DeckModeAvailability availability = DeckModeAvailability.fromCards(
        cards,
        now: now,
      );

      expect(availability.typingCount, 5);
      expect(availability.testCount, 5);
      expect(
        availability.trueFalseCount,
        5,
        reason: 'отложенная карточка не даёт вопроса/альтернативы',
      );
    });
  });
}
