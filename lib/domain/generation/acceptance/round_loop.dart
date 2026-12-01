/// Цикл раундов P4: исполнение готового плана квот.
///
/// Внешних волн не больше [GenerationRoundLoop.maxRounds]. Первая волна
/// запрашивает ровно цель плана; добор ограничен [GenerationRoundLoop.topUpPerRoundCapFor]
/// и распределяется по положительным остаткам квот. fewFacts и
/// перераспределение остатка обрабатываются внутри волны, не увеличивая число
/// раундов. Готовые квоты приходят из P2: P4 не планирует заново.
library;

import 'dart:math' as math;

import 'package:cardflow/domain/generation/acceptance/pipeline.dart';
import 'package:cardflow/domain/generation/acceptance/quota_contract.dart';
import 'package:cardflow/domain/generation/acceptance/quota_ledger.dart';
import 'package:cardflow/domain/generation/acceptance/round_result.dart';
import 'package:cardflow/domain/generation/card_reason_code.dart';
import 'package:cardflow/domain/generation/coverage/coverage_prompt.dart';
import 'package:cardflow/domain/generation/coverage/coverage_state.dart';

/// Вид запроса к генератору.
enum RoundRequestKind {
  /// Первая волна: полный заказ.
  initial,

  /// Добор следующей волны.
  topUp,

  /// Повтор после fewFacts с расширенной стратегией.
  expandedRetry,

  /// Перераспределение квоты исчерпанного юнита.
  redistribution,
}

/// Запрос карточек по одному юниту.
final class UnitCardRequest {
  /// Создаёт запрос.
  const UnitCardRequest({
    required this.unitId,
    required this.requested,
    required this.coverageBlock,
    this.expanded = false,
  });

  /// Юнит.
  final String unitId;

  /// Сколько карточек запрошено; больше не принимается от юнита в этом вызове.
  final int requested;

  /// Готовый `<coverage>` для этого юнита.
  final String coverageBlock;

  /// true — расширенная стратегия (другие якоря/аспекты), без изменения
  /// статусов элементов материала.
  final bool expanded;
}

/// Запрос одной волны/внутренней попытки.
final class RoundRequest {
  /// Создаёт запрос.
  RoundRequest({
    required this.round,
    required this.kind,
    required List<UnitCardRequest> units,
  }) : units = List<UnitCardRequest>.unmodifiable(units);

  /// Номер внешней волны, 1-based.
  final int round;

  /// Вид запроса.
  final RoundRequestKind kind;

  /// Запросы по юнитам.
  final List<UnitCardRequest> units;

  /// Сумма запрошенных карточек.
  int get requestedCards {
    var total = 0;
    for (final UnitCardRequest unit in units) {
      total += unit.requested;
    }
    return total;
  }
}

/// Ответ по одному юниту.
final class UnitReply {
  /// Создаёт ответ.
  UnitReply({
    required this.unitId,
    List<AcceptanceCard> cards = const <AcceptanceCard>[],
    this.fewFacts = false,
  }) : cards = List<AcceptanceCard>.unmodifiable(cards);

  /// Юнит.
  final String unitId;

  /// Карточки ответа.
  final List<AcceptanceCard> cards;

  /// Модель сообщила, что материала мало.
  final bool fewFacts;
}

/// Ответ генератора на запрос.
final class RoundReply {
  /// Создаёт ответ.
  RoundReply({required List<UnitReply> units, this.httpCalls = 1})
    : units = List<UnitReply>.unmodifiable(units);

  /// Ответы по юнитам.
  final List<UnitReply> units;

  /// Сколько HTTP-вызовов сделал адаптер (может не совпадать с числом
  /// вызовов порта).
  final int httpCalls;

  /// Ответ юнита; `null` — ответа нет.
  UnitReply? replyFor(String unitId) {
    for (final UnitReply unit in units) {
      if (unit.unitId == unitId) return unit;
    }
    return null;
  }
}

/// Порт генерации карточек для цикла.
abstract interface class GenerationRoundGenerator {
  /// Запрашивает карточки.
  Future<RoundReply> generate(RoundRequest request);
}

