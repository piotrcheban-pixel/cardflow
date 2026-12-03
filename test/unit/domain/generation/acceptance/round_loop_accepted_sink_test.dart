import 'package:flutter_test/flutter_test.dart';

import 'package:cardflow/api/generation/acceptance/card_validator_stages.dart';
import 'package:cardflow/domain/generation/acceptance/pipeline.dart';
import 'package:cardflow/domain/generation/acceptance/quota_contract.dart';
import 'package:cardflow/domain/generation/acceptance/round_loop.dart';
import 'package:cardflow/domain/generation/acceptance/round_result.dart';

/// P4 → persistence: принятая карточка отдаётся приёмнику **в момент
/// принятия**, а не после цикла. Без этого падение на следующей волне теряло
/// бы уже принятое (инвариант ARCH §3.5).
void main() {
  test('принятое уходит в onAccepted до завершения цикла', () async {
    final List<String> accepted = <String>[];
    final List<int> acceptedDuringGenerate = <int>[];
    final _Generator generator = _Generator(2);
    final GenerationRoundLoop loop = GenerationRoundLoop(
      quotas: GenerationQuotas(
        plannedCards: 2,
        units: const <UnitQuota>[UnitQuota(id: 'u', quota: 2)],
      ),
      generator: generator,
      pipeline: buildStandardAcceptancePipeline(),
      unitTexts: <String, String>{'u': 'Материал юнита.'},
      onAccepted: (String unitId, AcceptanceCard card, String cardId) async {
        accepted.add('$unitId:${card.front}');
        acceptedDuringGenerate.add(generator.requests.length);
        expect(cardId, isNotEmpty);
      },
    );

    final GenerationRoundResult result = await loop.run();

    expect(result.accepted, 2);
    expect(accepted, <String>['u:Вопрос u 0?', 'u:Вопрос u 1?']);
    expect(acceptedDuringGenerate, <int>[
      1,
      1,
    ], reason: 'приёмник вызван внутри первой волны, а не после цикла');
  });

  test(
    'сбой записи принятого не теряется: ошибка доходит до вызывающего',
    () async {
      final GenerationRoundLoop loop = GenerationRoundLoop(
        quotas: GenerationQuotas(
          plannedCards: 1,
          units: const <UnitQuota>[UnitQuota(id: 'u', quota: 1)],
        ),
        generator: _Generator(1),
        pipeline: buildStandardAcceptancePipeline(),
        onAccepted: (String unitId, AcceptanceCard card, String cardId) async {
          throw StateError('журнал недоступен');
        },
      );

      await expectLater(loop.run(), throwsA(isA<StateError>()));
    },
  );
}

AcceptanceCard _card(String unitId, int index) =>
    AcceptanceCard(<String, Object?>{
      'front': 'Вопрос $unitId $index?',
      'back': 'Ответ $index.',
      'card_type': 'basic',
    }, sourceUnitId: unitId);

final class _Generator implements GenerationRoundGenerator {
  _Generator(this.count);

  final int count;
  final List<RoundRequest> requests = <RoundRequest>[];

  @override
  Future<RoundReply> generate(RoundRequest request) async {
    requests.add(request);
    return RoundReply(
      units: <UnitReply>[
        for (final UnitCardRequest unit in request.units)
          UnitReply(
            unitId: unit.unitId,
            cards: <AcceptanceCard>[
              for (var index = 0; index < count; index++)
                _card(unit.unitId, index),
            ],
          ),
      ],
    );
  }
}
