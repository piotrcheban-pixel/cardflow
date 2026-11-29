/// Строгое ограничение материала пожеланиями пользователя (`<wishes>`).
///
/// Владелец просил «Только Работа №5», а приложение строило карточки по всему
/// журналу: пожелания уходили модели как мягкий текст, и модель их игнорировала
/// (факт прогона 29.11.2026 — 7 карточек по работе №5 из 44). Поэтому
/// ограничение разбирается **детерминированно** и применяется к материалу до
/// планирования: модель физически не видит разделов вне ограничения.
///
/// Модуль чистый (без Flutter и сети) и работает по нормализованным токенам:
/// регистр и `ё` не важны, структурные слова («работа», «раздел», «глава»,
/// «часть») отличаются от числа/названия, а тематическое ограничение
/// («только про трансформаторы») сопоставляется по префиксам слов.
library;

import 'package:cardflow/domain/generation/document_image.dart';
import 'package:cardflow/domain/text/parsed_document.dart';

/// Что именно ограничивают пожелания.
enum WishesScopeKind {
  /// Ограничения нет: материал идёт целиком.
  none,

  /// Работа/лабораторная («только по работе №5», «только ЛР 4»).
  work,

  /// Раздел/глава/часть («только раздел 3», «только глава «Кинематика»»).
  section,

  /// Тема/понятие («только про трансформаторы»).
  topic,
}

/// Разобранное ограничение из `<wishes>`.
class WishesScope {
  const WishesScope._({
    required this.kind,
    this.phrase,
    this.numbers = const <int>{},
    this.stems = const <String>{},
  });

  /// Ограничения нет.
  static const WishesScope none = WishesScope._(kind: WishesScopeKind.none);

  /// Вид ограничения.
  final WishesScopeKind kind;

  /// Исходная фраза ограничения (для диагностики; в UI не показывается).
  final String? phrase;

  /// Номера работ/разделов из ограничения.
  final Set<int> numbers;

  /// Префиксы значимых слов для тематического ограничения.
  final Set<String> stems;

  /// true — пожелания ограничивают материал.
  bool get isActive => kind != WishesScopeKind.none;

  /// true — ограничение по номеру (работа/раздел), а не по теме.
  bool get isNumeric => numbers.isNotEmpty;

  /// Совпадает ли раздел материала с ограничением.
  ///
  /// Проверяются и заголовок, и текст: у PDF разделы без заголовков, поэтому
  /// ограничение ищется в тексте («Лабораторная работа № 5»).
  bool matchesSection({String? title, required String text}) {
    if (!isActive) return true;
    final List<String> titleTokens = _tokens(title ?? '');
    final List<String> textTokens = _tokens(text);
    switch (kind) {
      case WishesScopeKind.none:
        return true;
      case WishesScopeKind.work:
        for (final int number in numbers) {
          if (_hasMarker(titleTokens, _isWorkWord, number)) return true;
          if (_hasMarker(textTokens, _isWorkWord, number)) return true;
        }
        return _matchesStems(titleTokens, textTokens);
      case WishesScopeKind.section:
        for (final int number in numbers) {
          if (_hasMarker(titleTokens, _isSectionWord, number)) return true;
          if (_hasMarker(textTokens, _isSectionWord, number)) return true;
          // Раздел может быть озаглавлен просто номером: «3. Кинематика».
          if (titleTokens.contains('$number')) return true;
        }
        return _matchesStems(titleTokens, textTokens);
      case WishesScopeKind.topic:
        return _matchesStems(titleTokens, textTokens);
    }
  }

  /// Совпадает ли произвольный текст (фрагмент материала) с ограничением.
  bool matchesText(String text) => matchesSection(title: null, text: text);

  /// Первый номер работы, найденный в тексте раздела; `null` — маркера нет.
  ///
  /// Маркер — структурное слово и число рядом: «Работа №5», «ЛР 4»,
  /// «Лабораторная работа № 5». Число без такого слова (5 Ом) маркером не
  /// считается.
  static int? workMarker(String text) =>
      _markerNumber(_tokens(text), _isWorkWord);

  /// Первый номер раздела/главы, найденный в тексте; `null` — маркера нет.
  static int? sectionMarker(String? title, String text) =>
      _markerNumber(_tokens(title ?? ''), _isSectionWord) ??
      _markerNumber(_tokens(text), _isSectionWord);

  bool _matchesStems(List<String> titleTokens, List<String> textTokens) {
    if (stems.isEmpty) return false;
    for (final String stem in stems) {
      final bool inTitle = titleTokens.any(
        (String token) => token.startsWith(stem),
      );
      final bool inText = textTokens.any(
        (String token) => token.startsWith(stem),
      );
      if (!inTitle && !inText) return false;
    }
    return true;
  }

