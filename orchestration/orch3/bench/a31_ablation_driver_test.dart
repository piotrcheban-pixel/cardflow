/// A3.1 · offline-абляционная матрица на швах R-INJ (W1.3).
///
/// Драйвер живёт в `orchestration/orch3/bench/**` — это единственная разрешённая
/// брифом A3.1 область, потому что канонический smoke
/// (`test/orch3/cost_bench_smoke_test.dart`) прокидывает только
/// `CB_SCENARIO/CB_CARDS/CB_TAG/CB_CRITIC/CB_PROMPT/CB_BAD_*/CB_WISHES`, а R-INJ
/// флаги (`CB_MAX_ROUNDS`, `CB_TOP_UP`, `CB_REDISTRIBUTE`, `CB_GEN_CALLS`,
/// `CB_CONCURRENCY`, `CB_TRIVIA`, `CB_NEARDUP`) до `BenchConfig.fromEnvironment`
/// не доходят. Правки `test/`/`tool/`/`lib/` запрещены, поэтому кейсы матрицы
/// заданы здесь явно и вызывают тот же `runCostBench` без хеш-гарда
/// `_expectLibUnchanged` (baseline `hashes_start.csv` запечатан до W1.3 — гард
/// красный по построению, см. `results/W1.3.md` §7.4).
///
/// Запуск одной группой (один процесс = один `flutter test`):
/// ```
/// fvm flutter test orchestration/orch3/bench/a31_ablation_driver_test.dart \
///   --no-pub --dart-define=TEZO_BENCH=1 --dart-define=CB_GROUP=s1
/// ```
/// Каждый кейс — отдельный прогон `runCostBench`: свой `run_id`, свои
/// `bench/<run_id>.{json,jsonl}` и своя строка `bench/summary.csv`.
library;

import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';

import '../../../tool/orch3/cost_bench/bench.dart';

/// Кейс матрицы: метка (`CB_TAG`) + флаги стенда (`CB_*`).
class _Case {
  const _Case(this.tag, [this.flags = const <String, String>{}]);

  final String tag;
  final Map<String, String> flags;
}

/// Доли «плохих» карточек M4: упражняют trivia и near-dup (0,2 каждая).
const Map<String, String> _bad = <String, String>{
  'CB_BAD_TRIVIA': '0.2',
  'CB_BAD_NEARDUP': '0.2',
};

/// S1/50 (`photosynthesis.txt`, 1 юнит) — основная матрица.
const List<_Case> _s1 = <_Case>[
  _Case('a31bad', _bad),
  _Case('a31trivoff', <String, String>{
    ..._bad,
    'CB_TRIVIA': 'off',
  }),
  _Case('a31ndoff', <String, String>{
    ..._bad,
    'CB_NEARDUP': 'off',
  }),
  _Case('a31r1', <String, String>{'CB_MAX_ROUNDS': '1'}),
  _Case('a31r2', <String, String>{'CB_MAX_ROUNDS': '2'}),
  _Case('a31badr1', <String, String>{
    ..._bad,
    'CB_MAX_ROUNDS': '1',
  }),
  _Case('a31badr2', <String, String>{
    ..._bad,
    'CB_MAX_ROUNDS': '2',
  }),
  _Case('a31badtop20', <String, String>{
    ..._bad,
    'CB_TOP_UP': '20',
  }),
  _Case('a31redoff', <String, String>{
    ..._bad,
    'CB_REDISTRIBUTE': '0',
  }),
  _Case('a31badgen1', <String, String>{
    ..._bad,
    'CB_GEN_CALLS': '1',
  }),
  _Case('a31critoff', <String, String>{'CB_CRITIC': 'off'}),
  _Case('a31conc1', <String, String>{'CB_CONCURRENCY': '1'}),
  _Case('a31conc8', <String, String>{'CB_CONCURRENCY': '8'}),
];

