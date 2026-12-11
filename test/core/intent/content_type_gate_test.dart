/// S6-P5.1a · RED: `ContentTypeGate` — детекторы типов содержимого и правила.
///
/// Фиксирует контракт `lib/core/intent/content_type_gate.dart`, которого ещё
/// нет (файл создаёт Implementer S6-P5.1a-I). Поэтому красная фаза —
/// compile-level: `flutter analyze` не находит URI библиотеки. Это разрешено
/// брифом `orchestration/orch3/briefs/S6-P5.1a-T.md`.
///
/// Контракт (бриф, раздел «Контракт»):
/// * [CardCandidate] — `front`/`back` + необязательные `cardType`,
///   `sourceExcerpt`;
/// * [GateViolation] — карточка, нарушенное ограничение и непустой `evidence`;
/// * [FilterResult] — `kept` и `rejected`;
/// * [ContentTypeGate.filter] — чистый синхронный фильтр.
///
/// Семантика:
/// * `allowed` — «или»: достаточно одного совпавшего allowed-детектора;
/// * `forbidden` — «и»: карточка не должна пройти ни один forbidden-детектор;
/// * пустой `allowed` + непустой `forbidden` — действует только `forbidden`;
/// * `definitionsOnly` в `allowed` — равноправная альтернатива «определение»
///   (S7-P6.1): при `allowed = {formulas, definitionsOnly}` остаются и карточка
///   с формулой, и карточка-определение; отклоняется только карточка, не
///   прошедшая ни один allowed-детектор;
/// * `definitionsOnly` в `forbidden` — отбрасывает карточку-определение;
/// * `allowed = {definitionsOnly}` — частный случай OR: не-определение не
///   проходит ни один allowed-детектор и отклоняется даже при пустом
///   `forbidden`;
/// * пустые ограничения — всё остаётся;
/// * `FilterResult.rejected` несёт `violated` и непустой `evidence`;
/// * повторный вызов даёт тот же результат (детерминизм).
///
/// Детекторы: `numbers`, `dates`, `formulas`, `codeSnippets`, `names`,
/// `definitionsOnly`, `metaQuestions`, `trivia`, `examples` — по 4 позитивных
/// и 4 негативных кейса на каждый (бриф: «8 групп»; перечислены все девять
/// значений [ContentTypeConstraint]).
library;

import 'package:flutter_test/flutter_test.dart';

import 'package:tezo/core/intent/content_type_gate.dart';
import 'package:tezo/core/intent/user_hard_constraints.dart';

const ContentTypeGate _gate = ContentTypeGate();

/// Текст карточки в одну строку — для имени теста и `reason`.
String _label(CardCandidate card) => card.front.replaceAll('\n', r'\n');

UserHardConstraints _forbidden(ContentTypeConstraint type) =>
    UserHardConstraints(forbiddenContentTypes: <ContentTypeConstraint>{type});

UserHardConstraints _allowed(Set<ContentTypeConstraint> allowed) =>
    UserHardConstraints(allowedContentTypes: allowed);

FilterResult _run(CardCandidate card, UserHardConstraints constraints) =>
    _gate.filter(<CardCandidate>[card], constraints);

/// Ожидает ровно один отказ и возвращает нарушение.
GateViolation _expectRejected(
  CardCandidate card,
  UserHardConstraints constraints,
) {
  final FilterResult result = _run(card, constraints);
  expect(
    result.kept,
    isEmpty,
    reason: 'Карточка «${_label(card)}» должна быть отклонена: $constraints',
  );
  expect(result.rejected, hasLength(1));
  return result.rejected.single;
}

/// Ожидает, что карточка осталась нетронутой (та же инстанция).
void _expectKept(CardCandidate card, UserHardConstraints constraints) {
  final FilterResult result = _run(card, constraints);
  expect(
    result.rejected,
    isEmpty,
    reason: 'Карточка «${_label(card)}» не должна нарушать: $constraints',
  );
  expect(result.kept, hasLength(1));
  expect(result.kept.single, same(card));
}

/// Проекция результата в строки — для проверки детерминизма.
List<String> _projection(FilterResult result) => <String>[
  for (final CardCandidate card in result.kept) 'kept:${card.front}',
  for (final GateViolation violation in result.rejected)
    'rejected:${violation.card.front}|${violation.violated.name}|'
        '${violation.evidence}',
];

