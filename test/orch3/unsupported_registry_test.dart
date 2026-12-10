/// Юнит-тесты реестра `unsupported` и разбора `CB_*` (m2/m3) — **вне**
/// bench-прогона: сам smoke-тест больше не впрыскивает флаги, а проверяет
/// только те, что передал оператор.
///
/// Здесь нет ни сети, ни записи артефактов, ни `AppDatabase`; тест работает в
/// обычном `fvm flutter test test/orch3`.
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../../tool/orch3/cost_bench/bench.dart';
import '../../tool/orch3/cost_bench/scenario.dart';

void main() {
  test('реестр unsupported: причина с существующим file:line', () {
    expect(kUnsupportedFlags.length, greaterThanOrEqualTo(11));
    final RegExp reference = RegExp(r'(lib/[\w/]+\.dart):(\d+)');
    for (final MapEntry<String, String> entry in kUnsupportedFlags.entries) {
      final RegExpMatch? match = reference.firstMatch(entry.value);
      expect(match, isNotNull, reason: '${entry.key}: file:line в причине');
      final List<String> lines = File(match!.group(1)!).readAsLinesSync();
      final int line = int.parse(match.group(2)!);
      expect(
        line,
        lessThanOrEqualTo(lines.length),
        reason: '${entry.key}: строка $line существует',
      );
    }
  });

  test('неизвестный CB_SCENARIO — явный отказ, а не откат на S1 (m3)', () {
    final BenchConfig config = BenchConfig.fromEnvironment(<String, String>{
      'CB_SCENARIO': 'S3',
    });
    expect(config.scenario, 'S3');
    expect(
      () => benchmarkScenario(config.scenario),
      throwsA(isA<UnsupportedError>()),
    );
    expect(benchmarkScenario('S1').cards, 50);
  });

  test('доли CB_BAD_* парсятся и клампятся в 0…1 (M4)', () {
    final BenchConfig config = BenchConfig.fromEnvironment(<String, String>{
      'CB_BAD_TRIVIA': '0.2',
      'CB_BAD_NEARDUP': '2',
      'CB_BAD_ANSWER_IN_FRONT': '-1',
      'CB_BAD_SCHEMA': 'abc',
    });
    expect(config.badTrivia, 0.2);
    expect(config.badNearDup, 1.0);
    expect(config.badAnswerInFront, 0.0);
    expect(config.badSchema, 0.0);
  });
}
