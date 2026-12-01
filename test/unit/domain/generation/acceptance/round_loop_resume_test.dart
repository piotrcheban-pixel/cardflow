// Resume-логика P4-цикла (P7.2, ADR-068 §7).
//
// Проверяется приёмка шага (группа «а»): `GenerationRoundLoop.resume(snapshot)`
// восстанавливает состояние `_RunState` из снимка — принятые карточки, остаток
// квот, серию fewFacts и глубину запросов; завершённые юниты не входят в план
// нового раунда; повторный запуск после коммита — no-op без вызовов генератора.
// Группа «б» (правило плана и фактический `<coverage>`) — ниже, в конце файла.
import 'package:flutter_test/flutter_test.dart';

import 'package:cardflow/api/generation/acceptance/card_validator_stages.dart';
import 'package:cardflow/api/generation/validation/card_validator.dart'
    hide CardVerdict;
import 'package:cardflow/domain/cards/card.dart';
import 'package:cardflow/domain/cards/content_hash.dart';
import 'package:cardflow/domain/generation/acceptance/critic_stage.dart';
import 'package:cardflow/domain/generation/acceptance/pipeline.dart';
import 'package:cardflow/domain/generation/acceptance/quota_contract.dart';
import 'package:cardflow/domain/generation/acceptance/round_loop.dart';
import 'package:cardflow/domain/generation/acceptance/round_result.dart';
import 'package:cardflow/domain/generation/coverage/coverage_element.dart';
import 'package:cardflow/domain/generation/coverage/coverage_state.dart';
import 'package:cardflow/domain/generation/generated_card.dart';
import 'package:cardflow/domain/generation/generation_job.dart';
import 'package:cardflow/domain/generation/persistence/generation_plan_snapshot.dart';
import 'package:cardflow/domain/generation/persistence/plan_card_id.dart';
import 'package:cardflow/domain/generation/persistence/plan_unit_round_update.dart';
import 'package:cardflow/domain/generation/persistence/plan_unit_status.dart';
import 'package:cardflow/domain/generation/persistence/unit_json.dart';

const String _jobId = 'job-p7-2';
final DateTime _now = DateTime.utc(2026, 12, 1, 9);

const String _unitText =
    'Импульс — это произведение массы на скорость. '
    'Сила — мера взаимодействия тел.';

typedef _ReplyBuilder = RoundReply Function(RoundRequest request, int call);

final class _Generator implements GenerationRoundGenerator {
  _Generator(this.builder);

  final _ReplyBuilder builder;
  final List<RoundRequest> requests = <RoundRequest>[];

  @override
  Future<RoundReply> generate(RoundRequest request) async {
    requests.add(request);
    return builder(request, requests.length - 1);
  }
}

final class _FakeCritic implements CardCritic {
  _FakeCritic(this.responder);

  final CriticBatchResult Function(CriticBatchRequest request, int call)
  responder;
  final List<CriticBatchRequest> requests = <CriticBatchRequest>[];

  @override
  Future<CriticBatchResult> evaluate(CriticBatchRequest request) async {
    requests.add(request);
    return responder(request, requests.length - 1);
  }
}

AcceptanceCard _replyCard(UnitCardRequest unit, int index) {
  return AcceptanceCard(<String, Object?>{
    'front': 'Вопрос ${unit.unitId} ${unit.attempt}-$index?',
    'back': 'Ответ ${unit.attempt}-$index.',
    'card_type': 'basic',
  }, sourceUnitId: unit.unitId);
}

RoundReply _allRequested(RoundRequest request) {
  return RoundReply(
    units: <UnitReply>[
      for (final UnitCardRequest unit in request.units)
        UnitReply(
          unitId: unit.unitId,
          cards: <AcceptanceCard>[
            for (var index = 0; index < unit.requested; index++)
              _replyCard(unit, index),
          ],
        ),
    ],
  );
}

