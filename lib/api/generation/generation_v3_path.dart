/// Production-проводка пути v3: `GenerationRunRequest` → тонкий фасад
/// (TASK «Срез 11», часть 3, п. 8–10).
///
/// Класс собирает **существующие** реализации портов, ничего не переписывая:
/// - Understanding — [UnderstandingService] с HTTP-вызовом
///   [HttpKnowledgeMapCaller] (адаптеры + транспорт + `RetryPolicy`) и кэшем
///   карт на БД (`DriftKnowledgeMapCache`, срез 8);
/// - Generation — [AdapterCardsBatchPort] поверх тех же адаптеров;
/// - Replenish — [ReplenishStage] с часами и политикой этапа;
/// - Persistence — `GenerationRunCardSink` (журнал запуска, срез 8) и импорт
///   черновиков в колоду `importRunCards`.
///
/// На вход раннера приходит тот же `GenerationRunRequest`, что у legacy-пути:
/// материалы превращаются в `Document` (`ContentModelBuilder`) — несколько
/// файлов становятся одним документом с разделами всех файлов (границы
/// сдвинуты), тема без файлов идёт prompt-only. На выходе —
/// `GenerationRunResult` с [GenerationReport]: предпросмотр берёт «принято N из
/// M», причины недобора, покрытие единиц и расход токенов из отчёта, а не из
/// счётчиков экрана (п. 9).
///
/// Ограничения пути (осознанные, не маскируются): отмена проверяется **между**
/// запросами (`CancellationSignal` не пробрасывается в `LlmPort` среза 5);
/// байты изображений карточек в черновик не пишутся (L220); несколько файлов
/// теряют `source_file` карточки (имя колоды и разделы сохраняются).
library;

import 'package:cardflow/api/generation/card_content_validator.dart';
import 'package:cardflow/api/generation/cards_batch_engine.dart';
import 'package:cardflow/api/generation/cards_batch_port.dart';
import 'package:cardflow/api/generation/card_generation_service.dart';
import 'package:cardflow/api/generation/content_model.dart';
import 'package:cardflow/api/generation/content_model_builder.dart';
import 'package:cardflow/api/generation/generation_audit.dart';
import 'package:cardflow/api/generation/generation_cancellation.dart';
import 'package:cardflow/api/generation/generation_diagnostics.dart';
import 'package:cardflow/api/generation/generation_p_path.dart';
import 'package:cardflow/api/generation/generation_plan_builder.dart';
import 'package:cardflow/api/generation/generation_plan_entry.dart';
import 'package:cardflow/api/generation/generation_v3_facade.dart';
import 'package:cardflow/api/generation/http_knowledge_map_caller.dart';
import 'package:cardflow/api/generation/understanding_service.dart';
import 'package:cardflow/api/generation/unit_cards_generator.dart';
import 'package:cardflow/api/generation/validation/card_validator.dart';
import 'package:cardflow/api/http/generation_http_client.dart';
import 'package:cardflow/api/prompts/cards_prompt.dart';
import 'package:cardflow/api/prompts/understanding_prompt.dart';
import 'package:cardflow/api/providers/generation_adapters.dart';
import 'package:cardflow/data/generation/drift_generation_run_store.dart';
import 'package:cardflow/data/generation/drift_knowledge_map_cache.dart';
import 'package:cardflow/domain/generation/allocation.dart';
import 'package:cardflow/domain/generation/api_key_store.dart';
import 'package:cardflow/domain/generation/acceptance/critic_stage.dart';
import 'package:cardflow/domain/generation/completion_verdict.dart';
import 'package:cardflow/domain/generation/generation_card_limit.dart';
import 'package:cardflow/domain/generation/generation_report.dart';
import 'package:cardflow/domain/generation/dedup_mark.dart';
import 'package:cardflow/domain/generation/generation_result.dart';
import 'package:cardflow/domain/generation/generation_run.dart';
import 'package:cardflow/domain/generation/images/image_stage.dart';
import 'package:cardflow/domain/generation/model_profile.dart';
import 'package:cardflow/domain/generation/ports.dart';
import 'package:cardflow/domain/generation/provider_account.dart';
import 'package:cardflow/domain/generation/replenish_stage.dart';
import 'package:cardflow/domain/generation/schema_compat_profile.dart';
import 'package:cardflow/domain/text/parsed_document.dart';

/// Импорт черновиков прогона в колоду: `(runId, deckId, deckName) → сколько`.
typedef RunCardsImport = Future<int> Function(
  String runId,
  String? deckId,
  String deckName,
);

