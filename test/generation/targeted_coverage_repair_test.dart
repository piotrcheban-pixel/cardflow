/// Тесты Targeted Coverage-Repair в GenerationRoundLoop (сессия 4).
library;

import 'package:flutter_test/flutter_test.dart';

import 'package:tezo/api/generation/acceptance/card_validator_stages.dart';
import 'package:tezo/api/generation/validation/card_validator.dart'
    hide CardVerdict;
import 'package:tezo/core/intent/filter_mask.dart';
import 'package:tezo/domain/generation/acceptance/pipeline.dart';
import 'package:tezo/domain/generation/acceptance/quota_contract.dart';
import 'package:tezo/domain/generation/acceptance/round_loop.dart';
import 'package:tezo/domain/generation/acceptance/round_result.dart';
import 'package:tezo/domain/generation/acceptance/targeted_coverage_repair.dart';
import 'package:tezo/domain/generation/coverage/coverage_element.dart';
import 'package:tezo/domain/generation/coverage/coverage_state.dart';
import 'package:tezo/domain/generation/reasoning_mode.dart';

final class _Generator implements GenerationRoundGenerator {
  _Generator(this.builder);

  final RoundReply Function(RoundRequest request) builder;
  final List<RoundRequest> requests = <RoundRequest>[];

  @override
  Future<RoundReply> generate(RoundRequest request) async {
    requests.add(request);
    return builder(request);
  }
}

AcceptanceCard _card(String front, {String back = 'Ответ'}) {
  return AcceptanceCard(<String, Object?>{
    'front': front,
    'back': back,
    'card_type': 'basic',
  });
}

RoundReply _reply(RoundRequest request) {
  return RoundReply(
    units: <UnitReply>[
      for (final UnitCardRequest unit in request.units)
        UnitReply(
          unitId: unit.unitId,
          cards: <AcceptanceCard>[
            if (request.kind == RoundRequestKind.coverageRepair)
              _card('Точечный вопрос по ${unit.targetedRepair!.elementId}')
            else
              for (var index = 0; index < unit.requested; index++)
                _card('Базовый вопрос ${unit.unitId} $index'),
          ],
        ),
    ],
  );
}

CoverageState _coverage(List<CoverageElement> elements) =>
    CoverageState.fromElements(elements);

GenerationQuotas _quotas(int cards, CoverageState coverage) {
  return GenerationQuotas(
    plannedCards: cards,
    coverage: coverage,
    units: <UnitQuota>[UnitQuota(id: 'u', quota: cards)],
  );
}

CardAcceptancePipeline _pipeline() {
  return buildStandardAcceptancePipeline(
    validator: CardValidator(latexChecker: (String _) => true),
  );
}

const TargetedCoverageRepairSettings _enabled = TargetedCoverageRepairSettings(
  enabled: true,
  maxTargets: 4,
  maxOvershoot: 4,
  baseReasoning: ReasoningMode.disabled,
);

