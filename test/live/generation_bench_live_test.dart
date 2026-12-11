// Измерительный стенд генерации (платный, сеть): полный production-путь
// P-пайплайна с роутером, критиком и стадией изображений, как в
// `app_providers.dart`, плюс запись КАЖДОГО LLM-вызова: стадия, токены
// (вход / кэш-хит / выход / reasoning), задержка, ошибки.
//
// Не входит в обычный `flutter test`: без `TEZO_LIVE_TESTS=1` и ключа — skip.
//
//   $env:DEEPSEEK_API_KEY = ...
//   $env:TEZO_LIVE_TESTS = '1'
//   $env:TEZO_BENCH_LABEL = 'baseline'
//   $env:TEZO_BENCH_SCENARIOS = 'lab3,lab_all,bio'
//   fvm flutter test --no-pub test/live/generation_bench_live_test.dart
//
// Необязательно: `TEZO_BENCH_PATCH` — JSON `{стадия: {ключ: значение}}`,
// подмешивается в тело запроса (A/B экспериментов без правки кода);
// `TEZO_BENCH_IMAGES=0` — без стадии изображений;
// `TEZO_BENCH_SKELETON=1` — скелет концептов W4 (S5-P1c), взаимоисключающ
// с `TEZO_BENCH_TWO_PHASE=1`.
//
// Результат: `orchestration/genopt/runs/<label>/<scenario>/` —
// `calls.jsonl`, `summary.json`, `cards.json`, `audit.log`.
@Tags(<String>['live'])
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:tezo/api/generation/card_generation_service.dart';
import 'package:tezo/api/generation/generation_audit.dart';
import 'package:tezo/api/generation/generation_diagnostics.dart';
import 'package:tezo/api/generation/generation_p_path.dart';
import 'package:tezo/api/generation/generation_runner.dart';
import 'package:tezo/api/generation/http_card_critic.dart';
import 'package:tezo/api/generation/http_image_strategy_classifier.dart';
import 'package:tezo/api/generation/http_intent_resolver.dart';
import 'package:tezo/api/generation/image_stage_verifier.dart';
import 'package:tezo/api/generation/uice_preflight.dart';
import 'package:tezo/api/http/generation_http_client.dart';
import 'package:tezo/api/http/retry_policy.dart';
import 'package:tezo/api/images/image_providers.dart';
import 'package:tezo/api/images/image_search_service.dart';
import 'package:tezo/api/parsers/txt_parser.dart';
import 'package:tezo/api/prompts/concept_skeleton_prompt.dart';
import 'package:tezo/api/prompts/critic_prompt.dart';
import 'package:tezo/api/prompts/image_stage_prompt.dart';
import 'package:tezo/api/prompts/intent_router_prompt.dart';
import 'package:tezo/api/prompts/system_prompt.dart';
import 'package:tezo/api/providers/generation_adapters.dart';
import 'package:tezo/api/providers/generation_provider_adapter.dart';
import 'package:tezo/core/intent/content_type_gate_audit.dart';
import 'package:tezo/core/intent/intent_audit.dart';
import 'package:tezo/data/db/app_database.dart';
import 'package:tezo/data/generation/drift_generation_plan_store.dart';
import 'package:tezo/data/generation/drift_generation_run_store.dart';
import 'package:tezo/data/generation/image_stage_store.dart';
import 'package:tezo/data/transfer/media_store.dart';
import 'package:tezo/domain/generation/acceptance/targeted_coverage_repair.dart';
import 'package:tezo/domain/generation/generated_card.dart';
import 'package:tezo/domain/generation/reasoning_mode.dart';
import 'package:tezo/domain/generation/generation_error.dart';
import 'package:tezo/domain/generation/generation_ledger.dart';
import 'package:tezo/domain/generation/generation_report.dart';
import 'package:tezo/domain/generation/generation_run.dart';
import 'package:tezo/domain/generation/images/image_stage.dart';
import 'package:tezo/domain/generation/plan/concept_skeleton.dart';
import 'package:tezo/domain/generation/provider_account.dart';
import 'package:tezo/domain/generation/provider_preset.dart';
import 'package:tezo/domain/text/parsed_document.dart';

import '../../tool/orch3/cost_bench/pricing.dart';
import '../helpers/generation_fakes.dart';
import 'support/bench_expectation.dart';
import 'support/content_type_gate_file_sink.dart';
import 'support/intent_audit_file_sink.dart';
import 'support/live_test_config.dart';

