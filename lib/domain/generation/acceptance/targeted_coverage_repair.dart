/// Настройки точечного Coverage-Repair (сессия 4, закрытие A6).
///
/// Фаза 1 — база без reasoning (`baseReasoning = disabled`); фаза 2 — после
/// приёмки колоды для каждого недостающего широкого концепта один микро-добор
/// с reasoning (`repairReasoning = providerDefault`). Repair не перезапрашивает
/// весь юнит: `<coverage>` сужается до одного элемента, `<cards>1</cards>`.
library;

import 'package:tezo/core/intent/filter_mask.dart';
import 'package:tezo/domain/generation/coverage/coverage_element.dart';
import 'package:tezo/domain/generation/reasoning_mode.dart';

/// Концепт, который добирается точечно.
final class CoverageRepairTarget {
  /// Создаёт цель ремонта.
  const CoverageRepairTarget({
    required this.elementId,
    required this.anchor,
    required this.kind,
  });

  /// id элемента покрытия (`cov:<unit>#N`).
  final String elementId;

  /// Дословный якорь материала.
  final String anchor;

  /// Вид элемента.
  final TargetKind kind;
}

/// Настройки двухфазного пайплайна.
final class TargetedCoverageRepairSettings {
  /// Создаёт настройки; по умолчанию механизм выключен (шов до A6).
  const TargetedCoverageRepairSettings({
    this.enabled = false,
    this.maxTargets = 8,
    this.maxOvershoot = 8,
    this.baseReasoning,
    this.hybridReasoning = false,
    this.includeAlreadyCreated = false,
    this.repairReasoning = ReasoningMode.providerDefault,
    this.filterMask = FilterMask.empty,
    this.includePartial = true,
  });

  /// Включён ли Targeted Coverage-Repair.
  final bool enabled;

  /// Максимум точечных ремонтов за прогон.
  final int maxTargets;

  /// Сколько карточек можно принять сверх плана (repair после 50/50).
  final int maxOvershoot;

  /// Режим reasoning базовой генерации; `null` — режим аккаунта.
  final ReasoningMode? baseReasoning;

  /// Гибридный reasoning Сессии 3 (S3-A2): первый запрос юнита с полным
  /// reasoning, последующие части/доборы — без. Взаимоисключающе с
  /// [baseReasoning] (если задан [baseReasoning], он сильнее).
  final bool hybridReasoning;

  /// Передавать ли `<already_created>` в базу (S3-A1.4).
  final bool includeAlreadyCreated;

  /// Режим reasoning точечного ремонта.
  final ReasoningMode repairReasoning;

  /// Маска Gold-плана (UICE).
  final FilterMask filterMask;

  /// Считать ли частично покрытые элементы дефицитом.
  final bool includePartial;

  /// Копия с заменой полей.
  TargetedCoverageRepairSettings copyWith({
    bool? enabled,
    int? maxTargets,
    int? maxOvershoot,
    ReasoningMode? baseReasoning,
    bool? hybridReasoning,
    bool? includeAlreadyCreated,
    ReasoningMode? repairReasoning,
    FilterMask? filterMask,
    bool? includePartial,
    bool clearBaseReasoning = false,
  }) {
    return TargetedCoverageRepairSettings(
      enabled: enabled ?? this.enabled,
      maxTargets: maxTargets ?? this.maxTargets,
      maxOvershoot: maxOvershoot ?? this.maxOvershoot,
      baseReasoning: clearBaseReasoning
          ? null
          : baseReasoning ?? this.baseReasoning,
      hybridReasoning: hybridReasoning ?? this.hybridReasoning,
      includeAlreadyCreated:
          includeAlreadyCreated ?? this.includeAlreadyCreated,
      repairReasoning: repairReasoning ?? this.repairReasoning,
      filterMask: filterMask ?? this.filterMask,
      includePartial: includePartial ?? this.includePartial,
    );
  }
}

/// Вид элемента покрытия → тип концепта UICE.
ConceptType conceptTypeOfTargetKind(TargetKind kind) {
  switch (kind) {
    case TargetKind.definition:
      return ConceptType.definition;
    case TargetKind.formula:
      return ConceptType.formula;
    case TargetKind.numeric:
      return ConceptType.numeric;
    case TargetKind.classification:
      return ConceptType.classification;
    case TargetKind.relation:
      return ConceptType.relation;
    case TargetKind.procedure:
      return ConceptType.procedure;
  }
}

/// Превращает элементы покрытия в Gold-план UICE (id сохраняется).
///
/// `segmentIndex` не заполняется: модель юнитов не обязана совпадать с
/// сегментами анализатора документа; область запроса уже применена к юнитам
/// до P1.
List<ConceptRef> coverageConceptRefs(Iterable<CoverageElement> elements) {
  return <ConceptRef>[
    for (final CoverageElement element in elements)
      ConceptRef(
        id: element.id,
        text: element.anchor,
        type: conceptTypeOfTargetKind(element.kind),
        anchor: element.anchor,
      ),
  ];
}
