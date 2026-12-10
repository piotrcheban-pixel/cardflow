/// Тесты two-phase генератора: база без reasoning + точечный repair.
library;

import 'package:flutter_test/flutter_test.dart';

import 'package:tezo/api/generation/payload_card_caller.dart';
import 'package:tezo/api/generation/unit_cards_generator.dart';
import 'package:tezo/domain/generation/acceptance/round_loop.dart';
import 'package:tezo/domain/generation/acceptance/targeted_coverage_repair.dart';
import 'package:tezo/domain/generation/coverage/coverage_element.dart';
import 'package:tezo/domain/generation/generation_request.dart';
import 'package:tezo/domain/generation/generation_result.dart';
import 'package:tezo/domain/generation/plan/unit.dart';
import 'package:tezo/domain/generation/reasoning_mode.dart';

import '../helpers/generation_fakes.dart';

void main() {
  const String unitText =
      'Импульс — это произведение массы тела на его скорость. '
      'F = m * a — второй закон Ньютона.';

  Unit unitOf(String id) => Unit(
    id: id,
    fileId: 'file.txt',
    fileName: 'file.txt',
    headingPath: <String>['Раздел', id],
    pageFrom: null,
    pageTo: null,
    charStart: 0,
    charEnd: unitText.length,
    tokenEstimate: 10,
    mass: 1,
    kind: UnitKind.theory,
    text: unitText,
  );

  Future<GenerationResult> echo(
    GenerationRequest request,
    int call,
    CardPayloadSink? sink,
  ) async {
    sink?.call(<Map<String, Object?>>[
      for (var index = 0; index < request.limit; index++)
        <String, Object?>{
          'front': 'Вопрос $index',
          'back': 'Ответ $index',
          'card_type': 'basic',
          'source_excerpt': unitText,
        },
    ], null);
    return payloadCallResult();
  }

  UnitCardsGenerator generatorOf(
    FakePayloadCardCaller caller, {
    ReasoningMode? baseReasoning,
  }) {
    return UnitCardsGenerator(
      caller: caller,
      account: testProviderAccount(modelId: 'deepseek-flash'),
      units: <String, Unit>{'u': unitOf('u')},
      concurrency: 1,
      baseReasoning: baseReasoning,
    );
  }

  test('baseReasoning=disabled: база идёт без рассуждения', () async {
    final FakePayloadCardCaller caller = FakePayloadCardCaller(
      onGenerate: (
        GenerationRequest request,
        int call,
        CardPayloadSink? sink,
      ) => echo(request, call, sink),
    );
    final UnitCardsGenerator generator = generatorOf(
      caller,
      baseReasoning: ReasoningMode.disabled,
    );
    await generator.generate(
      RoundRequest(
        round: 1,
        kind: RoundRequestKind.initial,
        units: <UnitCardRequest>[
          UnitCardRequest(unitId: 'u', requested: 2, coverageBlock: ''),
        ],
      ),
    );
    expect(caller.requests, hasLength(1));
    expect(caller.requests.single.reasoningOverride, ReasoningMode.disabled);
  });

  test(
    'точечный repair: providerDefault, limit=1, coverage одного концепта',
    () async {
      final FakePayloadCardCaller caller = FakePayloadCardCaller(
        onGenerate: (
          GenerationRequest request,
          int call,
          CardPayloadSink? sink,
        ) => echo(request, call, sink),
      );
      final UnitCardsGenerator generator = generatorOf(
        caller,
        baseReasoning: ReasoningMode.disabled,
      );
      final RoundReply reply = await generator.generate(
        RoundRequest(
          round: 2,
          kind: RoundRequestKind.coverageRepair,
          units: <UnitCardRequest>[
            UnitCardRequest(
              unitId: 'u',
              requested: 1,
              coverageBlock: 'не покрыто: definition (якорь: Импульс — это произведение массы)',
              targetedRepair: const CoverageRepairTarget(
                elementId: 'e1',
                anchor: 'Импульс — это произведение массы',
                kind: TargetKind.definition,
              ),
              repairReasoning: ReasoningMode.providerDefault,
            ),
          ],
        ),
      );
      expect(caller.requests, hasLength(1));
      final GenerationRequest request = caller.requests.single;
      expect(request.reasoningOverride, ReasoningMode.providerDefault);
      expect(request.limit, 1);
      expect(request.coverage, contains('Импульс'));
      expect(request.alreadyCreated, isNull);
      expect(reply.units.single.cards, hasLength(1));
    },
  );

  test('repair без явного режима всё равно идёт с reasoning', () async {
    final FakePayloadCardCaller caller = FakePayloadCardCaller(
      onGenerate: (
        GenerationRequest request,
        int call,
        CardPayloadSink? sink,
      ) => echo(request, call, sink),
    );
    final UnitCardsGenerator generator = generatorOf(caller);
    await generator.generate(
      RoundRequest(
        round: 1,
        kind: RoundRequestKind.coverageRepair,
        units: <UnitCardRequest>[
          UnitCardRequest(
            unitId: 'u',
            requested: 1,
            coverageBlock: 'не покрыто: formula (якорь: F = m * a)',
            targetedRepair: const CoverageRepairTarget(
              elementId: 'e2',
              anchor: 'F = m * a',
              kind: TargetKind.formula,
            ),
          ),
        ],
      ),
    );
    expect(
      caller.requests.single.reasoningOverride,
      ReasoningMode.providerDefault,
    );
  });
}
