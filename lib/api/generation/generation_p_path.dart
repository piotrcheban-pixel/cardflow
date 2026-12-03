/// Production-проводка **единственного** пути генерации — P-пайплайна:
/// план P1/P2 → цикл P4 → стадии P5 → изображения P8 → перемешивание и
/// предпросмотр.
///
/// Путь материалов: материал больше не «понимается» моделью — смысловые
/// единицы P1 (`UnitBuilder`) и квоты P2 (`planQuotas`) строятся
/// детерминированно. Какие именно единицы попадут в план, решает LLM-роутер
/// (`IntentResolver`, ADR-072) с regex-fallback до плана: «50 карточек по
/// работе 5» больше не пропускает весь документ.
///
/// Путь без текста (prompt-only и сканы): один синтетический «юнит квоты»
/// ([kPromptOnlyUnitId]), материал — тема в `<wishes>` и вложения `images`;
/// проверки происхождения и семантический критик не применяются (проверять
/// цитату не по чему), карточки принимаются детерминированными стадиями.
///
/// Что здесь есть:
/// 1. **P1/P2** — план `GenerationPlanBuilder` с `plan.units` и `plan.quotas`;
///    `<coverage>` — только `CoverageState.fromUnits(plan.units)`;
/// 2. **P4** — `GenerationRoundLoop` исполняет готовые квоты, тексты юнитов
///    `SelectedUnits` — единственный источник материала запроса; запросы по
///    юнитам идут параллельно (см. `UnitCardsGenerator`);
/// 3. **P5** — `buildStandardAcceptancePipeline`: схема → структура →
///    `answerInFront` → происхождение (`SourceProvenanceStage`);
/// 4. **P6** — `CriticStage` (drop-only в production);
/// 5. **P8** — `ImageStage` после приёмки; сбой стадии не отменяет карточки;
/// 6. **Перемешивание** — принятые карточки перемешиваются случайным seed-ом
///    перед отчётом/предпросмотром; сохранение в колоду идёт из этого списка;
/// 7. **Тайминги** — ROUTER, PLAN, GENERATION, CRITIC, IMAGES в журнале.
///
/// Чего здесь нет (честно, а не заглушками): P7-снимок плана для «Продолжить»
/// (L269) и полный repair P6 (production работает drop-only, L271); отмена
/// проверяется до/после прогона, между HTTP-запросами P4 её не проверяет.
library;

import 'dart:collection';
import 'dart:math' as math;

import 'package:cardflow/api/generation/acceptance/card_validator_stages.dart';
import 'package:cardflow/api/generation/card_content_validator.dart';
import 'package:cardflow/api/generation/generation_audit.dart';
import 'package:cardflow/api/generation/generation_cancellation.dart';
import 'package:cardflow/api/generation/generation_diagnostics.dart';
import 'package:cardflow/api/generation/generation_plan_builder.dart';
import 'package:cardflow/api/generation/generation_plan_entry.dart';
import 'package:cardflow/api/generation/payload_card_caller.dart';
import 'package:cardflow/api/generation/prompt_only_cards_generator.dart';
import 'package:cardflow/api/generation/unit_cards_generator.dart';
import 'package:cardflow/api/generation/validation/card_validator.dart';
import 'package:cardflow/api/prompts/critic_prompt.dart';
import 'package:cardflow/api/prompts/intent_router_prompt.dart';
import 'package:cardflow/data/generation/drift_generation_run_store.dart';
import 'package:cardflow/domain/generation/acceptance/critic_stage.dart';
import 'package:cardflow/domain/generation/acceptance/pipeline.dart';
import 'package:cardflow/domain/generation/acceptance/provenance_stage.dart';
import 'package:cardflow/domain/generation/acceptance/quota_contract.dart';
import 'package:cardflow/domain/generation/acceptance/round_loop.dart';
import 'package:cardflow/domain/generation/acceptance/round_result.dart';
import 'package:cardflow/domain/generation/completion_verdict.dart';
import 'package:cardflow/domain/generation/coverage/coverage_state.dart';
import 'package:cardflow/domain/generation/card_order.dart';
import 'package:cardflow/domain/generation/generated_card.dart';
import 'package:cardflow/domain/generation/generation_budget.dart';
import 'package:cardflow/domain/generation/generation_attachment.dart';
import 'package:cardflow/domain/generation/generation_card_limit.dart';
import 'package:cardflow/domain/generation/generation_error.dart';
import 'package:cardflow/domain/generation/generation_failure_reason.dart';
import 'package:cardflow/domain/generation/generation_plan.dart';
import 'package:cardflow/domain/generation/generation_report.dart';
import 'package:cardflow/domain/generation/generation_result.dart';
import 'package:cardflow/domain/generation/generation_run.dart';
import 'package:cardflow/domain/generation/images/image_stage.dart';
import 'package:cardflow/domain/generation/images/image_stage_models.dart';
import 'package:cardflow/domain/generation/intent_resolver.dart';
import 'package:cardflow/domain/generation/model_capabilities.dart';
import 'package:cardflow/domain/generation/plan/quota_planner.dart';
import 'package:cardflow/domain/generation/plan/selected_units.dart';
import 'package:cardflow/domain/generation/plan/unit.dart';
import 'package:cardflow/domain/generation/plan/unit_builder.dart';
import 'package:cardflow/domain/generation/plan/unit_documents.dart';
import 'package:cardflow/domain/generation/ports.dart';
import 'package:cardflow/domain/generation/provider_account.dart';
import 'package:cardflow/domain/generation/generation_ledger.dart';
import 'package:cardflow/domain/generation/replenish_stage.dart';
import 'package:cardflow/domain/generation/wishes_scope.dart';
import 'package:cardflow/domain/text/parsed_document.dart';

