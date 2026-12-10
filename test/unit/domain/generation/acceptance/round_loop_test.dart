import 'package:flutter_test/flutter_test.dart';

import 'package:tezo/api/generation/acceptance/card_validator_stages.dart';
import 'package:tezo/api/generation/validation/card_validator.dart'
    hide CardVerdict;
import 'package:tezo/domain/generation/acceptance/pipeline.dart';
import 'package:tezo/domain/generation/acceptance/quota_contract.dart';
import 'package:tezo/domain/generation/acceptance/round_loop.dart';
import 'package:tezo/domain/generation/acceptance/round_result.dart';
import 'package:tezo/domain/generation/coverage/coverage_element.dart';
import 'package:tezo/domain/generation/coverage/coverage_state.dart';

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

final class _MarkerRejectStage implements CardAcceptanceStage {
  const _MarkerRejectStage({required this.marker, required this.reason});

  final String marker;
  final CardReasonCode reason;

  @override
  Future<CardVerdict> evaluate(AcceptanceCard card) async {
    if (card.front.contains(marker)) return CardVerdict.rejected(reason);
    return const CardVerdict.accepted();
  }
}

final class _NeedsFixStage implements CardAcceptanceStage {
  const _NeedsFixStage(this.marker);

  final String marker;

  @override
  Future<CardVerdict> evaluate(AcceptanceCard card) async {
    if (card.front.contains(marker)) {
      return const CardVerdict.needsFix('Переформулируйте карточку');
    }
    return const CardVerdict.accepted();
  }
}

AcceptanceCard _card(String unitId, int index, {String marker = ''}) {
  return AcceptanceCard(<String, Object?>{
    'front': 'Вопрос $unitId $index$marker',
    'back': 'Ответ $index',
    'card_type': 'basic',
  });
}

UnitReply _unitReply(
  UnitCardRequest request,
  int count, {
  bool fewFacts = false,
  bool Function(int index)? mark,
}) {
  return UnitReply(
    unitId: request.unitId,
    fewFacts: fewFacts,
    cards: <AcceptanceCard>[
      for (var index = 0; index < count; index++)
        _card(
          request.unitId,
          index,
          marker: mark != null && mark(index) ? '#cut#' : '',
        ),
    ],
  );
}

RoundReply _allRequested(
  RoundRequest request, {
  bool Function(int index)? mark,
  bool fewFacts = false,
}) {
  return RoundReply(
    units: <UnitReply>[
      for (final UnitCardRequest unit in request.units)
        _unitReply(unit, unit.requested, mark: mark, fewFacts: fewFacts),
    ],
  );
}

RoundReply _factorReply(RoundRequest request, double factor) {
  return RoundReply(
    units: <UnitReply>[
      for (final UnitCardRequest unit in request.units)
        _unitReply(unit, (unit.requested * factor).floor()),
    ],
  );
}

CoverageState _coverage3() =>
    CoverageState.fromElements(const <CoverageElement>[
      CoverageElement(
        id: 'e1',
        unitId: 'u',
        kind: TargetKind.definition,
        anchor: 'Импульс — это произведение массы на скорость.',
      ),
      CoverageElement(
        id: 'e2',
        unitId: 'u',
        kind: TargetKind.definition,
        anchor: 'Сила — это мера взаимодействия тел.',
      ),
      CoverageElement(
        id: 'e3',
        unitId: 'u',
        kind: TargetKind.definition,
        anchor: 'Энергия — это способность совершать работу.',
      ),
    ]);

GenerationQuotas _quotas(
  Map<String, int> values, {
  CoverageState? coverage,
  Map<String, int?> capacities = const <String, int?>{},
}) {
  var planned = 0;
  for (final int value in values.values) {
    planned += value;
  }
  return GenerationQuotas(
    plannedCards: planned,
    coverage: coverage,
    units: <UnitQuota>[
      for (final MapEntry<String, int> entry in values.entries)
        UnitQuota(
          id: entry.key,
          quota: entry.value,
          capacityEstimate: capacities[entry.key],
        ),
    ],
  );
}

CardAcceptancePipeline _pipeline({
  List<CardAcceptanceStage> extraStages = const <CardAcceptanceStage>[],
}) {
  return buildStandardAcceptancePipeline(
    validator: CardValidator(latexChecker: (String _) => true),
    extraStages: extraStages,
  );
}

