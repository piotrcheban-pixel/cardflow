/// Структура документа: заголовки, границы разделов и принадлежность страниц.
///
/// Зачем отдельный модуль (итерация «Качество карточек и изображения»). До него
/// структуру задавал только парсер формата: DOCX/ODT брали стили заголовков, а
/// PDF отдавал **по разделу на страницу** и вообще без заголовков. На реальной
/// методичке (56 страниц, 55 «разделов», ни одного `title`) модель получала
/// `## [s1]` без названия: она не видела ни границ лабораторной работы, ни
/// того, к какой работе относится страница продолжения. Отсюда два класса
/// ошибок из задачи: «в колоду попали другие работы» и «вопросы о странице и
/// номере работы в журнале».
///
/// Модуль чистый (без Flutter, сети и файлов) и **универсальный**: правила
/// работают по строкам текста, поэтому одинаково годятся для PDF, TXT, MD, RTF,
/// PPTX и любого будущего парсера, который не умеет отдавать заголовки.
///
/// Правила намеренно консервативные: структурным считается только то, что
/// нельзя спутать с обычным абзацем — «Лабораторная работа № 5», «Глава 3»,
/// «2.1 Название», markdown-заголовок `##`. Нумерованные пункты инструкций
/// («1. Включите стенд») остаются подзаголовками и раздел не рвут.
library;

/// Вид заголовка (уровень структуры).
enum DocumentHeadingKind {
  /// Не заголовок.
  none,

  /// Работа («Лабораторная работа № 5», «Работа №2», «ЛР 4», «§ 5»).
  work,

  /// Глава/раздел/часть («Глава 3», «Раздел 2», «Часть II»).
  chapter,

  /// Подраздел с многоуровневым номером («2.1», «3.2.1») или markdown `###`.
  section,

  /// Подзаголовок без номера («Цель работы», «Выводы», `ВЫВОДЫ`) — раздел не
  /// рвёт, но помогает понять, где мы находимся.
  subheading,
}

/// Разобранный заголовок строки.
class DocumentHeading {
  /// Создаёт заголовок.
  const DocumentHeading({required this.kind, required this.text, this.number});

  /// Не заголовок.
  static const DocumentHeading none = DocumentHeading(
    kind: DocumentHeadingKind.none,
    text: '',
  );

  /// Вид заголовка.
  final DocumentHeadingKind kind;

  /// Текст строки без хвостовых пробелов.
  final String text;

  /// Номер из заголовка («5», «2.1») без слова-маркера; `null` — номера нет.
  final String? number;

  /// true — заголовок открывает новый раздел (работа/глава/подраздел).
  bool get startsSection => switch (kind) {
    DocumentHeadingKind.work ||
    DocumentHeadingKind.chapter ||
    DocumentHeadingKind.section => true,
    DocumentHeadingKind.none || DocumentHeadingKind.subheading => false,
  };

  /// true — заголовок уровня работы (лабораторная/практическая работа).
  bool get isWork => kind == DocumentHeadingKind.work;

  @override
  String toString() => 'DocumentHeading(${kind.name}: $text)';
}

/// Маркер работы в заголовке: `(\d+)` из «Лабораторная работа № 5».
final RegExp _workPattern = RegExp(
  r'^[^\p{L}\d]{0,6}(?:лабораторн\p{L}*\s+(?:работ\p{L}*|раб\.?)|'
  r'лаб\.?\s*работ\p{L}*|лр|работ\p{L}*|практическ\p{L}*\s+работ\p{L}*)'
  r'\s*(?:№|N|No\.?)?\s*(\d{1,3})(?!\d)',
  caseSensitive: false,
  unicode: true,
);

/// Маркер главы/раздела: «Глава 3», «Раздел 2.1», «Часть II», «§ 4».
///
/// Итерация «Скептический прогон»: английские учебники размечают структуру
/// словами Chapter/Unit/Lesson/Section/Part/Module — без них 305-страничная
/// грамматика английского разбиралась в 304 безымянных раздела.
final RegExp _chapterPattern = RegExp(
  r'^[^\p{L}\d]{0,6}(?:глав\p{L}*|раздел\p{L}*|част\p{L}*|параграф\p{L}*|§|'
  r'chapter|unit|lesson|section|part|module|topic)'
  r'\s*(?:№|No\.?|N)?\s*([0-9IVXLC]{1,6}(?:\.\d{1,3})*)(?![\d])',
  caseSensitive: false,
  unicode: true,
);

