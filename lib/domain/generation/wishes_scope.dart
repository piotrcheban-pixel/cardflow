/// Строгое ограничение материала пожеланиями пользователя (`<wishes>`).
///
/// Владелец просил «Только Работа №5», а приложение строило карточки по всему
/// журналу: пожелания уходили модели как мягкий текст, и модель их игнорировала
/// (факт прогона 29.11.2026 — 7 карточек по работе №5 из 44). Поэтому
/// ограничение разбирается **детерминированно** и применяется к материалу до
/// планирования: модель физически не видит разделов вне ограничения.
///
/// Итерация «Качество карточек и изображения» добавила два уточнения:
/// * границы работы определяются по **заголовкам** (`DocumentHeading`), а не по
///   любому упоминанию числа рядом со словом «работа»: строка «Вопросы к работе
///   1» больше не обрывает работу №5 за две страницы до конца (факт: в реальной
///   методичке страницы 55–56 с вопросами выпадали из колоды);
/// * ограничение умеет страницы: «только страницы 25–40».
///
/// Модуль чистый (без Flutter и сети) и работает по нормализованным токенам:
/// регистр и `ё` не важны, структурные слова («работа», «раздел», «глава»,
/// «часть») отличаются от числа/названия, а тематическое ограничение
/// («только про трансформаторы») сопоставляется по префиксам слов.
library;

import 'package:cardflow/domain/generation/document_image.dart';
import 'package:cardflow/domain/text/document_structure.dart';
import 'package:cardflow/domain/text/parsed_document.dart';

/// Что именно ограничивают пожелания.
enum WishesScopeKind {
  /// Ограничения нет: материал идёт целиком.
  none,

  /// Работа/лабораторная («только по работе №5», «только ЛР 4»).
  work,

  /// Раздел/глава/часть («только раздел 3», «только глава «Кинематика»»).
  section,

  /// Диапазон страниц («только страницы 25–40», «только с. 12–18»).
  pages,

  /// Тема/понятие («только про трансформаторы»).
  topic,
}

/// Диапазон страниц ограничения (включительно).
class WishesPageRange {
  /// Создаёт диапазон.
  const WishesPageRange(this.from, this.to);

  /// Первая страница.
  final int from;

  /// Последняя страница.
  final int to;

  /// true — страница входит в диапазон.
  bool contains(int page) => page >= from && page <= to;

  @override
  String toString() => '$from–$to';
}

