/// Анализатор структуры документа для UICE (сессия 4).
///
/// Задача — детерминированно (без LLM) понять, как устроен материал:
/// разделы/сегменты, вопросы в начале и ответы в конце, таблицы, глоссарий,
/// блоки кода. На этом знании строятся:
///
/// * область запроса (`DocumentScope`): «игнорируй первые 2 раздела»;
/// * режим `directExtractionMatching`/`tableComparison`;
/// * детерминированный [PairingPipeline] без перефразирования.
library;

import 'package:tezo/core/intent/extraction_pattern.dart';

/// Сегмент документа (нумерация — с 1).
final class DocumentSegment {
  /// Создаёт сегмент.
  const DocumentSegment({
    required this.index,
    required this.heading,
    required this.start,
    required this.end,
    required this.text,
  });

  /// Номер сегмента, начиная с 1.
  final int index;

  /// Заголовок сегмента; пустая строка — preamble без заголовка.
  final String heading;

  /// Смещение начала в нормализованном тексте.
  final int start;

  /// Смещение конца (исключительно).
  final int end;

  /// Текст сегмента (включая заголовок).
  final String text;

  /// Нормализованный заголовок для сравнений (нижний регистр, ё→е).
  String get normalizedHeading => normalizeHeadingForMatch(heading);

  /// JSON для аудита.
  Map<String, Object?> toJson() => <String, Object?>{
    'index': index,
    'heading': heading,
    'start': start,
    'end': end,
    'chars': text.length,
  };

  @override
  String toString() => 'DocumentSegment($index, "$heading", $start..$end)';
}

/// Строка таблицы сравнений.
final class ComparisonTable {
  /// Создаёт таблицу.
  const ComparisonTable({
    required this.headers,
    required this.rows,
    required this.start,
    required this.end,
    required this.isComparison,
  });

  /// Заголовки столбцов.
  final List<String> headers;

  /// Строки данных (каждая — ячейки столбцов).
  final List<List<String>> rows;

  /// Смещение начала таблицы в тексте.
  final int start;

  /// Смещение конца таблицы (исключительно).
  final int end;

  /// Похожа ли таблица на сравнение (заголовки/подписи строк говорят об этом).
  final bool isComparison;

  /// Число столбцов.
  int get columnCount => headers.length;

  /// Число строк данных.
  int get rowCount => rows.length;

  /// JSON для аудита.
  Map<String, Object?> toJson() => <String, Object?>{
    'headers': headers,
    'rows': rows,
    'is_comparison': isComparison,
  };

  @override
  String toString() =>
      'ComparisonTable(${headers.length}x$rows.length, comparison: $isComparison)';
}

/// Запись глоссария.
final class GlossaryEntry {
  /// Создаёт запись.
  const GlossaryEntry({required this.term, required this.definition});

  /// Термин.
  final String term;

  /// Определение (дословно).
  final String definition;

  /// JSON для аудита.
  Map<String, Object?> toJson() => <String, Object?>{
    'term': term,
    'definition': definition,
  };
}

/// Отчёт о структуре документа.
final class DocumentStructureReport {
  /// Создаёт отчёт.
  const DocumentStructureReport({
    required this.rawText,
    required this.segments,
    required this.detectedLayout,
    required this.hasAnswerKeyAtEnd,
    required this.hasComparisonTable,
    required this.hasGlossary,
    required this.hasCodeBlocks,
    this.comparisonTable,
    this.glossary = const <GlossaryEntry>[],
    this.answerKeyStart,
    this.questionBlockStart,
    this.detectedQuestionCount = 0,
    this.detectedAnswerCount = 0,
  });

  /// Нормализованный исходный текст.
  final String rawText;

  /// Сегменты (нумерация с 1).
  final List<DocumentSegment> segments;

  /// Распознанный layout; `null` — обычный текст без готовых пар.
  final ExtractionSourceLayout? detectedLayout;

  /// Есть ли блок ответов в конце.
  final bool hasAnswerKeyAtEnd;

  /// Есть ли таблица (markdown/табуляция).
  final bool hasComparisonTable;