/// id единственной квоты прогона без текстового материала.
const String kPromptOnlyUnitId = 'prompt-only';

/// Фабрика LLM-роутера под аккаунт прогона (ключ/провайдер — свои у аккаунта).
typedef IntentResolverFactory = IntentResolver Function(
  ProviderAccount account,
);

/// Фабрика HTTP-критика P6 под аккаунт прогона.
typedef CardCriticFactory = CardCritic Function(ProviderAccount account);

/// Исполнитель P-пайплайна (единственный production-путь генерации).
class GenerationPPathRunner {
  /// Создаёт проводку; все зависимости — production-реализации слоёв.
  GenerationPPathRunner({
    required this.caller,
    required this.runStore,
    this.imageStage,
    this.clock = const SystemClock(),
    this.planBuilder = const GenerationPlanBuilder(),
    this.validator = const CardValidator(),
    this.contentValidator = const CardContentValidator(),
    this.outputTokensPerCard = kRoundDefaultOutputTokensPerCard,
    this.intentResolverFor,
    this.criticFor,
    this.criticSettings = const CriticSettings(repairEnabled: false),
    this.diagnostics = const GenerationDiagnostics(),
    this.audit,
    math.Random? random,
  }) : _random = random ?? math.Random();

  /// Production-сервис вызова модели (gen-ru-v13, канон A8.4).
  final PayloadCardCaller caller;

  /// Журнал прогона: черновики принятых карточек и стадия.
  final DriftGenerationRunStore runStore;

  /// Стадия изображений (P8); `null` — без картинок.
  final ImageStage? imageStage;

  /// Часы прогона.
  final Clock clock;

  /// Сборщик плана P1/P2 (единая точка, что и у предпросмотра).
  final GenerationPlanBuilder planBuilder;

  /// Структурный валидатор A8.4 (стадии приёмки).
  final CardValidator validator;

  /// Контентные правила/пометки при переносе payload в `GeneratedCard`.
  final CardContentValidator contentValidator;

  /// Оценка вывода карточки для `max_tokens` запроса.
  final int outputTokensPerCard;

  /// Фабрика LLM-роутера пожеланий; `null` — сразу legacy-regex fallback.
  final IntentResolverFactory? intentResolverFor;

  /// Фабрика семантического критика P6; `null` — только детерминированные
  /// стадии.
  final CardCriticFactory? criticFor;

  /// Настройки критика. Production — без repair: `fix` возвращает слот.
  final CriticSettings criticSettings;

  /// Debug-диагностика (ADR-024): исход роутера и стоимость критика.
  final GenerationDiagnostics diagnostics;

  /// Видимый журнал диагностики (ADR-073): экран/файл, работает в release.
  final GenerationAuditLog? audit;

  /// Источник случайности перемешивания: в production новый `Random` на прогон,
  /// в тестах — фиксированный seed.
  final math.Random _random;

  /// Выполняет прогон для запроса.
  ///
  /// [runId] — уже открытый прогон (`generation_jobs`): открывает вызывающий
  /// слой, здесь пишутся стадия и черновики. [cancellation] проверяется до
  /// генерации и перед стадией изображений: между HTTP-запросами P4 отмену не
  /// проверяет (известное ограничение).
  Future<GenerationRunResult> run(
    GenerationRunRequest request, {
    required String runId,
    GenerationProgressCallback? onProgress,
    GenerationCancellation? cancellation,
  }) async {
    final DateTime startedAt = clock.now();
    // Прогон регистрируется идемпотентно: вызывающий слой уже открыл его, но
    // прямая проводка P-пути не должна падать на FK черновика.
    await runStore.openRun(
      runId: runId,
      stage: GenerationStage.planned,
      now: startedAt,
      provider: request.account.id,
      model: request.account.modelId,
      promptVersions: _promptVersions(),
    );
    try {
      _throwIfCancelled(cancellation);
      _audit(
        'run',
        'P-путь: документов=${request.documents.length}, '
            'вложений=${request.images.length}, '
            'пожелания="${redactedDiagnosticText(request.wishes ?? '', maxLength: 240)}"',
      );
      if (request.documents.isEmpty) {
        return await _runWithoutTextMaterial(
          request,
          runId: runId,
          onProgress: onProgress,
          cancellation: cancellation,
          startedAt: startedAt,
        );
      }
      return await _runMaterials(
        request,
        runId: runId,
        onProgress: onProgress,
        cancellation: cancellation,
        startedAt: startedAt,
      );
    } on GenerationException catch (error) {
      await _markFailedBestEffort(
        runId,
        cancelled: error.code == GenerationErrorCode.cancelled,
        errorCode: error.code,
      );
      rethrow;
    } on Object {
      await _markFailedBestEffort(runId, cancelled: false);
      rethrow;
    }
  }

