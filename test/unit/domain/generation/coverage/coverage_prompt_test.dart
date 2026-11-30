import 'package:flutter_test/flutter_test.dart';

import 'package:cardflow/domain/generation/coverage/coverage_element.dart';
import 'package:cardflow/domain/generation/coverage/coverage_prompt.dart';
import 'package:cardflow/domain/generation/coverage/coverage_state.dart';
import 'package:cardflow/domain/generation/token_estimator.dart';

/// P3: компактный блок `<coverage>` и предел `<already_created>`.
void main() {
  const TokenEstimator estimator = TokenEstimator();

  CoverageElement element({
    required String id,
    required TargetKind kind,
    required String anchor,
    CoverageStatus status = CoverageStatus.uncovered,
    List<String> cardIds = const <String>[],
  }) => CoverageElement(
    id: id,
    unitId: 'u1',
    kind: kind,
    anchor: anchor,
    status: status,
    cardIds: cardIds,
  );

  test('формат: не покрыто / частично / покрыто, покрытые — счётчиками', () {
    final CoverageState state = CoverageState.fromElements(<CoverageElement>[
      element(
        id: 'e1',
        kind: TargetKind.formula,
        anchor: r'Формула: $p = m v$.',
      ),
      element(id: 'e2', kind: TargetKind.numeric, anchor: 'Давление 101 кПа.'),
      element(
        id: 'e3',
        kind: TargetKind.definition,
        anchor: 'Сила — это мера взаимодействия.',
        status: CoverageStatus.partial,
        cardIds: <String>['c1'],
      ),
      element(
        id: 'e4',
        kind: TargetKind.definition,
        anchor: 'Энергия — это способность совершать работу.',
        status: CoverageStatus.covered,
        cardIds: <String>['c1', 'c2'],
      ),
      element(
        id: 'e5',
        kind: TargetKind.definition,
        anchor: 'Работа — это мера изменения энергии.',
        status: CoverageStatus.covered,
        cardIds: <String>['c3'],
      ),
      element(
        id: 'e6',
        kind: TargetKind.relation,
        anchor: 'Температура влияет на давление.',
        status: CoverageStatus.covered,
        cardIds: <String>['c3'],
      ),
    ]);

    final String block = buildPromptContextBlocks(coverage: state).coverage;

    expect(block, startsWith('не покрыто: formula (якорь: Формула: '));
    expect(block, contains('), numeric (якорь: Давление 101 кПа.)'));
    expect(block, contains('; частично: definition (якорь: Сила'));
    expect(block, contains('; покрыто: definition ×2, relation ×1'));
  });

  test('якорь в блоке обрезается до 60 символов', () {
    final String longAnchor =
        'Очень длинное определение величины, которое продолжается и '
        'продолжается, чтобы превысить шестьдесят символов.';
    final CoverageState state = CoverageState.fromElements(<CoverageElement>[
      element(id: 'e1', kind: TargetKind.definition, anchor: longAnchor),
    ]);
    final String block = buildPromptContextBlocks(coverage: state).coverage;
    final int start = block.indexOf('якорь: ') + 'якорь: '.length;
    final int end = block.indexOf(')', start);
    final String shown = block.substring(start, end);
    expect(shown.length, lessThanOrEqualTo(60));
    expect(shown.endsWith('…'), isTrue);
  });

  test('не больше 30 непокрытых/частичных элементов', () {
    final CoverageState state = CoverageState.fromElements(<CoverageElement>[
      for (var index = 0; index < 35; index++)
        element(
          id: 'e$index',
          kind: TargetKind.values[index % TargetKind.values.length],
          anchor: 'Определение номер $index — это тестовый якорь.',
        ),
    ]);
    final String block = buildPromptContextBlocks(coverage: state).coverage;
    expect('(якорь:'.allMatches(block).length, 30);
  });

  test('40 принятых карточек: блок не больше 1200 токен-эквивалентов', () {
    final List<CoverageElement> elements = <CoverageElement>[
      for (var index = 0; index < 40; index++)
        element(
          id: 'e$index',
          kind: TargetKind.values[index % TargetKind.values.length],
          anchor:
              'Определение $index: очень длинная якорная фраза, которая '
              'проверяет бюджет блока покрытия при сорока принятых карточках.',
        ),
    ];
    CoverageState state = CoverageState.fromElements(elements);
    for (var index = 0; index < 10; index++) {
      state = state.acceptCard(
        cardId: 'c$index',
        front: 'Определение $index',
        back: 'Очень длинная якорная фраза',
      );
    }
    final PromptContextBlocks blocks = buildPromptContextBlocks(
      coverage: state,
      createdFronts: <String>[
        for (var index = 0; index < 40; index++)
          'Вопрос принятой карточки $index',
      ],
    );
    expect(estimator.estimate(blocks.coverage), lessThanOrEqualTo(1200));
    final int combined =
        estimator.estimate(blocks.coverage) +
        estimator.estimate(blocks.alreadyCreated);
    expect(combined, lessThanOrEqualTo(1200));
  });

  test(
    'already_created: до 80 front-ов по 80 символов, приоритет у uncovered',
    () {
      final CoverageState state = CoverageState.fromElements(<CoverageElement>[
        for (var index = 0; index < 5; index++)
          element(
            id: 'e$index',
            kind: TargetKind.definition,
            anchor: 'Определение $index — это тестовый якорь.',
          ),
      ]);
      final List<String> fronts = <String>[
        for (var index = 0; index < 100; index++) 'В${'о' * 200}прос $index',
      ];
      final PromptContextBlocks blocks = buildPromptContextBlocks(
        coverage: state,
        createdFronts: fronts,
      );
      final List<String> lines = blocks.alreadyCreated.split('\n');
      expect(lines.length, lessThanOrEqualTo(80));
      for (final String line in lines) {
        expect(line, startsWith('- '));
        expect(line.substring(2).length, lessThanOrEqualTo(80));
      }
      expect(blocks.coverage, isNotEmpty, reason: 'uncovered имеет приоритет');
      final int combined =
          estimator.estimate(blocks.coverage) +
          estimator.estimate(blocks.alreadyCreated);
      expect(combined, lessThanOrEqualTo(1200));
    },
  );

  test('пустое состояние — пустые блоки', () {
    final PromptContextBlocks blocks = buildPromptContextBlocks(
      coverage: CoverageState.empty(),
    );
    expect(blocks.coverage, isEmpty);
    expect(blocks.alreadyCreated, isEmpty);
  });
}