  /// Есть ли глоссарий.
  final bool hasGlossary;

  /// Есть ли блоки кода.
  final bool hasCodeBlocks;

  /// Первая/самая крупная таблица.
  final ComparisonTable? comparisonTable;

  /// Записи глоссария.
  final List<GlossaryEntry> glossary;

  /// Смещение маркера «Ответы:»/«Key:»; `null` — блока нет.
  final int? answerKeyStart;

  /// Смещение первого блока вопросов; `null` — не найден.
  final int? questionBlockStart;

  /// Сколько нумерованных вопросов найдено.
  final int detectedQuestionCount;

  /// Сколько нумерованных ответов найдено.
  final int detectedAnswerCount;

  /// Общее число сегментов.
  int get segmentCount => segments.length;

  /// Текст, относящийся к выбранным сегментам (1-based).
  String textForSegments(Set<int> indexes) {
    if (indexes.isEmpty) return rawText;
    final StringBuffer buffer = StringBuffer();
    for (final DocumentSegment segment in segments) {
      if (indexes.contains(segment.index)) {
        if (buffer.isNotEmpty) buffer.write('\n\n');
        buffer.write(segment.text);
      }
    }
    return buffer.toString();
  }

  /// Сегменты, чей заголовок соответствует текстовой ссылке («глава 3»,
  /// «работа №5», «photosynthesis»).
  ///
  /// Возвращает пустой набор, если совпадения нет. Номера извлекаются
  /// отдельно: «глава 3» не должна совпадать с «глава 13».
  Set<int> segmentsMatchingHeading(String query) {
    final String normalizedQuery = normalizeHeadingForMatch(query);
    if (normalizedQuery.isEmpty) return const <int>{};
    final _HeadingRef? ref = _parseHeadingRef(normalizedQuery);
    final Set<int> result = <int>{};
    for (final DocumentSegment segment in segments) {
      final String heading = segment.normalizedHeading;
      if (heading.isEmpty) continue;
      if (ref != null) {
        final _HeadingRef? candidate = _parseHeadingRef(heading);
        if (candidate != null &&
            candidate.kind == ref.kind &&
            candidate.number == ref.number) {
          result.add(segment.index);
        }
        continue;
      }
      if (heading.contains(normalizedQuery) ||
          normalizedQuery.contains(heading)) {
        result.add(segment.index);
      }
    }
    return result;
  }

  /// JSON для аудита.
  Map<String, Object?> toJson() => <String, Object?>{
    'segments': <Object?>[
      for (final DocumentSegment segment in segments) segment.toJson(),
    ],
    'detected_layout': detectedLayout?.name,
    'has_answer_key_at_end': hasAnswerKeyAtEnd,
    'has_comparison_table': hasComparisonTable,
    'has_glossary': hasGlossary,
    'has_code_blocks': hasCodeBlocks,
    'question_count': detectedQuestionCount,
    'answer_count': detectedAnswerCount,
  };
}

/// Нормализация заголовка для сравнений: NFC-подобно, ё→е, нижний регистр,
/// схлопывание пробелов, удаление пунктуации по краям.
String normalizeHeadingForMatch(String value) {
  return value
      .replaceAll('ё', 'е')
      .replaceAll('Ё', 'Е')
      .toLowerCase()
      .replaceAll(RegExp(r'\s+'), ' ')
      .replaceAll(RegExp(r'[«»".,:;!?()\[\]]'), '')
      .trim();
}

/// Разбор заголовка: «глава 3» / «раздел 2.1» / «работа №5».
final class _HeadingRef {
  const _HeadingRef({required this.kind, required this.number});

  final String kind;
  final String number;
}

/// Ключевые слова типов разделов (русские и английские).
const Map<String, String> _headingKinds = <String, String>{
  'глава': 'chapter',
  'chapter': 'chapter',
  'раздел': 'section',
  'section': 'section',
  'часть': 'part',
  'part': 'part',
  'работа': 'work',
  'лабораторная': 'work',
  'lab': 'work',
  'unit': 'unit',
  'lesson': 'lesson',
  'topic': 'topic',
  'module': 'module',
  'тема': 'topic',
};