/// Подраздел с многоуровневым номером: «2.1 Трёхфазные цепи».
final RegExp _sectionNumberPattern = RegExp(
  r'^\s*(\d{1,2}(?:\.\d{1,2})+)[.)]?\s+'
  r'(\p{Lu}[\p{L}\d\s,()«»\-–—/]{2,90})$',
  unicode: true,
);

/// Нумерованный подзаголовок одного уровня: «3. Кинематика» (раздел не рвёт).
final RegExp _numberedSubheading = RegExp(
  r'^\s*(\d{1,2})[.)]\s+(\p{Lu}[\p{L}\d\s,()«»\-–—/]{2,70})$',
  unicode: true,
);

/// Markdown-заголовок: `#`, `##`, `###`.
final RegExp _markdownHeading = RegExp(r'^\s{0,3}(#{1,6})\s+(\S.*)$');

/// Строка оглавления: «Unit 81. Название ……… 214» (точки-лидеры).
///
/// Итерация «Скептический прогон»: в учебнике английского строки оглавления
/// распознавались как главы, и «текущая глава» всего документа становилась
/// строкой из оглавления (с точками и номером страницы) — на 300 страниц.
final RegExp _tocLeaderDots = RegExp(r'[.…]{3,}');
final RegExp _pageNumberLine = RegExp(
  r'^\s*(?:[-–—]?\s*\d{1,4}\s*[-–—]?|(?:стр|с)\.[^\p{L}]{0,3}\d{1,4}'
  r'(?:\s*(?:из|/)\s*\d{1,4})?)\s*$',
  caseSensitive: false,
  unicode: true,
);

/// Максимальная длина строки, которую ещё можно считать заголовком.
const int _maxHeadingLength = 120;

/// Распознаёт заголовок в строке [line].
///
/// [markdown] — считать ли строки `# …` заголовками: это верно для `.md`, но в
/// `.txt` решётка может быть обычным символом.
///
/// Возвращает [DocumentHeading.none], если строка не похожа на заголовок:
/// длинная, с точкой в конце предложения, начинается с строчной буквы или
/// содержит больше двух строк-предложений.
DocumentHeading detectDocumentHeading(String line, {bool markdown = false}) {
  final String text = line.replaceAll(RegExp(r'[ \t]+'), ' ').trim();
  if (text.length < 2 || text.length > _maxHeadingLength) {
    return DocumentHeading.none;
  }
  // Строка оглавления — не заголовок раздела: она называет чужие разделы и
  // содержала бы номер страницы в названии.
  if (_tocLeaderDots.hasMatch(text)) return DocumentHeading.none;
  final RegExpMatch? work = _workPattern.firstMatch(text);
  if (work != null && _headingTailLooksLikeHeading(text, work.end)) {
    // «Работа №5. Асинхронный двигатель» и «ЛАБОРАТОРНАЯ РАБОТА №5» — маркер
    // работы. «Вопросы к работе» не совпадает: слово-маркер стоит не первым.
    // Точка в конце не мешает: «Работа №5. Двигатель.» — обычный заголовок.
    return DocumentHeading(
      kind: DocumentHeadingKind.work,
      text: text,
      number: _normalizeNumber(work.group(1)!),
    );
  }
  final RegExpMatch? chapter = _chapterPattern.firstMatch(text);
  if (chapter != null && _headingTailLooksLikeHeading(text, chapter.end)) {
    return DocumentHeading(
      kind: DocumentHeadingKind.chapter,
      text: text,
      number: chapter.group(1)!.toUpperCase(),
    );
  }
  if (text.endsWith('.')) {
    // Обычное предложение: заголовок без структурного маркера точкой не
    // заканчивается.
    return DocumentHeading.none;
  }
  if (markdown) {
    final RegExpMatch? markdownMatch = _markdownHeading.firstMatch(text);
    if (markdownMatch != null) {
      final int hashes = markdownMatch.group(1)!.length;
      final String title = markdownMatch.group(2)!.trim();
      if (title.isEmpty) return DocumentHeading.none;
      return DocumentHeading(
        kind: hashes <= 2
            ? DocumentHeadingKind.chapter
            : DocumentHeadingKind.section,
        text: title,
      );
    }
  }
  final RegExpMatch? section = _sectionNumberPattern.firstMatch(text);
  if (section != null) {
    return DocumentHeading(
      kind: DocumentHeadingKind.section,
      text: text,
      number: section.group(1),
    );
  }
  final RegExpMatch? numbered = _numberedSubheading.firstMatch(text);
  if (numbered != null) {
    return DocumentHeading(
      kind: DocumentHeadingKind.subheading,
      text: text,
      number: numbered.group(1),
    );
  }
  if (_looksLikeCapsHeading(text)) {
    return DocumentHeading(kind: DocumentHeadingKind.subheading, text: text);
  }
  return DocumentHeading.none;
}