RoundReply _fewFacts(RoundRequest request) {
  return RoundReply(
    units: <UnitReply>[
      for (final UnitCardRequest unit in request.units)
        UnitReply(unitId: unit.unitId, fewFacts: true),
    ],
  );
}

CardAcceptancePipeline _pipeline({CriticStage? critic}) {
  return buildStandardAcceptancePipeline(
    validator: CardValidator(latexChecker: (String _) => true),
    batchStages: <CardBatchAcceptanceStage>[?critic],
  );
}

GenerationRoundLoop _loop({
  required Map<String, int> quotas,
  required GenerationRoundGenerator generator,
  CoverageState? coverage,
  Map<String, String> unitTexts = const <String, String>{},
  CriticStage? critic,
}) {
  var planned = 0;
  for (final int quota in quotas.values) {
    planned += quota;
  }
  return GenerationRoundLoop(
    quotas: GenerationQuotas(
      plannedCards: planned,
      coverage: coverage,
      units: <UnitQuota>[
        for (final MapEntry<String, int> entry in quotas.entries)
          UnitQuota(id: entry.key, quota: entry.value),
      ],
    ),
    generator: generator,
    pipeline: _pipeline(critic: critic),
    unitTexts: unitTexts,
    critic: critic,
  );
}

PlanUnitState _unit({
  required String unitId,
  required int orderIndex,
  required int target,
  int done = 0,
  PlanUnitStatus status = PlanUnitStatus.pending,
  int attempt = 0,
  int fewFacts = 0,
  int topUp = 0,
}) {
  return PlanUnitState(
    unitId: unitId,
    orderIndex: orderIndex,
    headingPath: const <String>['Лабораторная работа № 5', 'Теория'],
    fileName: 'методичка.pdf',
    text: _unitText,
    contentHash: unitTextHash(_unitText),
    quotaTarget: target,
    quotaDone: done,
    status: status,
    attempt: attempt,
    fewFactsStreak: fewFacts,
    topUpAttempts: topUp,
    lastReason: null,
    updatedAt: _now,
  );
}

PlanAcceptedCard _accepted({
  required String unitId,
  required int index,
  int partIndex = 0,
  int attempt = 1,
  String? front,
  String? back,
}) {
  final GeneratedCard card = GeneratedCard(
    front: front ?? 'Вопрос $unitId $index?',
    back: back ?? 'Ответ $index.',
    cardType: CardType.basic,
    unitId: unitId,
    quoteRef: 'цитата',
  );
  return PlanAcceptedCard(
    unitId: unitId,
    partIndex: partIndex,
    attempt: attempt,
    cardIndex: index,
    cardId: planCardId(
      jobId: _jobId,
      unitId: unitId,
      partIndex: partIndex,
      attempt: attempt,
      cardIndex: index,
    ),
    contentHash: contentHashOf(front: card.front, back: card.back),
    card: card,
    createdAt: _now,
  );
}

GenerationPlanSnapshot _snapshot({
  required List<PlanUnitState> units,
  List<PlanAcceptedCard> cards = const <PlanAcceptedCard>[],
  CoverageState? coverage,
  GenerationJobStatus status = GenerationJobStatus.running,
}) {
  return GenerationPlanSnapshot(
    jobId: _jobId,
    status: status,
    units: units,
    coverage: coverage ?? CoverageState.empty(),
    acceptedCards: cards,
    createdAt: _now,
  );
}

GenerationPlanSnapshot _resumeFixture() {
  return _snapshot(
    units: <PlanUnitState>[
      _unit(
        unitId: 'unit:a',
        orderIndex: 0,
        target: 2,
        done: 2,
        status: PlanUnitStatus.done,
        attempt: 2,
      ),
      _unit(
        unitId: 'unit:b',
        orderIndex: 1,
        target: 3,
        done: 1,
        status: PlanUnitStatus.inProgress,
        attempt: 2,
      ),
      _unit(unitId: 'unit:c', orderIndex: 2, target: 1),
    ],
    cards: <PlanAcceptedCard>[
      _accepted(unitId: 'unit:a', index: 0, attempt: 1),
      _accepted(unitId: 'unit:a', index: 1, attempt: 2),
      _accepted(unitId: 'unit:b', index: 0, attempt: 2),
    ],
  );
}