void main() {
  test(
    'yield 0.6, N=50: [50, 34], итог 50, done, общая урожайность 50/84',
    () async {
      final _Generator generator = _Generator(
        (RoundRequest request, int call) => _factorReply(request, 0.6),
      );
      final GenerationRoundResult result = await GenerationRoundLoop(
        quotas: _quotas(<String, int>{'u': 50}),
        generator: generator,
        pipeline: _pipeline(),
      ).run();

      expect(
        generator.requests.map((RoundRequest r) => r.requestedCards),
        <int>[50, 34],
      );
      expect(result.accepted, 50);
      expect(result.requestedTotal, 84);
      expect(result.generatorCalls, 2);
      expect(result.httpCalls, 2);
      expect(result.rounds, 2);
      expect(result.remaining, 0);
      expect(result.shortfall, 0);
      expect(result.stopReason, RoundStopReason.done);
      expect(result.yHat, closeTo(50 / 84, 1e-9));
      expect(result.roundYields, hasLength(2));
      expect(result.roundYields.first.acceptanceRate, 0.6);
      expect(result.roundYields.last.acceptanceRate, closeTo(20 / 34, 1e-9));
      expect(GenerationRoundLoop.topUpPerRoundCapFor(50), 40);
      expect(
        generator.requests.first.units.single.requested,
        50,
        reason: 'первый раунд не ограничен topUpPerRoundCap',
      );
    },
  );

  test('yield 1.0, N=50: один раунд', () async {
    final _Generator generator = _Generator(
      (RoundRequest request, int call) => _allRequested(request),
    );
    final GenerationRoundResult result = await GenerationRoundLoop(
      quotas: _quotas(<String, int>{'u': 50}),
      generator: generator,
      pipeline: _pipeline(),
    ).run();

    expect(generator.requests, hasLength(1));
    expect(result.accepted, 50);
    expect(result.requestedTotal, 50);
    expect(result.rounds, 1);
    expect(result.stopReason, RoundStopReason.done);
  });

  test('yield 0.3, N=50: долг закрыт полностью за 4 волны', () async {
    final _Generator generator = _Generator(
      (RoundRequest request, int call) => _factorReply(request, 0.3),
    );
    final GenerationRoundResult result = await GenerationRoundLoop(
      quotas: _quotas(<String, int>{'u': 50}),
      generator: generator,
      pipeline: _pipeline(),
    ).run();

    // GH-02: каждая волна просит не меньше остатка, поэтому заказ 50
    // выполняется полностью, а не останавливается на 27.
    expect(generator.requests.map((RoundRequest r) => r.requestedCards), <int>[
      50,
      40,
      40,
      37,
    ]);
    expect(result.accepted, 50);
    expect(result.remaining, 0);
    expect(result.shortfall, 0);
    expect(result.rounds, 4);
    expect(result.stopReason, RoundStopReason.done);
    expect(result.yHat, closeTo(50 / 167, 1e-9));
  });

  test(
    'answerInFront не занимает слот: отклонённая карточка, следующая принята',
    () async {
      final _Generator generator = _Generator(
        (RoundRequest request, int call) => RoundReply(
          units: <UnitReply>[
            UnitReply(
              unitId: request.units.single.unitId,
              cards: <AcceptanceCard>[
                AcceptanceCard(<String, Object?>{
                  'front': 'Импульс — это произведение массы на скорость?',
                  'back': 'произведение массы на скорость',
                  'card_type': 'basic',
                }),
                AcceptanceCard(<String, Object?>{
                  'front': 'Что такое сила?',
                  'back': 'Мера взаимодействия тел.',
                  'card_type': 'basic',
                }),
              ],
            ),
          ],
        ),
      );
      final GenerationRoundResult result = await GenerationRoundLoop(
        quotas: _quotas(<String, int>{'u': 1}),
        generator: generator,
        pipeline: _pipeline(),
      ).run();

      expect(result.accepted, 1);
      expect(result.rejectedByReason[CardReasonCode.answerInFront], 1);
      expect(result.remaining, 0);
    },
  );

  test('урожайность после конвейера: structural режет 40%', () async {
    final _Generator generator = _Generator(
      (RoundRequest request, int call) =>
          _allRequested(request, mark: (int index) => index % 5 < 2),
    );
    final GenerationRoundResult result = await GenerationRoundLoop(
      quotas: _quotas(<String, int>{'u': 50}),
      generator: generator,
      pipeline: _pipeline(
        extraStages: const <CardAcceptanceStage>[
          _MarkerRejectStage(
            marker: '#cut#',
            reason: CardReasonCode.questionNotSelfContained,
          ),
        ],
      ),
    ).run();

    expect(generator.requests.map((RoundRequest r) => r.requestedCards), <int>[
      50,
      34,
    ]);
    expect(result.accepted, 50);
    expect(result.roundYields.first.acceptanceRate, 0.6);
    expect(result.roundYields.first.acceptedCards, 30);
    expect(
      result.rejectedByReason[CardReasonCode.questionNotSelfContained],
      34,
    );
    expect(result.stopReason, RoundStopReason.done);
  });

  test(
    'capEstimate=18, N=50: первый раунд просит 50, отказа по ёмкости нет',
    () async {
      final _Generator generator = _Generator(
        (RoundRequest request, int call) => _allRequested(request),
      );
      final GenerationRoundResult result = await GenerationRoundLoop(
        quotas: _quotas(
          <String, int>{'u': 50},
          capacities: <String, int?>{'u': 18},
        ),
        generator: generator,
        pipeline: _pipeline(),
      ).run();

      expect(generator.requests.first.units.single.requested, 50);
      expect(result.accepted, 50);
      expect(result.stopReason, RoundStopReason.done);
      expect(result.stretchUnits, <String>['u']);
      expect(result.rounds, 1);
    },
  );

  test(
    'всё режется Quality Gate: shortfall=planned, maxRounds, yHat=0',
    () async {
      final _Generator generator = _Generator(
        (RoundRequest request, int call) =>
            _allRequested(request, mark: (int index) => true),
      );
      final GenerationRoundResult result = await GenerationRoundLoop(
        quotas: _quotas(<String, int>{'u': 50}),
        generator: generator,
        pipeline: _pipeline(
          extraStages: const <CardAcceptanceStage>[
            _MarkerRejectStage(
              marker: '#cut#',
              reason: CardReasonCode.answerInQuestion,
            ),
          ],
        ),
      ).run();

      expect(
        generator.requests.map((RoundRequest r) => r.requestedCards),
        <int>[50, 50],
      );
      expect(result.accepted, 0);
      expect(result.shortfall, 50);
      expect(result.rounds, 2);
      expect(result.stopReason, RoundStopReason.noProgress);
      expect(result.yHat, 0.0);
      expect(result.exhaustedUnits, isEmpty);
      expect(result.expandedRetryUnits, 0);
      expect(result.rejectedByReason[CardReasonCode.answerInQuestion], 100);
    },
  );

  test('fewFacts A(30)/B(20): повтор, exhausted, остаток A — долг', () async {
    final _Generator generator = _Generator((RoundRequest request, int call) {
      final List<UnitReply> units = <UnitReply>[];
      for (final UnitCardRequest unit in request.units) {
        if (unit.unitId == 'a' && call < 2) {
          units.add(UnitReply(unitId: 'a', fewFacts: true));
          continue;
        }
        final int count = call == 0 && unit.unitId == 'b' ? 20 : unit.requested;
        units.add(_unitReply(unit, count));
      }
      return RoundReply(units: units);
    });

    final GenerationRoundResult result = await GenerationRoundLoop(
      quotas: _quotas(<String, int>{'a': 30, 'b': 20}),
      generator: generator,
      pipeline: _pipeline(),
    ).run();

    // B закрыл свою квоту (20); остаток A (30) нельзя перенести без записи
    // новой quotaTarget в P7, поэтому он остаётся честным долгом.
    expect(generator.requests, hasLength(2));
    expect(result.accepted, 20);
    expect(result.shortfall, 30);
    expect(result.requestedTotal, 80);
    expect(result.generatorCalls, 2);
    expect(result.rounds, 1, reason: 'внутренний повтор не добавляет раунд');
    expect(result.stopReason, RoundStopReason.exhaustedMaterial);
    expect(result.exhaustedUnits, <String>['a']);
    expect(result.expandedRetryUnits, 1);
    expect(result.expandedRetryCards, 30);
    expect(result.redistributionRequests, 0);
    expect(result.redistributedCards, 0);
    expect(result.acceptedByUnit['a'], 0);
    expect(result.acceptedByUnit['b'], 20);
    expect(result.remainingQuotaByUnit['a'], 30);
    expect(result.remainingQuotaByUnit['b'], 0);
    expect(result.roundYields.single.acceptanceRate, closeTo(20 / 80, 1e-9));
    expect(generator.requests[1].kind, RoundRequestKind.expandedRetry);
    expect(generator.requests[1].units.single.expanded, isTrue);
  });

  test(
    'все юниты дважды fewFacts: exhaustedMaterial, без второго раунда',
    () async {
      final _Generator generator = _Generator((RoundRequest request, int call) {
        return RoundReply(
          units: <UnitReply>[
            for (final UnitCardRequest unit in request.units)
              UnitReply(unitId: unit.unitId, fewFacts: true),
          ],
        );
      });

      final GenerationRoundResult result = await GenerationRoundLoop(
        quotas: _quotas(<String, int>{'a': 20, 'b': 20, 'c': 20}),
        generator: generator,
        pipeline: _pipeline(),
      ).run();

      expect(generator.requests, hasLength(2));
      expect(result.rounds, 1);
      expect(result.stopReason, RoundStopReason.exhaustedMaterial);
      expect(result.accepted, 0);
      expect(result.shortfall, 60);
      expect(result.requestedTotal, 120);
      expect(result.exhaustedUnits, <String>['a', 'b', 'c']);
      expect(result.expandedRetryUnits, 3);
      expect(result.expandedRetryCards, 60);
      expect(result.remainingQuotaByUnit, <String, int>{
        'a': 20,
        'b': 20,
        'c': 20,
      });
      expect(result.yHat, 0.0);
    },
  );

  test('внутренние попытки ограничены четырьмя вызовами', () async {
    final _Generator generator = _Generator((RoundRequest request, int call) {
      final List<UnitReply> units = <UnitReply>[];
      for (final UnitCardRequest unit in request.units) {
        final bool fewFacts = switch (call) {
          0 => unit.unitId == 'a',
          1 => true,
          2 => unit.unitId == 'b',
          3 => unit.unitId == 'b',
          _ => false,
        };
        units.add(UnitReply(unitId: unit.unitId, fewFacts: fewFacts));
      }
      return RoundReply(units: units);
    });

    final GenerationRoundResult result = await GenerationRoundLoop(
      quotas: _quotas(<String, int>{'a': 25, 'b': 25}),
      generator: generator,
      pipeline: _pipeline(),
    ).run();

    // GH-02: два юнита исчерпываются в двух волнах; перенос квоты не делается
    // (P7 запрещает quotaDone > quotaTarget), поэтому недобор честный.
    expect(generator.requests, hasLength(4));
    expect(
      generator.requests.length,
      lessThanOrEqualTo(GenerationRoundLoop.maxGeneratorCallsPerWave),
    );
    expect(result.rounds, 2);
    expect(result.stopReason, RoundStopReason.exhaustedMaterial);
    expect(result.accepted, 0);
    expect(result.expandedRetryUnits, 2);
    expect(result.redistributionRequests, 0);
    expect(result.redistributedCards, 0);
    expect(result.exhaustedUnits, <String>['a', 'b']);
  });

  test('исчерпание A(10) не блокирует B(40)', () async {
    final _Generator generator = _Generator((RoundRequest request, int call) {
      final List<UnitReply> units = <UnitReply>[];
      for (final UnitCardRequest unit in request.units) {
        if (unit.unitId == 'a' && call < 2) {
          units.add(UnitReply(unitId: 'a', fewFacts: true));
          continue;
        }
        final int count = call == 0 ? 40 : 10;
        units.add(_unitReply(unit, count));
      }
      return RoundReply(units: units);
    });

    final GenerationRoundResult result = await GenerationRoundLoop(
      quotas: _quotas(<String, int>{'a': 10, 'b': 40}),
      generator: generator,
      pipeline: _pipeline(),
    ).run();

    expect(result.accepted, 40);
    expect(result.shortfall, 10);
    expect(result.rounds, 1);
    expect(result.stopReason, RoundStopReason.exhaustedMaterial);
    expect(result.exhaustedUnits, <String>['a']);
    expect(result.acceptedByUnit['a'], 0);
    expect(result.acceptedByUnit['b'], 40);
    expect(result.remainingQuotaByUnit['a'], 10);
    expect(generator.requests.last.units.single.unitId, 'a');
  });

  test('Quality Gate-отказы с карточками не дают ложного exhausted', () async {
    final _Generator generator = _Generator(
      (RoundRequest request, int call) =>
          _allRequested(request, mark: (int index) => true, fewFacts: true),
    );
    final GenerationRoundResult result = await GenerationRoundLoop(
      quotas: _quotas(<String, int>{'u': 20}, coverage: _coverage3()),
      generator: generator,
      pipeline: _pipeline(
        extraStages: const <CardAcceptanceStage>[
          _MarkerRejectStage(
            marker: '#cut#',
            reason: CardReasonCode.answerInQuestion,
          ),
        ],
      ),
    ).run();

    expect(result.accepted, 0);
    expect(result.rounds, 2);
    expect(result.stopReason, RoundStopReason.noProgress);
    expect(result.exhaustedUnits, isEmpty);
    expect(result.expandedRetryUnits, 0);
    expect(result.rejectedByReason[CardReasonCode.answerInQuestion], 40);
    final String block = generator.requests[1].units.single.coverageBlock;
    expect(block, contains('отклонено:'));
    expect(block, contains(CardReasonCode.answerInQuestion.wireName));
    expect(block, contains('Импульс'), reason: 'якорь не исключён');
    expect(block, isNot(contains('expanded')));
  });

  test(
    'частичный fewFacts закрывается expanded-повтором в той же волне',
    () async {
      final _Generator generator = _Generator((RoundRequest request, int call) {
        final UnitCardRequest unit = request.units.single;
        return RoundReply(
          units: <UnitReply>[
            _unitReply(
              unit,
              call == 0 ? 3 : unit.requested,
              fewFacts: call == 0,
            ),
          ],
        );
      });

      final GenerationRoundResult result = await GenerationRoundLoop(
        quotas: _quotas(<String, int>{'u': 10}),
        generator: generator,
        pipeline: _pipeline(),
      ).run();

      expect(result.accepted, 10);
      expect(result.rounds, 1);
      expect(result.stopReason, RoundStopReason.done);
      expect(result.expandedRetryUnits, greaterThanOrEqualTo(1));
      expect(result.exhaustedUnits, isEmpty);
      expect(result.requestedTotal, 17);
      expect(result.yHat, closeTo(10 / 17, 1e-9));
    },
  );

  test('zero-card expandedRetry сохраняет все якоря', () async {
    final _Generator generator = _Generator((RoundRequest request, int call) {
      final UnitCardRequest unit = request.units.single;
      if (call == 0) {
        return RoundReply(
          units: <UnitReply>[UnitReply(unitId: unit.unitId, fewFacts: true)],
        );
      }
      return RoundReply(units: <UnitReply>[_unitReply(unit, 3)]);
    });
    final GenerationRoundResult result = await GenerationRoundLoop(
      quotas: _quotas(<String, int>{'u': 3}, coverage: _coverage3()),
      generator: generator,
      pipeline: _pipeline(),
    ).run();

    expect(generator.requests, hasLength(2));
    expect(generator.requests[1].kind, RoundRequestKind.expandedRetry);
    expect(generator.requests[1].units.single.expanded, isTrue);
    expect(generator.requests[1].units.single.requested, 3);
    final String block = generator.requests[1].units.single.coverageBlock;
    expect(block, contains('Импульс'));
    expect(block, contains('Сила'));
    expect(block, contains('Энергия'));
    expect(result.accepted, 3);
    expect(result.rounds, 1);
    expect(result.stopReason, RoundStopReason.done);
    expect(result.expandedRetryUnits, 1);
    expect(result.expandedRetryCards, 3);
  });

  test('квота юнита ограничивает приём его карточек', () async {
    final _Generator generator = _Generator((RoundRequest request, int call) {
      return RoundReply(
        units: <UnitReply>[
          for (final UnitCardRequest unit in request.units)
            _unitReply(unit, unit.unitId == 'a' ? 30 : 40),
        ],
      );
    });

    final GenerationRoundResult result = await GenerationRoundLoop(
      quotas: _quotas(<String, int>{'a': 10, 'b': 40}),
      generator: generator,
      pipeline: _pipeline(),
    ).run();

    expect(result.accepted, 50);
    expect(result.acceptedByUnit['a'], 10);
    expect(result.acceptedByUnit['b'], 40);
    expect(result.remainingQuotaByUnit['a'], 0);
    expect(result.remainingQuotaByUnit['b'], 0);
    expect(result.stopReason, RoundStopReason.done);
    expect(result.requestedTotal, 50);
  });

  test('переполнение: лишние карточки не принимаются', () async {
    final _Generator generator = _Generator((RoundRequest request, int call) {
      final UnitCardRequest unit = request.units.single;
      return RoundReply(units: <UnitReply>[_unitReply(unit, 8)]);
    });
    final GenerationRoundResult result = await GenerationRoundLoop(
      quotas: _quotas(<String, int>{'u': 5}),
      generator: generator,
      pipeline: _pipeline(),
    ).run();

    expect(result.accepted, 5);
    expect(result.acceptedByUnit['u'], 5);
    expect(result.requestedTotal, 5);
    expect(result.rounds, 1);
    expect(result.stopReason, RoundStopReason.done);
  });

  test('добор делится по положительным остаткам: 80 → 16/32/32', () async {
    final _Generator generator = _Generator((RoundRequest request, int call) {
      if (call == 0) {
        return RoundReply(
          units: <UnitReply>[
            for (final UnitCardRequest unit in request.units)
              _unitReply(unit, switch (unit.unitId) {
                'a' => 40,
                'b' => 10,
                _ => 0,
              }),
          ],
        );
      }
      return RoundReply(
        units: <UnitReply>[
          for (final UnitCardRequest unit in request.units)
            UnitReply(unitId: unit.unitId),
        ],
      );
    });
    final GenerationRoundResult result = await GenerationRoundLoop(
      quotas: _quotas(<String, int>{'a': 50, 'b': 30, 'c': 20}),
      generator: generator,
      pipeline: _pipeline(),
    ).run();

    // Пустая волна допускает один повтор (транзиентный ответ модели), поэтому
    // запросов три: [100, 80, 80]; причина остановки — noProgress.
    expect(generator.requests, hasLength(3));
    for (final int index in <int>[1, 2]) {
      final List<int> units = <int>[
        for (final UnitCardRequest unit in generator.requests[index].units)
          unit.requested,
      ];
      expect(units, <int>[16, 32, 32]);
    }
    expect(result.accepted, 50);
    expect(result.rounds, 3);
    expect(result.stopReason, RoundStopReason.noProgress);
    expect(result.remainingQuotaByUnit, <String, int>{
      'a': 10,
      'b': 20,
      'c': 20,
    });
    expect(result.yHat, closeTo(50 / 260, 1e-9));
  });

  test(
    'все exhausted после второго раунда: exhaustedMaterial, не maxRounds',
    () async {
      final _Generator generator = _Generator((RoundRequest request, int call) {
        if (call == 0) {
          return RoundReply(
            units: <UnitReply>[
              for (final UnitCardRequest unit in request.units)
                _unitReply(unit, 10),
            ],
          );
        }
        return RoundReply(
          units: <UnitReply>[
            for (final UnitCardRequest unit in request.units)
              UnitReply(unitId: unit.unitId, fewFacts: true),
          ],
        );
      });
      final GenerationRoundResult result = await GenerationRoundLoop(
        quotas: _quotas(<String, int>{'a': 25, 'b': 25}),
        generator: generator,
        pipeline: _pipeline(),
      ).run();

      expect(result.accepted, 20);
      expect(result.rounds, 2);
      expect(result.stopReason, RoundStopReason.exhaustedMaterial);
      expect(result.exhaustedUnits, <String>['a', 'b']);
      expect(result.requestedTotal, 120);
      expect(result.shortfall, 30);
      expect(result.remainingQuotaByUnit, <String, int>{'a': 15, 'b': 15});
    },
  );

  test('пустой план planned=0 завершается done без вызовов', () async {
    final _Generator generator = _Generator(
      (RoundRequest request, int call) =>
          throw StateError('не должен вызываться'),
    );
    final GenerationRoundResult result = await GenerationRoundLoop(
      quotas: GenerationQuotas(plannedCards: 0, units: const <UnitQuota>[]),
      generator: generator,
      pipeline: _pipeline(),
    ).run();

    expect(generator.requests, isEmpty);
    expect(result.rounds, 0);
    expect(result.accepted, 0);
    expect(result.stopReason, RoundStopReason.done);
    expect(result.yHat, 1.0);
  });

  test('httpCalls и generatorCalls считаются отдельно', () async {
    final _Generator generator = _Generator(
      (RoundRequest request, int call) => RoundReply(
        units: <UnitReply>[
          for (final UnitCardRequest unit in request.units)
            _unitReply(unit, unit.requested),
        ],
        httpCalls: 3,
      ),
    );
    final GenerationRoundResult result = await GenerationRoundLoop(
      quotas: _quotas(<String, int>{'u': 2}),
      generator: generator,
      pipeline: _pipeline(),
    ).run();

    expect(result.httpCalls, 3);
    expect(result.generatorCalls, 1);
    expect(result.requestedTotal, 2);
    expect(result.accepted, 2);
    expect(result.rounds, 1);
  });

  test('needsFix не принимается и учитывается отдельно', () async {
    final _Generator generator = _Generator((RoundRequest request, int call) {
      final UnitCardRequest unit = request.units.single;
      return RoundReply(
        units: <UnitReply>[
          _unitReply(
            unit,
            call == 0 ? 1 : unit.requested,
            mark: call == 0 ? (int index) => true : null,
          ),
        ],
      );
    });
    final GenerationRoundResult result = await GenerationRoundLoop(
      quotas: _quotas(<String, int>{'u': 1}),
      generator: generator,
      pipeline: _pipeline(
        extraStages: const <CardAcceptanceStage>[_NeedsFixStage('#cut#')],
      ),
    ).run();

    expect(result.needsFixCards, 1);
    expect(result.rejectedByReason, isEmpty);
    expect(result.accepted, 1);
    expect(result.requestedTotal, 5);
    expect(result.rounds, 2);
    expect(result.stopReason, RoundStopReason.done);
  });

  test('requestNextFor: cap добора и ограничение коэффициента', () {
    expect(
      GenerationRoundLoop.requestNextFor(
        remaining: 20,
        previousRoundYield: 0.6,
        plannedCards: 50,
      ),
      34,
    );
    // GH-02: cap меньше долга не урезает запрос — иначе долг не закрыть.
    expect(
      GenerationRoundLoop.requestNextFor(
        remaining: 50,
        previousRoundYield: null,
        plannedCards: 50,
      ),
      50,
    );
    expect(
      GenerationRoundLoop.requestNextFor(
        remaining: 50,
        previousRoundYield: 0.0,
        plannedCards: 50,
      ),
      50,
    );
    expect(
      GenerationRoundLoop.requestNextFor(
        remaining: 20,
        previousRoundYield: 1.0,
        plannedCards: 50,
      ),
      20,
    );
    expect(GenerationRoundLoop.topUpPerRoundCapFor(20), 20);
    expect(GenerationRoundLoop.topUpPerRoundCapFor(50), 40);
    expect(GenerationRoundLoop.topUpPerRoundCapFor(100), 80);
    expect(GenerationRoundLoop.maxRoundsFor(50), greaterThanOrEqualTo(4));
  });

  group('RoundLimits (R-INJ, W1.3): дефолт = текущее поведение', () {
    test(
      'const RoundLimits(): поля и прогон совпадают с отсутствием шва',
      () async {
        expect(
          const RoundLimits().maxRoundsFor(50),
          GenerationRoundLoop.maxRoundsFor(50),
        );
        expect(
          const RoundLimits().topUpCapFor(50),
          GenerationRoundLoop.topUpPerRoundCapFor(50),
        );
        expect(
          const RoundLimits().redistribute,
          GenerationRoundLoop.maxRedistributionsPerWave,
        );
        expect(
          const RoundLimits().genCallsPerWave,
          GenerationRoundLoop.maxGeneratorCallsPerWave,
        );

        final _Generator explicit = _Generator(
          (RoundRequest request, int call) => _factorReply(request, 0.6),
        );
        final GenerationRoundResult withDefaults = await GenerationRoundLoop(
          quotas: _quotas(<String, int>{'u': 50}),
          generator: explicit,
          pipeline: _pipeline(),
          roundLimits: const RoundLimits(),
        ).run();
        final _Generator implicit = _Generator(
          (RoundRequest request, int call) => _factorReply(request, 0.6),
        );
        final GenerationRoundResult without = await GenerationRoundLoop(
          quotas: _quotas(<String, int>{'u': 50}),
          generator: implicit,
          pipeline: _pipeline(),
        ).run();

        expect(
          explicit.requests.map((RoundRequest r) => r.requestedCards),
          implicit.requests.map((RoundRequest r) => r.requestedCards),
        );
        expect(withDefaults.generatorCalls, without.generatorCalls);
        expect(withDefaults.requestedTotal, without.requestedTotal);
        expect(withDefaults.accepted, without.accepted);
        expect(withDefaults.rounds, without.rounds);
        expect(withDefaults.stopReason, without.stopReason);
      },
    );

    test('maxRounds=1: одна волна и честный остаток', () async {
      final _Generator generator = _Generator(
        (RoundRequest request, int call) => _factorReply(request, 0.6),
      );
      final GenerationRoundResult result = await GenerationRoundLoop(
        quotas: _quotas(<String, int>{'u': 50}),
        generator: generator,
        pipeline: _pipeline(),
        roundLimits: const RoundLimits(maxRounds: 1),
      ).run();

      expect(generator.requests, hasLength(1));
      expect(result.accepted, 30);
      expect(result.shortfall, 20);
      expect(result.stopReason, RoundStopReason.maxRounds);
    });

    test('topUpCap=20: добор ограничен капом, а не формулой 40', () async {
      expect(
        GenerationRoundLoop.requestNextFor(
          remaining: 20,
          previousRoundYield: 0.6,
          plannedCards: 50,
          topUpCap: 20,
        ),
        20,
      );
      final _Generator generator = _Generator(
        (RoundRequest request, int call) => _factorReply(request, 0.6),
      );
      final GenerationRoundResult result = await GenerationRoundLoop(
        quotas: _quotas(<String, int>{'u': 50}),
        generator: generator,
        pipeline: _pipeline(),
        roundLimits: const RoundLimits(topUpCap: 20),
      ).run();

      expect(
        generator.requests.map((RoundRequest r) => r.requestedCards),
        <int>[50, 20, 14],
      );
      expect(result.accepted, 50);
      expect(result.stopReason, RoundStopReason.done);
    });

    test(
      'genCallsPerWave=1: expanded-повтор пропущен, волна добирает',
      () async {
        final _Generator generator = _Generator((
          RoundRequest request,
          int call,
        ) {
          if (call == 0) {
            return RoundReply(
              units: <UnitReply>[
                for (final UnitCardRequest unit in request.units)
                  UnitReply(unitId: unit.unitId, fewFacts: true),
              ],
            );
          }
          return _allRequested(request);
        });
        final GenerationRoundResult result = await GenerationRoundLoop(
          quotas: _quotas(<String, int>{'u': 10}),
          generator: generator,
          pipeline: _pipeline(),
          roundLimits: const RoundLimits(genCallsPerWave: 1),
        ).run();

        expect(
          generator.requests.map((RoundRequest r) => r.kind),
          <RoundRequestKind>[RoundRequestKind.initial, RoundRequestKind.topUp],
          reason: 'expanded-повтор волны 1 пропущен лимитом вызовов',
        );
        expect(result.expandedRetryUnits, 0);
        expect(result.accepted, 10);
        expect(result.rounds, 2);
        expect(result.stopReason, RoundStopReason.done);
      },
    );

    test('redistribute=0: выключатель не ломает цикл (перенос пуст)', () async {
      // `_exhaustUnits` возвращает пустые shares: `QuotaLedger.exhaust` не
      // переносит остаток (GH-02/ADR-068, review r3). Флаг открывает блок
      // целиком; здесь фиксируется, что выключение безопасно и цикл доходит.
      final _Generator generator = _Generator((RoundRequest request, int call) {
        if (call == 0) {
          return RoundReply(
            units: <UnitReply>[
              for (final UnitCardRequest unit in request.units)
                UnitReply(unitId: unit.unitId, fewFacts: true),
            ],
          );
        }
        return _allRequested(request);
      });
      final GenerationRoundResult result = await GenerationRoundLoop(
        quotas: _quotas(<String, int>{'a': 10, 'b': 10}),
        generator: generator,
        pipeline: _pipeline(),
        roundLimits: const RoundLimits(redistribute: 0),
      ).run();

      expect(result.redistributionRequests, 0);
      expect(result.accepted, 20);
      expect(result.exhaustedUnits, isEmpty);
    });
  });
}
