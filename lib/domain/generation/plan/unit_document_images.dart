import 'package:tezo/domain/generation/document_image.dart';
import 'package:tezo/domain/generation/plan/unit.dart';
import 'package:tezo/domain/text/parsed_document.dart';

/// Максимум изображений документа на один смысловой юнит.
///
/// Каталог `<images>` — текст в запросе: десятки картинок одного файла
/// раздували бы промпт без пользы. Изображения сверх лимита остаются в
/// документе и не теряются — они просто не участвуют в этом прогоне.
const int kMaxDocumentImagesPerUnit = 12;

/// Сколько изображений **другого** документа можно добавить к юниту.
const int kMaxCrossDocumentImagesPerUnit = 4;

/// Минимальное пересечение значимых слов, при котором изображение другого
/// документа считается связанным с юнитом.
const int kMinCrossDocumentImageOverlap = 2;

/// Изображения документов по юнитам (GH-04).
///
/// Собственные изображения файла юнита идут первыми (порядок документа);
/// при известных страницах они фильтруются диапазоном страниц юнита.
/// Изображения **других** файлов добавляются только при смысловой связи:
/// пересечение значимых слов подписи/контекста с текстом юнита не меньше
/// [kMinCrossDocumentImageOverlap]. Это и есть кросс-документный сценарий
/// «текст из А, схемы из Б» — без угадывания и без ручной разметки.
Map<String, List<DocumentImage>> unitDocumentImages({
  required List<Unit> units,
  required List<DocumentImage> images,
  Map<String, ParsedDocument> documents = const <String, ParsedDocument>{},
  int maxPerUnit = kMaxDocumentImagesPerUnit,
  int maxCrossDocument = kMaxCrossDocumentImagesPerUnit,
}) {
  final Map<String, List<DocumentImage>> result =
      <String, List<DocumentImage>>{};
  if (units.isEmpty) return result;
  if (images.isEmpty) {
    for (final Unit unit in units) {
      result[unit.id] = const <DocumentImage>[];
    }
    return result;
  }
  final Map<String, List<DocumentImage>> byFile =
      <String, List<DocumentImage>>{};
  for (final DocumentImage image in images) {
    byFile.putIfAbsent(image.fileName, () => <DocumentImage>[]).add(image);
  }
  for (final List<DocumentImage> fileImages in byFile.values) {
    fileImages.sort((DocumentImage a, DocumentImage b) {
      final int byOrder = a.order.compareTo(b.order);
      if (byOrder != 0) return byOrder;
      return (a.page ?? 0).compareTo(b.page ?? 0);
    });
  }

  for (final Unit unit in units) {
    final List<DocumentImage> own = _ownImagesOf(
      unit,
      byFile,
      documents[unit.fileName],
    );
    final List<DocumentImage> cross = _crossDocumentImagesOf(
      unit,
      byFile,
      limit: maxCrossDocument,
    );
    final List<DocumentImage> merged = <DocumentImage>[
      ...own.take(maxPerUnit),
      ...cross,
    ];
    result[unit.id] = List<DocumentImage>.unmodifiable(merged.take(maxPerUnit));
  }
  return result;
}

List<DocumentImage> _ownImagesOf(
  Unit unit,
  Map<String, List<DocumentImage>> byFile,
  ParsedDocument? document,
) {
  final List<DocumentImage> all =
      (document?.images ?? const <DocumentImage>[]).isNotEmpty
      ? document!.images
      : byFile[unit.fileName] ?? const <DocumentImage>[];
  if (all.isEmpty) return const <DocumentImage>[];
  // Привязка по разделу документа точнее страницы: у DOCX/PPTX/ODT страниц
  // нет, а `sectionIndex` есть у каждого изображения. Юнит и раздел
  // пересекаются по смещениям в тексте документа.
  final List<DocumentImage> bySection = _imagesInSections(all, document, unit);
  if (bySection.isNotEmpty) return bySection;
  final int? from = unit.pageFrom;
  final int? to = unit.pageTo;
  if (from == null || to == null) return all;
  final List<DocumentImage> filtered = <DocumentImage>[
    for (final DocumentImage image in all)
      if (image.page == null || (image.page! >= from && image.page! <= to))
        image,
  ];
  // Страницы юнита известны, но ни одно изображение не совпало по странице:
  // не оставляем юнит без собственных картинок (раздел мог быть собран из
  // нескольких страниц, а изображение привязано к странице заголовка).
  return filtered.isEmpty ? all : filtered;
}