/// Сценарий замера.
class BenchScenario {
  const BenchScenario({
    required this.id,
    required this.file,
    required this.requested,
    this.wishes,
  });

  final String id;
  final String file;
  final int requested;
  final String? wishes;
}

const String kBenchMaterials = 'orchestration/genopt/materials';

const List<BenchScenario> kBenchScenarios = <BenchScenario>[
  // Реальный материал владельца: лабораторный журнал, одна работа.
  BenchScenario(
    id: 'lab3',
    file: '$kBenchMaterials/owner_lab_journal.txt',
    requested: 40,
    wishes: 'Только лабораторная работа №3',
  ),
  // Весь журнал без пожеланий: много юнитов, роутер не вызывается.
  BenchScenario(
    id: 'lab_all',
    file: '$kBenchMaterials/owner_lab_journal.txt',
    requested: 30,
  ),
  // Другой предмет и стиль текста: учебная статья по биологии.
  BenchScenario(
    id: 'bio',
    file: '$kBenchMaterials/photosynthesis.txt',
    requested: 25,
    wishes: 'Ключевые механизмы, стадии и понятия',
  ),
  // Методичка из фикстур (другой формат): одна работа.
  BenchScenario(
    id: 'fixture5',
    file: 'test/fixtures/documents/lab_works_extract.txt',
    requested: 30,
    wishes: 'Только Работа №5',
  ),
  // Сессия 4: scoped-фрагмент работы №5 (строки 620–856 протокола A6 §3.2).
  // Пожелание не нужно: область задана самим материалом, роутер не ambiguity.
  BenchScenario(
    id: 'S0work5',
    file: 'orchestration/orch4/materials/S0_work5.txt',
    requested: 50,
  ),
  // S5-P4.0: S8 — дословное извлечение пар «вопрос → ответ» по формулам.
  // Пожелание включает verbatim-маркер; стенд с `TEZO_BENCH_EXPECT_FAILURE=1`
  // проверяет ожидаемый отказ UICE (0 платных вызовов), а не карточки.
  BenchScenario(
    id: 'S8extract',
    file: 'orchestration/orch4/materials/uice_qa_formulas.txt',
    requested: 10,
    wishes: 'Извлеки вопросы и ответы дословно (verbatim), без пересказа',
  ),
];

/// wire-имена `GenerationErrorCode` ожидаемого отказа UICE (S9/S10).
///
/// Это не «любая ошибка»: отказ обязан прийти из preflight до платного вызова,
/// иначе прогон — настоящая поломка (`BenchOutcome.wrongCode`).
const Set<String> kBenchExpectedFailureCodes = <String>{
  'intentAmbiguous',
  'intentOutOfDomain',
};

/// Цены deepseek-flash, USD за 1M токенов (пиковый тариф — консервативно).
const double kPriceHit = 0.006;
const double kPriceMiss = 0.30;
const double kPriceOut = 1.20;

/// Одна запись LLM-вызова.
class BenchCall {
  BenchCall(this.index, this.stage);

  final int index;
  final String stage;
  int startMs = 0;
  int latencyMs = 0;
  bool ok = false;
  String? error;
  int requestBytes = 0;
  int? maxTokens;
  String? responseFormat;
  Object? thinking;
  Object? reasoningEffort;
  int promptTokens = 0;
  int cacheHit = 0;
  int cacheMiss = 0;
  int completionTokens = 0;
  int reasoningTokens = 0;
  String? finishReason;
  int contentChars = 0;
  int reasoningChars = 0;

  double get costUsd =>
      (cacheHit * kPriceHit +
          (cacheMiss == 0 && cacheHit == 0 ? promptTokens : cacheMiss) *
              kPriceMiss +
          completionTokens * kPriceOut) /
      1e6;

  Map<String, Object?> toJson() => <String, Object?>{
    'i': index,
    'stage': stage,
    'start_ms': startMs,
    'latency_ms': latencyMs,
    'ok': ok,
    'error': error,
    'request_bytes': requestBytes,
    'max_tokens': maxTokens,
    'response_format': responseFormat,
    'thinking': thinking,
    'reasoning_effort': reasoningEffort,
    'prompt_tokens': promptTokens,
    'cache_hit': cacheHit,
    'cache_miss': cacheMiss,
    'completion_tokens': completionTokens,
    'reasoning_tokens': reasoningTokens,
    'finish_reason': finishReason,
    'content_chars': contentChars,
    'reasoning_chars': reasoningChars,
    'cost_usd': costUsd,
  };
}

