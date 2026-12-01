/// Сквозной путь генерации v3 (TASK «Срез 10», п. 6–7; срез 11 — гейт,
/// HTTP-карта и проводка; срез 13 — Dedup в цепи; ARCH §2, ADR-050).
///
/// Фасад **собирает этапы из портов** и не содержит собственной политики:
/// ни бюджетов, ни калибровок, ни recovery-логики. Он делает ровно пять
/// вещей:
/// 1) понимание материала — [UnderstandingStage] (или единственная единица
///    `kind=topic` для prompt-only);
/// 2) план заказа — `planAllocation` (этап Allocation);
/// 3) генерация — [CardsBatchEngine] (партии, повторы — внутри движка);
/// 4) проверка, добор и журнал — гейт [CardGate] (тот же, что у добора),
///    [ReplenishStage], [CardSink]/импорт;
/// 5) **Dedup** — существующий `SemanticMatcher` (каскад ADR-050 §3.4) по
///    принятым прогона и целевой колоде: дубль помечается парой и остаётся.
///
/// Итог — [GenerationReport]: «заказано/принято», причины недобора с числами,
/// покрытие единиц, расход по этапам (включая Understanding) и предохранители
/// операции. Легаси-конвейер (`generation_pipeline.dart`) не меняется: флаг
/// `generationPipelineV3` остаётся выключенным по умолчанию (протокол §9),
/// проводка — `GenerationV3Path` (срез 11, часть 3).
library;

import 'package:cardflow/api/generation/cards_batch_engine.dart';
import 'package:cardflow/api/generation/content_model.dart';
import 'package:cardflow/api/generation/knowledge_map_scope.dart';
import 'package:cardflow/api/generation/understanding_service.dart';
import 'package:cardflow/api/generation/validation/card_validator.dart';
import 'package:cardflow/api/generation/validation/card_validator_gate.dart';
import 'package:cardflow/domain/generation/allocation.dart';
import 'package:cardflow/domain/generation/candidate_deduper.dart';
import 'package:cardflow/domain/generation/card_gate.dart';
import 'package:cardflow/domain/generation/dedup_mark.dart';
import 'package:cardflow/domain/generation/dedup_report.dart';
import 'package:cardflow/domain/generation/generated_card.dart';
import 'package:cardflow/domain/generation/generation_report.dart';
import 'package:cardflow/domain/generation/generation_result.dart';
import 'package:cardflow/domain/generation/generation_run.dart';
import 'package:cardflow/domain/generation/images/image_stage.dart';
import 'package:cardflow/domain/generation/images/image_stage_models.dart';
import 'package:cardflow/domain/generation/knowledge_map.dart';
import 'package:cardflow/domain/generation/model_profile.dart';
import 'package:cardflow/domain/generation/ports.dart';
import 'package:cardflow/domain/generation/replenish_stage.dart';
import 'package:cardflow/domain/generation/validation/semantic_matcher.dart';
import 'package:cardflow/domain/generation/wishes_scope.dart';

/// Этап Understanding: материал → карта знаний и статусы фрагментов.
///
/// Тип результата — [UnderstandingResult] (срез 11): фасаду нужен не только
/// `map`, но и фактический `usage` этапа и коды помеченных фрагментов, иначе
/// расход Understanding и причина «карты нет» не доезжают до отчёта (п. 5/10).
///
/// [wishes] — пожелания пользователя: ограничение темы («только работа №5»)
/// обязано дойти до промпта понимания, иначе модель снова извлекает факты по
/// всему документу (срез «Строгая фильтрация»).
typedef UnderstandingStage = Future<UnderstandingResult> Function(
  Document document, {
  String? wishes,
});

/// Импорт черновиков прогона в колоду (реализация — `importRunCards`, срез 8).
typedef RunImporter = Future<int> Function(String runId);

/// Итог сквозного прогона v3.
class GenerationV3Run {
  /// Создаёт итог.
  const GenerationV3Run({
    required this.runId,
    required this.map,
    required this.plan,
    required this.report,
    required this.acceptedCards,
    required this.blockedCards,
    required this.imported,
    this.dedup,
  });

  /// id прогона в журнале запуска.
  final String runId;

  /// Карта знаний, по которой строился план.
  final KnowledgeMap map;

  /// План Allocation (заказ, единицы, партии).
  final AllocationPlan plan;

  /// Отчёт: заказ/принято, причины с числами, покрытие, предохранители.
  final GenerationReport report;

  /// Карточки, допущенные к импорту (принятые и помеченные).
  final List<GeneratedCard> acceptedCards;

  /// Заблокированные жёсткими дефектами (в колоду не идут, но сохранены).
  final List<GeneratedCard> blockedCards;

  /// Сколько карточек записано в колоду (0 — импорт не подключён).
  final int imported;