/// Исполнитель плана квот.
final class GenerationRoundLoop {
  /// Создаёт цикл.
  GenerationRoundLoop({
    required this.quotas,
    required this.generator,
    required this.pipeline,
  });

  /// Предел внешних волн.
  static const int maxRounds = 2;

  /// Один expanded-повтор на эпизод fewFacts юнита.
  static const int maxExpandedRetriesPerUnitPerEpisode = 1;

  /// Одно перераспределение на волну.
  static const int maxRedistributionsPerWave = 1;

  /// Верхняя граница вызовов генератора за волну.
  static const int maxGeneratorCallsPerWave = 4;

  /// Готовые квоты.
  final GenerationQuotas quotas;

  /// Порт генерации.
  final GenerationRoundGenerator generator;

  /// Конвейер приёмки.
  final CardAcceptancePipeline pipeline;

  /// `topUpPerRoundCap(N) = max(20, ceil(0.8·N))`.
  static int topUpPerRoundCapFor(int plannedCards) =>
      math.max(20, (plannedCards * 4 + 4) ~/ 5);

  /// Сколько карточек запросить в следующей волне.
  ///
  /// Первый раунд сюда не приходит: он запрашивает весь остаток цели.
  /// Коэффициент предыдущей волны ограничивается `[0.3, 1.0]`; при
  /// неизвестной урожайности — оценка `remaining × 1.3`.
  static int requestNextFor({
    required int remaining,
    required double? previousRoundYield,
    required int plannedCards,
  }) {
    if (remaining <= 0) return 0;
    final int cap = topUpPerRoundCapFor(plannedCards);
    final double? rate = previousRoundYield;
    if (rate == null || !rate.isFinite) {
      return math.min((remaining * 1.3).ceil(), cap);
    }
    final double clamped = rate.clamp(0.3, 1.0).toDouble();
    return math.min((remaining / clamped).ceil(), cap);
  }

  /// Исполняет план.
  Future<GenerationRoundResult> run() async {
    final _RunState state = _RunState(
      ledger: QuotaLedger.fromQuotas(quotas),
      coverage: quotas.coverage,
    );
    var stop = RoundStopReason.done;

    while (true) {
      final int remaining = quotas.plannedCards - state.accepted;
      if (remaining <= 0) {
        stop = RoundStopReason.done;
        break;
      }
      final List<UnitQuota> active = _activeUnits(state);
      if (active.isEmpty) {
        stop = RoundStopReason.exhaustedMaterial;
        break;
      }
      if (state.rounds >= maxRounds) {
        stop = RoundStopReason.maxRounds;
        break;
      }

      final int requestTotal = state.rounds == 0
          ? remaining
          : requestNextFor(
              remaining: remaining,
              previousRoundYield: state.roundYields.last.acceptanceRate,
              plannedCards: quotas.plannedCards,
            );
      if (requestTotal <= 0) {
        stop = RoundStopReason.nothingToRequest;
        break;
      }

      final Map<String, int> allocation = state.rounds == 0
          ? _initialAllocation(state, active)
          : _allocateByRemaining(state, requestTotal, active);
      if (allocation.isEmpty) {
        stop = RoundStopReason.nothingToRequest;
        break;
      }

      await _runWave(
        state,
        allocation: allocation,
        kind: state.rounds == 0
            ? RoundRequestKind.initial
            : RoundRequestKind.topUp,
      );
      state.rounds++;
    }

    return _buildResult(state, stop);
  }

  List<UnitQuota> _activeUnits(_RunState state) => <UnitQuota>[
    for (final UnitQuota unit in quotas.units)
      if ((state.ledger.activeTargetByUnit[unit.id] ?? 0) > 0) unit,
  ];

  Map<String, int> _initialAllocation(_RunState state, List<UnitQuota> active) {
    return <String, int>{
      for (final UnitQuota unit in active)
        if ((state.ledger.activeTargetByUnit[unit.id] ?? 0) > 0)
          unit.id: state.ledger.activeTargetByUnit[unit.id]!,
    };
  }