/// Транспорт-обёртка: пишет каждый вызов и (опционально) патчит тело.
class RecordingTransport implements GenerationTransport {
  RecordingTransport(this.inner, {required this.rawDir, this.patch});

  final GenerationTransport inner;
  final Directory rawDir;
  final Map<String, Object?>? patch;
  final List<BenchCall> calls = <BenchCall>[];
  final Stopwatch clock = Stopwatch()..start();

  static String stageOf(Map<String, Object?> body) {
    final Object? messages = body['messages'];
    String system = '';
    if (messages is List && messages.isNotEmpty) {
      final Object? first = messages.first;
      if (first is Map && first['role'] == 'system') {
        system = '${first['content']}';
      }
    }
    // S5-P1c (W4): стадия скелета концептов распознаётся по промпту — иначе
    // её вызовы смешивались бы с генерацией в учёте по стадиям.
    if (system == conceptSkeletonSystemPrompt) return 'skeleton';
    if (system == cardCriticSystemPrompt) return 'critic';
    if (system == intentRouterSystemPrompt) return 'router';
    if (system == imageStageSystemPrompt) return 'image_classifier';
    // S3-REVERT (A6): production снова gen-ru-v13; v15 — экспериментальный
    // шов A1, v14 — артефакт S2-R1. Обе версии распознаются как генерация,
    // чтобы бенчмарк не смешивал их с прочими стадиями.
    if (system == systemPromptGenRuV13) return 'generation';
    if (system == systemPromptGenRuV15) return 'generation';
    if (system == systemPromptGenRuV14) return 'generation';
    if (system.isEmpty) return 'unknown';
    return 'other';
  }

  @override
  Future<Map<String, Object?>> postJson(
    ProviderRequest request, {
    CancelToken? cancelToken,
  }) async {
    final String stage = stageOf(request.body);
    final Map<String, Object?> body = Map<String, Object?>.of(request.body);
    final Map<String, Object?>? all = (patch?['*'] as Map?)
        ?.cast<String, Object?>();
    final Map<String, Object?>? own = (patch?[stage] as Map?)
        ?.cast<String, Object?>();
    for (final Map<String, Object?>? layer in <Map<String, Object?>?>[
      all,
      own,
    ]) {
      if (layer == null) continue;
      for (final MapEntry<String, Object?> entry in layer.entries) {
        if (entry.value == null) {
          body.remove(entry.key);
        } else {
          body[entry.key] = entry.value;
        }
      }
    }
    final ProviderRequest patched = ProviderRequest(
      uri: request.uri,
      headers: request.headers,
      body: body,
    );
    final BenchCall call = BenchCall(calls.length, stage);
    calls.add(call);
    call.startMs = clock.elapsedMilliseconds;
    call.requestBytes = utf8.encode(jsonEncode(body)).length;
    call.maxTokens = body['max_tokens'] as int?;
    final Object? format = body['response_format'];
    call.responseFormat = format is Map ? '${format['type']}' : null;
    call.thinking = body['thinking'];
    call.reasoningEffort = body['reasoning_effort'];
    final Stopwatch watch = Stopwatch()..start();
    try {
      final Map<String, Object?> json = await inner.postJson(
        patched,
        cancelToken: cancelToken,
      );
      watch.stop();
      call.latencyMs = watch.elapsedMilliseconds;
      call.ok = true;
      final Map<String, Object?>? usage = (json['usage'] as Map?)
          ?.cast<String, Object?>();
      if (usage != null) {
        call.promptTokens = (usage['prompt_tokens'] as int?) ?? 0;
        call.completionTokens = (usage['completion_tokens'] as int?) ?? 0;
        call.cacheHit = (usage['prompt_cache_hit_tokens'] as int?) ?? 0;
        call.cacheMiss = (usage['prompt_cache_miss_tokens'] as int?) ?? 0;
        final Object? details = usage['completion_tokens_details'];
        if (details is Map) {
          call.reasoningTokens = (details['reasoning_tokens'] as int?) ?? 0;
        }
      }
      final Object? choices = json['choices'];
      if (choices is List && choices.isNotEmpty && choices.first is Map) {
        final Map<Object?, Object?> choice =
            choices.first as Map<Object?, Object?>;
        call.finishReason = choice['finish_reason'] as String?;
        final Object? message = choice['message'];
        if (message is Map) {
          call.contentChars = '${message['content'] ?? ''}'.length;
          call.reasoningChars = '${message['reasoning_content'] ?? ''}'.length;
        }
      }
      _writeRaw(call, body, json);
      return json;
    } on Object catch (error) {
      watch.stop();
      call.latencyMs = watch.elapsedMilliseconds;
      call.error = error.toString().split('\n').first;
      _writeRaw(call, body, <String, Object?>{'error': call.error});
      rethrow;
    }
  }