_HeadingRef? _parseHeadingRef(String normalized) {
  final RegExpMatch? match = RegExp(
    r'(глав[аеуы]|chapter|раздел[аеу]?|section|част[ьи]|part|лабораторн\w*\s+работ[аеуы]|работ[аеуы]|lab|unit|lesson|topic|module|тем[аеуы])\s*(?:№|no\.?|number)?\s*([0-9]+(?:\.[0-9]+)*)',
  ).firstMatch(normalized);
  if (match == null) return null;
  final String kind = _headingKinds[match.group(1)!] ?? match.group(1)!;
  return _HeadingRef(kind: kind, number: match.group(2)!);
}

/// Строка с абсолютными смещениями.
final class _Line {
  const _Line({required this.text, required this.start, required this.end});

  final String text;
  final int start;
  final int end;
}

/// Компилированные маркеры.
final RegExp _answerKeyMarker = RegExp(
  r'^\s*(?:ответы(?:\s+к\s+.*)?|answers?(?:\s+key)?|answer\s+key|key|ключ)\s*[:：]?\s*$',
  caseSensitive: false,
);

final RegExp _questionPrefix = RegExp(
  r'^\s*(?:вопрос|question|q)\s*[№#]?\s*\d*\s*[:：.)]?\s+',
  caseSensitive: false,
);

final RegExp _numberedItem = RegExp(r'^\s*\d+[.)]\s+\S');
final RegExp _questionMark = RegExp(r'\?\s*$');

final RegExp _markdownTableSeparator = RegExp(
  r'^\s*\|?\s*:?-{3,}:?\s*(\|\s*:?-{3,}:?\s*)+\|?\s*$',
);
final RegExp _pipeRow = RegExp(r'\|');
final RegExp _tabRow = RegExp(r'\t');
final RegExp _glossaryLine = RegExp(r'^(.{2,80}?)\s+[—–-]\s+(.{3,})$');
final RegExp _codeFence = RegExp(r'^\s*```');

/// Анализатор структуры документа. Чистый Dart, без сети и Flutter.
class DocumentStructureAnalyzer {
  /// Создаёт анализатор.
  const DocumentStructureAnalyzer();

  /// Разбирает сырой текст в [DocumentStructureReport].
  ///
  /// Идемпотентен: повторный вызов на том же тексте даёт тот же отчёт.
  DocumentStructureReport analyze(String rawText) {
    final String text = rawText.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
    final List<_Line> lines = _splitLines(text);
    final int? answerKeyStart = _findAnswerKey(text, lines);
    final List<DocumentSegment> segments = _buildSegments(
      text,
      lines,
      answerKeyStart: answerKeyStart,
    );
    final ComparisonTable? table = _findTable(lines);
    final List<GlossaryEntry> glossary = _findGlossary(text, lines);
    final bool hasCodeBlocks = _findCodeBlocks(lines);
    final int questionEnd = answerKeyStart ?? text.length;
    final int questionCount = _countQuestions(
      lines,
      startByte: 0,
      endByte: questionEnd,
    );
    final int answerCount = answerKeyStart == null
        ? 0
        : _countAnswers(lines, from: answerKeyStart);
    final int? questionStart = _findQuestionBlockStart(
      lines,
      endByte: questionEnd,
    );
    final bool hasInlineQa = _countInlineQa(lines) >= 2;
    final bool hasSideBySide = _hasSideBySideColumns(lines);
    final bool hasAnswerKeyAtEnd =
        answerKeyStart != null && answerKeyStart > text.length * 0.30;

    ExtractionSourceLayout? layout;
    if (hasInlineQa) {
      layout = ExtractionSourceLayout.inline;
    } else if (table != null && table.isComparison) {
      layout = ExtractionSourceLayout.comparisonTable;
    } else if (glossary.length >= 2) {
      layout = ExtractionSourceLayout.glossaryList;
    } else if (hasAnswerKeyAtEnd && questionCount >= 2) {
      layout = ExtractionSourceLayout.questionsFirstAnswersLast;
    } else if (hasSideBySide) {
      layout = ExtractionSourceLayout.sideBySideColumns;
    }

    return DocumentStructureReport(
      rawText: text,
      segments: List<DocumentSegment>.unmodifiable(segments),
      detectedLayout: layout,
      hasAnswerKeyAtEnd: hasAnswerKeyAtEnd,
      hasComparisonTable: table != null,
      hasGlossary: glossary.length >= 2,
      hasCodeBlocks: hasCodeBlocks,
      comparisonTable: table,
      glossary: List<GlossaryEntry>.unmodifiable(glossary),
      answerKeyStart: answerKeyStart,
      questionBlockStart: questionStart,
      detectedQuestionCount: questionCount,
      detectedAnswerCount: answerCount,
    );
  }

