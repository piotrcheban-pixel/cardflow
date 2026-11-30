import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:cardflow/domain/generation/plan/unit.dart';
import 'package:cardflow/domain/generation/plan/unit_builder.dart';
import 'package:cardflow/domain/text/document_format.dart';
import 'package:cardflow/domain/text/parsed_document.dart';

/// P1, п.6: «Контрольные вопросы»/«Вопросы к работе» — ценный материал,
/// «Порядок выполнения работы» — процедура с массой меньше 1.
///
/// На текущей реализации (до P1) юнитов нет вовсе: тест падал уже на
/// отсутствии `UnitBuilder`. Ожидание не подгоняется под ответ классификатора.
void main() {
  test('lab_works_extract: вопросы — questions (mass > 0), порядок — procedure '
      '(mass < 1)', () {
    final String text = File('test/fixtures/documents/lab_works_extract.txt')
        .readAsStringSync();
    final ParsedDocument document = ParsedDocument(
      format: DocumentFormat.txt,
      fileName: 'lab_works_extract.txt',
      text: text,
      sections: <ParsedSection>[ParsedSection(start: 0, end: text.length)],
    );
    final List<Unit> units = const UnitBuilder().build(<ParsedDocument>[
      document,
    ]);

    final List<Unit> questions = <Unit>[
      for (final Unit unit in units)
        if (unit.headingPath.any(
          (String heading) =>
              heading.toLowerCase().contains('вопросы к работе') ||
              heading.toLowerCase().contains('контрольные вопросы'),
        ))
          unit,
    ];
    expect(
      questions,
      isNotEmpty,
      reason: 'вопросы к работе обязаны стать юнитом',
    );
    for (final Unit unit in questions) {
      expect(
        unit.kind,
        UnitKind.questions,
        reason: 'вопросы — ценный материал',
      );
      expect(
        unit.mass,
        greaterThan(0),
        reason: 'вопросы не могут иметь массу 0',
      );
    }

    final List<Unit> procedures = <Unit>[
      for (final Unit unit in units)
        if (unit.headingPath.any(
          (String heading) =>
              heading.toLowerCase().contains('порядок выполнения работы'),
        ))
          unit,
    ];
    expect(
      procedures,
      isNotEmpty,
      reason: 'порядок выполнения обязан стать юнитом',
    );
    for (final Unit unit in procedures) {
      expect(unit.kind, UnitKind.procedure);
      expect(unit.mass, lessThan(1));
    }
  });

  test('синтетическая «Контрольные вопросы» — questions, а не service', () {
    const String text =
        'Работа № 1. Проверка\n'
        'Цель работы:\n'
        'Проверить классификацию.\n'
        'Контрольные вопросы:\n'
        '1. Что такое напряжение?\n'
        '2. Что такое ток?\n';
    final ParsedDocument document = ParsedDocument(
      format: DocumentFormat.txt,
      fileName: 'synthetic.txt',
      text: text,
      sections: <ParsedSection>[ParsedSection(start: 0, end: text.length)],
    );
    final List<Unit> units = const UnitBuilder().build(<ParsedDocument>[
      document,
    ]);
    final Unit questions = units.firstWhere(
      (Unit unit) => unit.headingPath.any(
        (String heading) =>
            heading.toLowerCase().contains('контрольные вопросы'),
      ),
    );
    expect(questions.kind, UnitKind.questions);
    expect(questions.mass, greaterThan(0));
    expect(
      questions.mass,
      greaterThan(0),
      reason: 'правило: сомневаешься между questions и service — questions',
    );
  });
}
