/// Стенд A2.1: прогон **настоящего** `PPathGenerationRunner` офлайн, запись
/// каждого вызова и цены в ¥.
///
/// Точка входа — `test/orch3/cost_bench_smoke_test.dart` (`flutter test`):
/// `dart run` невозможен, P-путь транзитивно тянет Flutter
/// (`card_validator.dart:21` → `latex_checker.dart:5` → `flutter_math_fork` →
/// `dart:ui`), проверено `fvm dart run` 2026-12-10 (лог
/// `.dsh-orch3-A2.1-probe-dartrun.log`). Конфиг — `--dart-define=CB_*`.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:tezo/api/generation/card_generation_service.dart';
import 'package:tezo/api/generation/acceptance/card_validator_stages.dart';
import 'package:tezo/api/generation/generation_audit.dart';
import 'package:tezo/api/generation/generation_p_path.dart';
import 'package:tezo/api/generation/generation_runner.dart';
import 'package:tezo/api/generation/http_card_critic.dart';
import 'package:tezo/api/generation/unit_cards_generator.dart';
import 'package:tezo/api/providers/openai_compatible_adapter.dart';
import 'package:tezo/data/db/app_database.dart';
import 'package:tezo/data/generation/drift_generation_plan_store.dart';
import 'package:tezo/data/generation/drift_generation_run_store.dart';
import 'package:tezo/domain/generation/acceptance/critic_stage.dart';
import 'package:tezo/domain/generation/acceptance/round_loop.dart';
import 'package:tezo/domain/generation/api_key_store.dart';
import 'package:tezo/domain/generation/generation_report.dart';
import 'package:tezo/domain/generation/generation_run.dart';
import 'package:tezo/domain/generation/plan/unit.dart';
import 'package:tezo/domain/generation/plan/unit_builder.dart';
import 'package:tezo/domain/generation/plan/unit_document_images.dart';
import 'package:tezo/domain/generation/plan/unit_pack.dart';
import 'package:tezo/domain/generation/ports.dart';
import 'package:tezo/domain/generation/provider_account.dart';
import 'package:tezo/domain/generation/provider_protocol.dart';
import 'package:tezo/domain/text/parsed_document.dart';

import 'pricing.dart';
import 'scenario.dart';
import 'scripted_transport.dart';

/// Конфигурация прогона (`CB_*` из `--dart-define`).
class BenchConfig {
  const BenchConfig({
    required this.scenario,
    required this.cards,
    this.mode = 'offline',
    this.critic = 'v2',
    this.prompt = 'gen-ru-v13',
    this.seed = 11,
    this.outDir = 'orchestration/orch3/bench',
    this.wishes,
    this.tag = 'smoke',
    this.badTrivia = 0,
    this.badNearDup = 0,
    this.badAnswerInFront = 0,
    this.badSchema = 0,
    this.roundLimits,
    this.unitConcurrency,
    this.unitPacking,
    this.acceptanceFilter,
    this.imageLimits,
    this.skipCritic = true,
    this.rawFlags = const <String, String>{},
  });

  factory BenchConfig.fromEnvironment(Map<String, String> environment) {
    final Map<String, String> flags = <String, String>{
      for (final MapEntry<String, String> e in environment.entries)
        if (e.key.startsWith('CB_')) e.key.substring(3).toLowerCase(): e.value,
    };
    // M3/m3: неизвестный сценарий не откатывается на S1 — его отклонит
    // `benchmarkScenario` в `runCostBench` (явный `UnsupportedError`).
    final String scenarioId = flags['scenario'] ?? 'S1';
    final BenchScenario? scenario = kScenarios[scenarioId];
    return BenchConfig(
      scenario: scenarioId,
      cards: int.tryParse(flags['cards'] ?? '') ?? scenario?.cards ?? 50,
      mode: flags['mode'] ?? 'offline',
      critic: flags['critic'] ?? 'v2',
      prompt: flags['prompt'] ?? 'gen-ru-v13',
      seed: int.tryParse(flags['seed'] ?? '') ?? 11,
      outDir: flags['out'] ?? 'orchestration/orch3/bench',
      wishes: flags.containsKey('wishes') ? flags['wishes'] : scenario?.wishes,
      tag: flags['tag'] ?? 'smoke',
      badTrivia: _share(flags['bad_trivia']),
      badNearDup: _share(flags['bad_neardup']),
      badAnswerInFront: _share(flags['bad_answer_in_front']),
      badSchema: _share(flags['bad_schema']),
      // R-INJ (W1.3): `null` — не передавать в runner (прод-дефолт);
      // `CB_INJECT_DEFAULTS=1` передаёт явные дефолты (тест «дефолт ≠ смена»).
      roundLimits: _roundLimitsOf(flags),
      unitConcurrency: _intOf(flags['concurrency']),
      unitPacking: _packLimitsOf(flags),
      acceptanceFilter: _acceptanceFilterOf(flags),
      imageLimits: _imageLimitsOf(flags),
      skipCritic: _flagBool(flags['skip_critic']) ?? true,
      rawFlags: flags,
    );
  }