  List<_Line> _splitLines(String text) {
    final List<_Line> lines = <_Line>[];
    var start = 0;
    for (var index = 0; index < text.length; index++) {
      if (text.codeUnitAt(index) == 0x0A) {
        lines.add(
          _Line(text: text.substring(start, index), start: start, end: index),
        );
        start = index + 1;
      }
    }
    if (start <= text.length) {
      lines.add(
        _Line(text: text.substring(start), start: start, end: text.length),
      );
    }
    return lines;
  }

  int? _findAnswerKey(String text, List<_Line> lines) {
    // Ищем с конца: маркер «Ответы:» может встретиться в середине текста как
    // слово, но нас интересует блок перед последней четвертью документа.
    for (var index = lines.length - 1; index >= 0; index--) {
      final _Line line = lines[index];
      if (!_answerKeyMarker.hasMatch(line.text)) continue;
      if (line.start < text.length * 0.4) continue;
      return line.start;
    }
    // Fallback: строка «Ответы: 1) …» в конце, где ответы начинаются сразу.
    for (var index = lines.length - 1; index >= 0; index--) {
      final _Line line = lines[index];
      if (RegExp(
        r'^\s*(?:ответы|answers?|key|ключ)\s*[:：]',
        caseSensitive: false,
      ).hasMatch(line.text)) {
        if (line.start < text.length * 0.4) continue;
        return line.start;
      }
    }
    return null;
  }

  List<DocumentSegment> _buildSegments(
    String text,
    List<_Line> lines, {
    required int? answerKeyStart,
  }) {
    final List<DocumentSegment> segments = <DocumentSegment>[];
    String? heading;
    var segmentStart = 0;

    void closeSegment(int end) {
      if (end <= segmentStart) return;
      final String raw = text.substring(segmentStart, end);
      if (raw.trim().isEmpty) return;
      final String resolvedHeading = heading ?? '';
      segments.add(
        DocumentSegment(
          index: segments.length + 1,
          heading: resolvedHeading,
          start: segmentStart,
          end: end,
          text: raw,
        ),
      );
    }

    for (final _Line line in lines) {
      final bool isAnswerKey =
          answerKeyStart != null && line.start == answerKeyStart;
      final String? detected = isAnswerKey ? 'Ответы' : _headingOf(line, lines);
      if (detected == null) continue;
      closeSegment(line.start);
      heading = detected;
      segmentStart = line.start;
    }
    closeSegment(text.length);
    if (segments.isEmpty) {
      segments.add(
        DocumentSegment(
          index: 1,
          heading: '',
          start: 0,
          end: text.length,
          text: text,
        ),
      );
    }
    return segments;
  }

