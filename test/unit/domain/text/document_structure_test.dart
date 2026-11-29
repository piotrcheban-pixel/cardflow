import 'package:flutter_test/flutter_test.dart';

import 'package:cardflow/domain/text/document_structure.dart';

/// Итерация «Качество карточек и изображения»: универсальное определение
/// структуры документа по строкам (PDF/TXT/MD/RTF без стилей заголовков).
void main() {
  group('detectDocumentHeading', () {
    test('работа: «ЛАБОРАТОРНАЯ РАБОТА №5», «Работа №2. Название»', () {
      for (final String line in <String>[
        'ЛАБОРАТОРНАЯ РАБОТА №5',
        'Лабораторная работа № 5',
        'Работа №2. Резонанс напряжений',
        'Практическая работа №3',
        'ЛР №4',
      ]) {
        final DocumentHeading heading = detectDocumentHeading(line);
        expect(heading.kind, DocumentHeadingKind.work, reason: line);
        expect(heading.number, isNotNull, reason: line);
      }
      expect(detectDocumentHeading('Лабораторная работа № 5').number, '5');
      expect(
        detectDocumentHeading('Работа №2. Резонанс напряжений').number,
        '2',
      );
    });

    test('глава/раздел: «Глава 3», «Раздел 2.1», «Часть II»', () {
      expect(
        detectDocumentHeading('Глава 3. Кинематика').kind,
        DocumentHeadingKind.chapter,
      );
      expect(detectDocumentHeading('Раздел 2.1').number, '2.1');
      expect(
        detectDocumentHeading('Часть II').kind,
        DocumentHeadingKind.chapter,
      );
    });

    test('подраздел с точкой: «2.1 Трёхфазные цепи»', () {
      final DocumentHeading heading = detectDocumentHeading(
        '2.1 Трёхфазные цепи',
      );
      expect(heading.kind, DocumentHeadingKind.section);
      expect(heading.number, '2.1');
    });

    test('«Вопросы к работе 1» — не маркер работы', () {
      final DocumentHeading heading = detectDocumentHeading(
        'Вопросы к работе 1',
      );
      expect(heading.kind, isNot(DocumentHeadingKind.work));
      expect(heading.startsSection, isFalse);
    });

    test('обычный текст и пункты инструкций — не заголовки', () {
      for (final String line in <String>[
        'Включите стенд и установите напряжение.',
        '1. Включите стенд',
        'Скольжение ротора вычисляют по частотам вращения',
        'Рис. 2. Схема замещения цепи',
      ]) {
        final DocumentHeading heading = detectDocumentHeading(line);
        expect(heading.startsSection, isFalse, reason: line);
      }
    });

    test('markdown-заголовок — только при включённом markdown', () {
      expect(
        detectDocumentHeading('# Кинематика').kind,
        DocumentHeadingKind.none,
      );
      final DocumentHeading heading = detectDocumentHeading(
        '# Кинематика',
        markdown: true,
      );
      expect(heading.kind, DocumentHeadingKind.chapter);
      expect(heading.text, 'Кинематика');
    });
  });

  test('isPageNumberLine узнаёт номера страниц', () {
    for (final String line in <String>['44', ' 7 ', '- 12 -', 'Стр. 5 из 56']) {
      expect(isPageNumberLine(line), isTrue, reason: line);
    }
    for (final String line in <String>['44 В', 'Рис. 5', '1200 об/мин']) {
      expect(isPageNumberLine(line), isFalse, reason: line);
    }
  });

  group('DocumentStructureTracker: границы работ и продолжение страниц', () {
    test('страницы без заголовка наследуют текущую работу', () {
      final DocumentStructureTracker tracker = DocumentStructureTracker();
      tracker.split(page: 1, lines: <String>['Титульный лист', 'Авторы']);
      final List<StructuredSection> book = tracker.split(
        page: 2,
        lines: <String>[
          '44',
          'ЛАБОРАТОРНАЯ РАБОТА №5',
          '«Исследование асинхронного двигателя».',
          'Цель работы: изучить двигатель.',
        ],
      );
      expect(book, hasLength(1));
      expect(book.single.title, 'ЛАБОРАТОРНАЯ РАБОТА №5');
      // Страница продолжения: своего заголовка нет.
      final List<StructuredSection> continuation = tracker.split(
        page: 3,
        lines: <String>['45', 'Рис. 1. Принципиальная схема.'],
      );
      expect(continuation.single.title, 'ЛАБОРАТОРНАЯ РАБОТА №5');
      expect(continuation.single.page, 3);
      // Следующая работа обрывает предыдущую.
      final List<StructuredSection> next = tracker.split(
        page: 4,
        lines: <String>[
          '46',
          'ЛАБОРАТОРНАЯ РАБОТА №6',
          'Синхронный генератор.',
        ],
      );
      expect(next.single.title, 'ЛАБОРАТОРНАЯ РАБОТА №6');
    });

    test('номер страницы выбрасывается, текст страницы сохраняется', () {
      final DocumentStructureTracker tracker = DocumentStructureTracker();
      final List<StructuredSection> sections = tracker.split(
        page: 5,
        lines: <String>['12', 'Первая строка.', 'Вторая строка.', '13'],
      );
      expect(sections.single.lines, <String>[
        '',
        'Первая строка.',
        'Вторая строка.',
        '',
      ]);
      expect(
        sections.single.lines.where((String line) => line.trim().isNotEmpty),
        <String>['Первая строка.', 'Вторая строка.'],
      );
    });

    test('несколько работ на одной странице — разные разделы', () {
      final DocumentStructureTracker tracker = DocumentStructureTracker();
      final List<StructuredSection> sections = tracker.split(
        page: 1,
        lines: <String>[
          'Работа №1. Стенд.',
          'Первое описание.',
          'Работа №2. Резонанс.',
          'Второе описание.',
        ],
      );
      expect(sections, hasLength(2));
      expect(sections[0].title, 'Работа №1. Стенд.');
      expect(sections[0].lines.join('\n'), contains('Первое описание'));
      expect(sections[1].title, 'Работа №2. Резонанс.');
      expect(sections[1].lines.join('\n'), contains('Второе описание'));
    });

    test('путь заголовков: работа + подраздел', () {
      final DocumentStructureTracker tracker = DocumentStructureTracker();
      final List<StructuredSection> sections = tracker.split(
        page: 1,
        lines: <String>[
          'ЛАБОРАТОРНАЯ РАБОТА №5',
          '2.1 Порядок выполнения',
          'Шаг первый.',
        ],
      );
      expect(sections.single.headingPath, <String>[
        'ЛАБОРАТОРНАЯ РАБОТА №5',
        '2.1 Порядок выполнения',
      ]);
      expect(
        sections.single.title,
        'ЛАБОРАТОРНАЯ РАБОТА №5 · 2.1 Порядок выполнения',
      );
    });
  });
}