  /// Прогон материала: P1/P2 → P4/P5/P6 → P8 → перемешивание → результат.
  Future<GenerationRunResult> _runMaterials(
    GenerationRunRequest request, {
    required String runId,
    required GenerationProgressCallback? onProgress,
    required GenerationCancellation? cancellation,
    required DateTime startedAt,
  }) async {
    final Stopwatch routerWatch = Stopwatch()..start();
    final _SelectedMaterial material = await _selectUnits(request);
    routerWatch.stop();
    final List<Unit> selectedUnits = material.units;
    if (selectedUnits.isEmpty) {
      throw const GenerationException(
        GenerationErrorCode.noMaterials,
        details: 'После выбора пожеланий не осталось смысловых единиц',
      );
    }
    final ModelCapabilities capabilities = resolveModelCapabilities(
      request.account,
    );
    // Число карточек: явный заказ → из пожеланий → по одной на выбранный юнит.
    int requested =
        request.requestedCards ??
        requestedCardCount(request.wishes) ??
        math.max(1, selectedUnits.length);
    if (requested < 1) requested = 1;

    final Stopwatch planWatch = Stopwatch()..start();
    // P1/P2: план строится тем же builder-ом, что и предпросмотр, но по
    // выбранным юнитам: повторного UnitBuilder и чтения всего документа нет.
    final GenerationPlan plan = planBuilder.build(
      documents: material.documents,
      units: SelectedUnits(units: selectedUnits),
      capabilities: capabilities,
      wishes: request.wishes,
      requestedCards: requested,
    );
    planWatch.stop();
    final SelectedUnits units = plan.units ?? SelectedUnits.empty;
    final int quotaCount = plan.quotas is QuotaPlan
        ? (plan.quotas as QuotaPlan).entries.length
        : 0;
    _audit(
      'plan',
      'GenerationPlanBuilder: юнитов=${units.units.length}, '
          'заказ=$requested, квот=$quotaCount',
    );
    if (units.isEmpty) {
      throw const GenerationException(
        GenerationErrorCode.noMaterials,
        details: 'В ограниченном материале нет смысловых единиц',
      );
    }
    final PlanResult quotaResult =
        plan.quotas ??
        planQuotas(units: units.units, requestedCards: requested);
    final QuotaPlan quotaPlan = switch (quotaResult) {
      QuotaPlan value => value,
      PlanInfeasible() => throw const GenerationException(
        GenerationErrorCode.noMaterials,
        details: 'В ограниченном материале нет пригодного текста',
      ),
    };
    final Map<String, Unit> unitsById = <String, Unit>{
      for (final Unit unit in units.units) unit.id: unit,
    };
    final Map<String, int> batchOfUnit = <String, int>{
      for (var index = 0; index < units.units.length; index++)
        units.units[index].id: index,
    };
    final List<UnitQuota> unitQuotas = <UnitQuota>[
      for (final GenerationQuota quota in quotaPlan.entries)
        if (quota.target > 0 && unitsById.containsKey(quota.unitId))
          UnitQuota(
            id: quota.unitId,
            quota: quota.target,
            capacityEstimate: capacityEstimateFor(unitsById[quota.unitId]!),
          ),
    ];
    if (unitQuotas.isEmpty) {
      throw const GenerationException(
        GenerationErrorCode.noMaterials,
        details: 'План квот пуст: нечего генерировать',
      );
    }
    final int planned = unitQuotas.fold<int>(
      0,
      (int sum, UnitQuota quota) => sum + quota.quota,
    );
    // P3: покрытие — только из юнитов P1 (единственный источник `<coverage>`).
    final GenerationQuotas quotas = GenerationQuotas(
      plannedCards: planned,
      units: unitQuotas,
      coverage: CoverageState.fromUnits(units.units),
    );

    final Map<String, String> unitTexts = <String, String>{
      for (final Unit unit in units.units) unit.id: unit.text,
    };
    final SourceProvenanceStage provenance = SourceProvenanceStage(
      unitTexts: unitTexts,
    );
    // P6: HTTP-критик создаётся на прогон через фабрику аккаунта.
    final CardCritic? criticClient = criticFor?.call(request.account);
    final CriticStage? critic = criticClient == null
        ? null
        : CriticStage(critic: criticClient, settings: criticSettings);
    final CardAcceptancePipeline pipeline = buildStandardAcceptancePipeline(
      validator: validator,
      extraStages: <CardAcceptanceStage>[provenance],
      batchStages: <CardBatchAcceptanceStage>[?critic],
    );
    final UnitCardsGenerator generator = UnitCardsGenerator(
      caller: caller,
      account: request.account,
      units: unitsById,
      wishes: request.wishes,
      attachments: request.images,
      outputTokensPerCard: outputTokensPerCard,
    );
    final GenerationRunCardSink sink = GenerationRunCardSink(
      store: runStore,
      runId: runId,
      clock: clock.now,
    );

    final List<GeneratedCard> accepted = <GeneratedCard>[];
    final GenerationRoundLoop loop = GenerationRoundLoop(
      quotas: quotas,
      generator: generator,
      pipeline: pipeline,
      unitTexts: unitTexts,
      critic: critic,
      // P4 → persistence: принятая карточка пишется в момент принятия.
      onAccepted: (String unitId, AcceptanceCard card) async {
        final Unit? unit = unitsById[unitId];
        final GeneratedCard generated = _cardFromPayload(
          card,
          unit: unit,
          unitId: unitId,
        );
        accepted.add(generated);
        await sink.save(generated, batchIndex: batchOfUnit[unitId] ?? 0);
        onProgress?.call(
          GenerationProgress(
            phase: GenerationProgressPhase.receiving,
            cards: List<GeneratedCard>.unmodifiable(accepted),
            requestedCards: quotas.plannedCards,
            imagesPending: imageStage != null,
          ),
        );
      },
    );
    final Stopwatch generationWatch = Stopwatch()..start();
    final GenerationRoundResult result = await loop.run();
    generationWatch.stop();
    diagnostics.criticRound(result);

    _throwIfCancelled(cancellation);
    final Stopwatch imagesWatch = Stopwatch()..start();
    // P8: изображения — после приёмки; сбой не отменяет карточки.
    final ImageStageOutcome? images = await _runImageStage(
      runId,
      accepted,
      request.account,
    );
    imagesWatch.stop();
    final List<GeneratedCard> finalCards = shuffleCards(
      images?.cards ?? accepted,
      _random,
    );
    if (images != null) await _updateDraftImages(finalCards, sink);

    _logTimings(
      router: routerWatch.elapsedMilliseconds,
      plan: planWatch.elapsedMilliseconds,
      generation: generationWatch.elapsedMilliseconds,
      critic: critic?.elapsed.inMilliseconds ?? 0,
      images: imagesWatch.elapsedMilliseconds,
    );
    final GenerationReport report = _reportOf(
      result: result,
      quotas: quotas,
      unitsById: unitsById,
      usage: generator.usage,
      producedCards: generator.returnedCards,
      producedByUnit: generator.returnedByUnit,
      finalCards: finalCards,
      crossUnitLeak: provenance.crossUnitLeak,
      images: images?.report,
      startedAt: startedAt,
    );
    await _saveJobMetricsBestEffort(
      runId: runId,
      report: report,
      files: _fileNames(request),
      chunkCount: quotas.units.length,
    );
    await _saveStageBestEffort(runId, report.stage);
    onProgress?.call(
      GenerationProgress(
        phase: GenerationProgressPhase.receiving,
        cards: finalCards,
        requestedCards: report.requested,
      ),
    );
    return _buildRunResult(
      runId: runId,
      report: report,
      cards: finalCards,
      result: result,
      chunkCount: quotas.units.length,
      crossUnitLeak: provenance.crossUnitLeak,
      excerptNotInUnitDropped: provenance.excerptNotInUnitDropped,
    );
  }