  final String scenario;
  final int cards;
  final String mode;
  final String critic;
  final String prompt;
  final int seed;
  final String outDir;
  final String? wishes;
  final String tag;

  /// Доли «плохих» карточек на ответ (M4), 0…1.
  final double badTrivia;
  final double badNearDup;
  final double badAnswerInFront;
  final double badSchema;

  /// Лимиты волн R-INJ; `null` — дефолт `GenerationRoundLoop`.
  final RoundLimits? roundLimits;

  /// Конкурентность юнитов; `null` — `kUnitGenerationConcurrency`.
  final int? unitConcurrency;

  /// Лимиты упаковки юнитов (S2-R2); `null` — упаковка выключена.
  ///
  /// Прод-дефолт — [UnitPackLimits] (включена); `CB_PACK=0` возвращает
  /// прежний генератор для A/B-замера.
  final UnitPackLimits? unitPacking;

  /// Выключатели стадий приёмки; `null` — все включены.
  final AcceptanceStageFilter? acceptanceFilter;

  /// Лимиты каталога изображений; `null` — текущие константы.
  final GenerationImageLimits? imageLimits;

  /// S3-A3: детерминированный пропуск карточек критиком.
  ///
  /// Прод-дефолт — включён; `CB_SKIP_CRITIC=0` — A/B-замер (все карточки идут
  /// критику, как до A3): с ним видно цену вызовов критика на том же дереве.
  final bool skipCritic;

  final Map<String, String> rawFlags;
}

/// Доля `CB_BAD_*` из строки: 0…1, мусор и отрицательные — 0.
double _share(String? raw) {
  final double value = double.tryParse((raw ?? '').trim()) ?? 0;
  if (value.isNaN) return 0;
  return value.clamp(0.0, 1.0);
}

int? _intOf(String? raw) {
  final String value = (raw ?? '').trim();
  return value.isEmpty ? null : int.tryParse(value);
}

/// Булев флаг: `1/on/true/yes/default` — true, `0/off/false/no` — false.
bool? _flagBool(String? raw) {
  final String value = (raw ?? '').trim().toLowerCase();
  if (value.isEmpty) return null;
  if (<String>{'1', 'on', 'true', 'yes', 'default', 'prod'}.contains(value)) {
    return true;
  }
  if (<String>{'0', 'off', 'false', 'no'}.contains(value)) return false;
  return null;
}

bool _flagOn(String? raw) => _flagBool(raw) ?? false;

/// Лимиты волн: `CB_MAX_ROUNDS`, `CB_TOP_UP` (число или `off` = 0),
/// `CB_REDISTRIBUTE`, `CB_GEN_CALLS`; `CB_INJECT_DEFAULTS=1` — явный дефолт.
RoundLimits? _roundLimitsOf(Map<String, String> flags) {
  final int? maxRounds = _intOf(flags['max_rounds']);
  final int? topUpCap = _flagBool(flags['top_up']) == false
      ? 0
      : _intOf(flags['top_up']);
  final int? redistribute = _intOf(flags['redistribute']);
  final int? genCalls = _intOf(flags['gen_calls']);
  if (!_flagOn(flags['inject_defaults']) &&
      maxRounds == null &&
      topUpCap == null &&
      redistribute == null &&
      genCalls == null) {
    return null;
  }
  return RoundLimits(
    maxRounds: maxRounds,
    topUpCap: topUpCap,
    redistribute: redistribute ?? GenerationRoundLoop.maxRedistributionsPerWave,
    genCallsPerWave: genCalls ?? GenerationRoundLoop.maxGeneratorCallsPerWave,
  );
}

