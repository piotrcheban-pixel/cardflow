import 'package:flutter_test/flutter_test.dart';

import 'package:cardflow/api/generation/acceptance/card_validator_stages.dart';
import 'package:cardflow/api/generation/validation/card_validator.dart'
    hide CardVerdict;
import 'package:cardflow/domain/generation/acceptance/answer_in_front_stage.dart';
import 'package:cardflow/domain/generation/acceptance/pipeline.dart';

AcceptanceCard _card({
  Object? front = 'Что такое импульс?',
  Object? back = 'Произведение массы на скорость.',
  Object? cardType = 'basic',
  Map<String, Object?> extra = const <String, Object?>{},
}) {
  return AcceptanceCard(<String, Object?>{
    'front': front,
    'back': back,
    'card_type': cardType,
    ...extra,
  });
}

final class _NoopBatchStage implements CardBatchAcceptanceStage {
  @override
  Future<List<CardVerdict>> evaluateBatch(
    List<AcceptanceCard> cards,
    CardBatchContext context,
  ) async {
    return List<CardVerdict>.filled(cards.length, const CardVerdict.accepted());
  }
}

void main() {
  final CardValidator validator = CardValidator(
    latexChecker: (String _) => true,
  );
  final SchemaCardStage schema = SchemaCardStage();
  final StructuralCardStage structural = StructuralCardStage(
    validator: validator,
  );

  test('валидная карточка проходит schema и structural', () async {
    expect((await schema.evaluate(_card())).isAccepted, isTrue);
    expect((await structural.evaluate(_card())).isAccepted, isTrue);
  });

  test('schema: нет front — missingRequiredField', () async {
    final CardVerdict verdict = await schema.evaluate(_card(front: null));
    expect(verdict.isAccepted, isFalse);
    expect(verdict.reason, CardReasonCode.missingRequiredField);
  });

  test('schema: лишний ключ — missingRequiredField', () async {
    final CardVerdict verdict = await schema.evaluate(
      _card(extra: <String, Object?>{'unknown_key': 1}),
    );
    expect(verdict.reason, CardReasonCode.missingRequiredField);
  });

  test('structural: неизвестный card_type — unknownCardType', () async {
    expect(
      (await schema.evaluate(_card(cardType: 'magic'))).isAccepted,
      isTrue,
    );
    final CardVerdict verdict = await structural.evaluate(
      _card(cardType: 'magic'),
    );
    expect(verdict.reason, CardReasonCode.unknownCardType);
  });

  test(
    'structural: пустой front — emptyFront (схема его пропускает)',
    () async {
      expect((await schema.evaluate(_card(front: '   '))).isAccepted, isTrue);
      final CardVerdict verdict = await structural.evaluate(
        _card(front: '   '),
      );
      expect(verdict.reason, CardReasonCode.emptyFront);
    },
  );

  test('structural: front > 500 — frontTooLong', () async {
    final CardVerdict verdict = await structural.evaluate(
      _card(front: 'а' * 501),
    );
    expect(verdict.reason, CardReasonCode.frontTooLong);
  });

  test('structural: back > 2000 — backTooLong', () async {
    final CardVerdict verdict = await structural.evaluate(
      _card(back: 'б' * 2001),
    );
    expect(verdict.reason, CardReasonCode.backTooLong);
  });

  test('structural: cloze без пропуска — clozeMissing', () async {
    final CardVerdict verdict = await structural.evaluate(
      _card(
        front: 'Импульс — это произведение массы на скорость.',
        cardType: 'cloze',
      ),
    );
    expect(verdict.reason, CardReasonCode.clozeMissing);
  });

  test('structural: корректный cloze принимается', () async {
    final CardVerdict verdict = await structural.evaluate(
      _card(
        front: 'Импульс — это {{c1::произведение}} массы на скорость.',
        cardType: 'cloze',
      ),
    );
    expect(verdict.isAccepted, isTrue);
  });

  test(
    'короткий числовой back не даёт ключевых термов — стадия молчит',
    () async {
      final AcceptanceCard card = _card(
        front: 'Импульс равен 5 кг·м/с',
        back: '5',
      );
      expect((await schema.evaluate(card)).isAccepted, isTrue);
      expect((await structural.evaluate(card)).isAccepted, isTrue);
      expect(
        (await const AnswerInFrontStage().evaluate(card)).isAccepted,
        isTrue,
      );
    },
  );

  test('answerInFront: ключевые термы back во front — отказ', () async {
    final AcceptanceCard card = _card(
      front: 'Импульс — это произведение массы на скорость?',
      back: 'произведение массы на скорость',
    );
    final CardVerdict verdict = await const AnswerInFrontStage().evaluate(card);
    expect(verdict.isRejected, isTrue);
    expect(verdict.reason, CardReasonCode.answerInFront);
  });

  test('стандартный конвейер: schema → structural → answerInFront', () {
    final CardAcceptancePipeline pipeline = buildStandardAcceptancePipeline(
      validator: validator,
    );
    expect(pipeline.stages, hasLength(3));
    expect(pipeline.stages[0], isA<SchemaCardStage>());
    expect(pipeline.stages[1], isA<StructuralCardStage>());
    expect(pipeline.stages[2], isA<AnswerInFrontStage>());
    expect(pipeline.batchStages, isEmpty);
  });

  test('стандартный конвейер принимает батч-стадию (критик P6)', () {
    final _NoopBatchStage batch = _NoopBatchStage();
    final CardAcceptancePipeline pipeline = buildStandardAcceptancePipeline(
      validator: validator,
      batchStages: <CardBatchAcceptanceStage>[batch],
    );
    expect(pipeline.stages, hasLength(3));
    expect(pipeline.batchStages.single, same(batch));
  });
}