  Map<String, int> _allocateByRemaining(
    _RunState state,
    int total,
    List<UnitQuota> active,
  ) {
    return QuotaLedger.distributeByWeights(total, <String, int>{
      for (final UnitQuota unit in active)
        unit.id: state.ledger.remainingByUnit[unit.id] ?? 0,
    });
  }

  Map<String, int> _remainingAllocation(
    _RunState state,
    Iterable<String> unitIds,
  ) {
    final Map<String, int> allocation = <String, int>{};
    for (final String unitId in unitIds) {
      if (state.exhausted.contains(unitId)) continue;
      final int remaining = state.ledger.remainingByUnit[unitId] ?? 0;
      if (remaining > 0) {
        allocation[unitId] = remaining;
      } else {
        state.fewFactsStreak[unitId] = 0;
      }
    }
    return allocation;
  }

  Future<void> _runWave(
    _RunState state, {
    required Map<String, int> allocation,
    required RoundRequestKind kind,
  }) async {
    final int waveAccepted = state.accepted;
    final int waveRequested = state.requestedTotal;
    final int waveGeneratorCalls = state.generatorCalls;
    final int waveHttpCalls = state.httpCalls;

    final Set<String> retryUnits = <String>{};
    final RoundReply initialReply = await _call(
      state,
      kind: kind,
      allocation: allocation,
      expanded: false,
    );
    final Set<String> exhaustedNow = _updateStreaks(
      state,
      allocation,
      initialReply,
      allowRetry: true,
      retryUnits: retryUnits,
    );
    await _processReply(state, allocation, initialReply);

    final Map<String, int> retryAllocation = _remainingAllocation(
      state,
      retryUnits,
    );
    if (retryAllocation.isNotEmpty) {
      state.expandedRetryUnits += retryAllocation.length;
      state.expandedRetryCards += _sum(retryAllocation);
      final RoundReply retryReply = await _call(
        state,
        kind: RoundRequestKind.expandedRetry,
        allocation: retryAllocation,
        expanded: true,
      );
      exhaustedNow.addAll(
        _updateStreaks(
          state,
          retryAllocation,
          retryReply,
          allowRetry: false,
          retryUnits: <String>{},
        ),
      );
      await _processReply(state, retryAllocation, retryReply);
    }

    final Map<String, int> shares = _exhaustUnits(state, exhaustedNow);
    if (shares.isNotEmpty) {
      state.redistributionRequests++;
      state.redistributedCards += _sum(shares);
      final Set<String> afterRedistributionRetry = <String>{};
      final RoundReply redistributionReply = await _call(
        state,
        kind: RoundRequestKind.redistribution,
        allocation: shares,
        expanded: false,
      );
      final Set<String> secondExhausted = _updateStreaks(
        state,
        shares,
        redistributionReply,
        allowRetry: true,
        retryUnits: afterRedistributionRetry,
      );
      await _processReply(state, shares, redistributionReply);

      final Map<String, int> secondRetry = _remainingAllocation(
        state,
        afterRedistributionRetry,
      );
      if (secondRetry.isNotEmpty) {
        state.expandedRetryUnits += secondRetry.length;
        state.expandedRetryCards += _sum(secondRetry);
        final RoundReply secondReply = await _call(
          state,
          kind: RoundRequestKind.expandedRetry,
          allocation: secondRetry,
          expanded: true,
        );
        secondExhausted.addAll(
          _updateStreaks(
            state,
            secondRetry,
            secondReply,
            allowRetry: false,
            retryUnits: <String>{},
          ),
        );
        await _processReply(state, secondRetry, secondReply);
      }

      if (secondExhausted.isNotEmpty) {
        final Map<String, int> moved = _exhaustUnits(state, secondExhausted);
        state.redistributedCards += _sum(moved);
      }
    }

    state.roundYields.add(
      RoundYield(
        round: state.rounds + 1,
        requestedCards: state.requestedTotal - waveRequested,
        acceptedCards: state.accepted - waveAccepted,
        generatorCalls: state.generatorCalls - waveGeneratorCalls,
        httpCalls: state.httpCalls - waveHttpCalls,
      ),
    );
  }