  /// Прогон без текстового материала: prompt-only (тема) и сканы (вложения).
  ///
  /// Проверок происхождения и критика здесь нет: цитату не с чем сверять.
  /// Это не «ослабление» приёмки — схема, структура и `answerInFront`
  /// продолжают работать.
  Future<GenerationRunResult> _runWithoutTextMaterial(
    GenerationRunRequest request, {
    required String runId,
    required GenerationProgressCallback? onProgress,
    required GenerationCancellation? cancellation,
    required DateTime startedAt,
  }) async {
    final String? wishes = request.wishes?.trim();
    final bool hasWishes = wishes != null && wishes.isNotEmpty;
    if (!hasWishes &&
        request.images.isEmpty &&
        request.documentImages.isEmpty) {
      throw const GenerationException(GenerationErrorCode.noMaterials);
    }
    _audit(
      'router',
      'без текста: роутер не нужен '
          '(тема=${hasWishes ? 'да' : 'нет'}, '
          'вложений=${request.images.length + request.documentImages.length})',
    );
    final ModelCapabilities capabilities = resolveModelCapabilities(
      request.account,
    );
    int requested =
        request.requestedCards ??
        requestedCardCount(request.wishes) ??
        math.max(1, budgetCardsPerRequestCap(capabilities));
    if (requested < 1) requested = 1;
    final Stopwatch planWatch = Stopwatch()..start();
    final GenerationQuotas quotas = GenerationQuotas(
      plannedCards: requested,
      units: <UnitQuota>[UnitQuota(id: kPromptOnlyUnitId, quota: requested)],
      coverage: CoverageState.empty(),
    );
    planWatch.stop();
    _audit(
      'plan',
      'без текста: план квоты заказ=$requested, '
          'вложений=${request.images.length + request.documentImages.length}',
    );

    final PromptOnlyCardsGenerator generator = PromptOnlyCardsGenerator(
      caller: caller,
      account: request.account,
      wishes: request.wishes,
      attachments: request.images,
      outputTokensPerCard: outputTokensPerCard,
    );
    final CardAcceptancePipeline pipeline = buildStandardAcceptancePipeline(
      validator: validator,
    );
    final GenerationRunCardSink sink = GenerationRunCardSink(
      store: runStore,
      runId: runId,
      clock: clock.now,
    );
    final List<GeneratedCard> accepted = <GeneratedCard>[];
    final GenerationRoundLoop loop = GenerationRoundLoop(
      quotas: quotas,
      generator: generator,
      pipeline: pipeline,
      unitTexts: const <String, String>{kPromptOnlyUnitId: ''},
      onAccepted: (String unitId, AcceptanceCard card) async {
        final GeneratedCard generated = _cardFromPayload(
          card,
          unit: null,
          unitId: unitId,
        );
        accepted.add(generated);
        await sink.save(generated, batchIndex: 0);
        onProgress?.call(
          GenerationProgress(
            phase: GenerationProgressPhase.receiving,
            cards: List<GeneratedCard>.unmodifiable(accepted),
            requestedCards: quotas.plannedCards,
            imagesPending: imageStage != null,
          ),
        );
      },
    );
    final Stopwatch generationWatch = Stopwatch()..start();
    final GenerationRoundResult result = await loop.run();
    generationWatch.stop();
    diagnostics.criticRound(result);

    _throwIfCancelled(cancellation);
    final Stopwatch imagesWatch = Stopwatch()..start();
    final ImageStageOutcome? images = await _runImageStage(
      runId,
      accepted,
      request.account,
    );
    imagesWatch.stop();
    final List<GeneratedCard> finalCards = shuffleCards(
      images?.cards ?? accepted,
      _random,
    );
    if (images != null) await _updateDraftImages(finalCards, sink);

    _logTimings(
      router: 0,
      plan: planWatch.elapsedMilliseconds,
      generation: generationWatch.elapsedMilliseconds,
      critic: 0,
      images: imagesWatch.elapsedMilliseconds,
    );
    final GenerationReport report = _reportOf(
      result: result,
      quotas: quotas,
      unitsById: const <String, Unit>{},
      usage: generator.usage,
      producedCards: generator.returnedCards,
      producedByUnit: generator.returnedByUnit,
      finalCards: finalCards,
      crossUnitLeak: 0,
      images: images?.report,
      startedAt: startedAt,
    );
    await _saveJobMetricsBestEffort(
      runId: runId,
      report: report,
      files: _fileNames(request),
      chunkCount: 1,
    );
    await _saveStageBestEffort(runId, report.stage);
    onProgress?.call(
      GenerationProgress(
        phase: GenerationProgressPhase.receiving,
        cards: finalCards,
        requestedCards: report.requested,
      ),
    );
    return _buildRunResult(
      runId: runId,
      report: report,
      cards: finalCards,
      result: result,
      chunkCount: 1,
    );
  }