  static bool _hasMarker(
    List<String> tokens,
    bool Function(String token) isStructural,
    int number,
  ) {
    for (var index = 0; index + 1 < tokens.length; index++) {
      if (!isStructural(tokens[index])) continue;
      if (tokens[index + 1] == '$number') return true;
    }
    return false;
  }

  static int? _markerNumber(
    List<String> tokens,
    bool Function(String token) isStructural,
  ) {
    for (var index = 0; index + 1 < tokens.length; index++) {
      if (!isStructural(tokens[index])) continue;
      final int? number = int.tryParse(tokens[index + 1]);
      if (number != null) return number;
    }
    return null;
  }

  @override
  String toString() =>
      'WishesScope(${kind.name}'
      '${numbers.isEmpty ? '' : ', номера $numbers'}'
      '${stems.isEmpty ? '' : ', основы $stems'})';
}

/// Разбирает `<wishes>` и выделяет ограничение материала.
///
/// Ограничением считается только явная просьба: «только», «исключительно»,
/// «лишь», «строго». Без них пожелания остаются свободным текстом для модели —
/// иначе «сделай 5 карточек» или «по работе №5 и по работе №6» молча сузили бы
/// материал.
WishesScope parseWishesScope(String? wishes) {
  final String text = _normalize(wishes ?? '');
  if (text.isEmpty) return WishesScope.none;
  final RegExp marker = RegExp(
    r'(?:^|\s)(?:только|исключительно|лишь|строго)(?:\s|$)',
  );
  final Match? match = marker.firstMatch(text);
  if (match == null) return WishesScope.none;
  String rest = text.substring(match.end).trim();
  if (rest.isEmpty) return WishesScope.none;
  // Берём только фразу ограничения: до точки/точки с запятой/новой строки.
  final RegExp phraseEnd = RegExp(r'[.;!?]|\n');
  final Match? end = phraseEnd.firstMatch(rest);
  if (end != null) rest = rest.substring(0, end.start).trim();
  if (rest.isEmpty) return WishesScope.none;

  final List<String> tokens = _split(rest);
  final Set<int> workNumbers = <int>{};
  final Set<int> sectionNumbers = <int>{};
  final List<String> restWords = <String>[];
  var hasWorkWord = false;
  var hasSectionWord = false;
  for (var index = 0; index < tokens.length; index++) {
    final String token = tokens[index];
    final bool structuralWork = _isWorkWord(token);
    final bool structuralSection = _isSectionWord(token);
    hasWorkWord = hasWorkWord || structuralWork;
    hasSectionWord = hasSectionWord || structuralSection;
    final int? next = index + 1 < tokens.length
        ? int.tryParse(tokens[index + 1])
        : null;
    if (structuralWork) {
      if (next != null) workNumbers.add(next);
      continue;
    }
    if (structuralSection) {
      if (next != null) sectionNumbers.add(next);
      continue;
    }
    if (int.tryParse(token) != null) {
      // Число без структурного слова (например, «только 50») — не ограничение.
      continue;
    }
    if (_stopWords.contains(token)) continue;
    if (token.length < 3) continue;
    restWords.add(token);
  }
  final Set<String> stems = <String>{};
  for (final String word in restWords) {
    final String stem = word.length <= 6 ? word : word.substring(0, 6);
    if (stem.length >= 4) stems.add(stem);
  }

  if (workNumbers.isNotEmpty) {
    return WishesScope._(
      kind: WishesScopeKind.work,
      phrase: rest,
      numbers: workNumbers,
      stems: stems,
    );
  }
  if (sectionNumbers.isNotEmpty) {
    return WishesScope._(
      kind: WishesScopeKind.section,
      phrase: rest,
      numbers: sectionNumbers,
      stems: stems,
    );
  }
  if (hasWorkWord || hasSectionWord) {
    // «только по работе с трансформаторами» — работа без номера: ищем тему.
    if (stems.isEmpty) return WishesScope.none;
    return WishesScope._(
      kind: WishesScopeKind.topic,
      phrase: rest,
      stems: stems,
    );
  }
  if (stems.isEmpty) return WishesScope.none;
  return WishesScope._(kind: WishesScopeKind.topic, phrase: rest, stems: stems);
}

/// Материал после применения ограничения.
class ScopedDocuments {
  /// Создаёт результат ограничения.
  ScopedDocuments({
    required List<ParsedDocument> documents,
    required this.scope,
    required this.matched,
    required this.sectionsKept,
    required this.sectionsTotal,
    this.documentsWithoutScope = 0,
  }) : documents = List<ParsedDocument>.unmodifiable(documents);

  /// Документы для планирования (ограниченные или исходные).
  final List<ParsedDocument> documents;

  /// Применённое ограничение.
  final WishesScope scope;