/// Стадии приёмки: `CB_TRIVIA`, `CB_NEARDUP` (`on/off`).
AcceptanceStageFilter? _acceptanceFilterOf(Map<String, String> flags) {
  final bool? trivia = _flagBool(flags['trivia']);
  final bool? nearDup = _flagBool(flags['neardup']);
  if (!_flagOn(flags['inject_defaults']) && trivia == null && nearDup == null) {
    return null;
  }
  return AcceptanceStageFilter(
    triviaEnabled: trivia ?? true,
    nearDuplicateEnabled: nearDup ?? true,
  );
}

/// Каталог изображений: `CB_IMAGE_LIMIT=<свои>` или `<свои>/<кросс-док>`.
GenerationImageLimits? _imageLimitsOf(Map<String, String> flags) {
  final String raw = (flags['image_limit'] ?? '').trim();
  if (raw.isEmpty) {
    return _flagOn(flags['inject_defaults'])
        ? const GenerationImageLimits()
        : null;
  }
  final List<String> parts = raw.split('/');
  return GenerationImageLimits(
    maxDocumentImagesPerUnit: _intOf(parts.first) ?? kMaxDocumentImagesPerUnit,
    maxCrossDocumentImagesPerUnit: parts.length > 1
        ? _intOf(parts[1]) ?? kMaxCrossDocumentImagesPerUnit
        : kMaxCrossDocumentImagesPerUnit,
  );
}

/// Лимиты упаковки юнитов (S2-R2): `CB_PACK=0` — выключить (старый генератор);
/// `CB_PACK_UNITS`, `CB_PACK_CARDS`, `CB_PACK_MATERIAL` — пределы пака;
/// `CB_PACK_MATERIAL=0` — без бюджетного ограничения материала.
///
/// Дефолт — **включённая** упаковка ([UnitPackLimits]): стенд по умолчанию
/// меряет прод-поведение, A/B-база снимается `CB_PACK=0`.
UnitPackLimits? _packLimitsOf(Map<String, String> flags) {
  final bool? enabled = _flagBool(flags['pack']);
  if (enabled == false) return null;
  final int? material = _intOf(flags['pack_material']);
  return UnitPackLimits(
    maxUnits: _intOf(flags['pack_units']) ?? kPackMaxUnits,
    maxCards: _intOf(flags['pack_cards']) ?? kPackMaxCards,
    maxMaterialTokens: material == null || material < 0
        ? kPackMaxMaterialTokens
        : material,
  );
}

/// Результат упаковки из журнала `_auditPacking` (S2-R2).
///
/// Генератор живёт внутри `GenerationPPathRunner`; стенду нужны его счётчики,
/// а единственный **существующий** крючок наружу — строки `GenerationAuditLog`
/// (`summary['audit_lines']`). Формат строки фиксирован юнит-тестом генератора;
/// при её отсутствии (упаковка выключена, паков не было) — нули.
final class PackAudit {
  const PackAudit({
    this.packs = 0,
    this.unrouted = 0,
    this.orderViolations = 0,
    this.overQuotaDropped = 0,
    this.packUnsafe = false,
  });

  factory PackAudit.fromAuditLines(List<String> lines) {
    final RegExp pattern = RegExp(
      r'упаковка юнитов: packs=(\d+), unrouted=(\d+), '
      r'orderViolations=(\d+), overQuotaDropped=(\d+), '
      r'packUnsafe=(true|false)',
    );
    for (final String line in lines) {
      final RegExpMatch? match = pattern.firstMatch(line);
      if (match == null) continue;
      return PackAudit(
        packs: int.parse(match.group(1)!),
        unrouted: int.parse(match.group(2)!),
        orderViolations: int.parse(match.group(3)!),
        overQuotaDropped: int.parse(match.group(4)!),
        packUnsafe: match.group(5) == 'true',
      );
    }
    return const PackAudit();
  }

