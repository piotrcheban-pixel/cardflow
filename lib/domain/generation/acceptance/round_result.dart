/// Результат цикла раундов P4.
library;

import 'package:tezo/domain/generation/card_reason_code.dart';
import 'package:tezo/domain/generation/shortfall_reason.dart';

/// Причина остановки цикла.
enum RoundStopReason {
  /// Цель достигнута.
  done,

  /// Достигнут предел внешних раундов.
  maxRounds,

  /// Волна не дала ни принятых карточек, ни нового материала для запроса:
  /// повторять тот же запрос бессмысленно (GH-02). Причина недобора —
  /// отказы приёмки/исчерпание, а не «дошли до предела волн».
  noProgress,

  /// Все активные юниты исчерпаны.
  exhaustedMaterial,

  /// Следующий запрос сформировать нельзя (защитная ветвь).
  nothingToRequest,
}

/// Итог одной внешней волны.
final class RoundYield {
  /// Создаёт итог волны.
  const RoundYield({
    required this.round,
    required this.requestedCards,
    required this.acceptedCards,
    required this.deterministicAcceptedCards,
    required this.generatorCalls,
    required this.httpCalls,
  });

  /// Номер волны, 1-based.
  final int round;

  /// Запрошено карточек (включая внутренние попытки волны).
  final int requestedCards;

  /// Принято после всех стадий.
  final int acceptedCards;

  /// Прошло детерминированные стадии (до семантического критика).
  ///
  /// Модельная урожайность: семантический отказ — не сбой модели, поэтому
  /// добор следующего раунда считается по [modelRate], а не по
  /// [acceptanceRate].
  final int deterministicAcceptedCards;

  /// Вызовов порта генерации.
  final int generatorCalls;

  /// HTTP-вызовов провайдера по данным адаптера.
  final int httpCalls;

  /// Фактическая урожайность волны; 0 — запросов не было.
  double get acceptanceRate =>
      requestedCards == 0 ? 0 : acceptedCards / requestedCards;

  /// Модельная урожайность волны (до семантического критика), 0..1.
  double get modelRate {
    if (requestedCards == 0) return 0;
    return (deterministicAcceptedCards / requestedCards)
        .clamp(0.0, 1.0)
        .toDouble();
  }
}

/// Результат исполнения плана.
final class GenerationRoundResult {
  /// Создаёт результат.
  GenerationRoundResult({
    required this.planned,
    required this.accepted,
    required this.requestedTotal,
    required this.generatorCalls,
    required this.httpCalls,
    required this.yHat,
    required this.rounds,
    required this.remaining,
    required Map<CardReasonCode, int> rejectedByReason,
    required this.shortfall,
    required List<String> exhaustedUnits,
    required List<String> stretchUnits,
    required this.stopReason,
    required List<RoundYield> roundYields,
    required this.needsFixCards,
    required this.expandedRetryUnits,
    required this.expandedRetryCards,
    required this.redistributionRequests,
    required this.redistributedCards,
    required Map<String, int> remainingQuotaByUnit,
    required Map<String, int> acceptedByUnit,
    this.criticRequests = 0,
    this.criticPromptTokens = 0,
    this.criticCompletionTokens = 0,
    this.criticRestored = 0,
    this.criticDropped = 0,
    this.criticFixes = 0,
    this.criticUnreliable = false,
    this.criticSkipped = 0,
    this.repairRequests = 0,
    this.repairCards = 0,
    this.repairAccepted = 0,
    this.repairDropped = 0,
    this.coverageRepairTargets = 0,
    this.coverageRepairRequests = 0,
    this.coverageRepairAccepted = 0,
    this.coverageRepairDropped = 0,
    this.truncatedChunks = 0,
    this.salvagedCards = 0,
    Map<ShortfallReason, int> modelShortfallReasons =
        const <ShortfallReason, int>{},
  }) : rejectedByReason = Map<CardReasonCode, int>.unmodifiable(
         rejectedByReason,
       ),
       modelShortfallReasons = Map<ShortfallReason, int>.unmodifiable(
         modelShortfallReasons,
       ),
       exhaustedUnits = List<String>.unmodifiable(exhaustedUnits),
       stretchUnits = List<String>.unmodifiable(stretchUnits),
       roundYields = List<RoundYield>.unmodifiable(roundYields),
       remainingQuotaByUnit = Map<String, int>.unmodifiable(
         remainingQuotaByUnit,
       ),
       acceptedByUnit = Map<String, int>.unmodifiable(acceptedByUnit);