  String? _headingOf(_Line line, List<_Line> lines) {
    final String trimmed = line.text.trim();
    if (trimmed.isEmpty || trimmed.length > 120) return null;
    if (_numberedItem.hasMatch(trimmed)) return null;
    // Markdown-заголовок.
    final RegExpMatch? markdown = RegExp(r'^#{1,6}\s+(.+)$')
        .firstMatch(trimmed);
    if (markdown != null) return markdown.group(1)!.trim();
    // Явные типы разделов.
    if (RegExp(
      r'^(?:глава|раздел|часть|лабораторная\s+работа|работа|chapter|section|part|lab|unit|lesson|topic|module|тема)\b',
      caseSensitive: false,
    ).hasMatch(trimmed)) {
      if (trimmed.length <= 100 &&
          (trimmed.split(RegExp(r'\s+')).length <= 12)) {
        return trimmed;
      }
    }
    // «2.1 Название» — нумерованный заголовок: цифры с точкой и заглавной.
    if (RegExp(r'^\d+(?:\.\d+)*\.\s+[А-ЯA-ZЁ]').hasMatch(trimmed) &&
        trimmed.length <= 80) {
      return trimmed;
    }
    // Строка из заглавных букв (OCR-заголовок) — только если вся строка
    // заглавная и короткая (повторяет правило ADR-062).
    if (trimmed.length <= 60 &&
        RegExp(r'[А-ЯA-Z]').hasMatch(trimmed) &&
        trimmed == trimmed.toUpperCase() &&
        !RegExp(r'[.,;:!?]').hasMatch(trimmed)) {
      return trimmed;
    }
    return null;
  }

  int? _findQuestionBlockStart(List<_Line> lines, {required int endByte}) {
    for (final _Line line in lines) {
      if (line.start >= endByte) break;
      if (_numberedItem.hasMatch(line.text) ||
          _questionPrefix.hasMatch(line.text) ||
          _questionMark.hasMatch(line.text)) {
        return line.start;
      }
    }
    return null;
  }

  int _countQuestions(
    List<_Line> lines, {
    required int startByte,
    required int endByte,
  }) {
    var count = 0;
    for (final _Line line in lines) {
      if (line.start < startByte) continue;
      if (line.start >= endByte) break;
      if (_numberedItem.hasMatch(line.text) ||
          _questionPrefix.hasMatch(line.text) ||
          _questionMark.hasMatch(line.text)) {
        count++;
      }
    }
    return count;
  }

  int _countAnswers(List<_Line> lines, {required int from}) {
    var count = 0;
    for (final _Line line in lines) {
      if (line.start < from) continue;
      if (_numberedItem.hasMatch(line.text) ||
          RegExp(r'^\s*\d+\s*[—–:-]\s+\S').hasMatch(line.text)) {
        count++;
      }
    }
    return count;
  }

  int _countInlineQa(List<_Line> lines) {
    var markers = 0;
    for (final _Line line in lines) {
      if (RegExp(
        r'^\s*(?:вопрос|question|q)\s*[:：]',
        caseSensitive: false,
      ).hasMatch(line.text)) {
        markers++;
      } else if (RegExp(
        r'^\s*(?:ответ|answer|a)\s*[:：]',
        caseSensitive: false,
      ).hasMatch(line.text)) {
        markers++;
      }
    }
    return markers;
  }

  bool _hasSideBySideColumns(List<_Line> lines) {
    var consecutive = 0;
    for (final _Line line in lines) {
      if (_markdownTableSeparator.hasMatch(line.text)) {
        consecutive = 0;
        continue;
      }
      final bool twoColumns =
          _tabRow.hasMatch(line.text) ||
          (line.text.contains(' | ') &&
              _pipeRow.allMatches(line.text).length == 1);
      if (twoColumns) {
        consecutive++;
        if (consecutive >= 2) return true;
      } else {
        consecutive = 0;
      }
    }
    return false;
  }

  bool _findCodeBlocks(List<_Line> lines) {
    var fences = 0;
    var indented = 0;
    for (final _Line line in lines) {
      if (_codeFence.hasMatch(line.text)) fences++;
      if (line.text.startsWith('    ') && line.text.trim().isNotEmpty) {
        indented++;
      }
    }
    return fences >= 2 || indented >= 2;
  }

  ComparisonTable? _findTable(List<_Line> lines) {
    final ComparisonTable? pipe = _findPipeTable(lines);
    if (pipe != null) return pipe;
    return _findTabTable(lines);
  }