/// Путь v3 для production-раннера (`GenerationV3Path`).
class GenerationV3PathRunner {
  /// Создаёт проводку; все зависимости — существующие реализации слоёв.
  GenerationV3PathRunner({
    required this.apiKeyStore,
    required this.transport,
    required this.runStore,
    required this.knowledgeMapCache,
    required this.importer,
    this.clock = const SystemClock(),
    this.contentBuilder = const ContentModelBuilder(),
    this.replenishPolicy = const ReplenishPolicy(),
    this.mapOutputTokens = kDefaultMapOutputTokens,
    this.outputTokensPerCard = kDefaultOutputTokensPerCard,
    this.deckCards,
    this.imageStage,
    this.caller,
    this.pPlanBuilder = const GenerationPlanBuilder(),
    this.pValidator = const CardValidator(),
    this.pContentValidator = const CardContentValidator(),
    this.pOutputTokensPerCard = kRoundDefaultOutputTokensPerCard,
    this.intentResolverFor,
    this.criticFor,
    this.criticSettings = const CriticSettings(repairEnabled: false),
    this.diagnostics = const GenerationDiagnostics(),
    this.audit,
    this.promptVersions = const <String, String>{
      'understanding': understandingPromptVersion,
      'generating': cardsPromptVersion,
      'replenishing': cardsPromptVersion,
    },
  });

  /// Ключи провайдеров (значение в логи не попадает).
  final ApiKeyStore apiKeyStore;

  /// HTTP-транспорт генерации (таймауты, отмена, redaction).
  final GenerationTransport transport;

  /// Журнал прогона на БД (`generation_jobs` + черновики, срез 8).
  final DriftGenerationRunStore runStore;

  /// Кэш карты знаний на БД: повторный материал не платит за Understanding.
  final DriftKnowledgeMapCache knowledgeMapCache;

  /// Импорт черновиков прогона в колоду.
  final RunCardsImport importer;

  /// Часы прогона.
  final Clock clock;

  /// Сборщик `ContentModel` из `ParsedDocument`.
  final ContentModelBuilder contentBuilder;

  /// Политика добора (проходы, попытки на слот, предохранители).
  final ReplenishPolicy replenishPolicy;

  /// Лимит вывода Understanding (`max_tokens`); по нему же делятся обрывы.
  final int mapOutputTokens;

  /// Оценка вывода карточки при упаковке батчей.
  final int outputTokensPerCard;

  /// Карточки целевой колоды для этапа Dedup (срез 13): пара «уже в колоде»
  /// ловится до импорта. `null` — сверка идёт только внутри прогона.
  final DeckCardsLoader? deckCards;

  /// Стадия изображений (P8): после приёмки, до импорта.
  final ImageStage? imageStage;

  /// Production-сервис вызова модели; `null` — собрать из транспорта и ключей
  /// (та же конфигурация, что у `cardGenerationServiceProvider`).
  final CardGenerationService? caller;

  /// Сборщик плана P1/P2 (единая точка с предпросмотром).
  final GenerationPlanBuilder pPlanBuilder;

  /// Структурный валидатор приёмки P4.
  final CardValidator pValidator;

  /// Контентные пометки при переносе payload → `GeneratedCard`.
  final CardContentValidator pContentValidator;

  /// Оценка вывода карточки для `max_tokens` запроса P4.
  final int pOutputTokensPerCard;

  /// Фабрика LLM-роутера пожеланий (production — `HttpIntentResolver`).
  final IntentResolverFactory? intentResolverFor;

  /// Фабрика семантического критика P6 (production — `HttpCardCritic`).
  final CardCriticFactory? criticFor;

  /// Настройки критика P6; production — без repair.
  final CriticSettings criticSettings;

  /// Debug-диагностика P-пути (роутер/критик).
  final GenerationDiagnostics diagnostics;

  /// Видимый журнал диагностики (ADR-073); работает в release.
  final GenerationAuditLog? audit;

  /// Сервис вызова модели для P-пайплайна.
  late final CardGenerationService _caller =
      caller ??
      CardGenerationService(
        adapters: generationAdapters,
        apiKeyStore: apiKeyStore,
        httpClient: transport,
      );