void main() {
  test('дефицит после полной квоты: один микро-добор и overshoot', () async {
    final CoverageState coverage = _coverage(const <CoverageElement>[
      CoverageElement(
        id: 'e1',
        unitId: 'u',
        kind: TargetKind.definition,
        anchor: 'Импульс — это произведение массы на скорость.',
      ),
    ]);
    final _Generator generator = _Generator(_reply);
    final GenerationRoundResult result = await GenerationRoundLoop(
      quotas: _quotas(1, coverage),
      generator: generator,
      pipeline: _pipeline(),
      targetedCoverageRepair: _enabled,
    ).run();

    expect(generator.requests, hasLength(2));
    expect(generator.requests.first.kind, RoundRequestKind.initial);
    expect(generator.requests.last.kind, RoundRequestKind.coverageRepair);
    final UnitCardRequest repair = generator.requests.last.units.single;
    expect(repair.requested, 1);
    expect(repair.targetedRepair, isNotNull);
    expect(repair.targetedRepair!.elementId, 'e1');
    expect(repair.repairReasoning, ReasoningMode.providerDefault);
    expect(repair.coverageBlock, contains('definition'));
    expect(repair.coverageBlock, contains('Импульс'));
    expect(repair.coverageBlock, contains('не покрыто'));
    expect(repair.coverageBlock, isNot(contains('покрыто: definition ×')));

    expect(result.accepted, 2, reason: 'overshoot разрешён на 1 карточку');
    expect(result.coverageRepairTargets, 1);
    expect(result.coverageRepairRequests, 1);
    expect(result.coverageRepairAccepted, 1);
    expect(result.coverageRepairDropped, 0);
  });

  test('FilterMask исключает numeric из целей ремонта', () async {
    final CoverageState coverage = _coverage(const <CoverageElement>[
      CoverageElement(
        id: 'e1',
        unitId: 'u',
        kind: TargetKind.definition,
        anchor: 'Импульс — это произведение массы на скорость.',
      ),
      CoverageElement(
        id: 'e2',
        unitId: 'u',
        kind: TargetKind.numeric,
        anchor: 'Скорость света 299 792 458 м/с.',
      ),
    ]);
    final _Generator generator = _Generator(_reply);
    final GenerationRoundResult result = await GenerationRoundLoop(
      quotas: _quotas(1, coverage),
      generator: generator,
      pipeline: _pipeline(),
      targetedCoverageRepair: const TargetedCoverageRepairSettings(
        enabled: true,
        maxTargets: 4,
        maxOvershoot: 4,
        filterMask: FilterMask(
          excludedFromGoldPlan: <ConceptType>{ConceptType.numeric},
        ),
      ),
    ).run();

    expect(result.coverageRepairTargets, 1);
    final UnitCardRequest repair = generator.requests.last.units.single;
    expect(repair.targetedRepair!.elementId, 'e1');
    expect(repair.coverageBlock, isNot(contains('numeric')));
  });

  test('maxOvershoot=0: при полной квоте ремонт не запускается', () async {
    final CoverageState coverage = _coverage(const <CoverageElement>[
      CoverageElement(
        id: 'e1',
        unitId: 'u',
        kind: TargetKind.definition,
        anchor: 'Импульс — это произведение массы на скорость.',
      ),
    ]);
    final _Generator generator = _Generator(_reply);
    final GenerationRoundResult result = await GenerationRoundLoop(
      quotas: _quotas(1, coverage),
      generator: generator,
      pipeline: _pipeline(),
      targetedCoverageRepair: const TargetedCoverageRepairSettings(
        enabled: true,
        maxOvershoot: 0,
      ),
    ).run();

    expect(generator.requests, hasLength(1));
    expect(result.coverageRepairRequests, 0);
    expect(result.accepted, 1);
  });

  test('выключенный шов не меняет поведение baseline', () async {
    final CoverageState coverage = _coverage(const <CoverageElement>[
      CoverageElement(
        id: 'e1',
        unitId: 'u',
        kind: TargetKind.definition,
        anchor: 'Импульс — это произведение массы на скорость.',
      ),
    ]);
    final _Generator generator = _Generator(_reply);
    final GenerationRoundResult result = await GenerationRoundLoop(
      quotas: _quotas(1, coverage),
      generator: generator,
      pipeline: _pipeline(),
    ).run();

    expect(generator.requests, hasLength(1));
    expect(result.coverageRepairRequests, 0);
    expect(result.accepted, 1);
    expect(result.generatorCalls, 1);
  });

  test('coverageConceptRefs сохраняет id и вид элемента', () {
    final List<ConceptRef> refs = coverageConceptRefs(const <CoverageElement>[
      CoverageElement(
        id: 'e1',
        unitId: 'u',
        kind: TargetKind.formula,
        anchor: 'F = m * a',
      ),
      CoverageElement(
        id: 'e2',
        unitId: 'u',
        kind: TargetKind.relation,
        anchor: 'Масса зависит от объёма',
      ),
    ]);
    expect(refs.map((c) => c.id), <String>['e1', 'e2']);
    expect(refs.first.type, ConceptType.formula);
    expect(refs.last.type, ConceptType.relation);
    expect(refs.last.isBroad, isTrue);
  });
}
