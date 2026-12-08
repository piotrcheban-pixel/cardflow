/// Детерминированное извлечение вопросов и ответов из текста (GH-03).
///
/// Модель здесь не участвует: вопросы и ответы — уже существующий текст
/// документа, поэтому «извлечение» обязано быть подстрочным, а не пересказом.
/// Алгоритм:
/// 1. находит блоки «Вопросы…» и «Ответы…» по заголовкам;
/// 2. режет блоки на пункты по номерам;
/// 3. сопоставляет вопрос и ответ по номеру; без номеров — по порядку и только
///    при равном числе пунктов;
/// 4. сохраняет исходные смещения и формулировки без изменений.
///
/// Если ответов нет или номера не сходятся, пункт остаётся **несопоставленным**:
/// выдумывать ответ запрещено.
library;

/// Пара «вопрос → ответ» из документа.
class QaPair {
  /// Создаёт пару.
  const QaPair({
    required this.number,
    required this.question,
    required this.answer,
    required this.questionStart,
    required this.questionEnd,
    required this.answerStart,
    required this.answerEnd,
    required this.workNumber,
  });

  /// Номер пункта (1-based; 0 — сопоставление по порядку).
  final int number;

  /// Вопрос дословно.
  final String question;

  /// Ответ дословно.
  final String answer;

  /// Смещение вопроса в тексте документа.
  final int questionStart;

  /// Конец вопроса (исключительно).
  final int questionEnd;

  /// Смещение ответа в тексте документа.
  final int answerStart;

  /// Конец ответа (исключительно).
  final int answerEnd;

  /// Номер работы из заголовка блока; `null` — не указан.
  final int? workNumber;

  @override
  String toString() => 'QaPair($number, work: $workNumber)';
}

/// Результат извлечения из одного документа.
class QaExtraction {
  /// Создаёт результат.
  const QaExtraction({
    required this.pairs,
    required this.unpairedQuestions,
    required this.unpairedAnswers,
    required this.hasQuestionBlock,
    required this.hasAnswerBlock,
  });

  /// Пары в порядке документа.
  final List<QaPair> pairs;

  /// Вопросы без ответа (не выдумываются).
  final int unpairedQuestions;

  /// Ответы без вопроса.
  final int unpairedAnswers;

  /// Найден ли блок вопросов.
  final bool hasQuestionBlock;

  /// Найден ли блок ответов.
  final bool hasAnswerBlock;

  /// Пустой результат.
  static const QaExtraction empty = QaExtraction(
    pairs: <QaPair>[],
    unpairedQuestions: 0,
    unpairedAnswers: 0,
    hasQuestionBlock: false,
    hasAnswerBlock: false,
  );
}

enum _BlockKind { question, answer }

class _Line {
  const _Line(this.raw, this.start, this.end);

  final String raw;
  final int start;
  final int end;
}

class _Header {
  const _Header(this.kind, this.workNumber);

  final _BlockKind kind;
  final int? workNumber;
}

class _Item {
  const _Item(this.number, this.text, this.start, this.end);

  final int number;
  final String text;
  final int start;
  final int end;
}

class _Block {
  const _Block({
    required this.kind,
    required this.workNumber,
    required this.start,
    required this.end,
    required this.items,
  });

  final _BlockKind kind;
  final int? workNumber;
  final int start;
  final int end;
  final List<_Item> items;
}

// `\b` в Dart/ECMAScript считает словом только ASCII: после кириллицы он не
// срабатывает. Поэтому граница слова задана явным классом.
final RegExp _headerPattern = RegExp(
  r'^(ключи|ответы(?:\s+на\s+вопросы)?|решения|вопросы(?:\s+и\s+задания)?|'
  r'контрольные\s+вопросы|задания)(?![а-яёa-z0-9])',
  caseSensitive: false,
  unicode: true,
);

final RegExp _workPattern = RegExp(
  r'(?:работ[аеыуой]|вариант|задани[ея])\s*№?\s*(\d{1,2})',
  caseSensitive: false,
  unicode: true,
);

