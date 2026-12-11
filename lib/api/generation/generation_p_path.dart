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
/// 1. **P1/P2** — юниты `SelectedUnits` (от роутера/пожеланий) и квоты
///    `GenerationPlanBuilder.buildQuotas` (ADR-093: без inventory и раскладки
///    партий); `<coverage>` — только `CoverageState.fromUnits(units.units)`;
/// 2. **P4** — `GenerationRoundLoop` исполняет готовые квоты, тексты юнитов
///    `SelectedUnits` — единственный источник материала запроса; запросы по
///    юнитам идут параллельно (см. `UnitCardsGenerator`);
/// 3. **P5** — `buildStandardAcceptancePipeline`: схема → структура →
///    `answerInFront` → происхождение (`SourceProvenanceStage`);
/// 4. **P6** — `CriticStage` (drop-only в production);
/// 5. **P8** — `ImageStage` после приёмки; сбой стадии не отменяет карточки;
/// 6. **Перемешивание** — принятые карточки перемешиваются случайным seed-ом
///    перед отчётом/предпросмотром; сохранение в колоду идёт из этого списка;
/// 7. **Тайминги** — ROUTER, PLAN, GENERATION, CRITIC, IMAGES в журнале;
/// 8. **P7** — план/покрытие/принятые карточки пишутся по ходу прогона
///    (`DriftGenerationPlanStore`), а `resume` продолжает сохранённый прогон
///    по снимку без парсинга документа и LLM-роутера (ADR-076).
///
/// Чего здесь нет (честно, а не заглушками): полный repair P6 (production
/// работает drop-only, L271) и возобновление prompt-only/сканов: тема и байты
/// вложений в схеме P7 не хранятся, поэтому план для них не открывается.
library;

import 'dart:collection';
import 'dart:math' as math;

import 'package:tezo/api/generation/acceptance/card_validator_stages.dart';
import 'package:tezo/api/generation/acceptance/content_type_gate_stage.dart';
import 'package:tezo/api/generation/acceptance/near_duplicate_stage.dart';
import 'package:tezo/api/generation/card_content_validator.dart';
import 'package:tezo/api/generation/generation_audit.dart';
import 'package:tezo/api/generation/generation_cancellation.dart';
import 'package:tezo/api/generation/generation_diagnostics.dart';
import 'package:tezo/api/generation/generation_images.dart';
import 'package:tezo/api/generation/generation_plan_builder.dart';
import 'package:tezo/api/generation/generation_plan_entry.dart';
import 'package:tezo/api/generation/http_concept_skeleton_caller.dart';
import 'package:tezo/api/generation/packed_unit_cards_generator.dart';
import 'package:tezo/api/generation/payload_card_caller.dart';
import 'package:tezo/api/generation/prompt_only_cards_generator.dart';
import 'package:tezo/api/generation/unit_cards_generator.dart';
import 'package:tezo/api/generation/validation/card_validator.dart';
import 'package:tezo/api/http/generation_http_client.dart';
import 'package:tezo/api/prompts/concept_skeleton_prompt.dart';
import 'package:tezo/api/prompts/critic_prompt.dart';
import 'package:tezo/api/prompts/intent_router_prompt.dart';
import 'package:tezo/core/intent/content_type_gate_audit.dart';
import 'package:tezo/core/intent/filter_mask.dart';
import 'package:tezo/core/intent/user_hard_constraints.dart';
import 'package:tezo/data/generation/drift_generation_plan_store.dart';
import 'package:tezo/data/generation/drift_generation_run_store.dart';
import 'package:tezo/domain/generation/acceptance/critic_stage.dart';
import 'package:tezo/domain/generation/acceptance/pipeline.dart';
import 'package:tezo/domain/generation/acceptance/provenance_stage.dart';
import 'package:tezo/domain/generation/acceptance/quota_contract.dart';
import 'package:tezo/domain/generation/acceptance/round_loop.dart';
import 'package:tezo/domain/generation/acceptance/round_progress.dart';
import 'package:tezo/domain/generation/acceptance/round_result.dart';
import 'package:tezo/domain/generation/acceptance/targeted_coverage_repair.dart';
import 'package:tezo/domain/generation/api_key_store.dart';
import 'package:tezo/domain/generation/completion_verdict.dart';
import 'package:tezo/domain/generation/coverage/coverage_state.dart';
import 'package:tezo/domain/generation/card_image_kind.dart';
import 'package:tezo/domain/generation/card_order.dart';
import 'package:tezo/domain/generation/deepseek_pricing.dart';
import 'package:tezo/domain/generation/document_image.dart';
import 'package:tezo/domain/generation/extraction/extraction_cards.dart';
import 'package:tezo/domain/generation/extraction/extraction_intent.dart';
import 'package:tezo/domain/generation/extraction/extraction_report.dart';
import 'package:tezo/domain/generation/extraction/qa_extractor.dart';
import 'package:tezo/domain/generation/generated_card.dart';
import 'package:tezo/domain/generation/generated_card_image.dart';
import 'package:tezo/domain/generation/generation_budget.dart';
import 'package:tezo/domain/generation/generation_attachment.dart';
import 'package:tezo/domain/generation/generation_card_limit.dart';
import 'package:tezo/domain/generation/generation_error.dart';
import 'package:tezo/domain/generation/generation_failure_reason.dart';
import 'package:tezo/domain/generation/generation_job.dart';
import 'package:tezo/domain/generation/generation_report.dart';
import 'package:tezo/domain/generation/generation_result.dart';
import 'package:tezo/domain/generation/generation_run.dart';
import 'package:tezo/domain/generation/images/image_stage.dart';
import 'package:tezo/domain/generation/images/image_stage_models.dart';
import 'package:tezo/domain/generation/intent_resolver.dart';
import 'package:tezo/domain/generation/model_capabilities.dart';
import 'package:tezo/domain/generation/persistence/generation_plan_snapshot.dart';
import 'package:tezo/domain/generation/persistence/plan_card_id.dart';
import 'package:tezo/domain/generation/plan/concept_skeleton.dart';
import 'package:tezo/domain/generation/plan/quota_planner.dart';
import 'package:tezo/domain/generation/plan/selected_units.dart';
import 'package:tezo/domain/generation/plan/unit.dart';
import 'package:tezo/domain/generation/plan/unit_builder.dart';
import 'package:tezo/domain/generation/plan/unit_document_images.dart';
import 'package:tezo/domain/generation/plan/unit_documents.dart';
import 'package:tezo/domain/generation/plan/unit_pack.dart';
import 'package:tezo/domain/generation/ports.dart';
import 'package:tezo/domain/generation/provider_account.dart';
import 'package:tezo/domain/generation/generation_ledger.dart';
import 'package:tezo/domain/generation/replenish_stage.dart';
import 'package:tezo/domain/generation/shortfall_reason.dart';
import 'package:tezo/domain/generation/source_anchor_text.dart';
import 'package:tezo/domain/generation/wishes_scope.dart';
import 'package:tezo/domain/text/parsed_document.dart';

/// id единственной квоты прогона без текстового материала.
const String kPromptOnlyUnitId = 'prompt-only';

/// Фабрика LLM-роутера под аккаунт прогона (ключ/провайдер — свои у аккаунта).
typedef IntentResolverFactory = IntentResolver Function(
  ProviderAccount account,
);

/// Фабрика HTTP-критика P6 под аккаунт прогона.
typedef CardCriticFactory = CardCritic Function(ProviderAccount account);

/// Материал/аккаунт, под которые создаётся генератор раундов.
///
/// Один тип для обычного прогона и resume: при возобновлении юниты собираются
/// из снимка плана, парсер/роутер не участвуют.
final class RoundGenerationScope {
  /// Создаёт описание материала.
  RoundGenerationScope({
    required Map<String, Unit> units,
    required this.account,
    this.wishes,
    this.attachments = const <GenerationAttachment>[],
    this.outputTokensPerCard = kRoundDefaultOutputTokensPerCard,
    this.promptOnly = false,
    this.rulesBlock,
    this.filterMask = FilterMask.empty,
    Map<String, List<DocumentImage>> unitDocumentImages =
        const <String, List<DocumentImage>>{},
    List<DocumentImage> documentImages = const <DocumentImage>[],
  }) : units = Map<String, Unit>.unmodifiable(units),
       unitDocumentImages = Map<String, List<DocumentImage>>.unmodifiable(
         <String, List<DocumentImage>>{
           for (final MapEntry<String, List<DocumentImage>> entry
               in unitDocumentImages.entries)
             entry.key: List<DocumentImage>.unmodifiable(entry.value),
         },
       ),
       documentImages = List<DocumentImage>.unmodifiable(documentImages);

  /// Юниты по id (материал запросов).
  final Map<String, Unit> units;

  /// Аккаунт провайдера.
  final ProviderAccount account;

  /// Пожелания пользователя.
  final String? wishes;

  /// Вложения запуска.
  final List<GenerationAttachment> attachments;

  /// Оценка вывода карточки.
  final int outputTokensPerCard;

  /// true — материал без текста (тема/скан, одна квота).
  final bool promptOnly;