/// Строка — только номер страницы (мусор, который не должен попадать в материал).
bool isPageNumberLine(String line) => _pageNumberLine.hasMatch(line);

/// Хвост строки после маркера «работа/глава N» похож на заголовок, а не на
/// продолжение абзаца.
///
/// Причина (итерация «Скептический прогон»): в распознанном учебнике по
/// гидравлике строка «работЬ1, надо ПОМНОЖИТЬ его нз единицу силы…» — обычный
/// абзац с OCR-ошибкой в слове «работы», но маркер «работ» + число 1 выглядел
/// как «Работа №1». Признаки абзаца: сразу после номера идёт запятая/точка с
/// запятой или строчная буква без разделителя. Заголовок продолжается точкой,
/// двоеточием, тире, кавычкой или словом с заглавной буквы.
bool _headingTailLooksLikeHeading(String text, int markerEnd) {
  final String rest = text.substring(markerEnd).trim();
  if (rest.isEmpty) return true;
  final String first = rest[0];
  if (first == ',' || first == ';') return false;
  final RegExp letter = RegExp(r'\p{L}', unicode: true);
  if (letter.hasMatch(first) && first == first.toLowerCase()) return false;
  return true;
}

/// Строка заголовка в верхнем регистре: «ВЫВОДЫ», «ПОРЯДОК ВЫПОЛНЕНИЯ».
///
/// Итерация «Скептический прогон»: OCR-учебники дают строки со **смешанным**
/// регистром («работЬ1, надо ПОМНОЖИТЬ его нз единицу силы; если помножить»),
/// и прежнее правило «заглавных больше половины» делало заголовком обычный
/// абзац — в 329-страничной гидравлике это дало 109 «заголовков» из мусора.
/// Теперь: **все** буквы заглавные, короткая строка и без знаков предложения.
bool _looksLikeCapsHeading(String text) {
  if (text.length > 60) return false;
  // Знаки предложения в заголовке почти не встречаются, в абзаце — постоянно.
  if (RegExp(r'[,;:()\[\]«»"„“]').hasMatch(text)) return false;
  var letters = 0;
  var lower = 0;
  for (final int rune in text.runes) {
    final String char = String.fromCharCode(rune);
    if (!RegExp(r'\p{L}', unicode: true).hasMatch(char)) continue;
    letters++;
    if (char != char.toUpperCase()) lower++;
  }
  if (letters < 3 || lower > 0) return false;
  return !text.endsWith(':');
}

String _normalizeNumber(String value) => value.replaceFirst(RegExp(r'^0+'), '');

/// Раздел после разбиения: заголовок, строки и путь заголовков.
class StructuredSection {
  /// Создаёт раздел.
  StructuredSection({
    required List<String> lines,
    this.title,
    List<String> headingPath = const <String>[],
    this.page,
  }) : lines = List<String>.unmodifiable(lines),
       headingPath = List<String>.unmodifiable(headingPath);

  /// Строки раздела (без служебных номеров страниц).
  final List<String> lines;

  /// Заголовок для промпта и `ParsedSection.title`; `null` — заголовка нет.
  final String? title;

  /// Путь вложенности: работа → глава → подраздел (по возрастанию глубины).
  final List<String> headingPath;

  /// Номер страницы, к которой относится раздел (`null` — формат без страниц).
  final int? page;
}

/// Отслеживает структуру по мере поступления страниц/разделов.
///
/// Состояние (текущая работа и глава) переносится между страницами: у страницы
/// продолжения нет своего заголовка, но она принадлежит той же работе — именно
/// этого не хватало строгому ограничению пожеланий на PDF.
class DocumentStructureTracker {
  /// Создаёт отслеживание; [splitSections] — рвать ли раздел на заголовках.
  DocumentStructureTracker({
    this.splitSections = true,
    this.markdownHeadings = false,
  });

  /// true — заголовок работы/главы/подраздела открывает новый раздел.
  ///
  /// `false` нужен форматам, которые уже задали структуру сами (DOCX/ODT):
  /// там заголовки приходят из стилей, и повторное дробление только мешает.
  final bool splitSections;

