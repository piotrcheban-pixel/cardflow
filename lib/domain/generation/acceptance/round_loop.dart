/// Цикл раундов P4: исполнение готового плана квот.
///
/// Волны идут, пока есть долг и волна дала принятые карточки; предохранитель —
/// [GenerationRoundLoop.maxRoundsFor]. Первая волна запрашивает ровно цель
/// плана, добор — не меньше остатка (`requestNextFor`). Частичный `fewFacts`
/// после повтора помечает юнит исчерпанным, не перенося его квоту (P7 запрещает
/// `quotaDone > quotaTarget`). Готовые квоты приходят из P2: P4 не планирует
/// заново.
library;

import 'dart:math' as math;

import 'package:tezo/core/generation/coverage_repair_controller.dart';
import 'package:tezo/domain/generation/acceptance/critic_stage.dart';
import 'package:tezo/domain/generation/acceptance/pipeline.dart';
import 'package:tezo/domain/generation/acceptance/quota_contract.dart';
import 'package:tezo/domain/generation/acceptance/quota_ledger.dart';
import 'package:tezo/domain/generation/acceptance/round_progress.dart';
import 'package:tezo/domain/generation/acceptance/round_result.dart';
import 'package:tezo/domain/generation/acceptance/targeted_coverage_repair.dart';
import 'package:tezo/domain/generation/card_reason_code.dart';
import 'package:tezo/domain/generation/coverage/coverage_element.dart';
import 'package:tezo/domain/generation/coverage/coverage_prompt.dart';
import 'package:tezo/domain/generation/coverage/coverage_state.dart';
import 'package:tezo/domain/generation/generation_error.dart';
import 'package:tezo/domain/generation/generation_job.dart';
import 'package:tezo/domain/generation/persistence/generation_plan_snapshot.dart';
import 'package:tezo/domain/generation/persistence/plan_unit_round_update.dart';
import 'package:tezo/domain/generation/reasoning_mode.dart';
import 'package:tezo/domain/generation/shortfall_reason.dart';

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

  /// Раунд починки карточек с вердиктом `fix` (P6, не более одного).
  repair,

  /// Точечный добор непокрытого широкого концепта (сессия 4, A6).
  coverageRepair,
}

/// Карточка, ушедшая в раунд починки: id драфта и подсказка критика.
final class CardRepairItem {
  /// Создаёт элемент починки.
  const CardRepairItem({
    required this.id,
    required this.front,
    required this.back,
    required this.fixHint,
  });

  /// Стабильный id драфта (совпадает с id карточки у критика).
  final String id;

  /// Вопрос черновика.
  final String front;

  /// Ответ черновика.
  final String back;

  /// Подсказка критика (≤ 80 символов).
  final String fixHint;
}

/// Запрос карточек по одному юниту.
final class UnitCardRequest {
  /// Создаёт запрос.
  UnitCardRequest({
    required this.unitId,
    required this.requested,
    required this.coverageBlock,
    this.attempt = 1,
    this.expanded = false,
    this.targetedRepair,
    this.repairReasoning,
    List<CardRepairItem> repairItems = const <CardRepairItem>[],
  }) : assert(attempt >= 1, 'Номер запроса юнита начинается с 1'),
       repairItems = List<CardRepairItem>.unmodifiable(repairItems);

  /// Юнит.
  final String unitId;

  /// Сколько карточек запрошено; больше не принимается от юнита в этом вызове.
  final int requested;

  /// Готовый `<coverage>` для этого юнита.
  final String coverageBlock;

  /// Номер запроса юнита в прогоне (1-based, монотонный).
  ///
  /// Растёт на каждый запрос юнита (initial → expanded → redistribution →
  /// repair); после resume продолжается со `snapshot.attempt + 1`, не
  /// сбрасывается — иначе ключ идемпотентности `(job, unit, part, attempt)`
  /// совпал бы с уже закоммиченными карточками (ADR-068 §7).
  final int attempt;

  /// true — расширенная стратегия (другие якоря/аспекты), без изменения
  /// статусов элементов материала.
  final bool expanded;

  /// Карточки для починки; `requested` для такого запроса равен 0.
  final List<CardRepairItem> repairItems;

  /// Точечный добор концепта (сессия 4); `null` — обычный запрос.
  final CoverageRepairTarget? targetedRepair;

  /// Явный режим reasoning для точечного ремонта; `null` — режим генератора.
  final ReasoningMode? repairReasoning;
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
    this.shortfallReason,
    this.truncatedChunks = 0,
    this.salvagedCards = 0,
  }) : cards = List<AcceptanceCard>.unmodifiable(cards);

  /// Юнит.
  final String unitId;

  /// Карточки ответа.
  final List<AcceptanceCard> cards;

  /// Модель сообщила, что материала мало.
  final bool fewFacts;

  /// Машинная причина недобора от модели (`fewFacts|duplicates|outOfScope`).
  ///
  /// Исчерпание материала — только `fewFacts`; дубли и «вне темы» не должны
  /// освобождать квоту юнита (GH-02).
  final ShortfallReason? shortfallReason;

  /// Сколько ответов юнита оборвано по лимиту вывода (GH-02).
  final int truncatedChunks;

  /// Сколько карточек спасено из оборванных ответов (GH-02).
  final int salvagedCards;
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

/// Приёмник принятых карточек (P4 → persistence, инвариант ARCH §3.5).
///
/// Вызывается в момент принятия, а не после цикла: падение процесса на
/// следующей волне не должно терять уже принятое. [unitId] — unit, для
/// которого отправлен запрос; карточка — сырой payload, прошедший все стадии;
/// [cardId] — стабильный id `planCardId` (P7), если циклу задан
/// `cardIdFactory`. Запись асинхронна (черновик на диск/в БД), поэтому цикл
/// ждёт её: без этого «принято» в отчёте опережало бы фактическую запись.
typedef RoundAcceptedSink = Future<void> Function(
  String unitId,
  AcceptanceCard card,
  String cardId,
);

/// Приёмник прогресса юнита (P4 → `DriftGenerationPlanStore.saveAccepted`).
///
/// Вызывается после обработки **всего ответа** юнита: карточки, изменившееся
/// покрытие и отказы пишутся одной транзакцией store. Если сохранение упало,
/// ошибка доходит до вызывающего — тихая потеря принятого недопустима.
typedef RoundUnitProgressSink = Future<void> Function(
  UnitRoundProgress progress,
);

/// Приёмник чекпойнта раунда (P4 → `saveRoundCheckpoint`).
///
/// Вызывается после каждой внешней волны; значения абсолютные, поэтому
/// повтор идемпотентен.
typedef RoundCheckpointSink = Future<void> Function(RoundCheckpoint checkpoint);

