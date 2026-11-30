import 'package:flutter_test/flutter_test.dart';

import 'package:cardflow/domain/generation/coverage/coverage_element.dart';
import 'package:cardflow/domain/generation/coverage/coverage_prompt.dart';
import 'package:cardflow/domain/generation/coverage/coverage_state.dart';

/// P3: тест-флагман — «три определения и две карточки про одно» не покрытие.
void main() {
  const CoverageUnit unit = CoverageUnit(
    id: 'u1',
    title: 'Импульс и энергия',
    text:
        'Импульс — это произведение массы на скорость.\n'
        'Сила — это мера взаимодействия тел.\n'
        'Энергия — это способность тела совершать работу.\n'
        r'Формула: $p = m v$.'
        '\n'
        r'Закон: $F = m a$.',
  );

  test('две карточки о первом определении закрывают только первый элемент', () {
    CoverageState state = CoverageState.fromCoverageUnits(const <CoverageUnit>[
      unit,
    ]);
    expect(state.elements, hasLength(5));

    state = state.acceptCard(
      cardId: 'c1',
      front: 'Что такое импульс?',
      back: 'Импульс — это произведение массы на скорость.',
    );
    state = state.acceptCard(
      cardId: 'c2',
      front: 'Как найти импульс тела?',
      back: 'Импульс равен произведению массы и скорости.',
    );

    expect(state.elements[0].kind, TargetKind.definition);
    expect(state.elements[0].status, CoverageStatus.covered);
    expect(state.elements[0].cardIds, <String>['c1', 'c2']);
    for (final int index in <int>[1, 2, 3, 4]) {
      expect(
        state.elements[index].status,
        CoverageStatus.uncovered,
        reason: 'Элемент №$index не должен считаться покрытым',
      );
    }
  });

  test('<coverage> показывает якоря второго и третьего определения', () {
    CoverageState state = CoverageState.fromCoverageUnits(const <CoverageUnit>[
      unit,
    ]);
    state = state.acceptCard(
      cardId: 'c1',
      front: 'Что такое импульс?',
      back: 'Импульс — это произведение массы на скорость.',
    );
    final PromptContextBlocks blocks = buildPromptContextBlocks(
      coverage: state,
    );

    expect(blocks.coverage, contains('не покрыто: definition (якорь: Сила'));
    expect(blocks.coverage, contains('Энергия — это способность'));
    expect(blocks.coverage, contains('покрыто: definition ×1'));
    expect(
      blocks.coverage,
      isNot(equals('покрыто: definition ×1')),
      reason: 'Непокрытые элементы обязаны попасть в блок, а не только вид',
    );
  });
}
