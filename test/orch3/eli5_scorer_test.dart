/// S6-P5.2 · Юнит-тесты скорера ELI5-рубрики и самой рубрики.
///
/// Контракт [scoreEli5]: пороги 3.8/4.0/4.0 (включительно), пустой список →
/// `no_cards`, отсутствующий критерий (`-1`) не входит в среднее и помечается
/// `missing:<критерий>`. Тесты рубрики держат judge-инструкцию P5.4 в связке со
/// скорером: пять критериев, blacklist, JSON-схема ответа и порог.
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../../tool/orch3/eval/eli5_scorer.dart';

/// Оценка карточки с удобными значениями по умолчанию (всё «5»).
Eli5CardScore _card({
  int simplicity = 5,
  int noJargon = 5,
  int correctness = 5,
  int ageAppropriate = 5,
  int completeness = 5,
}) => Eli5CardScore(
  simplicity: simplicity,
  noJargon: noJargon,
  correctness: correctness,
  ageAppropriate: ageAppropriate,
  completeness: completeness,
);

/// Содержимое judge-рубрики (путь от корня репозитория — cwd `flutter test`).
String _readRubric() =>
    File('tool/orch3/eval/eli5_rubric.md').readAsStringSync();

void main() {
  group('scoreEli5: пустой список', () {
    test('passed=false и единственная причина no_cards', () {
      final Eli5Report report = scoreEli5(const <Eli5CardScore>[]);
      expect(report.passed, isFalse);
      expect(report.failures, equals(<String>['no_cards']));
      expect(report.mean, 0);
      expect(report.correctness, 0);
      expect(report.noJargon, 0);
    });
  });

  group('scoreEli5: пороги и границы', () {
    test('все пятёрки — passed, причин нет', () {
      final Eli5Report report = scoreEli5(<Eli5CardScore>[
        _card(),
        _card(),
        _card(),
      ]);
      expect(report.passed, isTrue);
      expect(report.failures, isEmpty);
      expect(report.mean, 5.0);
      expect(report.correctness, 5.0);
      expect(report.noJargon, 5.0);
    });

    test('ровно 3.8 / 4.0 / 4.0 — включительно, passed', () {
      final Eli5Report report = scoreEli5(<Eli5CardScore>[
        _card(
          simplicity: 4,
          noJargon: 4,
          correctness: 4,
          ageAppropriate: 4,
          completeness: 3,
        ),
      ]);
      expect(report.mean, closeTo(3.8, 1e-9));
      expect(report.correctness, 4.0);
      expect(report.noJargon, 4.0);
      expect(report.passed, isTrue, reason: 'пороги сравниваются через >=');
      expect(report.failures, isEmpty);
    });

    test('среднее 3.7 при прочих порогах — только below_mean', () {
      final Eli5Report report = scoreEli5(<Eli5CardScore>[
        _card(
          simplicity: 4,
          noJargon: 4,
          correctness: 4,
          ageAppropriate: 4,
          completeness: 3,
        ),
        _card(
          simplicity: 4,
          noJargon: 4,
          correctness: 4,
          ageAppropriate: 3,
          completeness: 3,
        ),
      ]);
      expect(report.mean, closeTo(3.7, 1e-9));
      expect(report.correctness, 4.0);
      expect(report.noJargon, 4.0);
      expect(report.passed, isFalse);
      expect(report.failures, equals(<String>['below_mean']));
    });

    test('correctness ниже 4.0 — только below_correctness', () {
      final Eli5Report report = scoreEli5(<Eli5CardScore>[
        _card(),
        _card(correctness: 3),
        _card(correctness: 3),
      ]);
      expect(report.mean, closeTo(71 / 15, 1e-9));
      expect(report.correctness, closeTo(11 / 3, 1e-9));
      expect(report.noJargon, 5.0);
      expect(report.passed, isFalse);
      expect(report.failures, equals(<String>['below_correctness']));
    });

    test('no_jargon ниже 4.0 — только below_no_jargon', () {
      final Eli5Report report = scoreEli5(<Eli5CardScore>[
        _card(),
        _card(noJargon: 3),
        _card(noJargon: 3),
      ]);
      expect(report.mean, closeTo(71 / 15, 1e-9));
      expect(report.correctness, 5.0);
      expect(report.noJargon, closeTo(11 / 3, 1e-9));
      expect(report.passed, isFalse);
      expect(report.failures, equals(<String>['below_no_jargon']));
    });
  });

  group('scoreEli5: отсутствующий критерий', () {
    test('completeness=-1 не входит в среднее и помечен missing', () {
      final Eli5Report report = scoreEli5(<Eli5CardScore>[
        _card(
          simplicity: 4,
          noJargon: 4,
          correctness: 4,
          ageAppropriate: 4,
          completeness: kEli5MissingValue,
        ),
      ]);
      // Среднее четырёх доступных критериев, а не 3.2 из пяти с «-1».
      expect(report.mean, 4.0);
      expect(report.correctness, 4.0);
      expect(report.noJargon, 4.0);
      expect(report.passed, isFalse);
      expect(report.failures, equals(<String>['missing:completeness']));
    });

    test('смесь полной и неполной карточек: среднее по доступным оценкам', () {
      final Eli5Report report = scoreEli5(<Eli5CardScore>[
        _card(),
        _card(completeness: kEli5MissingValue),
      ]);
      expect(report.mean, 5.0);
      expect(report.passed, isFalse);
      expect(report.failures, equals(<String>['missing:completeness']));
    });

    test('несколько провалов: missing идут первыми, затем below_*', () {
      final Eli5Report report = scoreEli5(<Eli5CardScore>[
        _card(
          simplicity: 2,
          noJargon: 2,
          correctness: 2,
          ageAppropriate: 2,
          completeness: kEli5MissingValue,
        ),
      ]);
      expect(report.mean, 2.0);
      expect(
        report.failures,
        equals(<String>[
          'missing:completeness',
          'below_mean',
          'below_correctness',
          'below_no_jargon',
        ]),
      );
    });
  });

  group('scoreEli5: кастомные пороги', () {
    test('низкие пороги пропускают среднюю карточку', () {
      final Eli5Report report = scoreEli5(
        <Eli5CardScore>[
          _card(simplicity: 3, noJargon: 3, correctness: 3, ageAppropriate: 3),
        ],
        meanThreshold: 3.0,
        correctnessThreshold: 3.0,
        noJargonThreshold: 3.0,
      );
      expect(report.passed, isTrue);
      expect(report.failures, isEmpty);
    });

    test('порог выше среднего — below_mean, остальные проходят', () {
      final Eli5Report report = scoreEli5(<Eli5CardScore>[
        _card(),
      ], meanThreshold: 5.1);
      expect(report.passed, isFalse);
      expect(report.failures, equals(<String>['below_mean']));
    });
  });

  group('blacklist: jargonPenalty', () {
    final Set<String> blacklist = loadBlacklist(
      'tool/orch3/eval/eli5_blacklist.txt',
    );

    test('loadBlacklist читает файл и нормализует термины', () {
      expect(blacklist.length, greaterThanOrEqualTo(15));
      expect(blacklist, containsAll(<String>['атф', 'кдж/моль', 'хлоропласт']));
    });

    test('АТФ без пояснения ограничивает оценку четырьмя', () {
      expect(jargonPenalty('АТФ даёт клетке энергию.', blacklist, 5), 4);
      expect(jargonPenalty('АТФ — запас энергии.', blacklist, 3), 3);
    });

    test('АТФ с пояснением в скобках не штрафуется', () {
      expect(
        jargonPenalty(
          'АТФ (аденозинтрифосфат) — это запас энергии.',
          blacklist,
          5,
        ),
        5,
      );
      expect(
        jargonPenalty('энергия реакции 30 кДж/моль (теплота).', blacklist, 5),
        5,
      );
    });

    test('кДж/моль без пояснения — штраф', () {
      expect(jargonPenalty('энергия связи 30 кДж/моль', blacklist, 5), 4);
    });

    test('хлоропласт без пояснения — штраф, чистый текст — нет', () {
      expect(jargonPenalty('хлоропласт ловит свет', blacklist, 5), 4);
      expect(
        jargonPenalty('растение ловит свет и делает еду', blacklist, 5),
        5,
      );
    });
  });

  group('eli5_rubric.md', () {
    final String rubric = _readRubric();

    test('содержит все пять критериев и шкалу 1–5', () {
      for (final String criterion in kEli5Criteria) {
        expect(
          rubric,
          contains(criterion),
          reason: 'критерий $criterion описан в рубрике',
        );
      }
      expect(rubric, contains('от 1 до 5'));
      expect(rubric, contains('≤ 12 слов'), reason: 'порог длины предложения');
    });

    test('blacklist — отдельный список со словами из брифа', () {
      final String blacklist = _section(rubric, '## Blacklist');
      final List<String> terms = blacklist
          .split('\n')
          .map((String line) => line.trim())
          .where((String line) => line.startsWith('* '))
          .map((String line) => line.substring(2).trim())
          .toList();
      expect(terms.length, greaterThanOrEqualTo(20));
      for (final String term in <String>[
        'энтальпия',
        'катализ',
        'квазистатический',
        'хлорофилл',
      ]) {
        expect(
          terms.any((String item) => item.toLowerCase().contains(term)),
          isTrue,
          reason: 'blacklist содержит «$term»',
        );
      }
      expect(rubric, contains('нет жаргона'), reason: 'score 5 = нет жаргона');
    });

    test('JSON-схема ответа содержит оценки и summary', () {
      final RegExpMatch? match = RegExp(r'```json\n([\s\S]*?)\n```')
          .firstMatch(rubric);
      expect(match, isNotNull, reason: 'пример JSON в рубрике');
      final Map<String, Object?> decoded =
          jsonDecode(match!.group(1)!) as Map<String, Object?>;
      final List<Object?> cards = decoded['cards']! as List<Object?>;
      final Map<String, Object?> card = cards.single as Map<String, Object?>;
      expect(
        card.keys,
        containsAll(<String>[
          'id',
          'simplicity',
          'no_jargon',
          'correctness',
          'age_appropriate',
          'completeness',
        ]),
      );
      final Map<String, Object?> summary =
          decoded['summary']! as Map<String, Object?>;
      expect(
        summary.keys,
        containsAll(<String>[
          'mean_simplicity',
          'mean_no_jargon',
          'mean_correctness',
          'mean_age_appropriate',
          'mean_completeness',
          'mean_overall',
          'passed',
        ]),
      );
    });

    test('порог 3.8/4.0/4.0 записан теми же сравнениями, что в скорере', () {
      expect(rubric, contains('mean_overall >= 3.8'));
      expect(rubric, contains('mean_correctness >= 4.0'));
      expect(rubric, contains('mean_no_jargon >= 4.0'));
      expect(
        rubric,
        contains('одной аналогии на каждые три карточки'),
        reason: 'норма аналогий age_appropriate',
      );
    });
  });
}

/// Секция markdown от `heading` до следующего заголовка второго уровня.
String _section(String markdown, String heading) {
  final int start = markdown.indexOf(heading);
  expect(start, isNonNegative, reason: 'заголовок $heading существует');
  final int next = markdown.indexOf('\n## ', start + heading.length);
  return next == -1
      ? markdown.substring(start)
      : markdown.substring(start, next);
}