  /// Записывает событие в видимый журнал (release-диагностика, ADR-073).
  void _audit(
    String stage,
    String message, {
    GenerationAuditLevel level = GenerationAuditLevel.info,
  }) {
    audit?.add(stage: stage, message: message, level: level);
  }

  /// Пишет тайминги этапов одной строкой на этап (журнал диагностики).
  void _logTimings({
    required int router,
    required int plan,
    required int generation,
    required int critic,
    required int images,
  }) {
    _audit('timing', 'ROUTER=$router ms');
    _audit('timing', 'PLAN=$plan ms');
    _audit('timing', 'GENERATION=$generation ms (сеть + приёмка)');
    _audit('timing', 'CRITIC=$critic ms');
    _audit('timing', 'IMAGES=$images ms');
  }

  /// Короткое описание исключения для журнала: код/детали/провайдер.
  String _describeError(Object error) {
    if (error is GenerationException) {
      final StringBuffer buffer = StringBuffer('code=${error.code.name}');
      if (error.details != null) buffer.write('; details=${error.details}');
      if (error.providerReason != null) {
        buffer.write('; provider=${error.providerReason}');
      }
      if (error.retryAfter != null) {
        buffer.write('; retryAfter=${error.retryAfter!.inSeconds}s');
      }
      return buffer.toString();
    }
    return '${error.runtimeType}: $error';
  }

  /// Версии промптов прогона: генерация и включённые вспомогательные шаги.
  Map<String, String> _promptVersions() {
    final Map<String, String> versions = <String, String>{
      'generating': caller.promptVersion,
    };
    if (intentResolverFor != null) {
      versions['resolving'] = intentRouterPromptVersion;
    }
    if (criticFor != null) {
      versions['critic'] = cardCriticPromptVersion;
    }
    return versions;
  }

