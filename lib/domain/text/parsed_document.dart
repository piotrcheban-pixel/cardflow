import 'package:cardflow/domain/generation/document_image.dart';
import 'package:cardflow/domain/text/document_format.dart';

/// Нормализованный документ, полученный нативным парсером (SPEC A8.3).
///
/// [text] — канонический текст: переводы строк унифицированы, управляющие
/// символы удалены, хвостовые пробелы и лишние пустые строки убраны
/// (`normalizeDocumentText`). Границы разделов (A8.5) заданы смещениями
/// `start`/`end` в [text] и используются чанкингом генерации.
class ParsedDocument {
  /// Создаёт документ и проверяет инварианты.
  ///
  /// Бросает [ArgumentError], если текст пуст, список разделов пуст, границы
  /// раздела выходят за текст, раздел пуст или разделы идут не по порядку /
  /// пересекаются. Парсеры обязаны отдавать валидный документ, поэтому это
  /// нарушение программиста, а не пользовательская ошибка.
  ParsedDocument({
    required this.format,
    required this.fileName,
    required this.text,
    required List<ParsedSection> sections,
    ParsedDocumentMetadata metadata = const ParsedDocumentMetadata(),
    List<DocumentImage> images = const <DocumentImage>[],
  }) : sections = List<ParsedSection>.unmodifiable(sections),
       images = List<DocumentImage>.unmodifiable(images),
       metadata = _immutableMetadata(metadata) {
    if (text.trim().isEmpty) {
      throw ArgumentError.value(
        text,
        'text',
        'Текст документа не может быть пустым',
      );
    }
    if (this.sections.isEmpty) {
      throw ArgumentError.value(
        this.sections,
        'sections',
        'Документ должен содержать хотя бы один раздел',
      );
    }
    int previousEnd = 0;
    for (final ParsedSection section in this.sections) {
      if (section.start < 0 || section.end > text.length) {
        throw ArgumentError(
          'Границы раздела ${section.start}..${section.end} '
          'выходят за текст длиной ${text.length}',
        );
      }
      if (section.start >= section.end) {
        throw ArgumentError(
          'Раздел должен быть непустым: '
          '${section.start}..${section.end}',
        );
      }
      if (section.start < previousEnd) {
        throw ArgumentError(
          'Разделы должны идти по порядку и не пересекаться: '
          '${section.start}..${section.end} после $previousEnd',
        );
      }
      previousEnd = section.end;
    }
  }

  /// Формат источника.
  final DocumentFormat format;

  /// Имя исходного файла (для `source_file` карточек и UI).
  final String fileName;

  /// Нормализованный текст документа.
  final String text;

  /// Разделы документа в порядке следования; непустые и не пересекаются.
  final List<ParsedSection> sections;

  /// Изображения, извлечённые из файла, с контекстом (fix-gen, Д3).
  final List<DocumentImage> images;

  /// Метаданные формата (страницы/слайды/листы/кодировка).
  final ParsedDocumentMetadata metadata;
}

/// Границы раздела внутри [ParsedDocument.text].
class ParsedSection {
  /// Создаёт границы раздела.
  const ParsedSection({
    required this.start,
    required this.end,
    this.title,
    this.headingPath = const <String>[],
    this.page,
  });

  /// Смещение начала раздела в тексте (включительно).
  final int start;

  /// Смещение конца раздела в тексте (исключительно).
  final int end;

  /// Заголовок раздела, если он выводится из документа.
  ///
  /// У форматов без разметки (PDF, TXT) заголовок выводит
  /// `DocumentStructureTracker`: «ЛАБОРАТОРНАЯ РАБОТА №5 · Порядок выполнения».
  /// Это не косметика: по нему строгое ограничение пожеланий понимает, к какой
  /// работе относится страница продолжения.
  final String? title;

  /// Путь заголовков раздела: работа → глава → подраздел.
  ///
  /// Нужен, когда `title` — склейка: ограничение пожеланий проверяет весь путь,
  /// а не только заголовок верхнего уровня.
  final List<String> headingPath;

  /// Номер страницы источника (PDF); `null` — формат без страниц.
  ///
  /// Используется ограничением «только страницы 25–40» и диагностикой; в текст
  /// материала номер не подставляется.
  final int? page;
}

/// Метаданные документа, зависящие от формата.
class ParsedDocumentMetadata {
  /// Создаёт метаданные; все поля опциональны.
  const ParsedDocumentMetadata({
    this.pageCount,
    this.slideCount,
    this.sheetNames,
    this.encoding,
  });

  /// Количество страниц (PDF).
  final int? pageCount;

  /// Количество слайдов (PPTX).
  final int? slideCount;

  /// Имена листов (XLSX), в порядке файла.
  final List<String>? sheetNames;

  /// Определённая кодировка текста (TXT/MD): `utf-8`, `utf-8-bom`, ...
  final String? encoding;
}

/// Копия метаданных с неизменяемым списком имён листов (модели immutable).
ParsedDocumentMetadata _immutableMetadata(ParsedDocumentMetadata metadata) {
  final List<String>? sheetNames = metadata.sheetNames;
  if (sheetNames == null) {
    return metadata;
  }
  return ParsedDocumentMetadata(
    pageCount: metadata.pageCount,
    slideCount: metadata.slideCount,
    sheetNames: List<String>.unmodifiable(sheetNames),
    encoding: metadata.encoding,
  );
}