  /// Цель плана.
  final int planned;

  /// Принято после всех стадий.
  final int accepted;

  /// Запрошено карточек за все вызовы.
  final int requestedTotal;

  /// Вызовов порта генерации.
  final int generatorCalls;

  /// HTTP-вызовов провайдера.
  final int httpCalls;

  /// Фактическая урожайность прогона `accepted / requestedTotal`.
  final double yHat;

  /// Внешних волн.
  final int rounds;

  /// Остаток до цели.
  final int remaining;

  /// Отказы по машинным причинам.
  final Map<CardReasonCode, int> rejectedByReason;

  /// Честный недобор.
  final int shortfall;

  /// Исчерпанные юниты в порядке плана.
  final List<String> exhaustedUnits;

  /// Юниты, чья квота выше оценки ёмкости (диагностика).
  final List<String> stretchUnits;

  /// Причина остановки.
  final RoundStopReason stopReason;

  /// Итоги волн.
  final List<RoundYield> roundYields;

  /// Сколько карточек требовало правки (`needsFix`).
  final int needsFixCards;

  /// Сколько юнитов получили expanded-повтор.
  final int expandedRetryUnits;

  /// Сколько карточек запрошено в expanded-повторах.
  final int expandedRetryCards;

  /// Сколько было запросов перераспределения.
  final int redistributionRequests;

  /// Сколько квоты перераспределено (в карточках).
  final int redistributedCards;

  /// Финальный остаток квот по юнитам.
  final Map<String, int> remainingQuotaByUnit;

  /// Принято по юнитам.
  final Map<String, int> acceptedByUnit;

  /// Вызовов семантического критика (первый проход + перепроверки).
  final int criticRequests;

  /// Токенов входа критика за прогон (по данным адаптера).
  final int criticPromptTokens;

  /// Токенов выхода критика за прогон (по данным адаптера).
  final int criticCompletionTokens;

  /// Карточек восстановлено после перепроверки.
  final int criticRestored;

  /// Карточек отклонено подтверждённым drop.
  final int criticDropped;

  /// Карточек отправлено в раунд починки (fix).
  final int criticFixes;

  /// true — критик признан ненадёжным (circuit breaker), его решения
  /// не применялись; работали только детерминированные стадии.
  final bool criticUnreliable;

  /// Карточек не отправлено критику: происхождение подтверждено дословно и
  /// признаков риска нет (S3-A3, `CriticStage.skippedByDeterministic`).
  final int criticSkipped;

  /// Запросов раунда починки.
  final int repairRequests;

  /// Карточек в запросах починки.
  final int repairCards;

  /// Карточек, принятых после починки.
  final int repairAccepted;

  /// Карточек, отброшенных после починки (повторный fix/drop/нет ответа).
  final int repairDropped;

  /// Сколько дефицитных концептов нашёл Coverage-Repair (сессия 4).
  final int coverageRepairTargets;

  /// Сколько точечных микро-запросов сделано.
  final int coverageRepairRequests;

  /// Сколько карточек принято точечным добором.
  final int coverageRepairAccepted;

  /// Сколько точечных доборов отброшено приёмкой.
  final int coverageRepairDropped;

  /// Сколько ответов модели оборвано по лимиту вывода (GH-02).
  final int truncatedChunks;

  /// Сколько карточек спасено из оборванных ответов (GH-02).
  final int salvagedCards;

  /// Причины недобора, которые сообщила модель (fewFacts/duplicates/outOfScope).
  final Map<ShortfallReason, int> modelShortfallReasons;
}
