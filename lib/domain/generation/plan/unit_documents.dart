/// P1: документы только из выбранных юнитов.
///
/// `GenerationPlanBuilder` оценивает бюджет и строит фрагменты по
/// `ParsedDocument`. Если после LLM-выбора передать ему исходный документ
/// целиком, план снова будет считаться по 600k-тексту, хотя модель увидит
/// только выбранные юниты. Поэтому материал плана собирается из тех же
/// [Unit], которые прошли выбор: один документ на файл, секция на юнит.
///
/// Изображения исходных секций переносятся в новую секцию по пересечению
/// `unit.charStart..charEnd` (сами юниты изображений не несут).
library;

import 'package:cardflow/domain/generation/document_image.dart';
import 'package:cardflow/domain/generation/plan/unit.dart';
import 'package:cardflow/domain/text/parsed_document.dart';

/// Собирает документы для планировщика из [units].
///
/// [sourceDocuments] — исходные документы, из которых построены юниты: из них
/// берутся формат, метаданные и изображения. Порядок файлов — порядок
/// [sourceDocuments], внутри файла — порядок [units].
///
/// Бросает [ArgumentError], если юнит ссылается на файл, которого нет в
/// [sourceDocuments]: это ошибка проводки, а не пользовательский сценарий.
List<ParsedDocument> documentsFromUnits({
  required List<Unit> units,
  required List<ParsedDocument> sourceDocuments,
}) {
  if (units.isEmpty) return const <ParsedDocument>[];
  final Map<String, List<Unit>> byFile = <String, List<Unit>>{};
  for (final Unit unit in units) {
    (byFile[unit.fileId] ??= <Unit>[]).add(unit);
  }

  final List<ParsedDocument> documents = <ParsedDocument>[];
  final Set<String> usedFiles = <String>{};
  for (final ParsedDocument source in sourceDocuments) {
    final List<Unit>? selected = byFile[source.fileName];
    if (selected == null || selected.isEmpty) continue;
    usedFiles.add(source.fileName);
    documents.add(_documentOf(source, selected));
  }
  for (final String fileId in byFile.keys) {
    if (!usedFiles.contains(fileId)) {
      throw ArgumentError.value(
        fileId,
        'units',
        'Юнит ссылается на файл, которого нет среди исходных документов',
      );
    }
  }
  return List<ParsedDocument>.unmodifiable(documents);
}

/// Документ одного файла из выбранных юнитов.
ParsedDocument _documentOf(ParsedDocument source, List<Unit> units) {
  final StringBuffer buffer = StringBuffer();
  final List<ParsedSection> sections = <ParsedSection>[];
  final List<DocumentImage> images = <DocumentImage>[];
  final Set<int> imageIndices = <int>{};

  for (final Unit unit in units) {
    if (buffer.isNotEmpty) buffer.write('\n\n');
    final int start = buffer.length;
    buffer.write(unit.text);
    final int end = buffer.length;
    final int sectionIndex = sections.length;
    sections.add(
      ParsedSection(
        start: start,
        end: end,
        title: unit.title,
        headingPath: unit.headingPath,
        page: unit.pageFrom,
      ),
    );
    // Изображение относится к юниту, если его исходная секция пересекается
    // с диапазоном символов юнита. Юнит может быть подмножеством секции.
    for (var index = 0; index < source.images.length; index++) {
      if (!imageIndices.add(index)) continue;
      final DocumentImage image = source.images[index];
      if (image.sectionIndex < 0 ||
          image.sectionIndex >= source.sections.length) {
        imageIndices.remove(index);
        continue;
      }
      final ParsedSection section = source.sections[image.sectionIndex];
      if (section.start >= unit.charEnd || section.end <= unit.charStart) {
        imageIndices.remove(index);
        continue;
      }
      images.add(image.withSectionIndex(sectionIndex));
    }
  }

  return ParsedDocument(
    format: source.format,
    fileName: source.fileName,
    text: buffer.toString(),
    sections: sections,
    metadata: source.metadata,
    images: images,
  );
}