  final int packs;
  final int unrouted;
  final int orderViolations;
  final int overQuotaDropped;
  final bool packUnsafe;
}

/// Результат прогона: артефакты, записи вызовов, результат P-пути.
class BenchOutcome {
  const BenchOutcome({
    required this.runId,
    required this.jsonPath,
    required this.jsonlPath,
    required this.csvPath,
    required this.summary,
    required this.calls,
    required this.result,
    required this.unsupported,
    required this.wallSeconds,
    required this.firstCardSeconds,
  });

  final String runId;
  final String jsonPath;
  final String jsonlPath;
  final String csvPath;
  final Map<String, Object?> summary;
  final List<Map<String, Object?>> calls;
  final GenerationRunResult result;
  final Map<String, String> unsupported;
  final double wallSeconds;
  final double? firstCardSeconds;

  int get callCount => calls.length;
  int get tokensIn => calls.fold<int>(
    0,
    (int sum, Map<String, Object?> c) => sum + (c['input_tokens_est']! as int),
  );
  int get tokensOut => calls.fold<int>(
    0,
    (int sum, Map<String, Object?> c) => sum + (c['output_tokens']! as int),
  );
  double get costCny => calls.fold<double>(
    0,
    (double sum, Map<String, Object?> c) => sum + (c['cost_cny']! as double),
  );
}

/// Ключ стенда: заглушка, сети нет, секрета нет.
class _BenchApiKeyStore implements ApiKeyStore {
  _BenchApiKeyStore(this._value);

  final String _value;

  @override
  Future<String?> read(String providerId) async => _value;

  @override
  Future<void> write(String providerId, String apiKey) async {}

  @override
  Future<void> delete(String providerId) async {}
}

