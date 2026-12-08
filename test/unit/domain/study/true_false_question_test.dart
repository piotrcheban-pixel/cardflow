import 'package:flutter_test/flutter_test.dart';

import 'package:tezo/domain/cards/card.dart';
import 'package:tezo/domain/study/true_false_question.dart';

/// Вопросы «Верно/Неверно» (7.16).
void main() {
  Card card(String id, String front, String back, {bool suspended = false}) =>
      Card(
        id: id,
        deckId: 'deck-1',
        front: front,
        back: back,
        cardType: CardType.basic,
        state: CardState.newCard,
        suspended: suspended,
        createdAt: DateTime.utc(2026, 11, 16),
        updatedAt: DateTime.utc(2026, 11, 16),
      );

  final List<Card> deck = <Card>[
    card('a', 'Органоид?', 'Митохондрия'),
    card('b', 'Органоид 2?', 'Рибосома'),
    card('c', 'Органоид 3?', 'Лизосома'),
  ];

  test('утверждение — правильный ответ или дистрактор из колоды', () {
    for (var seed = 0; seed < 8; seed++) {
      final question = buildTrueFalseQuestion(
        card: deck.first,
        deck: deck,
        seed: seed,
      )!;
      expect(<String>[
        'Митохондрия',
        'Рибосома',
        'Лизосома',
      ], contains(question.shownAnswer));
      if (question.isTrue) {
        expect(question.shownAnswer, 'Митохондрия');
      } else {
        expect(question.shownAnswer, isNot('Митохондрия'));
      }
    }
  });

  test('50/50 воспроизводимо по seed', () {
    for (var seed = 0; seed < 4; seed++) {
      final first = buildTrueFalseQuestion(
        card: deck.first,
        deck: deck,
        seed: seed,
      )!;
      final second = buildTrueFalseQuestion(
        card: deck.first,
        deck: deck,
        seed: seed,
      )!;
      expect(first.isTrue, second.isTrue);
      expect(first.shownAnswer, second.shownAnswer);
    }
  });

  test('нет другого ответа — вопрос не строится', () {
    final single = <Card>[card('only', 'Вопрос?', 'Ответ')];
    expect(buildTrueFalseQuestion(card: single.first, deck: single), isNull);
    expect(hasTrueFalseAlternative(single.first, single), isFalse);
  });

  // 7.17, ADR-034: формула — допустимый дистрактор, иначе формат утверждения
  // выдаёт, верно оно или нет (формула/обычный ответ).
  test('формульный ответ годится в дистракторы', () {
    final formulaDeck = <Card>[
      card('a', 'Вопрос 1', r'$x_1 = b$'),
      card('b', 'Вопрос 2', r'$x_0 = a$'),
    ];
    expect(hasTrueFalseAlternative(formulaDeck[1], formulaDeck), isTrue);
    for (var seed = 0; seed < 4; seed++) {
      final TrueFalseQuestion question = buildTrueFalseQuestion(
        card: formulaDeck[1],
        deck: formulaDeck,
        seed: seed,
      )!;
      expect(
        question.shownAnswer,
        contains(r'$'),
        reason: 'утверждение в том же формате, что и ответы колоды',
      );
    }
  });

  test('вопросы для колоды: только карточки с альтернативой', () {
    final mixed = <Card>[
      deck.first,
      deck[1],
      card('empty', 'Вопрос без ответа?', ''),
      card('long', 'Вопрос?', r'$x^2$'),
    ];
    final questions = buildTrueFalseQuestions(cards: mixed);
    // 'a' и 'b' — вопросы с короткими ответами; 'long' тоже получает вопрос
    // (утверждение может быть формулой, дистрактор — короткий ответ), 'empty'
    // исключён: нет правильного ответа.
    expect(questions, hasLength(3));
    expect(questions.map((question) => question.card.id), <String>[
      'a',
      'b',
      'long',
    ]);
  });

  group('Верно/Неверно · suspended (RM-01)', () {
    test('24. suspended-карточка не становится ложной альтернативой', () {
      final List<Card> deck = <Card>[
        card('a', 'Органоид?', 'Митохондрия'),
        card('s', 'Скрытый вопрос?', 'Рибосома', suspended: true),
      ];

      expect(
        buildTrueFalseQuestion(card: deck.first, deck: deck),
        isNull,
        reason: 'альтернативы из suspended не существует',
      );
    });

    test('25. правильная альтернатива остаётся допустимой', () {
      final List<Card> deck = <Card>[
        card('a', 'Органоид?', 'Митохондрия'),
        card('b', 'Органоид 2?', 'Рибосома'),
      ];

      for (var seed = 0; seed < 8; seed++) {
        final TrueFalseQuestion question = buildTrueFalseQuestion(
          card: deck.first,
          deck: deck,
          seed: seed,
        )!;
        expect(
          question.shownAnswer,
          question.isTrue ? 'Митохондрия' : 'Рибосома',
          reason: 'обе допустимые альтернативы сохраняются',
        );
      }
    });

    test('26. неверная альтернатива — только из допустимого набора', () {
      final List<Card> deck = <Card>[
        card('a', 'Органоид?', 'Митохондрия'),
        card('b', 'Органоид 2?', 'Рибосома'),
        card('c', 'Органоид 3?', 'Хлоропласт'),
        card('s1', 'Скрытый 1?', 'Лизосома', suspended: true),
        card('s2', 'Скрытый 2?', 'Ядро', suspended: true),
      ];
      const Set<String> eligible = <String>{
        'Митохондрия',
        'Рибосома',
        'Хлоропласт',
      };

      for (var seed = 0; seed < 32; seed++) {
        final TrueFalseQuestion question = buildTrueFalseQuestion(
          card: deck.first,
          deck: deck,
          seed: seed,
        )!;
        expect(
          eligible,
          contains(question.shownAnswer),
          reason: 'утверждение не раскрывает suspended-ответ (seed $seed)',
        );
      }
    });

    test('27. недостаток альтернатив — вопрос не строится', () {
      final List<Card> deck = <Card>[
        card('a', 'Вопрос?', 'Ответ'),
        card('s1', 'Скрытый 1?', 'Альтернатива 1', suspended: true),
        card('s2', 'Скрытый 2?', 'Альтернатива 2', suspended: true),
      ];

      expect(buildTrueFalseQuestion(card: deck.first, deck: deck), isNull);
      expect(hasTrueFalseAlternative(deck.first, deck), isFalse);
    });

    test('28. дубликат текста suspended не подменяет утверждение', () {
      final List<Card> deck = <Card>[
        card('a', 'Вопрос?', 'Ферма'),
        card('b', 'Другой вопрос?', 'Мост'),
        card('s', 'Скрытый вопрос?', 'мост', suspended: true),
      ];

      for (var seed = 0; seed < 16; seed++) {
        final TrueFalseQuestion question = buildTrueFalseQuestion(
          card: deck.first,
          deck: deck,
          seed: seed,
        )!;
        expect(
          question.isTrue || question.shownAnswer == 'Мост',
          isTrue,
          reason: 'вариант «мост» пришёл бы из suspended (seed $seed)',
        );
      }
    });

    test('29. suspended-карточка не становится целевым вопросом', () {
      final List<Card> deck = <Card>[
        card('a', 'Вопрос 1?', 'Митохондрия'),
        card('b', 'Вопрос 2?', 'Рибосома'),
        card('s', 'Скрытый вопрос?', 'Лизосома', suspended: true),
      ];

      expect(
        buildTrueFalseQuestion(card: deck.last, deck: deck),
        isNull,
        reason: 'приостановленная карточка не задание режима',
      );
      expect(hasTrueFalseAlternative(deck.last, deck), isFalse);
      expect(
        buildTrueFalseQuestions(cards: deck)
            .map((TrueFalseQuestion question) => question.card.id),
        isNot(contains('s')),
      );
    });

    test('30. повторная генерация не возвращает исключённые карточки', () {
      final List<Card> deck = <Card>[
        card('a', 'Вопрос 1?', 'Митохондрия'),
        card('b', 'Вопрос 2?', 'Рибосома'),
        card('c', 'Вопрос 3?', 'Хлоропласт'),
        card('s', 'Скрытый вопрос?', 'Секрет', suspended: true),
      ];

      for (final int seed in <int>[0, 1, 2]) {
        final List<TrueFalseQuestion> questions = buildTrueFalseQuestions(
          cards: deck,
          seed: seed,
        );
        expect(
          questions.map((TrueFalseQuestion question) => question.card.id),
          isNot(contains('s')),
        );
        expect(
          questions.map((TrueFalseQuestion question) => question.shownAnswer),
          isNot(contains('Секрет')),
          reason: 'suspended-ответ не возвращается и при повторной генерации',
        );
      }
    });
  });
}
