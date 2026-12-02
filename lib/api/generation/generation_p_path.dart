/// Production-проводка P-пайплайна: план P1/P2 → цикл P4 → стадии P5 →
/// изображения P8 → черновики и импорт.
///
/// Заменяет для материалов старый путь v3 (`Understanding → Allocation →
/// Batches → Replenish`): материал больше не «понимается» моделью — смысловые
/// единицы P1 (`UnitBuilder`) и квоты P2 (`planQuotas`) строятся
/// детерминированно. Какие именно единицы попадут в план, решает LLM-роутер
/// (`IntentResolver`, ADR-072) с regex-fallback до плана: «50 карточек по
/// работе 5» больше не пропускает весь документ.
///
/// Что здесь есть:
/// 1. **P1/P2** — план `GenerationPlanBuilder` с `plan.units` и `plan.quotas`;
///    `<coverage>` — только `CoverageState.fromUnits(plan.units)` (не разделы
///    парсера и не старые чанки);
/// 2. **P4** — `GenerationRoundLoop` исполняет готовые квоты, тексты юнитов
///    `SelectedUnits` — единственный источник материала запроса;
/// 3. **P5** — `buildStandardAcceptancePipeline`: схема → структура →
///    `answerInFront` → происхождение (`SourceProvenanceStage`, цитата в
///    своём unit; `crossUnitLeak` — прямое доказательство утечки охвата);
/// 4. **P6** — `CriticStage` в том же конвейере (drop-only в production):
///    семантический отказ возвращает слот, добор берёт следующую карточку;
/// 5. **P8** — `ImageStage` после приёмки, до импорта; сбой стадии не отменяет
///    импорт (карточки без картинок);
/// 6. **Persistence** — принятая карточка пишется в черновик прогона **в
///    момент принятия** (`RoundAcceptedSink`), импорт — существующий
///    `importRunCards`.
///
/// Чего здесь нет (честно, а не заглушками): P7-снимок плана для «Продолжить»
/// (L269) и полный repair P6 (production работает drop-only, L271); отмена —
/// только до/после прогона, между HTTP-запросами P4 её не проверяет (как и
/// прежний v3-путь).
library;

import 'dart:math' as math;

import 'package:cardflow/api/generation/acceptance/card_validator_stages.dart';
import 'package:cardflow/api/generation/card_content_validator.dart';
import 'package:cardflow/api/generation/generation_audit.dart';
import 'package:cardflow/api/generation/generation_diagnostics.dart';
import 'package:cardflow/api/generation/generation_plan_builder.dart';
import 'package:cardflow/api/generation/generation_plan_entry.dart';
import 'package:cardflow/api/generation/payload_card_caller.dart';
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
import 'package:cardflow/domain/generation/generated_card.dart';
import 'package:cardflow/domain/generation/generation_card_limit.dart';
import 'package:cardflow/domain/generation/generation_error.dart';
import 'package:cardflow/domain/generation/generation_failure_reason.dart';
import 'package:cardflow/domain/generation/generation_plan.dart';
import 'package:cardflow/domain/generation/generation_report.dart';
import 'package:cardflow/domain/generation/generation_result.dart';
import 'package:cardflow/domain/generation/generation_run.dart';
import 'package:cardflow/domain/generation/generation_ledger.dart';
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
import 'package:cardflow/domain/generation/replenish_stage.dart';
import 'package:cardflow/domain/generation/wishes_scope.dart';
import 'package:cardflow/domain/text/parsed_document.dart';

/// Импорт черновиков прогона в колоду: `(runId, deckId, deckName) → сколько`.
typedef PRunCardsImport = Future<int> Function(
  String runId,
  String? deckId,
  String deckName,
);

/// Фабрика LLM-роутера под аккаунт прогона (ключ/провайдер — свои у аккаунта).
typedef IntentResolverFactory = IntentResolver Function(
  ProviderAccount account,
);

/// Фабрика HTTP-критика P6 под аккаунт прогона.
typedef CardCriticFactory = CardCritic Function(ProviderAccount account);