  void _writeRaw(
    BenchCall call,
    Map<String, Object?> body,
    Map<String, Object?> response,
  ) {
    final Map<String, Object?> lean = Map<String, Object?>.of(body)
      ..remove('response_format');
    File(
      '${rawDir.path}/${call.index.toString().padLeft(3, '0')}_${call.stage}.json',
    ).writeAsStringSync(
      const JsonEncoder.withIndent(' ')
          .convert(<String, Object?>{'request': lean, 'response': response}),
    );
  }
}

Map<String, Map<String, num>> _stageSummary(List<BenchCall> calls) {
  final Map<String, Map<String, num>> byStage = <String, Map<String, num>>{};
  for (final BenchCall call in calls) {
    final Map<String, num> row = byStage.putIfAbsent(
      call.stage,
      () => <String, num>{
        'calls': 0,
        'errors': 0,
        'prompt_tokens': 0,
        'cache_hit': 0,
        'cache_miss': 0,
        'completion_tokens': 0,
        'reasoning_tokens': 0,
        'latency_ms_sum': 0,
        'latency_ms_max': 0,
        'cost_usd': 0,
      },
    );
    row['calls'] = row['calls']! + 1;
    if (!call.ok) row['errors'] = row['errors']! + 1;
    row['prompt_tokens'] = row['prompt_tokens']! + call.promptTokens;
    row['cache_hit'] = row['cache_hit']! + call.cacheHit;
    row['cache_miss'] = row['cache_miss']! + call.cacheMiss;
    row['completion_tokens'] =
        row['completion_tokens']! + call.completionTokens;
    row['reasoning_tokens'] = row['reasoning_tokens']! + call.reasoningTokens;
    row['latency_ms_sum'] = row['latency_ms_sum']! + call.latencyMs;
    if (call.latencyMs > row['latency_ms_max']!) {
      row['latency_ms_max'] = call.latencyMs;
    }
    row['cost_usd'] = row['cost_usd']! + call.costUsd;
  }
  return byStage;
}

Map<String, Object?> _cardJson(GeneratedCard card) => <String, Object?>{
  'front': card.front,
  'back': card.back,
  'type': card.cardType.name,
  'unit': card.unitId,
  'section': card.sectionId,
  'excerpt': card.sourceExcerpt,
  'tags': card.tags,
  'images': card.questionImages.length + card.answerImages.length,
  'image_strategy': card.imageStrategy?.name,
  'image_query': card.imageQuery,
};

