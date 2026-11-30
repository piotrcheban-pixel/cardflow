import 'package:flutter_test/flutter_test.dart';

import 'package:cardflow/domain/generation/coverage/coverage_element.dart';
import 'package:cardflow/domain/generation/coverage/coverage_matcher.dart';
import 'package:cardflow/domain/generation/coverage/coverage_state.dart';

/// P3: сопоставление карточки с элементом — чистая функция без модели.
void main() {
  group('сопоставление по нормализованным термам', () {
    const String anchor = 'Импульс тела равен произведению массы на скорость';

    test('1. все термы якоря в карточке — covered', () {
      expect(
        coverageStatusForRatio(
          coverageOverlapRatio(anchor: anchor, cardText: anchor),
        ),
        CoverageStatus.covered,
      );
    });

    test('2. пересказ по части ключевых термов — partial', () {
      final double ratio = coverageOverlapRatio(
        anchor: anchor,
        cardText: 'Импульс тела зависит от массы',
      );
      expect(ratio, closeTo(0.5, 0.001));
      expect(coverageStatusForRatio(ratio), CoverageStatus.partial);
    });

    test('3. нет общих термов — uncovered, карточка не отбраковывается', () {
      final CoverageState state = CoverageState.fromElements(
        const <CoverageElement>[
          CoverageElement(
            id: 'e1',
            unitId: 'u1',
            kind: TargetKind.definition,
            anchor: anchor,
          ),
        ],
      );
      final CoverageState after = state.acceptCard(
        cardId: 'c1',
        front: 'Энергия фотона пропорциональна частоте',
        back: 'Постоянная Планка',
      );
      expect(after.elements.single.status, CoverageStatus.uncovered);
      expect(after.elements.single.cardIds, isEmpty);
    });

    test('4. совпадение только в back — covered', () {
      expect(
        coverageStatusForRatio(
          coverageOverlapRatio(anchor: anchor, cardText: 'Вопрос\n$anchor'),
        ),
        CoverageStatus.covered,
      );
    });

    test('5. порог 0.6 включительно — covered', () {
      expect(coverageStatusForRatio(0.6), CoverageStatus.covered);
    });

    test('6. порог 0.3 включительно — partial', () {
      expect(coverageStatusForRatio(0.3), CoverageStatus.partial);
      expect(coverageStatusForRatio(0.599), CoverageStatus.partial);
    });

    test('7. ниже 0.3 — uncovered', () {
      expect(coverageStatusForRatio(0.299), CoverageStatus.uncovered);
      expect(coverageStatusForRatio(0), CoverageStatus.uncovered);
    });

    test('8. стоп-слова не создают покрытия', () {
      expect(
        coverageOverlapRatio(anchor: 'Это и в на', cardText: 'это и в на'),
        0,
      );
    });

    test('9. одна карточка покрывает несколько элементов', () {
      final CoverageState state = CoverageState.fromElements(
        const <CoverageElement>[
          CoverageElement(
            id: 'e1',
            unitId: 'u1',
            kind: TargetKind.definition,
            anchor: 'Сила — это мера взаимодействия тел',
          ),
          CoverageElement(
            id: 'e2',
            unitId: 'u1',
            kind: TargetKind.definition,
            anchor: 'Сила зависит от массы и ускорения',
          ),
        ],
      );
      final CoverageState after = state.acceptCard(
        cardId: 'c1',
        front: 'Что такое сила?',
        back: 'Сила — мера взаимодействия тел, зависит от массы и ускорения.',
      );
      expect(
        after.elements.map((CoverageElement e) => e.status),
        <CoverageStatus>[CoverageStatus.covered, CoverageStatus.covered],
      );
      expect(
        after.elements.every((CoverageElement e) => e.cardIds.contains('c1')),
        isTrue,
      );
    });

    test('10. элемент требует нескольких карточек: термы объединяются', () {
      const String longAnchor =
          'Альфа бета гамма дельта эпсилон дзета эта тета йота каппа';
      final CoverageState state = CoverageState.fromElements(
        const <CoverageElement>[
          CoverageElement(
            id: 'e1',
            unitId: 'u1',
            kind: TargetKind.classification,
            anchor: longAnchor,
          ),
        ],
      );
      final CoverageState partial = state.acceptCard(
        cardId: 'c1',
        front: 'Альфа бета гамма',
        back: '',
      );
      expect(partial.elements.single.status, CoverageStatus.partial);
      final CoverageState full = partial.acceptCard(
        cardId: 'c2',
        front: 'Дельта эпсилон дзета эта',
        back: '',
      );
      expect(full.elements.single.status, CoverageStatus.covered);
      expect(full.elements.single.cardIds, <String>['c1', 'c2']);
    });

    test('11. регистр, ё/е и пробелы не мешают покрытию', () {
      expect(
        coverageStatusForRatio(
          coverageOverlapRatio(
            anchor: 'Ёмкость — это объём сосуда',
            cardText: '  ЕМКОСТЬ это ОБЪЕМ   сосуда ',
          ),
        ),
        CoverageStatus.covered,
      );
    });

    test('12. отчёт покрытия считает статусы и виды', () {
      final CoverageState state =
          CoverageState.fromCoverageUnits(const <CoverageUnit>[
            CoverageUnit(
              id: 'u1',
              title: 'Материал',
              text:
                  'Сила — это мера взаимодействия тел.\n'
                  'Энергия — это способность совершать работу.\n'
                  r'Формула: $p = m v$.',
            ),
          ]).acceptCard(
            cardId: 'c1',
            front: 'Что такое сила?',
            back: 'Сила — мера взаимодействия тел.',
          );
      final CoverageReport report = state.report;
      expect(report.total, 3);
      expect(report.covered, 1);
      expect(report.uncovered, 2);
      expect(report.partial, 0);
      expect(report.totalByKind[TargetKind.definition], 2);
      expect(report.coveredByKind[TargetKind.definition], 1);
    });
  });
}
