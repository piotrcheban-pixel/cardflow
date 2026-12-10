/// R-INJ (W1.3): необязательные швы P-пути (`roundLimits`, `unitConcurrency`,
/// `acceptanceFilter`, `imageLimits`).
///
/// Дефолт каждого шва — текущая константа/формула, поэтому S1/50 остаётся
/// `¥0.199770`, `calls=5`, `accepted 50/50`. Выключение стадий видно
/// счётчиками `GenerationRunResult`. Bench-кейсы включаются `TEZO_BENCH=1`
/// (как `test/orch3/cost_bench_smoke_test.dart`): без него обычный прогон
/// не пишет артефакты в `orchestration/orch3/bench/`.
library;

import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:tezo/api/generation/generation_p_path.dart';
import 'package:tezo/api/generation/payload_card_caller.dart';
import 'package:tezo/api/parsers/txt_parser.dart';
import 'package:tezo/data/db/app_database.dart';
import 'package:tezo/data/generation/drift_generation_run_store.dart';
import 'package:tezo/domain/generation/generated_card.dart';
import 'package:tezo/domain/generation/generation_provider.dart';
import 'package:tezo/domain/generation/generation_request.dart';
import 'package:tezo/domain/generation/generation_result.dart';
import 'package:tezo/domain/generation/generation_run.dart';
import 'package:tezo/domain/generation/ports.dart';
import 'package:tezo/domain/text/parsed_document.dart';

import '../../tool/orch3/cost_bench/bench.dart';
import '../helpers/distinct_questions.dart';
import '../helpers/generation_fakes.dart';