  Future<RoundReply> _call(
    _RunState state, {
    required RoundRequestKind kind,
    required Map<String, int> allocation,
    required bool expanded,
  }) async {
    final List<UnitCardRequest> units = <UnitCardRequest>[
      for (final MapEntry<String, int> entry in allocation.entries)
        UnitCardRequest(
          unitId: entry.key,
          requested: entry.value,
          coverageBlock: buildPromptContextBlocks(
            coverage: state.coverage,
            unitId: entry.key,
          ).coverage,
          expanded: expanded,
        ),
    ];
    final RoundRequest request = RoundRequest(
      round: state.rounds + 1,
      kind: kind,
      units: units,
    );
    state.generatorCalls++;
    final RoundReply reply = await generator.generate(request);
    state.httpCalls += reply.httpCalls;
    state.requestedTotal += request.requestedCards;
    return reply;
  }

  Future<Map<String, int>> _processReply(
    _RunState state,
    Map<String, int> allocation,
    RoundReply reply,
  ) async {
    final Map<String, int> acceptedByUnit = <String, int>{};
    for (final MapEntry<String, int> entry in allocation.entries) {
      final String unitId = entry.key;
      final int requested = entry.value;
      final UnitReply? unitReply = reply.replyFor(unitId);
      final List<AcceptanceCard> cards =
          unitReply?.cards ?? const <AcceptanceCard>[];
      var acceptedHere = 0;
      for (final AcceptanceCard card in cards) {
        if (acceptedHere >= requested) break;
        if (state.accepted >= quotas.plannedCards) break;
        final int remaining = state.ledger.remainingByUnit[unitId] ?? 0;
        if (remaining <= 0) break;
        // P5: unit, для которого отправлен запрос, назначает приложение, а не
        // модель. Значение из payload (`source_unit_id`) не читается; адаптер
        // мог положить своё — оно перекрывается контекстом цикла.
        final AcceptanceCard contextual = card.sourceUnitId == unitId
            ? card
            : card.withSourceUnit(unitId);
        final CardVerdict verdict = await pipeline.evaluate(contextual);
        if (verdict.isAccepted) {
          final String cardId = 'accepted#${state.accepted}';
          state.ledger = state.ledger.recordAccepted(unitId);
          state.accepted++;
          acceptedHere++;
          state.acceptedByUnit[unitId] =
              (state.acceptedByUnit[unitId] ?? 0) + 1;
          state.coverage = state.coverage.acceptCard(
            cardId: cardId,
            front: card.front,
            back: card.back,
          );
          continue;
        }
        final CardReasonCode? reason = verdict.reason;
        if (reason != null) {
          state.rejectedByReason[reason] =
              (state.rejectedByReason[reason] ?? 0) + 1;
          state.coverage = state.coverage.rejectCard(
            unitId: unitId,
            front: card.front,
            reason: reason,
          );
          continue;
        }
        state.needsFixCards++;
      }
      acceptedByUnit[unitId] = acceptedHere;
    }
    return acceptedByUnit;
  }

  Set<String> _updateStreaks(
    _RunState state,
    Map<String, int> allocation,
    RoundReply reply, {
    required bool allowRetry,
    required Set<String> retryUnits,
  }) {
    final Set<String> exhausted = <String>{};
    for (final String unitId in allocation.keys) {
      final UnitReply? unitReply = reply.replyFor(unitId);
      final bool zeroCards = unitReply == null || unitReply.cards.isEmpty;
      final bool fewFacts = unitReply?.fewFacts ?? false;
      if (fewFacts && zeroCards) {
        final int streak = (state.fewFactsStreak[unitId] ?? 0) + 1;
        state.fewFactsStreak[unitId] = streak;
        if (streak == 1 && allowRetry && !state.exhausted.contains(unitId)) {
          retryUnits.add(unitId);
        } else if (streak >= 2) {
          exhausted.add(unitId);
        }
      } else {
        state.fewFactsStreak[unitId] = 0;
      }
    }
    return exhausted;
  }

