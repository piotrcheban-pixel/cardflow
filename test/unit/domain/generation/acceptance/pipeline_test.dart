import 'package:flutter_test/flutter_test.dart';

import 'package:tezo/api/generation/acceptance/card_validator_stages.dart';
import 'package:tezo/api/generation/acceptance/trivia_stage.dart';
import 'package:tezo/domain/generation/acceptance/pipeline.dart';
import 'package:tezo/domain/generation/card_reason_code.dart';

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

final class _RejectMarkerStage implements CardAcceptanceStage {
  _RejectMarkerStage(this.calls);

  final List<String> calls;

  @override
  Future<CardVerdict> evaluate(AcceptanceCard card) async {
    calls.add('per-card:${card.front}');
    if (card.front.contains('плохая')) {
      return const CardVerdict.rejected(CardReasonCode.notAtomic);
    }
    return const CardVerdict.accepted();
  }
}

final class _RecordingBatchStage implements CardBatchAcceptanceStage {
  _RecordingBatchStage(this.seen);

  final List<List<String>> seen;

  @override
  Future<List<CardVerdict>> evaluateBatch(
    List<AcceptanceCard> cards,
    CardBatchContext context,
  ) async {
    seen.add(<String>[for (final AcceptanceCard card in cards) card.front]);
    return List<CardVerdict>.filled(cards.length, const CardVerdict.accepted());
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

  test(
    'per-card стадии раньше батч-стадии; батч получает только выживших',
    () async {
      final List<String> calls = <String>[];
      final List<List<String>> seen = <List<String>>[];
      final CardAcceptancePipeline pipeline = CardAcceptancePipeline(
        <CardAcceptanceStage>[_RejectMarkerStage(calls)],
        batchStages: <CardBatchAcceptanceStage>[_RecordingBatchStage(seen)],
      );
      const List<AcceptanceCard> cards = <AcceptanceCard>[
        AcceptanceCard(<String, Object?>{
          'front': 'хорошая',
          'back': 'ответ',
          'card_type': 'basic',
        }),
        AcceptanceCard(<String, Object?>{
          'front': 'плохая',
          'back': 'ответ',
          'card_type': 'basic',
        }),
      ];

      final List<CardEvaluation> evaluations = await pipeline.evaluateAll(
        cards,
        const CardBatchContext(
          unitId: 'u',
          unitText: 'текст юнита',
          coverageBlock: 'покрытие',
        ),
      );

      expect(calls, <String>[
        'per-card:хорошая',
        'per-card:плохая',
      ], reason: 'per-card стадии вызваны до батч-стадии');
      expect(seen, <List<String>>[
        <String>['хорошая'],
      ], reason: 'батч-стадия получает только выживших после per-card стадий');
      expect(evaluations, hasLength(2));
      expect(evaluations.first.deterministic.isAccepted, isTrue);
      expect(evaluations.first.verdict.isAccepted, isTrue);
      expect(evaluations.last.deterministic.isRejected, isTrue);
      expect(evaluations.last.verdict.isRejected, isTrue);
      expect(evaluations.last.verdict.reason, CardReasonCode.notAtomic);
    },
  );

  test(
    'AcceptanceStageFilter: дефолт включает trivia, false — выключает',
    () async {
      final CardAcceptancePipeline byDefault =
          buildStandardAcceptancePipeline();
      expect(
        byDefault.stages.whereType<TriviaCardStage>(),
        hasLength(1),
        reason: 'дефолтный список стадий не меняется (R-INJ)',
      );
      final CardAcceptancePipeline withoutTrivia =
          buildStandardAcceptancePipeline(
            filter: const AcceptanceStageFilter(triviaEnabled: false),
          );
      expect(withoutTrivia.stages.whereType<TriviaCardStage>(), isEmpty);
      expect(withoutTrivia.stages, hasLength(byDefault.stages.length - 1));

      const AcceptanceCard trivia = AcceptanceCard(<String, Object?>{
        'front': 'Под каким номером в журнале лабораторная работа?',
        'back': '5',
        'card_type': 'basic',
      });
      expect((await byDefault.evaluate(trivia)).isRejected, isTrue);
      expect((await withoutTrivia.evaluate(trivia)).isAccepted, isTrue);
    },
  );
}
