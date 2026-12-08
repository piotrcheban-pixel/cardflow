// CF-39: якорь «Почему?» — только проверенный фрагмент своего юнита.
//
// Единица проверки: цитата, не входящая в текст юнита дословно, не становится
// якорем; имя файла не выдаётся за раздел; две разные цитаты одного юнита дают
// разные якоря и не перепутываются.
library;

import 'package:flutter_test/flutter_test.dart';

import 'package:tezo/domain/cards/card.dart';
import 'package:tezo/domain/generation/generated_card.dart';
import 'package:tezo/domain/generation/plan/unit.dart';
import 'package:tezo/domain/generation/source_anchor_text.dart';

Unit _unit({
  String text = 'Трёхфазная цепь — совокупность трёх однофазных цепей.',
  List<String> headingPath = const <String>['Лабораторная работа № 5'],
  String fileName = 'методичка.txt',
}) {
  return Unit(
    id: 'unit-1',
    fileId: fileName,
    fileName: fileName,
    headingPath: headingPath,
    pageFrom: null,
    pageTo: null,
    charStart: 0,
    charEnd: text.length,
    tokenEstimate: 0,
    mass: 1,
    kind: UnitKind.theory,
    text: text,
  );
}

GeneratedCard _card({String? excerpt}) {
  return GeneratedCard(
    front: 'Что такое трёхфазная цепь?',
    back: 'Совокупность трёх однофазных цепей.',
    cardType: CardType.basic,
    sourceExcerpt: excerpt,
  );
}

void main() {
  group('verifiedSourceAnchorText', () {
    test('дословная цитата становится якорем', () {
      const String text =
          'Трёхфазная цепь — совокупность трёх однофазных цепей. '
          'В них действуют три синусоидальные ЭДС.';
      expect(
        verifiedSourceAnchorText(
          sourceExcerpt:
              'Трёхфазная цепь — совокупность трёх однофазных цепей.',
          sourceText: text,
        ),
        'Трёхфазная цепь — совокупность трёх однофазных цепей.',
      );
    });

    test('различия только в пробелах допустимы: якорь нормализован', () {
      const String text =
          'Сила тока равна отношению напряжения к сопротивлению участка.';
      expect(
        verifiedSourceAnchorText(
          sourceExcerpt:
              'Сила  тока равна\nотношению напряжения  '
              'к сопротивлению участка.',
          sourceText: text,
        ),
        'Сила тока равна отношению напряжения к сопротивлению участка.',
      );
    });

    test('цитата, которой нет в юните, якорем не становится', () {
      expect(
        verifiedSourceAnchorText(
          sourceExcerpt: 'Этой цитаты нет в материале.',
          sourceText: 'Совсем другой текст о электрических цепях.',
        ),
        isNull,
      );
    });

    test('пустая цитата или пустой материал — якоря нет', () {
      expect(
        verifiedSourceAnchorText(sourceExcerpt: '   ', sourceText: 'текст'),
        isNull,
      );
      expect(
        verifiedSourceAnchorText(sourceExcerpt: 'цитата', sourceText: '   '),
        isNull,
      );
      expect(
        verifiedSourceAnchorText(sourceExcerpt: null, sourceText: 'текст'),
        isNull,
      );
    });
  });

  group('sourceAnchorSectionOf', () {
    test('раздел — последний реальный заголовок юнита', () {
      final Unit unit = _unit(
        headingPath: const <String>['Лабораторная работа № 5', 'Цель работы'],
      );
      expect(sourceAnchorSectionOf(unit), 'Цель работы');
    });

    test('имя файла в headingPath не выдаётся за раздел', () {
      final Unit unit = _unit(headingPath: const <String>['методичка.txt']);
      expect(sourceAnchorSectionOf(unit), isNull);
    });

    test('пустой headingPath — раздела нет', () {
      expect(
        sourceAnchorSectionOf(_unit(headingPath: const <String>[])),
        isNull,
      );
    });
  });

  group('withVerifiedSourceAnchor', () {
    test('карточка получает якорь и раздел своего юнита', () {
      final Unit unit = _unit(
        text:
            'Трёхфазная цепь — совокупность трёх однофазных цепей. '
            'В них действуют три синусоидальные ЭДС.',
        headingPath: const <String>['Лабораторная работа № 5', 'Теория'],
      );
      final GeneratedCard card = withVerifiedSourceAnchor(
        _card(excerpt: 'Трёхфазная цепь — совокупность трёх однофазных цепей.'),
        unit,
      );
      expect(
        card.sourceAnchorText,
        'Трёхфазная цепь — совокупность трёх однофазных цепей.',
      );
      expect(card.sourceAnchorSection, 'Теория');
      expect(card.sourceExcerpt, card.sourceAnchorText);
    });

    test('без достоверной цитаты карточка не меняется', () {
      final GeneratedCard card = _card(excerpt: 'Нет такой цитаты.');
      final GeneratedCard result = withVerifiedSourceAnchor(card, _unit());
      expect(result.sourceAnchorText, isNull);
      expect(result.sourceAnchorSection, isNull);
    });

    test('две карточки одного юнита получают свои разные фрагменты', () {
      final Unit unit = _unit(
        text:
            'Первый факт: ток в последовательной цепи одинаков. '
            'Второй факт: напряжение делится между резисторами.',
      );
      final GeneratedCard first = withVerifiedSourceAnchor(
        _card(excerpt: 'Первый факт: ток в последовательной цепи одинаков.'),
        unit,
      );
      final GeneratedCard second = withVerifiedSourceAnchor(
        _card(excerpt: 'Второй факт: напряжение делится между резисторами.'),
        unit,
      );
      expect(first.sourceAnchorText, isNot(second.sourceAnchorText));
      expect(
        first.sourceAnchorText,
        'Первый факт: ток в последовательной цепи одинаков.',
      );
      expect(
        second.sourceAnchorText,
        'Второй факт: напряжение делится между резисторами.',
      );
    });
  });
}
