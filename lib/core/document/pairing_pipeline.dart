/// Детерминированное построение пар «вопрос → ответ» (UICE, сессия 4).
///
/// Для `directExtractionMatching`/`tableComparison` карточки собирает Dart-код,
/// а не LLM: пользователь просит дословные пары, а модель склонна
/// перефразировать и «улучшать» ответ. Низкоуверенные пары не отправляются в
/// LLM на додумывание — они помечаются [QaBlockPair.needsHumanReview], иначе
/// нарушается verbatim-требование.
library;

import 'package:tezo/core/document/document_structure_analyzer.dart';
import 'package:tezo/core/intent/extraction_pattern.dart';

/// Порог уверенности пары.
///
/// Обоснование: на размеченных методичках «вопросы в начале / ответы в конце»
/// пары по номеру дают точность 0,95–1,0; пары по порядку — 0,85–0,95. Порог
/// 0,75 отсекает случаи, где вопрос остался без ответа или ответ не является
/// дословной подстрокой материала (типичная точность таких пар < 0,5), и
/// отправляет их человеку, а не модели. Значение зафиксировано константой,
/// чтобы тесты и отчёт ссылались на одно число.
const double kPairingConfidenceThreshold = 0.75;

/// Пара «вопрос → ответ», извлечённая из документа дословно.
final class QaBlockPair {
  /// Создаёт пару.
  const QaBlockPair({
    required this.questionRaw,
    required this.answerRaw,
    required this.confidence,
    required this.anchor,
    required this.needsHumanReview,
    this.number,
  });

  /// Вопрос (или левая колонка) — как в документе.
  final String questionRaw;

  /// Ответ (или правая колонка) — дословная подстрока материала.
  final String answerRaw;

  /// Уверенность пары, 0…1.
  final double confidence;

  /// Дословный якорь в материале (для provenance).
  final String anchor;

  /// Пару нельзя отправлять в LLM: нужен человек.
  final bool needsHumanReview;

  /// Номер пары, если он был в документе.
  final int? number;

  /// JSON для аудита.
  Map<String, Object?> toJson() => <String, Object?>{
    'question': questionRaw,
    'answer': answerRaw,
    'confidence': confidence,
    'anchor': anchor,
    'needs_human_review': needsHumanReview,
    if (number != null) 'number': number,
  };

  @override
  String toString() =>
      'QaBlockPair(${number ?? '-'}, confidence: ${confidence.toStringAsFixed(2)}, '
      'review: $needsHumanReview)';
}

/// Строит пары по структуре документа и паттерну извлечения.
class PairingPipeline {
  /// Создаёт пайплайн.
  const PairingPipeline({
    this.confidenceThreshold = kPairingConfidenceThreshold,
  });

  /// Порог, ниже которого пара помечается `needsHumanReview`.
  final double confidenceThreshold;

  /// Строит пары; порядок — как в документе.
  List<QaBlockPair> buildPairs(
    DocumentStructureReport report,
    ExtractionPattern pattern,
  ) {
    final List<QaBlockPair> pairs;
    switch (pattern.pairingStrategy) {
      case PairingStrategy.byNumber:
        pairs = _pairByNumber(report);
      case PairingStrategy.sequential:
        pairs = _pairSequential(report);
      case PairingStrategy.columns:
        pairs = _pairColumns(report);
      case PairingStrategy.glossaryTerms:
        pairs = _pairGlossary(report);
      case PairingStrategy.tableRows:
        pairs = _pairTableRows(report);
    }
    return List<QaBlockPair>.unmodifiable(<QaBlockPair>[
      for (final QaBlockPair pair in pairs)
        _withThreshold(pair, report.rawText),
    ]);
  }

  QaBlockPair _withThreshold(QaBlockPair pair, String rawText) {
    final bool anchored = rawText.contains(pair.anchor.trim());
    final double confidence = anchored
        ? pair.confidence
        : pair.confidence * 0.5;
    return QaBlockPair(
      questionRaw: pair.questionRaw,
      answerRaw: pair.answerRaw,
      confidence: confidence,
      anchor: pair.anchor,
      needsHumanReview:
          pair.needsHumanReview || confidence < confidenceThreshold,
      number: pair.number,
    );
  }