  /// Выбирает материал прогона: LLM-роутер → legacy-regex fallback.
  ///
  /// Пустые пожелания не тратят запрос. Любая ошибка роутера (сеть, таймаут,
  /// невалидный ответ) уходит в старый `WishesScope`: приложение обязано
  /// работать без интернета. `ambiguous` — не fallback, а явный отказ: иначе
  /// «не понял» снова превратилось бы в генерацию по всему документу.
  Future<_SelectedMaterial> _selectUnits(GenerationRunRequest request) async {
    final List<Unit> allUnits = const UnitBuilder().build(request.documents);
    _audit('router', 'юнитов до выбора=${allUnits.length}');
    final String wishes = request.wishes?.trim() ?? '';
    if (wishes.isEmpty) {
      _audit(
        'router',
        'IntentResolver не вызывался: пожелания пустые; '
            'в план пойдут все юниты (${allUnits.length})',
      );
      return _SelectedMaterial(units: allUnits, documents: request.documents);
    }
    final IntentResolver? resolver = intentResolverFor?.call(request.account);
    if (resolver == null) {
      _audit(
        'router',
        'IntentResolver не вызывался: фабрика не подключена '
            '(тест/старая проводка); fallback на WishesScope',
        level: GenerationAuditLevel.warning,
      );
      return _legacyScope(request, allUnits);
    }
    _audit(
      'router',
      'IntentResolver вызван: юнитов=${allUnits.length}, '
          'пожелания="${redactedDiagnosticText(wishes, maxLength: 240)}"',
    );

    IntentResolution? resolution;
    final Stopwatch watch = Stopwatch()..start();
    try {
      resolution = await resolver.resolve(wishes: wishes, units: allUnits);
    } on AmbiguousWishesException {
      rethrow;
    } on Object catch (error) {
      watch.stop();
      _audit(
        'router',
        'IntentResolver упал через ${watch.elapsedMilliseconds} ms: '
            '${_describeError(error)}; fallback на WishesScope (regex)',
        level: GenerationAuditLevel.error,
      );
      return _legacyScope(request, allUnits);
    }
    watch.stop();
    _audit('router', 'ответ роутера за ${watch.elapsedMilliseconds} ms');

    switch (resolution.status) {
      case IntentResolutionStatus.all:
        _audit(
          'router',
          'ответ: status=all (ограничения нет), юнитов=${allUnits.length}; '
              'explanation="${resolution.explanation}"',
        );
        return _SelectedMaterial(units: allUnits, documents: request.documents);
      case IntentResolutionStatus.ambiguous:
        _audit(
          'router',
          'ответ: status=ambiguous, ids=0; генерация остановлена; '
              'explanation="${resolution.explanation}"',
          level: GenerationAuditLevel.warning,
        );
        throw AmbiguousWishesException(details: resolution.explanation);
      case IntentResolutionStatus.resolved:
        final Set<String> selectedIds = resolution.selectedUnitIds.toSet();
        final List<Unit> selected = <Unit>[
          for (final Unit unit in allUnits)
            if (selectedIds.contains(unit.id)) unit,
        ];
        if (selected.isEmpty) {
          _audit(
            'router',
            'ответ: status=resolved, но ни один из '
                '${selectedIds.length} id не найден среди ${allUnits.length} юнитов; '
                'генерация остановлена (не весь документ)',
            level: GenerationAuditLevel.error,
          );
          // Контракт роутера нарушен (модель выдумала id). Весь документ молча
          // не генерируем: просим пользователя уточнить.
          throw AmbiguousWishesException(
            details:
                'LLM-роутер вернул ${selectedIds.length} неизвестных id '
                '(юнитов в материале: ${allUnits.length})',
          );
        }
        _audit(
          'router',
          'ответ: status=resolved, ids=${resolution.selectedUnitIds.length}, '
              'найдено=${selected.length} из ${allUnits.length}, '
              'explanation="${resolution.explanation}"',
        );
        _audit(
          'router',
          'выбрано ${selected.length} из ${allUnits.length} юнитов; '
              'в GenerationPlanBuilder уйдёт ${selected.length}',
        );
        final List<ParsedDocument> documents =
            selected.length == allUnits.length
            ? request.documents
            : documentsFromUnits(
                units: selected,
                sourceDocuments: request.documents,
              );
        return _SelectedMaterial(units: selected, documents: documents);
    }
  }

  /// Старый regex-путь: только как fallback при недоступности роутера.
  _SelectedMaterial _legacyScope(
    GenerationRunRequest request,
    List<Unit> allUnits,
  ) {
    final ScopedDocuments scoped = scopeDocumentsForRun(request);
    if (request.documents.isNotEmpty &&
        scoped.scope.isActive &&
        !scoped.matched) {
      throw GenerationException(
        GenerationErrorCode.wishesScopeNotFound,
        details: 'wishes scope not found: ${scoped.scope.phrase ?? ''}',
        failureReason: GenerationFailureReason.scopeNotFound,
      );
    }
    if (!scoped.scope.isActive) {
      diagnostics.wishesScope(outcome: 'fallback: ограничения нет');
      _audit(
        'router',
        'fallback WishesScope: ограничение не активно; '
            'в план пойдут все юниты (${allUnits.length})',
        level: GenerationAuditLevel.warning,
      );
      return _SelectedMaterial(units: allUnits, documents: request.documents);
    }
    diagnostics.wishesScope(outcome: 'fallback: ${scoped.diagnosticsLabel()}');
    final List<Unit> scopedUnits = const UnitBuilder().build(scoped.documents);
    _audit(
      'router',
      'fallback WishesScope: ${scoped.diagnosticsLabel()}; '
          'юнитов после regex=${scopedUnits.length}',
      level: GenerationAuditLevel.warning,
    );
    return _SelectedMaterial(units: scopedUnits, documents: scoped.documents);
  }