/// Фабрика стабильных id карточек плана: `(unitId, attempt, cardIndex)`.
///
/// Задаётся P-проводкой (`planCardId(jobId: …)`), чтобы покрытие и карточки
/// ссылались на одни и те же id. `null` — синтетические `accepted#N` (старые
/// тесты и цикл без персистентности).
typedef PlanCardIdFactory = String Function(
  String unitId,
  int attempt,
  int cardIndex,
);

/// Необязательные лимиты цикла P4 (R-INJ, W1.3): шов абляции A3.1.
///
/// `null` в [maxRounds]/[topUpCap] — текущая формула от заказа
/// ([GenerationRoundLoop.maxRoundsFor] / [GenerationRoundLoop.topUpPerRoundCapFor]);
/// [redistribute]/[genCallsPerWave] по умолчанию равны текущим константам
/// [GenerationRoundLoop.maxRedistributionsPerWave] и
/// [GenerationRoundLoop.maxGeneratorCallsPerWave]. Поэтому
/// `const RoundLimits()` побайтово сохраняет поведение прода, а свои значения
/// передаёт только стенд/абляция.
final class RoundLimits {
  /// Создаёт лимиты; все поля необязательны.
  const RoundLimits({
    this.maxRounds,
    this.topUpCap,
    this.redistribute = GenerationRoundLoop.maxRedistributionsPerWave,
    this.genCallsPerWave = GenerationRoundLoop.maxGeneratorCallsPerWave,
  }) : assert(maxRounds == null || maxRounds >= 0, 'Волн не меньше нуля'),
       assert(topUpCap == null || topUpCap >= 0, 'Кап добора не отрицателен'),
       assert(redistribute >= 0, 'Перераспределений не меньше нуля'),
       assert(genCallsPerWave >= 1, 'Хотя бы один вызов на волну');

  /// Предел внешних волн; `null` — [GenerationRoundLoop.maxRoundsFor].
  final int? maxRounds;

  /// Предел добора за волну; `null` — `topUpPerRoundCapFor`.
  final int? topUpCap;

  /// Перераспределений за волну; 0 — механизм выключен (структурно ≤ 1).
  final int redistribute;

  /// Вызовов генератора за волну (раунд починки P6 не считается).
  final int genCallsPerWave;

  /// Предел волн для заказа [plannedCards] с учётом инъекции.
  int maxRoundsFor(int plannedCards) =>
      maxRounds ?? GenerationRoundLoop.maxRoundsFor(plannedCards);

  /// Кап добора для заказа [plannedCards] с учётом инъекции.
  int topUpCapFor(int plannedCards) =>
      topUpCap ?? GenerationRoundLoop.topUpPerRoundCapFor(plannedCards);
}

/// Исполнитель плана квот.
final class GenerationRoundLoop {
  /// Создаёт цикл.
  GenerationRoundLoop({
    required this.quotas,
    required this.generator,
    required this.pipeline,
    Map<String, String> unitTexts = const <String, String>{},
    this.critic,
    this.onAccepted,
    this.onUnitProgress,
    this.onCheckpoint,
    this.cardIdFactory,
    this.isCancelled,
    this.roundLimits = const RoundLimits(),
    this.targetedCoverageRepair = const TargetedCoverageRepairSettings(),
  }) : _unitTexts = Map<String, String>.of(unitTexts);

  /// Восстанавливает цикл по снимку плана (P7.2, ADR-068 §7).
  ///
  /// Квоты P2 и тексты юнитов берутся из снимка: документ, парсер и повторный
  /// план не нужны. [unitTexts] перекрывает сохранённые тексты (диагностика).
  /// Дальше — [resume] с тем же снимком.
  factory GenerationRoundLoop.fromSnapshot({
    required GenerationPlanSnapshot snapshot,
    required GenerationRoundGenerator generator,
    required CardAcceptancePipeline pipeline,
    CriticStage? critic,
    Map<String, String> unitTexts = const <String, String>{},
    RoundAcceptedSink? onAccepted,
    RoundUnitProgressSink? onUnitProgress,
    RoundCheckpointSink? onCheckpoint,
    PlanCardIdFactory? cardIdFactory,
    bool Function()? isCancelled,
    RoundLimits roundLimits = const RoundLimits(),
    TargetedCoverageRepairSettings targetedCoverageRepair =
        const TargetedCoverageRepairSettings(),
  }) {
    return GenerationRoundLoop(
      quotas: GenerationQuotas(
        plannedCards: snapshot.plannedCards,
        units: <UnitQuota>[
          for (final PlanUnitState unit in snapshot.units)
            if (unit.quotaTarget > 0)
              UnitQuota(id: unit.unitId, quota: unit.quotaTarget),
        ],
        coverage: snapshot.coverage,
      ),
      generator: generator,
      pipeline: pipeline,
      unitTexts: <String, String>{
        for (final PlanUnitState unit in snapshot.units) unit.unitId: unit.text,
        ...unitTexts,
      },
      critic: critic,
      onAccepted: onAccepted,
      onUnitProgress: onUnitProgress,
      onCheckpoint: onCheckpoint,
      cardIdFactory: cardIdFactory,
      isCancelled: isCancelled,
      roundLimits: roundLimits,
      targetedCoverageRepair: targetedCoverageRepair,
    );
  }

  /// Предел внешних волн для заказа [plannedCards].
  ///
  /// GH-02: фиксированные две волны оставляли долг навсегда (заказ 50 при
  /// урожайности 0.3 давал 27). Предохранитель масштабируется с заказом:
  /// каждая волна просит не меньше остатка, поэтому при нормальной модели
  /// хватает 2–3 волн, а слабой — до 12; больше не нужно и дорого.
  static int maxRoundsFor(int plannedCards) {
    if (plannedCards <= 0) return 1;
    final int scaled = (plannedCards / 15).ceil() + 2;
    return math.max(4, math.min(12, scaled));
  }

  /// Один expanded-повтор на эпизод fewFacts юнита.
  static const int maxExpandedRetriesPerUnitPerEpisode = 1;

  /// Одно перераспределение на волну.
  static const int maxRedistributionsPerWave = 1;

  /// Верхняя граница вызовов генератора за волну.
  static const int maxGeneratorCallsPerWave = 4;

  /// Не более одного запроса раунда починки на волну (P6).
  static const int maxRepairCallsPerWave = 1;

  /// Готовые квоты.
  final GenerationQuotas quotas;

  /// Порт генерации.
  final GenerationRoundGenerator generator;

  /// Конвейер приёмки.
  final CardAcceptancePipeline pipeline;

