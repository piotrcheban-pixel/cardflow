/// Учёт исполнения квот P4.
///
/// Его задача — не планирование, а фактическое исполнение готового плана:
/// сколько карточек принято, сколько осталось за юнитом и как переносится
/// остаток исчерпанного юнита. Три разных понятия:
///
/// * [initialQuotaByUnit] — исходные `mᵢ`, неизменяемы;
/// * [activeTargetByUnit] — текущая квота с учётом перераспределений;
/// * [remainingByUnit] — фактический остаток.
///
/// Инвариант: `Σ remainingByUnit == plannedCards − accepted`. Остаток не
/// становится отрицательным: [recordAccepted] забирает не больше, чем есть.
library;

import 'dart:math' as math;

import 'package:cardflow/domain/generation/acceptance/quota_contract.dart';

/// Журнал квот исполнения.
final class QuotaLedger {
  QuotaLedger._(
    this.initialQuotaByUnit,
    this.activeTargetByUnit,
    this.remainingByUnit,
  );

  /// Создаёт журнал по готовому контракту.
  factory QuotaLedger.fromQuotas(GenerationQuotas quotas) {
    final Map<String, int> initial = <String, int>{
      for (final UnitQuota unit in quotas.units) unit.id: unit.quota,
    };
    return QuotaLedger._(
      Map<String, int>.unmodifiable(initial),
      Map<String, int>.unmodifiable(initial),
      Map<String, int>.unmodifiable(initial),
    );
  }

  /// Журнал из сохранённого состояния (P7.2, resume после перезапуска).
  ///
  /// [initialQuotaByUnit] — квоты плана P2 (не меняются), [remainingByUnit] —
  /// остаток по юнитам из снимка (`quotaTarget − quotaDone`), [activeTargetByUnit]
  /// — текущая квота с учётом перераспределений; по умолчанию равен остатку:
  /// после resume план нового раунда — ровно остаток плана.
  ///
  /// Ключи трёх карт обязаны совпадать, значения неотрицательны; иначе
  /// [ArgumentError]: «примерно такое» состояние не подставляется.
  factory QuotaLedger.restored({
    required Map<String, int> initialQuotaByUnit,
    required Map<String, int> remainingByUnit,
    Map<String, int>? activeTargetByUnit,
  }) {
    final Map<String, int> initial = Map<String, int>.of(initialQuotaByUnit);
    final Map<String, int> remaining = Map<String, int>.of(remainingByUnit);
    final Map<String, int> targets = activeTargetByUnit == null
        ? Map<String, int>.of(remainingByUnit)
        : Map<String, int>.of(activeTargetByUnit);
    _requireSameKeys(initial, remaining, 'remainingByUnit');
    _requireSameKeys(initial, targets, 'activeTargetByUnit');
    for (final MapEntry<String, int> entry in <String, int>{
      ...initial,
      ...remaining,
      ...targets,
    }.entries) {
      if (entry.value < 0) {
        throw ArgumentError.value(
          entry.value,
          'quotas',
          'Отрицательное значение квоты у юнита ${entry.key}',
        );
      }
    }
    return QuotaLedger._(
      Map<String, int>.unmodifiable(initial),
      Map<String, int>.unmodifiable(targets),
      Map<String, int>.unmodifiable(remaining),
    );
  }

  /// Ключи [values] совпадают с ключами [base]; иначе [ArgumentError].
  static void _requireSameKeys(
    Map<String, int> base,
    Map<String, int> values,
    String name,
  ) {
    if (base.length != values.length) {
      throw ArgumentError.value(
        name,
        name,
        'Набор юнитов не совпадает с исходными квотами',
      );
    }
    for (final String unitId in base.keys) {
      if (!values.containsKey(unitId)) {
        throw ArgumentError.value(unitId, name, 'Нет значения для юнита');
      }
    }
  }

  /// Исходные квоты; не меняются.
  final Map<String, int> initialQuotaByUnit;

  /// Текущая квота с учётом перераспределений; у exhausted — 0.
  final Map<String, int> activeTargetByUnit;

  /// Фактический остаток по юнитам.
  final Map<String, int> remainingByUnit;

  /// Сумма остатков; равна `plannedCards − accepted`.
  int get totalRemaining {
    var total = 0;
    for (final int value in remainingByUnit.values) {
      total += value;
    }
    return total;
  }

  /// true — юнит исчерпан (его активная квота нулевая).
  bool isExhausted(String unitId) => (activeTargetByUnit[unitId] ?? 0) == 0;