final RegExp _itemPattern = RegExp(
  r'^\s*(?:вопрос|задание|ответ|решение)?\s*(?:№\s*)?(\d{1,3})\s*[.):\-\u2013\u2014]\s*(.*)$',
  caseSensitive: false,
  unicode: true,
);

/// Извлекает пары Q&A из нормализованного текста документа.
QaExtraction extractQuestionAnswerPairs(String text) {
  if (text.trim().isEmpty) return QaExtraction.empty;
  final List<_Line> lines = _splitLines(text);
  final List<_Block> blocks = _blocksOf(lines, text);
  final List<_Block> questions = <_Block>[
    for (final _Block block in blocks)
      if (block.kind == _BlockKind.question) block,
  ];
  final List<_Block> answers = <_Block>[
    for (final _Block block in blocks)
      if (block.kind == _BlockKind.answer) block,
  ];
  if (questions.isEmpty) {
    return QaExtraction(
      pairs: const <QaPair>[],
      unpairedQuestions: 0,
      unpairedAnswers: <int>[
        for (final _Block block in answers) block.items.length,
      ].fold<int>(0, (int sum, int value) => sum + value),
      hasQuestionBlock: false,
      hasAnswerBlock: answers.isNotEmpty,
    );
  }
  final List<QaPair> pairs = <QaPair>[];
  var unpairedQuestions = 0;
  var unpairedAnswers = 0;
  final Set<_Block> usedAnswers = <_Block>{};
  for (final _Block questionBlock in questions) {
    final _Block? answerBlock = _answerBlockFor(
      questionBlock,
      answers,
      used: usedAnswers,
    );
    if (answerBlock == null) {
      unpairedQuestions += questionBlock.items.length;
      continue;
    }
    usedAnswers.add(answerBlock);
    final _MatchResult match = _match(questionBlock, answerBlock);
    pairs.addAll(match.pairs);
    unpairedQuestions += match.unpairedQuestions;
    unpairedAnswers += match.unpairedAnswers;
  }
  for (final _Block block in answers) {
    if (!usedAnswers.contains(block)) {
      unpairedAnswers += block.items.length;
    }
  }
  pairs.sort(
    (QaPair a, QaPair b) => a.questionStart.compareTo(b.questionStart),
  );
  return QaExtraction(
    pairs: List<QaPair>.unmodifiable(pairs),
    unpairedQuestions: unpairedQuestions,
    unpairedAnswers: unpairedAnswers,
    hasQuestionBlock: true,
    hasAnswerBlock: answers.isNotEmpty,
  );
}

List<_Line> _splitLines(String text) {
  final List<_Line> lines = <_Line>[];
  var start = 0;
  for (var index = 0; index <= text.length; index++) {
    if (index == text.length || text.codeUnitAt(index) == 0x0A) {
      lines.add(_Line(text.substring(start, index), start, index));
      start = index + 1;
    }
  }
  return lines;
}

_Header? _headerOf(String line) {
  String trimmed = line.trim();
  while (trimmed.startsWith('#')) {
    trimmed = trimmed.substring(1).trimLeft();
  }
  if (trimmed.isEmpty || trimmed.length > 120) return null;
  final RegExpMatch? match = _headerPattern.firstMatch(trimmed);
  if (match == null) return null;
  final String word = match.group(1)!.toLowerCase();
  final bool answer =
      word.startsWith('ответ') ||
      word.startsWith('ключ') ||
      word.startsWith('решен');
  final int? work = _workNumber(trimmed);
  return _Header(answer ? _BlockKind.answer : _BlockKind.question, work);
}

int? _workNumber(String line) {
  final RegExpMatch? match = _workPattern.firstMatch(line);
  if (match == null) return null;
  final int? value = int.tryParse(match.group(1)!);
  if (value == null || value < 1 || value > 99) return null;
  return value;
}