/// Группа тестов одного детектора: 4+ позитива и 4+ негатива.
void _detectorSuite({
  required ContentTypeConstraint type,
  required List<CardCandidate> positives,
  required List<CardCandidate> negatives,
}) {
  group('детектор «${type.name}»', () {
    for (int index = 0; index < positives.length; index++) {
      final CardCandidate card = positives[index];
      test('позитив ${index + 1}: «${_label(card)}» отклоняется', () {
        final GateViolation violation = _expectRejected(card, _forbidden(type));
        expect(violation.violated, type);
        expect(violation.card, same(card));
        expect(
          violation.evidence.trim(),
          isNotEmpty,
          reason: 'evidence обязана объяснять отказ',
        );
      });
    }
    for (int index = 0; index < negatives.length; index++) {
      final CardCandidate card = negatives[index];
      test('негатив ${index + 1}: «${_label(card)}» остаётся', () {
        _expectKept(card, _forbidden(type));
      });
    }
  });
}

void main() {
  group('детекторы: позитивы и негативы', () {
    _detectorSuite(
      type: ContentTypeConstraint.numbers,
      positives: const <CardCandidate>[
        CardCandidate(front: 'Сколько будет 2 + 2?', back: 'Четыре'),
        CardCandidate(
          front: 'Плотность воды равна 1000 кг/м³.',
          back: '1 г/см³',
        ),
        CardCandidate(
          front: 'В 1861 году в России отменили крепостное право.',
          back: '1861',
        ),
        CardCandidate(
          front: 'Кислород составляет 21 % атмосферы.',
          back: '21 %',
        ),
      ],
      negatives: const <CardCandidate>[
        CardCandidate(
          front: 'Вопрос 1. Что такое фотосинтез?',
          back: 'Процесс',
        ),
        CardCandidate(front: '1. Введение', back: 'Раздел'),
        CardCandidate(front: 'Глава 3. Строение клетки', back: 'Раздел'),
        CardCandidate(
          front: 'Карточка № 5. Что такое энтропия?',
          back: 'Мера беспорядка',
        ),
        // Число стоит внутри формулы — детектор чисел его не видит.
        CardCandidate(front: r'Формула: $x^2 + 1$', back: 'Квадрат'),
      ],
    );

    _detectorSuite(
      type: ContentTypeConstraint.dates,
      positives: const <CardCandidate>[
        CardCandidate(
          front: 'Лекция состоялась 12.05.2020.',
          back: 'Дата лекции',
        ),
        CardCandidate(front: 'В 1998 году был принят стандарт.', back: '1998'),
        CardCandidate(front: 'Год 2023 стал юбилейным.', back: '2023'),
        CardCandidate(front: 'Срок указан как 05/12/1999.', back: 'Дата сдачи'),
      ],
      negatives: const <CardCandidate>[
        CardCandidate(front: 'Вопрос 2. Что такое энтропия?', back: 'Мера'),
        CardCandidate(front: 'Глава 3. Строение клетки', back: 'Раздел'),
        CardCandidate(front: '1. Введение', back: 'Раздел'),
        CardCandidate(front: '2 + 2 = 4', back: 'Четыре'),
        CardCandidate(
          front: 'Карточка № 5. Что такое гравитация?',
          back: 'Притяжение',
        ),
      ],
    );

    _detectorSuite(
      type: ContentTypeConstraint.formulas,
      positives: const <CardCandidate>[
        CardCandidate(front: r'Формула: $F = ma$', back: 'Сила'),
        CardCandidate(front: r'Дробь: \frac{a}{b}', back: 'Отношение'),
        CardCandidate(front: r'Сумма: \sum_{i=1}^{n} a_i', back: 'Сумма'),
        CardCandidate(front: r'Интеграл: \int_0^1 x\,dx', back: 'Площадь'),
        CardCandidate(
          front: 'Греческие буквы α и β обозначают углы.',
          back: 'Углы',
        ),
      ],
      negatives: const <CardCandidate>[
        CardCandidate(
          front: 'Фотосинтез происходит в хлоропластах.',
          back: 'Хлоропласты',
        ),
        CardCandidate(
          front: 'Клетка — единица строения организма.',
          back: 'Клетка',
        ),
        CardCandidate(front: 'Ответ: четыре.', back: 'Четыре'),
        CardCandidate(
          front: 'Коэффициент полезного действия теплового двигателя.',
          back: 'КПД',
        ),
      ],
    );

    _detectorSuite(
      type: ContentTypeConstraint.codeSnippets,
      positives: const <CardCandidate>[
        CardCandidate(front: '```dart\nint x = 1;\n```', back: 'Фрагмент кода'),
        CardCandidate(
          front: 'def add(a, b):\n    return a + b',
          back: 'Функция сложения',
        ),
        CardCandidate(
          front: 'function sum(a, b) { return a + b; }',
          back: 'Функция суммы',
        ),
        CardCandidate(
          front: 'class Point { final int x; }',
          back: 'Класс точки',
        ),
        CardCandidate(
          front: 'Фрагмент кода:\n    int a = 1;\n    int b = 2;',
          back: 'Две строки с отступом',
        ),
      ],
      negatives: const <CardCandidate>[
        CardCandidate(front: 'Функция возвращает значение.', back: 'Функция'),
        CardCandidate(front: 'Объект — экземпляр класса.', back: 'Объект'),
        CardCandidate(front: 'Введение в программирование.', back: 'Введение'),
        CardCandidate(front: 'Отступ в два пробела.', back: 'Отступ'),
      ],
    );

    _detectorSuite(
      type: ContentTypeConstraint.names,
      positives: const <CardCandidate>[
        CardCandidate(
          front: 'Галилео Галилей наблюдал спутники Юпитера.',
          back: 'Наблюдения',
        ),
        CardCandidate(
          front: 'Чарльз Дарвин описал эволюцию видов.',
          back: 'Эволюция',
        ),
        CardCandidate(
          front: 'Грегор Мендель изучал наследственность.',
          back: 'Наследственность',
        ),
        CardCandidate(
          front: 'Ada Lovelace написала первую программу.',
          back: 'Программа',
        ),
      ],
      negatives: const <CardCandidate>[
        CardCandidate(front: 'Москва — столица России.', back: 'Столица'),
        CardCandidate(
          front: 'Германия — федеративная республика.',
          back: 'Федерация',
        ),
        CardCandidate(front: 'Эйнштейн родился в Германии.', back: 'Германия'),
        CardCandidate(
          front: 'Теория вероятностей изучает случайные события.',
          back: 'Вероятность',
        ),
      ],
    );

    _detectorSuite(
      type: ContentTypeConstraint.definitionsOnly,
      positives: const <CardCandidate>[
        CardCandidate(front: 'Что такое гравитация?', back: 'Притяжение'),
        CardCandidate(
          front: 'Дайте определение энтропии.',
          back: 'Мера беспорядка',
        ),
        CardCandidate(
          front: 'Определите понятие «энтропия».',
          back: 'Мера беспорядка',
        ),
        CardCandidate(
          front: 'Фотосинтез — это процесс образования органических веществ.',
          back: 'Процесс',
          cardType: 'definition',
        ),
      ],
      negatives: const <CardCandidate>[
        CardCandidate(
          front: 'Опишите процесс фотосинтеза.',
          back: 'Описание процесса',
        ),
        CardCandidate(
          front: 'Назовите три состояния вещества.',
          back: 'Твёрдое, жидкое, газообразное',
        ),
        CardCandidate(front: 'Почему лёд плавает?', back: 'Плотность'),
        CardCandidate(
          front: 'Сколько энергии выделяется при сгорании топлива?',
          back: 'Энергия',
        ),
        CardCandidate(
          front: 'Какова роль митохондрий?',
          back: 'Синтез АТФ',
          cardType: 'basic',
        ),
      ],
    );

    _detectorSuite(
      type: ContentTypeConstraint.metaQuestions,
      positives: const <CardCandidate>[
        CardCandidate(
          front: 'Что сказано в пункте 3 о строении клетки?',
          back: 'Строение клетки',
        ),
        CardCandidate(
          front: 'Вопрос 1. Какова роль митохондрий?',
          back: 'Синтез АТФ',
        ),
        CardCandidate(front: 'О чём этот документ?', back: 'О клетке'),
        CardCandidate(
          front: 'Какой раздел описывает фотосинтез?',
          back: 'Раздел 2',
        ),
      ],
      negatives: const <CardCandidate>[
        CardCandidate(
          front: 'Как работает двигатель внутреннего сгорания?',
          back: 'Цикл сгорания',
        ),
        CardCandidate(front: 'Почему небо синее?', back: 'Рассеяние'),
        CardCandidate(front: 'Перечислите виды энергии.', back: 'Виды'),
        CardCandidate(
          front: 'Сколько планет в Солнечной системе?',
          back: 'Восемь',
        ),
      ],
    );

    _detectorSuite(
      type: ContentTypeConstraint.trivia,
      positives: const <CardCandidate>[
        CardCandidate(
          front: 'На какой странице написано правило?',
          back: 'Страница 7',
        ),
        CardCandidate(
          front: 'Кто автор примера в методичке?',
          back: 'Автор методички',
        ),
        CardCandidate(front: 'В каком году была издана книга?', back: '2019'),
        CardCandidate(front: 'Сколько страниц в методичке?', back: 'Двадцать'),
      ],
      negatives: const <CardCandidate>[
        CardCandidate(
          front: 'Кто открыл закон всемирного тяготения?',
          back: 'Ньютон',
        ),
        CardCandidate(
          front: 'Какой газ выделяется при фотосинтезе?',
          back: 'Кислород',
        ),
        CardCandidate(front: 'Чему равна сила тока?', back: 'Амперы'),
        CardCandidate(front: 'Сколько ног у насекомых?', back: 'Шесть'),
      ],
    );

    _detectorSuite(
      type: ContentTypeConstraint.examples,
      positives: const <CardCandidate>[
        CardCandidate(
          front: 'Например, вода кипит при ста градусах.',
          back: 'Кипение',
        ),
        CardCandidate(
          front: 'К примеру, лёд плавает в воде.',
          back: 'Плотность',
        ),
        CardCandidate(
          front: 'Example: sodium chloride dissolves in water.',
          back: 'Растворение',
        ),
        CardCandidate(
          front: 'Например: металлы проводят ток.',
          back: 'Проводимость',
        ),
      ],
      negatives: const <CardCandidate>[
        CardCandidate(
          front: 'Металлы проводят электрический ток.',
          back: 'Проводимость',
        ),
        CardCandidate(front: 'Фотосинтез идёт на свету.', back: 'Свет'),
        CardCandidate(front: 'Двигатель преобразует энергию.', back: 'Энергия'),
        CardCandidate(front: 'Кислород поддерживает горение.', back: 'Горение'),
      ],
    );
  });

  group('комбинации allowed/forbidden', () {
    const UserHardConstraints formulasAllowedNumbersForbidden =
        UserHardConstraints(
          allowedContentTypes: <ContentTypeConstraint>{
            ContentTypeConstraint.formulas,
          },
          forbiddenContentTypes: <ContentTypeConstraint>{
            ContentTypeConstraint.numbers,
          },
        );
    const CardCandidate formulaOnly = CardCandidate(
      front: r'$F = ma$',
      back: 'Сила',
    );
    const CardCandidate formulaWithNumber = CardCandidate(
      front: r'Сила 5 Н: $F = ma$',
      back: '5 Н',
    );
    const CardCandidate noFormula = CardCandidate(
      front: 'Клетка — единица строения организма.',
      back: 'Клетка',
    );

    test('allowed={formulas}: карточка с формулой остаётся', () {
      _expectKept(formulaOnly, formulasAllowedNumbersForbidden);
    });

    test('forbidden сильнее allowed: формула с числом отклоняется', () {
      final GateViolation violation = _expectRejected(
        formulaWithNumber,
        formulasAllowedNumbersForbidden,
      );
      expect(violation.violated, ContentTypeConstraint.numbers);
      expect(violation.evidence.trim(), isNotEmpty);
      expect(violation.card, same(formulaWithNumber));
    });

    test('allowed={formulas}: карточка без формулы отклоняется', () {
      final GateViolation violation = _expectRejected(
        noFormula,
        formulasAllowedNumbersForbidden,
      );
      expect(violation.violated, ContentTypeConstraint.formulas);
      expect(violation.evidence.trim(), isNotEmpty);
    });

    test('достаточно одного allowed из нескольких', () {
      const UserHardConstraints formulasOrDates = UserHardConstraints(
        allowedContentTypes: <ContentTypeConstraint>{
          ContentTypeConstraint.formulas,
          ContentTypeConstraint.dates,
        },
      );
      const CardCandidate dateCard = CardCandidate(
        front: 'Лекция состоялась 12.05.2020.',
        back: 'Дата',
      );
      _expectKept(dateCard, formulasOrDates);
    });

    test('непустой allowed без forbidden: не-формула отклоняется', () {
      final GateViolation violation = _expectRejected(
        noFormula,
        _allowed(<ContentTypeConstraint>{ContentTypeConstraint.formulas}),
      );
      expect(violation.violated, ContentTypeConstraint.formulas);
    });

    test('пустой allowed + непустой forbidden: действует только forbidden', () {
      _expectKept(formulaOnly, _forbidden(ContentTypeConstraint.numbers));
    });

    test('противоречие allowed∩forbidden: forbidden сильнее', () {
      const UserHardConstraints contradiction = UserHardConstraints(
        allowedContentTypes: <ContentTypeConstraint>{
          ContentTypeConstraint.numbers,
        },
        forbiddenContentTypes: <ContentTypeConstraint>{
          ContentTypeConstraint.numbers,
        },
      );
      const CardCandidate numberCard = CardCandidate(
        front: 'Кислород составляет 21 % атмосферы.',
        back: '21 %',
      );
      final GateViolation violation = _expectRejected(
        numberCard,
        contradiction,
      );
      expect(violation.violated, ContentTypeConstraint.numbers);
    });
  });

  group('definitionsOnly', () {
    const UserHardConstraints definitionsAllowed = UserHardConstraints(
      allowedContentTypes: <ContentTypeConstraint>{
        ContentTypeConstraint.definitionsOnly,
      },
    );
    const CardCandidate definition = CardCandidate(
      front: 'Что такое энтропия?',
      back: 'Мера беспорядка',
    );
    const CardCandidate definitionByCardType = CardCandidate(
      front: 'Опишите фотосинтез.',
      back: 'Процесс',
      cardType: 'definition',
    );
    const CardCandidate plainQuestion = CardCandidate(
      front: 'Опишите процесс фотосинтеза.',
      back: 'Процесс',
    );
    const CardCandidate plainWithBasicType = CardCandidate(
      front: 'Опишите процесс фотосинтеза.',
      back: 'Процесс',
      cardType: 'basic',
    );

    test('определение «Что такое…» остаётся при пустом forbidden', () {
      _expectKept(definition, definitionsAllowed);
    });

    test('cardType == definition считается определением', () {
      _expectKept(definitionByCardType, definitionsAllowed);
    });

    test('не-определение отбрасывается даже при пустом forbidden', () {
      final GateViolation violation = _expectRejected(
        plainQuestion,
        definitionsAllowed,
      );
      expect(violation.violated, ContentTypeConstraint.definitionsOnly);
      expect(violation.evidence.trim(), isNotEmpty);
    });

    test('cardType != definition не спасает не-определение', () {
      final GateViolation violation = _expectRejected(
        plainWithBasicType,
        definitionsAllowed,
      );
      expect(violation.violated, ContentTypeConstraint.definitionsOnly);
    });

    test('forbidden={definitionsOnly} отклоняет определение', () {
      final GateViolation violation = _expectRejected(
        definition,
        _forbidden(ContentTypeConstraint.definitionsOnly),
      );
      expect(violation.violated, ContentTypeConstraint.definitionsOnly);
    });
  });

  group('S7-P6.1 · definitionsOnly в allowed — «или»', () {
    const UserHardConstraints formulasOrDefinitions = UserHardConstraints(
      allowedContentTypes: <ContentTypeConstraint>{
        ContentTypeConstraint.formulas,
        ContentTypeConstraint.definitionsOnly,
      },
    );
    const CardCandidate pureFormula = CardCandidate(
      front: r'$F = ma$',
      back: 'Сила',
    );
    const CardCandidate definition = CardCandidate(
      front: 'Что такое энтропия?',
      back: 'Мера беспорядка',
    );
    const CardCandidate numberWithoutFormula = CardCandidate(
      front: 'Кислород составляет 21 % атмосферы.',
      back: '21 %',
    );

    test(
      'чистая формула проходит: definitionsOnly — альтернатива, не гейт',
      () {
        _expectKept(pureFormula, formulasOrDefinitions);
      },
    );

    test('определение проходит по definitionsOnly', () {
      _expectKept(definition, formulasOrDefinitions);
    });

    test('ни формула, ни определение: отказ по первому allowed', () {
      final GateViolation violation = _expectRejected(
        numberWithoutFormula,
        formulasOrDefinitions,
      );
      // OR-семантика: карточка отброшена, потому что не сработал ни один
      // allowed-детектор; `violated` детерминированно — первый allowed в
      // enum-порядке (formulas раньше definitionsOnly).
      expect(violation.violated, ContentTypeConstraint.formulas);
      expect(violation.evidence.trim(), isNotEmpty);
      expect(violation.card, same(numberWithoutFormula));
    });
  });

  group('S7-P6.1 · definitionsOnly в forbidden — «и»', () {
    const UserHardConstraints definitionsForbidden = UserHardConstraints(
      forbiddenContentTypes: <ContentTypeConstraint>{
        ContentTypeConstraint.definitionsOnly,
      },
    );
    const CardCandidate definition = CardCandidate(
      front: 'Что такое энтропия?',
      back: 'Мера беспорядка',
    );
    const CardCandidate pureFormula = CardCandidate(
      front: r'$F = ma$',
      back: 'Сила',
    );

    test('карточка-определение отбрасывается', () {
      final GateViolation violation = _expectRejected(
        definition,
        definitionsForbidden,
      );
      expect(violation.violated, ContentTypeConstraint.definitionsOnly);
      expect(violation.evidence.trim(), isNotEmpty);
      expect(violation.card, same(definition));
    });

    test('не-определение остаётся: запрет не трогает формулу', () {
      _expectKept(pureFormula, definitionsForbidden);
    });
  });

  group('пустые ограничения', () {
    const List<CardCandidate> allKinds = <CardCandidate>[
      CardCandidate(front: 'Сколько будет 2 + 2?', back: 'Четыре'),
      CardCandidate(front: 'Лекция 12.05.2020.', back: 'Дата'),
      CardCandidate(front: r'Формула: $F = ma$', back: 'Сила'),
      CardCandidate(front: 'Например, лёд плавает.', back: 'Вода'),
      CardCandidate(front: 'Что такое энтропия?', back: 'Мера'),
      CardCandidate(front: 'На какой странице правило?', back: 'Страница 5'),
    ];

    test('UserHardConstraints.none: всё остаётся в исходном порядке', () {
      final FilterResult result = _gate.filter(
        allKinds,
        UserHardConstraints.none,
      );
      expect(result.rejected, isEmpty);
      expect(result.kept, hasLength(allKinds.length));
      for (int index = 0; index < allKinds.length; index++) {
        expect(result.kept[index], same(allKinds[index]));
      }
    });

    test('явно пустые allowed/forbidden эквивалентны none', () {
      const UserHardConstraints empty = UserHardConstraints(
        allowedContentTypes: <ContentTypeConstraint>{},
        forbiddenContentTypes: <ContentTypeConstraint>{},
      );
      final FilterResult result = _gate.filter(allKinds, empty);
      expect(result.rejected, isEmpty);
      expect(result.kept, hasLength(allKinds.length));
      for (int index = 0; index < allKinds.length; index++) {
        expect(result.kept[index], same(allKinds[index]));
      }
    });

    test('пустой список карточек: оба списка результата пусты', () {
      final FilterResult result = _gate.filter(
        const <CardCandidate>[],
        UserHardConstraints.none,
      );
      expect(result.kept, isEmpty);
      expect(result.rejected, isEmpty);
    });
  });

  group('FilterResult.rejected', () {
    const Set<ContentTypeConstraint> forbiddenTypes = <ContentTypeConstraint>{
      ContentTypeConstraint.numbers,
      ContentTypeConstraint.dates,
      ContentTypeConstraint.formulas,
      ContentTypeConstraint.metaQuestions,
      ContentTypeConstraint.trivia,
    };
    const UserHardConstraints constraints = UserHardConstraints(
      forbiddenContentTypes: forbiddenTypes,
    );

    test('несёт violated, непустой evidence и ту же карточку', () {
      const List<CardCandidate> cards = <CardCandidate>[
        CardCandidate(front: 'Кислород составляет 21 %.', back: '21'),
        CardCandidate(front: 'Лекция 12.05.2020.', back: 'Дата'),
        CardCandidate(front: r'$F = ma$', back: 'Сила'),
        CardCandidate(front: 'О чём этот документ?', back: 'О клетке'),
        CardCandidate(front: 'На какой странице правило?', back: 'Страница 7'),
      ];
      final FilterResult result = _gate.filter(cards, constraints);
      expect(result.kept, isEmpty);
      expect(result.rejected, hasLength(cards.length));
      for (final GateViolation violation in result.rejected) {
        expect(forbiddenTypes, contains(violation.violated));
        expect(
          violation.evidence.trim(),
          isNotEmpty,
          reason: 'evidence обязана объяснять отказ',
        );
        expect(cards, contains(violation.card));
      }
    });

    test('rejected и kept не пересекаются', () {
      const CardCandidate numberCard = CardCandidate(
        front: 'Кислород составляет 21 %.',
        back: '21',
      );
      const CardCandidate plainCard = CardCandidate(
        front: 'Клетка — единица строения организма.',
        back: 'Клетка',
      );
      final FilterResult result = _gate.filter(const <CardCandidate>[
        numberCard,
        plainCard,
      ], _forbidden(ContentTypeConstraint.numbers));
      expect(result.kept, hasLength(1));
      expect(result.rejected, hasLength(1));
      expect(result.kept.single, same(plainCard));
      expect(result.rejected.single.card, same(numberCard));
      expect(result.rejected.single.violated, ContentTypeConstraint.numbers);
      expect(result.kept, isNot(contains(result.rejected.single.card)));
    });
  });

  group('детерминизм', () {
    const List<CardCandidate> cards = <CardCandidate>[
      CardCandidate(front: 'Сколько будет 2 + 2?', back: 'Четыре'),
      CardCandidate(front: 'Лекция 12.05.2020.', back: 'Дата'),
      CardCandidate(front: r'Формула: $F = ma$', back: 'Сила'),
      CardCandidate(front: 'Что такое энтропия?', back: 'Мера'),
      CardCandidate(front: 'О чём этот документ?', back: 'О клетке'),
      CardCandidate(front: 'Например, лёд плавает.', back: 'Вода'),
    ];
    const UserHardConstraints constraints = UserHardConstraints(
      allowedContentTypes: <ContentTypeConstraint>{
        ContentTypeConstraint.formulas,
        ContentTypeConstraint.dates,
        ContentTypeConstraint.definitionsOnly,
      },
      forbiddenContentTypes: <ContentTypeConstraint>{
        ContentTypeConstraint.numbers,
        ContentTypeConstraint.trivia,
      },
    );

    test('повторный вызов даёт те же kept/rejected и evidence', () {
      final FilterResult first = _gate.filter(cards, constraints);
      final FilterResult second = _gate.filter(cards, constraints);
      expect(_projection(second), _projection(first));
      expect(second.kept, hasLength(first.kept.length));
      for (int index = 0; index < first.kept.length; index++) {
        expect(second.kept[index], same(first.kept[index]));
      }
      expect(second.rejected, hasLength(first.rejected.length));
      for (int index = 0; index < first.rejected.length; index++) {
        expect(second.rejected[index].card, same(first.rejected[index].card));
        expect(second.rejected[index].violated, first.rejected[index].violated);
        expect(second.rejected[index].evidence, first.rejected[index].evidence);
      }
    });

    test('разные экземпляры гейта дают тот же результат', () {
      const ContentTypeGate another = ContentTypeGate();
      expect(
        _projection(another.filter(cards, constraints)),
        _projection(_gate.filter(cards, constraints)),
      );
    });

    test('kept сохраняет порядок входа при нескольких allowed', () {
      const UserHardConstraints formulasOrDates = UserHardConstraints(
        allowedContentTypes: <ContentTypeConstraint>{
          ContentTypeConstraint.formulas,
          ContentTypeConstraint.dates,
        },
      );
      const CardCandidate dateCard = CardCandidate(
        front: 'Лекция 12.05.2020.',
        back: 'Дата',
      );
      const CardCandidate plainCard = CardCandidate(
        front: 'Клетка — единица строения организма.',
        back: 'Клетка',
      );
      const CardCandidate formulaCard = CardCandidate(
        front: r'$F = ma$',
        back: 'Сила',
      );
      final FilterResult result = _gate.filter(const <CardCandidate>[
        dateCard,
        plainCard,
        formulaCard,
      ], formulasOrDates);
      expect(
        result.kept.map((CardCandidate card) => card.front).toList(),
        <String>[dateCard.front, formulaCard.front],
      );
      expect(result.rejected, hasLength(1));
      expect(result.rejected.single.card, same(plainCard));
      expect(<ContentTypeConstraint>{
        ContentTypeConstraint.formulas,
        ContentTypeConstraint.dates,
      }, contains(result.rejected.single.violated));
    });
  });
}