  /// Карточка payload → доменная модель (нормализация, пометки качества).
  ///
  /// Схема уже проверена стадией приёмки; здесь применяются контентные правила
  /// A8.4 (пометки, а не отбрасывание). Пустой результат — противоречие
  /// конвейера: карточка прошла стадии, но не нормализуется — это ошибка, а не
  /// «тихо потерянная карточка».
  GeneratedCard _cardFromPayload(
    AcceptanceCard card, {
    required Unit? unit,
    required String unitId,
  }) {
    final CardValidationOutcome outcome = contentValidator
        .validateResponseWithRejects(<String, Object?>{
          'cards': <Object?>[card.payload],
        }, sourceText: unit?.text ?? '');
    if (outcome.cards.isEmpty) {
      throw StateError(
        'Карточка юнита $unitId прошла приёмку, но не нормализуется '
        'контентными правилами',
      );
    }
    return outcome.cards.single.copyWith(unitId: unitId);
  }

  /// Стадия изображений после приёмки: сбой не отменяет импорт.
  Future<ImageStageOutcome?> _runImageStage(
    String runId,
    List<GeneratedCard> cards,
    ProviderAccount account,
  ) async {
    final ImageStage? stage = imageStage;
    if (stage == null || cards.isEmpty) return null;
    try {
      return await stage.run(cards, runId: runId, account: account);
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

  /// Переписывает черновики принятых карточек с путями картинок.
  Future<void> _updateDraftImages(
    List<GeneratedCard> cards,
    CardImageSink sink,
  ) async {
    for (final GeneratedCard card in cards) {
      try {
        await sink.updateImages(card);
      } on Object {
        // Черновик остался без картинки — потеря иллюстрации, а не карточки.
      }
    }
  }

  /// Отчёт прогона из итога P4: «заказано/принято», причины, покрытие, расход.
  GenerationReport _reportOf({
    required GenerationRoundResult result,
    required GenerationQuotas quotas,
    required Map<String, Unit> unitsById,
    required TokenUsage? usage,
    required int producedCards,
    required Map<String, int> producedByUnit,
    required List<GeneratedCard> finalCards,
    required int crossUnitLeak,
    required ImageStageReport? images,
    required DateTime startedAt,
  }) {
    final ReplenishStopReason reason = _stopReasonOf(result, quotas);
    final GenerationStage stage = switch (reason) {
      ReplenishStopReason.complete => GenerationStage.ready,
      _ => GenerationStage.partial,
    };
    final int accepted = finalCards.length;
    final int remaining = quotas.plannedCards - accepted;
    final int invalid = result.rejectedByReason.values.fold<int>(
      0,
      (int sum, int value) => sum + value,
    );
    final Map<ShortfallKind, int> shortfall = remaining <= 0
        ? const <ShortfallKind, int>{}
        : <ShortfallKind, int>{
            if (invalid > 0)
              ShortfallKind.validationRejects: math.min(invalid, remaining),
            if (invalid < remaining)
              ShortfallKind.exhaustedMaterial: remaining - invalid,
          };
    return GenerationReport(
      requested: quotas.plannedCards,
      accepted: accepted,
      stage: stage,
      reason: reason,
      reasons: <String>[if (stage != GenerationStage.ready) reason.wireName],
      unitCoverage: <UnitCoverage>[
        for (final UnitQuota quota in quotas.units)
          UnitCoverage(
            unitId: quota.id,
            planned: quota.quota,
            accepted: result.acceptedByUnit[quota.id] ?? 0,
            produced: producedByUnit[quota.id] ?? 0,
            clean: result.acceptedByUnit[quota.id] ?? 0,
            sectionId: unitsById[quota.id]?.title,
          ),
      ],
      tokensByStage: <GenerationStage, TokenUsage>{
        GenerationStage.generating: usage ?? const TokenUsage(),
      },
      promptVersions: _promptVersions(),
      duration: clock.now().difference(startedAt),
      passes: result.rounds,
      requests: result.httpCalls,
      generated: producedCards + invalid,
      invalid: invalid,
      crossUnitLeak: crossUnitLeak,
      shortfallReasons: shortfall,
      criticRejected:
          result.rejectedByReason[CardReasonCode.criticRejected] ?? 0,
      criticUnreliable: result.criticUnreliable,
      imageStage: images,
    );
  }

  /// Результат раннера из отчёта и принятых карточек.
  GenerationRunResult _buildRunResult({
    required String runId,
    required GenerationReport report,
    required List<GeneratedCard> cards,
    required GenerationRoundResult result,
    required int chunkCount,
    int crossUnitLeak = 0,
    int excerptNotInUnitDropped = 0,
  }) {
    final CompletionVerdict verdict = CompletionVerdict.fromReport(report);
    final int tokensUsed = <int>[
      for (final TokenUsage usage in report.tokensByStage.values)
        ?usage.totalTokens,
    ].fold<int>(0, (int sum, int value) => sum + value);
    return GenerationRunResult(
      jobId: runId,
      status: verdict.jobStatus,
      cards: List<GeneratedCard>.unmodifiable(cards),
      failures: const <GenerationChunkFailure>[],
      tokensUsed: tokensUsed,
      estimatedTokens: 0,
      duplicatesRemoved: 0,
      chunkCount: chunkCount,
      cancelled: false,
      rejectedCards: result.rejectedByReason.values.fold<int>(
        0,
        (int sum, int value) => sum + value,
      ),
      shortfallCards: result.remaining,
      crossUnitLeak: crossUnitLeak,
      excerptNotInUnitDropped: excerptNotInUnitDropped,
      answerInFrontDropped:
          result.rejectedByReason[CardReasonCode.answerInFront] ?? 0,
      verdict: verdict,
      report: report,
    );
  }

  /// Причина остановки P4 в терминах отчёта.
  static ReplenishStopReason _stopReasonOf(
    GenerationRoundResult result,
    GenerationQuotas quotas,
  ) {
    if (result.accepted >= quotas.plannedCards) {
      return ReplenishStopReason.complete;
    }
    return switch (result.stopReason) {
      RoundStopReason.done => ReplenishStopReason.complete,
      RoundStopReason.exhaustedMaterial =>
        ReplenishStopReason.exhaustedMaterial,
      RoundStopReason.maxRounds => ReplenishStopReason.maxPasses,
      RoundStopReason.nothingToRequest => ReplenishStopReason.exhaustedMaterial,
    };
  }

  /// Немедленная отмена до/после прогона (между HTTP-запросами — ограничение).
  static void _throwIfCancelled(GenerationCancellation? cancellation) {
    if (cancellation?.isCancelled ?? false) {
      throw const GenerationException(
        GenerationErrorCode.cancelled,
        details: 'прогон отменён пользователем',
      );
    }
  }

  /// Стадия прогона best effort: недоступный журнал не отменяет карточки.
  Future<void> _saveStageBestEffort(String runId, GenerationStage stage) async {
    try {
      await runStore.saveStage(runId, stage, now: clock.now());
    } on Object catch (error) {
      _audit(
        'run',
        'не удалось записать стадию ${stage.wireName}: ${_describeError(error)}',
        level: GenerationAuditLevel.warning,
      );
    }
  }

  /// Сводные поля задания best effort (SPEC A5, совместимое представление).
  Future<void> _saveJobMetricsBestEffort({
    required String runId,
    required GenerationReport report,
    required List<String> files,
    required int chunkCount,
  }) async {
    try {
      await runStore.saveJobMetrics(
        runId,
        tokensUsed: _tokensOf(report),
        cardsCount: report.accepted,
        chunkCount: chunkCount,
        files: files,
        promptVersion: caller.promptVersion,
        now: clock.now(),
      );
    } on Object catch (error) {
      _audit(
        'run',
        'не удалось записать метрики задания: ${_describeError(error)}',
        level: GenerationAuditLevel.warning,
      );
    }
  }

  /// Имена файлов запуска для `generation_jobs.files_json` (без повторов).
  static List<String> _fileNames(GenerationRunRequest request) {
    final LinkedHashSet<String> names = LinkedHashSet<String>();
    for (final ParsedDocument document in request.documents) {
      if (document.fileName.trim().isNotEmpty) names.add(document.fileName);
    }
    for (final GenerationAttachment attachment in request.images) {
      if (attachment.fileName.trim().isNotEmpty) {
        names.add(attachment.fileName);
      }
    }
    return List<String>.unmodifiable(names);
  }

  /// Израсходованные токены из отчёта (неизвестное слагаемое — ноль).
  static int _tokensOf(GenerationReport report) => <int>[
    for (final TokenUsage usage in report.tokensByStage.values)
      ?usage.totalTokens,
  ].fold<int>(0, (int sum, int value) => sum + value);

  /// Помечает прогон сбойным/отменённым, не скрывая исходную ошибку.
  Future<void> _markFailedBestEffort(
    String runId, {
    required bool cancelled,
    GenerationErrorCode? errorCode,
  }) async {
    try {
      await runStore.saveStage(
        runId,
        cancelled ? GenerationStage.cancelled : GenerationStage.failed,
        now: clock.now(),
      );
      if (errorCode != null && !cancelled) {
        await runStore.saveJobError(runId, code: errorCode, now: clock.now());
      }
    } on Object {
      // Сбой журнала не должен подменять причину сбоя генерации.
    }
  }
}

/// Выбранный материал прогона: юниты и документы для оценки плана.
final class _SelectedMaterial {
  const _SelectedMaterial({required this.units, required this.documents});

  final List<Unit> units;
  final List<ParsedDocument> documents;
}