  /// Отчёт этапа Dedup (срез 13): пары каскада и уровни. `null` — прогон без
  /// этапа (старые тесты/конструирование итога вручную).
  final DedupReport? dedup;
}

/// Тонкая сборка этапов v3 из портов (без бюджетов/калибровок/recovery).
class GenerationV3Facade {
  /// Создаёт фасад; все этапы приходят портами.
  GenerationV3Facade({
    required this.engine,
    required this.replenish,
    required this.profile,
    this.understanding,
    this.validator = const CardValidator(),
    this.sink,
    this.importer,
    this.promptVersions = const <String, String>{},
    this.outputTokensPerCard = kDefaultOutputTokensPerCard,
    this.matcher = const SemanticMatcher(),
    this.deckCards,
    this.imageStage,
    this.imageSink,
  });

  /// Этап Generation (партии карточек поверх `LlmPort`).
  final CardsBatchEngine engine;

  /// Этап Replenish (добор долга по единицам).
  final ReplenishStage replenish;

  /// Профиль модели: окно, предел вывода, схема (этап Allocation).
  final ModelProfile profile;

  /// Этап Understanding; `null` — только prompt-only (тема одной единицей).
  final UnderstandingStage? understanding;

  /// Этап Validation (та же реализация, что за [CardValidatorGate]).
  final CardValidator validator;

  /// Запись принятого по ходу (этап Persistence); `null` — прогон без журнала.
  final CardSink? sink;

  /// Импорт черновиков в колоду; `null` — без импорта.
  final RunImporter? importer;

  /// Версии промптов по этапам (у домена промптов нет).
  final Map<String, String> promptVersions;

  /// Оценка вывода одной карточки при упаковке партий.
  final int outputTokensPerCard;

  /// Матчер каскада Dedup (S6, ADR-050 §3.4). Новых правил фасад не пишет.
  final SemanticMatcher matcher;

  /// Карточки целевой колоды для сверки «уже в колоде» перед первым запросом;
  /// `null` — только внутрипрогонная сверка.
  final DeckCardsLoader? deckCards;

  /// Стадия изображений (P8): после приёмки, до импорта; `null` — без картинок.
  final ImageStage? imageStage;

  /// Обновление черновиков путями картинок после стадии; `null` — не обновлять.
  final CardImageSink? imageSink;

  /// Запускает прогон: материал или тема → карточки в колоде + отчёт.
  ///
  /// [requestedCards] `null` — авто-режим пользователя: заказ равен числу
  /// единиц карты (по одной карточке на утверждение), минимум одна. Явный
  /// заказ не режется и не «дотягивается»: его выполнимость показывает отчёт.
  Future<GenerationV3Run> run({
    required String runId,
    required int? requestedCards,
    Document? document,
    String? theme,
    String? wishes,
    String? targetDeckId,
    CancellationSignal? cancellation,
    DateTime? startedAt,
  }) async {
    final _Understood understood = await _understand(
      document,
      theme,
      wishes: wishes,
    );
    final int requested =
        requestedCards ??
        (understood.units.isEmpty ? 1 : understood.units.length);
    final KnowledgeMap map = KnowledgeMap(
      documentId: document?.fileName ?? 'prompt',
      units: understood.units,
    );
    final AllocationPlan plan = planAllocation(
      map: map,
      requestedCards: requested,
      profile: profile,
      outputTokensPerCard: outputTokensPerCard,
    );

    // Dedup — до первого запроса (TASK «Срез 16», часть 2): кандидат
    // проверяется в момент приёма, поэтому дубль не закрывает слот и не
    // попадает в журнал запуска. Колода загружается один раз на прогон.
    final CascadeDeduper deduper = CascadeDeduper(
      matcher: matcher,
      existing: await _deckDedupCards(targetDeckId),
    );

    final _GateRun gated = await _generate(
      plan: plan,
      map: map,
      document: document,
      deduper: deduper,
      cancellation: cancellation,
      startedAt: startedAt,
    );

    final ReplenishOutcome outcome = gated.outcome;
    final List<GeneratedCard> accepted = outcome.acceptedCards;
    // Первый проход пишет принятое в **свой** [CardSink] по ходу (инвариант
    // ARCH §3.5). Если у движка приёмника нет (тесты пути без журнала),
    // фасад пишет всё принятое сам; иначе — только карточки добора.
    final int alreadyWritten = engine.sink == null
        ? 0
        : (gated.generation?.acceptedCards.length ?? 0);
    await _persist(accepted.skip(alreadyWritten).toList(), _batchOfUnit(plan));

    // P8: стадия изображений — после приёмки и записи черновиков, до импорта.
    // Сбой стадии не отменяет импорт: карточки сохраняются без картинок, а
    // причина видна в отчёте.
    final ImageStageOutcome? images = await _runImageStage(runId, accepted);
    final List<GeneratedCard> finalCards = images?.cards ?? accepted;
    if (images != null) await _updateDraftImages(images.cards);

    final GenerationReport report = GenerationReport.fromReplenish(
      plan: plan,
      outcome: outcome,
      initialUsage: gated.generation?.usage ?? const TokenUsage(),
      understandingUsage: understood.usage,
      promptVersions: promptVersions,
      understandingFailures: understood.failures,
      batchDurations: gated.generation?.batchDurations ?? const <Duration>[],
      // Уровни отложенных дублей — из каскада, а не из пометок принятых:
      // помеченных дублей в принятом больше нет (срез 16).
      duplicatesByLevel: deduper.levels,
      acceptedCards: finalCards,
      // Срез 15 (L230): заблокированные гейтом карточки несут `unit_id` и
      // входят в произведённое единицы — иначе знаменатель per-unit занижен.
      blockedCards: gated.blocked,
      duplicateMarked: 0,
      blocked: gated.blocked.length,
      understandingRequests: understood.requests,
      imageStage: images?.report,
    );
    final int imported = importer == null ? 0 : await importer!(runId);
    return GenerationV3Run(
      runId: runId,
      map: map,
      plan: plan,
      report: report,
      acceptedCards: List<GeneratedCard>.unmodifiable(finalCards),
      blockedCards: List<GeneratedCard>.unmodifiable(gated.blocked),
      imported: imported,
      dedup: DedupReport(pairs: deduper.pairs),
    );
  }

