/// Снимок персистентного плана прогона P7 (ADR-068).
///
/// Восстанавливается из БД после перезапуска: план (квоты юнитов, статусы,
/// attempt/streak), покрытие (элементы + отклонённые карточки) и принятые
/// карточки. Парсинг документа не повторяется: текст юнита сохранён в плане.
///
/// Это данные для resume (P7.2) и для подготовки UI «Продолжить (23 из 50)» —
/// сама кнопка/экран не подключаются (L270).
library;

import 'package:cardflow/domain/generation/coverage/coverage_state.dart';
import 'package:cardflow/domain/generation/generated_card.dart';
import 'package:cardflow/domain/generation/generation_job.dart';
import 'package:cardflow/domain/generation/persistence/plan_unit_status.dart';

/// Сохранённое состояние юнита плана.
final class PlanUnitState {
  /// Создаёт состояние; [headingPath] копируется в неизменяемый список.
  PlanUnitState({
    required this.unitId,
    required this.orderIndex,
    required List<String> headingPath,
    required this.fileName,
    required this.text,
    required this.contentHash,
    required this.quotaTarget,
    required this.quotaDone,
    required this.status,
    required this.attempt,
    required this.fewFactsStreak,
    required this.topUpAttempts,
    required this.lastReason,
    required this.updatedAt,
  }) : headingPath = List<String>.unmodifiable(headingPath),
       assert(unitId != '', 'У юнита плана обязан быть id'),
       assert(orderIndex >= 0, 'Порядок юнита не может быть отрицательным'),
       assert(fileName != '', 'У юнита плана обязано быть имя файла'),
       assert(quotaTarget >= 0, 'Квота юнита не может быть отрицательной'),
       assert(quotaDone >= 0, 'Принятое не может быть отрицательным'),
       assert(attempt >= 0, 'Глубина попыток не может быть отрицательной'),
       assert(fewFactsStreak >= 0),
       assert(topUpAttempts >= 0);

  /// Стабильный id юнита (P1 `Unit.id`).
  final String unitId;

  /// Порядок юнита в плане.
  final int orderIndex;

  /// Путь заголовков (JSON-массив в БД).
  final List<String> headingPath;

  /// Имя файла-источника (`Файл: <имя>` в `<materials>`).
  final String fileName;

  /// Текст юнита: resume не повторяет парсинг.
  final String text;

  /// SHA-256 (hex) точного текста: P7.2 сверяет материал с исходником.
  final String contentHash;

  /// Сколько карточек назначено юниту.
  final int quotaTarget;

  /// Сколько карточек принято.
  final int quotaDone;

  /// Состояние юнита.
  final PlanUnitStatus status;

  /// Глубина повторов юнита (максимум по попыткам его частей).
  final int attempt;

  /// Серия `fewFacts` подряд (P4).
  final int fewFactsStreak;

  /// Сколько доборов пришлось на юнит.
  final int topUpAttempts;

  /// Машинный код причины для `exhausted`/`failed`; `null` — не объявлена.
  final String? lastReason;

  /// Момент последнего изменения.
  final DateTime updatedAt;

  /// Остаток квоты юнита (не отрицательный).
  int get remaining => quotaTarget > quotaDone ? quotaTarget - quotaDone : 0;

  /// true — квота юнита закрыта или юнит больше не участвует.
  bool get isFinished => status.isTerminal || remaining == 0;

  /// Заголовок юнита для `<outline>`/UI.
  String get title => headingPath.isEmpty ? fileName : headingPath.last;

  @override
  String toString() =>
      'PlanUnitState($unitId, ${status.wireName}, '
      '$quotaDone/$quotaTarget, attempt: $attempt)';
}

/// Принятая карточка сохранённого плана (ключ части + карточка).
final class PlanAcceptedCard {
  /// Создаёт запись.
  const PlanAcceptedCard({
    required this.unitId,
    required this.partIndex,
    required this.attempt,
    required this.cardIndex,
    required this.cardId,
    required this.contentHash,
    required this.card,
    required this.createdAt,
  }) : assert(unitId != ''),
       assert(partIndex >= 0),
       assert(attempt >= 1),
       assert(cardIndex >= 0),
       assert(cardId != '');

  /// Юнит плана.
  final String unitId;

  /// Номер части юнита.
  final int partIndex;

  /// Номер попытки части (1-based).
  final int attempt;

  /// Порядковый номер карточки в ответе части.
  final int cardIndex;

  /// Стабильный id карточки (`planCardId`).
  final String cardId;

  /// SHA-256 (hex) `front + "\u0000" + back`.
  final String contentHash;

  /// Карточка (без байтов изображений — P8).
  final GeneratedCard card;

  /// Момент приёмки.
  final DateTime createdAt;

  @override
  String toString() => 'PlanAcceptedCard($cardId, ${card.front})';
}

/// Снимок сохранённого плана прогона.
final class GenerationPlanSnapshot {
  /// Создаёт снимок; списки копируются.
  GenerationPlanSnapshot({
    required this.jobId,
    required this.status,
    required List<PlanUnitState> units,
    required this.coverage,
    required List<PlanAcceptedCard> acceptedCards,
    required this.createdAt,
  }) : units = List<PlanUnitState>.unmodifiable(units),
       acceptedCards = List<PlanAcceptedCard>.unmodifiable(acceptedCards),
       assert(jobId != '');

  /// Идентификатор прогона (`generation_jobs.id`).
  final String jobId;

  /// Статус задания (живое представление SPEC A5).
  final GenerationJobStatus status;

  /// Юниты плана в порядке плана.
  final List<PlanUnitState> units;

  /// Покрытие: элементы со статусами/`cardIds` и отклонённые карточки.
  final CoverageState coverage;

  /// Принятые карточки (в порядке плана/частей).
  final List<PlanAcceptedCard> acceptedCards;

  /// Момент создания задания.
  final DateTime createdAt;

  /// Заказ плана — сумма квот юнитов.
  int get plannedCards {
    var total = 0;
    for (final PlanUnitState unit in units) {
      total += unit.quotaTarget;
    }
    return total;
  }

  /// Сколько карточек принято.
  int get acceptedCount => acceptedCards.length;

  /// Остаток до плана (не отрицательный).
  int get remaining {
    final int left = plannedCards - acceptedCount;
    return left > 0 ? left : 0;
  }

  /// true — прогон можно продолжить: задание идёт и есть незакрытые юниты.
  bool get isResumable =>
      status == GenerationJobStatus.running &&
      units.any(
        (PlanUnitState unit) => unit.status.isOpen && unit.remaining > 0,
      );

  /// Юнит по id; `null` — нет такого.
  PlanUnitState? unitById(String unitId) {
    for (final PlanUnitState unit in units) {
      if (unit.unitId == unitId) return unit;
    }
    return null;
  }

  /// Принятые карточки юнита в порядке приёмки.
  List<PlanAcceptedCard> acceptedForUnit(String unitId) => <PlanAcceptedCard>[
    for (final PlanAcceptedCard card in acceptedCards)
      if (card.unitId == unitId) card,
  ];

  @override
  String toString() =>
      'GenerationPlanSnapshot($jobId, ${status.wireName}, '
      'принято $acceptedCount из $plannedCards, ${units.length} юнитов)';
}