void main() {
  const bool benchEnabled = String.fromEnvironment('TEZO_BENCH') == '1';
  late AppDatabase database;

  setUp(() {
    database = AppDatabase.inMemory();
  });

  tearDown(() async {
    await database.close();
  });

  test('unitConcurrency доходит до UnitCardsGenerator: пик = лимиту', () async {
    Future<int> peak(int? concurrency) async {
      final _ConcurrencyProbeCaller caller = _ConcurrencyProbeCaller();
      final GenerationPPathRunner runner = GenerationPPathRunner(
        caller: caller,
        runStore: DriftGenerationRunStore(database),
        clock: const _FixedClock(),
        unitConcurrency: concurrency,
      );
      await runner.run(
        GenerationRunRequest(
          documents: <ParsedDocument>[await _fixture()],
          account: testProviderAccount(modelId: 'deepseek-chat'),
          deckName: 'R-INJ',
          requestedCards: 30,
        ),
        runId: 'run-inj-conc-${concurrency ?? 'prod'}',
      );
      return caller.peakInFlight;
    }

    expect(await peak(1), 1, reason: 'лимит 1 — строго последовательно');
    expect(await peak(2), 2, reason: 'лимит 2 — ровно два запроса в полёте');
    expect(
      await peak(null),
      greaterThan(2),
      reason:
          'дефолт — kUnitGenerationConcurrency (3); 30 карточек дают '
          'достаточно паков, чтобы лимит был виден и в упакованном пути',
    );
  });

  test(
    'S1/50: явные дефолты R-INJ не меняют calls/tokens/cost (gen-ru-v14)',
    () async {
      final BenchOutcome base = await runCostBench(_config('w13base'));
      final BenchOutcome injected = await runCostBench(
        _config('w13inj', <String, String>{'CB_INJECT_DEFAULTS': '1'}),
      );
      _log('base', base);
      _log('inj', injected);

      // gen-ru-v14: системный промпт короче v13, поэтому вход/цена другие;
      // число вызовов S1 не меняется упаковкой (один юнит = пак из одного).
      expect(base.callCount, 5);
      expect(base.costCny, closeTo(0.182745, 1e-9));
      expect(base.tokensIn, 99993);
      expect(base.tokensOut, 20688);
      expect(base.result.cards, hasLength(50));
      expect(base.summary['round_limits'], containsPair('explicit', false));
      expect(injected.summary['round_limits'], containsPair('explicit', true));
      expect(injected.summary['acceptance_options'], contains('explicit'));

      expect(injected.callCount, base.callCount);
      expect(injected.tokensIn, base.tokensIn);
      expect(injected.tokensOut, base.tokensOut);
      expect(injected.costCny, closeTo(base.costCny, 1e-12));
      expect(injected.result.cards, hasLength(base.result.cards.length));
    },
    skip: benchEnabled ? null : 'TEZO_BENCH не задан',
    timeout: const Timeout(Duration(minutes: 6)),
  );

  test(
    'CB_TRIVIA/CB_NEARDUP off: 0 счётчиков; с CB_BAD_* — больше нуля',
    () async {
      final BenchOutcome off = await runCostBench(
        _config('w13off', <String, String>{
          'CB_BAD_TRIVIA': '0.2',
          'CB_BAD_NEARDUP': '0.2',
          'CB_TRIVIA': 'off',
          'CB_NEARDUP': 'off',
        }),
      );
      final BenchOutcome on = await runCostBench(
        _config('w13on', <String, String>{
          'CB_BAD_TRIVIA': '0.2',
          'CB_BAD_NEARDUP': '0.2',
        }),
      );
      _log('off', off);
      _log('on', on);

      expect(off.summary['acceptance_options'], containsPair('trivia', false));
      expect(
        off.summary['acceptance_options'],
        containsPair('near_dup', false),
      );
      expect(off.result.triviaDropped, 0);
      expect(off.result.duplicatesRemoved, 0);
      expect(on.result.triviaDropped, greaterThan(0));
      expect(on.result.duplicatesRemoved, greaterThan(0));
    },
    skip: benchEnabled ? null : 'TEZO_BENCH не задан',
    timeout: const Timeout(Duration(minutes: 6)),
  );

  test(
    'S2/50: упаковка юнитов (прод-дефолт) снижает cards-вызовы и цену',
    () async {
      final BenchOutcome base = await runCostBench(
        _scenarioConfig('S2', 'r2s2base', <String, String>{'CB_PACK': '0'}),
      );
      final BenchOutcome packed = await runCostBench(
        _scenarioConfig('S2', 'r2s2pack', <String, String>{'CB_PACK': '1'}),
      );
      _log('s2base', base);
      _log('s2pack', packed);

      final Map<String, int> baseByType =
          base.summary['calls_by_type']! as Map<String, int>;
      final Map<String, int> packedByType =
          packed.summary['calls_by_type']! as Map<String, int>;
      final int baseCards = baseByType['cards'] ?? 0;
      final int packedCards = packedByType['cards'] ?? 0;
      final Map<String, Object?> pack =
          packed.summary['pack']! as Map<String, Object?>;
      // S2-R2 §9.3: 125 → 51 вызовов на этапе 1 (упаковка карточек), цену
      // ограничивает DoD; критика упаковывает отдельный этап (S2-R3).
      expect(base.callCount, 125);
      expect(baseCards, greaterThanOrEqualTo(80));
      expect(
        packed.callCount,
        lessThanOrEqualTo(55),
        reason: 'DoD этапа 1: S2 offline calls <= 55',
      );
      expect(
        packedCards,
        lessThanOrEqualTo(13),
        reason: 'S2-R2 §9.3: 83 cards-вызова → не больше 13',
      );
      expect(packed.costCny, lessThan(base.costCny));
      expect(packed.costCny, lessThanOrEqualTo(0.45));
      expect(pack, containsPair('enabled', true));
      expect(pack, containsPair('pack_unsafe', false));
      expect(
        (pack['packs']! as int),
        greaterThan(0),
        reason: 'стенд видит паки (packs/unit_ids)',
      );
      expect(
        (pack['multi_unit_calls']! as int),
        greaterThan(0),
        reason: 'вызовы с несколькими юнитами в jsonl (unit_ids)',
      );
      expect(
        (pack['unrouted']! as int),
        0,
        reason: 'маршрутизация S2 без неподтверждённых цитат',
      );
      expect(packed.result.crossUnitLeak, 0, reason: 'GH-02: утечки нет');
      expect(
        packed.result.cards.length,
        greaterThanOrEqualTo(base.result.cards.length - 1),
        reason: 'упаковка не ухудшает принятое (S2-R2 §9.3)',
      );
    },
    skip: benchEnabled ? null : 'TEZO_BENCH не задан',
    timeout: const Timeout(Duration(minutes: 6)),
  );

  test(
    'CB_MAX_ROUNDS=1: одна волна, остаток честный недобор',
    () async {
      final BenchOutcome limited = await runCostBench(
        _config('w13lim', <String, String>{
          'CB_BAD_TRIVIA': '0.2',
          'CB_MAX_ROUNDS': '1',
          'CB_CONCURRENCY': '1',
        }),
      );
      _log('lim', limited);

      expect(limited.summary['round_limits'], containsPair('max_rounds', 1));
      expect(limited.summary['round_limits'], contains('top_up_cap'));
      expect(limited.summary['concurrency'], 1);
      expect(limited.summary['rounds'], 1);
      expect(limited.result.cards.length, lessThan(50));
    },
    skip: benchEnabled ? null : 'TEZO_BENCH не задан',
    timeout: const Timeout(Duration(minutes: 6)),
  );
}