/// S1/50, изолированные пары: только «своя» доля, чтобы Δ не смешивалась.
const List<_Case> _s1b = <_Case>[
  _Case('a31tb', <String, String>{'CB_BAD_TRIVIA': '0.2'}),
  _Case('a31tboff', <String, String>{
    'CB_BAD_TRIVIA': '0.2',
    'CB_TRIVIA': 'off',
  }),
  _Case('a31nb', <String, String>{'CB_BAD_NEARDUP': '0.2'}),
  _Case('a31nboff', <String, String>{
    'CB_BAD_NEARDUP': '0.2',
    'CB_NEARDUP': 'off',
  }),
];

/// S2/50 (журнал владельца, 50 юнитов): профильная база + два весомых пункта.
const List<_Case> _s2 = <_Case>[
  _Case('a31s2base'),
  _Case('a31s2critoff', <String, String>{'CB_CRITIC': 'off'}),
  _Case('a31s2r2', <String, String>{'CB_MAX_ROUNDS': '2'}),
];

/// S0/50 (методичка, 37 юнитов, `<wishes>` пусты — как в COST_BASELINE).
const List<_Case> _s0 = <_Case>[
  _Case('a31s0base', <String, String>{'CB_WISHES': ''}),
  _Case('a31s0critoff', <String, String>{
    'CB_CRITIC': 'off',
    'CB_WISHES': '',
  }),
  _Case('a31s0r1', <String, String>{'CB_MAX_ROUNDS': '1', 'CB_WISHES': ''}),
];

void main() {
  const bool benchEnabled = String.fromEnvironment('TEZO_BENCH') == '1';
  const String group = String.fromEnvironment('CB_GROUP', defaultValue: 's1');

  test(
    'A3.1 $group: абляционная матрица',
    () async {
      final (String scenario, List<_Case> cases) = switch (group) {
        's1b' => ('S1', _s1b),
        's2' => ('S2', _s2),
        's0' => ('S0', _s0),
        _ => ('S1', _s1),
      };
      for (final _Case item in cases) {
        final Map<String, String> defines = <String, String>{
          'CB_SCENARIO': scenario,
          'CB_CARDS': '50',
          'CB_SEED': '11',
          'CB_TAG': item.tag,
          ...item.flags,
        };
        final BenchOutcome outcome = await runCostBench(
          BenchConfig.fromEnvironment(defines),
        );
        _printLine(item.tag, defines, outcome);
      }
    },
    skip: benchEnabled ? null : 'TEZO_BENCH не задан',
    timeout: const Timeout(Duration(minutes: 40)),
  );
}

void _printLine(String tag, Map<String, String> defines, BenchOutcome o) {
  final Map<String, Object?> report = o.summary;
  final Map<String, Object?> line = <String, Object?>{
    'tag': tag,
    'run_id': o.runId,
    'scenario': defines['CB_SCENARIO'],
    'flags': <String, String>{
      for (final MapEntry<String, String> e in defines.entries)
        if (e.key != 'CB_SCENARIO' &&
            e.key != 'CB_CARDS' &&
            e.key != 'CB_SEED' &&
            e.key != 'CB_TAG')
          e.key: e.value,
    },
    'calls': o.callCount,
    'calls_by_type': o.callsByType(),
    'tokens_in': o.tokensIn,
    'tokens_out': o.tokensOut,
    'cost_cny': o.costCny,
    'accepted': o.result.cards.length,
    'requested': report['requested'],
    'status': o.result.status.name,
    'rounds': report['rounds'],
    'concurrency': report['concurrency'],
    'round_limits': report['round_limits'],
    'acceptance_options': report['acceptance_options'],
    'trivia_dropped': o.result.triviaDropped,
    'near_dup_dropped': o.result.duplicatesRemoved,
    'answer_in_front_dropped': o.result.answerInFrontDropped,
    'provenance_dropped':
        o.result.excerptNotInUnitDropped + o.result.crossUnitLeak,
    'total_rejected': o.result.rejectedCards,
    'shortfall': report['run_result'],
    'units': report['units'],
    'wall_s': o.wallSeconds,
  };
  // ignore: avoid_print
  print('A31 ${jsonEncode(line)}');
}

extension on BenchOutcome {
  Map<String, int> callsByType() {
    final Map<String, int> byType = <String, int>{};
    for (final Map<String, Object?> call in calls) {
      final String type = call['call_type']! as String;
      byType[type] = (byType[type] ?? 0) + 1;
    }
    return byType;
  }
}