  /// Карточки целевой колоды для каскада; `null` — сверка только внутри прогона.
  Future<List<DedupCard>> _deckDedupCards(String? targetDeckId) async {
    if (targetDeckId == null || deckCards == null) {
      return const <DedupCard>[];
    }
    return deckCards!(targetDeckId);
  }

  /// Понимание материала или единственная единица темы (prompt-only).
  ///
  /// Перед Allocation карта **сужается** ограничением пожеланий: даже если
  /// модель вернула факты по другим темам, в план они не попадут (итерация
  /// «Строгая фильтрация», ШАГ 1). Это вторая линия защиты после промпта и
  /// фильтра материала — ограничение не должно зависеть от послушности модели.
  Future<_Understood> _understand(
    Document? document,
    String? theme, {
    String? wishes,
  }) async {
    if (document != null) {
      final UnderstandingStage? stage = understanding;
      if (stage == null) {
        throw ArgumentError('Без этапа Understanding материал не понять');
      }
      final UnderstandingResult result = await stage(document, wishes: wishes);
      final WishesScope scope = parseWishesScope(wishes);
      final KnowledgeMap map = filterKnowledgeMapByScope(
        map: result.map,
        document: document,
        scope: scope,
      );
      final List<String> failures = <String>[
        for (final KnowledgeMapFragmentOutcome fragment in result.failures)
          if (fragment.failureReason != null) fragment.failureReason!.code,
      ];
      final String? scopeFailure = wishesScopeFailureCode(
        original: result.map,
        filtered: map,
        scope: scope,
      );
      if (scopeFailure != null) failures.add(scopeFailure);
      if (map.units.isEmpty &&
          failures.isEmpty &&
          (document.sections.isEmpty || document.contentLength == 0)) {
        // Скан без текстового слоя: Understanding не звал модель, и «ноль
        // единиц» — не недобор модели, а свойство материала (п. 10 среза 11).
        failures.add(kNoTextLayerCode);
      }
      return _Understood(
        units: map.units,
        usage: result.fromCache
            ? const TokenUsage(
                promptTokens: 0,
                completionTokens: 0,
                totalTokens: 0,
              )
            : result.usage,
        failures: failures,
        // Из кэша карты запросов не было — `UnderstandingResult.requests` = 0.
        requests: result.requests,
      );
    }
    final String topic = theme?.trim() ?? '';
    if (topic.isEmpty) {
      throw ArgumentError('Нужен материал или тема: иначе нечего генерировать');
    }
    return _Understood(
      units: <KnowledgeUnit>[
        KnowledgeUnit(
          id: 'ku:prompt#0',
          sectionId: 'prompt',
          topic: topic,
          kind: KnowledgeUnitKind.topic,
          statement: topic,
          salience: 1,
        ),
      ],
    );
  }

