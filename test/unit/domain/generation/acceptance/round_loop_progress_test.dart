// P4 → P7.3: цикл отдаёт персистентности карточки/покрытие/статусы по ходу
// (ADR-076), а отмена прерывает прогон до следующего запроса.
import 'package:flutter_test/flutter_test.dart';

import 'package:cardflow/api/generation/acceptance/card_validator_stages.dart';
import 'package:cardflow/domain/generation/acceptance/pipeline.dart';
import 'package:cardflow/domain/generation/acceptance/quota_contract.dart';
import 'package:cardflow/domain/generation/acceptance/round_loop.dart';
import 'package:cardflow/domain/generation/acceptance/round_progress.dart';
import 'package:cardflow/domain/generation/acceptance/round_result.dart';
import 'package:cardflow/domain/generation/coverage/coverage_element.dart';
import 'package:cardflow/domain/generation/coverage/coverage_state.dart';
import 'package:cardflow/domain/generation/generation_error.dart';

const String _unitId = 'u';
const String _unitText = 'Импульс — это произведение массы на скорость.';

final class _Generator implements GenerationRoundGenerator {
  _Generator(this.cardsForCall);

  final int Function(int call, UnitCardRequest request) cardsForCall;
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
              for (
                var index = 0;
                index < cardsForCall(requests.length - 1, unit);
                index++
              )
                AcceptanceCard(<String, Object?>{
                  'front': 'Что такое импульс?',
                  'back': 'Импульс — это произведение массы на скорость.',
                  'card_type': 'basic',
                }, sourceUnitId: unit.unitId),
            ],
          ),
      ],
    );
  }
}

CoverageState _coverage() => CoverageState.fromElements(const <CoverageElement>[
  CoverageElement(
    id: 'cov:u#0',
    unitId: _unitId,
    kind: TargetKind.definition,
    anchor: _unitText,
  ),
]);

GenerationQuotas _quotas({int planned = 2}) => GenerationQuotas(
  plannedCards: planned,
  coverage: _coverage(),
  units: <UnitQuota>[UnitQuota(id: _unitId, quota: planned)],
);

String _cardId(String unitId, int attempt, int index) =>
    'p7:job|$unitId|0|$attempt|$index';

void main() {
  test('после ответа юнита отдаёт карточки, покрытие и id плана', () async {
    final List<UnitRoundProgress> progress = <UnitRoundProgress>[];
    final List<RoundCheckpoint> checkpoints = <RoundCheckpoint>[];
    final _Generator generator = _Generator(
      (int call, UnitCardRequest request) => request.requested,
    );
    final GenerationRoundLoop loop = GenerationRoundLoop(
      quotas: _quotas(),
      generator: generator,
      pipeline: buildStandardAcceptancePipeline(),
      unitTexts: const <String, String>{_unitId: _unitText},
      cardIdFactory: _cardId,
      onUnitProgress: (UnitRoundProgress value) async => progress.add(value),
      onCheckpoint: (RoundCheckpoint value) async => checkpoints.add(value),
    );

    final GenerationRoundResult result = await loop.run();

    expect(result.accepted, 2);
    expect(progress, hasLength(1));
    final UnitRoundProgress unit = progress.single;
    expect(unit.unitId, _unitId);
    expect(unit.partIndex, 0);
    expect(unit.attempt, 1);
    expect(unit.cardIds, <String>[
      _cardId(_unitId, 1, 0),
      _cardId(_unitId, 1, 1),
    ]);
    expect(unit.coverageUpdates, hasLength(1));
    expect(unit.coverageUpdates.single.id, 'cov:u#0');
    expect(unit.coverageUpdates.single.status, CoverageStatus.covered);
    expect(
      unit.coverageUpdates.single.cardIds,
      unit.cardIds,
      reason: 'покрытие ссылается на те же карточки, что пишет store',
    );
    expect(unit.rejections, isEmpty);

    expect(checkpoints, hasLength(1));
    final RoundCheckpoint checkpoint = checkpoints.single;
    expect(checkpoint.round, 1);
    expect(checkpoint.accepted, 2);
    expect(checkpoint.acceptedByUnit, <String, int>{_unitId: 2});
    expect(checkpoint.remainingQuotaByUnit, <String, int>{_unitId: 0});
    expect(
      checkpoint.updates.single.attempt,
      1,
      reason: 'абсолютная глубина попыток уходит в saveRoundCheckpoint',
    );
  });

  test('чекпойнт пишется после каждой волны, а не только в конце', () async {
    final List<int> checkpoints = <int>[];
    final _Generator generator = _Generator(
      (int call, UnitCardRequest request) =>
          call == 0 ? (request.requested < 1 ? 0 : 1) : request.requested,
    );
    final GenerationRoundLoop loop = GenerationRoundLoop(
      quotas: _quotas(planned: 2),
      generator: generator,
      pipeline: buildStandardAcceptancePipeline(),
      unitTexts: const <String, String>{_unitId: _unitText},
      onCheckpoint: (RoundCheckpoint value) async =>
          checkpoints.add(value.accepted),
    );

    final GenerationRoundResult result = await loop.run();

    expect(result.accepted, 2);
    expect(generator.requests, hasLength(2));
    expect(checkpoints, <int>[
      1,
      2,
    ], reason: 'после волны 1 сохранено принятое, после волны 2 — итог');
  });

  test('отмена до старта не вызывает генератор', () async {
    final _Generator generator = _Generator(
      (int call, UnitCardRequest request) => request.requested,
    );
    final GenerationRoundLoop loop = GenerationRoundLoop(
      quotas: _quotas(),
      generator: generator,
      pipeline: buildStandardAcceptancePipeline(),
      isCancelled: () => true,
    );

    await expectLater(
      loop.run(),
      throwsA(
        isA<GenerationException>().having(
          (GenerationException error) => error.code,
          'code',
          GenerationErrorCode.cancelled,
        ),
      ),
    );
    expect(generator.requests, isEmpty);
  });

  test('отмена после волны прерывает цикл без второго запроса', () async {
    var cancelled = false;
    final _Generator generator = _Generator((
      int call,
      UnitCardRequest request,
    ) {
      cancelled = true;
      return 1;
    });
    final GenerationRoundLoop loop = GenerationRoundLoop(
      quotas: _quotas(planned: 4),
      generator: generator,
      pipeline: buildStandardAcceptancePipeline(),
      isCancelled: () => cancelled,
    );

    await expectLater(
      loop.run(),
      throwsA(
        isA<GenerationException>().having(
          (GenerationException error) => error.code,
          'code',
          GenerationErrorCode.cancelled,
        ),
      ),
    );
    expect(
      generator.requests,
      hasLength(1),
      reason: 'отмена проверена до следующей волны, а не после прогона',
    );
  });
}
