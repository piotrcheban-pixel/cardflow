import 'package:flutter_test/flutter_test.dart';

import 'package:cardflow/domain/generation/acceptance/pipeline.dart';
import 'package:cardflow/domain/generation/card_reason_code.dart';

final class _RecordingStage implements CardAcceptanceStage {
  _RecordingStage(this.name, this.verdict, this.calls);

  final String name;
  final CardVerdict verdict;
  final List<String> calls;

  @override
  Future<CardVerdict> evaluate(AcceptanceCard card) async {
    calls.add(name);
    return verdict;
  }
}

AcceptanceCard _card() => const AcceptanceCard(<String, Object?>{
  'front': 'Что такое импульс?',
  'back': 'Произведение массы на скорость.',
  'card_type': 'basic',
});

void main() {
  test('пустой конвейер запрещён', () {
    expect(
      () => CardAcceptancePipeline(const <CardAcceptanceStage>[]),
      throwsArgumentError,
    );
  });

  test('карточка принята только после всех стадий', () async {
    final List<String> calls = <String>[];
    final CardAcceptancePipeline pipeline = CardAcceptancePipeline(
      <CardAcceptanceStage>[
        _RecordingStage('schema', const CardVerdict.accepted(), calls),
        _RecordingStage('structural', const CardVerdict.accepted(), calls),
      ],
    );

    final CardVerdict verdict = await pipeline.evaluate(_card());

    expect(verdict.isAccepted, isTrue);
    expect(calls, <String>['schema', 'structural']);
  });

  test('rejected останавливает конвейер и несёт причину', () async {
    final List<String> calls = <String>[];
    final CardAcceptancePipeline pipeline = CardAcceptancePipeline(
      <CardAcceptanceStage>[
        _RecordingStage(
          'schema',
          const CardVerdict.rejected(CardReasonCode.missingRequiredField),
          calls,
        ),
        _RecordingStage('structural', const CardVerdict.accepted(), calls),
      ],
    );

    final CardVerdict verdict = await pipeline.evaluate(_card());

    expect(verdict.isAccepted, isFalse);
    expect(verdict.reason, CardReasonCode.missingRequiredField);
    expect(calls, <String>['schema'], reason: 'следующая стадия не вызывается');
  });

  test('needsFix не считается принятой и сохраняет подсказку', () async {
    final CardAcceptancePipeline pipeline = CardAcceptancePipeline(
      <CardAcceptanceStage>[
        _RecordingStage(
          'fix',
          const CardVerdict.needsFix('Переформулируйте вопрос'),
          <String>[],
        ),
      ],
    );

    final CardVerdict verdict = await pipeline.evaluate(_card());

    expect(verdict.isAccepted, isFalse);
    expect(verdict.isNeedsFix, isTrue);
    expect(verdict.hint, 'Переформулируйте вопрос');
  });

  test('стадии вызываются строго по порядку', () async {
    final List<String> calls = <String>[];
    final CardAcceptancePipeline pipeline = CardAcceptancePipeline(
      <CardAcceptanceStage>[
        _RecordingStage('first', const CardVerdict.accepted(), calls),
        _RecordingStage('second', const CardVerdict.accepted(), calls),
        _RecordingStage('third', const CardVerdict.accepted(), calls),
      ],
    );

    await pipeline.evaluate(_card());

    expect(calls, <String>['first', 'second', 'third']);
  });

  test('payload-геттеры читают только строки', () {
    const AcceptanceCard card = AcceptanceCard(<String, Object?>{
      'front': 'Вопрос',
      'back': 'Ответ',
      'card_type': 'basic',
    });
    const AcceptanceCard broken = AcceptanceCard(<String, Object?>{
      'front': 42,
      'card_type': 7,
    });

    expect(card.front, 'Вопрос');
    expect(card.back, 'Ответ');
    expect(card.cardType, 'basic');
    expect(broken.front, '');
    expect(broken.back, '');
    expect(broken.cardType, isNull);
  });
}
