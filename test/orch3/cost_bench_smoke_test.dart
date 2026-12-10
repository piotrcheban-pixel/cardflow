/// Стенд A2.1 — вертикальный срез S1 + дешёвый smoke.
///
/// Bench-режим включается **явно** и изолирован от общего прогона (M3):
/// ```
/// fvm flutter test test/orch3/cost_bench_smoke_test.dart --no-pub \
///   --dart-define=TEZO_BENCH=1 --dart-define=CB_...
/// ```
/// Без `TEZO_BENCH=1` тест пропускается: артефакты в `orchestration/orch3/bench/`
/// не пишутся, `lib/` не сверяется. `@Tags(['bench'])` — чтобы набор можно было
/// выбрать/исключить тегом.
///
/// Доказывает: транспорт реально вызывается, jsonl пишется на каждый вызов,
/// цена в ¥ считается по `baseline/pricing_notes.md`, три источника цены
/// (jsonl / json / csv) сходятся, `wave` не выдумывается (M1), `prefix_scope`
/// относится к user-сообщению (M2), доли «плохих» карточек реально упражняют
/// стадии приёмки (M4), прод-`lib/` не изменён.
@Tags(<String>['bench'])
library;

import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../tool/orch3/cost_bench/bench.dart';
import '../../tool/orch3/cost_bench/pricing.dart';

/// Поля, обязательные в каждой строке jsonl (DoD п.2 брифа A2.1 + M1/M2).
const List<String> kCallFields = <String>[
  'run_id',
  'call_seq',
  'call_type',
  'wave',
  'wave_unobservable',
  'unit_id',
  'input_tokens_est',
  'image_parts',
  'image_bytes',
  'max_tokens',
  'output_tokens',
  'prefix_sha256_first_4k',
  'prefix_scope',
  'started_at',
  'latency_ms',
  'currency',
  'tariff',
  'cost_cny',
  'price_table_version',
];

const Set<String> kCallTypes = <String>{
  'cards',
  'critic',
  'critic_recheck',
  'intent',
  'understanding',
  'knowledge_map',
  'image_classifier',
  'image_query',
  'retry',
  'salvage',
};

/// Стадия → счётчик в `acceptance_by_stage` (M4).
const Map<String, String> kStageCounters = <String, String>{
  'schema_or_structure': 'schema_or_structure_dropped',
  'trivia': 'trivia_dropped',
  'answer_in_front': 'answer_in_front_dropped',
  'near_duplicate': 'near_duplicate_dropped',
};