  /// Генерация, гейт и добор: один гейт на оба прохода (п. 4 среза 11).
  Future<_GateRun> _generate({
    required AllocationPlan plan,
    required KnowledgeMap map,
    required Document? document,
    required CascadeDeduper deduper,
    required CancellationSignal? cancellation,
    required DateTime? startedAt,
  }) async {
    if (plan.cards.isEmpty) {
      // Плана по единицам нет (скан без текстового слоя, пустая карта): модель
      // не зовём, но отчёт обязан объяснить нулевой результат, а не упасть.
      return _GateRun(
        generation: null,
        outcome: ReplenishOutcome(
          stage: GenerationStage.partial,
          reason: ReplenishStopReason.exhaustedMaterial,
          requested: plan.requested,
          unfilledSlots: plan.requested,
        ),
        blocked: const <GeneratedCard>[],
      );
    }

    final CardValidatorGate gate = CardValidatorGate(
      validator: validator,
      document: document,
      knownUnitIds: <String>{
        for (final UnitBudget budget in plan.units) budget.unit.id,
      },
      unanchoredUnitIds: map.unanchoredUnitIds,
    );
    final CardsBatchRun generation = await engine.run(
      plan,
      gate: gate,
      deduper: deduper,
      cancellation: cancellation,
    );
    final ReplenishOutcome outcome = await replenish.run(
      plan: plan,
      ledger: generation.ledger,
      acceptedCards: generation.acceptedCards,
      // Карточки первого прохода уже израсходовали попытку своего слота: вторая
      // блокировка закрывает слот как validation_rejects (п. 3 среза 11).
      initialBlockedCards: generation.blockedCards,
      // Отложенные дубли первого прохода — тоже потраченная попытка слота
      // (срез 16): повтор пойдёт с другим углом, вторая коллизия закроет слот.
      initialDuplicateCards: generation.deferredCards,
      gate: gate,
      deduper: deduper,
      initialUsage: generation.usage,
      startedAt: startedAt,
      cancellation: cancellation,
    );
    return _GateRun(
      generation: generation,
      outcome: outcome,
      blocked: <GeneratedCard>[
        ...generation.blockedCards,
        ...outcome.blockedCards,
      ],
    );
  }

  /// Номер партии плана для каждой единицы (единица живёт в одной партии).
  static Map<String, int> _batchOfUnit(AllocationPlan plan) {
    final Map<String, int> index = <String, int>{};
    for (final AllocationBatch batch in plan.batches) {
      for (final AllocatedCard card in batch.cards) {
        index.putIfAbsent(card.unitId, () => batch.index);
      }
    }
    return index;
  }

  /// Стадия изображений после приёмки: сбой не отменяет импорт.
  ///
  /// Возвращает `null`, если стадия не подключена или карточек нет. При
  /// исключении стадии отчёт честно помечает все карточки `classifierUnavailable`
  /// — карточки импортируются без картинок.
  Future<ImageStageOutcome?> _runImageStage(
    String runId,
    List<GeneratedCard> cards,
  ) async {
    final ImageStage? stage = imageStage;
    if (stage == null || cards.isEmpty) return null;
    try {
      return await stage.run(cards, runId: runId, account: engine.account);
    } on Object {
      return ImageStageOutcome(
        cards: cards,
        report: ImageStageReport(
          entries: <ImageStageEntry>[
            for (var index = 0; index < cards.length; index++)
              ImageStageEntry(
                index: index,
                status: ImageStageStatus.failed,
                classified: false,
                reason: ImageStageReason.classifierUnavailable,
                hadImageBefore: cards[index].hasImages,
              ),
          ],
        ),
      );
    }
  }

  /// Переписывает черновики принятых карточек с локальными путями картинок.
  ///
  /// Сбой обновления не отменяет импорт: карточка сохранится без картинки
  /// (черновик останется прежним), как и при любом сбое медиа (ADR-059).
  Future<void> _updateDraftImages(List<GeneratedCard> cards) async {
    final CardImageSink? target = imageSink;
    if (target == null) return;
    for (final GeneratedCard card in cards) {
      try {
        await target.updateImages(card);
      } on Object {
        // Черновик не обновился — импорт прочитает карточку без картинки.
        // Это потеря иллюстрации, а не карточки (ADR-059).
      }
    }
  }

  Future<void> _persist(
    List<GeneratedCard> cards,
    Map<String, int> batchOfUnit,
  ) async {
    final CardSink? target = sink;
    if (target == null) return;
    for (final GeneratedCard card in cards) {
      await target.save(card, batchIndex: batchOfUnit[card.unitId] ?? 0);
    }
  }
}

/// Понятый материал: единицы, расход этапа и коды помеченных фрагментов.
class _Understood {
  const _Understood({
    required this.units,
    this.usage,
    this.failures = const <String>[],
    this.requests = 0,
  });

  final List<KnowledgeUnit> units;
  final TokenUsage? usage;
  final List<String> failures;

  /// Запросов Understanding (включая повторы лестницы и деление обрывов).
  final int requests;
}

/// Итог генерации и добора под общим гейтом.
class _GateRun {
  const _GateRun({
    required this.generation,
    required this.outcome,
    required this.blocked,
  });

  /// Первый проход; `null` — плана по единицам нет.
  final CardsBatchRun? generation;

  final ReplenishOutcome outcome;
  final List<GeneratedCard> blocked;
}
