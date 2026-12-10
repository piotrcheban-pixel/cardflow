/// Тесты анализатора структуры документа и PairingPipeline.
library;

import 'package:flutter_test/flutter_test.dart';

import 'package:tezo/core/document/document_structure_analyzer.dart';
import 'package:tezo/core/document/pairing_pipeline.dart';
import 'package:tezo/core/intent/extraction_pattern.dart';

const String _qaDocument = '''
# Вопросы
1. Что такое фотосинтез?
2. Сколько стадий у фотосинтеза?
3. Запиши закон сохранения энергии.

Ответы:
1. Фотосинтез — процесс преобразования энергии света в химическую энергию.
2. У фотосинтеза две стадии: световая и темновая.
3. E = mc^2.
''';

const String _tableDocument = '''
# Сравнение событий
| Событие | Дата | Значение |
|---|---|---|
| Битва при Гастингсе | 1066 | Нормандское завоевание |
| Открытие Америки | 1492 | Колумб |
| Полёт Гагарина | 1961 | Первый человек в космосе |
''';

const String _glossaryDocument = '''
# Глоссарий
Фотосинтез — процесс преобразования энергии света в химическую энергию.
Хлорофилл — зелёный пигмент, поглощающий свет.
''';

const String _codeDocument = '''
# Код
```dart
int add(int a, int b) {
  return a + b;
}
```
''';

const String _inlineDocument = '''
Вопрос: Что такое фотосинтез?
Ответ: Процесс преобразования энергии света.

Вопрос: Где происходит фотосинтез?
Ответ: В хлоропластах.
''';

const String _columnsDocument = '''
Термин\tОпределение
Фотосинтез\tПроцесс преобразования энергии света
Хлорофилл\tЗелёный пигмент
''';