/// Разобранное ограничение из `<wishes>`.
class WishesScope {
  const WishesScope._({
    required this.kind,
    this.phrase,
    this.numbers = const <int>{},
    this.labels = const <String>{},
    this.pages = const <WishesPageRange>[],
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

  /// Метки разделов с точкой («2.1»): номер из одного числа сюда не входит.
  final Set<String> labels;

  /// Диапазоны страниц (пусто — ограничения по страницам нет).
  final List<WishesPageRange> pages;

  /// Префиксы значимых слов для тематического ограничения.
  final Set<String> stems;

  /// true — пожелания ограничивают материал.
  bool get isActive => kind != WishesScopeKind.none;

  /// true — ограничение по номеру (работа/раздел), а не по теме.
  bool get isNumeric => numbers.isNotEmpty || labels.isNotEmpty;

  /// true — есть ограничение по страницам.
  bool get hasPageRange => pages.isNotEmpty;

  /// true — страница [page] входит хотя бы в один диапазон.
  bool matchesPage(int? page) {
    if (!hasPageRange) return true;
    if (page == null) return false;
    return pages.any((WishesPageRange range) => range.contains(page));
  }

  /// Совпадает ли раздел материала с ограничением.
  ///
  /// Проверяются заголовок, путь заголовков и текст: у PDF разделы без стилей,
  /// поэтому ограничение ищется и в заголовках, найденных из текста
  /// (`DocumentStructureTracker`), и в самих строках-заголовках.
  bool matchesSection({
    String? title,
    required String text,
    List<String> headingPath = const <String>[],
  }) {
    if (!isActive) return true;
    final List<String> titleTokens = <String>[
      ..._tokens(title ?? ''),
      for (final String heading in headingPath) ..._tokens(heading),
    ];
    // Для работы/раздела берутся только строки-заголовки: упоминание «в работе
    // №5» внутри абзаца не делает раздел работой №5. Теме же нужен весь текст:
    // «Опыт холостого хода трансформатора» — обычная строка, не заголовок.
    final List<String> headingTokens = kind == WishesScopeKind.topic
        ? _tokens(text)
        : _headingTokensOf(text);
    switch (kind) {
      case WishesScopeKind.none:
        return true;
      case WishesScopeKind.pages:
        // Страницы проверяются по `page` раздела, а не по тексту.
        return true;
      case WishesScopeKind.work:
        for (final int number in numbers) {
          if (_hasMarker(titleTokens, _isWorkWord, '$number')) return true;
          if (_hasMarker(headingTokens, _isWorkWord, '$number')) return true;
        }
        return _matchesStems(titleTokens, headingTokens);
      case WishesScopeKind.section:
        for (final int number in numbers) {
          if (_hasMarker(titleTokens, _isSectionWord, '$number')) return true;
          if (_hasMarker(headingTokens, _isSectionWord, '$number')) return true;
          // Пользователь часто говорит «раздел 5», имея в виду работу №5
          // (закреплено тестом на реальном DOCX): маркер работы с тем же
          // номером считается совпадением.
          if (_hasMarker(titleTokens, _isWorkWord, '$number')) return true;
          if (_hasMarker(headingTokens, _isWorkWord, '$number')) return true;
          // Раздел может быть озаглавлен просто номером: «3. Кинематика».
          if (_startsWithNumber(titleTokens, '$number')) return true;
        }
        for (final String label in labels) {
          if (_hasLabel(titleTokens, label)) return true;
          if (_hasLabel(headingTokens, label)) return true;
        }
        return _matchesStems(titleTokens, headingTokens);
      case WishesScopeKind.topic:
        return _matchesStems(titleTokens, headingTokens);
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
    String number,
  ) {
    for (var index = 0; index + 1 < tokens.length; index++) {
      if (!isStructural(tokens[index])) continue;
      if (tokens[index + 1] == number) return true;
    }
    return false;
  }

  /// Номер стоит первым токеном заголовка: «3. Кинематика», «2.1 Цепи».
  static bool _startsWithNumber(List<String> tokens, String number) =>
      tokens.isNotEmpty && tokens.first == number;

  /// Метка с точкой («2.1») встречается в токенах как последовательность.
  static bool _hasLabel(List<String> tokens, String label) {
    final List<String> parts = label.split('.');
    if (parts.isEmpty) return false;
    for (var index = 0; index + parts.length <= tokens.length; index++) {
      var matches = true;
      for (var offset = 0; offset < parts.length; offset++) {
        if (tokens[index + offset] != parts[offset]) {
          matches = false;
          break;
        }
      }
      if (matches) return true;
    }
    return false;
  }

  /// Токены строк-заголовков раздела (обычный текст не считается маркером).
  static List<String> _headingTokensOf(String text) {
    final List<String> tokens = <String>[];
    for (final String line in text.split('\n')) {
      final DocumentHeading heading = detectDocumentHeading(line);
      if (heading.kind == DocumentHeadingKind.none) continue;
      tokens.addAll(_tokens(heading.text));
    }
    return tokens;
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
      '${labels.isEmpty ? '' : ', метки $labels'}'
      '${pages.isEmpty ? '' : ', страницы $pages'}'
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
  // Точка перед числом — сокращение («стр. 12–18»), а не конец фразы.
  final RegExp phraseEnd = RegExp(r'[;!?]|\n|\.(?!\s*\d)');
  final Match? end = phraseEnd.firstMatch(rest);
  if (end != null) rest = rest.substring(0, end.start).trim();
  if (rest.isEmpty) return WishesScope.none;

  // Диапазон страниц вынимается до токенизации: иначе числа диапазона стали бы
  // номерами работы/раздела. «Только страницы 25–40» → kind pages.
  final List<WishesPageRange> pages = <WishesPageRange>[];
  rest = rest.replaceAllMapped(_pageRangePattern, (Match match) {
    final int? from = int.tryParse(match.group(1)!);
    final int? to = int.tryParse(match.group(2) ?? match.group(1)!);
    if (from == null || to == null || from <= 0 || to < from) return ' ';
    pages.add(WishesPageRange(from, to));
    return ' ';
  }).trim();
  if (rest.isEmpty && pages.isEmpty) return WishesScope.none;
  final bool pagesOnly = rest.replaceAll(_pageOnlyWords, ' ').trim().isEmpty;

  final List<String> tokens = _split(rest);
  final Set<int> workNumbers = <int>{};
  final Set<int> sectionNumbers = <int>{};
  // «§ 76» — знак параграфа не доживает до токенов (`_split` оставляет только
  // буквы и цифры), а в русских учебниках это основной маркер раздела.
  for (final Match match in RegExp(r'§\s*(\d{1,3})').allMatches(rest)) {
    final int? number = int.tryParse(match.group(1)!);
    if (number != null) sectionNumbers.add(number);
  }
  final Set<String> sectionLabels = <String>{};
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
      if (next != null) {
        sectionNumbers.add(next);
        // «раздел 2.1»: номер с точкой запоминается меткой целиком.
        if (index + 2 < tokens.length &&
            RegExp(r'^\d{1,3}$').hasMatch(tokens[index + 2])) {
          sectionLabels.add('${tokens[index + 1]}.${tokens[index + 2]}');
        }
      }
      continue;
    }
    if (int.tryParse(token) != null) {
      // Число без структурного слова (например, «только 50») — не ограничение.
      continue;
    }
    if (_stopWords.contains(token)) continue;
    if (_isPageWord(token)) continue;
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
      pages: pages,
      stems: stems,
    );
  }
  if (sectionNumbers.isNotEmpty || sectionLabels.isNotEmpty) {
    return WishesScope._(
      kind: WishesScopeKind.section,
      phrase: rest,
      numbers: sectionNumbers,
      labels: sectionLabels,
      pages: pages,
      stems: stems,
    );
  }
  if (pages.isNotEmpty && pagesOnly) {
    return WishesScope._(
      kind: WishesScopeKind.pages,
      phrase: rest,
      pages: pages,
      stems: stems,
    );
  }
  if (hasWorkWord || hasSectionWord) {
    // «только по работе с трансформаторами» — работа без номера: ищем тему.
    if (stems.isEmpty) return WishesScope.none;
    return WishesScope._(
      kind: WishesScopeKind.topic,
      phrase: rest,
      pages: pages,
      stems: stems,
    );
  }
  if (stems.isEmpty) return WishesScope.none;
  return WishesScope._(
    kind: WishesScopeKind.topic,
    phrase: rest,
    pages: pages,
    stems: stems,
  );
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
///
/// Границы работы определяются по **заголовкам** (`DocumentHeading`), а не по
/// любому упоминанию числа рядом со словом «работа»: «Вопросы к работе 1» в
/// конце работы №5 больше не выглядит началом другой работы. Если диапазон
/// страниц задан вместе с работой/разделом/темой, он действует как фильтр.
List<int>? _sectionsToKeep(ParsedDocument document, WishesScope scope) {
  final List<ParsedSection> sections = document.sections;
  final List<String> texts = <String>[
    for (final ParsedSection section in sections)
      document.text.substring(section.start, section.end),
  ];
  bool pageAllowed(int index) {
    if (!scope.hasPageRange) return true;
    return scope.matchesPage(sections[index].page);
  }

  if (scope.isNumeric) {
    final bool work = scope.kind == WishesScopeKind.work;
    final List<String?> markers = <String?>[
      for (var index = 0; index < sections.length; index++)
        _structuralMarker(
          section: sections[index],
          text: texts[index],
          work: work,
        ),
    ];
    if (markers.any((String? marker) => marker != null)) {
      final List<int> keep = <int>[];
      var inside = false;
      for (var index = 0; index < sections.length; index++) {
        final String? marker = markers[index];
        if (marker != null) {
          inside = _inScope(marker, scope);
          if (inside && pageAllowed(index)) keep.add(index);
          continue;
        }
        if (inside && pageAllowed(index)) keep.add(index);
      }
      return keep.isEmpty ? null : keep;
    }
    if (work) {
      // Работы без номеров (озаглавленные цитатой) нумеруются по порядку:
      // реальная методичка потеряла строки «Лабораторная работа №N», и
      // «только работа №5» иначе снова не сузит материал (P1.1).
      final List<int>? byOrdinal = _worksByOrdinal(
        sections,
        scope,
        pageAllowed: pageAllowed,
      );
      if (byOrdinal != null) return byOrdinal.isEmpty ? null : byOrdinal;
    }
    final List<int> keep = <int>[
      for (var index = 0; index < sections.length; index++)
        if (pageAllowed(index) &&
            scope.matchesSection(
              title: sections[index].title,
              text: texts[index],
              headingPath: sections[index].headingPath,
            ))
          index,
    ];
    return keep.isEmpty ? null : keep;
  }
  final List<int> keep = <int>[
    for (var index = 0; index < sections.length; index++)
      if (pageAllowed(index) &&
          scope.matchesSection(
            title: sections[index].title,
            text: texts[index],
            headingPath: sections[index].headingPath,
          ))
        index,
  ];
  return keep.isEmpty ? null : keep;
}

/// Работы без номеров нумеруются по порядку следования.
///
/// Условие применения: ни один раздел документа не несёт маркера работы
/// (иначе номер берётся из заголовка) и **каждый** раздел озаглавлен. Тогда
/// «работа №5» — пятый озаглавленный раздел (реальная методичка озаглавливает
/// работы цитатой и теряет строку «Лабораторная работа №N»). Если разделы без
/// заголовков, правило не применяется: `null` — дальше работает прежнее
/// совпадение по тексту, а не догадка о номере.
///
/// Номер за пределами числа работ совпадений не даёт (`keep` пуст → не найдено).
List<int>? _worksByOrdinal(
  List<ParsedSection> sections,
  WishesScope scope, {
  required bool Function(int index) pageAllowed,
}) {
  if (sections.isEmpty) return null;
  for (final ParsedSection section in sections) {
    if (section.title == null || section.title!.trim().isEmpty) return null;
  }
  final List<int> keep = <int>[];
  for (var index = 0; index < sections.length; index++) {
    final int number = index + 1;
    final bool matches =
        scope.numbers.contains(number) || scope.labels.contains('$number');
    if (!matches) continue;
    if (pageAllowed(index)) keep.add(index);
  }
  return keep;
}

bool _inScope(String marker, WishesScope scope) {
  if (scope.numbers.any((int number) => '$number' == marker)) return true;
  if (scope.labels.contains(marker)) return true;
  // «раздел 2.1»: подраздел может быть озаглавлен «2.1.3 …» — префикс метки.
  return scope.labels.any((String label) => marker.startsWith('$label.'));
}

/// Номер из заголовков раздела: сначала `title`/`headingPath`, затем строки
/// самого текста, но только если они распознаются как заголовки.
String? _structuralMarker({
  required ParsedSection section,
  required String text,
  required bool work,
}) {
  for (final String candidate in <String>[
    if (section.title != null) section.title!,
    ...section.headingPath,
  ]) {
    final String? marker = _markerOfHeading(candidate, work: work);
    if (marker != null) return marker;
  }
  for (final String line in text.split('\n')) {
    final String? marker = _markerOfHeading(line, work: work);
    if (marker != null) return marker;
  }
  return null;
}

/// Номер из одной строки, если строка — заголовок нужного уровня.
String? _markerOfHeading(String line, {required bool work}) {
  final DocumentHeading heading = detectDocumentHeading(line);
  if (work) {
    return heading.kind == DocumentHeadingKind.work ? heading.number : null;
  }
  return switch (heading.kind) {
    DocumentHeadingKind.chapter ||
    DocumentHeadingKind.section => heading.number,
    DocumentHeadingKind.work ||
    DocumentHeadingKind.subheading ||
    DocumentHeadingKind.none => null,
  };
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
      ParsedSection(
        start: start,
        end: buffer.length,
        title: section.title,
        headingPath: section.headingPath,
        page: section.page,
      ),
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

/// Диапазон страниц в пожеланиях: «страницы 25–40», «со страницы 45 по 50»,
/// «стр. 12-18».
final RegExp _pageRangePattern = RegExp(
  r'(?:со?\s+)?(?:страниц\p{L}*|стр\.?)\s*(?:с|со|от|по)?\s*'
  r'(\d{1,4})(?:\s*(?:[-–—]|по|до)\s*(\d{1,4}))?',
  caseSensitive: false,
  unicode: true,
);

/// Слова, которые остаются от фразы «только страницы 25–40» после вынимания
/// диапазона: если больше ничего нет — ограничение чисто постраничное.
final RegExp _pageOnlyWords = RegExp(
  r'(?:страниц\p{L}*|стр\.?|со?|по|от|до|и|только|исключительно|лишь|строго|'
  r'материал\p{L}*|нужн\p{L}*|сдела\p{L}*|созда\p{L}*|карточ\p{L}*)',
  caseSensitive: false,
  unicode: true,
);

/// Слово-маркер страниц («страницы», «страницах», «стр.»).
bool _isPageWord(String token) => token.startsWith('страниц') || token == 'стр';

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
