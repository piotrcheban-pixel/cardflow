import 'package:flutter_test/flutter_test.dart';

import 'package:cardflow/domain/generation/plan/unit.dart';
import 'package:cardflow/domain/generation/plan/unit_builder.dart';
import 'package:cardflow/domain/generation/plan/unit_documents.dart';
import 'package:cardflow/domain/text/document_format.dart';
import 'package:cardflow/domain/text/parsed_document.dart';

void main() {
  ParsedDocument document() {
    final List<String> parts = <String>[
      'Альфа — первый раздел.',
      'Бета — второй раздел.',
      'Гамма — третий раздел.',
    ];
    final StringBuffer buffer = StringBuffer();
    final List<ParsedSection> sections = <ParsedSection>[];
    for (var index = 0; index < parts.length; index++) {
      if (index > 0) buffer.write('\n\n');
      final int start = buffer.length;
      buffer.write(parts[index]);
      sections.add(
        ParsedSection(start: start, end: buffer.length, title: parts[index]),
      );
    }
    return ParsedDocument(
      format: DocumentFormat.txt,
      fileName: 'материал.txt',
      text: buffer.toString(),
      sections: sections,
    );
  }

  test('документы плана собираются только из выбранных юнитов', () {
    final ParsedDocument source = document();
    final List<Unit> all = const UnitBuilder().build(<ParsedDocument>[source]);
    expect(all, hasLength(3));

    final List<ParsedDocument> planDocuments = documentsFromUnits(
      units: <Unit>[all[0], all[2]],
      sourceDocuments: <ParsedDocument>[source],
    );

    expect(planDocuments, hasLength(1));
    final ParsedDocument scoped = planDocuments.single;
    expect(scoped.text, contains('Альфа'));
    expect(scoped.text, contains('Гамма'));
    expect(scoped.text, isNot(contains('Бета')));
    expect(scoped.sections, hasLength(2));
    expect(scoped.sections.first.title, contains('Альфа'));
    expect(scoped.sections.last.title, contains('Гамма'));
  });

  test('юнит из неизвестного файла — ошибка проводки', () {
    final ParsedDocument source = document();
    final List<Unit> all = const UnitBuilder().build(<ParsedDocument>[source]);
    final Unit foreign = Unit(
      id: 'unit:foreign',
      fileId: 'чужой.txt',
      fileName: 'чужой.txt',
      headingPath: const <String>['Чужой'],
      pageFrom: null,
      pageTo: null,
      charStart: 0,
      charEnd: 1,
      tokenEstimate: 1,
      mass: 1,
      kind: all.first.kind,
      text: 'Чужой',
    );
    expect(
      () => documentsFromUnits(
        units: <Unit>[foreign],
        sourceDocuments: <ParsedDocument>[source],
      ),
      throwsArgumentError,
    );
  });
}
