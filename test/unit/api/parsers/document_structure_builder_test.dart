import 'package:flutter_test/flutter_test.dart';

import 'package:cardflow/api/parsers/parsed_document_builder.dart';
import 'package:cardflow/domain/text/document_format.dart';
import 'package:cardflow/domain/text/parsed_document.dart';

/// Итерация «Качество карточек и изображения»: сборщик документа выводит
/// структуру из текста, когда формат не даёт стилей заголовков (PDF/TXT/RTF).
///
/// Раньше у PDF каждый раздел был безымянной страницей: модель не видела ни
/// работы, ни её границ. Теперь «ЛАБОРАТОРНАЯ РАБОТА №5» в тексте страницы
/// задаёт заголовок, страницы продолжения его наследуют, а строки-номера
/// страниц в материал не попадают.
void main() {
  ParsedDocumentBuilder builder() =>
      ParsedDocumentBuilder(format: DocumentFormat.pdf, fileName: 'журнал.pdf');

  test('работа из текста → заголовок, страницы продолжения наследуют', () {
    final ParsedDocumentBuilder b = builder();
    b.startSection(page: 44);
    b.addLines(<String>[
      '44',
      'ЛАБОРАТОРНАЯ РАБОТА №5',
      '«Исследование асинхронного двигателя».',
      'Цель работы: изучить двигатель.',
    ]);
    b.startSection(page: 45);
    b.addLines(<String>['45', 'Рис. 1. Принципиальная схема.']);
    b.startSection(page: 46);
    b.addLines(<String>[
      '46',
      'ЛАБОРАТОРНАЯ РАБОТА №6',
      'Синхронный генератор.',
    ]);
    final ParsedDocument document = b.build();

    expect(document.sections, hasLength(3));
    expect(
      document.sections.map((ParsedSection section) => section.title),
      <String>[
        'ЛАБОРАТОРНАЯ РАБОТА №5',
        'ЛАБОРАТОРНАЯ РАБОТА №5',
        'ЛАБОРАТОРНАЯ РАБОТА №6',
      ],
    );
    expect(
      document.sections.map((ParsedSection section) => section.page),
      <int>[44, 45, 46],
    );
    expect(document.sections.first.headingPath, <String>[
      'ЛАБОРАТОРНАЯ РАБОТА №5',
    ]);
    // Номера страниц выброшены: они не материал и провоцировали вопросы
    // «на какой странице?».
    for (final String pageNumber in <String>['44', '45', '46']) {
      expect(
        document.text.split('\n'),
        isNot(contains(pageNumber)),
        reason: 'номер страницы $pageNumber остался в тексте',
      );
    }
    expect(document.text, contains('Цель работы'));
  });

  test('несколько работ на одной странице → разные разделы', () {
    final ParsedDocumentBuilder b = builder();
    b.startSection(page: 1);
    b.addLines(<String>[
      'Работа №1. Стенд.',
      'Первое описание.',
      'Работа №2. Резонанс.',
      'Второе описание.',
    ]);
    final ParsedDocument document = b.build();

    expect(document.sections, hasLength(2));
    expect(document.sections[0].title, 'Работа №1. Стенд.');
    expect(document.sections[1].title, 'Работа №2. Резонанс.');
    expect(
      document.text.substring(
        document.sections[0].start,
        document.sections[0].end,
      ),
      contains('Первое описание'),
    );
    expect(
      document.text.substring(
        document.sections[1].start,
        document.sections[1].end,
      ),
      contains('Второе описание'),
    );
  });

  test('заголовок от парсера (DOCX/ODT) не дробится повторно', () {
    final ParsedDocumentBuilder b = ParsedDocumentBuilder(
      format: DocumentFormat.docx,
      fileName: 'конспект.docx',
    );
    b.startSection(title: 'Работа №5. Двигатель');
    b.addLines(<String>['Работа №5. Двигатель', 'Текст абзаца.']);
    final ParsedDocument document = b.build();

    expect(document.sections, hasLength(1));
    expect(document.sections.single.title, 'Работа №5. Двигатель');
    expect(document.sections.single.headingPath, <String>[
      'Работа №5. Двигатель',
    ]);
    // Формат со стилями сохраняет прежнее поведение: строка заголовка входит в
    // текст раздела, повторного дробления нет.
    expect(document.text, 'Работа №5. Двигатель\nТекст абзаца.');
  });

  test('без заголовков — один раздел с текущим контекстом', () {
    final ParsedDocumentBuilder b = builder();
    b.startSection(page: 1);
    b.addLines(<String>['Просто текст без структуры.']);
    final ParsedDocument document = b.build();
    expect(document.sections, hasLength(1));
    expect(document.sections.single.title, isNull);
    expect(document.text, 'Просто текст без структуры.');
  });
}