/// Прогоняет сценарий и пишет `bench/<run_id>.{json,jsonl}` + строку csv.
Future<BenchOutcome> runCostBench(BenchConfig config) async {
  // m3: неизвестный сценарий — явный отказ, а не откат на S1 и не падение
  // null-check.
  final BenchScenario scenario = benchmarkScenario(config.scenario);
  // m1: `critic` в сводке — фактический (стенд поднимает critic-v3 или ничего),
  // запрошенный пишется рядом. S3-A3: при детерминированном пропуске вызовов
  // критика может не быть вовсе — это видно по `critic_skipped`.
  final String criticActual = config.critic == 'off' ? 'off' : 'v3';
  final Map<String, String> unsupported = <String, String>{
    for (final MapEntry<String, String> e in kUnsupportedFlags.entries)
      if (_requested(config, e.key)) e.key: e.value,
    if (config.mode != 'offline')
      'mode:${config.mode}': kUnsupportedFlags['mode:live']!,
    if (config.prompt != 'gen-ru-v13')
      'prompt:${config.prompt}': kUnsupportedFlags['prompt:gen-ru-v14']!,
    if (config.critic != 'off' &&
        config.critic != 'v2' &&
        config.critic != 'v3')
      'critic:${config.critic}':
          'промпт критика один: critic-v3 в '
          'lib/api/prompts/critic_prompt.dart (v1/v2 сохранены только в docs)',
  };

  final ParsedDocument document = loadTextDocument(scenario.path);
  final List<Unit> units = const UnitBuilder().build(<ParsedDocument>[
    document,
  ]);
  final String runId = _runIdOf(config);
  final DateTime startedAt = DateTime.now().toUtc();
  final AppDatabase database = AppDatabase.inMemory();
  final ScriptedTransport transport = ScriptedTransport(
    unitTexts: <String, String>{
      for (final Unit unit in units) unit.id: unit.text,
    },
    seed: config.seed,
    badTrivia: config.badTrivia,
    badNearDup: config.badNearDup,
    badAnswerInFront: config.badAnswerInFront,
    badSchema: config.badSchema,
  );
  final _BenchApiKeyStore apiKeys = _BenchApiKeyStore('offline-bench-key');
  final ProviderAccount account = ProviderAccount(
    id: 'deepseek-bench',
    label: 'DeepSeek (offline bench)',
    protocol: ProviderProtocol.openaiCompletions,
    baseUrl: 'https://api.deepseek.com',
    modelId: 'deepseek-flash',
    requiresApiKey: true,
  );
  final List<String> auditLines = <String>[];
  final GenerationAuditLog audit = GenerationAuditLog(onLine: auditLines.add);
  final DriftGenerationPlanStore planStore = DriftGenerationPlanStore(database);
  // Единственное место подъёма прод-раннера; подменены швы A2.0: caller (S1/S10),
  // runStore/planStore (S7), imageStage=null (S3), clock (S4), random (S8),
  // audit, criticFor+criticSettings (S5), intentResolverFor=null (S6).
  final GenerationPPathRunner path = GenerationPPathRunner(
    caller: CardGenerationService(
      adapters: const <OpenAiCompatibleAdapter>[OpenAiCompatibleAdapter()],
      apiKeyStore: apiKeys,
      httpClient: transport,
    ),
    runStore: DriftGenerationRunStore(database),
    planStore: planStore,
    imageStage: null,
    clock: const SystemClock(),
    random: math.Random(config.seed),
    audit: audit,
    criticFor: config.critic == 'off'
        ? null
        : (ProviderAccount value) => HttpCardCritic(
            transport: transport,
            apiKeyStore: apiKeys,
            account: value,
          ),
    criticSettings: CriticSettings(
      repairEnabled: false,
      skipDeterministicallyConfirmed: config.skipCritic,
    ),
    // R-INJ (W1.3): `null` — прод-дефолт шва; значения — из `CB_*`.
    roundLimits: config.roundLimits,
    unitConcurrency: config.unitConcurrency,
    unitPacking: config.unitPacking,
    acceptanceFilter: config.acceptanceFilter,
    imageLimits: config.imageLimits,
  );
  final PPathGenerationRunner runner = PPathGenerationRunner(
    path: path,
    planStore: planStore,
    jobIdFactory: () => runId,
  );

  final Stopwatch watch = Stopwatch()..start();
  GenerationRunResult? result;
  Object? failure;
  try {
    result = await runner.run(
      GenerationRunRequest(
        documents: <ParsedDocument>[document],
        account: account,
        deckName: 'ORCH3 ${config.scenario}',
        wishes: config.wishes,
        requestedCards: config.cards,
      ),
    );
  } on Object catch (error) {
    failure = error;
  }
  watch.stop();
  // id прогона известен до старта: проставляем его в уже записанные вызовы.
  for (final Map<String, Object?> call in transport.calls) {
    call['run_id'] = runId;
  }
  audit.dispose();
  if (failure != null || result == null) {
    await database.close();
    throw StateError('P-путь упал: $failure');
  }

  final double wallSeconds = watch.elapsedMicroseconds / 1e6;
  final DateTime? firstCardAt = transport.firstCardsResponseAt;
  final GenerationReport? report = result.report;
  // R11: упакованный вызов несёт несколько юнитов (`unit_ids`), поэтому
  // «вызовы юнита» считаются по всем юнитам запроса, а не по первому.
  final Map<String, int> cardsCalls = <String, int>{
    for (final String unitId in <String>{
      for (final Map<String, Object?> call in transport.calls)
        ..._unitIdsOfCall(call),
    })
      unitId: transport.calls
          .where(
            (Map<String, Object?> call) =>
                _isCardsCall(call) && _unitIdsOfCall(call).contains(unitId),
          )
          .length,
  };
  final int multiUnitCalls = transport.calls
      .where(
        (Map<String, Object?> call) =>
            _isCardsCall(call) && _unitIdsOfCall(call).length > 1,
      )
      .length;
  final PackAudit packAudit = PackAudit.fromAuditLines(auditLines);
  // M4: счётчики стадий. `schema/structure` — остаток: `GenerationRunResult`
  // не отдаёт отдельного поля для `missingRequiredField`/`frontTooLong`, а
  // `rejectedCards` — сумма всех `rejectedByReason`
  // (`generation_p_path.dart:1929`), известные причины вычитаются.
  final int totalRejected = result.rejectedCards;
  final int triviaDropped = result.triviaDropped;
  final int nearDuplicateDropped = result.duplicatesRemoved;
  final int answerInFrontDropped = result.answerInFrontDropped;
  final int provenanceDropped =
      result.excerptNotInUnitDropped + result.crossUnitLeak;
  final int criticRejected = report?.criticRejected ?? 0;
  final int structureDropped = math.max(
    0,
    totalRejected -
        triviaDropped -
        nearDuplicateDropped -
        answerInFrontDropped -
        provenanceDropped -
        criticRejected,
  );
  final Map<String, Object?> summary = <String, Object?>{
    'run_id': runId,
    'ts': startedAt.toIso8601String(),
    'scenario': config.scenario,
    'scenario_path': scenario.path,
    'scenario_note': scenario.note,
    'mode': 'offline',
    'cards_requested': config.cards,
    'wishes': config.wishes,
    'model': 'deepseek-flash',
    'prompt': 'gen-ru-v13',
    'prompt_requested': config.prompt,
    'critic': criticActual,
    'critic_requested': config.critic,
    // S3-A3: карточки, не отправленные критику (детерминированно подтверждены).
    'critic_skipped': report?.criticSkipped ?? 0,
    'critic_skip_deterministic': config.skipCritic,
    // R-INJ (W1.3): фактические значения швов; `explicit` = передан явно.
    'concurrency': config.unitConcurrency ?? kUnitGenerationConcurrency,
    // S2-R2: упаковка юнитов. `packs`/`unrouted`/`order_violations` — из
    // существующего крючка `GenerationAuditLog` (строка `_auditPacking`).
    'pack': <String, Object?>{
      'enabled': config.unitPacking != null,
      'limits': config.unitPacking == null
          ? null
          : <String, Object?>{
              'max_units': config.unitPacking!.maxUnits,
              'max_cards': config.unitPacking!.maxCards,
              'max_material_tokens': config.unitPacking!.maxMaterialTokens,
            },
      'packs': packAudit.packs,
      'unrouted': packAudit.unrouted,
      'order_violations': packAudit.orderViolations,
      'over_quota_dropped': packAudit.overQuotaDropped,
      'pack_unsafe': packAudit.packUnsafe,
      'multi_unit_calls': multiUnitCalls,
      'source': 'audit_packing + transport.unit_ids',
    },
    'round_limits': <String, Object?>{
      'max_rounds':
          config.roundLimits?.maxRounds ??
          GenerationRoundLoop.maxRoundsFor(config.cards),
      'top_up_cap':
          config.roundLimits?.topUpCap ??
          GenerationRoundLoop.topUpPerRoundCapFor(config.cards),
      'redistribute':
          config.roundLimits?.redistribute ??
          GenerationRoundLoop.maxRedistributionsPerWave,
      'gen_calls_per_wave':
          config.roundLimits?.genCallsPerWave ??
          GenerationRoundLoop.maxGeneratorCallsPerWave,
      'explicit': config.roundLimits != null,
    },
    'acceptance_options': <String, Object?>{
      'trivia': config.acceptanceFilter?.triviaEnabled ?? true,
      'near_dup': config.acceptanceFilter?.nearDuplicateEnabled ?? true,
      'explicit': config.acceptanceFilter != null,
    },
    'image_limits': <String, Object?>{
      'max_document_images_per_unit':
          config.imageLimits?.maxDocumentImagesPerUnit ??
          kMaxDocumentImagesPerUnit,
      'max_cross_document_images_per_unit':
          config.imageLimits?.maxCrossDocumentImagesPerUnit ??
          kMaxCrossDocumentImagesPerUnit,
      'explicit': config.imageLimits != null,
    },
    'seed': config.seed,
    'bad_ratios': <String, double>{
      'trivia': config.badTrivia,
      'near_dup': config.badNearDup,
      'answer_in_front': config.badAnswerInFront,
      'schema': config.badSchema,
    },
    'currency': 'CNY',
    'price_table_version': kPriceTableVersion,
    'tariffs_seen': <String>{
      for (final Map<String, Object?> call in transport.calls)
        call['tariff']! as String,
    }.toList(),
    'cache_hit_est': 0,
    'cache_note':
        'prompt_cache_hit_tokens адаптер не читает (A2.0/G2) — hit=0, '
        'пометка cache:estimated; ОЦЕНКА (offline)',
    'prefix_scope': 'user_first_4k',
    'calls': transport.callCount,
    'calls_by_type': transport.callsByType,
    'tokens_in': transport.inputTokens,
    'tokens_out': transport.outputTokens,
    'cost_cny': transport.costCny,
    'wall_s': wallSeconds,
    'first_card_s': firstCardAt == null
        ? null
        : firstCardAt.difference(startedAt).inMicroseconds / 1e6,
    'status': result.status.name,
    'accepted': result.cards.length,
    'requested': report?.requested ?? config.cards,
    'rounds': report?.passes ?? 0,
    'wave_unobservable': true,
    'cards_calls_per_unit': cardsCalls,
    'cards_calls_note':
        'M1: rounds = report.passes (раунды P4); номер волны наружу не выходит '
        '(A2.0/G9), поэтому cards_calls_per_unit — партии и добор юнита, а не '
        'волны; wave в jsonl = null + wave_unobservable. R11: упакованный '
        'вызов учитывается каждому юниту из unit_ids (pack_size > 1)',
    'units': units.length,
    'unit_coverage': <Map<String, Object?>>[
      if (report != null)
        for (final UnitCoverage coverage in report.unitCoverage)
          <String, Object?>{
            'unit_id': coverage.unitId,
            'planned': coverage.planned,
            'accepted': coverage.accepted,
          },
    ],
    'acceptance_by_stage': <String, Object?>{
      'schema_or_structure_dropped': structureDropped,
      'trivia_dropped': triviaDropped,
      'answer_in_front_dropped': answerInFrontDropped,
      'near_duplicate_dropped': nearDuplicateDropped,
      'excerpt_not_in_unit_dropped': result.excerptNotInUnitDropped,
      'cross_unit_leak': result.crossUnitLeak,
      'critic_rejected': criticRejected,
      'total_rejected': totalRejected,
      'stage_exercised': <String, bool>{
        'schema_or_structure': structureDropped > 0,
        'trivia': triviaDropped > 0,
        'answer_in_front': answerInFrontDropped > 0,
        'near_duplicate': nearDuplicateDropped > 0,
        'provenance': provenanceDropped > 0,
        'critic': criticRejected > 0,
      },
      'note':
          'schema_or_structure — остаток rejectedCards после известных причин '
          '(GenerationRunResult не отдаёт отдельный счётчик); stage_exercised '
          '= false означает «стадия не упражнялась», а не «механизм не нужен»',
    },
    'run_result': <String, Object?>{
      'tokens_used': result.tokensUsed,
      'report_requests': report?.requests ?? 0,
      'report_passes': report?.passes ?? 0,
      'report_invalid': report?.invalid ?? 0,
      'unfilled_slots': report?.unfilledSlots ?? 0,
      'shortfall_reasons': <String, int>{
        if (report != null)
          for (final MapEntry<Object, int> e in report.shortfallReasons.entries)
            e.key.toString(): e.value,
      },
    },
    'transport_vs_result_tokens': <String, Object?>{
      'transport_total': transport.inputTokens + transport.outputTokens,
      'result_tokens_used': result.tokensUsed,
      'note':
          'G1: tokensByStage несёт только стадию generating; токены критика в '
          'результат не попадают — разница и есть цена критика (A2.0/G1)',
    },
    'unsupported': unsupported,
    'audit_lines': auditLines.take(60).toList(),
    'calls_detail': transport.calls,
  };

  final Directory outDir = Directory(config.outDir);
  if (!outDir.existsSync()) outDir.createSync(recursive: true);
  final String jsonPath = '${outDir.path}/$runId.json';
  final String jsonlPath = '${outDir.path}/$runId.jsonl';
  final String csvPath = '${outDir.path}/summary.csv';
  File(jsonlPath)
      .writeAsStringSync('${transport.calls.map(jsonEncode).join('\n')}\n');
  File(jsonPath)
      .writeAsStringSync(const JsonEncoder.withIndent('  ').convert(summary));
  _appendCsv(csvPath, summary, transport.costCny, cardsCalls);
  await database.close();
  return BenchOutcome(
    runId: runId,
    jsonPath: jsonPath,
    jsonlPath: jsonlPath,
    csvPath: csvPath,
    summary: summary,
    calls: transport.calls,
    result: result,
    unsupported: unsupported,
    wallSeconds: wallSeconds,
    firstCardSeconds: summary['first_card_s'] as double?,
  );
}

