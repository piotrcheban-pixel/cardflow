import 'package:flutter_test/flutter_test.dart';

import 'package:cardflow/domain/generation/coverage/coverage_element.dart';
import 'package:cardflow/domain/generation/coverage/coverage_extractor.dart';
import 'package:cardflow/domain/generation/coverage/coverage_prompt.dart';
import 'package:cardflow/domain/generation/coverage/coverage_state.dart';
import 'package:cardflow/domain/generation/plan/unit.dart';
import 'package:cardflow/domain/generation/plan/unit_builder.dart';
import 'package:cardflow/domain/generation/token_estimator.dart';
import 'package:cardflow/domain/text/document_format.dart';
import 'package:cardflow/domain/text/parsed_document.dart';

/// P3.1: покрытие строится на смысловых юнитах P1, а не на разделах парсера.
///
/// Красная фаза: `CoverageState.fromUnits` принимает `CoverageUnit`
/// (legacy-раздел), а `extractFromUnits`/`fromUnits(List<Unit>)` отсутствуют.
void main() {
  List<Unit> unitsOf(String text, {String fileName = 'units.txt'}) {
    final ParsedDocument document = ParsedDocument(
      format: DocumentFormat.txt,
      fileName: fileName,
      text: text,
      sections: <ParsedSection>[ParsedSection(start: 0, end: text.length)],
    );
    return const UnitBuilder().build(<ParsedDocument>[document]);
  }

  const String material =
      'Работа № 1. Импульс и энергия\n'
      'Импульс — это произведение массы на скорость.\n'
      'Сила — это мера взаимодействия тел.\n'
      'Энергия — это способность тела совершать работу.\n'
      r'Формула: $p = m v$.'
      '\n'
      r'Закон: $F = m a$.';

  test('fromUnits: 3 определения и 2 формулы с id и якорем из Unit', () {
    final List<Unit> units = unitsOf(material);
    expect(units, isNotEmpty, reason: 'UnitBuilder обязан дать юниты');

    final CoverageState state = CoverageState.fromUnits(units);

    expect(
      state.elements,
      hasLength(5),
      reason: 'Ожидалось 5 элементов (3 определения + 2 формулы)',
    );
    expect(
      state.elements.map((CoverageElement element) => element.kind),
      <TargetKind>[
        TargetKind.definition,
        TargetKind.definition,
        TargetKind.definition,
        TargetKind.formula,
        TargetKind.formula,
      ],
    );
    final Map<String, Unit> byId = <String, Unit>{
      for (final Unit unit in units) unit.id: unit,
    };
    for (final CoverageElement element in state.elements) {
      final Unit? source = byId[element.unitId];
      expect(source, isNotNull, reason: 'unitId обязан быть id из Unit P1');
      expect(
        source!.text,
        contains(element.anchor),
        reason: 'Якорь обязан быть подстрокой unit.text',
      );
      expect(
        state.elementsFor(element.unitId),
        contains(element),
        reason: 'Индекс по unitId обязан находить элемент',
      );
    }
  });

  test('fromUnits: unit с kind=questions — материал, а не 0 элементов', () {
    const String questionsText =
        'Работа № 2. Проверка\n'
        'Контрольные вопросы:\n'
        '1. Что называется импульсом тела?\n'
        '2. Почему сила зависит от массы тела?\n';
    final List<Unit> units = unitsOf(questionsText, fileName: 'questions.txt');
    final List<Unit> questions = <Unit>[
      for (final Unit unit in units)
        if (unit.kind == UnitKind.questions) unit,
    ];
    expect(questions, isNotEmpty, reason: 'вопросы обязаны стать юнитом');

    final CoverageState state = CoverageState.fromUnits(questions);

    expect(
      state.elements,
      isNotEmpty,
      reason: 'Контрольные вопросы — полноценный материал',
    );
    for (final CoverageElement element in state.elements) {
      expect(element.unitId, questions.first.id);
    }
  });

  test('fromUnits: служебный unit — 0 элементов', () {
    const String serviceText =
        'Оглавление\n'
        'Импульс — это произведение массы на скорость.\n'
        'Сила — это мера взаимодействия тел.\n';
    final List<Unit> units = unitsOf(serviceText, fileName: 'toc.txt');
    final List<Unit> service = <Unit>[
      for (final Unit unit in units)
        if (unit.kind == UnitKind.service) unit,
    ];
    expect(service, isNotEmpty, reason: 'оглавление обязано стать service');

    expect(CoverageState.fromUnits(service).elements, isEmpty);
  });

  test('fromUnits: кап 40 на юнит, приоритет формул, бюджет <coverage>', () {
    final StringBuffer buffer = StringBuffer('Работа № 3. Методика\n');
    for (var index = 0; index < 5; index++) {
      buffer.writeln(
        r'Формула '
        '$index: '
        r'$x = y + '
        '$index.',
      );
    }
    for (var index = 0; index < 50; index++) {
      buffer.writeln('${index + 1}. Выполните шаг номер $index.');
    }
    final List<Unit> units = unitsOf(buffer.toString(), fileName: 'cap.txt');

    final CoverageState state = CoverageState.fromUnits(units);

    expect(state.elements, hasLength(kMaxCoverageElementsPerUnit));
    expect(
      state.elements.where(
        (CoverageElement element) => element.kind == TargetKind.formula,
      ),
      hasLength(5),
    );

    final PromptContextBlocks blocks = buildPromptContextBlocks(
      coverage: state,
    );
    expect(
      RegExp('якорь:').allMatches(blocks.coverage).length,
      lessThanOrEqualTo(kCoveragePromptMaxElements),
    );
    expect(
      const TokenEstimator().estimate(blocks.coverage),
      lessThanOrEqualTo(kCoveragePromptTokenLimit),
    );
  });

  test('<coverage> fromUnits: якоря из unit.text, не из CoverageUnit', () {
    final List<Unit> units = unitsOf(material, fileName: 'block.txt');

    final String block = buildPromptContextBlocks(
      coverage: CoverageState.fromUnits(units),
    ).coverage;

    expect(block, contains('не покрыто: definition (якорь: Импульс — это'));
    expect(block, contains('Сила — это мера взаимодействия'));
    expect(
      block,
      isNot(contains('Устаревший')),
      reason: 'Текст legacy-раздела не может попасть в блок из unit.text',
    );

    final String legacyBlock = buildPromptContextBlocks(
      coverage: CoverageState.fromCoverageUnits(const <CoverageUnit>[
        CoverageUnit(
          id: 'legacy',
          title: 'Старый раздел',
          text: 'Устаревший — это старый раздел.',
        ),
      ]),
    ).coverage;
    expect(legacyBlock, contains('Устаревший — это старый раздел'));
    expect(block, isNot(legacyBlock));
  });
}
