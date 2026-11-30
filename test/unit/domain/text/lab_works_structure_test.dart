import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:cardflow/domain/text/document_structure.dart';

/// P1, п.5: главный результат — границы работ на реальном документе.
///
/// Ожидаемый список лежит рядом с фикстурой (`lab_works_extract.expected.json`).
/// Он составлен по смыслу документа (5 лабораторных работ), а не по тому, что
/// возвращает трекер: подгонять ожидание под текущий ответ запрещено.
void main() {
  test('lab_works_extract: трекер выделяет 5 работ с заголовками', () {
    final String text = File('test/fixtures/documents/lab_works_extract.txt')
        .readAsStringSync();
    final Map<String, Object?> expected = jsonDecode(
      File('test/fixtures/documents/lab_works_extract.expected.json')
          .readAsStringSync(),
    ) as Map<String, Object?>;

    final List<StructuredSection> sections = DocumentStructureTracker().split(
      lines: text.split('\n'),
    );
    final List<StructuredSection> works = <StructuredSection>[
      for (final StructuredSection section in sections)
        if (section.title != null) section,
    ];

    expect(
      works.length,
      expected['count'],
      reason:
          'трекер обязан найти границы работ, а не один безымянный раздел: '
          'иначе пожелание «только работа №5» снова не сузит материал',
    );
    expect(
      works.map((StructuredSection section) => section.title).toList(),
      <String>[
        for (final Object? work in expected['works']! as List<Object?>)
          (work! as Map<String, Object?>)['title']! as String,
      ],
      reason: 'заголовки работ должны совпадать с ожидаемым списком',
    );
    for (final StructuredSection work in works) {
      final int? pageFrom = work.page;
      expect(
        pageFrom,
        isNull,
        reason:
            'в .txt нет номеров страниц: диапазон страниц недоступен, '
            'подставлять догадку нельзя',
      );
    }
  });
}