List<DocumentImage> _imagesInSections(
  List<DocumentImage> images,
  ParsedDocument? document,
  Unit unit,
) {
  if (document == null || document.sections.isEmpty) {
    return const <DocumentImage>[];
  }
  final List<DocumentImage> matched = <DocumentImage>[
    for (final DocumentImage image in images)
      if (image.sectionIndex >= 0 &&
          image.sectionIndex < document.sections.length)
        if (_overlaps(
          document.sections[image.sectionIndex],
          unit.charStart,
          unit.charEnd,
        ))
          image,
  ];
  if (matched.isEmpty) return const <DocumentImage>[];
  matched.sort(
    (DocumentImage a, DocumentImage b) => a.order.compareTo(b.order),
  );
  return List<DocumentImage>.unmodifiable(matched);
}

bool _overlaps(ParsedSection section, int start, int end) =>
    section.end > start && section.start < end;

List<DocumentImage> _crossDocumentImagesOf(
  Unit unit,
  Map<String, List<DocumentImage>> byFile, {
  required int limit,
}) {
  if (limit <= 0) return const <DocumentImage>[];
  final Set<String> unitTerms = _terms(unit.text);
  if (unitTerms.isEmpty) return const <DocumentImage>[];
  final List<({DocumentImage image, int overlap, int order})> candidates =
      <({DocumentImage image, int overlap, int order})>[];
  for (final MapEntry<String, List<DocumentImage>> entry in byFile.entries) {
    if (entry.key == unit.fileName) continue;
    for (final DocumentImage image in entry.value) {
      final Set<String> imageTerms = _terms(
        '${image.caption ?? ''} ${image.context ?? ''}',
      );
      if (imageTerms.isEmpty) continue;
      var overlap = 0;
      for (final String term in imageTerms) {
        if (unitTerms.contains(term)) overlap++;
      }
      if (overlap >= kMinCrossDocumentImageOverlap) {
        candidates.add((image: image, overlap: overlap, order: image.order));
      }
    }
  }
  candidates.sort((
    ({DocumentImage image, int overlap, int order}) left,
    ({DocumentImage image, int overlap, int order}) right,
  ) {
    final int byOverlap = right.overlap.compareTo(left.overlap);
    if (byOverlap != 0) return byOverlap;
    return left.order.compareTo(right.order);
  });
  return List<DocumentImage>.unmodifiable(<DocumentImage>[
    for (final ({DocumentImage image, int overlap, int order}) candidate
        in candidates.take(limit))
      candidate.image,
  ]);
}

final RegExp _word = RegExp(r'[a-zа-яё0-9]+', unicode: true);

/// Значимые слова текста: строчные, длина ≥ 4, без служебных.
Set<String> _terms(String text) {
  final Set<String> terms = <String>{};
  for (final RegExpMatch match in _word.allMatches(text.toLowerCase())) {
    final String word = match.group(0)!;
    if (word.length < 4) continue;
    if (_stopWords.contains(word)) continue;
    terms.add(word);
  }
  return terms;
}

const Set<String> _stopWords = <String>{
  'этот',
  'этого',
  'этой',
  'этом',
  'который',
  'которая',
  'которые',
  'которых',
  'также',
  'более',
  'менее',
  'только',
  'можно',
  'нужно',
  'будет',
  'были',
  'было',
  'если',
  'при',
  'для',
  'или',
  'как',
  'что',
  'чем',
  'рис',
  'рисунок',
  'схема',
  'изображение',
  'формула',
  'таблица',
  'страница',
  'работы',
  'работа',
  'это',
  'над',
  'под',
  'без',
  'все',
  'всех',
};