  /// Тексты юнитов по id — материал для семантического критика (P6).
  ///
  /// Контракт квот P2 не меняется: карту передаёт вызывающий слой из
  /// `plan.units`. [resume] дополняет недостающие тексты из снимка плана —
  /// документ для этого не нужен (P7.2).
  Map<String, String> get unitTexts =>
      Map<String, String>.unmodifiable(_unitTexts);

  final Map<String, String> _unitTexts;

  /// Текст юнита по id; пустая строка — текста нет.
  String _unitText(String unitId) => _unitTexts[unitId] ?? '';

  /// Семантический критик (P6); `null` — только детерминированные стадии.
  final CriticStage? critic;

  /// Приёмник принятых карточек; `null` — карточки остаются в памяти цикла.
  ///
  /// Нужен production-проводке (P4 → `CardSink`): принятое пишется по ходу, а
  /// не после цикла. На `resume` не вызывается — принятое уже в снимке.
  final RoundAcceptedSink? onAccepted;

  /// Приёмник прогресса юнита (P7, ADR-076); `null` — персистентности нет.
  final RoundUnitProgressSink? onUnitProgress;

  /// Приёмник чекпойнта раунда (P7, ADR-076); `null` — персистентности нет.
  final RoundCheckpointSink? onCheckpoint;

  /// Фабрика стабильных id карточек плана; `null` — синтетические `accepted#N`.
  final PlanCardIdFactory? cardIdFactory;

  /// Проверка отмены пользователем между запросами/юнитами.
  ///
  /// P-проводка передаёт сюда флаг `GenerationCancellation`: отмена больше не
  /// ждёт конца волны, а прерывает цикл до следующего запроса.
  final bool Function()? isCancelled;

  /// Лимиты волн (R-INJ, W1.3); дефолт — текущие формулы/константы.
  final RoundLimits roundLimits;

  /// Точечный Coverage-Repair (сессия 4): база без reasoning + микро-доборы.
  final TargetedCoverageRepairSettings targetedCoverageRepair;

  /// Немедленная отмена: `GenerationException(cancelled)` до следующего шага.
  void _throwIfCancelled() {
    if (!(isCancelled?.call() ?? false)) return;
    throw const GenerationException(
      GenerationErrorCode.cancelled,
      details: 'прогон отменён пользователем',
    );
  }

