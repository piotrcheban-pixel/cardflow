import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';

import 'package:cardflow/api/parsers/txt_parser.dart';
import 'package:cardflow/domain/generation/wishes_scope.dart';
import 'package:cardflow/domain/text/document_format.dart';
import 'package:cardflow/domain/text/parsed_document.dart';

/// P1.1: работы, озаглавленные цитатой, нумеруются по порядку.
///
/// Реальная методичка (`lab_works_extract.txt`) потеряла строки «Лабораторная
/// работа №N»: каждая работа озаглавлена цитатой («Исследование трёхфазного
/// асинхронного двигателя…»). Номер у такой работы существует только в порядке
/// следования, поэтому «только Работа №5» обязано отобрать пятый озаглавленный
/// раздел — иначе пожелание снова не сузит материал.
void main() {
  Future<ParsedDocument> fixture() async {
    final Uint8List bytes = File(
      'test/fixtures/documents/lab_works_extract.txt',
    ).readAsBytesSync();
    return const TxtParser().parse(bytes, fileName: 'lab_works_extract.txt');
  }

  test('«Только Работа №5» на методичке без номеров — пятая работа', () async {
    final ParsedDocument document = await fixture();
    expect(document.sections, hasLength(5));

    final ScopedDocuments scoped = restrictDocumentsToWishesScope(
      <ParsedDocument>[document],
      parseWishesScope('Только Работа №5'),
    );

    expect(
      scoped.matched,
      isTrue,
      reason: 'ограничение обязано найтись: работы нумеруются по порядку',
    );
    expect(scoped.sectionsKept, 1);
    expect(
      scoped.documents.single.sections.single.title,
      contains('асинхронного двигателя'),
    );
    expect(
      scoped.documents.single.text,
      isNot(contains('Цепь синусоидального тока')),
      reason: 'текст других работ не должен попасть в материал',
    );
  });

  test('номер за пределами числа работ — ограничение не найдено', () async {
    final ParsedDocument document = await fixture();

    final ScopedDocuments scoped = restrictDocumentsToWishesScope(
      <ParsedDocument>[document],
      parseWishesScope('только работа №9'),
    );

    expect(scoped.matched, isFalse);
  });

  test('нумерованные работы не перенумеровываются по порядку', () {
    const String first = 'Лабораторная работа №3. Первая';
    const String second = 'Лабораторная работа №7. Вторая';
    const String firstBody = 'Текст первой работы.';
    const String secondBody = 'Текст второй работы.';
    final String text = '$first\n$firstBody\n$second\n$secondBody';
    final int secondStart = first.length + 1 + firstBody.length + 1;
    final ParsedDocument document = ParsedDocument(
      format: DocumentFormat.txt,
      fileName: 'работы.txt',
      text: text,
      sections: <ParsedSection>[
        ParsedSection(start: 0, end: first.length, title: first),
        ParsedSection(start: secondStart, end: text.length, title: second),
      ],
    );

    final ScopedDocuments scoped = restrictDocumentsToWishesScope(
      <ParsedDocument>[document],
      parseWishesScope('только работа №3'),
    );

    expect(scoped.matched, isTrue);
    expect(scoped.sectionsKept, 1);
    expect(scoped.documents.single.sections.single.title, contains('№3'));
  });
}
