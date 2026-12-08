import 'package:flutter_test/flutter_test.dart';

import 'package:tezo/api/generation/acceptance/card_validator_stages.dart';
import 'package:tezo/api/generation/validation/card_validator.dart'
    hide CardVerdict;
import 'package:tezo/domain/generation/acceptance/pipeline.dart';
import 'package:tezo/domain/generation/acceptance/provenance_stage.dart';
import 'package:tezo/domain/generation/acceptance/quota_contract.dart';
import 'package:tezo/domain/generation/acceptance/round_loop.dart';
import 'package:tezo/domain/generation/acceptance/round_result.dart';
import 'package:tezo/domain/generation/shortfall_reason.dart';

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

int _cardSeq = 0;

AcceptanceCard _card(String unitId, int index, {String marker = ''}) {
  final int seq = _cardSeq++;
  return AcceptanceCard(<String, Object?>{
    'front': 'Вопрос $unitId $seq$marker',
    'back': 'Ответ $seq',
    'card_type': 'basic',
    'source_excerpt': 'Текст $unitId',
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

GenerationQuotas _quotas(Map<String, int> values) {
  var planned = 0;
  for (final int value in values.values) {
    planned += value;
  }
  return GenerationQuotas(
    plannedCards: planned,
    units: <UnitQuota>[
      for (final MapEntry<String, int> entry in values.entries)
        UnitQuota(id: entry.key, quota: entry.value),
    ],
  );
}

CardAcceptancePipeline _pipeline({
  List<CardAcceptanceStage> extraStages = const <CardAcceptanceStage>[],
  Map<String, String> unitTexts = const <String, String>{},
}) {
  return buildStandardAcceptancePipeline(
    validator: CardValidator(latexChecker: (String _) => true),
    extraStages: <CardAcceptanceStage>[
      if (unitTexts.isNotEmpty) SourceProvenanceStage(unitTexts: unitTexts),
      ...extraStages,
    ],
  );
}

/// GH-02 (P0): заказ карточек — долг, а не «сколько вернулось сейчас».
///
/// Контракт: при пригодном материале прогон либо отдаёт ровно заказанное
/// число, либо завершается `partial` с машинно доказанной причиной, а не с
/// подменой на «материал исчерпан».
void main() {
  test('N=50, yield 0.3: ровно 50 карточек, done, четыре волны', () async {
    final _Generator generator = _Generator(
      (RoundRequest request, int call) => _factorReply(request, 0.3),
    );
    const Map<String, String> unitTexts = <String, String>{'u': 'Текст u'};
    final List<String> acceptedFronts = <String>[];
    final GenerationRoundResult result = await GenerationRoundLoop(
      quotas: _quotas(<String, int>{'u': 50}),
      generator: generator,
      pipeline: _pipeline(unitTexts: unitTexts),
      unitTexts: unitTexts,
      onAccepted: (String unitId, AcceptanceCard card, String cardId) async {
        acceptedFronts.add(card.front);
      },
    ).run();

    expect(result.accepted, 50, reason: 'заказ 50 выполняется полностью');
    expect(
      acceptedFronts.toSet().length,
      50,
      reason: '50 слотов не должны заполняться дублями одной карточки',
    );
    expect(result.remaining, 0);
    expect(result.shortfall, 0);
    expect(result.stopReason, RoundStopReason.done);
    expect(generator.requests.map((RoundRequest r) => r.requestedCards), <int>[
      50,
      40,
      40,
      37,
    ], reason: 'каждая волна просит не меньше остатка долга');
  });

  test('добор следующей волны никогда не меньше остатка', () {
    for (final int remaining in <int>[1, 5, 20, 47, 50, 120]) {
      for (final int planned in <int>[50, 100]) {
        for (final double? rate in <double?>[null, 0, 0.3, 0.6, 1.0]) {
          final int request = GenerationRoundLoop.requestNextFor(
            remaining: remaining,
            previousRoundYield: rate,
            plannedCards: planned,
          );
          expect(
            request,
            greaterThanOrEqualTo(remaining),
            reason:
                'remaining=$remaining planned=$planned rate=$rate: '
                'запрос меньше долга оставляет недобор навсегда',
          );
        }
      }
    }
  });

  test(
    'частичный fewFacts: expanded-повтор забирает остаток в той же волне',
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
      expect(result.stopReason, RoundStopReason.done);
      expect(result.rounds, 1);
      expect(result.expandedRetryUnits, greaterThanOrEqualTo(1));
      expect(
        generator.requests.map((RoundRequest r) => r.requestedCards),
        <int>[10, 7],
        reason: 'остаток 7 запрашивается сразу, а не в следующей волне',
      );
    },
  );

  test(
    'частичный fewFacts дважды: юнит исчерпан, остаток — честный долг',
    () async {
      final _Generator generator = _Generator((RoundRequest request, int call) {
        final List<UnitReply> units = <UnitReply>[];
        for (final UnitCardRequest unit in request.units) {
          if (unit.unitId == 'a') {
            units.add(
              _unitReply(unit, unit.requested == 20 ? 5 : 3, fewFacts: true),
            );
            continue;
          }
          units.add(_unitReply(unit, unit.requested));
        }
        return RoundReply(units: units);
      });
      final GenerationRoundResult result = await GenerationRoundLoop(
        quotas: _quotas(<String, int>{'a': 20, 'b': 30}),
        generator: generator,
        pipeline: _pipeline(),
      ).run();

      // Квота B (30) уже выбрана; перенос остатка A увеличил бы quotaTarget B,
      // что запрещено снимком P7 (ADR-068). Долг остаётся недобором.
      expect(result.accepted, 38);
      expect(result.shortfall, 12);
      expect(result.stopReason, RoundStopReason.exhaustedMaterial);
      expect(result.exhaustedUnits, contains('a'));
      expect(result.redistributedCards, 0);
      expect(result.rounds, 1);
    },
  );

  test(
    'нулевая отдача дважды: остановка noProgress, а не молчаливый maxRounds',
    () async {
      final _Generator generator = _Generator(
        (RoundRequest request, int call) =>
            _allRequested(request, mark: (_) => true),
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

      expect(result.accepted, 0);
      expect(result.rounds, 2, reason: 'вторая волна с обновлённым coverage');
      expect(result.stopReason, RoundStopReason.noProgress);
      expect(result.rejectedByReason[CardReasonCode.answerInQuestion], 100);
    },
  );

  test('первая пустая волна без fewFacts повторяется один раз', () async {
    final _Generator generator = _Generator(
      (RoundRequest request, int call) => RoundReply(
        units: <UnitReply>[
          for (final UnitCardRequest unit in request.units)
            UnitReply(unitId: unit.unitId),
        ],
      ),
    );
    final GenerationRoundResult result = await GenerationRoundLoop(
      quotas: _quotas(<String, int>{'u': 10}),
      generator: generator,
      pipeline: _pipeline(),
    ).run();

    expect(
      generator.requests,
      hasLength(2),
      reason: 'транзиентный пустой ответ',
    );
    expect(result.accepted, 0);
    expect(result.stopReason, RoundStopReason.noProgress);
    expect(result.exhaustedUnits, isEmpty);
  });

  test(
    'дубли от модели не исчерпывают юнит и не дают exhaustedMaterial',
    () async {
      final _Generator generator = _Generator((RoundRequest request, int call) {
        final UnitCardRequest unit = request.units.single;
        return RoundReply(
          units: <UnitReply>[
            UnitReply(
              unitId: unit.unitId,
              cards: <AcceptanceCard>[
                _card(unit.unitId, 0),
                _card(unit.unitId, 1),
                _card(unit.unitId, 2),
              ],
              shortfallReason: ShortfallReason.duplicates,
            ),
          ],
        );
      });
      final GenerationRoundResult result = await GenerationRoundLoop(
        quotas: _quotas(<String, int>{'u': 100}),
        generator: generator,
        pipeline: _pipeline(),
      ).run();

      expect(result.exhaustedUnits, isEmpty, reason: 'дубли — не исчерпание');
      expect(
        result.modelShortfallReasons[ShortfallReason.duplicates],
        greaterThan(0),
      );
      expect(result.stopReason, RoundStopReason.maxRounds);
    },
  );
  test('предохранитель волн масштабируется с заказом', () {
    expect(GenerationRoundLoop.maxRoundsFor(10), greaterThanOrEqualTo(4));
    expect(GenerationRoundLoop.maxRoundsFor(50), greaterThanOrEqualTo(4));
    expect(GenerationRoundLoop.maxRoundsFor(300), lessThanOrEqualTo(12));
    expect(
      GenerationRoundLoop.maxRoundsFor(300),
      greaterThanOrEqualTo(GenerationRoundLoop.maxRoundsFor(50)),
      reason: 'большой заказ не должен получать меньше волн',
    );
  });
}