  Map<String, int> _exhaustUnits(_RunState state, Iterable<String> unitIds) {
    final List<String> toExhaust = <String>[
      for (final String unitId in unitIds)
        if (!state.exhausted.contains(unitId) &&
            state.ledger.remainingByUnit.containsKey(unitId))
          unitId,
    ];
    if (toExhaust.isEmpty) return <String, int>{};
    final Set<String> excluded = toExhaust.toSet();
    // Сначала помечаем все исчерпанные в учёте, чтобы остаток одного не ушёл
    // другому исчерпанному юниту и не был запрошен повторно.
    state.exhausted.addAll(toExhaust);

    final Map<String, int> shares = <String, int>{};
    for (final String unitId in toExhaust) {
      final Map<String, int> before = Map<String, int>.of(
        state.ledger.remainingByUnit,
      );
      state.ledger = state.ledger.exhaust(unitId, excludeUnitIds: excluded);
      for (final UnitQuota unit in _activeUnits(state)) {
        final int delta =
            (state.ledger.remainingByUnit[unit.id] ?? 0) -
            (before[unit.id] ?? 0);
        if (delta > 0) {
          shares[unit.id] = (shares[unit.id] ?? 0) + delta;
        }
      }
    }
    return shares;
  }

  GenerationRoundResult _buildResult(_RunState state, RoundStopReason stop) {
    final int remaining = quotas.plannedCards - state.accepted;
    final double yHat = state.requestedTotal == 0
        ? 1.0
        : state.accepted / state.requestedTotal;
    final List<String> exhaustedUnits = <String>[
      for (final UnitQuota unit in quotas.units)
        if (state.exhausted.contains(unit.id)) unit.id,
    ];
    final List<String> stretchUnits = <String>[
      for (final UnitQuota unit in quotas.units)
        if (unit.capacityEstimate != null &&
            unit.quota > unit.capacityEstimate!)
          unit.id,
    ];
    return GenerationRoundResult(
      planned: quotas.plannedCards,
      accepted: state.accepted,
      requestedTotal: state.requestedTotal,
      generatorCalls: state.generatorCalls,
      httpCalls: state.httpCalls,
      yHat: yHat,
      rounds: state.rounds,
      remaining: remaining,
      rejectedByReason: state.rejectedByReason,
      shortfall: remaining,
      exhaustedUnits: exhaustedUnits,
      stretchUnits: stretchUnits,
      stopReason: stop,
      roundYields: state.roundYields,
      needsFixCards: state.needsFixCards,
      expandedRetryUnits: state.expandedRetryUnits,
      expandedRetryCards: state.expandedRetryCards,
      redistributionRequests: state.redistributionRequests,
      redistributedCards: state.redistributedCards,
      remainingQuotaByUnit: state.ledger.remainingByUnit,
      acceptedByUnit: <String, int>{
        for (final UnitQuota unit in quotas.units)
          unit.id: state.acceptedByUnit[unit.id] ?? 0,
      },
    );
  }

  static int _sum(Map<String, int> values) {
    var total = 0;
    for (final int value in values.values) {
      total += value;
    }
    return total;
  }
}

final class _RunState {
  _RunState({required this.ledger, required this.coverage});

  QuotaLedger ledger;
  CoverageState coverage;
  int accepted = 0;
  int requestedTotal = 0;
  int generatorCalls = 0;
  int httpCalls = 0;
  int rounds = 0;
  int needsFixCards = 0;
  int expandedRetryUnits = 0;
  int expandedRetryCards = 0;
  int redistributionRequests = 0;
  int redistributedCards = 0;
  final Map<CardReasonCode, int> rejectedByReason = <CardReasonCode, int>{};
  final Map<String, int> fewFactsStreak = <String, int>{};
  final Set<String> exhausted = <String>{};
  final Map<String, int> acceptedByUnit = <String, int>{};
  final List<RoundYield> roundYields = <RoundYield>[];
}