  List<QaBlockPair> _pairByNumber(DocumentStructureReport report) {
    final int? answerKey = report.answerKeyStart;
    if (answerKey == null) return _pairSequential(report);
    final String questionBlock = report.rawText.substring(0, answerKey);
    final String answerBlock = report.rawText.substring(answerKey);
    final Map<int, String> questions = _numberedBlocks(questionBlock);
    final Map<int, String> answers = _numberedBlocks(answerBlock);
    final List<QaBlockPair> pairs = <QaBlockPair>[];
    for (final MapEntry<int, String> entry in questions.entries) {
      final String? answer = answers[entry.key];
      if (answer == null || answer.trim().isEmpty) continue;
      pairs.add(
        QaBlockPair(
          questionRaw: entry.value,
          answerRaw: answer,
          confidence: 0.95,
          anchor: answer,
          needsHumanReview: false,
          number: entry.key,
        ),
      );
    }
    // Если нумерация не совпала (вопросы без номеров в блоке ответов),
    // используем порядок: вопрос i ↔ ответ i, но с меньшей уверенностью.
    if (pairs.isEmpty && questions.isNotEmpty && answers.isNotEmpty) {
      final List<String> questionList = questions.values.toList();
      final List<String> answerList = answers.values.toList();
      final int count = questionList.length < answerList.length
          ? questionList.length
          : answerList.length;
      for (var index = 0; index < count; index++) {
        pairs.add(
          QaBlockPair(
            questionRaw: questionList[index],
            answerRaw: answerList[index],
            confidence: 0.8,
            anchor: answerList[index],
            needsHumanReview: false,
            number: index + 1,
          ),
        );
      }
    }
    return pairs;
  }

  List<QaBlockPair> _pairSequential(DocumentStructureReport report) {
    final int? answerKey = report.answerKeyStart;
    if (answerKey == null) return _pairInline(report);
    final List<String> questions = _questionLines(
      report.rawText.substring(0, answerKey),
    );
    final List<String> answers = _answerLines(
      report.rawText.substring(answerKey),
    );
    final int count = questions.length < answers.length
        ? questions.length
        : answers.length;
    return <QaBlockPair>[
      for (var index = 0; index < count; index++)
        QaBlockPair(
          questionRaw: questions[index],
          answerRaw: answers[index],
          confidence: 0.82,
          anchor: answers[index],
          needsHumanReview: false,
          number: index + 1,
        ),
    ];
  }

  List<QaBlockPair> _pairInline(DocumentStructureReport report) {
    final List<String> lines = report.rawText.split('\n');
    final List<QaBlockPair> pairs = <QaBlockPair>[];
    String? pendingQuestion;
    for (final String line in lines) {
      final String trimmed = line.trim();
      final RegExpMatch? question = RegExp(
        r'^(?:вопрос|question|q)\s*[:：]\s*(.+)$',
        caseSensitive: false,
      ).firstMatch(trimmed);
      if (question != null) {
        pendingQuestion = question.group(1)!.trim();
        continue;
      }
      final RegExpMatch? answer = RegExp(
        r'^(?:ответ|answer|a)\s*[:：]\s*(.+)$',
        caseSensitive: false,
      ).firstMatch(trimmed);
      if (answer != null && pendingQuestion != null) {
        final String answerText = answer.group(1)!.trim();
        pairs.add(
          QaBlockPair(
            questionRaw: pendingQuestion,
            answerRaw: answerText,
            confidence: 0.95,
            anchor: answerText,
            needsHumanReview: false,
            number: pairs.length + 1,
          ),
        );
        pendingQuestion = null;
      }
    }
    return pairs;
  }

  List<QaBlockPair> _pairColumns(DocumentStructureReport report) {
    final List<QaBlockPair> pairs = <QaBlockPair>[];
    for (final String line in report.rawText.split('\n')) {
      final String trimmed = line.trim();
      if (trimmed.isEmpty) continue;
      final List<String> cells;
      if (trimmed.contains('\t')) {
        cells = trimmed.split('\t').map((String cell) => cell.trim()).toList();
      } else if ('|'.allMatches(trimmed).length == 1) {
        cells = trimmed.split('|').map((String cell) => cell.trim()).toList();
      } else {
        continue;
      }
      if (cells.length != 2) continue;
      final String left = cells[0];
      final String right = cells[1];
      if (left.isEmpty || right.isEmpty) continue;
      if (RegExp(r'^:?-{3,}:?$').hasMatch(left) ||
          RegExp(r'^:?-{3,}:?$').hasMatch(right)) {
        continue;
      }
      pairs.add(
        QaBlockPair(
          questionRaw: left,
          answerRaw: right,
          confidence: 0.9,
          anchor: right,
          needsHumanReview: false,
          number: pairs.length + 1,
        ),
      );
    }
    return pairs;
  }

