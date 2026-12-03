/// Прогресс исполнения плана P4 для персистентности P7 (ADR-076).
///
/// Цикл раундов — единственное место, где известно, какие карточки приняты,
/// какие элементы покрытия изменились и какой номер попытки у юнита. Эти
/// данные отдаются приёмнику **по ходу** прогона, а не после него: падение
/// процесса на следующей волне не должно терять уже принятое.
///
/// Домен не знает ни drift, ни UI: здесь только значения, которые адаптер
/// (P-проводка) переводит в `DriftGenerationPlanStore.saveAccepted` и
/// `saveRoundCheckpoint`.
library;

import 'package:cardflow/domain/generation/coverage/coverage_element.dart';
import 'package:cardflow/domain/generation/coverage/coverage_state.dart';
import 'package:cardflow/domain/generation/persistence/plan_unit_round_update.dart';

/// Принятые карточки одного юнита за один ответ генератора.
///
/// [cardIds] — стабильные id `planCardId`, параллельные порядку принятия:
/// id вычисляет цикл через `cardIdFactory`, чтобы покрытие ссылалось на те же
/// карточки, что пишет store. [coverageUpdates] — только изменившиеся элементы
/// (полный элемент, а не дельта), [rejections] — новые отказы этого участка.
final class UnitRoundProgress {
  /// Создаёт запись прогресса юнита.
  UnitRoundProgress({
    required this.unitId,
    required this.partIndex,
    required this.attempt,
    required List<String> cardIds,
    List<CoverageElement> coverageUpdates = const <CoverageElement>[],
    List<CoverageRejection> rejections = const <CoverageRejection>[],
  }) : cardIds = List<String>.unmodifiable(cardIds),
       coverageUpdates = List<CoverageElement>.unmodifiable(coverageUpdates),
       rejections = List<CoverageRejection>.unmodifiable(rejections),
       assert(unitId != ''),
       assert(partIndex >= 0),
       assert(attempt >= 1);

  /// Юнит, для которого отправлен запрос.
  final String unitId;

  /// Номер части юнита: P4 юнит не режет, поэтому 0.
  final int partIndex;

  /// Номер запроса юнита (1-based, монотонный; `generation_cards.attempt`).
  final int attempt;

  /// Стабильные id принятых карточек в порядке принятия.
  final List<String> cardIds;

  /// Элементы покрытия, изменившиеся при приёме этих карточек.
  final List<CoverageElement> coverageUpdates;

  /// Отклонённые карточки этого участка (обратная связь `<coverage>`).
  final List<CoverageRejection> rejections;

  /// true — сохранять нечего.
  bool get isEmpty =>
      cardIds.isEmpty && coverageUpdates.isEmpty && rejections.isEmpty;

  @override
  String toString() =>
      'UnitRoundProgress($unitId, attempt: $attempt, '
      'карточек: ${cardIds.length}, покрытие: ${coverageUpdates.length}, '
      'отказов: ${rejections.length})';
}

/// Абсолютное состояние плана после волны/запроса (для `saveRoundCheckpoint`).
///
/// Значения абсолютные, а не дельты: повтор чекпойнта идемпотентен, а статусы
/// `exhausted/failed` не понижаются следующим раундом (ADR-068 §5).
final class RoundCheckpoint {
  /// Создаёт чекпойнт.
  RoundCheckpoint({
    required this.planned,
    required this.accepted,
    required this.round,
    required Map<String, int> acceptedByUnit,
    required Map<String, int> remainingQuotaByUnit,
    required List<String> exhaustedUnits,
    List<PlanUnitRoundUpdate> updates = const <PlanUnitRoundUpdate>[],
  }) : acceptedByUnit = Map<String, int>.unmodifiable(acceptedByUnit),
       remainingQuotaByUnit = Map<String, int>.unmodifiable(
         remainingQuotaByUnit,
       ),
       exhaustedUnits = List<String>.unmodifiable(exhaustedUnits),
       updates = List<PlanUnitRoundUpdate>.unmodifiable(updates),
       assert(planned >= 0),
       assert(accepted >= 0),
       assert(round >= 1);

  /// Цель плана в карточках.
  final int planned;

  /// Принято карточек за прогон (включая восстановленные после resume).
  final int accepted;

  /// Номер волны (1-based; после resume начинается заново — не персистится).
  final int round;

  /// Принято по юнитам (абсолютные значения за прогон).
  final Map<String, int> acceptedByUnit;

  /// Остаток квоты по юнитам.
  final Map<String, int> remainingQuotaByUnit;

  /// Исчерпанные юниты в порядке плана.
  final List<String> exhaustedUnits;

  /// Абсолютные `attempt/fewFactsStreak/topUpAttempts` юнитов.
  final List<PlanUnitRoundUpdate> updates;

  @override
  String toString() =>
      'RoundCheckpoint(раунд $round, принято $accepted из $planned)';
}
