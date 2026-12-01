import 'package:flutter_test/flutter_test.dart';

import 'package:cardflow/api/generation/acceptance/card_validator_stages.dart';
import 'package:cardflow/api/generation/validation/card_validator.dart'
    hide CardVerdict;
import 'package:cardflow/domain/generation/acceptance/critic_stage.dart';
import 'package:cardflow/domain/generation/acceptance/pipeline.dart';
import 'package:cardflow/domain/generation/acceptance/quota_contract.dart';
import 'package:cardflow/domain/generation/acceptance/round_loop.dart';
import 'package:cardflow/domain/generation/acceptance/round_result.dart';

typedef _Responder = CriticBatchResult Function(
  CriticBatchRequest request,
  int call,
);
typedef _ReplyBuilder = RoundReply Function(RoundRequest request, int call);

/// Детерминированный фейк критика (P6): без сети и реальной модели.
final class _FakeCritic implements CardCritic {
  _FakeCritic(this.responder);

  final _Responder responder;
  final List<CriticBatchRequest> requests = <CriticBatchRequest>[];

  @override
  Future<CriticBatchResult> evaluate(CriticBatchRequest request) async {
    requests.add(request);
    return responder(request, requests.length - 1);
  }
}

final class _Generator implements GenerationRoundGenerator {
  _Generator(this.builder);

  final _ReplyBuilder builder;
  final List<RoundRequest> requests = <RoundRequest>[];
  final List<RoundReply> replies = <RoundReply>[];

  @override
  Future<RoundReply> generate(RoundRequest request) async {
    requests.add(request);
    final RoundReply reply = builder(request, requests.length - 1);
    replies.add(reply);
    return reply;
  }
}

CriticBatchResult _reply(
  CriticBatchRequest request,
  CriticVerdict Function(CriticCardInput card, int index) verdictFor, {
  CriticReason reason = CriticReason.irrelevant,
  String Function(CriticCardInput card, int index)? hintFor,
}) {
  return CriticBatchResult(
    items: <CriticVerdictItem>[
      for (var index = 0; index < request.cards.length; index++)
        CriticVerdictItem(
          id: request.cards[index].id,
          verdict: verdictFor(request.cards[index], index),
          reason: reason,
          fixHint: hintFor?.call(request.cards[index], index) ?? '',
        ),
    ],
    promptTokens: request.cards.length * 10,
    completionTokens: request.cards.length * 3,
  );
}

AcceptanceCard _card(String unitId, int call, int index) {
  return AcceptanceCard(<String, Object?>{
    'front': 'Вопрос $unitId $call-$index?',
    'back': 'Ответ $call-$index.',
    'card_type': 'basic',
  }, sourceUnitId: unitId);
}

RoundReply _replyAll(RoundRequest request, int call, {int? count}) {
  return RoundReply(
    units: <UnitReply>[
      for (final UnitCardRequest unit in request.units)
        UnitReply(
          unitId: unit.unitId,
          cards: <AcceptanceCard>[
            for (var index = 0; index < (count ?? unit.requested); index++)
              _card(unit.unitId, call, index),
          ],
        ),
    ],
  );
}

GenerationQuotas _quotas(int planned) {
  return GenerationQuotas(
    plannedCards: planned,
    units: <UnitQuota>[UnitQuota(id: 'u', quota: planned)],
  );
}

CardAcceptancePipeline _pipeline(CriticStage critic) {
  return buildStandardAcceptancePipeline(
    validator: CardValidator(latexChecker: (String _) => true),
    batchStages: <CardBatchAcceptanceStage>[critic],
  );
}

GenerationRoundLoop _loop({
  required int planned,
  required _Generator generator,
  required CriticStage critic,
}) {
  return GenerationRoundLoop(
    quotas: _quotas(planned),
    generator: generator,
    pipeline: _pipeline(critic),
    unitTexts: const <String, String>{
      'u':
          'Импульс — это произведение массы на скорость. '
          'Сила — мера взаимодействия тел.',
    },
    critic: critic,
  );
}