  ComparisonTable? _findPipeTable(List<_Line> lines) {
    ComparisonTable? best;
    var index = 0;
    while (index < lines.length) {
      final _Line line = lines[index];
      if (!line.text.contains('|') ||
          _markdownTableSeparator.hasMatch(line.text)) {
        index++;
        continue;
      }
      final List<_Line> group = <_Line>[line];
      var next = index + 1;
      while (next < lines.length && lines[next].text.contains('|')) {
        group.add(lines[next]);
        next++;
      }
      final bool hasSeparator = group.any(
        (_Line candidate) => _markdownTableSeparator.hasMatch(candidate.text),
      );
      if (group.length >= 2) {
        final int separatorAt = group.indexWhere(
          (_Line candidate) => _markdownTableSeparator.hasMatch(candidate.text),
        );
        final List<String> headers = _cellsOf(
          group[separatorAt >= 0 ? (separatorAt > 0 ? separatorAt - 1 : 0) : 0],
        );
        final int dataStart = separatorAt >= 0 ? separatorAt + 1 : 1;
        final List<List<String>> rows = <List<String>>[
          for (final _Line row in group.skip(dataStart))
            if (!_markdownTableSeparator.hasMatch(row.text)) _cellsOf(row),
        ]..removeWhere((List<String> row) => row.isEmpty);
        if (headers.length >= 2 && rows.isNotEmpty) {
          final ComparisonTable table = ComparisonTable(
            headers: headers,
            rows: rows,
            start: group.first.start,
            end: group.last.end,
            isComparison: _looksLikeComparison(headers, rows) || hasSeparator,
          );
          if (best == null || table.rows.length > best.rows.length) {
            best = table;
          }
        }
      }
      index = next;
    }
    return best;
  }

  ComparisonTable? _findTabTable(List<_Line> lines) {
    var index = 0;
    while (index < lines.length) {
      final _Line line = lines[index];
      if (!_tabRow.hasMatch(line.text)) {
        index++;
        continue;
      }
      final List<_Line> group = <_Line>[line];
      var next = index + 1;
      while (next < lines.length && _tabRow.hasMatch(lines[next].text)) {
        group.add(lines[next]);
        next++;
      }
      if (group.length >= 2) {
        final List<String> headers = _cellsOf(group.first);
        final List<List<String>> rows = <List<String>>[
          for (final _Line row in group.skip(1)) _cellsOf(row),
        ]..removeWhere((List<String> row) => row.isEmpty);
        if (headers.length >= 2 && rows.isNotEmpty) {
          return ComparisonTable(
            headers: headers,
            rows: rows,
            start: group.first.start,
            end: group.last.end,
            isComparison: _looksLikeComparison(headers, rows),
          );
        }
      }
      index = next;
    }
    return null;
  }

  List<String> _cellsOf(_Line line) {
    final String text = line.text;
    if (text.contains('|')) {
      return <String>[
        for (final String cell in text.split('|'))
          if (cell.trim().isNotEmpty) cell.trim(),
      ];
    }
    return <String>[
      for (final String cell in text.split('\t'))
        if (cell.trim().isNotEmpty) cell.trim(),
    ];
  }

  bool _looksLikeComparison(List<String> headers, List<List<String>> rows) {
    final String haystack = headers.join(' ').toLowerCase();
    return haystack.contains('сравн') ||
        haystack.contains('признак') ||
        haystack.contains('критери') ||
        haystack.contains('характеристик') ||
        haystack.contains('vs') ||
        (headers.length >= 3 &&
            rows.any((List<String> row) => row.length >= 3));
  }

  List<GlossaryEntry> _findGlossary(String text, List<_Line> lines) {
    final List<GlossaryEntry> entries = <GlossaryEntry>[];
    for (final _Line line in lines) {
      final String trimmed = line.text.trim();
      if (trimmed.startsWith('-') || trimmed.startsWith('*')) continue;
      final RegExpMatch? match = _glossaryLine.firstMatch(trimmed);
      if (match == null) continue;
      final String term = match.group(1)!.trim();
      final String definition = match.group(2)!.trim();
      if (term.length < 2 || definition.length < 3) continue;
      if (!RegExp(r'[А-Яа-яA-Za-z]').hasMatch(term)) continue;
      entries.add(GlossaryEntry(term: term, definition: definition));
      if (entries.length >= 200) break;
    }
    return entries;
  }
}
