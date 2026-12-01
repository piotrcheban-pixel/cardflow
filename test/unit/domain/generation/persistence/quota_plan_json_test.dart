// JSON-кодеки домена P7.1 (ADR-068): QuotaPlan / GenerationQuota v1.
//
// План квот P2 — единственный «план количества», который переживает перезапуск:
// `Σ target` фиксирует заказ, `stretch/eligible` — диагностику раскладки.
// Кодируется только выполнимый план (`QuotaPlan`); `PlanInfeasible(noMaterial)`
// планом для сохранения не является.
import 'package:flutter_test/flutter_test.dart';

import 'package:cardflow/domain/generation/persistence/quota_plan_json.dart';
import 'package:cardflow/domain/generation/plan/quota_planner.dart';

QuotaPlan samplePlan() => QuotaPlan(
  entries: const <GenerationQuota>[
    GenerationQuota(
      unitId: 'unit:a',
      target: 30,
      stretch: false,
      eligible: true,
    ),
    GenerationQuota(
      unitId: 'unit:b',
      target: 20,
      stretch: false,
      eligible: true,
    ),
    GenerationQuota(
      unitId: 'unit:service',
      target: 0,
      stretch: false,
      eligible: false,
    ),
  ],
  estimatedCapacity: 44,
  stretchCount: 6,
);

void main() {
  test('QuotaPlan v1: encode → decode сохраняет квоты и порядок', () {
    final QuotaPlan plan = samplePlan();
    final Map<String, Object?> json = encodeQuotaPlanJson(plan);
    expect(json['version'], 1);
    final QuotaPlan decoded = decodeQuotaPlanJson(json);
    expect(decoded.totalTarget, plan.totalTarget);
    expect(decoded.estimatedCapacity, plan.estimatedCapacity);
    expect(decoded.stretchCount, plan.stretchCount);
    expect(decoded.entries, hasLength(3));
    expect(decoded.entries.map((GenerationQuota q) => q.unitId), <String>[
      'unit:a',
      'unit:b',
      'unit:service',
    ]);
    expect(decoded.entries[0].target, 30);
    expect(decoded.entries[2].eligible, isFalse);
    expect(encodeQuotaPlanJson(decoded), json);
  });

  test('GenerationQuota v1: отдельный round-trip', () {
    const GenerationQuota quota = GenerationQuota(
      unitId: 'unit:a',
      target: 7,
      stretch: true,
      eligible: true,
    );
    final GenerationQuota decoded = decodeGenerationQuotaJson(
      encodeGenerationQuotaJson(quota),
    );
    expect(decoded.unitId, quota.unitId);
    expect(decoded.target, quota.target);
    expect(decoded.stretch, quota.stretch);
    expect(decoded.eligible, quota.eligible);
  });

  test('QuotaPlan v1: неизвестная версия → FormatException', () {
    final Map<String, Object?> json = encodeQuotaPlanJson(samplePlan());
    json['version'] = 2;
    expect(() => decodeQuotaPlanJson(json), throwsFormatException);
  });

  test('QuotaPlan v1: нет обязательного поля → FormatException', () {
    for (final String field in <String>[
      'estimated_capacity',
      'stretch_count',
      'entries',
    ]) {
      final Map<String, Object?> json = encodeQuotaPlanJson(samplePlan())
        ..remove(field);
      expect(
        () => decodeQuotaPlanJson(json),
        throwsFormatException,
        reason: 'без поля $field',
      );
    }
  });

  test(
    'QuotaPlan v1: отрицательные числа и дубли unit_id → FormatException',
    () {
      final Map<String, Object?> base = encodeQuotaPlanJson(samplePlan());
      expect(
        () => decodeQuotaPlanJson(<String, Object?>{
          ...base,
          'estimated_capacity': -1,
        }),
        throwsFormatException,
      );
      expect(
        () => decodeQuotaPlanJson(<String, Object?>{
          ...base,
          'stretch_count': -2,
        }),
        throwsFormatException,
      );

      final Map<String, Object?> negativeTarget = encodeQuotaPlanJson(
        samplePlan(),
      );
      final List<Object?> entries = negativeTarget['entries']! as List<Object?>;
      entries[0] = <String, Object?>{
        ...entries[0]! as Map<String, Object?>,
        'target': -1,
      };
      expect(() => decodeQuotaPlanJson(negativeTarget), throwsFormatException);

      final Map<String, Object?> duplicate = encodeQuotaPlanJson(samplePlan());
      final List<Object?> dupEntries = duplicate['entries']! as List<Object?>;
      dupEntries[1] = <String, Object?>{
        ...dupEntries[0]! as Map<String, Object?>,
      };
      expect(() => decodeQuotaPlanJson(duplicate), throwsFormatException);
    },
  );

  test('QuotaPlan v1: строка JSON и битый JSON', () {
    final QuotaPlan plan = samplePlan();
    final String raw = encodeQuotaPlanJsonString(plan);
    expect(
      encodeQuotaPlanJson(decodeQuotaPlanJsonString(raw)),
      encodeQuotaPlanJson(plan),
    );
    expect(() => decodeQuotaPlanJsonString('{'), throwsFormatException);
    expect(() => decodeQuotaPlanJsonString('[]'), throwsFormatException);
  });
}
