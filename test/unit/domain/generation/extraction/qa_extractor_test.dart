import 'package:flutter_test/flutter_test.dart';

import 'package:tezo/domain/generation/extraction/extraction_intent.dart';
import 'package:tezo/domain/generation/extraction/qa_extractor.dart';

/// GH-03: дословное извлечение вопросов и ответов.
///
/// Пользователь просил «извлеки вопросы из начала методички и соответствующие
/// ответы из конца, ничего не меняя» — система генерировала **другие** вопросы.
/// Здесь проверяется детерминированный режим: намерение, блоки, сопоставление
/// по номерам, сохранение формулировок и отсутствие выдуманных ответов.
void main() {
  group('намерение извлечения', () {
    test('просьба владельца распознаётся', () {
      final ExtractionIntent? intent = detectExtractionIntent(
        'Извлеки вопросы из начала методички и соответствующие ответы из конца '
        'без изменений',
      );
      expect(intent, isNotNull);
    });

    test('обычная генерация карточек не включает режим', () {
      expect(
        detectExtractionIntent('Сделай 20 карточек по вопросам и ответам'),
        isNull,
      );
      expect(
        detectExtractionIntent('50 карточек по работе 5, вопросы и ответы'),
        isNull,
      );
      expect(
        detectExtractionIntent('Собери 20 карточек по вопросам и ответам'),
        isNull,
        reason: '«собери карточки» — генерация, а не извлечение',
      );
      expect(
        detectExtractionIntent('Выпиши 20 карточек по вопросам и ответам'),
        isNull,
        reason: 'явный заказ карточек важнее глагола «выпиши»',
      );
      expect(
        detectExtractionIntent('Выдели вопросы и ответы для 20 карточек'),
        isNull,
      );
      expect(
        detectExtractionIntent('Скопируй карточки по вопросам и ответам'),
        isNull,
      );
      expect(
        detectExtractionIntent('Извлеки 20 карточек по вопросам и ответам'),
        isNull,
      );
      expect(
        detectExtractionIntent(
          'Выпиши вопросы и ответы дословно и оформи карточками',
        ),
        isNotNull,
        reason: 'явная дословность важнее слова «карточки»',
      );
      expect(detectExtractionIntent('Извлеки суть разделов'), isNull);
      expect(detectExtractionIntent(null), isNull);
      expect(detectExtractionIntent(''), isNull);
    });

    test('дословность без ответов не включает извлечение', () {
      expect(
        detectExtractionIntent('Выпиши все вопросы дословно, как есть'),
        isNull,
        reason: 'нет блока ответов — это не Q&A-извлечение',
      );
    });

    test('«выпиши вопросы и ответы» — извлечение без слова «дословно»', () {
      expect(
        detectExtractionIntent('Выпиши вопросы и ответы из методички'),
        isNotNull,
      );
      expect(
        detectExtractionIntent('Скопируй вопросы и ответы, как есть'),
        isNotNull,
      );
    });

    test('отрицание ответов не включает извлечение', () {
      expect(
        detectExtractionIntent('Выпиши вопросы дословно, ответы не нужны'),
        isNull,
      );
    });

    test('явный номер работы извлекается из пожеланий', () {
      expect(extractionWorkScope('Только работа № 5'), 5);
      expect(extractionWorkScope('Извлеки вопросы работы 3 и ответы'), 3);
      expect(extractionWorkScope('Извлеки вопросы и ответы'), isNull);
    });
  });

  group('извлечение Q&A', () {
    test('вопросы в начале, ответы в конце: пары по номерам', () {
      final String text = <String>[
        'Лабораторная работа № 5. Электрические машины',
        '',
        'Вопросы к работе 5',
        '1. Что такое асинхронный двигатель?',
        '2. Как устроен ротор?',
        '3. Чем отличается синхронный двигатель от асинхронного?',
        '',
        'Теоретический материал',
        'Асинхронный двигатель — электрическая машина переменного тока.',
        'Ротор состоит из сердечника и обмотки.',
        '',
        'Ответы к работе 5',
        '1. Асинхронный двигатель — электрическая машина, у которой скорость '
            'ротора не совпадает со скоростью магнитного поля.',
        '2. Ротор состоит из сердечника и обмотки, уложенной в пазы.',
        '3. Синхронный двигатель имеет скорость ротора, равную скорости поля.',
      ].join('\n');

      final QaExtraction extraction = extractQuestionAnswerPairs(text);

      expect(extraction.hasQuestionBlock, isTrue);
      expect(extraction.hasAnswerBlock, isTrue);
      expect(extraction.pairs, hasLength(3));
      expect(extraction.unpairedQuestions, 0);
      expect(extraction.unpairedAnswers, 0);
      expect(extraction.pairs.first.workNumber, 5);
      expect(extraction.pairs.map((QaPair pair) => pair.number), <int>[
        1,
        2,
        3,
      ]);
      for (final QaPair pair in extraction.pairs) {
        expect(pair.question.isNotEmpty, isTrue);
        expect(pair.answer.isNotEmpty, isTrue);
        expect(
          text.substring(pair.questionStart, pair.questionEnd),
          pair.question,
          reason: 'смещения вопроса указывают на его дословный текст',
        );
        expect(
          text.substring(pair.answerStart, pair.answerEnd),
          pair.answer,
          reason: 'смещения ответа указывают на его дословный текст',
        );
      }
      expect(
        extraction.pairs[1].answer,
        contains('сердечника и обмотки, уложенной в пазы'),
      );
    });

    test('формулировки и LaTeX сохраняются байт-в-байт', () {
      final String text = <String>[
        'Вопросы',
        r'1. Чему равно \(x^2\), если \(x=3\)?',
        r'2. Как вычислить \frac{a}{b}?',
        '',
        'Ответы',
        r'1. \(x^2=9\).',
        r'2. Дробь \frac{a}{b} — отношение a к b.',
      ].join('\n');

      final QaExtraction extraction = extractQuestionAnswerPairs(text);
      expect(extraction.pairs, hasLength(2));
      expect(
        extraction.pairs[0].question,
        r'1. Чему равно \(x^2\), если \(x=3\)?',
      );
      expect(extraction.pairs[1].answer, contains(r'\frac{a}{b}'));
    });

    test('совсем без номеров: абзацы сопоставляются по порядку', () {
      final String text = <String>[
        'Вопросы',
        'Первый вопрос без номера',
        '',
        'Второй вопрос без номера',
        '',
        'Ответы',
        'Первый ответ без номера',
        '',
        'Второй ответ без номера',
      ].join('\n');
      final QaExtraction extraction = extractQuestionAnswerPairs(text);
      expect(extraction.pairs, hasLength(2));
      expect(extraction.pairs.first.question, 'Первый вопрос без номера');
      expect(extraction.pairs.first.answer, 'Первый ответ без номера');
    });

    test('без номеров при разном числе пунктов пар нет', () {
      final String text = <String>[
        'Вопросы',
        'Первый вопрос',
        '',
        'Второй вопрос',
        '',
        'Ответы',
        'Единственный ответ',
      ].join('\n');
      final QaExtraction extraction = extractQuestionAnswerPairs(text);
      expect(extraction.pairs, isEmpty);
      expect(extraction.unpairedQuestions, 2);
      expect(extraction.unpairedAnswers, 1);
    });

    test('без номеров при равном числе пунктов — сопоставление по порядку', () {
      final String text = <String>[
        'Вопросы',
        '1) Первый вопрос',
        '2) Второй вопрос',
        '',
        'Ответы',
        '1) Первый ответ',
        '2) Второй ответ',
      ].join('\n');
      final QaExtraction extraction = extractQuestionAnswerPairs(text);
      expect(extraction.pairs, hasLength(2));
      expect(extraction.pairs.first.question, contains('Первый вопрос'));
      expect(extraction.pairs.first.answer, contains('Первый ответ'));
    });

    test('разное число пунктов: пары по номерам, лишние — без ответа', () {
      final String text = <String>[
        'Вопросы',
        '1. Вопрос один',
        '2. Вопрос два',
        '',
        'Ответы',
        '1. Ответ один',
        '2. Ответ два',
        '3. Ответ три',
      ].join('\n');
      final QaExtraction extraction = extractQuestionAnswerPairs(text);
      expect(extraction.pairs, hasLength(2));
      expect(extraction.unpairedAnswers, 1);
    });

    test('другая работа не склеивается с вопросами', () {
      final String text = <String>[
        'Лабораторная работа № 5',
        'Вопросы к работе 5',
        '1. Вопрос пятой работы',
        '',
        'Ответы к работе 1',
        '1. Ответ первой работы',
      ].join('\n');
      final QaExtraction extraction = extractQuestionAnswerPairs(text);
      expect(extraction.pairs, isEmpty);
      expect(extraction.unpairedQuestions, 1);
      expect(extraction.unpairedAnswers, 1);
    });

    test('без блока ответов пар нет и ответы не выдумываются', () {
      final String text = <String>[
        'Вопросы',
        '1. Вопрос без ответа',
        '2. Ещё вопрос',
      ].join('\n');
      final QaExtraction extraction = extractQuestionAnswerPairs(text);
      expect(extraction.hasQuestionBlock, isTrue);
      expect(extraction.hasAnswerBlock, isFalse);
      expect(extraction.pairs, isEmpty);
      expect(extraction.unpairedQuestions, 2);
    });

    test('дубли номеров не дают двух пар с одним ответом', () {
      final String text = <String>[
        'Вопросы',
        '1. Вопрос первый',
        '1. Дубль номера',
        '',
        'Ответы',
        '1. Единственный ответ',
      ].join('\n');
      final QaExtraction extraction = extractQuestionAnswerPairs(text);
      expect(extraction.pairs, hasLength(1));
      expect(extraction.pairs.single.question, contains('Вопрос первый'));
      expect(extraction.unpairedQuestions, 1);
    });
  });
}