void main() {
  final Map<String, String> env = Platform.environment;
  final String? apiKey = env['DEEPSEEK_API_KEY'];
  final String? skipReason = liveDetailedTestsSkipReason(
    apiKey: apiKey,
    keyVariable: 'DEEPSEEK_API_KEY',
    environment: env,
  );
  final String label = env['TEZO_BENCH_LABEL'] ?? 'adhoc';
  final String model = env['DEEPSEEK_MODEL'] ?? 'deepseek-flash';
  final Set<String> wanted = (env['TEZO_BENCH_SCENARIOS'] ?? 'lab3')
      .split(',')
      .map((String id) => id.trim())
      .where((String id) => id.isNotEmpty)
      .toSet();
  final bool withImages = env['TEZO_BENCH_IMAGES'] != '0';
  // Сессия 4: двухфазный пайплайн (reasoning-off база + targeted repair).
  final bool twoPhase = env['TEZO_BENCH_TWO_PHASE'] == '1';
  final int twoPhaseTargets =
      int.tryParse(env['TEZO_BENCH_REPAIR_TARGETS'] ?? '') ?? 8;
  // S5-P1c (W4): скелет концептов включается одним флагом (прод-дефолт не
  // меняется); двухфазная база и скелет — разные швы волн P4 и несовместимы.
  final bool skeleton = env['TEZO_BENCH_SKELETON'] == '1';
  if (skeleton && twoPhase) {
    throw StateError(
      'TEZO_BENCH_SKELETON и TEZO_BENCH_TWO_PHASE взаимоисключающие',
    );
  }
  // Сессия 4: v15 — проверенный артефакт A1 (Сессия 3); включается только
  // для замера, прод-дефолт остаётся v13 до решения по A6.
  final String promptVersion = env['TEZO_BENCH_PROMPT'] ?? 'v13';
  final String benchSystemPrompt = promptVersion == 'v15'
      ? systemPromptGenRuV15
      : systemPromptGenRuV13;
  final bool baseHybrid = env['TEZO_BENCH_BASE_HYBRID'] == '1';
  final bool baseAlreadyCreated = env['TEZO_BENCH_BASE_ALREADY'] == '1';
  // S2-бриф ORCH3 (сессия 2): заказ можно переопределить без правки сценария.
  final int? requestedOverride = int.tryParse(env['TEZO_BENCH_N'] ?? '');
  // Переопределение пожеланий (`''` — без пожеланий, роутер не вызывается).
  final String? wishesOverride = env.containsKey('TEZO_BENCH_WISHES')
      ? env['TEZO_BENCH_WISHES']
      : null;
  // S5-P4.0: сценарий ждёт отказа UICE до LLM (S9/S10) — отказ не «красный».
  final bool expectFailure = env['TEZO_BENCH_EXPECT_FAILURE'] == '1';
  final String patchRaw = (env['TEZO_BENCH_PATCH'] ?? '').trim();
  final Map<String, Object?>? patch = patchRaw.isEmpty
      ? null
      : (jsonDecode(patchRaw) as Map).cast<String, Object?>();

  for (final BenchScenario scenario in kBenchScenarios) {
    if (!wanted.contains(scenario.id)) continue;
    test(
      'bench ${scenario.id} [$label]',
      () async {
        final Directory out = Directory(
          'orchestration/genopt/runs/$label/${scenario.id}',
        )..createSync(recursive: true);
        final Directory raw = Directory('${out.path}/raw')
          ..createSync(recursive: true);
        final Directory temp = Directory.systemTemp.createTempSync(
          'tezo-bench-',
        );
        addTearDown(() async {
          if (await temp.exists()) await temp.delete(recursive: true);
        });
        final AppDatabase database = AppDatabase.inMemory();
        addTearDown(database.close);
        final MediaStore mediaStore = MediaStore(temp);
        final Uint8List bytes = File(scenario.file).readAsBytesSync();
        final ParsedDocument document = await const TxtParser().parse(
          bytes,
          fileName: scenario.file.split('/').last,
        );

        final Dio dio = Dio(
          BaseOptions(
            connectTimeout: const Duration(seconds: 15),
            receiveTimeout: const Duration(seconds: 600),
          ),
        );
        addTearDown(() => dio.close(force: true));
        final ProviderAccount account = ProviderAccount.fromPreset(
          providerPresetById('deepseek')!,
          id: 'deepseek',
        ).copyWith(modelId: model);
        final GenerationHttpClient http = GenerationHttpClient(
          dio: dio,
          retryPolicy: RetryPolicy(),
          diagnostics: const GenerationDiagnostics(enabled: false),
        );
        final RecordingTransport transport = RecordingTransport(
          http,
          rawDir: raw,
          patch: patch,
        );
        final FakeApiKeyStore keys = FakeApiKeyStore(<String, String>{
          'deepseek': apiKey!,
        });
        final StringBuffer auditLines = StringBuffer();
        final GenerationAuditLog audit = GenerationAuditLog(
          maxEntries: 5000,
          onLine: auditLines.writeln,
        );
        final CardGenerationService service = CardGenerationService(
          adapters: generationAdapters,
          apiKeyStore: keys,
          httpClient: transport,
          systemPrompt: benchSystemPrompt,
          diagnostics: const GenerationDiagnostics(enabled: false),
        );
        final ImageStage? imageStage = withImages
            ? ImageStage(
                classifier: HttpImageStrategyClassifier(
                  transport: transport,
                  apiKeyStore: keys,
                  maxOutputTokens: 16384,
                ),
                finder: ImageSearchService(
                  dio: dio,
                  diagnostics: const GenerationDiagnostics(enabled: false),
                  providers: buildImageProviders(dio: dio),
                ),
                verifier: const StrictImageVerifier(),
                store: DriftImageStageStore(mediaStore),
              )
            : null;
        final DriftGenerationPlanStore planStore = DriftGenerationPlanStore(
          database,
        );
        // S5-P4.0: аудит UICE — отдельный JSONL-файл прогона (`intent_audit`
        // копится между прогонами, поэтому sink считается по `records`).
        final FileIntentAuditSink intentAudit = FileIntentAuditSink();
        // S6-P5.1: отказы гейта ограничений на тип содержимого — свой JSONL
        // (`content_type_gate_audit.jsonl`), production остаётся с Null-sink.
        final FileContentTypeGateAuditSink contentTypeGateAudit =
            FileContentTypeGateAuditSink();
        final PPathGenerationRunner runner = PPathGenerationRunner(
          path: GenerationPPathRunner(
            caller: service,
            runStore: DriftGenerationRunStore(database),
            planStore: planStore,
            imageStage: imageStage,
            intentResolverFor: (ProviderAccount account) => HttpIntentResolver(
              transport: transport,
              apiKeyStore: keys,
              account: account,
              audit: audit,
            ),
            criticFor: (ProviderAccount account) => HttpCardCritic(
              transport: transport,
              apiKeyStore: keys,
              account: account,
              audit: audit,
            ),
            audit: audit,
            contentTypeGateAudit: contentTypeGateAudit,
            // S5-P1c (W4): тот же транспорт и ключ, что у генерации, — вызов
            // скелета попадает в `calls.jsonl`/`live_cost.jsonl` и в учёт
            // стоимости по стадиям.
            conceptSkeleton: skeleton ? const ConceptSkeletonSettings() : null,
            transport: skeleton ? transport : null,
            apiKeyStore: skeleton ? keys : null,
            targetedCoverageRepair: twoPhase
                ? TargetedCoverageRepairSettings(
                    enabled: true,
                    maxTargets: twoPhaseTargets,
                    maxOvershoot: twoPhaseTargets,
                    baseReasoning: baseHybrid ? null : ReasoningMode.disabled,
                    hybridReasoning: baseHybrid,
                    includeAlreadyCreated: baseAlreadyCreated,
                  )
                : null,
          ),
          planStore: planStore,
          // S6-QA: jobId уникален на прогон (`bench-<сценарий>-<метка>-<epoch>`),
          // а не константа: два прогона одного сценария не делят run_id, и
          // записи аудита/ledger остаются привязанными к своему прогону.
          jobIdFactory: () =>
              'bench-${scenario.id}-$label-${DateTime.now().microsecondsSinceEpoch}',
          // Прод-путь не меняется: дефолт preflight — `NullIntentAuditSink`.
          uicePreflight: UicePreflight(auditSink: intentAudit),
        );

        final DateTime startedAt = DateTime.now();
        final BenchTariff tariff = tariffFor(startedAt);
        final int requested = requestedOverride ?? scenario.requested;
        final Stopwatch wall = Stopwatch()..start();
        int? firstCardMs;
        GenerationRunResult? result;
        Object? failure;
        try {
          result = await runner.run(
            GenerationRunRequest(
              documents: <ParsedDocument>[document],
              account: account,
              deckName: 'bench ${scenario.id}',
              wishes: wishesOverride ?? scenario.wishes,
              requestedCards: requested,
            ),
            onProgress: (GenerationProgress progress) {
              if (firstCardMs == null && progress.cards.isNotEmpty) {
                firstCardMs = wall.elapsedMilliseconds;
              }
            },
          );
        } on Object catch (error) {
          failure = error;
        }
        wall.stop();

        // S6-P5.3: preflight получает реальный jobId раннера — в аудите не
        // должно остаться fallback `adhoc`, иначе решение нельзя связать с
        // прогоном. Стенд пишет те же записи в `intent_audit.jsonl`.
        final List<String> auditRunIds = <String>[
          for (final IntentAuditRecord record in intentAudit.records)
            record.runId,
        ];
        final bool auditRunIdOk = auditRunIds.every(
          (String runId) => runId.isNotEmpty && runId != 'adhoc',
        );

        final List<BenchCall> calls = transport.calls;
        final double cost = calls.fold<double>(
          0,
          (double sum, BenchCall call) => sum + call.costUsd,
        );
        final TokenPriceCny priceCny = priceForTariff(tariff);
        double costCny = 0;
        // Стоимость стадии skeleton — из того же пересчёта по тарифу, без
        // отдельного учёта: скелет идёт тем же транспортом, что генерация.
        double skeletonCostCny = 0;
        for (final BenchCall call in calls) {
          final double callCny = costCnyOf(
            inputTokens: call.promptTokens,
            cacheHitTokens: call.cacheHit,
            outputTokens: call.completionTokens,
            price: priceCny,
          );
          costCny += callCny;
          if (call.stage == 'skeleton') skeletonCostCny += callCny;
        }
        final int cacheHitTokens = calls.fold<int>(
          0,
          (int sum, BenchCall call) => sum + call.cacheHit,
        );
        final int cacheMissTokens = calls.fold<int>(
          0,
          (int sum, BenchCall call) => sum + call.cacheMiss,
        );
        final int promptTokens = calls.fold<int>(
          0,
          (int sum, BenchCall call) => sum + call.promptTokens,
        );
        final int completionTokens = calls.fold<int>(
          0,
          (int sum, BenchCall call) => sum + call.completionTokens,
        );
        final GenerationReport? report = result?.report;
        final int accepted = result?.cards.length ?? 0;
        // Учёт по стадиям — единственный источник: skeleton-поля сводки берут
        // число вызовов оттуда, а не из отдельного прохода.
        final Map<String, Map<String, num>> stages = _stageSummary(calls);
        final Map<String, Object?> summary = <String, Object?>{
          'label': label,
          'scenario': scenario.id,
          'model': model,
          'prompt_version': promptVersion,
          'patch': patch,
          'images_enabled': withImages,
          'requested': requested,
          'accepted': accepted,
          'status': result?.status.wireName,
          'failure': failure?.toString(),
          // S5-P4.0: ожидание отказа и аудит UICE этого прогона. `audit_records`
          // — те же строки, что дописаны в `orchestration/orch3/intent_audit
          // .jsonl`, поэтому сводка самодостаточна для чекера.
          'expected_failure': expectFailure,
          'audit_records': <Object?>[
            for (final IntentAuditRecord record in intentAudit.records)
              record.toJson(),
          ],
          // S6-P5.3: run_id аудита — реальный id прогона раннера (не `adhoc`).
          'audit_run_ids': auditRunIds,
          'audit_run_id_ok': auditRunIdOk,
          // S6-P5.1: отказы гейта ограничений на тип содержимого — те же
          // строки, что дописаны в `orchestration/orch3/content_type_gate_audit
          // .jsonl`; у прогона без ограничений список пуст.
          'content_type_gate_audit_records': <Object?>[
            for (final ContentTypeGateAuditRecord record
                in contentTypeGateAudit.records)
              record.toJson(),
          ],
          'started_at': startedAt.toUtc().toIso8601String(),
          'tariff': tariff.wireName,
          'price_table_version': kPriceTableVersion,
          'wall_ms': wall.elapsedMilliseconds,
          'first_card_ms': firstCardMs,
          'llm_calls': calls.length,
          'llm_errors': calls.where((BenchCall c) => !c.ok).length,
          'prompt_tokens': promptTokens,
          'cache_hit_tokens': cacheHitTokens,
          'cache_miss_tokens': cacheMissTokens,
          'completion_tokens': completionTokens,
          'cache_hit_pct': promptTokens == 0
              ? 0
              : (cacheHitTokens * 100 / promptTokens),
          'cost_cny': costCny,
          'cost_per_accepted_cny': accepted == 0 ? null : costCny / accepted,
          'cost_usd': cost,
          'cost_per_accepted_usd': accepted == 0 ? null : cost / accepted,
          'rounds': report?.passes,
          'critic_rejected': report?.criticRejected,
          'critic_unreliable': report?.criticUnreliable,
          'coverage_repair_targets': report?.coverageRepairTargets,
          'coverage_repair_requests': report?.coverageRepairRequests,
          'coverage_repair_accepted': report?.coverageRepairAccepted,
          'coverage_repair_dropped': report?.coverageRepairDropped,
          'rejected_cards': result?.rejectedCards,
          'trivia_dropped': result?.triviaDropped,
          'duplicates_removed': result?.duplicatesRemoved,
          'answer_in_front_dropped': result?.answerInFrontDropped,
          'cross_unit_leak': result?.crossUnitLeak,
          'shortfall': report?.shortfallReasons.map(
            (ShortfallKind key, int value) => MapEntry(key.name, value),
          ),
          'with_images': result?.cards
              .where((GeneratedCard c) => c.hasImages)
              .length,
          'units': <Object?>[
            for (final UnitCoverage unit
                in report?.unitCoverage ?? const <UnitCoverage>[])
              <String, Object?>{
                'unit': unit.unitId,
                'planned': unit.planned,
                'accepted': unit.accepted,
                'produced': unit.produced,
              },
          ],
          'stages': stages,
          // S5-P1c (W4): поля появляются только при включённом флаге, чтобы
          // сводки baseline-прогонов оставались прежними.
          if (skeleton) ...<String, Object?>{
            'skeleton_calls': stages['skeleton']?['calls'] ?? 0,
            'skeleton_stage_cost_cny': skeletonCostCny,
          },
        };
        File('${out.path}/calls.jsonl').writeAsStringSync(
          calls.map((BenchCall c) => jsonEncode(c.toJson())).join('\n'),
        );
        File('${out.path}/summary.json').writeAsStringSync(
          const JsonEncoder.withIndent('  ').convert(summary),
        );
        File('${out.path}/cards.json').writeAsStringSync(
          const JsonEncoder.withIndent('  ').convert(<Object?>[
            for (final GeneratedCard card
                in result?.cards ?? const <GeneratedCard>[])
              _cardJson(card),
          ]),
        );
        // Карточки для гейта A6: фиксированный путь на прогон/метку.
        final Directory quality = Directory(
          'orchestration/orch3/quality/$label/${scenario.id}',
        )..createSync(recursive: true);
        File('${quality.path}/cards.json').writeAsStringSync(
          const JsonEncoder.withIndent('  ').convert(<Object?>[
            for (final GeneratedCard card
                in result?.cards ?? const <GeneratedCard>[])
              _cardJson(card),
          ]),
        );
        File('${quality.path}/summary.json').writeAsStringSync(
          const JsonEncoder.withIndent('  ').convert(summary),
        );
        // Сквозной журнал live-вызовов (бриф ORCH3 сессии 2: tariff в каждой
        // строке, ключ не пишется).
        final String runId =
            '$label-${scenario.id}-${startedAt.toUtc().toIso8601String()}';
        final StringBuffer liveCost = StringBuffer();
        for (final BenchCall call in calls) {
          liveCost.writeln(
            jsonEncode(<String, Object?>{
              'run_id': runId,
              'ts': DateTime.now().toUtc().toIso8601String(),
              'scenario': scenario.id,
              'label': label,
              'i': call.index,
              'stage': call.stage,
              'tariff': tariff.wireName,
              'model': model,
              'prompt_tokens': call.promptTokens,
              'cache_hit': call.cacheHit,
              'cache_miss': call.cacheMiss,
              'completion_tokens': call.completionTokens,
              'reasoning_tokens': call.reasoningTokens,
              'cost_cny': costCnyOf(
                inputTokens: call.promptTokens,
                cacheHitTokens: call.cacheHit,
                outputTokens: call.completionTokens,
                price: priceCny,
              ),
              'latency_ms': call.latencyMs,
              'ok': call.ok,
              'error': call.error,
            }),
          );
        }
        File('orchestration/orch3/live_cost.jsonl')
            .writeAsStringSync(liveCost.toString(), mode: FileMode.append);
        File('${out.path}/audit.log').writeAsStringSync(auditLines.toString());
        // S5-P4.0: исход сверяется с ожиданием сценария. «Ожидаемый отказ»
        // (S9/S10) больше не краснит прогон, а отказ с чужим кодом — краснит.
        final BenchOutcome outcome = evaluateBenchOutcome(
          expectFailure: expectFailure,
          failure: failure,
          result: result,
          allowedCodes: kBenchExpectedFailureCodes,
          actualCode: failure is GenerationException ? failure.code.name : null,
        );
        // ignore: avoid_print
        print(
          'BENCH ${scenario.id} [$label] tariff=${tariff.wireName} '
          'accepted=$accepted/$requested calls=${calls.length} '
          'cost_cny=${costCny.toStringAsFixed(6)} '
          'hit_pct=${((summary['cache_hit_pct'] ?? 0) as num).toDouble().toStringAsFixed(1)} '
          'wall_s=${(wall.elapsedMilliseconds / 1000).toStringAsFixed(1)} '
          'first_card_s=${firstCardMs == null ? 'null' : (firstCardMs! / 1000).toStringAsFixed(1)} '
          'expect_failure=$expectFailure outcome=${outcome.name} '
          'audit_records=${intentAudit.count} audit_run_id_ok=$auditRunIdOk '
          'failure=$failure',
        );
        expect(
          outcome,
          BenchOutcome.ok,
          reason:
              'bench ${scenario.id} [$label]: ожидание не выполнено — '
              'expect_failure=$expectFailure, outcome=${outcome.name}, '
              'accepted=$accepted/$requested, failure=$failure',
        );
        expect(
          auditRunIdOk,
          isTrue,
          reason:
              'bench ${scenario.id} [$label]: run_id аудита должен быть '
              'реальным id прогона, не adhoc: $auditRunIds',
        );
      },
      skip: skipReason,
      timeout: const Timeout(Duration(minutes: 45)),
    );
  }
}