void main() {
  const bool benchEnabled = String.fromEnvironment('TEZO_BENCH') == '1';
  const String scenario = String.fromEnvironment(
    'CB_SCENARIO',
    defaultValue: 'S1',
  );
  const String cards = String.fromEnvironment('CB_CARDS', defaultValue: '');
  const String tag = String.fromEnvironment('CB_TAG', defaultValue: 'smoke');
  // `\u0000unset` — флаг не передан; `CB_WISHES=` — «без пожеланий».
  const String wishes = String.fromEnvironment(
    'CB_WISHES',
    defaultValue: '\u0000unset',
  );
  const String critic = String.fromEnvironment('CB_CRITIC', defaultValue: '');
  const String prompt = String.fromEnvironment('CB_PROMPT', defaultValue: '');
  // S2-R2: упаковка юнитов (дефолт стенда — прод-дефолт: включена).
  const String pack = String.fromEnvironment('CB_PACK', defaultValue: '');
  const String packUnits = String.fromEnvironment(
    'CB_PACK_UNITS',
    defaultValue: '',
  );
  const String packCards = String.fromEnvironment(
    'CB_PACK_CARDS',
    defaultValue: '',
  );
  const String packMaterial = String.fromEnvironment(
    'CB_PACK_MATERIAL',
    defaultValue: '',
  );
  // M4: доли «плохих» карточек (0…1) передаются снаружи, не впрыскиваются тестом.
  const String badTrivia = String.fromEnvironment(
    'CB_BAD_TRIVIA',
    defaultValue: '',
  );
  const String badNearDup = String.fromEnvironment(
    'CB_BAD_NEARDUP',
    defaultValue: '',
  );
  const String badAnswerInFront = String.fromEnvironment(
    'CB_BAD_ANSWER_IN_FRONT',
    defaultValue: '',
  );
  const String badSchema = String.fromEnvironment(
    'CB_BAD_SCHEMA',
    defaultValue: '',
  );
  // S3-A3: `CB_SKIP_CRITIC=0` — A/B «пропуск выключен» (как до A3).
  const String skipCritic = String.fromEnvironment(
    'CB_SKIP_CRITIC',
    defaultValue: '',
  );

  test(
    'offline-срез: реальный P-путь, jsonl на каждый вызов, цена в ¥',
    () async {
      final Map<String, String> defines = <String, String>{
        'CB_SCENARIO': scenario,
        'CB_TAG': tag,
      };
      void pass(String key, String value) {
        if (value.isNotEmpty) defines[key] = value;
      }

      pass('CB_CARDS', cards);
      pass('CB_CRITIC', critic);
      pass('CB_PROMPT', prompt);
      pass('CB_PACK', pack);
      pass('CB_PACK_UNITS', packUnits);
      pass('CB_PACK_CARDS', packCards);
      pass('CB_PACK_MATERIAL', packMaterial);
      pass('CB_BAD_TRIVIA', badTrivia);
      pass('CB_BAD_NEARDUP', badNearDup);
      pass('CB_BAD_ANSWER_IN_FRONT', badAnswerInFront);
      pass('CB_BAD_SCHEMA', badSchema);
      pass('CB_SKIP_CRITIC', skipCritic);
      if (wishes != '\u0000unset') defines['CB_WISHES'] = wishes;
      final BenchOutcome outcome = await runCostBench(
        BenchConfig.fromEnvironment(defines),
      );

      // Прогон прошёл через настоящий P-путь.
      expect(outcome.callCount, greaterThan(0), reason: 'транспорт вызывался');
      expect(outcome.result.report, isNotNull, reason: 'отчёт P-пути');
      expect(outcome.result.cards, isNotEmpty, reason: 'карточки приняты');
      expect(outcome.result.report!.unitCoverage, isNotEmpty);

      // jsonl: строка на КАЖДЫЙ вызов, все поля, цена пересчитывается по таблице.
      final List<String> lines = File(outcome.jsonlPath)
          .readAsLinesSync()
          .where((String line) => line.trim().isNotEmpty)
          .toList();
      expect(lines.length, outcome.callCount, reason: '1 строка = 1 вызов');
      double sumJsonl = 0;
      int sumIn = 0;
      int sumOut = 0;
      final Set<String> prefixes = <String>{};
      for (final String line in lines) {
        final Map<String, Object?> record =
            jsonDecode(line) as Map<String, Object?>;
        for (final String field in kCallFields) {
          expect(record, contains(field), reason: 'поле $field в jsonl');
        }
        expect(record['currency'], 'CNY');
        expect(record['run_id'], outcome.runId);
        expect(kCallTypes, contains(record['call_type']));
        // M1: партия внутри раунда — не волна; номер раунда не наблюдаем.
        expect(record['wave'], isNull, reason: 'M1: wave не выдумывается');
        expect(record['wave_unobservable'], isTrue);
        // M2: хеш начала user-сообщения, а не `system + user`.
        expect(record['prefix_scope'], 'user_first_4k');
        final String prefix = record['prefix_sha256_first_4k']! as String;
        expect(prefix, hasLength(64));
        prefixes.add(prefix);
        final double callCost = (record['cost_cny']! as num).toDouble();
        final String tariff = record['tariff']! as String;
        expect(
          callCost,
          closeTo(
            costCnyOf(
              inputTokens: record['input_tokens_est']! as int,
              cacheHitTokens: 0,
              outputTokens: record['output_tokens']! as int,
              price: priceForTariff(
                tariff == 'peak' ? BenchTariff.peak : BenchTariff.offPeak,
              ),
            ),
            1e-12,
          ),
          reason: 'цена строки = таблица pricing_notes §1',
        );
        expect(callCost, greaterThan(0));
        sumJsonl += callCost;
        sumIn += record['input_tokens_est']! as int;
        sumOut += record['output_tokens']! as int;
      }
      expect(
        sumJsonl,
        closeTo(outcome.costCny, 1e-9),
        reason: 'сумма jsonl = ¥',
      );
      expect(sumIn, outcome.tokensIn);
      expect(sumOut, outcome.tokensOut);

      // json и csv: та же цена/заказ/принятое, переименованные поля M1.
      final Map<String, Object?> summary = jsonDecode(
        File(outcome.jsonPath).readAsStringSync(),
      ) as Map<String, Object?>;
      expect((summary['cost_cny']! as num).toDouble(), closeTo(sumJsonl, 1e-9));
      expect(summary['currency'], 'CNY');
      expect(summary['calls'], outcome.callCount);
      expect(summary['prefix_scope'], 'user_first_4k');
      expect(summary['wave_unobservable'], isTrue);
      expect(
        summary.containsKey('waves_observed'),
        isFalse,
        reason: 'M1: waves_observed переименовано в cards_calls_per_unit',
      );
      final Map<String, Object?> cardsCalls =
          summary['cards_calls_per_unit']! as Map<String, Object?>;
      expect(cardsCalls, isNotEmpty);
      for (final Object? value in cardsCalls.values) {
        expect(value, isA<int>());
        expect(value! as int, greaterThan(0));
      }
      final List<String> csv = File(outcome.csvPath).readAsLinesSync();
      final List<String> header = csv.first.split(',');
      final List<String> last = csv.last.split(',');
      expect(
        double.parse(last[header.indexOf('cost_cny')]),
        closeTo(sumJsonl, 1e-9),
        reason: 'строка summary.csv',
      );
      expect(last[header.indexOf('run_id')], outcome.runId);
      expect(
        int.parse(last[header.indexOf('accepted')]),
        outcome.result.cards.length,
      );
      final String notes = last[header.indexOf('notes')];
      expect(notes, contains('cards_calls='));
      expect(notes, isNot(contains('waves=')), reason: 'M1: csv notes');

      // Классификация: cards есть; m1 — фактический критик и запрошенный рядом.
      final Map<String, int> byType =
          outcome.summary['calls_by_type']! as Map<String, int>;
      expect(byType, contains('cards'));
      expect(summary['critic'], anyOf('off', 'v3'));
      expect(summary, contains('critic_requested'));
      expect(summary, contains('critic_skipped'));
      expect(summary, contains('critic_skip_deterministic'));
      final int criticSkipped = summary['critic_skipped']! as int;
      final bool criticRan = byType.keys.any(
        (String type) => type == 'critic' || type == 'critic_recheck',
      );
      if ((summary['cards_requested']! as int) >= 15 &&
          summary['critic'] != 'off' &&
          criticSkipped == 0) {
        expect(byType, contains('critic'));
      }
      if (summary['critic'] == 'off') {
        expect(criticRan, isFalse);
      }
      expect(
        criticSkipped,
        greaterThanOrEqualTo(0),
        reason: 'S3-A3: метрика пропуска отдаётся в сводке',
      );
      expect(
        outcome.calls.any(
          (Map<String, Object?> call) => call['unit_id'] != null,
        ),
        isTrue,
        reason: 'вызовы подписаны юнитом плана',
      );
      // M2: user-префикс различает типы запросов (а не одинаков у всех из-за
      // system-промпта, как было до r2).
      if (byType.containsKey('cards') && criticRan) {
        expect(
          prefixes.length,
          greaterThanOrEqualTo(2),
          reason: 'M2: у cards и critic разные user-префиксы',
        );
      }

      // M4: стадии приёмки. Счётчик и маркер `stage_exercised` согласованы;
      // переданная снаружи доля обязана дать ненулевой счётчик.
      final Map<String, Object?> acceptance =
          summary['acceptance_by_stage']! as Map<String, Object?>;
      final Map<String, Object?> exercised =
          acceptance['stage_exercised']! as Map<String, Object?>;
      for (final MapEntry<String, String> stage in kStageCounters.entries) {
        final int count = acceptance[stage.value]! as int;
        expect(count, greaterThanOrEqualTo(0));
        expect(
          exercised[stage.key],
          count > 0,
          reason: 'M4: stage_exercised=${stage.key} ↔ ${stage.value}',
        );
      }
      void expectStage(String share, String stage) {
        if ((double.tryParse(share) ?? 0) > 0) {
          expect(
            acceptance[kStageCounters[stage]]! as int,
            greaterThan(0),
            reason: 'M4: доля $stage=$share упражнила стадию',
          );
          expect(exercised[stage], isTrue);
        }
      }

      expectStage(badTrivia, 'trivia');
      expectStage(badNearDup, 'near_duplicate');
      expectStage(badAnswerInFront, 'answer_in_front');
      expectStage(badSchema, 'schema_or_structure');

      // Честный реестр unsupported: каждая причина — с file:line (реестр
      // проверяется отдельным юнит-тестом `unsupported_registry_test.dart`, m2).
      for (final MapEntry<String, String> entry
          in outcome.unsupported.entries) {
        expect(entry.value, contains('.dart:'), reason: 'причина ${entry.key}');
      }

      // m4: first_card_s — время до ОТВЕТА первого cards-вызова, поэтому не
      // больше всего времени прогона.
      expect(outcome.firstCardSeconds, isNotNull);
      expect(
        outcome.firstCardSeconds!,
        lessThanOrEqualTo(outcome.wallSeconds + 1e-9),
        reason: 'm4: first_card_s ≤ wall_s',
      );

      // Цена — ОЦЕНКА offline: тариф, версия таблицы, cache hit = 0.
      expect(outcome.summary['price_table_version'], kPriceTableVersion);
      expect(outcome.summary['cache_hit_est'], 0);
      expect(outcome.summary['tariffs_seen'], isNotEmpty);

      // Прод-lib/ не изменён (сверка с базовой линией ORCH3).
      _expectLibUnchanged();

      // ignore: avoid_print
      print(
        'BENCH ${outcome.runId} calls=${outcome.callCount} by_type=$byType '
        'tokens_in=${outcome.tokensIn} tokens_out=${outcome.tokensOut} '
        'cost_cny=${outcome.costCny.toStringAsFixed(9)} '
        'wall_s=${outcome.wallSeconds.toStringAsFixed(3)} '
        'first_card_s=${outcome.firstCardSeconds?.toStringAsFixed(3)} '
        'accepted=${outcome.result.cards.length}/${outcome.summary['requested']} '
        'units=${outcome.summary['units']} rounds=${outcome.summary['rounds']} '
        'cards_calls=${outcome.summary['cards_calls_per_unit']} '
        'acceptance=${outcome.summary['acceptance_by_stage']} '
        'json=${outcome.jsonPath} csv=${outcome.csvPath}',
      );
    },
    skip: benchEnabled ? null : 'TEZO_BENCH не задан',
    timeout: const Timeout(Duration(minutes: 6)),
  );
}

