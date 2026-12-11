/// S5-P4.0 · RED: сценарий `S8extract` в живом стенде (S8: Q/A → verbatim).
///
/// Стенд `test/live/generation_bench_live_test.dart` гоняет сценарии из
/// `kBenchScenarios`; для проверки дословного извлечения вопросов/ответов в
/// наборе должен быть `S8extract`:
/// * материал — `orchestration/orch4/materials/uice_qa_formulas.txt`;
/// * `requested = 10`;
/// * пожелание «дословно (verbatim), без пересказа» — непустое.
///
/// Сам тест офлайн: ни одного сетевого вызова (live-стенд не запускается,
/// `main()` импортированного файла не исполняется).
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../../live/generation_bench_live_test.dart';

/// Идентификатор сценария по брифу S5-P4.0-T.
const String _scenarioId = 'S8extract';

/// Материал сценария (пары «вопрос → ответ» по формулам).
const String _material = 'orchestration/orch4/materials/uice_qa_formulas.txt';

/// Сценарий по [id] или `null`, если его ещё нет в наборе.
BenchScenario? _scenarioById(String id) {
  for (final BenchScenario scenario in kBenchScenarios) {
    if (scenario.id == id) return scenario;
  }
  return null;
}

void main() {
  test(
    'S8extract объявлен в kBenchScenarios: материал, заказ 10, пожелание',
    () {
      final BenchScenario? scenario = _scenarioById(_scenarioId);

      expect(
        scenario,
        isNotNull,
        reason:
            'в kBenchScenarios нет $_scenarioId; есть: '
            '${kBenchScenarios.map((BenchScenario s) => s.id).toList()}',
      );
      expect(scenario!.id, _scenarioId);
      expect(scenario.file, _material);
      expect(scenario.requested, 10);
      expect(scenario.wishes, isNotNull);
      expect(scenario.wishes!.trim(), isNotEmpty);
    },
  );

  test('материал S8extract существует и не пуст', () {
    final File material = File(_material);

    expect(
      material.existsSync(),
      isTrue,
      reason: 'нет материала S8extract: ${material.absolute.path}',
    );
    expect(material.lengthSync(), greaterThan(0));
  });
}
