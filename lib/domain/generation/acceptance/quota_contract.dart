/// Входной контракт P2 → P4: готовые квоты плана.
///
/// P4 не строит план и не распределяет начальные квоты: [GenerationQuotas]
/// приходит от планировщика P2. Инвариант: `plannedCards == 0` с пустым
/// списком юнитов **или** `plannedCards > 0` и `Σquota == plannedCards`.
///
/// Невалидный план отклоняется до запуска цикла: P4 не подменяет P2 и не
/// пытается «починить» отсутствующие квоты. Отсутствие материала — это
/// `PlanInfeasible(noMaterial)` на стороне планировщика.
library;

import 'package:cardflow/domain/generation/coverage/coverage_state.dart';

/// Квота одного юнита плана.
final class UnitQuota {
  /// Создаёт квоту.
  const UnitQuota({
    required this.id,
    required this.quota,
    this.capacityEstimate,
  }) : assert(id != '', 'У квоты обязан быть id'),
       assert(quota >= 0, 'Квота не может быть отрицательной'),
       assert(
         capacityEstimate == null || capacityEstimate >= 0,
         'Оценка ёмкости не может быть отрицательной',
       );

  /// Стабильный id юнита.
  final String id;

  /// Квота `mᵢ`; сумма по плану равна `plannedCards`.
  final int quota;

  /// Оценка ёмкости материала — только для диагностики `stretchUnits`.
  ///
  /// Никогда не ограничивает запросы P4.
  final int? capacityEstimate;
}

/// Готовый план квот для исполнения.
final class GenerationQuotas {
  /// Создаёт контракт; невалидный план отклоняется до запуска цикла.
  factory GenerationQuotas({
    required int plannedCards,
    required List<UnitQuota> units,
    CoverageState? coverage,
  }) {
    if (plannedCards < 0) {
      throw ArgumentError.value(
        plannedCards,
        'plannedCards',
        'Цель плана не может быть отрицательной',
      );
    }
    final Set<String> ids = <String>{};
    var total = 0;
    for (final UnitQuota unit in units) {
      if (unit.id.isEmpty) {
        throw ArgumentError.value(unit.id, 'units', 'У квоты обязан быть id');
      }
      if (!ids.add(unit.id)) {
        throw ArgumentError.value(unit.id, 'units', 'Дубликат id квоты');
      }
      if (unit.quota < 0) {
        throw ArgumentError.value(
          unit.quota,
          'units',
          'Квота не может быть отрицательной',
        );
      }
      final int? capacity = unit.capacityEstimate;
      if (capacity != null && capacity < 0) {
        throw ArgumentError.value(
          capacity,
          'units',
          'Оценка ёмкости не может быть отрицательной',
        );
      }
      total += unit.quota;
    }

    if (plannedCards == 0) {
      if (units.isNotEmpty) {
        throw ArgumentError.value(
          units.length,
          'units',
          'При нулевой цели квоты должны быть пустыми',
        );
      }
    } else {
      if (units.isEmpty) {
        throw ArgumentError.value(
          0,
          'units',
          'При положительной цели нужны квоты (P2: PlanInfeasible(noMaterial))',
        );
      }
      if (total != plannedCards) {
        throw ArgumentError.value(
          total,
          'units',
          'Сумма квот должна равняться plannedCards ($plannedCards)',
        );
      }
    }

    return GenerationQuotas._(
      plannedCards: plannedCards,
      units: List<UnitQuota>.unmodifiable(units),
      coverage: coverage ?? CoverageState.empty(),
    );
  }

  GenerationQuotas._({
    required this.plannedCards,
    required this.units,
    required this.coverage,
  }) : _byId = Map<String, UnitQuota>.unmodifiable(<String, UnitQuota>{
         for (final UnitQuota unit in units) unit.id: unit,
       });

  /// Цель плана `N`.
  final int plannedCards;

  /// Квоты юнитов.
  final List<UnitQuota> units;

  /// Начальное состояние покрытия P3.
  final CoverageState coverage;

  final Map<String, UnitQuota> _byId;

  /// Сумма квот.
  int get totalQuota {
    var total = 0;
    for (final UnitQuota unit in units) {
      total += unit.quota;
    }
    return total;
  }

  /// Квота по id; `null` — юнита нет.
  UnitQuota? unitById(String id) => _byId[id];
}