  /// true — в материале найден хотя бы один раздел по ограничению.
  final bool matched;

  /// Сколько разделов осталось.
  final int sectionsKept;

  /// Сколько разделов было.
  final int sectionsTotal;

  /// Сколько файлов не содержало ограничения (оставлены целиком).
  final int documentsWithoutScope;

  /// true — материал реально сужен ограничением.
  bool get applied => scope.isActive && matched;

  /// Человекочитаемая строка для диагностики (без текста материала).
  String diagnosticsLabel() =>
      'ограничение «${scope.phrase ?? ''}»: разделов '
      '$sectionsKept из $sectionsTotal'
      '${documentsWithoutScope > 0 ? ', файлов вне ограничения: '
                '$documentsWithoutScope' : ''}';
}

/// Сужает материал до разделов, указанных в пожеланиях.
///
/// Правила (детерминированные, без модели):
/// - ограничение по работе/разделу: блок начинается на разделе с маркером
///   «Работа №N»/«Раздел N» и продолжается до маркера **другой** работы —
///   страницы продолжения («протокол измерений») не теряются;
/// - тематическое ограничение: остаются разделы, в которых встречаются все
///   значимые слова ограничения (по префиксам);
/// - если совпадений нет, документ возвращается целиком: молча выбросить
///   материал нельзя, факт фиксируется в [ScopedDocuments.matched].
ScopedDocuments restrictDocumentsToWishesScope(
  List<ParsedDocument> documents,
  WishesScope scope,
) {
  final int total = documents.fold(
    0,
    (int sum, ParsedDocument doc) => sum + doc.sections.length,
  );
  if (!scope.isActive) {
    return ScopedDocuments(
      documents: documents,
      scope: scope,
      matched: false,
      sectionsKept: total,
      sectionsTotal: total,
    );
  }
  var matched = false;
  var kept = 0;
  var withoutScope = 0;
  final List<ParsedDocument> result = <ParsedDocument>[];
  for (final ParsedDocument document in documents) {
    final List<int>? keep = _sectionsToKeep(document, scope);
    if (keep == null) {
      withoutScope++;
      kept += document.sections.length;
      result.add(document);
      continue;
    }
    matched = true;
    final ParsedDocument? restricted = _withSections(document, keep);
    if (restricted == null) {
      withoutScope++;
      kept += document.sections.length;
      result.add(document);
      continue;
    }
    kept += restricted.sections.length;
    result.add(restricted);
  }
  if (!matched) {
    return ScopedDocuments(
      documents: documents,
      scope: scope,
      matched: false,
      sectionsKept: total,
      sectionsTotal: total,
      documentsWithoutScope: withoutScope,
    );
  }
  return ScopedDocuments(
    documents: result,
    scope: scope,
    matched: true,
    sectionsKept: kept,
    sectionsTotal: total,
    documentsWithoutScope: withoutScope,
  );
}

/// Индексы разделов, которые остаются; `null` — ограничение не найдено.
List<int>? _sectionsToKeep(ParsedDocument document, WishesScope scope) {
  final List<ParsedSection> sections = document.sections;
  final List<String> texts = <String>[
    for (final ParsedSection section in sections)
      document.text.substring(section.start, section.end),
  ];
  if (scope.isNumeric) {
    final bool Function(String token) structural =
        scope.kind == WishesScopeKind.work ? _isWorkWord : _isSectionWord;
    final List<int?> markers = <int?>[
      for (var index = 0; index < sections.length; index++)
        _markerFor(texts[index], structural),
    ];
    // Заголовки тоже дают маркер («Работа №5» в заголовке раздела).
    for (var index = 0; index < sections.length; index++) {
      if (markers[index] != null) continue;
      final String? title = sections[index].title;
      if (title == null) continue;
      markers[index] = _markerFor(title, structural);
    }
    if (markers.any((int? marker) => marker == null ? false : true)) {
      final List<int> keep = <int>[];
      var inside = false;
      for (var index = 0; index < sections.length; index++) {
        final int? marker = markers[index];
        if (marker != null) {
          inside = _inScope(marker, scope);
          if (inside) keep.add(index);
          continue;
        }
        if (inside) keep.add(index);
      }
      // Число без маркера (раздел озаглавлен просто номером) — запасной путь.
      if (keep.isEmpty) {
        for (var index = 0; index < sections.length; index++) {
          if (scope.matchesSection(
            title: sections[index].title,
            text: texts[index],
          )) {
            keep.add(index);
          }
        }
      }
      return keep.isEmpty ? null : keep;
    }
    final List<int> keep = <int>[
      for (var index = 0; index < sections.length; index++)
        if (scope.matchesSection(
          title: sections[index].title,
          text: texts[index],
        ))
          index,
    ];
    return keep.isEmpty ? null : keep;
  }
  final List<int> keep = <int>[
    for (var index = 0; index < sections.length; index++)
      if (scope.matchesSection(
        title: sections[index].title,
        text: texts[index],
      ))
        index,
  ];
  return keep.isEmpty ? null : keep;
}

