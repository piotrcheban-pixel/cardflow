import 'package:flutter_test/flutter_test.dart';

import 'package:cardflow/domain/generation/card_reason_code.dart';
import 'package:cardflow/domain/generation/coverage/coverage_element.dart';
import 'package:cardflow/domain/generation/coverage/coverage_prompt.dart';
import 'package:cardflow/domain/generation/coverage/coverage_state.dart';

CoverageElement _element({
  required String id,
  required String unitId,
  required String anchor,
}) => CoverageElement(
  id: id,
  unitId: unitId,
  kind: TargetKind.definition,
  anchor: anchor,
);

void main() {
  test('cardFrontHash нормализует регистр, пробелы и пунктуацию', () {
    expect(
      cardFrontHash('  Что такое ИМПУЛЬС? '),
      cardFrontHash('что такое импульс'),
    );
    expect(cardFrontHash('Вопрос 1'), isNot(cardFrontHash('Вопрос 2')));
    expect(cardFrontHash('Вопрос 1').length, 8);
  });

  test('rejectCard хранит причину и хеш, не меняя статусы элементов', () {
    final CoverageState state = CoverageState.fromElements(<CoverageElement>[
      _element(
        id: 'e1',
        unitId: 'u1',
        anchor: 'Импульс — это произведение массы на скорость.',
      ),
    ]);
    final CoverageState after = state.rejectCard(
      unitId: 'u1',
      front: 'Что такое импульс?',
      reason: CardReasonCode.answerInQuestion,
    );

    expect(after.elements.single.status, CoverageStatus.uncovered);
    expect(after.elements.single.cardIds, isEmpty);
    expect(after.rejectionsFor('u1'), hasLength(1));
    expect(
      after.rejectionsFor('u1').single.reason,
      CardReasonCode.answerInQuestion,
    );
    expect(
      after.rejectionsFor('u1').single.frontHash,
      cardFrontHash('Что такое импульс?'),
    );
    expect(state.rejections, isEmpty, reason: 'исходное состояние неизменяемо');
  });

  test('<coverage> показывает причину и frontHash только своему юниту', () {
    CoverageState state = CoverageState.fromElements(<CoverageElement>[
      _element(id: 'e1', unitId: 'u1', anchor: 'Импульс — это мера движения.'),
      _element(
        id: 'e2',
        unitId: 'u2',
        anchor: 'Сила — это мера взаимодействия.',
      ),
    ]);
    state = state.rejectCard(
      unitId: 'u1',
      front: 'Вопрос про импульс',
      reason: CardReasonCode.emptyFront,
    );

    final String u1 = buildPromptContextBlocks(
      coverage: state,
      unitId: 'u1',
    ).coverage;
    final String u2 = buildPromptContextBlocks(
      coverage: state,
      unitId: 'u2',
    ).coverage;

    expect(u1, contains('отклонено:'));
    expect(u1, contains(cardFrontHash('Вопрос про импульс')));
    expect(u1, contains(CardReasonCode.emptyFront.wireName));
    expect(u1, contains('Импульс'));
    expect(u2, isNot(contains('отклонено:')));
    expect(u2, contains('Сила'));
  });

  test('отказ Quality Gate не исключает якорь из следующего запроса', () {
    CoverageState state = CoverageState.fromElements(<CoverageElement>[
      _element(id: 'e1', unitId: 'u1', anchor: 'Первый якорь.'),
      _element(id: 'e2', unitId: 'u1', anchor: 'Второй якорь.'),
      _element(id: 'e3', unitId: 'u1', anchor: 'Третий якорь.'),
    ]);
    state = state.rejectCard(
      unitId: 'u1',
      front: 'Плохая формулировка',
      reason: CardReasonCode.answerInQuestion,
    );

    final String block = buildPromptContextBlocks(
      coverage: state,
      unitId: 'u1',
    ).coverage;

    expect(block, contains('Первый якорь'));
    expect(block, contains('Второй якорь'));
    expect(block, contains('Третий якорь'));
  });

  test('rejections ограничены и дедуплицируются', () {
    CoverageState state = CoverageState.fromElements(const <CoverageElement>[]);
    for (var index = 0; index < 12; index++) {
      state = state.rejectCard(
        unitId: 'u1',
        front: 'Вопрос $index',
        reason: CardReasonCode.answerInQuestion,
      );
    }
    state = state.rejectCard(
      unitId: 'u1',
      front: 'Вопрос 0',
      reason: CardReasonCode.answerInQuestion,
    );

    final String block = buildPromptContextBlocks(
      coverage: state,
      unitId: 'u1',
    ).coverage;

    expect(' — answer_in_question'.allMatches(block).length, 8);
  });
}