  /// Блок жёстких правил UICE (`<rules>`) для промпта; `null` — без изменений.
  final String? rulesBlock;

  /// Маска фильтрации концептов (W4): скелет не выходит за широту пользователя.
  final FilterMask filterMask;

  /// Каталог изображений документа по юнитам (GH-04).
  ///
  /// Собственные изображения файла + связанные по смыслу изображения других
  /// файлов; байты не копируются, id назначает сервис при сборке запроса.
  final Map<String, List<DocumentImage>> unitDocumentImages;

  /// Изображения без текстового материала (prompt-only/сканы).
  final List<DocumentImage> documentImages;
}

/// Фабрика генератора раундов (тестовый шов production-проводки).
typedef RoundGeneratorFactory = GenerationRoundGenerator Function(
  RoundGenerationScope scope,
);

/// Лимиты каталога изображений документа на прогон (R-INJ, W1.3).
///
/// Дефолты — текущие константы ([kMaxDocumentImagesPerUnit] = 12,
/// [kMaxCrossDocumentImagesPerUnit] = 4); 0 отключает соответствующую часть
/// каталога. Лимит vision-частей ([kMaxVisionDocumentImages] = 8) живёт внутри
/// `CardGenerationService` и в R-INJ не открыт (вне allowlist).
final class GenerationImageLimits {
  /// Создаёт лимиты.
  const GenerationImageLimits({
    this.maxDocumentImagesPerUnit = kMaxDocumentImagesPerUnit,
    this.maxCrossDocumentImagesPerUnit = kMaxCrossDocumentImagesPerUnit,
  }) : assert(maxDocumentImagesPerUnit >= 0, 'Лимит не отрицателен'),
       assert(maxCrossDocumentImagesPerUnit >= 0, 'Лимит не отрицателен');

  /// Сколько изображений своего документа входит в каталог юнита.
  final int maxDocumentImagesPerUnit;

  /// Сколько изображений других документов входит в каталог юнита.
  final int maxCrossDocumentImagesPerUnit;
}

/// Исполнитель P-пайплайна (единственный production-путь генерации).
class GenerationPPathRunner {
  /// Создаёт проводку; все зависимости — production-реализации слоёв.
  GenerationPPathRunner({
    required this.caller,
    required this.runStore,
    this.planStore,
    this.generatorFactory,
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
    this.roundLimits,
    this.unitConcurrency,
    this.unitPacking,
    this.targetedCoverageRepair,
    this.conceptSkeleton,
    this.skeletonCaller,
    this.transport,
    this.apiKeyStore,
    this.acceptanceFilter,
    this.contentTypeGateAudit,
    this.imageLimits,
    math.Random? random,
  }) : _random = random ?? math.Random();

  /// Production-сервис вызова модели (gen-ru-v13, канон A8.4).
  final PayloadCardCaller caller;

  /// Журнал прогона: черновики принятых карточек и стадия.
  final DriftGenerationRunStore runStore;

  /// Персистентный план P7 (ADR-068/ADR-076); `null` — без персистентности
  /// (старые тесты проводки, prompt-only/сканы).
  final DriftGenerationPlanStore? planStore;

  /// Фабрика генератора раундов; `null` — production-генераторы по типу
  /// материала (`UnitCardsGenerator`/`PromptOnlyCardsGenerator`).
  final RoundGeneratorFactory? generatorFactory;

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

  /// Лимиты волн P4 (R-INJ, W1.3); `null` — текущие формулы цикла.
  final RoundLimits? roundLimits;

  /// Конкурентность запросов по юнитам; `null` — [kUnitGenerationConcurrency].
  final int? unitConcurrency;

  /// Лимиты упаковки юнитов в общий cards-вызов (S2-R2).
  ///
  /// A6: упаковка снята с прод-дефолта — по умолчанию `null` (старый
  /// [UnitCardsGenerator], baseline-запрос на юнит). Явный [UnitPackLimits]
  /// включает [PackedUnitCardsGenerator] как экспериментальный шов; байт-в-байт
  /// равенство одного юнита и тесты A6/S1 проверяются явным параметром.
  final UnitPackLimits? unitPacking;

  /// Двухфазный Targeted Coverage-Repair (сессия 4); `null` — выключен.
  ///
  /// Включает базу без reasoning и точечные микро-доборы с reasoning после
  /// приёмки. Дефолт `null` до прохождения A6; шов сохраняется, как R3-1.
  final TargetedCoverageRepairSettings? targetedCoverageRepair;

  /// Настройки скелета концептов (W4); `null` — W4 выключен (D-032).
  ///
  /// Включает один скелет-вызов на юнит (`concept-skeleton-v1`, **без
  /// reasoning** — D-035) и наливку карточек без рассуждения по подсказке
  /// `<skeleton>`.
  final ConceptSkeletonSettings? conceptSkeleton;

  /// Инъекция порта скелета (тесты/внешняя проводка); `null` — при включённом
  /// W4 раннер создаёт HTTP-вызыватель из [transport] и [apiKeyStore].
  final ConceptSkeletonCaller? skeletonCaller;

  /// Транспорт вспомогательных LLM-вызовов (скелет W4); `null` — только
  /// инъекция [skeletonCaller].
  final GenerationTransport? transport;

  /// Хранилище ключей для вспомогательных LLM-вызовов (скелет W4).
  final ApiKeyStore? apiKeyStore;

  /// Общий на прогон кэш скелетов по unitId (W4).
  ///
  /// Живёт в раннере, а не в генераторе: части квоты, волны добора и
  /// повторные генераторы одного прогона не повторяют скелет-вызов (он идёт
  /// без reasoning, D-035). Пустой скелет тоже кэшируется (fail-open
  /// вызывателя).
  final Map<String, ConceptSkeleton> _skeletonCache =
      <String, ConceptSkeleton>{};

  /// Выключатели стадий приёмки; `null` — все стадии включены (прод-дефолт).
  final AcceptanceStageFilter? acceptanceFilter;

  /// Приёмник аудита отказов гейта по типу содержимого (S6-P5.1); `null` —
  /// production-дефолт [NullContentTypeGateAuditSink] (запись никуда не идёт).
  final ContentTypeGateAuditSink? contentTypeGateAudit;

  /// Лимиты каталога изображений; `null` — текущие константы.
  final GenerationImageLimits? imageLimits;

  /// Источник случайности перемешивания: в production новый `Random` на прогон,
  /// в тестах — фиксированный seed.
  final math.Random _random;