  /// Состояние последнего [run]/[resume] — источник [planUnitUpdates].
  _RunState? _lastState;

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
    int? topUpCap,
  }) {
    if (remaining <= 0) return 0;
    final int cap = topUpCap ?? topUpPerRoundCapFor(plannedCards);
    final double? rate = previousRoundYield;
    if (rate == null || !rate.isFinite) {
      return math.max(remaining, math.min((remaining * 1.3).ceil(), cap));
    }
    final double clamped = rate.clamp(0.3, 1.0).toDouble();
    // GH-02: добор **никогда** не меньше долга. Прежняя формула
    // `min(ceil(remaining / rate), cap)` при cap < remaining просила меньше
    // остатка (40 при 47) — долг становился недобираемым по построению.
    // Надбавка сверх остатка компенсирует ожидаемые отказы приёмки.
    return math.max(remaining, math.min((remaining / clamped).ceil(), cap));
  }

  /// Исполняет план.
  Future<GenerationRoundResult> run() {
    return _execute(
      _RunState(
        ledger: QuotaLedger.fromQuotas(quotas),
        coverage: quotas.coverage,
      ),
    );
  }

  /// Продолжает сохранённый прогон по снимку плана (P7.2, ADR-068 §7).
  ///
  /// Вход — только [GenerationPlanSnapshot] (загружен через
  /// `DriftGenerationPlanStore.loadSnapshot`): документ и парсер не нужны.
  /// Восстанавливает принятые карточки, покрытие, остаток квот, серию
  /// `fewFacts` и глубину запросов; завершённые юниты в план нового раунда не
  /// входят. Бюджеты отрезка (`maxRounds`, HTTP-попытки) начинаются заново —
  /// номера волн не персистятся (v4; см. ADR-068 §7).
  ///
  /// Отменённый прогон не возобновляется ([ArgumentError]); полностью
  /// закрытый план даёт no-op результат без вызовов генератора.
  Future<GenerationRoundResult> resume(GenerationPlanSnapshot snapshot) async {
    _validateResume(snapshot);
    _throwIfCancelled();
    critic?.reset();
    for (final PlanUnitState unit in snapshot.units) {
      _unitTexts.putIfAbsent(unit.unitId, () => unit.text);
    }
    final _RunState state = _stateFromSnapshot(snapshot);
    if (!_hasWork(state)) {
      final int remaining = quotas.plannedCards - state.accepted;
      _lastState = state;
      return _buildResult(
        state,
        remaining <= 0
            ? RoundStopReason.done
            : RoundStopReason.exhaustedMaterial,
      );
    }
    return _execute(state);
  }

  /// Абсолютные значения плана после [run]/[resume] (P7.2).
  ///
  /// `GenerationRoundResult` не несёт `fewFacts`-серию и глубину запросов —
  /// они живут во внутреннем состоянии цикла; эти записи передаются в
  /// `DriftGenerationPlanStore.saveRound` (P7.1).
  List<PlanUnitRoundUpdate> get planUnitUpdates {
    final _RunState? state = _lastState;
    if (state == null) return const <PlanUnitRoundUpdate>[];
    return _updatesOf(state);
  }

  /// Абсолютные значения юнитов для чекпойнта/сохранения раунда.
  List<PlanUnitRoundUpdate> _updatesOf(_RunState state) {
    return <PlanUnitRoundUpdate>[
      for (final UnitQuota unit in quotas.units)
        PlanUnitRoundUpdate(
          unitId: unit.id,
          attempt: state.attemptByUnit[unit.id] ?? 0,
          fewFactsStreak: state.fewFactsStreak[unit.id] ?? 0,
          topUpAttempts: state.topUpAttempts[unit.id] ?? 0,
        ),
    ];
  }

  Future<GenerationRoundResult> _execute(_RunState state) async {
    var stop = RoundStopReason.done;
    final int maxRounds = roundLimits.maxRoundsFor(quotas.plannedCards);
    var stalledWaves = 0;

    while (true) {
      _throwIfCancelled();
      final int remaining = quotas.plannedCards - state.accepted;
      if (remaining <= 0) {
        stop = RoundStopReason.done;
        break;
      }
      final List<UnitQuota> active = _activeUnits(state);
      if (_requestableUnits(state).isEmpty) {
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
              previousRoundYield: state.roundYields.last.modelRate,
              plannedCards: quotas.plannedCards,
              topUpCap: roundLimits.topUpCap,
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

      final int acceptedBefore = state.accepted;

      await _runWave(
        state,
        allocation: allocation,
        kind: state.rounds == 0
            ? RoundRequestKind.initial
            : RoundRequestKind.topUp,
      );
      state.rounds++;

      if (state.accepted >= quotas.plannedCards) {
        stop = RoundStopReason.done;
        break;
      }
      // Все юниты исчерпаны — точная причина остановки, а не «нет прогресса»:
      // сводка не должна выдавать исчерпание материала за предохранитель волн.
      if (_requestableUnits(state).isEmpty) {
        stop = RoundStopReason.exhaustedMaterial;
        break;
      }

      // GH-02: цикл продолжается, пока есть долг и волна дала принятые
      // карточки. Одна пустая волна допускает повтор (транзиентный пустой
      // ответ модели), вторая подряд — остановка `noProgress`: повторять тот
      // же запрос бессмысленно, а причина недобора остаётся машинной.
      final bool acceptedProgress = state.accepted > acceptedBefore;
      if (acceptedProgress) {
        stalledWaves = 0;
        continue;
      }
      if (stalledWaves < 1) {
        stalledWaves++;
        continue;
      }
      stop = RoundStopReason.noProgress;
      break;
    }

    _lastState = state;
    if (targetedCoverageRepair.enabled) {
      await _runTargetedCoverageRepair(state);
      _lastState = state;
    }
    return _buildResult(state, stop);
  }

  /// true — остаток плана есть и найдётся юнит, который можно запросить.
  bool _hasWork(_RunState state) {
    if (state.accepted >= quotas.plannedCards) return false;
    return _requestableUnits(state).isNotEmpty;
  }

  _RunState _stateFromSnapshot(GenerationPlanSnapshot snapshot) {
    final Map<String, PlanUnitState> unitsById = <String, PlanUnitState>{
      for (final PlanUnitState unit in snapshot.units) unit.unitId: unit,
    };
    final Map<String, int> initial = <String, int>{
      for (final UnitQuota unit in quotas.units) unit.id: unit.quota,
    };
    final Map<String, int> remaining = <String, int>{
      for (final UnitQuota unit in quotas.units)
        unit.id: _savedRemaining(unitsById[unit.id]),
    };
    final _RunState state = _RunState(
      ledger: QuotaLedger.restored(
        initialQuotaByUnit: initial,
        remainingByUnit: remaining,
        // План нового раунда — ровно остаток: квоты снимка уже учитывают
        // принятое, перераспределение между юнитами не персистится (L272).
        activeTargetByUnit: remaining,
      ),
      coverage: snapshot.coverage,
    );
    for (final PlanUnitState unit in snapshot.units) {
      if (unit.status.isTerminal) {
        // Закрытый/проваленный юнит не входит в план нового раунда — даже
        // если квота формально не добита (failed с остатком не перезапрашиваем).
        state.terminal.add(unit.unitId);
      }
      if (unit.fewFactsStreak > 0) {
        state.fewFactsStreak[unit.unitId] = unit.fewFactsStreak;
      }
      if (unit.attempt > 0) {
        state.attemptByUnit[unit.unitId] = unit.attempt;
      }
      if (unit.topUpAttempts > 0) {
        state.topUpAttempts[unit.unitId] = unit.topUpAttempts;
      }
    }
    state.accepted = snapshot.acceptedCount;
    for (final PlanAcceptedCard card in snapshot.acceptedCards) {
      state.acceptedByUnit[card.unitId] =
          (state.acceptedByUnit[card.unitId] ?? 0) + 1;
    }
    for (final CoverageRejection rejection in snapshot.coverage.rejections) {
      state.rejectedByReason[rejection.reason] =
          (state.rejectedByReason[rejection.reason] ?? 0) + 1;
    }
    return state;
  }

  /// Остаток квоты сохранённого юнита (не отрицательный).
  static int _savedRemaining(PlanUnitState? unit) {
    if (unit == null) return 0;
    final int left = unit.quotaTarget - unit.quotaDone;
    return left > 0 ? left : 0;
  }

  /// Проверяет, что снимок относится к этому плану и не противоречив.
  ///
  /// Восстановление не «домысливает» состояние: чужой план, битые счётчики или
  /// отменённый прогон — [ArgumentError] до первого запроса.
  void _validateResume(GenerationPlanSnapshot snapshot) {
    if (snapshot.status == GenerationJobStatus.cancelled) {
      throw ArgumentError.value(
        snapshot.status.wireName,
        'snapshot',
        'Отменённый прогон не возобновляется: отмена — решение пользователя, '
            'а не сбой',
      );
    }
    final Map<String, PlanUnitState> unitsById = <String, PlanUnitState>{};
    for (final PlanUnitState unit in snapshot.units) {
      if (unitsById.containsKey(unit.unitId)) {
        throw ArgumentError.value(
          unit.unitId,
          'snapshot',
          'Дубль юнита в снимке плана',
        );
      }
      unitsById[unit.unitId] = unit;
    }
    final Map<String, UnitQuota> quotasById = <String, UnitQuota>{
      for (final UnitQuota unit in quotas.units) unit.id: unit,
    };
    for (final UnitQuota quota in quotas.units) {
      final PlanUnitState? saved = unitsById[quota.id];
      if (saved == null) {
        throw ArgumentError.value(
          quota.id,
          'snapshot',
          'Юнита плана нет в снимке',
        );
      }
      if (saved.quotaTarget != quota.quota) {
        throw ArgumentError.value(
          saved.quotaTarget,
          'snapshot',
          'Квота юнита ${quota.id} не совпала: план ${quota.quota}, '
              'снимок ${saved.quotaTarget}',
        );
      }
    }
    for (final PlanUnitState unit in snapshot.units) {
      if (unit.quotaTarget > 0 && !quotasById.containsKey(unit.unitId)) {
        throw ArgumentError.value(
          unit.unitId,
          'snapshot',
          'Юнита снимка нет в плане квот',
        );
      }
      if (unit.quotaDone > unit.quotaTarget) {
        throw ArgumentError.value(
          unit.quotaDone,
          'snapshot',
          'Принято больше квоты юнита ${unit.unitId}',
        );
      }
      final int cards = snapshot.acceptedForUnit(unit.unitId).length;
      if (cards != unit.quotaDone) {
        throw ArgumentError.value(
          cards,
          'snapshot',
          'quotaDone юнита ${unit.unitId} (${unit.quotaDone}) не равен числу '
              'принятых карточек ($cards)',
        );
      }
    }
    for (final PlanAcceptedCard card in snapshot.acceptedCards) {
      if (!unitsById.containsKey(card.unitId)) {
        throw ArgumentError.value(
          card.unitId,
          'snapshot',
          'Карточка принята для юнита, которого нет в плане',
        );
      }
    }
    for (final CoverageRejection rejection in snapshot.coverage.rejections) {
      if (!unitsById.containsKey(rejection.unitId)) {
        throw ArgumentError.value(
          rejection.unitId,
          'snapshot',
          'Отказ относится к юниту, которого нет в плане',
        );
      }
    }
    for (final element in snapshot.coverage.elements) {
      if (!unitsById.containsKey(element.unitId)) {
        throw ArgumentError.value(
          element.unitId,
          'snapshot',
          'Элемент покрытия относится к юниту, которого нет в плане',
        );
      }
    }
  }

  List<UnitQuota> _activeUnits(_RunState state) => <UnitQuota>[
    for (final UnitQuota unit in quotas.units)
      if (!state.terminal.contains(unit.id) &&
          (state.ledger.activeTargetByUnit[unit.id] ?? 0) > 0)
        unit,
  ];

  /// Юниты, которые реально могут принять карточки: остаток > 0, не терминален.
  ///
  /// Отличается от [_activeUnits] нулевым остатком: квота юнита может быть
  /// формально активной, но уже добитой. Остаток плана при этом может
  /// оставаться у терминального юнита (failed) — такой план не запрашивается,
  /// а честно завершается `exhaustedMaterial` (ADR-068 §7).
  List<UnitQuota> _requestableUnits(_RunState state) => <UnitQuota>[
    for (final UnitQuota unit in quotas.units)
      if (!state.terminal.contains(unit.id) &&
          !state.exhausted.contains(unit.id) &&
          (state.ledger.remainingByUnit[unit.id] ?? 0) > 0)
        unit,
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
      if (state.terminal.contains(unitId) || state.exhausted.contains(unitId)) {
        continue;
      }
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
    final int waveDeterministicAccepted = state.deterministicAccepted;
    final int waveGeneratorCalls = state.generatorCalls;
    final int waveHttpCalls = state.httpCalls;
    // R-INJ (W1.3): предел вызовов волны и выключатель перераспределения.
    // Дефолт (4 / 1) равен структурному максимуму волны, поэтому поведение
    // прода не меняется: раунд починки считается отдельным лимитом.
    final int callsBefore = state.generatorCalls;
    final RoundLimits limits = roundLimits;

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
    if (retryAllocation.isNotEmpty &&
        state.generatorCalls - callsBefore < limits.genCallsPerWave) {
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

    final Map<String, int> shares =
        limits.redistribute > 0 &&
            state.generatorCalls - callsBefore < limits.genCallsPerWave
        ? _exhaustUnits(state, exhaustedNow)
        : const <String, int>{};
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
      if (secondRetry.isNotEmpty &&
          state.generatorCalls - callsBefore < limits.genCallsPerWave) {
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

    await _runRepairs(state);

    state.roundYields.add(
      RoundYield(
        round: state.rounds + 1,
        requestedCards: state.requestedTotal - waveRequested,
        acceptedCards: state.accepted - waveAccepted,
        deterministicAcceptedCards:
            state.deterministicAccepted - waveDeterministicAccepted,
        generatorCalls: state.generatorCalls - waveGeneratorCalls,
        httpCalls: state.httpCalls - waveHttpCalls,
      ),
    );
    await _emitCheckpoint(state);
  }

  /// Сохраняет статусы плана после волны (P7, ADR-076).
  ///
  /// Точка вызова — конец волны, а не каждого запроса: квоты/статусы юнитов
  /// уже записаны `saveAccepted` по ходу, здесь добавляются абсолютные
  /// `attempt/fewFactsStreak/topUpAttempts` и исчерпание.
  Future<void> _emitCheckpoint(_RunState state) async {
    final RoundCheckpointSink? sink = onCheckpoint;
    if (sink == null) return;
    await sink(
      RoundCheckpoint(
        planned: quotas.plannedCards,
        accepted: state.accepted,
        round: state.rounds + 1,
        acceptedByUnit: <String, int>{
          for (final UnitQuota unit in quotas.units)
            unit.id: state.acceptedByUnit[unit.id] ?? 0,
        },
        remainingQuotaByUnit: Map<String, int>.of(state.ledger.remainingByUnit),
        exhaustedUnits: <String>[
          for (final UnitQuota unit in quotas.units)
            if (state.exhausted.contains(unit.id)) unit.id,
        ],
        updates: _updatesOf(state),
      ),
    );
  }

  Future<RoundReply> _call(
    _RunState state, {
    required RoundRequestKind kind,
    required Map<String, int> allocation,
    required bool expanded,
  }) async {
    _throwIfCancelled();
    final List<UnitCardRequest> units = <UnitCardRequest>[
      for (final MapEntry<String, int> entry in allocation.entries)
        UnitCardRequest(
          unitId: entry.key,
          requested: entry.value,
          attempt: _nextAttempt(state, entry.key),
          coverageBlock: buildPromptContextBlocks(
            coverage: state.coverage,
            unitId: entry.key,
          ).coverage,
          expanded: expanded,
        ),
    ];
    for (final UnitCardRequest unit in units) {
      state.attemptByUnit[unit.unitId] = unit.attempt;
      if (kind == RoundRequestKind.topUp ||
          kind == RoundRequestKind.redistribution) {
        state.topUpAttempts[unit.unitId] =
            (state.topUpAttempts[unit.unitId] ?? 0) + 1;
      }
    }
    final RoundRequest request = RoundRequest(
      round: state.rounds + 1,
      kind: kind,
      units: units,
    );
    state.generatorCalls++;
    final RoundReply reply = await generator.generate(request);
    state.httpCalls += reply.httpCalls;
    state.requestedTotal += request.requestedCards;
    for (final UnitReply unit in reply.units) {
      state.truncatedChunks += unit.truncatedChunks;
      state.salvagedCards += unit.salvagedCards;
      final ShortfallReason? reason = unit.shortfallReason;
      if (reason != null) {
        state.modelShortfallReasons[reason] =
            (state.modelShortfallReasons[reason] ?? 0) + 1;
      }
    }
    return reply;
  }

  /// Следующий номер запроса юнита (1-based, монотонный; ADR-068 §7).
  static int _nextAttempt(_RunState state, String unitId) =>
      (state.attemptByUnit[unitId] ?? 0) + 1;

  Future<Map<String, int>> _processReply(
    _RunState state,
    Map<String, int> allocation,
    RoundReply reply,
  ) async {
    final Map<String, int> acceptedByUnit = <String, int>{};
    final bool criticEnabled =
        critic?.settings.isEnabledFor(quotas.plannedCards) ?? false;
    for (final MapEntry<String, int> entry in allocation.entries) {
      // Отмена проверяется до следующего запроса/волны, а не здесь: ответ уже
      // получен локально, и принятые из него карточки не должны теряться.
      final String unitId = entry.key;
      final int requested = entry.value;
      final UnitReply? unitReply = reply.replyFor(unitId);
      final List<AcceptanceCard> cards =
          unitReply?.cards ?? const <AcceptanceCard>[];
      if (cards.isEmpty) {
        acceptedByUnit[unitId] = 0;
        continue;
      }
      // P7: до обработки запоминаем покрытие/отказы, чтобы сохранить только
      // изменившееся после приёма карточек этого ответа.
      final Map<String, CoverageElement> elementsBefore = _elementsById(
        state.coverage,
      );
      final int rejectionsBefore = state.coverage.rejections.length;
      final List<String> acceptedIds = <String>[];
      // P5: unit, для которого отправлен запрос, назначает приложение, а не
      // модель. Значение из payload (`source_unit_id`) не читается.
      final List<AcceptanceCard> contextual = <AcceptanceCard>[
        for (final AcceptanceCard card in cards)
          card.sourceUnitId == unitId ? card : card.withSourceUnit(unitId),
      ];
      final CardBatchContext context = CardBatchContext(
        unitId: unitId,
        unitText: _unitText(unitId),
        coverageBlock: buildPromptContextBlocks(
          coverage: state.coverage,
          unitId: unitId,
        ).coverage,
        enabled: criticEnabled,
      );
      final List<CardEvaluation> evaluations = await pipeline.evaluateAll(
        contextual,
        context,
      );

      var acceptedHere = 0;
      for (var index = 0; index < contextual.length; index++) {
        if (acceptedHere >= requested) break;
        if (state.accepted >= quotas.plannedCards) break;
        final int remaining = state.ledger.remainingByUnit[unitId] ?? 0;
        if (remaining <= 0) break;
        final AcceptanceCard card = contextual[index];
        final CardEvaluation evaluation = evaluations[index];

        if (!evaluation.deterministic.isAccepted) {
          final CardReasonCode? reason = evaluation.deterministic.reason;
          if (reason != null) {
            state.rejectedByReason[reason] =
                (state.rejectedByReason[reason] ?? 0) + 1;
            state.coverage = state.coverage.rejectCard(
              unitId: unitId,
              front: card.front,
              reason: reason,
            );
          } else {
            state.needsFixCards++;
          }
          continue;
        }

        // Модель отдала карточку, прошедшую детерминированные стадии:
        // это и есть модельная урожайность раунда (для добора).
        state.deterministicAccepted++;
        final CardVerdict verdict = evaluation.verdict;
        if (verdict.isAccepted) {
          acceptedIds.add(await _acceptCard(state, unitId: unitId, card: card));
          acceptedHere++;
          continue;
        }
        if (verdict.isRejected) {
          final CardReasonCode reason =
              verdict.reason ?? CardReasonCode.criticRejected;
          state.rejectedByReason[reason] =
              (state.rejectedByReason[reason] ?? 0) + 1;
          state.coverage = state.coverage.rejectCard(
            unitId: unitId,
            front: card.front,
            reason: reason,
          );
          continue;
        }
        // fix: карточка не принята, слот остаётся; уйдёт в раунд починки.
        state.needsFixCards++;
        state.fixQueue.add(
          _FixEntry(
            id: 'fix-${state.fixSequence++}',
            unitId: unitId,
            card: card,
            hint: verdict.hint ?? '',
          ),
        );
      }
      acceptedByUnit[unitId] = acceptedHere;
      await _emitUnitProgress(
        state,
        unitId: unitId,
        attempt: state.attemptByUnit[unitId] ?? 1,
        acceptedIds: acceptedIds,
        elementsBefore: elementsBefore,
        rejectionsBefore: rejectionsBefore,
      );
    }
    return acceptedByUnit;
  }

  /// Записывает стабильный id карточки и возвращает его.
  Future<String> _acceptCard(
    _RunState state, {
    required String unitId,
    required AcceptanceCard card,
  }) async {
    final int attempt = state.attemptByUnit[unitId] ?? 1;
    final String attemptKey = '$unitId\u0000$attempt';
    final int cardIndex = state.cardIndexInAttempt[attemptKey] ?? 0;
    state.cardIndexInAttempt[attemptKey] = cardIndex + 1;
    final String cardId =
        cardIdFactory?.call(unitId, attempt, cardIndex) ??
        'accepted#${state.accepted}';
    state.ledger = state.ledger.recordAccepted(unitId);
    state.accepted++;
    state.segmentAccepted++;
    state.acceptedByUnit[unitId] = (state.acceptedByUnit[unitId] ?? 0) + 1;
    state.coverage = state.coverage.acceptCard(
      cardId: cardId,
      front: card.front,
      back: card.back,
    );
    await onAccepted?.call(unitId, card, cardId);
    return cardId;
  }

  /// Элементы покрытия по id (для сравнения «до/после» ответа юнита).
  static Map<String, CoverageElement> _elementsById(CoverageState coverage) {
    return <String, CoverageElement>{
      for (final CoverageElement element in coverage.elements)
        element.id: element,
    };
  }

  /// Отдаёт персистентности изменившееся покрытие/отказы и id карточек.
  Future<void> _emitUnitProgress(
    _RunState state, {
    required String unitId,
    required int attempt,
    required List<String> acceptedIds,
    required Map<String, CoverageElement> elementsBefore,
    required int rejectionsBefore,
  }) async {
    final RoundUnitProgressSink? sink = onUnitProgress;
    if (sink == null) return;
    final List<CoverageElement> changed = <CoverageElement>[
      for (final CoverageElement element in state.coverage.elements)
        if (elementsBefore[element.id] != element) element,
    ];
    final List<CoverageRejection> rejections =
        state.coverage.rejections.length > rejectionsBefore
        ? state.coverage.rejections.sublist(rejectionsBefore)
        : const <CoverageRejection>[];
    final UnitRoundProgress progress = UnitRoundProgress(
      unitId: unitId,
      partIndex: 0,
      attempt: attempt,
      cardIds: acceptedIds,
      coverageUpdates: changed,
      rejections: rejections,
    );
    if (progress.isEmpty) return;
    await sink(progress);
  }

  /// Точечный Coverage-Repair (сессия 4).
  ///
  /// После основных волн считается дефицит Gold-плана (элементы `<coverage>`)
  /// с маской UICE **до** diff; на каждый недостающий широкий концепт — один
  /// микро-запрос с reasoning, `<coverage>` только по этому элементу и
  /// `<cards>1</cards>`. Разрешён небольшой overshoot сверх плана: потеря
  /// концепта при 50/50 — ровно тот случай, который закрывает A6 G1.
  Future<void> _runTargetedCoverageRepair(_RunState state) async {
    final TargetedCoverageRepairSettings settings = targetedCoverageRepair;
    if (!settings.enabled) return;
    final List<CoverageElement> elements = state.coverage.elements;
    if (elements.isEmpty) return;
    final Set<String> covered = <String>{
      for (final CoverageElement element in elements)
        if (element.status == CoverageStatus.covered ||
            (!settings.includePartial &&
                element.status == CoverageStatus.partial))
          element.id,
    };
    final CoverageRepairController controller = CoverageRepairController(
      maxTargets: settings.maxTargets,
    );
    final CoverageRepairPlan plan = controller.computeDeficit(
      goldPlan: coverageConceptRefs(elements),
      coveredConceptIds: covered,
      mask: settings.filterMask,
    );
    if (plan.targets.isEmpty) return;
    state.coverageRepairTargets += plan.targets.length;
    final Map<String, CoverageElement> byId = _elementsById(state.coverage);
    final bool criticEnabled =
        critic?.settings.isEnabledFor(quotas.plannedCards) ?? false;
    for (final CoverageDeficit deficit in plan.targets) {
      final CoverageElement? element = byId[deficit.concept.id];
      if (element == null) continue;
      if (element.status == CoverageStatus.covered) continue;
      if (state.accepted >= quotas.plannedCards + settings.maxOvershoot) break;
      _throwIfCancelled();
      final String block = buildPromptContextBlocks(
        coverage: CoverageState.fromElements(<CoverageElement>[element]),
        unitId: element.unitId,
      ).coverage;
      final UnitCardRequest unitRequest = UnitCardRequest(
        unitId: element.unitId,
        requested: 1,
        attempt: _nextAttempt(state, element.unitId),
        coverageBlock: block,
        targetedRepair: CoverageRepairTarget(
          elementId: element.id,
          anchor: element.anchor,
          kind: element.kind,
        ),
        repairReasoning: settings.repairReasoning,
      );
      state.attemptByUnit[element.unitId] = unitRequest.attempt;
      state.generatorCalls++;
      state.coverageRepairRequests++;
      final RoundRequest request = RoundRequest(
        round: state.rounds + 1,
        kind: RoundRequestKind.coverageRepair,
        units: <UnitCardRequest>[unitRequest],
      );
      final RoundReply reply = await generator.generate(request);
      state.httpCalls += reply.httpCalls;
      final List<AcceptanceCard> cards = <AcceptanceCard>[
        for (final AcceptanceCard card
            in (reply.replyFor(element.unitId)?.cards ??
                    const <AcceptanceCard>[])
                .take(1))
          card.sourceUnitId == element.unitId
              ? card
              : card.withSourceUnit(element.unitId),
      ];
      if (cards.isEmpty) {
        state.coverageRepairDropped++;
        continue;
      }
      final Map<String, CoverageElement> elementsBefore = _elementsById(
        state.coverage,
      );
      final int rejectionsBefore = state.coverage.rejections.length;
      final CardBatchContext context = CardBatchContext(
        unitId: element.unitId,
        unitText: _unitText(element.unitId),
        coverageBlock: block,
        enabled: criticEnabled,
      );
      final List<CardEvaluation> evaluations = await pipeline.evaluateAll(
        cards,
        context,
      );
      final CardEvaluation evaluation = evaluations.first;
      if (!evaluation.deterministic.isAccepted ||
          !evaluation.verdict.isAccepted) {
        final CardReasonCode reason =
            evaluation.deterministic.reason ??
            evaluation.verdict.reason ??
            CardReasonCode.criticRejected;
        state.rejectedByReason[reason] =
            (state.rejectedByReason[reason] ?? 0) + 1;
        state.coverage = state.coverage.rejectCard(
          unitId: element.unitId,
          front: cards.first.front,
          reason: reason,
        );
        state.coverageRepairDropped++;
        continue;
      }
      final String cardId = await _acceptCard(
        state,
        unitId: element.unitId,
        card: cards.first,
      );
      state.coverageRepairAccepted++;
      await _emitUnitProgress(
        state,
        unitId: element.unitId,
        attempt: unitRequest.attempt,
        acceptedIds: <String>[cardId],
        elementsBefore: elementsBefore,
        rejectionsBefore: rejectionsBefore,
      );
    }
  }

  /// Раунд починки: не более одного запроса за волну (P6).
  ///
  /// Повторный `fix`/`drop` в починке — drop, слот возвращается. Ответ
  /// проходит детерминированные стадии и критика в принудительном режиме;
  /// починка не увеличивает `requestedTotal`/модельную урожайность.
  Future<void> _runRepairs(_RunState state) async {
    if (state.fixQueue.isEmpty) return;
    if (state.repairRequests >= maxRepairCallsPerWave) return;
    final List<_FixEntry> entries = List<_FixEntry>.of(state.fixQueue);
    state.fixQueue.clear();

    final Map<String, List<_FixEntry>> byUnit = <String, List<_FixEntry>>{};
    for (final _FixEntry entry in entries) {
      (byUnit[entry.unitId] ??= <_FixEntry>[]).add(entry);
    }

    final RoundRequest request = RoundRequest(
      round: state.rounds + 1,
      kind: RoundRequestKind.repair,
      units: <UnitCardRequest>[
        for (final MapEntry<String, List<_FixEntry>> unit in byUnit.entries)
          UnitCardRequest(
            unitId: unit.key,
            requested: 0,
            attempt: _nextAttempt(state, unit.key),
            coverageBlock: buildPromptContextBlocks(
              coverage: state.coverage,
              unitId: unit.key,
            ).coverage,
            repairItems: <CardRepairItem>[
              for (final _FixEntry fix in unit.value)
                CardRepairItem(
                  id: fix.id,
                  front: fix.card.front,
                  back: fix.card.back,
                  fixHint: fix.hint,
                ),
            ],
          ),
      ],
    );
    for (final UnitCardRequest unit in request.units) {
      state.attemptByUnit[unit.unitId] = unit.attempt;
    }

    _throwIfCancelled();
    state.generatorCalls++;
    state.repairRequests++;
    state.repairCards += entries.length;
    final RoundReply reply = await generator.generate(request);
    state.httpCalls += reply.httpCalls;

    for (final MapEntry<String, List<_FixEntry>> unit in byUnit.entries) {
      // Ответ починки уже получен: принятые карточки сохраняются до отмены.
      final String unitId = unit.key;
      final List<_FixEntry> fixes = unit.value;
      final Map<String, CoverageElement> elementsBefore = _elementsById(
        state.coverage,
      );
      final int rejectionsBefore = state.coverage.rejections.length;
      final List<String> acceptedIds = <String>[];
      final UnitReply? unitReply = reply.replyFor(unitId);
      final List<AcceptanceCard> repaired = <AcceptanceCard>[
        for (final AcceptanceCard card
            in (unitReply?.cards ?? const <AcceptanceCard>[]).take(
              fixes.length,
            ))
          card.sourceUnitId == unitId ? card : card.withSourceUnit(unitId),
      ];
      final int repairedCount = repaired.length;
      if (repaired.isNotEmpty) {
        final CardBatchContext context = CardBatchContext(
          unitId: unitId,
          unitText: _unitText(unitId),
          coverageBlock: buildPromptContextBlocks(
            coverage: state.coverage,
            unitId: unitId,
          ).coverage,
          enabled: true,
          force: true,
        );
        final List<CardEvaluation> evaluations = await pipeline.evaluateAll(
          repaired,
          context,
        );
        for (var index = 0; index < repairedCount; index++) {
          final _FixEntry fix = fixes[index];
          final CardEvaluation evaluation = evaluations[index];
          if (!evaluation.deterministic.isAccepted ||
              !evaluation.verdict.isAccepted) {
            final CardReasonCode reason =
                evaluation.deterministic.reason ??
                evaluation.verdict.reason ??
                CardReasonCode.criticRejected;
            state.rejectedByReason[reason] =
                (state.rejectedByReason[reason] ?? 0) + 1;
            state.coverage = state.coverage.rejectCard(
              unitId: unitId,
              front: fix.card.front,
              reason: reason,
            );
            state.repairDropped++;
            continue;
          }
          if (state.accepted >= quotas.plannedCards ||
              (state.ledger.remainingByUnit[unitId] ?? 0) <= 0) {
            state.repairDropped++;
            continue;
          }
          acceptedIds.add(
            await _acceptCard(state, unitId: unitId, card: fix.card),
          );
          state.repairAccepted++;
        }
      }
      for (var index = repairedCount; index < fixes.length; index++) {
        _recordRepairDrop(state, unitId: unitId, fix: fixes[index]);
      }
      await _emitUnitProgress(
        state,
        unitId: unitId,
        attempt: state.attemptByUnit[unitId] ?? 1,
        acceptedIds: acceptedIds,
        elementsBefore: elementsBefore,
        rejectionsBefore: rejectionsBefore,
      );
    }
  }

  void _recordRepairDrop(
    _RunState state, {
    required String unitId,
    required _FixEntry fix,
  }) {
    state.rejectedByReason[CardReasonCode.criticRejected] =
        (state.rejectedByReason[CardReasonCode.criticRejected] ?? 0) + 1;
    state.coverage = state.coverage.rejectCard(
      unitId: unitId,
      front: fix.card.front,
      reason: CardReasonCode.criticRejected,
    );
    state.repairDropped++;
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
      final int requested = allocation[unitId] ?? 0;
      final int cards = unitReply?.cards.length ?? 0;
      final bool fewFacts = unitReply?.fewFacts ?? false;
      // GH-02: частичная выдача с сообщением «материала мало» — тоже сигнал
      // исчерпания юнита. Прежнее правило сбрасывало серию при любой карточке,
      // поэтому юнит с остатком квоты блокировал переток к юниту с материалом.
      final bool underDelivered = cards < requested;
      if (fewFacts && (cards == 0 || underDelivered)) {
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
        : state.segmentAccepted / state.requestedTotal;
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
      criticRequests: critic?.requests ?? 0,
      criticPromptTokens: critic?.promptTokens ?? 0,
      criticCompletionTokens: critic?.completionTokens ?? 0,
      criticRestored: critic?.restoredCards ?? 0,
      criticDropped: critic?.confirmedDrops ?? 0,
      criticFixes: critic?.fixes ?? 0,
      criticUnreliable: critic?.criticUnreliable ?? false,
      criticSkipped: critic?.skippedByDeterministic ?? 0,
      repairRequests: state.repairRequests,
      repairCards: state.repairCards,
      repairAccepted: state.repairAccepted,
      repairDropped: state.repairDropped,
      coverageRepairTargets: state.coverageRepairTargets,
      coverageRepairRequests: state.coverageRepairRequests,
      coverageRepairAccepted: state.coverageRepairAccepted,
      coverageRepairDropped: state.coverageRepairDropped,
      truncatedChunks: state.truncatedChunks,
      salvagedCards: state.salvagedCards,
      modelShortfallReasons: state.modelShortfallReasons,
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

final class _FixEntry {
  const _FixEntry({
    required this.id,
    required this.unitId,
    required this.card,
    required this.hint,
  });

  final String id;
  final String unitId;
  final AcceptanceCard card;
  final String hint;
}

final class _RunState {
  _RunState({required this.ledger, required this.coverage});

  QuotaLedger ledger;
  CoverageState coverage;
  int accepted = 0;

  /// Принято в текущем отрезке (после resume — не считая восстановленное):
  /// `yHat` считается по запросам отрезка, иначе он превысил бы 1.
  int segmentAccepted = 0;
  int deterministicAccepted = 0;

  int requestedTotal = 0;
  int generatorCalls = 0;
  int httpCalls = 0;
  int rounds = 0;
  int needsFixCards = 0;
  int expandedRetryUnits = 0;
  int expandedRetryCards = 0;
  int redistributionRequests = 0;
  int redistributedCards = 0;
  int repairRequests = 0;
  int repairCards = 0;
  int repairAccepted = 0;
  int repairDropped = 0;
  int coverageRepairTargets = 0;
  int coverageRepairRequests = 0;
  int coverageRepairAccepted = 0;
  int coverageRepairDropped = 0;
  int fixSequence = 0;
  int truncatedChunks = 0;
  int salvagedCards = 0;
  final Map<ShortfallReason, int> modelShortfallReasons =
      <ShortfallReason, int>{};
  final List<_FixEntry> fixQueue = <_FixEntry>[];
  final Map<CardReasonCode, int> rejectedByReason = <CardReasonCode, int>{};
  final Map<String, int> fewFactsStreak = <String, int>{};

  /// Номер последнего запроса юнита (1-based) для `generation_plan_units.attempt`.
  final Map<String, int> attemptByUnit = <String, int>{};

  /// Сколько карточек уже принято для пары `(unitId, attempt)`.
  ///
  /// Ключ — `unitId\u0000attempt`: `planCardId` требует индекс карточки в
  /// ответе попытки, а после resume новый запрос начинается с `attempt + 1`,
  /// поэтому счётчик не пересекается с сохранёнными карточками.
  final Map<String, int> cardIndexInAttempt = <String, int>{};

  /// Сколько доборов (topUp/redistribution) пришлось на юнит.
  final Map<String, int> topUpAttempts = <String, int>{};

  /// Терминальные юниты снимка (done/exhausted/failed): больше не запрашиваются.
  final Set<String> terminal = <String>{};
  final Set<String> exhausted = <String>{};
  final Map<String, int> acceptedByUnit = <String, int>{};
  final List<RoundYield> roundYields = <RoundYield>[];
}
