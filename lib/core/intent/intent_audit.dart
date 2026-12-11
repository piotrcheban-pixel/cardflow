/// Аудит решений UICE (S5-P4.0, модель P4.0b).
///
/// Раньше журнал решений intent жил только в памяти (`IntentParseResult
/// .auditTrail`, `UicePreflightDecision.audit`) и терялся: ни один прогон не
/// оставлял следа «какой route выбран, стоил ли он денег, почему остановлен».
/// Здесь — стабильная запись аудита, которую можно писать строкой JSONL
/// (`test/live/support/intent_audit_file_sink.dart`) или в любой другой sink.
///
/// Контракт (брифа S5-P4.0-T, §2):
/// * [IntentAuditRecord.toJson] — **ровно 8 ключей** `run_id, request_sha,
///   source, confidence, llm_called, tokens, cost_cny, reason_code`; строка
///   JSONL всегда одной формы, поэтому отсутствующие значения — `null`, а не
///   пропущенные ключи;
/// * `source` ∈ `rules | llm | hybrid`;
/// * `request_sha` — sha256 hex (64 символа) от текста запроса;
/// * [NullIntentAuditSink] — production-дефолт: принимает запись и молчит
///   (аудит не меняет прод-путь и ничего не пишет на диск).
library;

/// Одна запись аудита решения UICE.
final class IntentAuditRecord {
  /// Создаёт запись.
  ///
  /// [tokens] и [costCny] — расход LLM-стадии (у rules-route их нет, поэтому
  /// поля необязательные); [reasonCode] — `ValidationReasonCode.name` для
  /// остановки, `null` для успешного route.
  const IntentAuditRecord({
    required this.runId,
    required this.requestSha,
    required this.source,
    required this.confidence,
    required this.llmCalled,
    this.tokens,
    this.costCny,
    this.reasonCode,
  });

  /// Идентификатор прогона (fallback preflight — `adhoc`).
  final String runId;

  /// sha256 hex текста запроса (64 символа `[0-9a-f]`).
  final String requestSha;

  /// Источник решения: `rules`, `llm` или `hybrid`.
  final String source;

  /// Уверенность разбора, 0…1.
  final double confidence;

  /// Был ли платный вызов LLM (у rules-route — `false`).
  final bool llmCalled;

  /// Израсходованные токены LLM-стадии; `null` — не измерялись.
  final int? tokens;

  /// Стоимость LLM-стадии в юанях; `null` — не измерялась.
  final double? costCny;

  /// `ValidationReasonCode.name` остановки; `null` — успешный route.
  final String? reasonCode;

  /// JSONL-строка аудита: ровно 8 ключей контракта, `null` не опускается.
  Map<String, Object?> toJson() => <String, Object?>{
    'run_id': runId,
    'request_sha': requestSha,
    'source': source,
    'confidence': confidence,
    'llm_called': llmCalled,
    'tokens': tokens,
    'cost_cny': costCny,
    'reason_code': reasonCode,
  };

  @override
  String toString() =>
      'IntentAuditRecord(run: $runId, source: $source, '
      'llm: $llmCalled, reason: $reasonCode)';
}

/// Приёмник записей аудита UICE.
abstract interface class IntentAuditSink {
  /// Принимает запись (синхронно: preflight не ждёт I/O).
  void record(IntentAuditRecord r);
}

/// Production-дефолт: аудит выключен, запись никуда не уходит.
final class NullIntentAuditSink implements IntentAuditSink {
  /// Создаёт пустой sink (константа — дефолт значений конструктора).
  const NullIntentAuditSink();

  @override
  void record(IntentAuditRecord r) {}
}