Map<String, int> _fixtureQuotas() => <String, int>{
  'unit:a': 2,
  'unit:b': 3,
  'unit:c': 1,
};

void main() {
  group('resume: восстановление состояния', () {
    test('принятое/остаток восстановлены, done-юнит вне плана, attempt = снимок + 1', () async {
      final _Generator generator = _Generator(
        (RoundRequest request, int call) => _allRequested(request),
      );
      final GenerationRoundLoop loop = _loop(
        quotas: _fixtureQuotas(),
        generator: generator,
      );

      final GenerationRoundResult result = await loop.resume(_resumeFixture());

      expect(generator.requests, hasLength(1));
      final RoundRequest request = generator.requests.single;
      expect(request.units.map((UnitCardRequest unit) => unit.unitId), <String>[
        'unit:b',
        'unit:c',
      ], reason: 'закрытый юнит unit:a не входит в план нового раунда');
      expect(request.units.map((UnitCardRequest unit) => unit.requested), <int>[
        2,
        1,
      ], reason: 'запрашивается остаток квоты, а не вся квота');
      expect(request.units.map((UnitCardRequest unit) => unit.attempt), <int>[
        3,
        1,
      ], reason: 'после resume attempt продолжается снимком + 1');

      expect(result.accepted, 6, reason: '3 приняты до падения + 3 после');
      expect(result.acceptedByUnit, <String, int>{
        'unit:a': 2,
        'unit:b': 3,
        'unit:c': 1,
      });
      expect(result.remaining, 0);
      expect(result.remainingQuotaByUnit, <String, int>{
        'unit:a': 0,
        'unit:b': 0,
        'unit:c': 0,
      });
      expect(
        result.requestedTotal,
        3,
        reason: 'запрошено в возобновлённом отрезке, а не за прогон',
      );
      expect(result.rounds, 1);
      expect(result.generatorCalls, 1);
      expect(result.stopReason, RoundStopReason.done);

      expect(
        <String, int>{
          for (final PlanUnitRoundUpdate update in loop.planUnitUpdates)
            update.unitId: update.attempt!,
        },
        <String, int>{'unit:a': 2, 'unit:b': 3, 'unit:c': 1},
        reason: 'абсолютные значения для saveRound (P7.1)',
      );
    });

    test(
      'resume после коммита — no-op: ноль вызовов генератора и тот же accepted',
      () async {
        final GenerationPlanSnapshot done = _snapshot(
          status: GenerationJobStatus.done,
          units: <PlanUnitState>[
            _unit(
              unitId: 'unit:a',
              orderIndex: 0,
              target: 2,
              done: 2,
              status: PlanUnitStatus.done,
              attempt: 1,
            ),
          ],
          cards: <PlanAcceptedCard>[
            _accepted(unitId: 'unit:a', index: 0),
            _accepted(unitId: 'unit:a', index: 1),
          ],
        );
        final _Generator generator = _Generator(
          (RoundRequest request, int call) =>
              throw StateError('генератор не должен вызываться'),
        );
        final GenerationRoundLoop loop = _loop(
          quotas: <String, int>{'unit:a': 2},
          generator: generator,
        );

        final GenerationRoundResult result = await loop.resume(done);

        expect(generator.requests, isEmpty, reason: 'проверка по счётчику');
        expect(result.generatorCalls, 0);
        expect(result.httpCalls, 0);
        expect(result.rounds, 0);
        expect(result.accepted, 2);
        expect(result.requestedTotal, 0);
        expect(result.remaining, 0);
        expect(result.stopReason, RoundStopReason.done);
        expect(result.acceptedByUnit, <String, int>{'unit:a': 2});
      },
    );

    test(
      'fewFactsStreak восстановлен: второй fewFacts исчерпывает юнит',
      () async {
        final GenerationPlanSnapshot snapshot = _snapshot(
          units: <PlanUnitState>[
            _unit(
              unitId: 'u',
              orderIndex: 0,
              target: 2,
              status: PlanUnitStatus.inProgress,
              attempt: 1,
              fewFacts: 1,
            ),
          ],
        );
        final _Generator generator = _Generator(
          (RoundRequest request, int call) => _fewFacts(request),
        );
        final GenerationRoundLoop loop = _loop(
          quotas: <String, int>{'u': 2},
          generator: generator,
        );

        final GenerationRoundResult result = await loop.resume(snapshot);

        expect(result.accepted, 0);
        expect(result.remaining, 2);
        expect(result.exhaustedUnits, <String>['u']);
        expect(result.stopReason, RoundStopReason.exhaustedMaterial);
        expect(
          loop.planUnitUpdates.single.fewFactsStreak,
          2,
          reason: 'серия не сбрасывается: факт о материале, а не о сессии',
        );
      },
    );

    test(
      'отказы снимка попадают в rejectedByReason, yHat считается по отрезку',
      () async {
        final CoverageState coverage = CoverageState.empty()
            .rejectCard(
              unitId: 'unit:b',
              front: 'Плохая карточка про скорость',
              reason: CardReasonCode.answerInFront,
            )
            .rejectCard(
              unitId: 'unit:b',
              front: 'Вторая плохая карточка',
              reason: CardReasonCode.criticRejected,
            );
        final GenerationPlanSnapshot snapshot = _snapshot(
          units: <PlanUnitState>[
            _unit(
              unitId: 'unit:b',
              orderIndex: 0,
              target: 3,
              done: 1,
              status: PlanUnitStatus.inProgress,
              attempt: 1,
            ),
          ],
          cards: <PlanAcceptedCard>[_accepted(unitId: 'unit:b', index: 0)],
          coverage: coverage,
        );
        final _Generator generator = _Generator(
          (RoundRequest request, int call) => _allRequested(request),
        );
        final GenerationRoundLoop loop = _loop(
          quotas: <String, int>{'unit:b': 3},
          generator: generator,
        );

        final GenerationRoundResult result = await loop.resume(snapshot);

        expect(result.accepted, 3);
        expect(result.rejectedByReason, <CardReasonCode, int>{
          CardReasonCode.answerInFront: 1,
          CardReasonCode.criticRejected: 1,
        });
        expect(result.requestedTotal, 2);
        expect(result.yHat, 1.0);
      },
    );

    test(
      'resume сбрасывает criticUnreliable: каждый отрезок — свежая проверка',
      () async {
        final _FakeCritic critic = _FakeCritic((
          CriticBatchRequest request,
          int call,
        ) {
          if (call >= 3) {
            return _criticReply(
              request,
              (CriticCardInput card, int index) => CriticVerdict.ok,
            );
          }
          if (call == 0) {
            return _criticReply(
              request,
              (CriticCardInput card, int index) =>
                  index < 11 ? CriticVerdict.drop : CriticVerdict.ok,
            );
          }
          return _criticReply(
            request,
            (CriticCardInput card, int index) => CriticVerdict.drop,
          );
        });
        final CriticStage stage = CriticStage(critic: critic);
        final GenerationRoundLoop firstLoop = _loop(
          quotas: <String, int>{'u': 18},
          generator: _Generator(
            (RoundRequest request, int call) => _allRequested(request),
          ),
          unitTexts: <String, String>{'u': _unitText},
          critic: stage,
        );
        final GenerationRoundResult first = await firstLoop.run();
        expect(first.criticUnreliable, isTrue, reason: 'breaker сработал');
        final int callsBeforeResume = critic.requests.length;

        final GenerationPlanSnapshot snapshot = _snapshot(
          units: <PlanUnitState>[
            _unit(
              unitId: 'u',
              orderIndex: 0,
              target: 18,
              done: 10,
              status: PlanUnitStatus.inProgress,
              attempt: 1,
            ),
          ],
          cards: <PlanAcceptedCard>[
            for (var index = 0; index < 10; index++)
              _accepted(unitId: 'u', index: index),
          ],
        );
        final GenerationRoundLoop loop = _loop(
          quotas: <String, int>{'u': 18},
          generator: _Generator(
            (RoundRequest request, int call) => _allRequested(request),
          ),
          unitTexts: <String, String>{'u': _unitText},
          critic: stage,
        );

        final GenerationRoundResult result = await loop.resume(snapshot);

        expect(
          result.criticUnreliable,
          isFalse,
          reason: 'breaker не переносится на новый отрезок',
        );
        expect(result.criticRequests, greaterThan(0));
        expect(critic.requests.length, greaterThan(callsBeforeResume));
        expect(result.accepted, 18);
      },
    );
  });

  group('resume: отказ до запуска', () {
    test('отменённый прогон не возобновляется — ArgumentError', () async {
      final GenerationPlanSnapshot snapshot = _snapshot(
        status: GenerationJobStatus.cancelled,
        units: <PlanUnitState>[
          _unit(
            unitId: 'unit:a',
            orderIndex: 0,
            target: 2,
            done: 1,
            status: PlanUnitStatus.inProgress,
            attempt: 1,
          ),
        ],
        cards: <PlanAcceptedCard>[_accepted(unitId: 'unit:a', index: 0)],
      );
      final GenerationRoundLoop loop = _loop(
        quotas: <String, int>{'unit:a': 2},
        generator: _Generator(
          (RoundRequest request, int call) =>
              throw StateError('генератор не должен вызываться'),
        ),
      );

      await expectLater(loop.resume(snapshot), throwsArgumentError);
    });

    test('чужой план (квота не совпала со снимком) — ArgumentError', () async {
      final GenerationPlanSnapshot snapshot = _snapshot(
        units: <PlanUnitState>[
          _unit(unitId: 'unit:a', orderIndex: 0, target: 2),
        ],
      );
      final GenerationRoundLoop loop = _loop(
        quotas: <String, int>{'unit:a': 3},
        generator: _Generator(
          (RoundRequest request, int call) =>
              throw StateError('генератор не должен вызываться'),
        ),
      );

      await expectLater(loop.resume(snapshot), throwsArgumentError);
    });

    test(
      'quotaDone не равен числу принятых карточек — ArgumentError',
      () async {
        final GenerationPlanSnapshot snapshot = _snapshot(
          units: <PlanUnitState>[
            _unit(
              unitId: 'unit:a',
              orderIndex: 0,
              target: 2,
              done: 1,
              status: PlanUnitStatus.inProgress,
              attempt: 1,
            ),
          ],
        );
        final GenerationRoundLoop loop = _loop(
          quotas: <String, int>{'unit:a': 2},
          generator: _Generator(
            (RoundRequest request, int call) =>
                throw StateError('генератор не должен вызываться'),
          ),
        );

        await expectLater(loop.resume(snapshot), throwsArgumentError);
      },
    );

    test('карточка неизвестного юнита — ArgumentError', () async {
      final GenerationPlanSnapshot snapshot = _snapshot(
        units: <PlanUnitState>[
          _unit(unitId: 'unit:a', orderIndex: 0, target: 1),
        ],
        cards: <PlanAcceptedCard>[_accepted(unitId: 'ghost', index: 0)],
      );
      final GenerationRoundLoop loop = _loop(
        quotas: <String, int>{'unit:a': 1},
        generator: _Generator(
          (RoundRequest request, int call) =>
              throw StateError('генератор не должен вызываться'),
        ),
      );

      await expectLater(loop.resume(snapshot), throwsArgumentError);
    });
  });

  group('resume: правило плана и <coverage>', () {
    test('failed-юнит с остатком не запрашивается: план нового раунда его не берёт', () async {
      final GenerationPlanSnapshot snapshot = _snapshot(
        units: <PlanUnitState>[
          _unit(
            unitId: 'unit:f',
            orderIndex: 0,
            target: 2,
            status: PlanUnitStatus.failed,
            attempt: 1,
          ),
          _unit(unitId: 'unit:ok', orderIndex: 1, target: 1),
        ],
      );
      final _Generator generator = _Generator(
        (RoundRequest request, int call) => _allRequested(request),
      );
      final GenerationRoundLoop loop = _loop(
        quotas: <String, int>{'unit:f': 2, 'unit:ok': 1},
        generator: generator,
      );

      final GenerationRoundResult result = await loop.resume(snapshot);

      expect(
        generator.requests.single.units.map(
          (UnitCardRequest unit) => unit.unitId,
        ),
        <String>['unit:ok'],
        reason: 'терминальный failed-юнит не входит в план нового раунда',
      );
      expect(result.accepted, 1);
      expect(result.remaining, 2);
      expect(result.stopReason, RoundStopReason.exhaustedMaterial);
    });

    test(
      'после resume <coverage> содержит закрытые элементы и отклонённые',
      () async {
        const String rejectionFront = 'Лишняя карточка про импульс';
        final PlanAcceptedCard selected = _accepted(
          unitId: 'unit:b',
          index: 0,
          front: 'Что такое импульс?',
          back: 'Импульс — это произведение массы на скорость.',
        );
        final CoverageState coverage =
            CoverageState.fromElements(const <CoverageElement>[
                  CoverageElement(
                    id: 'cov:unit:b#0',
                    unitId: 'unit:b',
                    kind: TargetKind.definition,
                    anchor: 'Импульс — это произведение массы на скорость.',
                  ),
                  CoverageElement(
                    id: 'cov:unit:b#1',
                    unitId: 'unit:b',
                    kind: TargetKind.definition,
                    anchor: 'Сила — мера взаимодействия тел.',
                  ),
                ])
                .acceptCard(
                  cardId: selected.cardId,
                  front: selected.card.front,
                  back: selected.card.back,
                )
                .rejectCard(
                  unitId: 'unit:b',
                  front: rejectionFront,
                  reason: CardReasonCode.answerInFront,
                );
        final GenerationPlanSnapshot snapshot = _snapshot(
          units: <PlanUnitState>[
            _unit(
              unitId: 'unit:b',
              orderIndex: 0,
              target: 3,
              done: 1,
              status: PlanUnitStatus.inProgress,
              attempt: 1,
            ),
          ],
          cards: <PlanAcceptedCard>[selected],
          coverage: coverage,
        );
        final _Generator generator = _Generator(
          (RoundRequest request, int call) => _allRequested(request),
        );

        await _loop(
          quotas: <String, int>{'unit:b': 3},
          generator: generator,
        ).resume(snapshot);

        final String block =
            generator.requests.single.units.single.coverageBlock;
        expect(
          block,
          contains('покрыто: definition ×1'),
          reason: 'ранее закрытый элемент виден в <coverage> после resume',
        );
        expect(
          block,
          contains('${cardFrontHash(rejectionFront)} — answer_in_front'),
          reason: 'ранее отклонённое уходит в <coverage> из rejections',
        );
        expect(
          block,
          contains(
            'не покрыто: definition (якорь: Сила — мера взаимодействия тел.',
          ),
          reason: 'незакрытый элемент остаётся подсказкой',
        );
      },
    );
  });
}

CriticBatchResult _criticReply(
  CriticBatchRequest request,
  CriticVerdict Function(CriticCardInput card, int index) verdictFor,
) {
  return CriticBatchResult(
    items: <CriticVerdictItem>[
      for (var index = 0; index < request.cards.length; index++)
        CriticVerdictItem(
          id: request.cards[index].id,
          verdict: verdictFor(request.cards[index], index),
          reason: CriticReason.irrelevant,
          fixHint: '',
        ),
    ],
    promptTokens: request.cards.length * 10,
    completionTokens: request.cards.length * 3,
  );
}
