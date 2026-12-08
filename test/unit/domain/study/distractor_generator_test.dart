import 'package:flutter_test/flutter_test.dart';

import 'package:tezo/domain/cards/card.dart';
import 'package:tezo/domain/study/answer_type.dart';
import 'package:tezo/domain/study/distractor_generator.dart';

/// Дистракторы из колоды (7.15).
void main() {
  const generator = DistractorGenerator();

  List<Card> deck({
    List<String> answers = const <String>[
      'Митохондрия',
      'Рибосома',
      'Хлоропласт',
      'Лизосома',
      'Гольджи',
    ],
  }) {
    return <Card>[
      for (var index = 0; index < answers.length; index++)
        Card(
          id: 'card-$index',
          deckId: 'deck-1',
          front: 'Вопрос $index?',
          back: answers[index],
          cardType: CardType.basic,
          state: CardState.newCard,
          createdAt: DateTime.utc(2026, 11, 16),
          updatedAt: DateTime.utc(2026, 11, 16),
        ),
    ];
  }

  test('три дистрактора из колоды, правильный ровно один', () {
    final cards = deck();
    final set = generator.buildQuestion(cards.first, cards)!;
    expect(set.options, hasLength(4));
    expect(set.options[set.correctIndex], 'Митохондрия');
    final Set<String> unique = set.options.toSet();
    expect(unique, hasLength(4), reason: 'без повторов');
    expect(
      set.options.where((String option) => option == 'Митохондрия'),
      hasLength(1),
    );
  });

  test('позиция правильного воспроизводима по seed', () {
    final cards = deck();
    final first = generator.buildQuestion(cards.first, cards, seed: 42)!;
    final second = generator.buildQuestion(cards.first, cards, seed: 42)!;
    expect(first.correctIndex, second.correctIndex);
    expect(first.options, second.options);
  });

  test(
    'правильный ответ не попадает в дистракторы даже при другом регистре',
    () {
      final cards = deck(
        answers: const <String>['ферма', 'мост', 'Ферма', 'балка', 'рама'],
      );
      final set = generator.buildQuestion(cards.first, cards)!;
      expect(
        set.options.where((String option) => option.toLowerCase() == 'ферма'),
        hasLength(1),
      );
    },
  );

  test('недостаточно карточек → null (карточка пропускается)', () {
    final cards = deck(answers: const <String>['ферма', 'мост']);
    expect(generator.buildQuestion(cards.first, cards), isNull);
  });

  test('ИИ-дистракторы используются, если колода мала', () {
    final cards = deck(answers: const <String>['ферма', 'мост']);
    final set = generator.buildQuestion(
      cards.first,
      cards,
      aiDistractors: const <String>['арка', 'рама', 'балка'],
    )!;
    expect(set.options, hasLength(4));
    expect(set.correctIndex, isNot(-1));
  });

  test('ИИ-дистракторы фильтруются: дубликат правильного и пустые', () {
    final cards = deck(answers: const <String>['ферма', 'мост']);
    final set = generator.buildQuestion(
      cards.first,
      cards,
      aiDistractors: const <String>['ФЕРМА', '  ', 'арка'],
    );
    expect(set, isNull, reason: 'остался только один дистрактор');
  });

  test('числа: та же единица и правдоподобная размерность', () {
    final cards = deck(
      answers: const <String>[
        '10 м/с',
        '20 м/с',
        '2 м/с',
        '5 м/с',
        '5000 кг',
        '30 км/ч',
      ],
    );
    final set = generator.buildQuestion(cards.first, cards)!;
    final Set<String> options = set.options.toSet();
    expect(options, hasLength(4));
    expect(set.options[set.correctIndex], '10 м/с');
    for (final String option in options) {
      expect(option, endsWith('м/с'), reason: 'другие единицы не подходят');
    }
  });

  // 7.17, ADR-034: «Тест» — выбор варианта, а не ввод, поэтому формульный
  // ответ — полноценный вариант (LaTeX рендерится в кнопках).
  test('формульные ответы дают вопрос, если их хватает на дистракторы', () {
    final cards = deck(
      answers: const <String>[
        r'$x_0 = a$',
        r'$x_1 = b$',
        r'$x_2 = c$',
        r'$x_3 = d$',
      ],
    );
    final set = generator.buildQuestion(cards.first, cards)!;
    expect(set.options, hasLength(4));
    expect(set.options[set.correctIndex], r'$x_0 = a$');
    expect(
      set.options.every(
        (String answer) =>
            AnswerTypes.classifyAnswer('?', answer) == AnswerType.formula,
      ),
      isTrue,
      reason: 'формулы не смешиваются с текстовыми ответами',
    );
  });

  test('длинные ответы (long_text) — вопрос не строится', () {
    final long = Card(
      id: 'l',
      deckId: 'd',
      front: 'Вопрос?',
      back: 'Очень длинный ответ, который не помещается в кнопку варианта и потому не годится для Теста.',
      cardType: CardType.basic,
      state: CardState.newCard,
      createdAt: DateTime.utc(2026),
      updatedAt: DateTime.utc(2026),
    );
    expect(
      generator.buildQuestion(long, <Card>[long, ...deck()]),
      isNull,
      reason: 'длинный ответ не вариант Теста (L87: остаётся пропуск)',
    );
  });

  test('формуле без других формул в колоде не хватает дистракторов', () {
    final formula = Card(
      id: 'f',
      deckId: 'd',
      front: 'Формула?',
      back: r'$a^2 + b^2 = c^2$',
      cardType: CardType.basic,
      state: CardState.newCard,
      createdAt: DateTime.utc(2026),
      updatedAt: DateTime.utc(2026),
    );
    expect(generator.buildQuestion(formula, <Card>[formula]), isNull);
  });

  test('тип ответа дистракторов совпадает с типом карточки', () {
    final cards = deck(
      answers: const <String>['3,5', '4,5', '5,5', '6,5', '7,5'],
    );
    final set = generator.buildQuestion(cards.first, cards)!;
    expect(
      set.options.every(
        (String answer) =>
            AnswerTypes.classifyAnswer('?', answer) == AnswerType.number,
      ),
      isTrue,
    );
  });

  group('DistractorGenerator · suspended (RM-01)', () {
    Card sample(String id, String answer, {bool suspended = false}) {
      return Card(
        id: id,
        deckId: 'deck-1',
        front: 'Вопрос $id?',
        back: answer,
        cardType: CardType.basic,
        state: CardState.newCard,
        suspended: suspended,
        createdAt: DateTime.utc(2026, 12, 6),
        updatedAt: DateTime.utc(2026, 12, 6),
      );
    }

    test('17. suspended-карточка не становится дистрактором', () {
      // Единственные кандидаты — приостановленные: вопрос строить нельзя.
      final Card target = sample('target', 'Органоид');
      final List<Card> cards = <Card>[
        target,
        sample('s1', 'Рибосома', suspended: true),
        sample('s2', 'Хлоропласт', suspended: true),
        sample('s3', 'Митохондрия', suspended: true),
      ];

      expect(
        generator.buildQuestion(target, cards),
        isNull,
        reason: 'suspended-карточка не становится вариантом ответа',
      );
    });

    test('18. все дистракторы относятся к допустимым карточкам', () {
      // Ближайший по длине кандидат — приостановленная «Гольджи».
      final Card target = sample('target', 'Органоид');
      final List<Card> cards = <Card>[
        target,
        sample('a1', 'Рибосома'),
        sample('a2', 'Хлоропласт'),
        sample('a3', 'Митохондрия'),
        sample('s1', 'Гольджи', suspended: true),
        sample('s2', 'Ядро', suspended: true),
      ];

      final DistractorSet set = generator.buildQuestion(target, cards)!;
      const Set<String> eligibleAnswers = <String>{
        'Органоид',
        'Рибосома',
        'Хлоропласт',
        'Митохондрия',
      };

      expect(
        set.options.every(eligibleAnswers.contains),
        isTrue,
        reason: 'вариант из suspended-карточки раскрывает скрытый контент',
      );
      expect(set.options, isNot(contains('Гольджи')));
      expect(set.options, isNot(contains('Ядро')));
    });

    test('19. дубликат текста suspended не обходит eligibility', () {
      // Приостановленная карточка идёт первой и «занимает» текст дистрактора.
      final Card target = sample('target', 'Органоид');
      final List<Card> cards = <Card>[
        target,
        sample('s1', 'РИБОСОМА', suspended: true),
        sample('a1', 'Рибосома'),
        sample('a2', 'Хлоропласт'),
        sample('a3', 'Митохондрия'),
      ];

      final DistractorSet set = generator.buildQuestion(target, cards)!;

      expect(
        set.options,
        isNot(contains('РИБОСОМА')),
        reason: 'регистр не делает suspended-текст допустимым вариантом',
      );
      expect(set.options, contains('Рибосома'));
    });

    test('20. недостаток допустимых дистракторов — карточка пропускается', () {
      final Card target = sample('target', 'Органоид');
      final List<Card> cards = <Card>[
        target,
        sample('a1', 'Рибосома'),
        sample('a2', 'Хлоропласт'),
        sample('s1', 'Митохондрия', suspended: true),
      ];

      expect(
        generator.buildQuestion(target, cards),
        isNull,
        reason: 'suspended не добирает третий вариант',
      );
    });

    test('21. suspended не используется как fallback к ИИ-дистракторам', () {
      final Card target = sample('target', 'Органоид');
      final List<Card> cards = <Card>[
        target,
        sample('s1', 'Рибосома', suspended: true),
        sample('s2', 'Хлоропласт', suspended: true),
        sample('s3', 'Митохондрия', suspended: true),
      ];

      expect(
        generator.buildQuestion(
          target,
          cards,
          aiDistractors: const <String>['арка', 'балка'],
        ),
        isNull,
        reason: 'ИИ-резерв не легализует suspended-контент, не хватает двух',
      );

      // ИИ-дистракторы сами по себе остаются рабочим резервом (L87).
      final DistractorSet aiSet = generator.buildQuestion(
        target,
        <Card>[target],
        aiDistractors: const <String>['арка', 'балка', 'рама'],
      )!;
      expect(aiSet.options, hasLength(4));
    });

    test('22. target и варианты не образуют ложную пару по тексту', () {
      final Card target = sample('target', 'Ферма');
      final List<Card> cards = <Card>[
        target,
        sample('a1', 'Мост'),
        sample('a2', 'Балка'),
        sample('a3', 'Рама'),
        sample('s1', 'ФЕРМА', suspended: true),
      ];

      final DistractorSet set = generator.buildQuestion(target, cards)!;
      final List<String> normalizedCorrect = set.options
          .where((String option) => option.toLowerCase() == 'ферма')
          .toList(growable: false);

      expect(normalizedCorrect, hasLength(1));
      expect(set.options.toSet(), hasLength(4));
    });
  });
}