/// `lib/` побайтово равен `orchestration/orch3/baseline/hashes_start.csv`.
///
/// Worktree ORCH3 стартовал грязным (`baseline/status.txt`), поэтому «нулевой
/// diff» проверяется по хешам базовой линии: ни один файл `lib/` не изменён и
/// новых нет. ~0,1 с на 472 файла. m5: без базовой линии тест **падает** (а не
/// молчит): в bench-режиме гарантия обязана быть проверяемой.
void _expectLibUnchanged() {
  final File baseline = File('orchestration/orch3/baseline/hashes_start.csv');
  expect(
    baseline.existsSync(),
    isTrue,
    reason: 'm5: bench-режим требует baseline/hashes_start.csv',
  );
  final RegExp row = RegExp(r'^"([^"]+)","([0-9A-F]{64})"');
  final Map<String, String> expected = <String, String>{};
  for (final String line in baseline.readAsLinesSync().skip(1)) {
    final RegExpMatch? match = row.firstMatch(line);
    if (match != null && match.group(1)!.startsWith('lib/')) {
      expected[match.group(1)!] = match.group(2)!;
    }
  }
  expect(expected, isNotEmpty, reason: 'базовая линия содержит lib/');
  final Map<String, String> actual = <String, String>{
    for (final FileSystemEntity entity in Directory(
      'lib',
    ).listSync(recursive: true))
      if (entity is File)
        entity.path.replaceAll(r'\', '/'): sha256
            .convert(entity.readAsBytesSync())
            .toString()
            .toUpperCase(),
  };
  expect(
    <String>[
      for (final MapEntry<String, String> e in expected.entries)
        if (actual[e.key] != e.value) e.key,
    ],
    isEmpty,
    reason: 'изменённые файлы lib/',
  );
  expect(
    <String>[
      for (final String path in actual.keys)
        if (!expected.containsKey(path)) path,
    ],
    isEmpty,
    reason: 'новые файлы lib/',
  );
}