  /// true — считать строки `# …` заголовками (формат `.md`).
  final bool markdownHeadings;

  String? _work;
  String? _chapter;
  String? _section;

  /// Строка последнего структурного заголовка.
  ///
  /// Нужна для раздела, состоящего **только** из заголовка: в PDF заголовок
  /// работы и её текст часто склеены в одну строку («Работа №4. Трансформатор.
  /// Опыт холостого хода…»). Заголовок открывает раздел, но следующих строк у
  /// него нет — без этой строки материал работы терялся целиком (юнит не
  /// создавался, ограничение «только работа №5» не находило её).
  String? _lastHeadingLine;

  /// Страница, на которой в последний раз встретился заголовок главы/раздела.
  ///
  /// Нужна, чтобы «текущая глава» не тянулась через сотни страниц, если
  /// заголовки в документе не распознаются (в учебнике английского заголовок
  /// одного юнита держался 177 страниц): устаревший заголовок вводит модель в
  /// заблуждение сильнее, чем его отсутствие.
  int? _headingPage;

  /// Сколько страниц заголовок считается актуальным без подтверждения.
  static const int _maxHeadingAgePages = 8;

  /// Текущая работа (последний заголовок уровня работы).
  String? get currentWork => _work;

  /// Текущий путь заголовков: работа → глава → подраздел.
  List<String> get headingPath => <String>[
    if (_work case final String work) work,
    if (_chapter case final String chapter when chapter != _work) chapter,
    if (_section case final String section
        when section != _chapter && section != _work)
      section,
  ];

  /// Заголовок раздела: путь, склеенный для промпта.
  String? get currentTitle {
    final List<String> path = headingPath;
    if (path.isEmpty) return null;
    // Два уровня — предел пользы: «ЛАБОРАТОРНАЯ РАБОТА №5 · Порядок выполнения».
    final List<String> parts = path.length <= 2
        ? path
        : <String>[path.first, path.last];
    return parts.join(' · ');
  }

  /// Разбивает поступивший раздел парсера на структурные разделы.
  ///
  /// [title] — заголовок от парсера (DOCX/ODT/XLSX) или `null`, если формат его
  /// не даёт. [droppedPageNumbers] — сколько строк-номеров страниц выброшено.
  List<StructuredSection> split({
    required List<String> lines,
    String? title,
    int? page,
    void Function(int droppedLines)? onNoiseDropped,
  }) {
    if (title != null) {
      // Структуру задал парсер: работаем как раньше, но обновляем состояние,
      // чтобы страницы продолжения (если формат их даёт) получили контекст.
      _rememberTitle(title);
      return <StructuredSection>[
        StructuredSection(
          lines: lines,
          title: title,
          headingPath: List<String>.of(headingPath),
          page: page,
        ),
      ];
    }
    final List<String> cleaned = _withoutPageNumbers(
      lines,
      page,
      onNoiseDropped,
    );
    _currentPage = page;
    // Устаревший заголовок главы не тянем через документ: если страница
    // продолжения далеко от последнего заголовка, контекст сбрасывается.
    // Работа (лабораторная) сохраняется — она и должна идти через все страницы
    // до следующей работы.
    _dropStaleHeading(page);
    if (!splitSections) {
      return <StructuredSection>[
        StructuredSection(
          lines: cleaned,
          title: currentTitle,
          headingPath: headingPath,
          page: page,
        ),
      ];
    }
    final List<StructuredSection> result = <StructuredSection>[];
    final List<String> pending = <String>[];
    List<String>? chunkLines;
    void flush() {
      final List<String> chunk = chunkLines ?? const <String>[];
      // Ведущий фрагмент до первого заголовка на этой странице («шапка»,
      // остаток предыдущего абзаца) переносим в следующий раздел, а не делаем
      // отдельным разделом-обрывком.
      final List<String> own = <String>[...pending, ...chunk];
      pending.clear();
      if (own.isEmpty) {
        // Раздел из одного заголовка: сам заголовок — материал работы.
        final String? headingOnly = _lastHeadingLine;
        if (headingOnly == null || headingOnly.trim().isEmpty) return;
        own.add(headingOnly);
      }
      _lastHeadingLine = null;
      result.add(
        StructuredSection(
          lines: own,
          title: currentTitle,
          headingPath: headingPath,
          page: page,
        ),
      );
    }

    for (var index = 0; index < cleaned.length; index++) {
      // Работа может быть озаглавлена цитатой, а не «Лабораторная работа №N»:
      // в реальной методичке заголовок работы — «Цепь синусоидального тока…»,
      // и без этого правила весь документ оставался одним безымянным разделом
      // (факт: пожелание «только работа №5» не сужало материал).
      final _QuotedWorkHeading? quoted = _quotedWorkHeadingAt(cleaned, index);
      if (quoted != null) {
        if (chunkLines != null) {
          flush();
        }
        _work = quoted.title;
        _chapter = null;
        _section = null;
        _headingPage = page;
        _lastHeadingLine = null;
        chunkLines = <String>[];
        index = quoted.endIndex;
        continue;
      }
      final String line = cleaned[index];
      final DocumentHeading heading = detectDocumentHeading(
        line,
        markdown: markdownHeadings,
      );
      if (heading.startsSection) {
        if (chunkLines != null) {
          flush();
        }
        _apply(_withoutTrailingPageNumber(heading, page));
        _lastHeadingLine = _headingCarriesMaterial(heading) ? line : null;
        chunkLines = <String>[];
        continue;
      }
      if (chunkLines == null) {
        pending.add(line);
      } else {
        chunkLines.add(line);
      }
    }
    if (chunkLines != null) {
      flush();
    } else if (pending.isNotEmpty) {
      // Заголовка на разделе нет: это страница продолжения — она наследует
      // текущую работу.
      result.add(
        StructuredSection(
          lines: <String>[...pending],
          title: currentTitle,
          headingPath: headingPath,
          page: page,
        ),
      );
      pending.clear();
    }
    return result;
  }