  /// Учитывает принятые карточки юнита.
  ///
  /// Забирает не больше положительного остатка: отрицательным он не станет.
  QuotaLedger recordAccepted(String unitId, {int count = 1}) {
    if (count <= 0) return this;
    final int remaining = remainingByUnit[unitId] ?? 0;
    if (remaining <= 0) return this;
    final int take = math.min(count, remaining);
    final Map<String, int> next = Map<String, int>.of(remainingByUnit)
      ..[unitId] = remaining - take;
    return QuotaLedger._(
      initialQuotaByUnit,
      activeTargetByUnit,
      Map<String, int>.unmodifiable(next),
    );
  }

  /// Помечает юнит исчерпанным и переносит его положительный остаток.
  ///
  /// Получатели — активные юниты (положительная `activeTargetByUnit`), кроме
  /// перечисленных в [excludeUnitIds]; перенос пропорционален их текущим
  /// квотам. Если получателей нет, остаток сохраняется как честный shortfall.
  QuotaLedger exhaust(
    String unitId, {
    Set<String> excludeUnitIds = const <String>{},
  }) {
    final Map<String, int> nextTargets = Map<String, int>.of(activeTargetByUnit)
      ..[unitId] = 0;
    final Map<String, int> nextRemaining = Map<String, int>.of(remainingByUnit);
    final int amount = nextRemaining[unitId] ?? 0;

    if (amount > 0) {
      final Map<String, int> weights = <String, int>{
        for (final MapEntry<String, int> entry in nextTargets.entries)
          if (entry.value > 0 && !excludeUnitIds.contains(entry.key))
            entry.key: entry.value,
      };
      final Map<String, int> shares = distributeByWeights(amount, weights);
      if (shares.isNotEmpty) {
        nextRemaining[unitId] = 0;
        for (final MapEntry<String, int> entry in shares.entries) {
          nextRemaining[entry.key] =
              (nextRemaining[entry.key] ?? 0) + entry.value;
          nextTargets[entry.key] = (nextTargets[entry.key] ?? 0) + entry.value;
        }
      }
    }

    return QuotaLedger._(
      initialQuotaByUnit,
      Map<String, int>.unmodifiable(nextTargets),
      Map<String, int>.unmodifiable(nextRemaining),
    );
  }

  /// Делит [total] по весам методом наибольших остатков.
  ///
  /// Нулевые и отрицательные веса игнорируются; при равных остатках порядок
  /// задаётся порядком ключей в [weights]. Возвращаются только ненулевые доли.
  static Map<String, int> distributeByWeights(
    int total,
    Map<String, int> weights,
  ) {
    if (total <= 0) return <String, int>{};
    final List<MapEntry<String, int>> entries = <MapEntry<String, int>>[
      for (final MapEntry<String, int> entry in weights.entries)
        if (entry.value > 0) entry,
    ];
    if (entries.isEmpty) return <String, int>{};

    var sum = 0;
    for (final MapEntry<String, int> entry in entries) {
      sum += entry.value;
    }
    if (sum == 0) return <String, int>{};

    final Map<String, int> base = <String, int>{};
    final Map<String, int> remainders = <String, int>{};
    var allocated = 0;
    for (final MapEntry<String, int> entry in entries) {
      final int numerator = total * entry.value;
      final int share = numerator ~/ sum;
      base[entry.key] = share;
      remainders[entry.key] = numerator % sum;
      allocated += share;
    }

    final int rest = total - allocated;
    final List<MapEntry<String, int>> order = <MapEntry<String, int>>[
      ...entries,
    ];
    final Map<String, int> index = <String, int>{
      for (var i = 0; i < entries.length; i++) entries[i].key: i,
    };
    order.sort((MapEntry<String, int> left, MapEntry<String, int> right) {
      final int byRemainder = remainders[right.key]!.compareTo(
        remainders[left.key]!,
      );
      if (byRemainder != 0) return byRemainder;
      return index[left.key]!.compareTo(index[right.key]!);
    });

    final Map<String, int> extra = <String, int>{};
    for (var i = 0; i < rest; i++) {
      final String key = order[i % order.length].key;
      extra[key] = (extra[key] ?? 0) + 1;
    }

    final Map<String, int> result = <String, int>{};
    for (final MapEntry<String, int> entry in entries) {
      final int value = (base[entry.key] ?? 0) + (extra[entry.key] ?? 0);
      if (value > 0) result[entry.key] = value;
    }
    return result;
  }
}
