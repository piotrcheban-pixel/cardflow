import 'package:cardflow/domain/generation/document_image.dart';
import 'package:cardflow/domain/text/document_format.dart';
import 'package:cardflow/domain/text/document_structure.dart';
import 'package:cardflow/domain/text/document_text_normalization.dart';
import 'package:cardflow/domain/text/parsed_document.dart';
import 'package:cardflow/domain/text/parser_exception.dart';

/// Собирает [ParsedDocument] из логических разделов парсера.
///
/// Единственное место сборки текста, границ и структуры: каждый раздел
/// нормализуется `normalizeDocumentText`, пустые разделы отбрасываются, разделы
/// разделяются пустой строкой (`\n\n`). Смещения `start`/`end` считаются уже по
/// итоговому тексту, поэтому валидны для чанкинга A8.5.
///
/// Структура (итерация «Качество карточек и изображения»): если парсер не дал
/// заголовок раздела (PDF/TXT/RTF/PPTX), [DocumentStructureTracker] сам находит
/// заголовки работ и глав, рвёт раздел по ним и переносит «текущую работу» на
/// страницы продолжения. Формат, который уже размечает структуру (DOCX/ODT),
/// передаёт `title` — тогда поведение прежнее.
class ParsedDocumentBuilder {
  /// Создаёт сборщик для формата [format] и имени файла [fileName].
  ///
  /// [detectHeadings] — выводить структуру из текста, когда парсер её не дал.
  /// [splitOnHeadings] — рвать раздел на структурных заголовках.
  /// [markdownHeadings] — считать строки `# …` заголовками (формат `.md`).
  ParsedDocumentBuilder({
    required this.format,
    required this.fileName,
    this.metadata = const ParsedDocumentMetadata(),
    bool detectHeadings = true,
    bool splitOnHeadings = true,
    bool markdownHeadings = false,
  }) : _structure = DocumentStructureTracker(
         splitSections: detectHeadings && splitOnHeadings,
         markdownHeadings: markdownHeadings,
       ),
       _detectHeadings = detectHeadings;

  /// Формат источника.
  final DocumentFormat format;

  /// Имя файла.
  final String fileName;

  /// Метаданные формата.
  final ParsedDocumentMetadata metadata;

  final bool _detectHeadings;
  final DocumentStructureTracker _structure;

  final List<_SectionDraft> _drafts = <_SectionDraft>[];
  final Map<int, List<DocumentImage>> _sectionImages =
      <int, List<DocumentImage>>{};
  List<String> _lines = <String>[];
  List<DocumentImage> _images = <DocumentImage>[];
  String? _title;
  int? _page;
  bool _hasCurrent = false;

  /// Начинает новый раздел с заголовком [title] (может быть `null`).
  ///
  /// [page] — номер страницы источника (PDF); нужен для ограничения по
  /// страницам и для удаления строк-номеров страниц из текста.
  void startSection({String? title, int? page}) {
    _flushCurrent();
    _hasCurrent = true;
    _title = title;
    _page = page;
    _lines = <String>[];
    _images = <DocumentImage>[];
  }

  /// Добавляет изображение в текущий раздел (fix-gen, Д3).
  void addImage(DocumentImage image) {
    _ensureCurrent();
    _images.add(image);
  }

  /// Добавляет изображение к разделу по индексу (0-based) — для изображений
  /// страниц PDF, у которых нет собственного текстового раздела (ADR-037).
  ///
  /// Индекс — номер **раздела парсера** (вызова [startSection]), а не итогового
  /// документа: структурное разбиение может дать из одного раздела несколько,
  /// и тогда изображение попадает в последний из них (содержательный).
  void addImageToSection(int sectionIndex, DocumentImage image) {
    if (sectionIndex < 0) return;
    (_sectionImages[sectionIndex] ??= <DocumentImage>[]).add(image);
  }

  /// Добавляет строку в текущий раздел (раздел начнётся автоматически).
  void addLine(String line) {
    _ensureCurrent();
    _lines.add(line);
  }

  /// Добавляет строки в текущий раздел.
  void addLines(Iterable<String> lines) {
    for (final String line in lines) {
      addLine(line);
    }
  }

  /// Собирает нормализованный документ.
  ///
  /// Бросает [ParserException] с кодом [ParserErrorCode.emptyText], если после
  /// нормализации не осталось текста.
  ParsedDocument build() {
    _flushCurrent();
    final StringBuffer buffer = StringBuffer();
    final List<ParsedSection> sections = <ParsedSection>[];
    final List<DocumentImage> images = <DocumentImage>[];
    for (var draftIndex = 0; draftIndex < _drafts.length; draftIndex++) {
      final _SectionDraft draft = _drafts[draftIndex];
      final List<StructuredSection> parts = _detectHeadings
          ? _structure.split(
              lines: draft.lines,
              title: draft.title,
              page: draft.page,
            )
          : <StructuredSection>[
              StructuredSection(
                lines: draft.lines,
                title: draft.title,
                page: draft.page,
              ),
            ];
      final List<DocumentImage> draftImages = <DocumentImage>[
        ...draft.images,
        ...?_sectionImages[draftIndex],
      ];
      var emittedForDraft = 0;
      for (final StructuredSection part in parts) {
        final String sectionText = normalizeDocumentText(part.lines.join('\n'));
        if (sectionText.isEmpty) continue;
        if (buffer.isNotEmpty) buffer.write('\n\n');
        final int start = buffer.length;
        buffer.write(sectionText);
        sections.add(
          ParsedSection(
            start: start,
            end: buffer.length,
            title: part.title,
            headingPath: part.headingPath,
            page: part.page,
          ),
        );
        emittedForDraft++;
      }
      if (emittedForDraft == 0) continue;
      final int sectionIndex = sections.length - 1;
      for (final DocumentImage image in draftImages) {
        images.add(image.withSectionIndex(sectionIndex));
      }
    }
    final String text = buffer.toString();
    if (text.isEmpty) {
      throw const ParserException(
        ParserErrorCode.emptyText,
        details: 'После извлечения и нормализации текст пуст',
      );
    }
    return ParsedDocument(
      format: format,
      fileName: fileName,
      text: text,
      sections: sections,
      metadata: metadata,
      images: images,
    );
  }

  void _ensureCurrent() {
    if (_hasCurrent) {
      return;
    }
    _hasCurrent = true;
    _title = null;
    _page = null;
    _lines = <String>[];
    _images = <DocumentImage>[];
  }

  void _flushCurrent() {
    if (_hasCurrent && _lines.isNotEmpty) {
      _drafts.add(
        _SectionDraft(
          title: _title,
          page: _page,
          lines: List<String>.unmodifiable(_lines),
          images: List<DocumentImage>.unmodifiable(_images),
        ),
      );
    }
    _lines = <String>[];
    _images = <DocumentImage>[];
  }
}

/// Накопленный раздел до нормализации.
class _SectionDraft {
  const _SectionDraft({
    required this.title,
    required this.page,
    required this.lines,
    required this.images,
  });

  final String? title;
  final int? page;
  final List<String> lines;
  final List<DocumentImage> images;
}