  /// Выполняет прогон для запроса.
  ///
  /// [runId] — уже открытый прогон (`generation_jobs`): открывает вызывающий
  /// слой, здесь пишутся стадия и черновики. [cancellation] проверяется до
  /// старта, между запросами/юнитами P4 и перед стадией изображений.
  Future<GenerationRunResult> run(
    GenerationRunRequest request, {
    required String runId,
    GenerationProgressCallback? onProgress,
    GenerationCancellation? cancellation,
  }) async {
    final DateTime startedAt = clock.now();
    // W4: кэш скелетов — на прогон, а не на жизнь раннера. Раннер живёт в
    // singleton-провайдере, а unitId — хэш имени файла, заголовков и
    // порядкового номера, а не текста: без очистки подсказка прошлого прогона
    // могла бы попасть в материал нового файла с теми же заголовками.
    _skeletonCache.clear();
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
    String? planJobId;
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
        onPlanOpened: (String? jobId) => planJobId = jobId,
      );
    } on GenerationException catch (error) {
      await _handleRunFailure(
        runId,
        planJobId: planJobId,
        cancelled: error.code == GenerationErrorCode.cancelled,
        errorCode: error.code,
      );
      rethrow;
    } on Object {
      await _handleRunFailure(runId, planJobId: planJobId, cancelled: false);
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
    required void Function(String? jobId) onPlanOpened,
  }) async {
    // GH-03: просьба «извлеки вопросы и ответы дословно» — отдельный
    // детерминированный режим до роутера/плана/модели. Генерация «других»
    // вопросов вместо извлечения — подмена намерения пользователя.
    if (detectExtractionIntent(request.wishes) != null) {
      return _runExtraction(
        request,
        runId: runId,
        onProgress: onProgress,
        cancellation: cancellation,
        startedAt: startedAt,
      );
    }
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
    // Число карточек: явный заказ → из пожеланий → по одной на выбранный юнит.
    int requested =
        request.requestedCards ??
        requestedCardCount(request.wishes) ??
        math.max(1, selectedUnits.length);
    if (requested < 1) requested = 1;

    final Stopwatch planWatch = Stopwatch()..start();
    // P1/P2: P-путь не использует ни `<outline>`-инвентарь, ни раскладку
    // партий (`GenerationChunkPlanner`): материал уходит в `<materials>` из
    // `SelectedUnits`, а заказ делится квотами. Раньше здесь строился полный
    // `GenerationPlanBuilder.build`, чьи inventory/planner выбрасывались, —
    // чистая нагрузка на CPU (ADR-093). Результат квот идентичен.
    final SelectedUnits units = SelectedUnits(units: selectedUnits);
    final PlanResult quotaResult = planBuilder.buildQuotas(
      units: units,
      requestedCards: requested,
    );
    planWatch.stop();
    _audit('plan', 'квоты: юнитов=${units.units.length}, заказ=$requested');
    if (units.isEmpty) {
      throw const GenerationException(
        GenerationErrorCode.noMaterials,
        details: 'В ограниченном материале нет смысловых единиц',
      );
    }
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

    // P7 (ADR-076): план и покрытие регистрируются до первого запроса —
    // принятое пишется по ходу, а незавершённый прогон можно возобновить.
    final bool planOpened = await _openPlan(
      runId: runId,
      request: request,
      units: units,
      quotaPlan: quotaPlan,
      coverage: quotas.coverage,
      now: startedAt,
    );
    onPlanOpened(planOpened ? runId : null);

    final Map<String, String> unitTexts = <String, String>{
      for (final Unit unit in units.units) unit.id: unit.text,
    };
    // GH-04: изображения документов попадают в каталог `<images>` и Vision-части
    // запроса своего юнита. Источник — `request.documentImages` (все форматы,
    // не только сканы); при его отсутствии — изображения плана.
    final List<DocumentImage> documentImageCatalog =
        request.documentImages.isNotEmpty
        ? request.documentImages
        : <DocumentImage>[
            for (final ParsedDocument document in request.documents)
              ...document.images,
            for (final ParsedDocument document in material.documents)
              ...document.images,
          ];
    // GH-04/B2: секционные смещения должны быть из того буфера, в котором
    // построены юниты. Router-resolved сохраняет offsets исходных документов
    // (`request.documents`), а legacy-WishesScope пересобирает и документы, и
    // юниты — тогда offsets относятся к `material.documents`.
    final Map<String, ParsedDocument> documentsByFileName =
        <String, ParsedDocument>{
          if (material.documentsMatchUnitOffsets)
            for (final ParsedDocument document in material.documents)
              document.fileName: document
          else
            for (final ParsedDocument document in request.documents)
              document.fileName: document,
          for (final ParsedDocument document in material.documents)
            if (!material.documentsMatchUnitOffsets &&
                !request.documents.any(
                  (ParsedDocument original) =>
                      original.fileName == document.fileName,
                ))
              document.fileName: document,
          for (final ParsedDocument document in request.documents)
            if (material.documentsMatchUnitOffsets &&
                !material.documents.any(
                  (ParsedDocument scoped) =>
                      scoped.fileName == document.fileName,
                ))
              document.fileName: document,
        };
    final GenerationImageLimits catalogLimits =
        imageLimits ?? const GenerationImageLimits();
    final Map<String, List<DocumentImage>> unitImages =
        <String, List<DocumentImage>>{
          ...unitDocumentImages(
            units: units.units,
            images: documentImageCatalog,
            documents: documentsByFileName,
            maxPerUnit: catalogLimits.maxDocumentImagesPerUnit,
            maxCrossDocument: catalogLimits.maxCrossDocumentImagesPerUnit,
          ),
        };
    // GH-04/B3: отдельные JPG/PNG и страницы скана не имеют собственного юнита
    // (в смешанном прогоне текст из А, картинки из Б). Раньше они молча
    // отбрасывались фильтром вложений по имени файла; теперь входят в каталог
    // каждого юнита как изображения пользователя — модель выбирает нужные,
    // привязка идёт через `image_id`, а не по догадке.
    final Set<String> unitFileNames = <String>{
      for (final Unit unit in units.units) unit.fileName,
    };
    final List<DocumentImage> orphanImages = <DocumentImage>[
      for (final GenerationAttachment attachment in request.images)
        if (attachment.mediaType == AttachmentMediaType.jpeg ||
            attachment.mediaType == AttachmentMediaType.png)
          if (!unitFileNames.contains(attachment.fileName))
            DocumentImage(
              fileName: attachment.fileName,
              bytes: attachment.bytes,
              mediaType: attachment.mediaType,
              caption: attachment.fileName,
              context: 'Изображение, приложенное пользователем',
              page: attachment.pageNumber,
              order: 0,
            ),
    ];
    if (orphanImages.isNotEmpty) {
      for (final MapEntry<String, List<DocumentImage>> entry
          in unitImages.entries.toList()) {
        unitImages[entry.key] = List<DocumentImage>.unmodifiable(
          <DocumentImage>[
            ...entry.value,
            ...orphanImages,
          ].take(catalogLimits.maxDocumentImagesPerUnit),
        );
      }
    }
    // Id каталога назначает приложение в том же порядке, в каком их назначит
    // `CardGenerationService`: проверка `image_id` и привязка байтов к стороне
    // обязаны видеть ровно этот каталог (GH-04, C6/C7).
    final Map<String, List<DocumentImage>> unitCatalogs =
        <String, List<DocumentImage>>{
          for (final MapEntry<String, List<DocumentImage>> entry
              in unitImages.entries)
            entry.key: withCatalogIds(entry.value),
        };
    final SourceProvenanceStage provenance = SourceProvenanceStage(
      unitTexts: unitTexts,
    );
    // P6: HTTP-критик создаётся на прогон через фабрику аккаунта.
    final CardCritic? criticClient = criticFor?.call(request.account);
    final CriticStage? critic = criticClient == null
        ? null
        : CriticStage(critic: criticClient, settings: criticSettings);
    // R-INJ (W1.3): выключатели стадий; `null` — прод-конвейер без изменений.
    final AcceptanceStageFilter filter =
        acceptanceFilter ?? const AcceptanceStageFilter();
    // P1 (ADR-089): почти-дубли ловятся детерминированно и до критика —
    // отклонённая карточка не занимает слот, недостачу закрывает добор.
    final NearDuplicateCardStage? nearDuplicate = filter.nearDuplicateEnabled
        ? NearDuplicateCardStage(existingFronts: <String>[])
        : null;
    // S6-P5.1: жёсткие ограничения пользователя на тип содержимого («только
    // формулы», «без цифр», «только определения») проверяются по готовой
    // карточке до критика: отказ не тратит токены ревью и не занимает слот.
    // Без непустых allowed/forbidden стадия не создаётся — состав конвейера
    // байт-в-байт прежний.
    final UserHardConstraints contentConstraints =
        request.priorParsedIntent?.constraints ?? UserHardConstraints.none;
    final ContentTypeGateStage? contentTypeGate =
        contentConstraints.hasContentFilter
        ? ContentTypeGateStage(
            constraints: contentConstraints,
            runId: runId,
            audit: contentTypeGateAudit ?? const NullContentTypeGateAuditSink(),
          )
        : null;
    final CardAcceptancePipeline pipeline = buildStandardAcceptancePipeline(
      validator: validator,
      extraStages: <CardAcceptanceStage>[provenance, ?contentTypeGate],
      batchStages: <CardBatchAcceptanceStage>[?nearDuplicate, ?critic],
      filter: filter,
    );
    final GenerationRoundGenerator generator = _generatorFor(
      RoundGenerationScope(
        units: unitsById,
        account: request.account,
        wishes: request.wishes,
        attachments: request.images,
        outputTokensPerCard: outputTokensPerCard,
        unitDocumentImages: unitImages,
        rulesBlock: request.rulesBlock,
        filterMask: request.filterMask,
      ),
    );
    final GenerationRunCardSink sink = GenerationRunCardSink(
      store: runStore,
      runId: runId,
      clock: clock.now,
    );

    final List<GeneratedCard> accepted = <GeneratedCard>[];
    final Map<String, GeneratedCard> acceptedById = <String, GeneratedCard>{};
    final _PlanPersistence? persistence = planOpened
        ? _PlanPersistence(
            store: planStore!,
            runId: runId,
            clock: clock.now,
            acceptedById: acceptedById,
          )
        : null;
    final GenerationRoundLoop loop = GenerationRoundLoop(
      quotas: quotas,
      generator: generator,
      pipeline: pipeline,
      unitTexts: unitTexts,
      critic: critic,
      // P4 → persistence: принятая карточка пишется в момент принятия.
      onAccepted: (String unitId, AcceptanceCard card, String cardId) async {
        final GeneratedCard generated = _cardFromPayload(
          card,
          unit: unitsById[unitId],
          unitId: unitId,
          documentImages: unitCatalogs[unitId] ?? const <DocumentImage>[],
        );
        accepted.add(generated);
        acceptedById[cardId] = generated;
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
      onUnitProgress: persistence?.saveUnit,
      onCheckpoint: persistence?.saveCheckpoint,
      cardIdFactory: planOpened
          ? (String unitId, int attempt, int cardIndex) => planCardId(
              jobId: runId,
              unitId: unitId,
              partIndex: 0,
              attempt: attempt,
              cardIndex: cardIndex,
            )
          : null,
      isCancelled: () => cancellation?.isCancelled ?? false,
      roundLimits: roundLimits ?? const RoundLimits(),
      targetedCoverageRepair:
          (targetedCoverageRepair ?? const TargetedCoverageRepairSettings())
              .copyWith(filterMask: request.filterMask),
    );
    final Stopwatch generationWatch = Stopwatch()..start();
    final GenerationRoundResult result = await loop.run();
    generationWatch.stop();
    diagnostics.criticRound(result);
    if (result.coverageRepairRequests > 0) {
      _audit(
        'coverage_repair',
        'целей: ${result.coverageRepairTargets}, '
            'вызовов: ${result.coverageRepairRequests}, '
            'принято: ${result.coverageRepairAccepted}, '
            'отброшено: ${result.coverageRepairDropped}',
      );
    }
    if (critic != null) {
      _audit(
        'critic',
        'вне критика (детерминированные): ${result.criticSkipped}, '
            'вызовов критика: ${result.criticRequests}',
      );
    }
    final _GenerationStats stats = _GenerationStats.of(generator);
    _auditPacking(stats);
    if (planOpened) {
      await _saveRoundFinal(
        runId,
        result: result,
        loop: loop,
        planOpened: planOpened,
      );
    }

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
      usage: stats.usage,
      account: request.account,
      producedCards: stats.returnedCards,
      producedByUnit: stats.returnedByUnit,
      finalCards: finalCards,
      crossUnitLeak: provenance.crossUnitLeak,
      images: images?.report,
      startedAt: startedAt,
      requestedCards: requested,
      materialCapacity: quotaPlan.estimatedCapacity,
    );
    await _saveJobMetricsBestEffort(
      runId: runId,
      report: report,
      files: _fileNames(request),
      chunkCount: quotas.units.length,
    );
    await _saveStageBestEffort(runId, report.stage);
    // Завершённый прогон не должен висеть в «Продолжить» (P7.3).
    await _finishPlanBestEffort(runId, planOpened: planOpened);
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
      requestedCards: requested,
      achievableCards: planned,
    );
  }

  /// Дословное извлечение существующих вопросов и ответов (GH-03).
  ///
  /// Модель не вызывается: вопросы и ответы уже есть в документах. Порядок
  /// документа сохраняется (перемешивания нет), формулировки не нормализуются
  /// (`CardContentValidator` обойдён), provenance — вопрос как цитата.
  Future<GenerationRunResult> _runExtraction(
    GenerationRunRequest request, {
    required String runId,
    required GenerationProgressCallback? onProgress,
    required GenerationCancellation? cancellation,
    required DateTime startedAt,
  }) async {
    _throwIfCancelled(cancellation);
    final List<ParsedDocument> documents = <ParsedDocument>[
      for (final ParsedDocument document in request.documents)
        if (document.text.trim().isNotEmpty) document,
    ];
    if (documents.isEmpty) {
      throw const GenerationException(GenerationErrorCode.extractionNotFound);
    }
    final GenerationRunCardSink sink = GenerationRunCardSink(
      store: runStore,
      runId: runId,
      clock: clock.now,
    );
    final List<GeneratedCard> cards = <GeneratedCard>[];
    var unpairedQuestions = 0;
    var unpairedAnswers = 0;
    var sawPairs = false;
    // «Извлеки вопросы работы 5» — строгое ограничение: пары других работ не
    // попадают в результат (ADR-060/061). Без него extraction вернул бы весь
    // документ, что и было регрессией.
    final int? workScope = extractionWorkScope(request.wishes);
    for (var index = 0; index < documents.length; index++) {
      _throwIfCancelled(cancellation);
      final ParsedDocument document = documents[index];
      final QaExtraction extraction = extractQuestionAnswerPairs(document.text);
      unpairedQuestions += extraction.unpairedQuestions;
      unpairedAnswers += extraction.unpairedAnswers;
      final List<QaPair> scoped = workScope == null
          ? extraction.pairs
          : <QaPair>[
              for (final QaPair pair in extraction.pairs)
                if (pair.workNumber == workScope) pair,
            ];
      sawPairs = sawPairs || extraction.pairs.isNotEmpty;
      final QaExtraction scopedExtraction = QaExtraction(
        pairs: scoped,
        unpairedQuestions: extraction.unpairedQuestions,
        unpairedAnswers: extraction.unpairedAnswers,
        hasQuestionBlock: extraction.hasQuestionBlock,
        hasAnswerBlock: extraction.hasAnswerBlock,
      );
      final List<GeneratedCard> documentCards = extractionCardsOf(
        sourceFile: document.fileName,
        extraction: scopedExtraction,
      );
      for (final GeneratedCard card in documentCards) {
        cards.add(card);
        await sink.save(card, batchIndex: index);
      }
    }
    if (cards.isEmpty) {
      throw GenerationException(
        workScope != null && sawPairs
            ? GenerationErrorCode.wishesScopeNotFound
            : GenerationErrorCode.extractionNotFound,
      );
    }
    final GenerationReport report = GenerationReport(
      requested: cards.length,
      accepted: cards.length,
      stage: GenerationStage.ready,
      reason: ReplenishStopReason.complete,
      reasons: const <String>[],
      unitCoverage: const <UnitCoverage>[],
      tokensByStage: const <GenerationStage, TokenUsage>{},
      promptVersions: const <String, String>{'extraction': 'extraction-v1'},
      duration: clock.now().difference(startedAt),
      passes: 0,
      requests: 0,
      generated: cards.length,
      extraction: ExtractionReport(
        documents: documents.length,
        pairs: cards.length,
        unpairedQuestions: unpairedQuestions,
        unpairedAnswers: unpairedAnswers,
      ),
    );
    await _saveStageBestEffort(runId, GenerationStage.ready);
    final List<GeneratedCard> immutableCards = List<GeneratedCard>.unmodifiable(
      cards,
    );
    onProgress?.call(
      GenerationProgress(
        phase: GenerationProgressPhase.receiving,
        cards: immutableCards,
        requestedCards: immutableCards.length,
      ),
    );
    final CompletionVerdict verdict = CompletionVerdict.fromReport(report);
    return GenerationRunResult(
      jobId: runId,
      status: verdict.jobStatus,
      cards: immutableCards,
      failures: const <GenerationChunkFailure>[],
      tokensUsed: 0,
      estimatedTokens: 0,
      duplicatesRemoved: 0,
      chunkCount: documents.length,
      cancelled: false,
      requestedCardsOverride: immutableCards.length,
      achievableCardsOverride: immutableCards.length,
      verdict: verdict,
      report: report,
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
    if (detectExtractionIntent(request.wishes) != null) {
      // Дословное извлечение требует текста: сканы без текстового слоя дают
      // честную ошибку, а не выдуманные вопросы (GH-03).
      throw const GenerationException(GenerationErrorCode.extractionNotFound);
    }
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

    final GenerationRoundGenerator generator = _generatorFor(
      RoundGenerationScope(
        units: const <String, Unit>{},
        account: request.account,
        wishes: request.wishes,
        attachments: request.images,
        documentImages: request.documentImages,
        outputTokensPerCard: outputTokensPerCard,
        promptOnly: true,
        rulesBlock: request.rulesBlock,
        filterMask: request.filterMask,
      ),
    );
    // P1 (ADR-089): почти-дубли отклоняются и в prompt-only режиме: тема одна,
    // а повторы того же вопроса не должны попадать в колоду.
    final AcceptanceStageFilter filter =
        acceptanceFilter ?? const AcceptanceStageFilter();
    final NearDuplicateCardStage? nearDuplicate = filter.nearDuplicateEnabled
        ? NearDuplicateCardStage()
        : null;
    final CardAcceptancePipeline pipeline = buildStandardAcceptancePipeline(
      validator: validator,
      batchStages: <CardBatchAcceptanceStage>[?nearDuplicate],
      filter: filter,
    );
    final GenerationRunCardSink sink = GenerationRunCardSink(
      store: runStore,
      runId: runId,
      clock: clock.now,
    );
    final List<DocumentImage> promptOnlyCatalog = withCatalogIds(
      request.documentImages,
    );
    final List<GeneratedCard> accepted = <GeneratedCard>[];
    final GenerationRoundLoop loop = GenerationRoundLoop(
      quotas: quotas,
      generator: generator,
      pipeline: pipeline,
      unitTexts: const <String, String>{kPromptOnlyUnitId: ''},
      onAccepted: (String unitId, AcceptanceCard card, String cardId) async {
        final GeneratedCard generated = _cardFromPayload(
          card,
          unit: null,
          unitId: unitId,
          // Сканы/визуальные области: `image_id` модели обязан разрешиться
          // в байты и на prompt-only пути (GH-04, B1).
          documentImages: promptOnlyCatalog,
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
      isCancelled: () => cancellation?.isCancelled ?? false,
      roundLimits: roundLimits ?? const RoundLimits(),
    );
    final Stopwatch generationWatch = Stopwatch()..start();
    final GenerationRoundResult result = await loop.run();
    generationWatch.stop();
    diagnostics.criticRound(result);
    final _GenerationStats stats = _GenerationStats.of(generator);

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
      usage: stats.usage,
      account: request.account,
      producedCards: stats.returnedCards,
      producedByUnit: stats.returnedByUnit,
      finalCards: finalCards,
      crossUnitLeak: 0,
      images: images?.report,
      startedAt: startedAt,
      requestedCards: requested,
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
      requestedCards: requested,
      achievableCards: requested,
    );
  }

  /// Продолжает сохранённый прогон **без** парсинга документа и роутера
  /// (P7.3, ADR-076).
  ///
  /// Вход — только [GenerationPlanSnapshot] из `DriftGenerationPlanStore`:
  /// текст юнитов, квоты, покрытие и принятые карточки уже в БД. [request]
  /// нужен для аккаунта/пожеланий/колоды; документы могут быть пустыми.
  Future<GenerationRunResult> resume(
    GenerationRunRequest request, {
    required String runId,
    GenerationProgressCallback? onProgress,
    GenerationCancellation? cancellation,
  }) async {
    final DateTime startedAt = clock.now();
    final DriftGenerationPlanStore? store = planStore;
    if (store == null) {
      throw StateError('Возобновление требует DriftGenerationPlanStore (P7)');
    }
    final GenerationPlanSnapshot? snapshot = await store.loadSnapshot(runId);
    if (snapshot == null) {
      throw ArgumentError.value(runId, 'runId', 'Сохранённый прогон не найден');
    }
    if (snapshot.status == GenerationJobStatus.cancelled) {
      throw ArgumentError.value(
        runId,
        'runId',
        'Отменённый прогон не возобновляется: отмена — решение пользователя',
      );
    }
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
        'Возобновление P7: принято ${snapshot.acceptedCount} из '
            '${snapshot.plannedCards}, юнитов=${snapshot.units.length}; '
            'документ и роутер не вызываются',
      );
      return await _resumeFromSnapshot(
        request,
        runId: runId,
        snapshot: snapshot,
        onProgress: onProgress,
        cancellation: cancellation,
        startedAt: startedAt,
      );
    } on GenerationException catch (error) {
      await _handleRunFailure(
        runId,
        planJobId: runId,
        cancelled: error.code == GenerationErrorCode.cancelled,
        errorCode: error.code,
      );
      rethrow;
    } on Object {
      await _handleRunFailure(runId, planJobId: runId, cancelled: false);
      rethrow;
    }
  }

  /// Исполнение возобновлённого плана: снимок → P4 → P8 (только новые) → итог.
  Future<GenerationRunResult> _resumeFromSnapshot(
    GenerationRunRequest request, {
    required String runId,
    required GenerationPlanSnapshot snapshot,
    required GenerationProgressCallback? onProgress,
    required GenerationCancellation? cancellation,
    required DateTime startedAt,
  }) async {
    final bool promptOnly =
        snapshot.units.length == 1 &&
        snapshot.units.single.unitId == kPromptOnlyUnitId;
    final Map<String, Unit> unitsById = <String, Unit>{};
    final Map<String, ParsedDocument> resumeDocuments =
        <String, ParsedDocument>{
          for (final ParsedDocument document in request.documents)
            document.fileName: document,
        };
    // GH-04 resume: снимок не хранит offsets. Восстанавливаем диапазон по
    // точному тексту юнита; если текст не найден, каталог изображений НЕ
    // строим вовсе — иначе фиктивные 0..len притянули бы картинки чужого
    // раздела (лучше без картинки, чем неверная).
    bool resumeOffsetsExact = true;
    if (!promptOnly) {
      for (final PlanUnitState saved in snapshot.units) {
        if (saved.text.trim().isEmpty) {
          throw GenerationException(
            GenerationErrorCode.noMaterials,
            details: 'Снимок плана без текста юнита ${saved.unitId}',
          );
        }
        final ParsedDocument? source = resumeDocuments[saved.fileName];
        final int recovered = source?.text.indexOf(saved.text) ?? -1;
        if (recovered < 0) resumeOffsetsExact = false;
        unitsById[saved.unitId] = Unit(
          id: saved.unitId,
          fileId: saved.fileName,
          fileName: saved.fileName,
          headingPath: saved.headingPath,
          pageFrom: null,
          pageTo: null,
          charStart: recovered < 0 ? 0 : recovered,
          charEnd: recovered < 0
              ? saved.text.length
              : recovered + saved.text.length,
          tokenEstimate: 0,
          mass: 1,
          kind: UnitKind.theory,
          text: saved.text,
        );
      }
    }
    final Map<String, String> unitTexts = <String, String>{
      for (final PlanUnitState saved in snapshot.units)
        saved.unitId: promptOnly ? '' : saved.text,
    };
    // GH-04/M6: при resume новые карточки тоже должны получать изображения
    // документа. Снимок плана не хранит байты (L290), но запрос их несёт;
    // каталожные id назначаем тем же порядком, что и сервис.
    // Источник изображений resume: переданный каталог и/или сами документы
    // запроса (экран передаёт документы при «Продолжить»).
    final List<DocumentImage> resumeImages = <DocumentImage>[
      ...request.documentImages,
      for (final ParsedDocument document in request.documents)
        ...document.images,
    ];
    final GenerationImageLimits catalogLimits =
        imageLimits ?? const GenerationImageLimits();
    final Map<String, List<DocumentImage>> resumeUnitImages =
        resumeImages.isEmpty || !resumeOffsetsExact
        ? const <String, List<DocumentImage>>{}
        : unitDocumentImages(
            units: <Unit>[...unitsById.values],
            images: resumeImages,
            documents: resumeDocuments,
            maxPerUnit: catalogLimits.maxDocumentImagesPerUnit,
            maxCrossDocument: catalogLimits.maxCrossDocumentImagesPerUnit,
          );
    if (!resumeOffsetsExact && resumeImages.isNotEmpty) {
      _audit(
        'resume',
        'offsets юнитов не восстановлены по тексту: каталог изображений '
            'отключён, чтобы не привязать картинку чужого раздела',
        level: GenerationAuditLevel.warning,
      );
    }
    final Map<String, List<DocumentImage>> resumeCatalogs =
        <String, List<DocumentImage>>{
          for (final MapEntry<String, List<DocumentImage>> entry
              in resumeUnitImages.entries)
            entry.key: withCatalogIds(entry.value),
        };
    final List<UnitQuota> unitQuotas = <UnitQuota>[
      for (final PlanUnitState saved in snapshot.units)
        if (saved.quotaTarget > 0)
          UnitQuota(
            id: saved.unitId,
            quota: saved.quotaTarget,
            capacityEstimate: unitsById[saved.unitId] == null
                ? null
                : capacityEstimateFor(unitsById[saved.unitId]!),
          ),
    ];
    final GenerationQuotas quotas = GenerationQuotas(
      plannedCards: snapshot.plannedCards,
      units: unitQuotas,
      coverage: snapshot.coverage,
    );
    final SourceProvenanceStage? provenance = promptOnly
        ? null
        : SourceProvenanceStage(unitTexts: unitTexts);
    final CardCritic? criticClient = promptOnly
        ? null
        : criticFor?.call(request.account);
    final CriticStage? critic = criticClient == null
        ? null
        : CriticStage(critic: criticClient, settings: criticSettings);
    // P1 (ADR-089): почти-дубли. Индекс ниже дополняется восстановленными
    // карточками снимка: продолжение прогона не должно выдавать вопрос, который
    // уже принят до остановки.
    final AcceptanceStageFilter filter =
        acceptanceFilter ?? const AcceptanceStageFilter();
    final NearDuplicateCardStage? nearDuplicate = filter.nearDuplicateEnabled
        ? NearDuplicateCardStage()
        : null;
    final CardAcceptancePipeline pipeline = buildStandardAcceptancePipeline(
      validator: validator,
      extraStages: <CardAcceptanceStage>[?provenance],
      batchStages: <CardBatchAcceptanceStage>[?nearDuplicate, ?critic],
      filter: filter,
    );
    final GenerationRoundGenerator generator = _generatorFor(
      RoundGenerationScope(
        units: unitsById,
        account: request.account,
        wishes: promptOnly
            ? (request.wishes ?? snapshot.units.single.text)
            : request.wishes,
        attachments: request.images,
        unitDocumentImages: resumeUnitImages,
        documentImages: request.documentImages,
        outputTokensPerCard: outputTokensPerCard,
        promptOnly: promptOnly,
        rulesBlock: request.rulesBlock,
        filterMask: request.filterMask,
      ),
    );
    final GenerationRunCardSink sink = GenerationRunCardSink(
      store: runStore,
      runId: runId,
      clock: clock.now,
    );
    final List<GeneratedCard> accepted = <GeneratedCard>[
      for (final PlanAcceptedCard saved in snapshot.acceptedCards)
        _restoredCard(saved, unit: unitsById[saved.unitId]),
    ];
    final int restored = accepted.length;
    for (final GeneratedCard card in accepted) {
      nearDuplicate?.remember(card.front);
    }
    // Восстановленные карточки видны сразу: «Продолжить (N из M)» не должно
    // обнулять счётчик до первой новой карточки.
    onProgress?.call(
      GenerationProgress(
        phase: GenerationProgressPhase.receiving,
        cards: List<GeneratedCard>.unmodifiable(accepted),
        requestedCards: quotas.plannedCards,
        imagesPending: imageStage != null,
      ),
    );
    final Map<String, GeneratedCard> acceptedById = <String, GeneratedCard>{};
    final _PlanPersistence persistence = _PlanPersistence(
      store: planStore!,
      runId: runId,
      clock: clock.now,
      acceptedById: acceptedById,
    );
    final Stopwatch generationWatch = Stopwatch()..start();
    final GenerationRoundLoop loop = GenerationRoundLoop.fromSnapshot(
      snapshot: snapshot,
      generator: generator,
      pipeline: pipeline,
      critic: critic,
      unitTexts: unitTexts,
      onAccepted: (String unitId, AcceptanceCard card, String cardId) async {
        // Восстановленные карточки снимок хранит без байтов (L290), но новые
        // карточки resume получают изображения из текущего запроса.
        final GeneratedCard generated = _cardFromPayload(
          card,
          unit: unitsById[unitId],
          unitId: unitId,
          documentImages: resumeCatalogs[unitId] ?? const <DocumentImage>[],
        );
        accepted.add(generated);
        acceptedById[cardId] = generated;
        final int batchIndex = snapshot.units.indexWhere(
          (PlanUnitState unit) => unit.unitId == unitId,
        );
        await sink.save(generated, batchIndex: batchIndex < 0 ? 0 : batchIndex);
        onProgress?.call(
          GenerationProgress(
            phase: GenerationProgressPhase.receiving,
            cards: List<GeneratedCard>.unmodifiable(accepted),
            requestedCards: quotas.plannedCards,
            imagesPending: imageStage != null,
          ),
        );
      },
      onUnitProgress: persistence.saveUnit,
      onCheckpoint: persistence.saveCheckpoint,
      cardIdFactory: (String unitId, int attempt, int cardIndex) => planCardId(
        jobId: runId,
        unitId: unitId,
        partIndex: 0,
        attempt: attempt,
        cardIndex: cardIndex,
      ),
      isCancelled: () => cancellation?.isCancelled ?? false,
      roundLimits: roundLimits ?? const RoundLimits(),
    );
    final GenerationRoundResult result = await loop.resume(snapshot);
    generationWatch.stop();
    diagnostics.criticRound(result);
    if (critic != null) {
      _audit(
        'critic',
        'вне критика (детерминированные): ${result.criticSkipped}, '
            'вызовов критика: ${result.criticRequests}',
      );
    }
    final _GenerationStats stats = _GenerationStats.of(generator);
    _auditPacking(stats);
    await _saveRoundFinal(runId, result: result, loop: loop, planOpened: true);

    _throwIfCancelled(cancellation);
    final List<GeneratedCard> newlyAccepted = accepted.sublist(restored);
    final Stopwatch imagesWatch = Stopwatch()..start();
    ImageStageOutcome? images;
    if (newlyAccepted.isNotEmpty) {
      images = await _runImageStage(runId, newlyAccepted, request.account);
    }
    imagesWatch.stop();
    final List<GeneratedCard> newFinal = images?.cards ?? newlyAccepted;
    if (images != null) await _updateDraftImages(newFinal, sink);
    final List<GeneratedCard> finalCards = shuffleCards(<GeneratedCard>[
      ...accepted.sublist(0, restored),
      ...newFinal,
    ], _random);

    _logTimings(
      router: 0,
      plan: 0,
      generation: generationWatch.elapsedMilliseconds,
      critic: critic?.elapsed.inMilliseconds ?? 0,
      images: imagesWatch.elapsedMilliseconds,
    );
    final GenerationReport report = _reportOf(
      result: result,
      quotas: quotas,
      unitsById: unitsById,
      usage: stats.usage,
      account: request.account,
      producedCards: stats.returnedCards,
      producedByUnit: stats.returnedByUnit,
      finalCards: finalCards,
      crossUnitLeak: provenance?.crossUnitLeak ?? 0,
      images: images?.report,
      startedAt: startedAt,
      requestedCards: quotas.plannedCards,
    );
    await _saveJobMetricsBestEffort(
      runId: runId,
      report: report,
      files: _fileNamesFromSnapshot(snapshot),
      chunkCount: quotas.units.length,
    );
    await _saveStageBestEffort(runId, report.stage);
    await _finishPlanBestEffort(runId, planOpened: true);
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
      crossUnitLeak: provenance?.crossUnitLeak ?? 0,
      excerptNotInUnitDropped: provenance?.excerptNotInUnitDropped ?? 0,
      requestedCards: quotas.plannedCards,
      achievableCards: quotas.plannedCards,
    );
  }

  /// Генератор раундов по типу материала (тестовый шов — фабрика).
  GenerationRoundGenerator _generatorFor(RoundGenerationScope scope) {
    final RoundGeneratorFactory? factory = generatorFactory;
    if (factory != null) return factory(scope);
    if (scope.promptOnly) {
      return PromptOnlyCardsGenerator(
        caller: caller,
        account: scope.account,
        wishes: scope.wishes,
        attachments: scope.attachments,
        documentImages: scope.documentImages,
        outputTokensPerCard: scope.outputTokensPerCard,
      );
    }
    final UnitPackLimits? packing = unitPacking;
    final bool twoPhase = targetedCoverageRepair?.enabled ?? false;
    final ConceptSkeletonCaller? skeleton = _skeletonCallerFor(scope);
    if (packing != null && !twoPhase && conceptSkeleton == null) {
      // S2-R2: явно включённая упаковка — юниты одного документа уходят одним
      // cards-вызовом; по умолчанию (A6) `unitPacking == null` и работает
      // прежний [UnitCardsGenerator] (baseline, запрос на юнит). W4 и упаковка
      // не совмещаются: упакованный вызов не несёт скелет юнита.
      return PackedUnitCardsGenerator(
        caller: caller,
        account: scope.account,
        units: scope.units,
        wishes: scope.wishes,
        attachments: scope.attachments,
        documentImagesByUnit: scope.unitDocumentImages,
        outputTokensPerCard: scope.outputTokensPerCard,
        concurrency: unitConcurrency ?? kUnitGenerationConcurrency,
        limits: packing,
      );
    }
    return UnitCardsGenerator(
      caller: caller,
      account: scope.account,
      units: scope.units,
      wishes: scope.wishes,
      attachments: scope.attachments,
      documentImagesByUnit: scope.unitDocumentImages,
      outputTokensPerCard: scope.outputTokensPerCard,
      concurrency: unitConcurrency ?? kUnitGenerationConcurrency,
      baseReasoning: targetedCoverageRepair?.baseReasoning,
      hybridReasoning: targetedCoverageRepair?.hybridReasoning ?? false,
      includeAlreadyCreated:
          targetedCoverageRepair?.includeAlreadyCreated ?? false,
      rulesBlock: scope.rulesBlock,
      skeletonCaller: skeleton,
      skeletonSettings: conceptSkeleton,
      skeletonCache: _skeletonCache,
      skeletonMask: scope.filterMask,
    );
  }

  /// Порт скелета концептов прогона (W4).
  ///
  /// Явная инъекция имеет приоритет (тесты/своя проводка); иначе при
  /// включённом W4 строится production-вызыватель `concept-skeleton-v1` тем же
  /// транспортом и ключом аккаунта. Нет ни инъекции, ни транспорта — `null`:
  /// генерация продолжается без подсказки.
  ConceptSkeletonCaller? _skeletonCallerFor(RoundGenerationScope scope) {
    final ConceptSkeletonCaller? injected = skeletonCaller;
    if (injected != null) return injected;
    if (conceptSkeleton == null) return null;
    final GenerationTransport? requestTransport = transport;
    final ApiKeyStore? keyStore = apiKeyStore;
    if (requestTransport == null || keyStore == null) return null;
    return HttpConceptSkeletonCaller(
      transport: requestTransport,
      apiKeyStore: keyStore,
      account: scope.account,
      audit: audit,
    );
  }

  /// Регистрирует план и покрытие P7 до первого запроса.
  Future<bool> _openPlan({
    required String runId,
    required GenerationRunRequest request,
    required SelectedUnits units,
    required QuotaPlan quotaPlan,
    required CoverageState coverage,
    required DateTime now,
  }) async {
    final DriftGenerationPlanStore? store = planStore;
    if (store == null) return false;
    await store.openPlan(
      jobId: runId,
      units: units,
      quotas: quotaPlan,
      coverage: coverage,
      now: now,
      provider: request.account.id,
      model: request.account.modelId,
    );
    return true;
  }

  /// Финальные статусы P7. Best effort: карточки/предпросмотр важнее метаданных.
  Future<void> _saveRoundFinal(
    String runId, {
    required GenerationRoundResult result,
    required GenerationRoundLoop loop,
    required bool planOpened,
  }) async {
    if (!planOpened) return;
    try {
      await planStore!.saveRound(
        jobId: runId,
        result: result,
        updates: loop.planUnitUpdates,
        now: clock.now(),
      );
    } on Object catch (error) {
      _audit(
        'run',
        'не удалось сохранить итог раунда P7: ${_describeError(error)}',
        level: GenerationAuditLevel.warning,
      );
    }
  }

  /// Закрывает прогон, чтобы он не висел в «Продолжить».
  Future<void> _finishPlanBestEffort(
    String runId, {
    required bool planOpened,
  }) async {
    if (!planOpened) return;
    try {
      await planStore!.markFinished(jobId: runId);
    } on Object catch (error) {
      _audit(
        'run',
        'не удалось закрыть план P7: ${_describeError(error)}',
        level: GenerationAuditLevel.warning,
      );
    }
  }

  /// Ошибка прогона: отмена закрывает план, а падение оставляет его
  /// возобновляемым (`running`), если остались незакрытые юниты.
  ///
  /// Терминальный план (`done/partial/error/cancelled`) не перезаписывается:
  /// поздняя отмена/ошибка после финального `saveRound` не должна превращать
  /// завершённый прогон в отменённый или сбойный.
  Future<void> _handleRunFailure(
    String runId, {
    required String? planJobId,
    required bool cancelled,
    GenerationErrorCode? errorCode,
  }) async {
    if (planJobId != null) {
      final GenerationPlanSnapshot? snapshot = await _loadSnapshotMuted(
        planJobId,
      );
      if (snapshot != null && snapshot.status != GenerationJobStatus.running) {
        _audit(
          'run',
          'План P7 уже закрыт (${snapshot.status.wireName}): статус задания '
              'не перезаписывается ошибкой/отменой',
          level: GenerationAuditLevel.warning,
        );
        return;
      }
      if (cancelled) {
        try {
          await planStore!.markCancelled(jobId: planJobId);
        } on Object {
          // Отмена не маскирует исходную ошибку; статус мог уже закрыться.
        }
        await _markFailedBestEffort(
          runId,
          cancelled: true,
          errorCode: errorCode,
        );
        return;
      }
      if (snapshot != null && snapshot.isResumable) {
        _audit(
          'run',
          'Сбой оставляет прогон возобновляемым: job=$planJobId остаётся '
              'running (ошибка: ${errorCode?.name ?? 'неизвестна'})',
          level: GenerationAuditLevel.warning,
        );
        return;
      }
    }
    await _markFailedBestEffort(
      runId,
      cancelled: cancelled,
      errorCode: errorCode,
    );
  }

  /// Снимок плана без исключения: диагностика сбоя не должна падать.
  Future<GenerationPlanSnapshot?> _loadSnapshotMuted(String jobId) async {
    try {
      return await planStore!.loadSnapshot(jobId);
    } on Object {
      return null;
    }
  }

  /// Имена файлов снимка для `generation_jobs.files_json` после resume.
  static List<String> _fileNamesFromSnapshot(GenerationPlanSnapshot snapshot) {
    final LinkedHashSet<String> names = LinkedHashSet<String>();
    for (final PlanUnitState unit in snapshot.units) {
      if (unit.fileName.trim().isNotEmpty) names.add(unit.fileName);
    }
    return List<String>.unmodifiable(names);
  }

  /// Записывает событие в видимый журнал (release-диагностика, ADR-073).
  void _audit(
    String stage,
    String message, {
    GenerationAuditLevel level = GenerationAuditLevel.info,
  }) {
    audit?.add(stage: stage, message: message, level: level);
  }

  /// Строка журнала о качестве упаковки юнитов (S2-R2): паки и отказы
  /// маршрутизации видны в прогоне, а не только в счётчиках стенда.
  void _auditPacking(_GenerationStats stats) {
    if (stats.packs == 0 && stats.unroutedCards == 0 && !stats.packUnsafe) {
      return;
    }
    _audit(
      'generation',
      'упаковка юнитов: packs=${stats.packs}, '
          'unrouted=${stats.unroutedCards}, '
          'orderViolations=${stats.orderViolations}, '
          'overQuotaDropped=${stats.overQuotaDropped}, '
          'packUnsafe=${stats.packUnsafe}',
      level: stats.packUnsafe
          ? GenerationAuditLevel.warning
          : GenerationAuditLevel.info,
    );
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
    if (conceptSkeleton != null) {
      // W4: версия скелета в журнале прогона только при включённом рычаге.
      versions['skeleton'] = conceptSkeletonPromptVersion;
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
    return _SelectedMaterial(
      units: scopedUnits,
      documents: scoped.documents,
      documentsMatchUnitOffsets: true,
    );
  }

  /// Карточка payload → доменная модель (нормализация, пометки качества).
  ///
  /// Схема уже проверена стадией приёмки; здесь применяются контентные правила
  /// A8.4 (пометки, а не отбрасывание). Пустой результат — противоречие
  /// конвейера: карточка прошла стадии, но не нормализуется — это ошибка, а не
  /// «тихо потерянная карточка».
  ///
  /// [unit] — юнит, для которого запрошена карточка: его текст проверяет
  /// `source_excerpt` (SPEC A8.4), а заголовок даёт раздел источника. Якорь
  /// «Почему?» (`sourceAnchorText`) заполняется только из проверенной цитаты
  /// этого юнита; `null` (prompt-only/скан) — якоря нет, выдуманный текст не
  /// подставляется.
  GeneratedCard _cardFromPayload(
    AcceptanceCard card, {
    required Unit? unit,
    required String unitId,
    List<DocumentImage> documentImages = const <DocumentImage>[],
  }) {
    final List<DocumentImage> catalog = withCatalogIds(documentImages);
    final Set<String> catalogIds = <String>{
      for (final DocumentImage image in catalog) image.id,
    };
    final CardValidationOutcome outcome = contentValidator
        .validateResponseWithRejects(
          <String, Object?>{
            'cards': <Object?>[card.payload],
          },
          sourceText: unit?.text ?? '',
          imageIds: catalogIds,
        );
    if (outcome.cards.isEmpty) {
      throw StateError(
        'Карточка юнита $unitId прошла приёмку, но не нормализуется '
        'контентными правилами',
      );
    }
    final GeneratedCard validated = _withDocumentImages(
      outcome.cards.single.copyWith(unitId: unitId),
      catalog,
    );
    if (unit == null) return validated;
    return withVerifiedSourceAnchor(validated, unit);
  }

  /// Привязывает байты изображений документа к сторонам карточки (GH-04).
  ///
  /// Модель возвращает `image_id` из каталога `<images>`; сервис проверяет id,
  /// но байты живут только в `DocumentImage`. Без этого шага карточка
  /// сохранялась бы с id и без иллюстрации (C7): импорт пишет только
  /// `GeneratedCardImage.bytes`.
  GeneratedCard _withDocumentImages(
    GeneratedCard card,
    List<DocumentImage> catalog,
  ) {
    if (catalog.isEmpty) return card;
    if (card.questionImageIds.isEmpty && card.answerImageIds.isEmpty) {
      return card;
    }
    final Map<String, DocumentImage> byId = <String, DocumentImage>{
      for (final DocumentImage image in catalog) image.id: image,
    };
    List<GeneratedCardImage> resolve(List<String> ids) {
      return <GeneratedCardImage>[
        for (final String id in ids)
          if (byId[id] != null) _documentImageOf(byId[id]!),
      ];
    }

    final List<GeneratedCardImage> question = resolve(card.questionImageIds);
    final List<GeneratedCardImage> answer = resolve(card.answerImageIds);
    if (question.isEmpty && answer.isEmpty) return card;
    return card.copyWith(questionImages: question, answerImages: answer);
  }

  /// Изображение документа в терминах карточки (файл — не внешний поиск).
  GeneratedCardImage _documentImageOf(DocumentImage image) {
    final String description =
        (image.caption ?? image.context ?? image.fileName).trim();
    return GeneratedCardImage(
      bytes: image.bytes,
      mediaType: image.mediaType,
      query: description.isEmpty ? image.fileName : description,
      kind: GeneratedCardImageKind.diagram,
      provider: 'file',
      attribution: image.caption?.trim().isEmpty ?? true
          ? null
          : image.caption!.trim(),
      localPath: null,
    );
  }

  /// Восстанавливает якорь «Почему?» у карточки из сохранённого черновика.
  ///
  /// В JSON черновика пишется проверенная цитата (`source_excerpt`), но не
  /// представление предпросмотра: после перезапуска якорь детерминированно
  /// выводится из сохранённой цитаты и текста юнита плана (P7). Поэтому старые
  /// черновики без поля якоря открываются с доступной «Почему?», а не теряют её.
  GeneratedCard _restoredCard(PlanAcceptedCard saved, {required Unit? unit}) {
    final GeneratedCard card = saved.card;
    if (unit == null) return card;
    return withVerifiedSourceAnchor(card, unit);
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
    required ProviderAccount account,
    required int producedCards,
    required Map<String, int> producedByUnit,
    required List<GeneratedCard> finalCards,
    required int crossUnitLeak,
    required ImageStageReport? images,
    required DateTime startedAt,
    int? requestedCards,
    int? materialCapacity,
  }) {
    final ReplenishStopReason reason = _stopReasonOf(result, quotas);
    final GenerationStage stage = switch (reason) {
      ReplenishStopReason.complete => GenerationStage.ready,
      _ => GenerationStage.partial,
    };
    final int accepted = finalCards.length;
    final int requested = requestedCards ?? quotas.plannedCards;
    final int remaining = requested - accepted;
    final int invalid = result.rejectedByReason.values.fold<int>(
      0,
      (int sum, int value) => sum + value,
    );
    // S2-DoD-4: реальная цена прогона в ¥, cache-hit и токены — из того же
    // расхода, что уже несёт отчёт. Тариф — на момент старта прогона: у
    // отчёта нет отметок времени отдельных запросов, а прогон через границу
    // окна — редкий случай (ограничение зафиксировано в doc-комментарии).
    final Map<GenerationStage, TokenUsage> tokensByStage =
        <GenerationStage, TokenUsage>{
          GenerationStage.generating: usage ?? const TokenUsage(),
        };
    final DeepSeekPriceTable? prices = deepSeekPriceTableFor(account);
    // Счётчики токенов — факт расхода, он есть и у чужих провайдеров; цена —
    // только когда для модели подтверждён прайс DeepSeek. Поэтому свод
    // считается всегда (дефолтный прайс-лист используется лишь как носитель
    // формулы), а `costCny` берётся только при известном прайсе.
    final DeepSeekCostEstimate totals = estimateCostCny(
      tokensByStage.values,
      tariff: const DeepSeekPricing().tariffAt(startedAt),
      prices: prices ?? kDeepSeekFlashPriceTable,
    );
    // GH-02: причина недобора — по фактической остановке цикла. Прежний код
    // безусловно писал `exhaustedMaterial` для остатка, выдавая остановку
    // предохранителем волн за исчерпание материала.
    final Map<ShortfallKind, int> shortfall = _shortfallOf(
      stop: result.stopReason,
      remaining: remaining,
      invalid: invalid,
      truncatedChunks: result.truncatedChunks,
      duplicatesReported:
          (result.modelShortfallReasons[ShortfallReason.duplicates] ?? 0) > 0,
    );
    return GenerationReport(
      requested: requested,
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
      tokensByStage: tokensByStage,
      costCny: prices == null ? null : totals.costCny,
      promptTokens: totals.promptTokens,
      cacheHitTokens: totals.cacheHitTokens,
      cacheMissTokens: totals.cacheMissTokens,
      promptVersions: _promptVersions(),
      duration: clock.now().difference(startedAt),
      passes: result.rounds,
      requests: result.httpCalls,
      generated: producedCards + invalid,
      invalid: invalid,
      crossUnitLeak: crossUnitLeak,
      shortfallReasons: shortfall,
      materialCapacity: materialCapacity,
      criticRejected:
          result.rejectedByReason[CardReasonCode.criticRejected] ?? 0,
      criticUnreliable: result.criticUnreliable,
      criticSkipped: result.criticSkipped,
      coverageRepairTargets: result.coverageRepairTargets,
      coverageRepairRequests: result.coverageRepairRequests,
      coverageRepairAccepted: result.coverageRepairAccepted,
      coverageRepairDropped: result.coverageRepairDropped,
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
    int? requestedCards,
    int? achievableCards,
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
      // P1 (ADR-089): отклонённые почти-дубли и служебные вопросы считаются
      // по машинным причинам приёмки, а не остаются нулями.
      duplicatesRemoved:
          result.rejectedByReason[CardReasonCode.nearDuplicate] ?? 0,
      triviaDropped:
          result.rejectedByReason[CardReasonCode.organizationalTrivia] ?? 0,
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
      requestedCardsOverride: requestedCards,
      achievableCardsOverride: achievableCards,
      truncatedChunks: result.truncatedChunks,
      salvagedCards: result.salvagedCards,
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
      RoundStopReason.noProgress =>
        result.rejectedByReason.isEmpty
            ? ReplenishStopReason.providerError
            : ReplenishStopReason.validationRejects,
      RoundStopReason.nothingToRequest => ReplenishStopReason.exhaustedMaterial,
    };
  }

  /// Классы недобора с числами (GH-02).
  ///
  /// Отказы приёмки называются отдельно; остаток получает причину фактической
  /// остановки цикла (`rounds_exhausted`/`truncated`/`exhausted_material`),
  /// а не безусловное «материал исчерпан».
  static Map<ShortfallKind, int> _shortfallOf({
    required RoundStopReason stop,
    required int remaining,
    required int invalid,
    required int truncatedChunks,
    required bool duplicatesReported,
  }) {
    if (remaining <= 0) return const <ShortfallKind, int>{};
    final int rejected = math.min(invalid, remaining);
    final int rest = remaining - rejected;
    ShortfallKind restKind = switch (stop) {
      RoundStopReason.maxRounds => ShortfallKind.roundsExhausted,
      RoundStopReason.noProgress => ShortfallKind.noProgress,
      RoundStopReason.exhaustedMaterial => ShortfallKind.exhaustedMaterial,
      RoundStopReason.nothingToRequest => ShortfallKind.exhaustedMaterial,
      RoundStopReason.done => ShortfallKind.validationRejects,
    };
    // Глобальные счётчики не перекрывают причину остановки: если материал
    // реально исчерпан, это exhaustedMaterial; truncated/duplicates уточняют
    // только noProgress.
    if (restKind == ShortfallKind.noProgress) {
      if (truncatedChunks > 0) {
        restKind = ShortfallKind.truncated;
      } else if (duplicatesReported) {
        restKind = ShortfallKind.duplicates;
      }
    }
    return <ShortfallKind, int>{
      if (rejected > 0) ShortfallKind.validationRejects: rejected,
      if (rest > 0) restKind: rest,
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

/// Адаптер прогресса P4 → `DriftGenerationPlanStore` (P7.3, ADR-076).
///
/// Карточки ищутся по стабильному id, который цикл отдал в `onAccepted`:
/// сохранять второй раз payload нельзя — контентные правила уже применены.
final class _PlanPersistence {
  _PlanPersistence({
    required this.store,
    required this.runId,
    required this.clock,
    required this.acceptedById,
  });

  final DriftGenerationPlanStore store;
  final String runId;
  final DateTime Function() clock;
  final Map<String, GeneratedCard> acceptedById;

  Future<void> saveUnit(UnitRoundProgress progress) async {
    final List<GeneratedCard> cards = <GeneratedCard>[
      for (final String cardId in progress.cardIds)
        acceptedById[cardId] ??
            (throw StateError(
              'Карточка плана $cardId не была принята через onAccepted',
            )),
    ];
    await store.saveAccepted(
      jobId: runId,
      unitId: progress.unitId,
      partIndex: progress.partIndex,
      attempt: progress.attempt,
      cards: cards,
      coverageUpdates: progress.coverageUpdates,
      rejections: progress.rejections,
      now: clock(),
    );
  }

  Future<void> saveCheckpoint(RoundCheckpoint checkpoint) {
    return store.saveRoundCheckpoint(
      jobId: runId,
      checkpoint: checkpoint,
      now: clock(),
    );
  }
}

/// Счётчики production-генератора для отчёта (фабрика может их не иметь).
final class _GenerationStats {
  const _GenerationStats({
    this.usage,
    this.returnedCards = 0,
    this.returnedByUnit = const <String, int>{},
    this.packs = 0,
    this.unroutedCards = 0,
    this.orderViolations = 0,
    this.overQuotaDropped = 0,
    this.packUnsafe = false,
  });

  factory _GenerationStats.of(GenerationRoundGenerator generator) {
    if (generator is UnitCardsGenerator) {
      return _GenerationStats(
        usage: generator.usage,
        returnedCards: generator.returnedCards,
        returnedByUnit: generator.returnedByUnit,
      );
    }
    if (generator is PromptOnlyCardsGenerator) {
      return _GenerationStats(
        usage: generator.usage,
        returnedCards: generator.returnedCards,
        returnedByUnit: generator.returnedByUnit,
      );
    }
    if (generator is PackedUnitCardsGenerator) {
      return _GenerationStats(
        usage: generator.usage,
        returnedCards: generator.returnedCards,
        returnedByUnit: generator.returnedByUnit,
        packs: generator.packs,
        unroutedCards: generator.unroutedCards,
        orderViolations: generator.orderViolations,
        overQuotaDropped: generator.overQuotaDropped,
        packUnsafe: generator.packUnsafe,
      );
    }
    return const _GenerationStats();
  }

  final TokenUsage? usage;
  final int returnedCards;
  final Map<String, int> returnedByUnit;

  /// Сколько паков (2+ юнита) ушло одним cards-вызовом (S2-R2).
  final int packs;

  /// Карточки паков без подтверждённой цитаты своего юнита.
  final int unroutedCards;

  /// Случаи «модель вернулась к предыдущему блоку».
  final int orderViolations;

  /// Карточки сверх квоты юнита (отсечены циклом по слоту).
  final int overQuotaDropped;

  /// Предохранитель упаковки сработал (остаток — по одному юниту).
  final bool packUnsafe;
}

/// Выбранный материал прогона: юниты и документы для оценки плана.
final class _SelectedMaterial {
  const _SelectedMaterial({
    required this.units,
    required this.documents,
    this.documentsMatchUnitOffsets = false,
  });

  final List<Unit> units;
  final List<ParsedDocument> documents;

  /// true — юниты построены из [documents] и их `charStart/charEnd` относятся
  /// к тем же буферам (legacy `WishesScope`). false — юниты сохранили offsets
  /// исходных документов, а [documents] могли быть пересобраны (router).
  final bool documentsMatchUnitOffsets;
}