/// S1/50 без дополнительных флагов: сценарий как в COST_BASELINE B1.
BenchConfig _config(String tag, [Map<String, String> extra = const {}]) {
  return BenchConfig.fromEnvironment(<String, String>{
    'CB_SCENARIO': 'S1',
    'CB_CARDS': '50',
    'CB_TAG': tag,
    ...extra,
  });
}

/// Любой сценарий стенда (S2) с флагами: для A/B упаковки.
BenchConfig _scenarioConfig(
  String scenario,
  String tag, [
  Map<String, String> extra = const {},
]) {
  return BenchConfig.fromEnvironment(<String, String>{
    'CB_SCENARIO': scenario,
    'CB_CARDS': '50',
    'CB_TAG': tag,
    ...extra,
  });
}

void _log(String tag, BenchOutcome outcome) {
  // ignore: avoid_print
  print(
    'R-INJ $tag ${outcome.runId} calls=${outcome.callCount} '
    'tokens_in=${outcome.tokensIn} tokens_out=${outcome.tokensOut} '
    'cost_cny=${outcome.costCny.toStringAsFixed(9)} '
    'accepted=${outcome.result.cards.length}/50 '
    'trivia=${outcome.result.triviaDropped} '
    'near_dup=${outcome.result.duplicatesRemoved} '
    'json=${outcome.jsonPath}',
  );
}

Future<ParsedDocument> _fixture() async {
  final Uint8List bytes = File('test/fixtures/documents/lab_works_extract.txt')
      .readAsBytesSync();
  return const TxtParser().parse(bytes, fileName: 'lab_works_extract.txt');
}

/// Считает одновременные вызовы модели: доказывает проводку конкурентности.
final class _ConcurrencyProbeCaller implements PayloadCardCaller {
  int inFlight = 0;
  int peakInFlight = 0;
  int _sequence = 0;

  @override
  String get promptVersion => 'gen-ru-v13';

  @override
  Future<GenerationResult> generate(
    GenerationRequest request, {
    CancelToken? cancelToken,
    CardPayloadSink? payloadSink,
  }) async {
    inFlight++;
    if (inFlight > peakInFlight) peakInFlight = inFlight;
    // Пауза держит запрос «в полёте», чтобы параллельные вызовы перекрылись.
    await Future<void>.delayed(const Duration(milliseconds: 5));
    inFlight--;

    final String excerpt = _excerptOf(request.materialsText);
    final List<Map<String, Object?>> cards = <Map<String, Object?>>[
      for (var index = 0; index < request.limit; index++)
        <String, Object?>{
          'front': distinctQuestion(_sequence++),
          'back': distinctAnswer(_sequence),
          'card_type': 'basic',
          'source_excerpt': excerpt,
        },
    ];
    payloadSink?.call(cards, null);
    return GenerationResult(
      provider: GenerationProvider.openai,
      model: request.account.modelId,
      promptVersion: promptVersion,
      cards: const <GeneratedCard>[],
      usage: const TokenUsage(
        promptTokens: 100,
        completionTokens: 50,
        totalTokens: 150,
      ),
    );
  }

  /// Цитата — тело юнита из материалов (после заголовка `## [id]`).
  static String _excerptOf(String materials) {
    final List<String> lines = materials.split('\n');
    final int heading = lines.indexWhere(
      (String line) => line.trimLeft().startsWith('## ['),
    );
    final String body = (heading >= 0 ? lines.sublist(heading + 1) : lines)
        .join('\n')
        .trim();
    return body.length <= 400 ? body : body.substring(0, 400);
  }
}

/// Фиксированные часы прогона.
class _FixedClock implements Clock {
  const _FixedClock();

  @override
  DateTime now() => DateTime.utc(2026, 12, 10, 12);
}