  /// true — в строке заголовка есть материал после номера.
  ///
  /// «ЛАБОРАТОРНАЯ РАБОТА №5» — только метка: без тела раздел пуст, и
  /// синтетический юнит из метки не нужен. «Работа №4. Трансформатор. Опыт
  /// холостого хода.» — заголовок с содержанием: его нельзя терять.
  static bool _headingCarriesMaterial(DocumentHeading heading) {
    final String? number = heading.number;
    if (number == null) return false;
    final int index = heading.text.lastIndexOf(number);
    if (index < 0) return false;
    final String tail = heading.text
        .substring(index + number.length)
        .replaceFirst(RegExp(r'^[.,:;—–\-\s]+'), '')
        .trim();
    return tail.length >= 3;
  }

  void _apply(DocumentHeading heading) {
    switch (heading.kind) {
      case DocumentHeadingKind.work:
        _work = heading.text;
        _chapter = null;
        _section = null;
      case DocumentHeadingKind.chapter:
        _chapter = heading.text;
        _section = null;
      case DocumentHeadingKind.section:
        _section = heading.text;
      case DocumentHeadingKind.subheading:
      case DocumentHeadingKind.none:
        break;
    }
    if (heading.startsSection) {
      _headingPage = _currentPage;
    }
  }

  /// Страница текущего разбора (для срока жизни заголовка).
  int? _currentPage;

  /// Сбрасывает главу/подраздел, если заголовок не подтверждался слишком долго.
  void _dropStaleHeading(int? page) {
    if (page == null) return;
    final int? seen = _headingPage;
    if (seen == null) return;
    if (page - seen <= _maxHeadingAgePages) return;
    _chapter = null;
    _section = null;
    _headingPage = null;
  }

  /// Убирает приклеенный номер страницы из заголовка: «Глава 6 144» →
  /// «Глава 6» (оглавление и колонтитулы PDF склеивают их в одну строку).
  ///
  /// Собственный номер заголовка не трогается: «ЛАБОРАТОРНАЯ РАБОТА №5»
  /// остаётся как есть.
  static DocumentHeading _withoutTrailingPageNumber(
    DocumentHeading heading,
    int? page,
  ) {
    if (heading.number == null || page == null) return heading;
    final Match? trailing = RegExp(r'[\s.\-–—]+(\d{1,4})$')
        .firstMatch(heading.text);
    if (trailing == null) return heading;
    final String number = trailing.group(1)!;
    if (number == heading.number) return heading;
    // Номер страницы может отличаться от индекса в PDF на смещение (обложка,
    // титул) — допускаем небольшой разброс, но не «любое число».
    final int? value = int.tryParse(number);
    if (value == null) return heading;
    if ((value - page).abs() > 30) return heading;
    final String text = heading.text.substring(0, trailing.start).trim();
    if (text.isEmpty) return heading;
    return DocumentHeading(
      kind: heading.kind,
      text: text,
      number: heading.number,
    );
  }

