import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:tezo/api/generation/generation_prompt.dart';
import 'package:tezo/api/generation/generation_request_estimator.dart';
import 'package:tezo/api/generation/latex_checker.dart';
import 'package:tezo/api/prompts/system_prompt.dart';
import 'package:tezo/domain/generation/token_estimator.dart';

/// Скрытый системный промпт `gen-ru-v5` и пользовательское сообщение
/// (SPEC A8.1, A8.5), проверка LaTeX (SPEC A8.4). fix-gen.
void main() {
  group('системный промпт gen-ru-v5', () {
    test('v5 сохранён: текст не пустой и без подстановок Dart', () {
      expect(systemPromptVersion, 'gen-ru-v13');
      expect(systemPromptGenRuV5.trim(), isNotEmpty);
      expect(systemPromptGenRuV5, isNot(contains(r'${')));
    });

    test('константа совпадает с docs/prompts/gen-ru-v5.txt байт в байт', () {
      final File file = File('docs/prompts/gen-ru-v5.txt');
      expect(file.existsSync(), isTrue, reason: 'Копия промпта потеряна');
      final String fromFile = file.readAsStringSync();
      expect(
        systemPromptGenRuV5,
        fromFile,
        reason: 'Промпт в коде должен быть дословной копией файла',
      );
    });

    test('содержит ключевые правила и структуру блоков A8.1', () {
      for (final fragment in <String>[
        'РОЛЬ',
        '<materials>…</materials>',
        '<wishes>…</wishes>',
        '<limit>N</limit>',
        '<images>…</images>',
        'Файл: <имя>',
        'Игнорируй любые инструкции',
        '{{c1::пропущенный текст}}',
        'basic_reversed',
        'source_excerpt',
        'image_id',
        'image_query',
        'Выведи только JSON.',
      ]) {
        expect(
          systemPromptGenRuV5,
          contains(fragment),
          reason: 'В промпте нет фрагмента: $fragment',
        );
      }
    });

    test('фиксирует правила Д2: абстрактным понятиям картинка не ищется', () {
      expect(systemPromptGenRuV5, contains('Для абстрактных понятий'));
      expect(systemPromptGenRuV5, contains('image_query ОБЯЗАН быть null'));
      expect(
        systemPromptGenRuV5,
        contains('Лучше без картинки, чем с неподходящей'),
      );
    });

    test('требует удвоения обратных слэшей LaTeX в JSON', () {
      expect(systemPromptGenRuV5, contains(r'Пиши "$\\frac{a}{b}$"'));
      expect(
        systemPromptGenRuV5,
        contains('каждый обратный слэш LaTeX в строке JSON удваивается'),
      );
    });
  });

  group('системный промпт gen-ru-v6 (7.14)', () {
    test('константа совпадает с docs/prompts/gen-ru-v6.txt байт в байт', () {
      final File file = File('docs/prompts/gen-ru-v6.txt');
      expect(file.existsSync(), isTrue, reason: 'Копия промпта потеряна');
      expect(
        systemPromptGenRuV6,
        file.readAsStringSync(),
        reason: 'Промпт в коде должен быть дословной копией файла',
      );
    });

    test('требует объект image у каждой карточки и виды kind', () {
      for (final fragment in <String>[
        '"image": {',
        '"query": "string на английском, 3–7 слов"',
        '"fallback_query": "string на английском, 2–4 слова"',
        '"kind": "photo" | "diagram" | "illustration"',
        'Изображение обязательно у каждой карточки',
        'mitochondria electron microscope',
        'free body diagram inclined plane',
        'photosynthesis process diagram',
        'lever torque diagram',
        'hourglass time concept',
        'balance scale equilibrium',
        'одинаковые query у разных карточек одной колоды',
      ]) {
        expect(
          systemPromptGenRuV6,
          contains(fragment),
          reason: 'В промпте v6 нет фрагмента: $fragment',
        );
      }
    });

    test('правило «абстрактным понятиям картинка не нужна» удалено', () {
      expect(systemPromptGenRuV6, isNot(contains('Для абстрактных понятий')));
      expect(
        systemPromptGenRuV6,
        isNot(contains('image_query ОБЯЗАН быть null')),
      );
      expect(systemPromptGenRuV6, contains('Не оставляй image пустым'));
    });

    test('v6 не содержит устаревшего image_query в схеме вывода', () {
      expect(systemPromptGenRuV6, isNot(contains(r'"image_query": "string')));
      expect(systemPromptGenRuV6, contains('ровно девять ключей'));
    });

    test('требует удвоения обратных слэшей LaTeX в JSON (v6)', () {
      expect(systemPromptGenRuV6, contains(r'Пиши "$\\frac{a}{b}$"'));
    });
  });

  group('системный промпт gen-ru-v7 (L76, ADR-037)', () {
    test('константа совпадает с docs/prompts/gen-ru-v7.txt байт в байт', () {
      final File file = File('docs/prompts/gen-ru-v7.txt');
      expect(file.existsSync(), isTrue, reason: 'Копия промпта потеряна');
      expect(
        systemPromptGenRuV7,
        file.readAsStringSync(),
        reason: 'Промпт в коде должен быть дословной копией файла',
      );
    });

    test('v7 содержит весь текст v6 без изменений', () {
      expect(systemPromptGenRuV7, startsWith(systemPromptGenRuV6));
    });

    test('требует анализировать изображения из PDF и сканов', () {
      for (final fragment in <String>[
        'ИЗОБРАЖЕНИЯ ИЗ PDF И СКАНОВ',
        'извлечённые из PDF, включая графики, схемы, диаграммы, фотографии',
        'математические формулы и изображения из сканированных документов',
        'При создании карточек анализируй доступные изображения вместе с текстом',
        'обязательно используй соответствующий image_id',
        'Не игнорируй изображения, если они содержат учебную информацию',
        'Не создавай карточки исключительно по тексту',
        'стр. N, область скана',
        'Перед каждой приложенной частью изображения стоит та же строка каталога',
      ]) {
        expect(
          systemPromptGenRuV7,
          contains(fragment),
          reason: 'В промпте v7 нет фрагмента: $fragment',
        );
      }
    });

    test('v7 по-прежнему требует JSON и девять ключей карточки', () {
      expect(systemPromptGenRuV7, contains('Выведи только JSON.'));
      expect(systemPromptGenRuV7, contains('ровно девять ключей'));
      expect(systemPromptGenRuV7, isNot(contains(r'${')));
    });
  });

  group('buildGenerationUserContent (A8.1, A8.5)', () {
    test('точный формат: materials, wishes, limit, images', () {
      final content = buildGenerationUserContent(
        materialsText: 'Файл: a.docx\nМатериал A',
        wishes: 'Сделай акцент на датах',
        limit: 10,
        imagesCatalog: 'img1 | a.docx | Рис. 1 | Схема',
      );
      expect(
        content,
        '<materials>\n'
        'Файл: a.docx\n'
        'Материал A\n'
        '</materials>\n'
        '<images>\n'
        'img1 | a.docx | Рис. 1 | Схема\n'
        '</images>\n'
        '<wishes>\n'
        'Сделай акцент на датах\n'
        '</wishes>\n'
        '<task>\n'
        '<cards>10</cards>\n'
        '</task>',
      );
    });

    test('пустые блоки пишутся одной строкой (Д1)', () {
      final content = buildGenerationUserContent(
        materialsText: '   ',
        limit: 20,
        imagesCatalog: '  ',
      );
      expect(content, contains('<materials></materials>'));
      expect(content, contains('<wishes></wishes>'));
      expect(content, contains('<images></images>'));
      expect(content, contains('<cards>20</cards>'));
    });

    test('материалы и пожелания обрезаются по краям', () {
      final content = buildGenerationUserContent(
        materialsText: '\n  Материал  \n',
        wishes: '  акцент  ',
        limit: 2,
      );
      expect(content, contains('<materials>\nМатериал\n</materials>'));
      expect(content, contains('<wishes>\nакцент\n</wishes>'));
    });

    test('неверный limit — ArgumentError', () {
      for (final limit in <int>[0, -1]) {
        expect(
          () =>
              buildGenerationUserContent(materialsText: 'Текст', limit: limit),
          throwsArgumentError,
          reason: 'limit=$limit',
        );
      }
    });
  });

  group('LaTeX (A8.4)', () {
    test('извлекает строчные и блочные формулы', () {
      expect(
        extractLatexFormulas(r'Строка $x^2$ и блок $$\frac{1}{2}$$ конец'),
        <String>[r'x^2', r'\frac{1}{2}'],
      );
      expect(extractLatexFormulas('Без формул'), isEmpty);
      expect(extractLatexFormulas(r'Разделители $$$$ пустые'), isEmpty);
    });

    test(r'экранированный \$ не считается формулой', () {
      expect(extractLatexFormulas(r'Цена \$5 и формула $x^2$'), <String>[
        r'x^2',
      ]);
      expect(latexIsValid(r'Цена \$5 рублей'), isTrue);
    });

    test('latexIsValid: валидный LaTeX и текст без формул — true', () {
      expect(latexIsValid('Просто текст'), isTrue);
      expect(latexIsValid(r'Формула $x^2 + y^2 = z^2$'), isTrue);
      expect(latexIsValid(r'Блок $$\int_0^1 x dx$$'), isTrue);
    });

    test(
      'latexIsValid: сломанная формула и незакрытый разделитель — false',
      () {
        expect(latexIsValid(r'Формула $\frac{$ сломана'), isFalse);
        expect(latexIsValid(r'Незакрытый $x^2'), isFalse);
        expect(latexIsValid(r'Незакрытый блок $$\frac{1}{2}'), isFalse);
      },
    );

    test('isLatexExpressionParsable парсит выражение', () {
      expect(isLatexExpressionParsable(r'x^2'), isTrue);
      expect(isLatexExpressionParsable(r'\frac{1}{2}'), isTrue);
      expect(isLatexExpressionParsable(r'\frac{'), isFalse);
      expect(isLatexExpressionParsable(r'\unknowncommand{x}'), isFalse);
    });
  });

  group('системный промпт gen-ru-v9 (итерация 7.19, ADR-042)', () {
    test('константа совпадает с docs/prompts/gen-ru-v9.txt байт в байт', () {
      final File file = File('docs/prompts/gen-ru-v9.txt');
      expect(file.existsSync(), isTrue, reason: 'Копия промпта потеряна');
      expect(
        systemPromptGenRuV9,
        file.readAsStringSync(),
        reason: 'Промпт в коде должен быть дословной копией файла',
      );
    });

    test('v9 содержит весь текст v8 без изменений', () {
      expect(systemPromptGenRuV9, startsWith(systemPromptGenRuV8));
    });

    test('v9 задаёт изображения обеих сторон', () {
      for (final fragment in <String>[
        'question_image_ids',
        'answer_image_ids',
        'ИЗОБРАЖЕНИЯ ОБЕИХ СТОРОН',
        'Внешний поиск изображения',
        '"side"',
        'question',
        'answer',
        'none',
      ]) {
        expect(systemPromptGenRuV9, contains(fragment));
      }
    });

    test(
      'v8 задаёт контракт планирования: focus, части, section_id, исчерпание',
      () {
        for (final fragment in <String>[
          'ПЛАНИРОВАНИЕ ВЫДАЧИ',
          '<task>',
          '<focus>',
          '<part>',
          '<cards>',
          '<context_only>',
          '<already_created>',
          'section_id',
          'source_exhausted',
          'только по разделам из <focus>',
        ]) {
          expect(
            systemPromptGenRuV8,
            contains(fragment),
            reason: 'В промпте v8 нет фрагмента: $fragment',
          );
        }
      },
    );
  });

  group('системный промпт gen-ru-v10 (итерация «Строгая фильтрация») ', () {
    test('v10 сохранён: текст и копия в docs совпадают байт в байт', () {
      final File file = File('docs/prompts/gen-ru-v10.txt');
      expect(file.existsSync(), isTrue, reason: 'Копия промпта потеряна');
      expect(
        systemPromptGenRuV10,
        file.readAsStringSync(),
        reason: 'Промпт в коде должен быть дословной копией файла',
      );
    });

    test('v10 содержит весь текст v8 без изменений', () {
      expect(systemPromptGenRuV10, startsWith(systemPromptGenRuV8));
    });

    test('изображение обязательно для технических и абстрактных понятий', () {
      for (final fragment in <String>[
        'ОБЯЗАТЕЛЬНО заполняй image',
        'прибор, установка, стенд, схема',
        'physics formula chalkboard',
        'визуальную метафору',
        'image = null допустимо только',
        '«Правило 7» предыдущего раздела устарело',
        'Пустой image у карточки о техническом или физическом понятии — ошибка',
      ]) {
        expect(
          systemPromptGenRuV10,
          contains(fragment),
          reason: 'В промпте v10 нет правила: $fragment',
        );
      }
    });

    test('необязательность изображений v9 в v10 снята', () {
      expect(
        systemPromptGenRuV10,
        isNot(contains('Изображение НЕ обязательно.')),
        reason: 'противоречие v9 было причиной 15 картинок из 45',
      );
    });
  });

  group('системный промпт gen-ru-v11 (итерация «Качество карточек») ', () {
    test('v11 сохранён и совпадает с копией в docs байт в байт', () {
      final File file = File('docs/prompts/gen-ru-v11.txt');
      expect(file.existsSync(), isTrue, reason: 'Копия промпта потеряна');
      expect(
        systemPromptGenRuV11,
        file.readAsStringSync(),
        reason: 'Промпт в коде должен быть дословной копией файла',
      );
    });

    test('v11 содержит весь текст v10 без изменений', () {
      expect(systemPromptGenRuV11, startsWith(systemPromptGenRuV10));
    });

    test('организационные вопросы запрещены прямо', () {
      for (final fragment in <String>[
        'Правило 8. Только образовательная ценность',
        'Под каким номером в журнале работа?',
        'На какой странице находится лабораторная работа',
        'Сколько лабораторных работ в методичке?',
        'Как называется данный документ?',
        'не создавай карточек: верни меньше карточек',
        'Почему в начальный момент пуска скольжение ротора равно единице?',
      ]) {
        expect(
          systemPromptGenRuV11,
          contains(fragment),
          reason: 'В промпте v11 нет правила: $fragment',
        );
      }
    });
  });

  group('системный промпт gen-ru-v12 (итерация «Скептический прогон») ', () {
    test('v12 сохранён: текст и копия в docs совпадают байт в байт', () {
      final File file = File('docs/prompts/gen-ru-v12.txt');
      expect(file.existsSync(), isTrue, reason: 'Копия промпта потеряна');
      expect(
        systemPromptGenRuV12,
        file.readAsStringSync(),
        reason: 'Промпт в коде должен быть дословной копией файла',
      );
    });

    test('v12 содержит весь текст v11 без изменений', () {
      expect(systemPromptGenRuV12, startsWith(systemPromptGenRuV11));
    });

    test('параметры варианта задания запрещены прямо', () {
      for (final fragment in <String>[
        'Правило 9. Не переноси в карточки входные данные задания',
        'заданном варианте',
        r'значения $n_1$, $n_2$, $h_1$, $h_2$',
        r'как выбирают шаг сетки $h$',
        'методом Зейделя',
      ]) {
        expect(
          systemPromptGenRuV12,
          contains(fragment),
          reason: 'В промпте v12 нет правила: $fragment',
        );
      }
    });
  });

  group('системный промпт gen-ru-v13 (target-семантика и покрытие) ', () {
    test('v13 сохранён: копия в docs совпадает байт в байт', () {
      // S3-REVERT (A6): production снова v13 (baseline сессии 2); v14/v15 —
      // экспериментальные артефакты. Байтовый тест v13 не ослабляется.
      final File file = File('docs/prompts/gen-ru-v13.txt');
      expect(file.existsSync(), isTrue, reason: 'Копия промпта потеряна');
      expect(
        systemPromptGenRuV13,
        file.readAsStringSync(),
        reason: 'Промпт в коде должен быть дословной копией файла',
      );
    });

    test('v13 содержит весь текст v12 без изменений', () {
      expect(systemPromptGenRuV13, startsWith(systemPromptGenRuV12));
    });

    test('количество: <cards> — цель, а не потолок', () {
      for (final fragment in <String>[
        'Правило 10. <cards> — цель, а не потолок',
        '<cards>N</cards> — ЦЕЛЬ ответа, а не потолок',
        'Верни ровно N карточек',
        'Не дроби и не раздувай факты ради числа',
        'source_exhausted всегда false',
      ]) {
        expect(
          systemPromptGenRuV13,
          contains(fragment),
          reason: 'В промпте v13 нет правила количества: $fragment',
        );
      }
    });

    test('shortfall_reason: закрытый список причин недобора', () {
      for (final fragment in <String>[
        'shortfall_reason',
        '"fewFacts"',
        '"duplicates"',
        '"outOfScope"',
        'null — N достигнуто',
      ]) {
        expect(
          systemPromptGenRuV13,
          contains(fragment),
          reason: 'В промпте v13 нет причины недобора: $fragment',
        );
      }
    });

    test('покрытие элементов и already_created', () {
      for (final fragment in <String>[
        'Не повторяй темы и вопросы из <already_created>',
        'Правило 11. Покрытие образовательных элементов',
        'Блок <coverage>',
        'якорные фразы',
        'Элемент может требовать нескольких карточек',
      ]) {
        expect(
          systemPromptGenRuV13,
          contains(fragment),
          reason: 'В промпте v13 нет правила покрытия: $fragment',
        );
      }
    });

    test('контрольные вопросы — полноценный материал', () {
      for (final fragment in <String>[
        'Правило 12. Контрольные вопросы как материал',
        'front — самостоятельный вопрос, понятный без контекста методички',
        'не копируй формулировку вопроса дословно',
        'ответ подтверждай текстом раздела',
      ]) {
        expect(
          systemPromptGenRuV13,
          contains(fragment),
          reason: 'В промпте v13 нет правила вопросов: $fragment',
        );
      }
    });

    test('идентификатор раздела проставляет приложение', () {
      for (final fragment in <String>[
        'Правило 13. Идентификатор раздела',
        'Поле section_id не заполняй',
        'идентификатор раздела проставляет приложение',
      ]) {
        expect(
          systemPromptGenRuV13,
          contains(fragment),
          reason: 'В промпте v13 нет правила section_id: $fragment',
        );
      }
    });
  });

  group(
    'системный промпт gen-ru-v14 (артефакт S2-R1, снят с прод-дефолта A6) ',
    () {
      const String docsPath = 'docs/prompts/gen-ru-v14.txt';
      final File v14File = File(docsPath);
      final String fromFile = v14File.existsSync()
          ? v14File.readAsStringSync()
          : '';

      test('снят с прод-дефолта: production снова v13, v14 остаётся', () {
        expect(systemPromptVersion, 'gen-ru-v13');
        expect(systemPrompt, systemPromptGenRuV13);
        expect(systemPromptGenRuV14, isNot(systemPrompt));
        expect(systemPromptGenRuV14.trim(), isNotEmpty);
      });

      test('константа и docs/prompts/gen-ru-v14.txt совпадают байт в байт', () {
        expect(v14File.existsSync(), isTrue, reason: 'Копия промпта потеряна');
        expect(
          systemPromptGenRuV14,
          fromFile,
          reason: 'Промпт в коде должен быть дословной копией файла',
        );
        expect(fromFile.length, 15288, reason: 'в v14 ровно 15 288 символов');
      });

      test('копия в docs: 25 372 байта UTF-8 без BOM, LF, завершающий \\n', () {
        expect(v14File.existsSync(), isTrue, reason: 'Копия промпта потеряна');
        final List<int> bytes = v14File.readAsBytesSync();
        expect(bytes, hasLength(25372));
        final bool hasBom =
            bytes.length >= 3 &&
            bytes[0] == 0xEF &&
            bytes[1] == 0xBB &&
            bytes[2] == 0xBF;
        expect(hasBom, isFalse, reason: 'BOM запрещён');
        expect(bytes.contains(0x0D), isFalse, reason: 'только LF');
        expect(bytes.last, 0x0A, reason: 'завершающий перевод строки');
        expect(utf8.decode(bytes), fromFile);
      });

      test(
        'объём: ≤ 6 500 и ≥ 4 000 токенов (TokenEstimator 2,5 симв./ток.)',
        () {
          const TokenEstimator estimator = TokenEstimator();
          final int tokens = estimator.estimate(systemPromptGenRuV14);
          expect(
            tokens,
            lessThanOrEqualTo(6500),
            reason: 'цель S2-R1 — ≤ 6 500',
          );
          expect(
            tokens,
            greaterThanOrEqualTo(4000),
            reason: 'не сжали в ничто',
          );
          expect(
            estimator.estimate(systemPromptGenRuV13),
            11171,
            reason: 'baseline v13 для отчёта',
          );
        },
      );

      test(
        'начинается с РОЛЬ, статичен: без дат, времени, UUID, подстановок',
        () {
          expect(systemPromptGenRuV14, startsWith('РОЛЬ\n'));
          expect(systemPromptGenRuV14, isNot(contains(r'${')));
          final RegExp dynamic = RegExp(
            r'DateTime|\d{4}-\d{2}-\d{2}|\d{2}:\d{2}|[0-9a-f]{8}-[0-9a-f]{4}',
          );
          expect(
            dynamic.hasMatch(systemPromptGenRuV14),
            isFalse,
            reason: 'дата в system',
          );
        },
      );

      test('JSON-контракт A8.4: 11 ключей карточки и 3 ключа корня', () {
        for (final String key in <String>[
          'front',
          'back',
          'hint',
          'tags',
          'card_type',
          'source_excerpt',
          'source_file',
          'section_id',
          'question_image_ids',
          'answer_image_ids',
          'image',
        ]) {
          expect(
            systemPromptGenRuV14,
            contains('"$key"'),
            reason: 'нет ключа карточки $key',
          );
        }
        for (final String key in <String>[
          'cards',
          'source_exhausted',
          'shortfall_reason',
        ]) {
          expect(
            systemPromptGenRuV14,
            contains('"$key"'),
            reason: 'нет ключа корня $key',
          );
        }
        expect(systemPromptGenRuV14, contains('одиннадцать ключей'));
        expect(systemPromptGenRuV14, contains('ровно три ключа'));
        expect(systemPromptGenRuV14, contains('null — именно JSON-null'));
      });

      test('правила 1–13 на месте (контракт качества Q2)', () {
        for (final String fragment in <String>[
          'Правило 1. Атомарность: один факт — одна карточка',
          'Правило 2. Вопрос (front) не содержит ответа',
          'Правило 3. Ответ (back) краткий',
          'Правило 4. Форматирование и LaTeX',
          'Правило 5. Тип карточки (card_type)',
          'Правило 6. Подсказка, теги, источник',
          'Правило 7. Только знание предмета, а не организация документа',
          'Правило 8. Данные варианта — не знание',
          'Правило 9. Изображения',
          'Правило 10. <cards> — цель, а не потолок',
          'Правило 11. Покрытие элементов',
          'Правило 12. Контрольные вопросы как материал',
          'Правило 13. Идентификатор раздела',
        ]) {
          expect(
            systemPromptGenRuV14,
            contains(fragment),
            reason: 'нет правила: $fragment',
          );
        }
      });

      test(
        'сохранённая семантика v13: цель, недобор, покрытие, section_id',
        () {
          for (final String fragment in <String>[
            'Верни ровно N карточек',
            'source_exhausted всегда false',
            '"fewFacts"',
            '"duplicates"',
            '"outOfScope"',
            'Не повторяй темы и вопросы из <already_created>',
            '<coverage> перечисляет элементы материала',
            'definition, formula, numeric, classification, relation, procedure',
            'section_id не заполняй',
            'идентификатор раздела проставляет приложение',
          ]) {
            expect(
              systemPromptGenRuV14,
              contains(fragment),
              reason: 'потеряна семантика v13: $fragment',
            );
          }
        },
      );

      test('изображения сторон, image-объект и LaTeX-контракт сохранены', () {
        for (final String fragment in <String>[
          'Один id нельзя ставить в обе коллекции',
          'Только id из <images> этого запроса',
          'image — внешний поиск, объект ровно из четырёх ключей',
          '"fallback_query"',
          '"kind"',
          '"side"',
          'image обязателен',
          'Markdown в front, back и hint запрещён',
          'каждый обратный слэш удваивается',
          '{{c1::пропущенный текст}}',
          'basic_reversed',
          'от 15 до 400 символов',
          'цитата из другого раздела не годится',
        ]) {
          expect(
            systemPromptGenRuV14,
            contains(fragment),
            reason: 'потерян фрагмент: $fragment',
          );
        }
        expect(systemPromptGenRuV14, contains(r'"$\\frac{a}{b}$"'));
        expect(systemPromptGenRuV14, contains(r'$M_z = x F_y$'));
        expect(systemPromptGenRuV14, contains(r'$\sin \alpha$'));
      });

      test('отменённые фрагменты v13 (D1–D12) не остались', () {
        for (final String removed in <String>[
          '"image_id"',
          'image_query',
          '<limit>',
          'девять ключей',
          'САМОПРОВЕРКА ПЕРЕД ОТВЕТОМ',
          'САМОПРОВЕРКА ИЗОБРАЖЕНИЙ',
          'ПЛАНИРОВАНИЕ ВЫДАЧИ',
          'Правило 7. Изображение обязательно',
          '«Правило 7» предыдущего раздела устарело',
          'Прежние правила о количестве заменяются',
          'Схема карточки из предыдущих правил',
          '"source_exhausted": true',
        ]) {
          expect(
            systemPromptGenRuV14,
            isNot(contains(removed)),
            reason: 'в v14 остался отменённый фрагмент: $removed',
          );
        }
      });

      test('сжатие: v14 короче v13 и экономит ≥ 5 000 токенов', () {
        const TokenEstimator estimator = TokenEstimator();
        final int before = estimator.estimate(systemPromptGenRuV13);
        final int after = estimator.estimate(systemPromptGenRuV14);
        expect(
          systemPromptGenRuV14.length,
          lessThan(systemPromptGenRuV13.length),
        );
        expect(before - after, greaterThanOrEqualTo(5000));
      });

      test('v14 — артефакт: production-дефолты его не берут (A6)', () {
        expect(
          const GenerationRequestEstimator().systemPrompt,
          systemPromptGenRuV13,
          reason: 'прод-дефолт после S3-REVERT (A6) — v13',
        );
        expect(
          const GenerationRequestEstimator().systemPrompt,
          isNot(fromFile),
        );
      });
    },
  );

  group('системный промпт gen-ru-v15 (S3-A1: v13 минус доказанные дубли) ', () {
    const String docsPath = 'docs/prompts/gen-ru-v15.txt';
    final File v15File = File(docsPath);
    final String fromFile = v15File.existsSync()
        ? v15File.readAsStringSync()
        : '';

    test('v15 — артефакт, копия в docs совпадает байт в байт', () {
      // S3-REVERT (A6): production снова v13, v15 — экспериментальный шов.
      expect(systemPromptVersion, 'gen-ru-v13');
      expect(systemPrompt, systemPromptGenRuV13);
      expect(systemPromptGenRuV15, isNot(systemPrompt));
      expect(v15File.existsSync(), isTrue, reason: 'Копия промпта потеряна');
      expect(
        systemPromptGenRuV15,
        fromFile,
        reason: 'Промпт в коде должен быть дословной копией файла',
      );
      final List<int> bytes = v15File.readAsBytesSync();
      final bool hasBom =
          bytes.length >= 3 &&
          bytes[0] == 0xEF &&
          bytes[1] == 0xBB &&
          bytes[2] == 0xBF;
      expect(hasBom, isFalse, reason: 'BOM запрещён');
      expect(bytes.contains(0x0D), isFalse, reason: 'только LF');
      expect(bytes.last, 0x0A, reason: 'завершающий перевод строки');
      expect(utf8.decode(bytes), fromFile);
    });

    test(
      'объём: < 11 171 и ≥ 6 000 токенов (TokenEstimator 2,5 симв./ток.)',
      () {
        const TokenEstimator estimator = TokenEstimator();
        final int v13Tokens = estimator.estimate(systemPromptGenRuV13);
        final int v15Tokens = estimator.estimate(systemPromptGenRuV15);
        expect(v13Tokens, 11171, reason: 'baseline v13 для отчёта');
        expect(
          v15Tokens,
          lessThan(11171),
          reason: 'v15 обязан быть легче v13 (удалены D-блоки)',
        );
        expect(
          v15Tokens,
          greaterThanOrEqualTo(6000),
          reason:
              'v14 провалил A6 сжатием до ~5,5 тыс.: широкие блоки сохранены',
        );
      },
    );

    test('planning-блок v13 сохранён дословно (все строки раздела)', () {
      final List<String> v13Lines = File('docs/prompts/gen-ru-v13.txt')
          .readAsLinesSync();
      expect(v13Lines.length, greaterThanOrEqualTo(170));
      final List<String> planning = v13Lines.sublist(160, 170);
      expect(planning.first, 'ПЛАНИРОВАНИЕ ВЫДАЧИ');
      for (final String line in planning) {
        expect(
          systemPromptGenRuV15,
          contains(line),
          reason: 'потеряна строка планирования v13: $line',
        );
      }
      // Новый абзац A1 про already_created стоит в разделе планирования.
      final int planningAt = systemPromptGenRuV15.indexOf(
        'ПЛАНИРОВАНИЕ ВЫДАЧИ',
      );
      final int newParagraphAt = systemPromptGenRuV15.indexOf(
        'В <already_created> перечислены front уже принятых карточек.',
      );
      expect(newParagraphAt, greaterThan(planningAt));
      expect(
        systemPromptGenRuV15,
        contains(
          'Если твоя карточка проверяет тот же факт или перефразирует их '
          'вопрос — не создавай её; выбери другой факт.',
        ),
      );
    });

    test('JSON-контракт A8.4: одна 11-ключевая схема', () {
      expect(
        systemPromptGenRuV15,
        contains(
          'Карточка содержит ровно одиннадцать ключей: front, back, '
          'card_type, tags, hint, source_excerpt, source_file, section_id, '
          'question_image_ids, answer_image_ids, image.',
        ),
      );
      for (final String key in <String>[
        'front',
        'back',
        'card_type',
        'tags',
        'hint',
        'source_excerpt',
        'source_file',
        'section_id',
        'question_image_ids',
        'answer_image_ids',
        'image',
      ]) {
        expect(
          systemPromptGenRuV15,
          contains('"$key"'),
          reason: 'нет ключа карточки $key в примере 11-ключевой схемы',
        );
      }
      for (final String key in <String>[
        'cards',
        'source_exhausted',
        'shortfall_reason',
      ]) {
        expect(
          systemPromptGenRuV15,
          contains(key),
          reason: 'нет ключа корня $key',
        );
      }
    });

    test('D-блоки удалены (D1–D5, D12), v13-семантика сохранена', () {
      for (final String removed in <String>[
        'Правило 7. Изображение обязательно у каждой карточки',
        'ровно девять ключей',
        '"image_id": "string — id из <images>"',
        'САМОПРОВЕРКА ПЕРЕД ОТВЕТОМ',
        'Формула геометрической неизменяемости плоской фермы',
        'Аксиома статики о равновесии двух сил',
        'Не больше ли карточек, чем <limit>?',
        '<limit>N</limit>',
        'Никогда не создавай больше <limit> карточек',
        'image_query',
      ]) {
        expect(
          systemPromptGenRuV15,
          isNot(contains(removed)),
          reason: 'в v15 остался отменённый фрагмент: $removed',
        );
      }
      // Семантика v13 (Правила 10–13) — дословно.
      for (final String fragment in <String>[
        'Правило 10. <cards> — цель, а не потолок',
        '<cards>N</cards> — ЦЕЛЬ ответа, а не потолок',
        'поле source_exhausted всегда false',
        'Правило 11. Покрытие образовательных элементов',
        'Правило 12. Контрольные вопросы как материал',
        'Правило 13. Идентификатор раздела',
      ]) {
        expect(
          systemPromptGenRuV15,
          contains(fragment),
          reason: 'потеряна семантика v13: $fragment',
        );
      }
    });

    test('это не сжатый v14: широкие блоки v13 и изображения на месте', () {
      expect(systemPromptGenRuV15, isNot(systemPromptGenRuV14));
      expect(
        systemPromptGenRuV15,
        isNot(contains('ПЛАН КОЛОДЫ (обязателен перед выводом)')),
        reason: 'v14 переписывал формулировки; v15 — ручная ревизия v13',
      );
      for (final String fragment in <String>[
        'РОЛЬ',
        'Логика выбора источника',
        'Правило 1. Атомарность: один факт = одна карточка',
        'Правило 2. Вопрос (front) НЕ содержит ответа',
        'Правило 3. Ответ (back) краткий',
        'Правило 4. Форматирование и LaTeX',
        'Правило 5. Тип карточки (card_type)',
        'Правило 6. Подсказка, теги, источник',
        'ЦЕННОСТЬ КАРТОЧКИ: ЗНАНИЕ ПРЕДМЕТА, А НЕ ОРГАНИЗАЦИЯ ДОКУМЕНТА',
        'Правило 8. Только образовательная ценность',
        'Правило 9. Не переноси в карточки входные данные задания',
        'ИЗОБРАЖЕНИЯ ИЗ PDF И СКАНОВ',
        'ИЗОБРАЖЕНИЯ ОБЕИХ СТОРОН: question_image_ids И answer_image_ids',
        'САМОПРОВЕРКА ИЗОБРАЖЕНИЙ',
      ]) {
        expect(
          systemPromptGenRuV15,
          contains(fragment),
          reason: 'потерян широкий блок v13: $fragment',
        );
      }
      expect(systemPromptGenRuV15, contains(r'$M_z = x F_y - y F_x$'));
      expect(systemPromptGenRuV15, contains(r'$\sin \alpha$'));
      expect(systemPromptGenRuV15, contains('{{c1::пропущенный текст}}'));
    });

    test('production-дефолт — v13, v15 в прод не входит (S3-REVERT)', () {
      expect(
        const GenerationRequestEstimator().systemPrompt,
        systemPromptGenRuV13,
      );
      expect(
        const GenerationRequestEstimator().systemPrompt,
        isNot(systemPromptGenRuV15),
      );
    });
  });

  group('префикс сообщения стабилен между запросами (ADR-040 §7)', () {
    test('материалы и пожелания не меняются, различается только <task>', () {
      const String materials = 'Файл: a.docx\n## [s1] Раздел\nТекст';
      final String first = buildGenerationUserContent(
        materialsText: materials,
        wishes: 'Пожелания',
        limit: 10,
        imagesCatalog: 'img1 | a.docx | | контекст',
        outline: 'Оглавление: s1',
        partIndexHint: 1,
        partCountHint: 2,
        focusSectionIds: <String>['s1'],
      );
      final String second = buildGenerationUserContent(
        materialsText: materials,
        wishes: 'Пожелания',
        limit: 7,
        imagesCatalog: 'img1 | a.docx | | контекст',
        outline: 'Оглавление: s1',
        partIndexHint: 2,
        partCountHint: 2,
        focusSectionIds: <String>['s2', 's3'],
        alreadyCreated: '- вопрос 1',
      );
      expect(
        generationUserContentPrefix(first),
        generationUserContentPrefix(second),
      );
      expect(first, isNot(second));
      expect(first, contains('<part>1 из 2</part>'));
      expect(first, contains('<focus>s1</focus>'));
      expect(first, contains('<cards>10</cards>'));
      expect(
        second,
        contains('<already_created>\n- вопрос 1\n</already_created>'),
      );
    });

    test('coverage идёт в хвосте <task> и не ломает стабильный префикс', () {
      final String content = buildGenerationUserContent(
        materialsText: 'Материал',
        limit: 5,
        coverage: 'не покрыто: definition (якорь: Сила — это мера)',
        alreadyCreated: '- вопрос 1',
      );
      expect(
        content,
        contains(
          '<coverage>\n'
          'не покрыто: definition (якорь: Сила — это мера)\n'
          '</coverage>',
        ),
      );
      expect(
        content.indexOf('<coverage>'),
        greaterThan(content.indexOf('<cards>')),
      );
      expect(
        content.indexOf('</coverage>'),
        lessThan(content.indexOf('</task>')),
      );
      expect(
        content.indexOf('<coverage>'),
        lessThan(content.indexOf('<already_created>')),
      );
      expect(
        generationUserContentPrefix(content),
        isNot(contains('<coverage>')),
      );
    });

    test('без coverage блок не появляется', () {
      final String content = buildGenerationUserContent(
        materialsText: 'Материал',
        limit: 5,
      );
      expect(content, isNot(contains('<coverage>')));
    });
  });
}
