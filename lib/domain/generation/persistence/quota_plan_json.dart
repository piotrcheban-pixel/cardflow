// JSON-кодек домена P7.1 (ADR-068): QuotaPlan / GenerationQuota v1.
//
// План квот P2 — единственный «план количества», который переживает перезапуск:
// `Σ target` фиксирует заказ, `stretch/eligible` — диагностику раскладки.
// Кодируется выполнимый план (`QuotaPlan`); `PlanInfeasible(noMaterial)` планом
// для сохранения не является. Разбор строгий: неизвестная версия, обязательные
// поля, отрицательные числа и дубли unit_id — [FormatException].
library;

import 'dart:convert';

import 'package:cardflow/domain/generation/plan/quota_planner.dart';

/// Версия формата JSON плана квот.
const int quotaPlanJsonVersion = 1;

/// Кодирует квоту юнита в JSON-объект.
Map<String, Object?> encodeGenerationQuotaJson(GenerationQuota quota) =>
    <String, Object?>{
      'unit_id': quota.unitId,
      'target': quota.target,
      'stretch': quota.stretch,
      'eligible': quota.eligible,
    };

/// Декодирует квоту юнита из JSON-объекта (строго).
GenerationQuota decodeGenerationQuotaJson(Map<String, Object?> json) {
  final Object? rawUnitId = json['unit_id'];
  if (rawUnitId is! String || rawUnitId.isEmpty) {
    throw const FormatException('У квоты нет unit_id');
  }
  final Object? rawTarget = json['target'];
  if (rawTarget is! int || rawTarget < 0) {
    throw FormatException(
      'Квота $rawUnitId: target — не целое ≥ 0: $rawTarget',
    );
  }
  final Object? rawStretch = json['stretch'];
  final Object? rawEligible = json['eligible'];
  if (rawStretch is! bool || rawEligible is! bool) {
    throw FormatException('Квота $rawUnitId: stretch/eligible — не bool');
  }
  return GenerationQuota(
    unitId: rawUnitId,
    target: rawTarget,
    stretch: rawStretch,
    eligible: rawEligible,
  );
}

/// Кодирует план квот в JSON-объект формата v1.
Map<String, Object?> encodeQuotaPlanJson(QuotaPlan plan) => <String, Object?>{
  'version': quotaPlanJsonVersion,
  'estimated_capacity': plan.estimatedCapacity,
  'stretch_count': plan.stretchCount,
  'entries': <Object?>[
    for (final GenerationQuota quota in plan.entries)
      encodeGenerationQuotaJson(quota),
  ],
};

/// Декодирует план квот из JSON-объекта формата v1 (строго).
QuotaPlan decodeQuotaPlanJson(Map<String, Object?> json) {
  final Object? version = json['version'];
  if (version != quotaPlanJsonVersion) {
    throw FormatException('Неизвестная версия плана квот: $version');
  }
  final Object? rawCapacity = json['estimated_capacity'];
  if (rawCapacity is! int || rawCapacity < 0) {
    throw FormatException('estimated_capacity — не целое ≥ 0: $rawCapacity');
  }
  final Object? rawStretch = json['stretch_count'];
  if (rawStretch is! int || rawStretch < 0) {
    throw FormatException('stretch_count — не целое ≥ 0: $rawStretch');
  }
  final Object? rawEntries = json['entries'];
  if (rawEntries is! List<Object?>) {
    throw const FormatException('У плана квот нет списка entries');
  }
  final List<GenerationQuota> entries = <GenerationQuota>[];
  final Set<String> ids = <String>{};
  for (var index = 0; index < rawEntries.length; index++) {
    final Object? raw = rawEntries[index];
    if (raw is! Map<String, Object?>) {
      throw FormatException('Квота #$index — не JSON-объект');
    }
    final GenerationQuota quota = decodeGenerationQuotaJson(raw);
    if (!ids.add(quota.unitId)) {
      throw FormatException('Дубль unit_id в плане квот: ${quota.unitId}');
    }
    entries.add(quota);
  }
  return QuotaPlan(
    entries: entries,
    estimatedCapacity: rawCapacity,
    stretchCount: rawStretch,
  );
}

/// Кодирует план в JSON-строку.
String encodeQuotaPlanJsonString(QuotaPlan plan) =>
    jsonEncode(encodeQuotaPlanJson(plan));

/// Декодирует план из JSON-строки; битый JSON — [FormatException].
QuotaPlan decodeQuotaPlanJsonString(String raw) {
  final Object? decoded;
  try {
    decoded = jsonDecode(raw);
  } on FormatException {
    throw const FormatException('План квот — не JSON');
  }
  if (decoded is! Map<String, Object?>) {
    throw const FormatException('План квот должен быть JSON-объектом');
  }
  return decodeQuotaPlanJson(decoded);
}