List<_Block> _blocksOf(List<_Line> lines, String text) {
  final List<({int lineIndex, _Header header})> headers =
      <({int lineIndex, _Header header})>[];
  for (var index = 0; index < lines.length; index++) {
    final _Header? header = _headerOf(lines[index].raw);
    if (header != null) headers.add((lineIndex: index, header: header));
  }
  if (headers.isEmpty) return const <_Block>[];
  final List<_Block> blocks = <_Block>[];
  for (var index = 0; index < headers.length; index++) {
    final ({int lineIndex, _Header header}) current = headers[index];
    final int contentStartLine = current.lineIndex + 1;
    final int endLine = index + 1 < headers.length
        ? headers[index + 1].lineIndex
        : lines.length;
    if (contentStartLine >= endLine) continue;
    final int blockStart = lines[contentStartLine].start;
    final int blockEnd = endLine < lines.length
        ? lines[endLine].start
        : text.length;
    final List<_Item> items = _itemsOf(
      lines.sublist(contentStartLine, endLine),
      blockEnd,
      text,
    );
    if (items.isEmpty) continue;
    blocks.add(
      _Block(
        kind: current.header.kind,
        workNumber:
            current.header.workNumber ?? _nearbyWork(lines, current.lineIndex),
        start: blockStart,
        end: blockEnd,
        items: items,
      ),
    );
  }
  return blocks;
}

/// Номер работы из ближайшего заголовка перед блоком (для «Ответы» без номера
/// этот путь не используется — номер берётся из самой шапки).
int? _nearbyWork(List<_Line> lines, int headerLine) {
  final int from = headerLine - 15 < 0 ? 0 : headerLine - 15;
  for (var index = headerLine - 1; index >= from; index--) {
    final int? work = _workNumber(lines[index].raw);
    if (work != null) return work;
  }
  return null;
}

List<_Item> _itemsOf(List<_Line> lines, int blockEnd, String text) {
  final List<({int lineIndex, int number, String rest})> starts =
      <({int lineIndex, int number, String rest})>[];
  for (var index = 0; index < lines.length; index++) {
    final RegExpMatch? match = _itemPattern.firstMatch(lines[index].raw);
    if (match == null) continue;
    final int? number = int.tryParse(match.group(1)!);
    if (number == null || number < 1 || number > 200) continue;
    starts.add((lineIndex: index, number: number, rest: match.group(2) ?? ''));
  }
  if (starts.isEmpty) {
    // Список без номеров: пункт — абзац, отделённый пустой строкой. Это
    // позволяет сопоставить «вопросы/ответы» по порядку, когда нумерации нет
    // вовсе, а не возвращать молча пустой результат.
    return _paragraphItems(lines, blockEnd, text);
  }
  final List<_Item> items = <_Item>[];
  for (var index = 0; index < starts.length; index++) {
    final int startLine = starts[index].lineIndex;
    final int nextItemLine = index + 1 < starts.length
        ? starts[index + 1].lineIndex
        : lines.length;
    // Пункт заканчивается на пустой строке: после списка вопросов обычно идёт
    // теория/следующий раздел, и приклеивать её к последнему вопросу нельзя
    // (иначе «дословный» вопрос содержит чужой текст).
    var itemEndLine = nextItemLine;
    for (var line = startLine + 1; line < nextItemLine; line++) {
      if (lines[line].raw.trim().isEmpty) {
        itemEndLine = line;
        break;
      }
    }
    final int start = lines[startLine].start;
    final int end = itemEndLine < lines.length
        ? lines[itemEndLine].start
        : blockEnd;
    final String raw = text.substring(start, end);
    final int leading = raw.length - raw.trimLeft().length;
    final String body = raw.trim();
    items.add(
      _Item(
        starts[index].number,
        body,
        start + leading,
        start + leading + body.length,
      ),
    );
  }
  return items;
}

_Block? _answerBlockFor(
  _Block question,
  List<_Block> answers, {
  required Set<_Block> used,
}) {
  final List<_Block> candidates = <_Block>[
    for (final _Block answer in answers)
      if (!used.contains(answer) && _worksCompatible(question, answer)) answer,
  ];
  if (candidates.isEmpty) return null;
  candidates.sort((_Block a, _Block b) {
    final bool aSame = _sameWork(question, a);
    final bool bSame = _sameWork(question, b);
    if (aSame != bSame) return aSame ? -1 : 1;
    return a.start.compareTo(b.start);
  });
  return candidates.first;
}