  /// Обновляет состояние по заголовку, полученному от парсера формата.
  void _rememberTitle(String title) {
    final DocumentHeading heading = detectDocumentHeading(
      title,
      markdown: markdownHeadings,
    );
    switch (heading.kind) {
      case DocumentHeadingKind.work:
        _work = heading.text;
        _chapter = null;
        _section = null;
      case DocumentHeadingKind.chapter:
        _chapter = heading.text;
        _section = null;
      case DocumentHeadingKind.section:
        _section = heading.text;
      case DocumentHeadingKind.subheading:
      case DocumentHeadingKind.none:
        // Заголовок стиля без номера («Общие указания») — новый раздел верхнего
        // уровня: предыдущая работа закончилась.
        _section = null;
        _chapter = title;
    }
  }

  /// Заголовок работы, оформленный цитатой.
  ///
  /// В методичках заголовок работы часто дан как название темы: «Цепь
  /// синусоидального тока…». Это не «Лабораторная работа №N», но это граница
  /// работы: следующая цитата с «Цель работы:» открывает следующую работу.
  static _QuotedWorkHeading? _quotedWorkHeadingAt(
    List<String> lines,
    int index,
  ) {
    final String first = lines[index].trimLeft();
    if (!first.startsWith('«') && !first.startsWith('"')) return null;
    // Цитата сразу после заголовка работы — это подзаголовок той же работы
    // («ЛАБОРАТОРНАЯ РАБОТА №5» + «Исследование двигателя»), а не новая работа.
    for (var previous = index - 1; previous >= 0; previous--) {
      final String line = lines[previous].trim();
      if (line.isEmpty) continue;
      if (detectDocumentHeading(line).isWork) return null;
      break;
    }
    final StringBuffer buffer = StringBuffer();
    var endIndex = index;
    for (var i = index; i < lines.length && i <= index + 2; i++) {
      final String part = lines[i].trim();
      if (i > index) buffer.write(' ');
      buffer.write(part);
      endIndex = i;
      if (part.contains('»') || (i > index && part.endsWith('"'))) break;
    }
    String title = buffer
        .toString()
        .replaceAll(RegExp(r'[ \t]+'), ' ')
        .trim()
        .replaceFirst(RegExp(r'^[«"]'), '')
        .replaceFirst(RegExp(r'[»"]\.?$'), '')
        .trim();
    if (title.length < 10 || title.split(RegExp(r'\s+')).length < 2) {
      return null;
    }
    // Цитата — заголовок работы, только если за ней идёт содержательный блок
    // работы, а не просто цитата в абзаце.
    var looked = 0;
    for (var i = endIndex + 1; i < lines.length && looked < 3; i++) {
      final String next = lines[i].trim();
      if (next.isEmpty) continue;
      looked++;
      final String lower = next.toLowerCase();
      if (lower.startsWith('цель работы') ||
          lower.startsWith('цель:') ||
          lower.startsWith('содержание работы') ||
          lower.startsWith('порядок выполнения') ||
          lower.startsWith('вопросы к работе')) {
        return _QuotedWorkHeading(title: title, endIndex: endIndex);
      }
    }
    return null;
  }

  /// Удаляет строки-номера страниц в начале и конце страницы.
  ///
  /// Номера страниц в PDF попадают в текстовый слой первой строкой (факт: у
  /// каждой страницы методички первая строка — «44»). Они не имеют отношения к
  /// теме и прямо провоцируют вопросы «на какой странице?».
  List<String> _withoutPageNumbers(
    List<String> lines,
    int? page,
    void Function(int droppedLines)? onNoiseDropped,
  ) {
    if (page == null || lines.isEmpty) return lines;
    final List<String> result = List<String>.of(lines);
    var dropped = 0;
    // Начало страницы: не больше двух строк-номеров подряд.
    for (var i = 0; i < result.length && i < 2; i++) {
      if (result[i].trim().isEmpty) continue;
      if (!isPageNumberLine(result[i])) break;
      result[i] = '';
      dropped++;
    }
    for (var i = result.length - 1; i >= 0 && i >= result.length - 2; i--) {
      if (result[i].trim().isEmpty) continue;
      if (!isPageNumberLine(result[i])) break;
      result[i] = '';
      dropped++;
    }
    if (dropped > 0) onNoiseDropped?.call(dropped);
    return result;
  }
}

/// Заголовок работы-цитаты и последняя строка заголовка.
class _QuotedWorkHeading {
  const _QuotedWorkHeading({required this.title, required this.endIndex});

  final String title;
  final int endIndex;
}