/// Исполнитель P-пайплайна для материалов.
class GenerationPPathRunner {
  /// Создаёт проводку; все зависимости — production-реализации слоёв.
  GenerationPPathRunner({
    required this.caller,
    required this.runStore,
    required this.importer,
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
  });

  /// Production-сервис вызова модели (gen-ru-v13, канон A8.4).
  final PayloadCardCaller caller;

  /// Журнал прогона: черновики принятых карточек.
  final DriftGenerationRunStore runStore;

  /// Импорт черновиков в колоду.
  final PRunCardsImport importer;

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
  ///
  /// Production-проводка (`app_providers`) передаёт `HttpIntentResolver`; тесты
  /// — детерминированный фейк или `null` для старого поведения.
  final IntentResolverFactory? intentResolverFor;

  /// Фабрика семантического критика P6; `null` — только детерминированные
  /// стадии (старое поведение/тесты).
  final CardCriticFactory? criticFor;

  /// Настройки критика. Production — без repair: `fix` возвращает слот, пока
  /// в генераторе нет протокола правки.
  final CriticSettings criticSettings;

  /// Debug-диагностика (ADR-024): исход роутера и стоимость критика.
  final GenerationDiagnostics diagnostics;

  /// Видимый журнал диагностики (ADR-073): экран/файл, работает в release.
  final GenerationAuditLog? audit;

  /// Выполняет прогон для материалов запроса.
  ///
  /// [runId] — уже открытый прогон (`generation_jobs`): открывает вызывающий
  /// слой (`GenerationV3PathRunner`), здесь пишутся стадия и черновики.
  Future<GenerationRunResult> run(
    GenerationRunRequest request, {
    required String runId,
    GenerationProgressCallback? onProgress,
  }) async {
    final DateTime startedAt = clock.now();
    // Прогон регистрируется идемпотентно: вызывающий слой (production-раннер)
    // уже открыл его, но прямая проводка P-пути не должна падать на FK черновика.
    final Map<String, String> promptVersions = _promptVersions();
    await runStore.openRun(
      runId: runId,
      stage: GenerationStage.planned,
      now: startedAt,
      provider: request.account.id,
      model: request.account.modelId,
      promptVersions: promptVersions,
    );
    // Выбор материала — до плана: LLM-роутер (или regex fallback) решает,
    // какие юниты увидят модель и квоты. Раньше здесь стоял только regex,
    // который понимал исключительно «только …» и пропускал весь документ на
    // «50 карточек по работе 5».
    _audit(
      'run',
      'P-проводка: документов=${request.documents.length}, '
          'пожелания="${redactedDiagnosticText(request.wishes ?? '', maxLength: 240)}"',
    );
    final _SelectedMaterial material = await _selectUnits(request);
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

    // P1/P2: план строится тем же builder-ом, что и предпросмотр, но по
    // выбранным юнитам: повторного UnitBuilder и чтения всего документа нет.
    final GenerationPlan plan = planBuilder.build(
      documents: material.documents,
      units: SelectedUnits(units: selectedUnits),
      capabilities: capabilities,
      wishes: request.wishes,
      requestedCards: requested,
    );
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
    // P6: HTTP-критик создаётся на прогон через фабрику аккаунта. Одна и та же
    // стадия передаётся в конвейер (решения) и в цикл (флаг enabled/force):
    // иначе batch-стадия либо не вызывается, либо игнорирует своё решение.
    final CardCritic? criticClient = criticFor?.call(request.account);
    final CriticStage? critic = criticClient == null
        ? null
        : CriticStage(critic: criticClient, settings: criticSettings);
    // P5: стандартный конвейер (схема → структура → answerInFront) + проверка
    // происхождения по тексту своего юнита; P6 — пакетная семантическая стадия.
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
      // P4 → persistence: принятое пишется в момент принятия, а не после цикла.
      onAccepted: (String unitId, AcceptanceCard card) async {
        final Unit? unit = unitsById[unitId];
        final GeneratedCard generated = _cardFromPayload(
          card,
          unit: unit,
          unitId: unitId,
        );
        accepted.add(generated);
        await sink.save(generated, batchIndex: batchOfUnit[unitId] ?? 0);
      },
    );
    final GenerationRoundResult result = await loop.run();
    diagnostics.criticRound(result);