bool _inScope(int marker, WishesScope scope) => scope.numbers.contains(marker);

int? _markerFor(String text, bool Function(String token) structural) {
  final List<String> tokens = _tokens(text);
  for (var index = 0; index + 1 < tokens.length; index++) {
    if (!structural(tokens[index])) continue;
    final int? number = int.tryParse(tokens[index + 1]);
    if (number != null) return number;
  }
  return null;
}

/// Пересобирает документ из выбранных разделов: новые границы, текст и
/// изображения своих разделов (индексы перенумеровываются).
ParsedDocument? _withSections(ParsedDocument document, List<int> keep) {
  final List<int> indices = keep.toSet().toList()..sort();
  final StringBuffer buffer = StringBuffer();
  final List<ParsedSection> sections = <ParsedSection>[];
  final Map<int, int> remap = <int, int>{};
  for (final int index in indices) {
    final ParsedSection section = document.sections[index];
    final String chunk = document.text
        .substring(section.start, section.end)
        .trim();
    if (chunk.isEmpty) continue;
    if (buffer.isNotEmpty) buffer.write('\n\n');
    final int start = buffer.length;
    buffer.write(chunk);
    remap[index] = sections.length;
    sections.add(
      ParsedSection(start: start, end: buffer.length, title: section.title),
    );
  }
  if (buffer.isEmpty || sections.isEmpty) return null;
  final List<DocumentImage> images = <DocumentImage>[
    for (final DocumentImage image in document.images)
      if (remap.containsKey(image.sectionIndex))
        image.withSectionIndex(remap[image.sectionIndex]!),
  ];
  try {
    return ParsedDocument(
      format: document.format,
      fileName: document.fileName,
      text: buffer.toString(),
      sections: sections,
      metadata: document.metadata,
      images: images,
    );
  } on ArgumentError {
    return null;
  }
}

bool _isWorkWord(String token) =>
    token == 'лр' || (token.startsWith('работ') && token.length > 4);

/// Структурное слово раздела.
///
/// «тема» — только точные словоформы: префикс `тем` ловил «температуру»,
/// «темп» и «темпоральный», и ограничение «только про температуру» молча
/// становилось неактивным.
bool _isSectionWord(String token) {
  if (token.startsWith('раздел') ||
      token.startsWith('глав') ||
      token.startsWith('част')) {
    return true;
  }
  return _sectionHeadForms.contains(token);
}

/// Словоформы «тема» (и только они считаются структурным словом раздела).
const Set<String> _sectionHeadForms = <String>{
  'тема',
  'теме',
  'тему',
  'темой',
  'темы',
  'темам',
  'темах',
  'темами',
};

/// Слова, которые не несут смысла ограничения.
const Set<String> _stopWords = <String>{
  'только',
  'исключительно',
  'лишь',
  'строго',
  'про',
  'по',
  'об',
  'о',
  'на',
  'в',
  'во',
  'из',
  'для',
  'и',
  'или',
  'с',
  'со',
  'мне',
  'нужно',
  'нужны',
  'надо',
  'сделай',
  'сделайте',
  'сделать',
  'создай',
  'создайте',
  'карточка',
  'карточки',
  'карточек',
  'карточку',
  'карточкам',
  'все',
  'весь',
  'остальное',
  'остальные',
  'остальных',
  'материал',
  'материалу',
  'материала',
  'материале',
  'текст',
  'тексту',
  'текста',
  'чтобы',
  'чтоб',
  'хочу',
  'пожалуйста',
  'этой',
  'это',
  'этот',
  'без',
  'не',
  'а',
  'но',
};

/// Нормализация: нижний регистр, `ё` → `е`, ё/й допустимы как есть.
String _normalize(String value) => value.toLowerCase().replaceAll('ё', 'е');

/// Токены без пунктуации; буквы и цифры разделяются («ЛР5» → «лр 5»).
List<String> _tokens(String value) => _split(value);

List<String> _split(String value) {
  final String spaced = _normalize(
    value,
  ).replaceAllMapped(RegExp(r'([а-яa-z])(\d)'), (Match m) => '${m[1]} ${m[2]}');
  final String digitsSpaced = spaced.replaceAllMapped(
    RegExp(r'(\d)([а-яa-z])'),
    (Match m) => '${m[1]} ${m[2]}',
  );
  return digitsSpaced
      .split(RegExp(r'[^а-яa-z0-9]+'))
      .where((String token) => token.isNotEmpty)
      .toList(growable: false);
}
