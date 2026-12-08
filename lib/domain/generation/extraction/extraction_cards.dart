/// Карточки дословного извлечения Q&A (GH-03).
///
/// Важно: карточка собирается **без** `CardContentValidator` — он нормализует
/// LaTeX и ограничивает длину, а пользователь просил «без изменений». Поэтому
/// здесь нет ни переписывания `\(...\)`, ни обрезки длинных вопросов.
library;

import 'package:tezo/domain/cards/card.dart';
import 'package:tezo/domain/generation/generated_card.dart';
import 'package:tezo/domain/generation/extraction/qa_extractor.dart';

/// Собирает карточки из извлечённых пар в порядке документа.
///
/// [sourceFile] — имя файла для provenance; [unitId] пары — стабильный
/// синтетический id `extract:<файл>#<номер>`, чтобы предпросмотр и черновики не
/// притворялись смысловым юнитом плана.
List<GeneratedCard> extractionCardsOf({
  required String sourceFile,
  required QaExtraction extraction,
}) {
  final List<GeneratedCard> cards = <GeneratedCard>[];
  for (final QaPair pair in extraction.pairs) {
    cards.add(
      GeneratedCard(
        front: pair.question,
        back: pair.answer,
        cardType: CardType.basic,
        sourceExcerpt: pair.question,
        sourceFile: sourceFile,
        unitId: extractedUnitId(sourceFile, pair.number, pair.workNumber),
        sourceAnchorText: pair.question,
        tags: const <String>[],
      ),
    );
  }
  return List<GeneratedCard>.unmodifiable(cards);
}

/// Стабильный id извлечённой карточки-пары (номер + работа, чтобы пары разных
/// работ с одинаковым номером не сливались).
String extractedUnitId(String sourceFile, int number, [int? workNumber]) =>
    'extract:$sourceFile#${workNumber ?? 0}:$number';