    // P8: изображения — после приёмки, до импорта; сбой не отменяет импорт.
    final ImageStageOutcome? images = await _runImageStage(
      runId,
      accepted,
      request.account,
    );
    final List<GeneratedCard> finalCards = images?.cards ?? accepted;
    if (images != null) await _updateDraftImages(images.cards, sink);

    final GenerationReport report = _reportOf(
      result: result,
      quotas: quotas,
      unitsById: unitsById,
      generator: generator,
      finalCards: finalCards,
      provenance: provenance,
      images: images?.report,
      startedAt: startedAt,
    );
    await runStore.saveStage(runId, report.stage, now: clock.now());
    await importer(runId, request.targetDeckId, request.deckName);
    onProgress?.call(
      GenerationProgress(
        phase: GenerationProgressPhase.receiving,
        cards: finalCards,
      ),
    );
    final CompletionVerdict verdict = CompletionVerdict.fromReport(report);
    final int tokensUsed = <int>[
      for (final TokenUsage usage in report.tokensByStage.values)
        ?usage.totalTokens,
    ].fold<int>(0, (int sum, int value) => sum + value);
    return GenerationRunResult(
      jobId: runId,
      status: verdict.jobStatus,
      cards: List<GeneratedCard>.unmodifiable(finalCards),
      failures: const <GenerationChunkFailure>[],
      tokensUsed: tokensUsed,
      estimatedTokens: 0,
      duplicatesRemoved: 0,
      chunkCount: quotas.units.length,
      cancelled: false,
      rejectedCards: result.rejectedByReason.values.fold<int>(
        0,
        (int sum, int value) => sum + value,
      ),
      shortfallCards: result.remaining,
      crossUnitLeak: provenance.crossUnitLeak,
      excerptNotInUnitDropped: provenance.excerptNotInUnitDropped,
      answerInFrontDropped:
          result.rejectedByReason[CardReasonCode.answerInFront] ?? 0,
      verdict: verdict,
      report: report,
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
    if (criticFor != null) versions['critic'] = cardCriticPromptVersion;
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
    try {
      resolution = await resolver.resolve(wishes: wishes, units: allUnits);
    } on AmbiguousWishesException {
      rethrow;
    } on Object catch (error) {
      _audit(
        'router',
        'IntentResolver упал: ${_describeError(error)}; '
            'fallback на WishesScope (regex)',
        level: GenerationAuditLevel.error,
      );
      return _legacyScope(request, allUnits);
    }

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
    required UnitCardsGenerator generator,
    required List<GeneratedCard> finalCards,
    required SourceProvenanceStage provenance,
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
            produced: generator.returnedByUnit[quota.id] ?? 0,
            clean: result.acceptedByUnit[quota.id] ?? 0,
            sectionId: unitsById[quota.id]?.title,
          ),
      ],
      tokensByStage: <GenerationStage, TokenUsage>{
        GenerationStage.generating: generator.usage ?? const TokenUsage(),
      },
      promptVersions: _promptVersions(),
      duration: clock.now().difference(startedAt),
      passes: result.rounds,
      requests: result.httpCalls,
      generated: generator.returnedCards + invalid,
      invalid: invalid,
      crossUnitLeak: provenance.crossUnitLeak,
      shortfallReasons: shortfall,
      criticRejected:
          result.rejectedByReason[CardReasonCode.criticRejected] ?? 0,
      criticUnreliable: result.criticUnreliable,
      imageStage: images,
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
}

/// Выбранный материал прогона: юниты и документы для оценки плана.
final class _SelectedMaterial {
  const _SelectedMaterial({required this.units, required this.documents});

  final List<Unit> units;
  final List<ParsedDocument> documents;
}