void main() {
  test('малый прогон (план 10): критик не вызывается, принято 10', () async {
    final _FakeCritic critic = _FakeCritic(
      (request, call) => throw StateError('критик не должен вызываться'),
    );
    final CriticStage stage = CriticStage(critic: critic);
    final _Generator generator = _Generator(
      (request, call) => _replyAll(request, call),
    );

    final GenerationRoundResult result = await _loop(
      planned: 10,
      generator: generator,
      critic: stage,
    ).run();

    expect(critic.requests, isEmpty);
    expect(result.accepted, 10);
    expect(result.criticRequests, 0);
    expect(result.criticUnreliable, isFalse);
  });

  test(
    'по настройке forceSmallRuns критик работает и на малом прогоне',
    () async {
      final _FakeCritic critic = _FakeCritic(
        (request, call) => _reply(request, (card, index) => CriticVerdict.ok),
      );
      final CriticStage stage = CriticStage(
        critic: critic,
        settings: const CriticSettings(forceSmallRuns: true),
      );
      final _Generator generator = _Generator(
        (request, call) => _replyAll(request, call),
      );

      final GenerationRoundResult result = await _loop(
        planned: 10,
        generator: generator,
        critic: stage,
      ).run();

      expect(critic.requests, hasLength(1));
      expect(result.accepted, 10);
      expect(result.criticRequests, 1);
    },
  );

  test('8 drop при modelRate = 1.0: слоты вернулись, добор просит 8, '
      'фейк снова отдаёт 50, итог 50', () async {
    final _FakeCritic critic = _FakeCritic((request, call) {
      if (call == 0) {
        return _reply(
          request,
          (card, index) => index < 8 ? CriticVerdict.drop : CriticVerdict.ok,
          reason: CriticReason.irrelevant,
        );
      }
      if (call == 1) {
        return _reply(
          request,
          (card, index) => CriticVerdict.drop,
          reason: CriticReason.irrelevant,
        );
      }
      return _reply(request, (card, index) => CriticVerdict.ok);
    });
    final CriticStage stage = CriticStage(critic: critic);
    final _Generator generator = _Generator(
      (request, call) => request.kind == RoundRequestKind.repair
          ? _replyAll(request, call)
          : _replyAll(request, call, count: 50),
    );

    final GenerationRoundResult result = await _loop(
      planned: 50,
      generator: generator,
      critic: stage,
    ).run();

    expect(generator.requests.map((RoundRequest r) => r.requestedCards), <int>[
      50,
      8,
    ], reason: 'добор запрашивает ровно вернувшиеся слоты');
    expect(result.accepted, 50);
    expect(result.rounds, 2);
    expect(result.shortfall, 0);
    expect(result.stopReason, RoundStopReason.done);
    expect(result.criticDropped, 8);
    expect(result.rejectedByReason[CardReasonCode.criticRejected], 8);
    expect(result.roundYields.first.acceptedCards, 42);
    expect(
      result.roundYields.first.modelRate,
      1.0,
      reason: 'модель отдала все 50, отказ семантический, не сбой модели',
    );
    expect(generator.replies.first.units.single.cards, hasLength(50));
    expect(
      generator.replies[1].units.single.cards,
      hasLength(50),
      reason: 'фейковый добор снова отдаёт 50, принято только 8',
    );
  });

  test('drop подтверждён: слот возвращён, карточка не принята', () async {
    final _FakeCritic critic = _FakeCritic((request, call) {
      if (call == 0) {
        return _reply(
          request,
          (card, index) => index < 4 ? CriticVerdict.drop : CriticVerdict.ok,
        );
      }
      if (call == 1) {
        return _reply(request, (card, index) => CriticVerdict.drop);
      }
      return _reply(request, (card, index) => CriticVerdict.ok);
    });
    final CriticStage stage = CriticStage(critic: critic);
    final _Generator generator = _Generator(
      (request, call) => _replyAll(request, call),
    );

    final GenerationRoundResult result = await _loop(
      planned: 18,
      generator: generator,
      critic: stage,
    ).run();

    expect(generator.requests.map((RoundRequest r) => r.requestedCards), <int>[
      18,
      4,
    ], reason: '4 слота вернулись в план и ушли в добор');
    expect(result.roundYields.first.acceptedCards, 14);
    expect(result.criticDropped, 4);
    expect(result.rejectedByReason[CardReasonCode.criticRejected], 4);
    expect(result.accepted, 18);
  });

  test('fix → раунд починки с fix_hint; повторный fix → drop', () async {
    final _FakeCritic critic = _FakeCritic((request, call) {
      if (request.repair) {
        return _reply(
          request,
          (card, index) => CriticVerdict.fix,
          hintFor: (card, index) => 'Повторно исправить',
        );
      }
      if (call == 0) {
        return _reply(
          request,
          (card, index) => index < 15 ? CriticVerdict.ok : CriticVerdict.fix,
          hintFor: (card, index) => index < 15 ? '' : 'Уточните вопрос $index',
        );
      }
      return _reply(request, (card, index) => CriticVerdict.ok);
    });
    final CriticStage stage = CriticStage(critic: critic);
    final _Generator generator = _Generator((request, call) {
      if (request.kind == RoundRequestKind.repair) {
        return RoundReply(
          units: <UnitReply>[
            for (final UnitCardRequest unit in request.units)
              UnitReply(
                unitId: unit.unitId,
                cards: <AcceptanceCard>[
                  for (final CardRepairItem item in unit.repairItems)
                    AcceptanceCard(<String, Object?>{
                      'front': 'Исправлено ${item.id}',
                      'back': 'Новый ответ ${item.id}',
                      'card_type': 'basic',
                    }),
                ],
              ),
          ],
        );
      }
      return _replyAll(request, call);
    });

    final GenerationRoundResult result = await _loop(
      planned: 18,
      generator: generator,
      critic: stage,
    ).run();

    expect(generator.requests, hasLength(greaterThan(1)));
    expect(generator.requests[1].kind, RoundRequestKind.repair);
    expect(generator.requests[1].requestedCards, 0);
    expect(
      generator.requests[1].units.single.repairItems.map(
        (CardRepairItem item) => item.fixHint,
      ),
      <String>[
        'Уточните вопрос 15',
        'Уточните вопрос 16',
        'Уточните вопрос 17',
      ],
      reason: 'fix_hint доходит до раунда починки',
    );
    expect(result.repairRequests, 1);
    expect(result.repairDropped, 3);
    expect(result.roundYields.first.acceptedCards, 15);
    expect(result.accepted, 18);
    expect(
      generator.requests.last.requestedCards,
      3,
      reason: 'после починки остаток снова в доборе',
    );
  });

  test('breaker: criticUnreliable, решения не применены, принято 18', () async {
    final _FakeCritic critic = _FakeCritic((request, call) {
      if (call == 0) {
        return _reply(
          request,
          (card, index) => index < 11 ? CriticVerdict.drop : CriticVerdict.ok,
        );
      }
      return _reply(request, (card, index) => CriticVerdict.drop);
    });
    final CriticStage stage = CriticStage(critic: critic);
    final _Generator generator = _Generator(
      (request, call) => _replyAll(request, call),
    );

    final GenerationRoundResult result = await _loop(
      planned: 18,
      generator: generator,
      critic: stage,
    ).run();

    expect(result.criticUnreliable, isTrue);
    expect(result.accepted, 18);
    expect(result.criticDropped, 0);
    expect(result.rejectedByReason, isEmpty);
    expect(result.criticRequests, 3, reason: '1 + 2 перепроверки, не больше');
    expect(result.stopReason, RoundStopReason.done);
  });
}