bool _sameWork(_Block question, _Block answer) {
  final int? q = question.workNumber;
  final int? a = answer.workNumber;
  return q != null && a != null && q == a;
}

bool _worksCompatible(_Block question, _Block answer) {
  final int? q = question.workNumber;
  final int? a = answer.workNumber;
  if (q == null && a == null) return true;
  if (q != null && a != null) return q == a;
  // Вопрос знает свою работу, ответы общие — сопоставить можно; обратное
  // (общие вопросы и ответы другой работы) — нельзя, иначе получится
  // правдоподобная, но чужая пара.
  return q != null;
}

List<_Item> _paragraphItems(List<_Line> lines, int blockEnd, String text) {
  final List<_Item> items = <_Item>[];
  var startLine = -1;
  for (var index = 0; index <= lines.length; index++) {
    final bool atEnd = index == lines.length;
    final bool blank = !atEnd && lines[index].raw.trim().isEmpty;
    if (!atEnd && !blank && startLine < 0) startLine = index;
    if ((atEnd || blank) && startLine >= 0) {
      final int start = lines[startLine].start;
      final int end = index < lines.length ? lines[index].start : blockEnd;
      final String raw = text.substring(start, end);
      final int leading = raw.length - raw.trimLeft().length;
      final String body = raw.trim();
      if (body.isNotEmpty) {
        items.add(
          _Item(
            0, // без номера: порядок решает только равное число пунктов
            body,
            start + leading,
            start + leading + body.length,
          ),
        );
      }
      startLine = -1;
    }
  }
  return items;
}

class _MatchResult {
  const _MatchResult({
    required this.pairs,
    required this.unpairedQuestions,
    required this.unpairedAnswers,
  });

  final List<QaPair> pairs;
  final int unpairedQuestions;
  final int unpairedAnswers;
}

_MatchResult _match(_Block questionBlock, _Block answerBlock) {
  final Map<int, _Item> questionByNumber = <int, _Item>{};
  final Map<int, _Item> answerByNumber = <int, _Item>{};
  for (final _Item item in questionBlock.items) {
    questionByNumber.putIfAbsent(item.number, () => item);
  }
  for (final _Item item in answerBlock.items) {
    answerByNumber.putIfAbsent(item.number, () => item);
  }
  final List<QaPair> pairs = <QaPair>[];
  final bool unnumbered =
      questionBlock.items.every((_Item item) => item.number == 0) &&
      answerBlock.items.every((_Item item) => item.number == 0);
  if (unnumbered) {
    // Порядковое сопоставление — только при равном числе пунктов: иначе один
    // вводный абзац в блоке ответов сдвинул бы все пары.
    if (questionBlock.items.length == answerBlock.items.length) {
      for (var index = 0; index < questionBlock.items.length; index++) {
        pairs.add(
          _pairOf(
            questionBlock.items[index],
            answerBlock.items[index],
            questionBlock.workNumber,
            number: index + 1,
          ),
        );
      }
    }
  } else {
    for (final _Item question in questionBlock.items) {
      if (question.number == 0) continue;
      final _Item? answer = answerByNumber[question.number];
      if (answer == null || questionByNumber[question.number] != question) {
        continue;
      }
      pairs.add(_pairOf(question, answer, questionBlock.workNumber));
    }
  }
  final int pairedQuestions = pairs.length;
  final int pairedAnswers = pairs.length;
  return _MatchResult(
    pairs: pairs,
    unpairedQuestions: questionBlock.items.length - pairedQuestions,
    unpairedAnswers: answerBlock.items.length - pairedAnswers,
  );
}

QaPair _pairOf(_Item question, _Item answer, int? workNumber, {int? number}) {
  return QaPair(
    number: number ?? question.number,
    question: question.text,
    answer: answer.text,
    questionStart: question.start,
    questionEnd: question.end,
    answerStart: answer.start,
    answerEnd: answer.end,
    workNumber: workNumber,
  );
}