  /// P-пайплайн материалов (P1/P2 → P4/P5 → P8 → черновики/импорт).
  late final GenerationPPathRunner _pPath = GenerationPPathRunner(
    caller: _caller,
    runStore: runStore,
    importer: importer,
    imageStage: imageStage,
    clock: clock,
    planBuilder: pPlanBuilder,
    validator: pValidator,
    contentValidator: pContentValidator,
    outputTokensPerCard: pOutputTokensPerCard,
    intentResolverFor: intentResolverFor,
    criticFor: criticFor,
    criticSettings: criticSettings,
    diagnostics: diagnostics,
    audit: audit,
  );

  /// Версии промптов по этапам (в журнал и отчёт).
  final Map<String, String> promptVersions;

  /// Выполняет прогон v3 для запроса раннера.
  ///
  /// [runId] — id задания (`generation_jobs`), созданного раннером заранее.
  Future<GenerationRunResult> run(
    GenerationRunRequest request, {
    required String runId,
    GenerationProgressCallback? onProgress,
    GenerationCancellation? cancellation,
  }) async {
    final ProviderAccount account = request.account;
    final ModelProfile profile = modelProfileOrDefault(account.modelId);
    final DateTime startedAt = clock.now();
    await runStore.openRun(
      runId: runId,
      stage: GenerationStage.planned,
      now: startedAt,
      provider: account.id,
      model: account.modelId,
      promptVersions: promptVersions,
    );

    try {
      audit?.add(
        stage: 'path',
        message: request.documents.isNotEmpty
            ? 'v3: материал идёт P-путём, документов=${request.documents.length}'
            : 'v3: документов нет — prompt-only/сканы, P-роутер не используется',
      );
      // Материал с текстом — P-пайплайн (P1/P2 → P4/P5 → P8). Ограничение
      // пожеланий внутри: LLM-роутер с regex-fallback, поэтому здесь второй
      // regex-проверки нет — иначе она блокировала бы умный выбор.
      if (request.documents.isNotEmpty) {
        return await _pPath.run(request, runId: runId, onProgress: onProgress);
      }
      // Профиль совместимости схемы — один на прогон (срез 13, часть 2):
      // первая 400 на strict-схему запоминается, Understanding 12 разделов
      // платит за пробу один раз, а не двенадцать.
      final SchemaCompatProfile compat = SchemaCompatProfile();
      final AdapterCardsBatchPort port = AdapterCardsBatchPort(
        transport: transport,
        apiKeyStore: apiKeyStore,
        compat: compat,
      );
      final HttpKnowledgeMapCaller mapCaller = HttpKnowledgeMapCaller(
        transport: transport,
        apiKeyStore: apiKeyStore,
        account: account,
        maxOutputTokens: mapOutputTokens,
        compat: compat,
      );
      final UnderstandingService understanding = UnderstandingService(
        caller: mapCaller,
        cache: knowledgeMapCache,
        maxOutputTokens: mapOutputTokens,
      );
      final GenerationRunCardSink sink = GenerationRunCardSink(
        store: runStore,
        runId: runId,
        clock: clock.now,
      );
      final GenerationV3Facade facade = GenerationV3Facade(
        engine: CardsBatchEngine(
          port: port,
          account: account,
          sink: sink,
          promptVersion: cardsPromptVersion,
        ),
        replenish: ReplenishStage(
          port: port,
          account: account,
          clock: clock,
          policy: replenishPolicy,
          outputTokensPerCard: outputTokensPerCard,
        ),
        profile: profile,
        understanding: understanding.build,
        sink: sink,
        importer: (String id) =>
            importer(id, request.targetDeckId, request.deckName),
        promptVersions: promptVersions,
        outputTokensPerCard: outputTokensPerCard,
        deckCards: deckCards,
        imageStage: imageStage,
        imageSink: sink,
      );

      final Document? document = documentOf(request);
      final GenerationV3Run run = await facade.run(
        runId: runId,
        requestedCards:
            request.requestedCards ?? requestedCardCount(request.wishes),
        document: document,
        theme: document == null ? request.wishes : null,
        // Пожелания идут и в Understanding: без них промпт понимания не знает
        // об ограничении темы, а карта кэшируется по паре «документ+пожелания».
        wishes: request.wishes,
        targetDeckId: request.targetDeckId,
        cancellation: cancellation == null
            ? null
            : _CancellationSignal(cancellation),
        startedAt: startedAt,
      );
      await runStore.saveStage(runId, run.report.stage, now: clock.now());
      // Единицы карты — в журнал прогона: восстановление после перезапуска
      // продолжит с генерации, а не с понимания (срез 8).
      await runStore.openRun(
        runId: runId,
        stage: run.report.stage,
        now: clock.now(),
        units: run.map.units,
        provider: account.id,
        model: account.modelId,
        promptVersions: promptVersions,
      );
      onProgress?.call(
        GenerationProgress(
          phase: GenerationProgressPhase.receiving,
          cards: run.acceptedCards,
        ),
      );
      return runResultOf(run: run, requestedCards: run.report.requested);
    } on Object {
      await _markFailedBestEffort(runId);
      rethrow;
    }
  }

