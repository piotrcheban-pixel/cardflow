/// Контроллер точечного Coverage-Repair (UICE, сессия 4).
///
/// Расширяет механизм Сессии 3 (`<coverage>` / `<already_created>`):
/// [FilterMask] применяется к Gold-плану **до** diff с принятыми карточками,
/// поэтому repair не требует концептов, которые пользователь запретил.
///
/// Дефицит считается только по «широким» концептам (definition/formula/
/// classification/relation): именно их теряет дешёвая генерация (A6 G1), и
/// именно для них включается reasoning на одну микро-карточку.
library;

import 'package:tezo/core/intent/filter_mask.dart';

/// Один дефицит покрытия.
final class CoverageDeficit {
  /// Создаёт дефицит.
  const CoverageDeficit({
    required this.concept,
    required this.priority,
    required this.reason,
  });

  /// Концепт, который не покрыт.
  final ConceptRef concept;

  /// Приоритет 0…1 (широкие — выше).
  final double priority;

  /// Машинная причина (`uncovered`, `partial_only`, …).
  final String reason;

  /// JSON для аудита.
  Map<String, Object?> toJson() => <String, Object?>{
    'concept': concept.toJson(),
    'priority': priority,
    'reason': reason,
  };

  @override
  String toString() =>
      'CoverageDeficit(${concept.id}, priority: ${priority.toStringAsFixed(2)}, '
      '$reason)';
}

/// План ремонта покрытия.
final class CoverageRepairPlan {
  /// Создаёт план.
  const CoverageRepairPlan({
    required this.deficits,
    required this.targets,
    required this.filteredGoldCount,
    required this.originalGoldCount,
    required this.skippedByMask,
    required this.overflow,
    required this.maxTargets,
    this.exactCardCount,
    this.acceptedCount = 0,
  });

  /// Все дефициты после маски (в порядке приоритета).
  final List<CoverageDeficit> deficits;

  /// Сколько ремонтов реально можно/нужно выполнить (с учётом exact-числа и
  /// [maxTargets]).
  final List<CoverageDeficit> targets;

  /// Размер Gold-плана после маски.
  final int filteredGoldCount;

  /// Размер исходного Gold-плана.
  final int originalGoldCount;

  /// Сколько концептов исключено маской до diff.
  final int skippedByMask;

  /// Принято больше, чем `exactCardCount` (ремонт не нужен, нужен тримминг).
  final bool overflow;

  /// Технический кап ремонтов.
  final int maxTargets;

  /// Требуемое точное число карточек; `null` — не задано.
  final int? exactCardCount;

  /// Сколько карточек уже принято.
  final int acceptedCount;

  /// Есть ли что ремонтировать.
  bool get canRepair => targets.isNotEmpty;

  /// Сколько ремонтов запланировано.
  int get plannedRepairs => targets.length;

  /// JSON для аудита.
  Map<String, Object?> toJson() => <String, Object?>{
    'filtered_gold': filteredGoldCount,
    'original_gold': originalGoldCount,
    'skipped_by_mask': skippedByMask,
    'deficits': <Object?>[
      for (final CoverageDeficit deficit in deficits) deficit.toJson(),
    ],
    'targets': <Object?>[
      for (final CoverageDeficit target in targets) target.concept.id,
    ],
    'overflow': overflow,
    'max_targets': maxTargets,
    'accepted': acceptedCount,
    if (exactCardCount != null) 'exact': exactCardCount,
  };

  @override
  String toString() =>
      'CoverageRepairPlan(deficits: ${deficits.length}, '
      'targets: ${targets.length}, mask-skipped: $skippedByMask)';
}

/// Считает дефицит покрытия и выбирает концепты для точечного добора.
class CoverageRepairController {
  /// Создаёт контроллер.
  const CoverageRepairController({
    this.maxTargets = 8,
    this.includePartial = true,
  });

  /// Максимум точечных вызовов за прогон (бюджет цены).
  final int maxTargets;

  /// Считать ли частично покрытые концепты дефицитом.
  final bool includePartial;

  /// Вычисляет план ремонта.
  ///
  /// [goldPlan] — концепты до маски; маска применяется **первой**, до diff.
  /// [coveredConceptIds] — id концептов, покрытых принятыми карточками.
  CoverageRepairPlan computeDeficit({
    required List<ConceptRef> goldPlan,
    required Set<String> coveredConceptIds,
    FilterMask mask = FilterMask.empty,
    int? exactCardCount,
    int acceptedCount = 0,
  }) {
    // Главное условие: маска ДО diff, а не после.
    final List<ConceptRef> filtered = mask.apply(goldPlan);
    final List<CoverageDeficit> deficits = <CoverageDeficit>[];
    for (var index = 0; index < filtered.length; index++) {
      final ConceptRef concept = filtered[index];
      if (coveredConceptIds.contains(concept.id)) continue;
      // invertCoverage («только сложные моменты») сужает сам дефицит до
      // широких концептов; excludedFromRepair оставляет концепт в отчёте, но
      // убирает из targets ниже.
      if (mask.invertCoverage && !concept.isBroad) continue;
      deficits.add(
        CoverageDeficit(
          concept: concept,
          priority: _priorityOf(concept, index),
          reason: 'uncovered',
        ),
      );
    }
    deficits.sort((CoverageDeficit left, CoverageDeficit right) {
      final int byPriority = right.priority.compareTo(left.priority);
      if (byPriority != 0) return byPriority;
      return left.concept.id.compareTo(right.concept.id);
    });

    final bool overflow =
        exactCardCount != null && acceptedCount > exactCardCount;
    int budget = maxTargets;
    if (exactCardCount != null) {
      final int remaining = exactCardCount - acceptedCount;
      if (remaining <= 0) budget = 0;
      if (remaining < budget) budget = remaining;
    }
    final List<CoverageDeficit> repairable = <CoverageDeficit>[
      for (final CoverageDeficit deficit in deficits)
        if (mask.allowsRepair(deficit.concept)) deficit,
    ];
    final List<CoverageDeficit> targets = overflow || budget <= 0
        ? const <CoverageDeficit>[]
        : List<CoverageDeficit>.unmodifiable(repairable.take(budget));

    return CoverageRepairPlan(
      deficits: List<CoverageDeficit>.unmodifiable(deficits),
      targets: targets,
      filteredGoldCount: filtered.length,
      originalGoldCount: goldPlan.length,
      skippedByMask: goldPlan.length - filtered.length,
      overflow: overflow,
      maxTargets: maxTargets,
      exactCardCount: exactCardCount,
      acceptedCount: acceptedCount,
    );
  }

  /// Приоритет концепта: широкие и «дорогие» важнее узких деталей.
  double _priorityOf(ConceptRef concept, int index) {
    final double base;
    switch (concept.type) {
      case ConceptType.definition:
        base = 1;
      case ConceptType.formula:
        base = 0.95;
      case ConceptType.relation:
        base = 0.9;
      case ConceptType.classification:
        base = 0.85;
      case ConceptType.code:
        base = 0.8;
      case ConceptType.procedure:
        base = 0.5;
      case ConceptType.date:
        base = 0.45;
      case ConceptType.numeric:
        base = 0.4;
      case ConceptType.name:
        base = 0.35;
      case ConceptType.example:
        base = 0.3;
      case ConceptType.metaQuestion:
        base = 0.25;
      case ConceptType.trivia:
        base = 0.1;
    }
    final double breadthBonus = concept.isBroad ? 0.05 : 0;
    final double orderBonus = 1 / (1000 + index);
    return base + breadthBonus + orderBonus;
  }
}
