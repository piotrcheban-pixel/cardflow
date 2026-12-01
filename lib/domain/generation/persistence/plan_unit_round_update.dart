/// Поквартальное обновление плана после волны/попытки (ADR-068).
///
/// `GenerationRoundResult` (P4) несёт агрегаты прогона (`acceptedByUnit`,
/// `remainingQuotaByUnit`, `exhaustedUnits`, `stopReason`), но **не** хранит
/// серию `fewFacts` и глубину попыток юнита: они живут во внутреннем состоянии
/// `GenerationRoundLoop`. Поэтому store принимает явные абсолютные значения
/// (не дельты — повтор идемпотентен) отдельными записями.
library;

import 'package:cardflow/domain/generation/persistence/plan_unit_status.dart';

/// Изменение полей юнита плана за раунд; `null` — поле не меняется.
final class PlanUnitRoundUpdate {
  /// Создаёт обновление.
  const PlanUnitRoundUpdate({
    required this.unitId,
    this.attempt,
    this.fewFactsStreak,
    this.topUpAttempts,
    this.status,
    this.lastReason,
    this.clearLastReason = false,
  }) : assert(unitId != ''),
       assert(attempt == null || attempt >= 0),
       assert(fewFactsStreak == null || fewFactsStreak >= 0),
       assert(topUpAttempts == null || topUpAttempts >= 0);

  /// Юнит плана.
  final String unitId;

  /// Глубина повторов юнита (абсолютное значение).
  final int? attempt;

  /// Серия `fewFacts` подряд (абсолютное значение).
  final int? fewFactsStreak;

  /// Сколько доборов пришлось на юнит (абсолютное значение).
  final int? topUpAttempts;

  /// Явный статус; `null` — статус выводится из результата раунда.
  final PlanUnitStatus? status;

  /// Машинный код причины для `exhausted`/`failed`.
  final String? lastReason;

  /// true — сбросить `last_reason` в `NULL` (успешное продолжение после ошибки).
  final bool clearLastReason;

  @override
  String toString() =>
      'PlanUnitRoundUpdate($unitId, ${status?.wireName ?? '—'}, '
      'attempt: ${attempt ?? '—'}, fewFacts: ${fewFactsStreak ?? '—'})';
}