  /// Материал запроса → `Document` (несколько файлов — одним документом).
  ///
  /// Документ нужен гейту (цитата по offsets) и Understanding; без материалов
  /// возвращается `null` — тогда путь prompt-only (тема в пожеланиях).
  ///
  /// Ограничение `<wishes>` применяется **до** сборки документа: Understanding
  /// не должен платить за разделы, которые пользователь исключил («только
  /// работа №5»). Фильтр тот же, что у legacy-плана ([scopeDocumentsForRun]).
  Document? documentOf(GenerationRunRequest request) {
    final List<ParsedDocument> documents = scopeDocumentsForRun(request)
        .documents;
    if (documents.isEmpty) return null;
    if (documents.length == 1) {
      return contentBuilder.build(documents.single);
    }
    final StringBuffer buffer = StringBuffer();
    final List<ParsedSection> sections = <ParsedSection>[];
    for (final ParsedDocument document in documents) {
      if (buffer.isNotEmpty) buffer.write('\n\n');
      final int base = buffer.length;
      buffer.write(document.text);
      for (final ParsedSection section in document.sections) {
        sections.add(
          ParsedSection(
            start: base + section.start,
            end: base + section.end,
            title: section.title,
          ),
        );
      }
    }
    final ParsedDocument combined = ParsedDocument(
      format: documents.first.format,
      fileName: <String>[
        for (final ParsedDocument doc in documents) doc.fileName,
      ].join(' + '),
      text: buffer.toString(),
      sections: sections,
    );
    return contentBuilder.build(combined);
  }

  /// Итог прогона v3 в форме результата раннера (п. 9).
  ///
  /// Числа — из отчёта: «принято N из M», причины недобора и расход токенов
  /// предпросмотр читает из [GenerationRunResult.report], а не из счётчиков.
  GenerationRunResult runResultOf({
    required GenerationV3Run run,
    required int requestedCards,
  }) {
    final GenerationReport report = run.report;
    final CompletionVerdict verdict = CompletionVerdict.fromReport(report);
    final int tokensUsed = <int>[
      for (final TokenUsage usage in report.tokensByStage.values)
        ?usage.totalTokens,
    ].fold<int>(0, (int sum, int value) => sum + value);
    return GenerationRunResult(
      jobId: run.runId,
      // Статус — из вердикта, а не из этапа: 299 из 300 с `ready` остаётся
      // `partial`, иначе задание показывало бы ложный `done` (S9/S12).
      status: verdict.jobStatus,
      cards: run.acceptedCards,
      // Причины отсутствия карты знаний — в отчёте (`understandingFailures`):
      // предпросмотр показывает их отдельной строкой, а не как «упавший
      // фрагмент» генерации.
      failures: const <GenerationChunkFailure>[],
      tokensUsed: tokensUsed,
      estimatedTokens: 0,
      duplicatesRemoved: report.duplicates,
      // Почти-дубли помечены и **оставлены** (срез 13): число — из отчёта, а не
      // из счётчиков экрана. Предпросмотр видит пометки в самих карточках.
      possibleDuplicates: report.duplicateMarked,
      chunkCount: run.plan.batches.length,
      cancelled: report.stage == GenerationStage.cancelled,
      rejectedCards: report.invalid,
      shortfallCards: report.remaining,
      verdict: verdict,
      report: report,
    );
  }

  /// Пометить прогон сбойным, не скрывая исходную ошибку.
  Future<void> _markFailedBestEffort(String runId) async {
    try {
      await runStore.saveStage(runId, GenerationStage.failed, now: clock.now());
    } on Object {
      // Сбой журнала не должен подменять причину сбоя генерации: исходная
      // ошибка уходит вызывающему слою как есть.
    }
  }
}

/// Сигнал отмены домена поверх отмены UI.
class _CancellationSignal implements CancellationSignal {
  const _CancellationSignal(this._cancellation);

  final GenerationCancellation _cancellation;

  @override
  bool get isCancelled => _cancellation.isCancelled;
}
