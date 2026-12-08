import 'package:flutter_test/flutter_test.dart';

import 'package:tezo/domain/generation/extraction/extraction_cards.dart';
import 'package:tezo/domain/generation/extraction/qa_extractor.dart';

/// GH-03: карточки дословного извлечения не проходят через нормализацию
/// контента — LaTeX и длинные ответы остаются как в документе.
void main() {
  QaExtraction extractionOf(String text) => extractQuestionAnswerPairs(text);

  test('LaTeX не нормализуется, порядок сохраняется', () {
    final String text = <String>[
      'Вопросы',
      r'1. Чему равно \(x^2\)?',
      r'2. Как вычислить \frac{a}{b}?',
      '',
      'Ответы',
      r'1. \(x^2=9\).',
      r'2. \frac{a}{b} — отношение.',
    ].join('\n');
    final QaExtraction extraction = extractionOf(text);
    final cards = extractionCardsOf(
      sourceFile: 'lab.docx',
      extraction: extraction,
    );

    expect(cards, hasLength(2));
    expect(cards.first.front, r'1. Чему равно \(x^2\)?');
    expect(cards.first.back, r'1. \(x^2=9\).');
    expect(cards[1].front, contains(r'\frac{a}{b}'));
    expect(cards[1].back, contains(r'\frac{a}{b}'));
    expect(cards.first.sourceExcerpt, cards.first.front);
    expect(cards.first.sourceFile, 'lab.docx');
    expect(cards.first.unitId, 'extract:lab.docx#0:1');
  });

  test('длинный дословный ответ не обрезается', () {
    final String longAnswer = 'Очень длинный ответ. ' * 250;
    final String text = <String>[
      'Вопросы',
      '1. Вопрос?',
      '',
      'Ответы',
      '1. $longAnswer',
    ].join('\n');
    final QaExtraction extraction = extractionOf(text);
    expect(extraction.pairs, hasLength(1));
    final cards = extractionCardsOf(
      sourceFile: 'lab.docx',
      extraction: extraction,
    );
    expect(cards.single.back.length, greaterThan(2000));
    expect(cards.single.back, contains(longAnswer.trim()));
  });
}