/// id прогона: сценарий, режим, заказ, seed, UTC-штамп, метка.
String _runIdOf(BenchConfig config) {
  final DateTime now = DateTime.now().toUtc();
  String two(int value) => value.toString().padLeft(2, '0');
  final String stamp =
      '${now.year}${two(now.month)}${two(now.day)}'
      'T${two(now.hour)}${two(now.minute)}${two(now.second)}Z';
  return '${config.scenario}-offline-c${config.cards}-s${config.seed}'
      '-${config.tag}-$stamp';
}

/// Дозапись строки в `bench/summary.csv` (заголовок — при первом прогоне).
void _appendCsv(
  String path,
  Map<String, Object?> summary,
  double cost,
  Map<String, int> cardsCalls,
) {
  final File file = File(path);
  if (!file.existsSync()) {
    file.writeAsStringSync(
      'run_id,ts,scenario,mode,cards,model,prompt,critic,concurrency,calls,'
      'tokens_in,tokens_out,cache_hit_est,cost_cny,wall_s,first_card_s,'
      'accepted,rounds,notes\n',
    );
  }
  final Object? firstCard = summary['first_card_s'];
  // M1: `cards_calls=` вместо `waves=`: это партии/добор, а не номер волны.
  final int maxCardsCalls = cardsCalls.values.fold<int>(0, math.max);
  final String notes =
      'units=${summary['units']};status=${summary['status']};'
      'cards_calls=$maxCardsCalls;'
      'packs=${(summary['pack']! as Map<String, Object?>)['packs']};'
      'multi_unit_calls=${(summary['pack']! as Map<String, Object?>)['multi_unit_calls']};'
      'unsupported=${(summary['unsupported']! as Map<String, String>).keys.join('|')}';
  file.writeAsStringSync(
    '${<String>['${summary['run_id']}', '${summary['ts']}', '${summary['scenario']}', '${summary['mode']}', '${summary['cards_requested']}', '${summary['model']}', '${summary['prompt']}', '${summary['critic']}', '${summary['concurrency']}', '${summary['calls']}', '${summary['tokens_in']}', '${summary['tokens_out']}', '0', cost.toStringAsFixed(10), (summary['wall_s']! as double).toStringAsFixed(3), firstCard is double ? firstCard.toStringAsFixed(3) : '', '${summary['accepted']}', '${summary['rounds']}', notes.replaceAll(',', ';')].join(',')}\n',
    mode: FileMode.append,
  );
}

/// Флаг пытались переключить (значение ≠ прод-дефолт) → он `unsupported`.
bool _requested(BenchConfig config, String flag) {
  final String? value = config.rawFlags[flag];
  if (value == null) return false;
  final String normalized = value.trim().toLowerCase();
  return normalized != 'default' && normalized != 'on' && normalized != 'prod';
}

/// Юниты записи вызова: `unit_ids` (R11) с откатом на одиночный `unit_id`.
List<String> _unitIdsOfCall(Map<String, Object?> call) {
  final Object? ids = call['unit_ids'];
  if (ids is List) {
    return <String>[
      for (final Object? id in ids)
        if (id is String && id.isNotEmpty) id,
    ];
  }
  final Object? single = call['unit_id'];
  return single is String && single.isNotEmpty
      ? <String>[single]
      : const <String>[];
}

/// true — запись вызова относится к генерации карточек (партия/добор).
bool _isCardsCall(Map<String, Object?> call) =>
    call['call_type'] == 'cards' || call['call_type'] == 'retry';