void main() {
  final DocumentStructureAnalyzer analyzer = const DocumentStructureAnalyzer();

  group('DocumentStructureAnalyzer', () {
    test('сегменты по markdown-заголовкам', () {
      final DocumentStructureReport report = analyzer.analyze('''
# Глава 1
Первый раздел: основы.

# Глава 2
Второй раздел: формулы, F = m * a.

# Глава 3
Третий раздел: определения.
''');
      expect(report.segmentCount, 3);
      expect(report.segments[0].heading, contains('Глава 1'));
      expect(report.segments[1].heading, contains('Глава 2'));
      expect(report.segments[2].heading, contains('Глава 3'));
    });

    test('вопросы в начале, ответы в конце', () {
      final DocumentStructureReport report = analyzer.analyze(_qaDocument);
      expect(report.hasAnswerKeyAtEnd, isTrue);
      expect(
        report.detectedLayout,
        ExtractionSourceLayout.questionsFirstAnswersLast,
      );
      expect(report.detectedQuestionCount, 3);
      expect(report.detectedAnswerCount, 3);
      expect(report.answerKeyStart, isNotNull);
    });

    test('таблица сравнений', () {
      final DocumentStructureReport report = analyzer.analyze(_tableDocument);
      expect(report.hasComparisonTable, isTrue);
      expect(report.detectedLayout, ExtractionSourceLayout.comparisonTable);
      expect(report.comparisonTable, isNotNull);
      expect(report.comparisonTable!.headers.length, 3);
      expect(report.comparisonTable!.rows.length, 3);
      expect(report.comparisonTable!.isComparison, isTrue);
    });

    test('глоссарий', () {
      final DocumentStructureReport report = analyzer.analyze(
        _glossaryDocument,
      );
      expect(report.hasGlossary, isTrue);
      expect(report.detectedLayout, ExtractionSourceLayout.glossaryList);
      expect(report.glossary.length, 2);
      expect(report.glossary.first.term, 'Фотосинтез');
      expect(
        report.glossary.first.definition,
        contains('преобразования энергии света'),
      );
    });

    test('блоки кода', () {
      final DocumentStructureReport report = analyzer.analyze(_codeDocument);
      expect(report.hasCodeBlocks, isTrue);
    });

    test('inline Q/A', () {
      final DocumentStructureReport report = analyzer.analyze(_inlineDocument);
      expect(report.detectedLayout, ExtractionSourceLayout.inline);
    });

    test('две колонки', () {
      final DocumentStructureReport report = analyzer.analyze(_columnsDocument);
      expect(report.detectedLayout, ExtractionSourceLayout.sideBySideColumns);
    });

    test('поиск сегмента по заголовку', () {
      final DocumentStructureReport report = analyzer.analyze('''
# Глава 1
Основы.

# Глава 2
Формулы.

# Глава 3
Определения.
''');
      expect(report.segmentsMatchingHeading('глава 2'), <int>{2});
      expect(report.segmentsMatchingHeading('Глава 3'), <int>{3});
      expect(report.segmentsMatchingHeading('глава 99'), isEmpty);
    });

    test('устойчивость к пустому документу', () {
      final DocumentStructureReport report = analyzer.analyze('');
      expect(report.segmentCount, 1);
      expect(report.detectedLayout, isNull);
      expect(report.hasAnswerKeyAtEnd, isFalse);
    });
  });

  group('PairingPipeline', () {
    const PairingPipeline pipeline = PairingPipeline();

    test('пары по номеру для «вопросы → ответы»', () {
      final DocumentStructureReport report = analyzer.analyze(_qaDocument);
      final List<QaBlockPair> pairs = pipeline.buildPairs(
        report,
        ExtractionPattern.questionsFirstAnswersLast,
      );
      expect(pairs.length, 3);
      expect(pairs.first.number, 1);
      expect(pairs.first.questionRaw, contains('фотосинтез'));
      expect(pairs.first.answerRaw, contains('преобразования энергии света'));
      expect(pairs.first.confidence, greaterThanOrEqualTo(0.9));
      expect(pairs.first.needsHumanReview, isFalse);
      for (final QaBlockPair pair in pairs) {
        expect(report.rawText.contains(pair.answerRaw), isTrue);
      }
    });

    test('глоссарий: пары термин → определение', () {
      final DocumentStructureReport report = analyzer.analyze(
        _glossaryDocument,
      );
      final List<QaBlockPair> pairs = pipeline.buildPairs(
        report,
        const ExtractionPattern(
          layout: ExtractionSourceLayout.glossaryList,
          verbatimOnly: true,
          pairingStrategy: PairingStrategy.glossaryTerms,
        ),
      );
      expect(pairs.length, 2);
      expect(pairs.first.questionRaw, 'Фотосинтез');
      expect(pairs.first.answerRaw, contains('процесс'));
    });

    test('таблица: одна карточка на ячейку', () {
      final DocumentStructureReport report = analyzer.analyze(_tableDocument);
      final List<QaBlockPair> pairs = pipeline.buildPairs(
        report,
        const ExtractionPattern(
          layout: ExtractionSourceLayout.comparisonTable,
          verbatimOnly: true,
          pairingStrategy: PairingStrategy.tableRows,
        ),
      );
      expect(pairs.length, 6);
      expect(pairs.first.questionRaw, contains('Битва при Гастингсе'));
      expect(pairs.first.answerRaw, '1066');
    });

    test('inline Q/A', () {
      final DocumentStructureReport report = analyzer.analyze(_inlineDocument);
      final List<QaBlockPair> pairs = pipeline.buildPairs(
        report,
        const ExtractionPattern(
          layout: ExtractionSourceLayout.inline,
          verbatimOnly: true,
          pairingStrategy: PairingStrategy.sequential,
        ),
      );
      expect(pairs.length, 2);
      expect(pairs.first.questionRaw, 'Что такое фотосинтез?');
    });

    test('низкая уверенность уходит в needsHumanReview, а не в LLM', () {
      final DocumentStructureReport report = analyzer.analyze(_qaDocument);
      const PairingPipeline strict = PairingPipeline(confidenceThreshold: 0.99);
      final List<QaBlockPair> pairs = strict.buildPairs(
        report,
        ExtractionPattern.questionsFirstAnswersLast,
      );
      expect(pairs, isNotEmpty);
      expect(pairs.every((QaBlockPair pair) => pair.needsHumanReview), isTrue);
    });

    test('вопрос без ответа не образует пару', () {
      final DocumentStructureReport report = analyzer.analyze('''
# Вопросы
1. Первый вопрос?
2. Второй вопрос?
3. Третий вопрос?

Ответы:
1. Первый ответ.
3. Третий ответ.
''');
      final List<QaBlockPair> pairs = pipeline.buildPairs(
        report,
        ExtractionPattern.questionsFirstAnswersLast,
      );
      expect(pairs.length, 2);
      expect(pairs.map((QaBlockPair pair) => pair.number), <int>[1, 3]);
    });
  });
}