  List<QaBlockPair> _pairGlossary(DocumentStructureReport report) {
    return <QaBlockPair>[
      for (final GlossaryEntry entry in report.glossary)
        QaBlockPair(
          questionRaw: entry.term,
          answerRaw: entry.definition,
          confidence: 0.9,
          anchor: entry.definition,
          needsHumanReview: false,
          number: null,
        ),
    ];
  }

  List<QaBlockPair> _pairTableRows(DocumentStructureReport report) {
    final ComparisonTable? table = report.comparisonTable;
    if (table == null) return const <QaBlockPair>[];
    final List<QaBlockPair> pairs = <QaBlockPair>[];
    for (final List<String> row in table.rows) {
      if (row.length < 2) continue;
      final String rowLabel = row.first.trim();
      if (rowLabel.isEmpty) continue;
      for (var column = 1; column < row.length; column++) {
        final String value = row[column].trim();
        if (value.isEmpty || value == rowLabel) continue;
        final String header = column < table.headers.length
            ? table.headers[column].trim()
            : 'признак $column';
        pairs.add(
          QaBlockPair(
            questionRaw: '$rowLabel · $header',
            answerRaw: value,
            confidence: 0.92,
            anchor: value,
            needsHumanReview: false,
            number: pairs.length + 1,
          ),
        );
      }
    }
    return pairs;
  }

  /// Нумерованные блоки: `3. текст`, `3) текст`, `3 — текст`; продолжение —
  /// последующие непустые строки без нового номера.
  Map<int, String> _numberedBlocks(String text) {
    final Map<int, String> result = <int, String>{};
    final List<String> lines = text.split('\n');
    int? current;
    final List<String> buffer = <String>[];
    void flush() {
      if (current == null) return;
      final String value = buffer
          .join(' ')
          .replaceAll(RegExp(r'\s+'), ' ')
          .trim();
      if (value.isNotEmpty) result[current] = value;
      buffer.clear();
    }

    final RegExp numbered = RegExp(
      r'^\s*(\d+)\s*[.)]\s*(.*)$|^\s*(\d+)\s*[—–:-]\s*(.*)$',
    );
    for (final String line in lines) {
      final RegExpMatch? match = numbered.firstMatch(line);
      if (match != null) {
        flush();
        current = int.parse(match.group(1) ?? match.group(3)!);
        buffer.add(match.group(2) ?? match.group(4) ?? '');
      } else if (current != null && line.trim().isNotEmpty) {
        buffer.add(line.trim());
      } else if (current != null && line.trim().isEmpty) {
        flush();
        current = null;
      }
    }
    flush();
    return result;
  }

  List<String> _questionLines(String text) {
    final List<String> result = <String>[];
    for (final String line in text.split('\n')) {
      final String trimmed = line.trim();
      if (trimmed.isEmpty) continue;
      final RegExpMatch? match = RegExp(
        r'^\s*(?:\d+[.)]|вопрос|question|q)\s*[:：.]?\s*(.+)$',
        caseSensitive: false,
      ).firstMatch(trimmed);
      if (match != null) {
        result.add(match.group(1)!.trim());
      } else if (trimmed.endsWith('?')) {
        result.add(trimmed);
      }
    }
    return result;
  }

  List<String> _answerLines(String text) {
    final List<String> result = <String>[];
    for (final String line in text.split('\n')) {
      final String trimmed = line.trim();
      if (trimmed.isEmpty) continue;
      final RegExpMatch? match = RegExp(
        r'^\s*(?:\d+[.)]|ответ|answer|a|key)\s*[:：.]?\s*(.+)$',
        caseSensitive: false,
      ).firstMatch(trimmed);
      if (match != null) {
        result.add(match.group(1)!.trim());
      }
    }
    return result;
  }
}
