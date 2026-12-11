/// Аудит отказов детерминированного гейта по типу содержимого (S6-P5.1).
///
/// Гейт (`content_type_gate.dart`) решает судьбу готовой карточки по жёстким
/// ограничениям пользователя. Решение видно в счётчиках прогона
/// (`rejectedByReason`), но не в том, **какое именно** правило сработало: код
/// причины у всех отказов один — `content_type_forbidden`. Поэтому каждое
/// отклонение несёт запись аудита с нарушенным ограничением и evidence
/// (непустая детерминированная строка, собранная детектором).
///
/// Контракт записи, как у UICE-аудита (`intent_audit.dart`):
/// * [ContentTypeGateAuditRecord.toJson] — **ровно 5 ключей** `run_id,
///   card_id, violated, evidence, detector_version`; отсутствующие значения —
///   `null`, а не пропущенные ключи (строка JSONL всегда одной формы);
/// * [NullContentTypeGateAuditSink] — production-дефолт: запись принимается и
///   никуда не уходит (аудит не меняет прод-путь и не пишет на диск);
/// * файловый sink стенда — `test/live/support/content_type_gate_file_sink.dart`
///   (`orchestration/orch3/content_type_gate_audit.jsonl`, append JSONL).
library;

import 'package:tezo/core/intent/user_hard_constraints.dart';

/// Версия детекторов гейта: меняется вместе с правилами
/// `content_type_gate.dart`, чтобы записи аудита разных ревизий не смешивались.
const String kContentTypeGateDetectorVersion = 'content-type-gate-v2';

/// Одна запись аудита: карточка отклонена ограничением [violated].
final class ContentTypeGateAuditRecord {
  /// Создаёт запись.
  ///
  /// [runId] — прогон генерации (`adhoc`/`bench-<scenario>`, как у UICE);
  /// [cardId] — стабильный id карточки, если он известен на момент отказа
  /// (модель его не отдаёт: id назначает приложение при принятии, поэтому у
  /// отклонённой карточки он обычно `null`); [evidence] — объяснение детектора.
  const ContentTypeGateAuditRecord({
    required this.runId,
    required this.violated,
    required this.evidence,
    this.cardId,
    this.detectorVersion = kContentTypeGateDetectorVersion,
  });

  /// Идентификатор прогона.
  final String runId;

  /// Id карточки, если известен; `null` — модель его не отдаёт.
  final String? cardId;

  /// Нарушенное ограничение пользователя.
  final ContentTypeConstraint violated;

  /// Объяснение отказа (непустая детерминированная строка).
  final String evidence;

  /// Версия детекторов гейта, принявшая решение.
  final String detectorVersion;

  /// JSONL-строка аудита: ровно 5 ключей контракта, `null` не опускается.
  Map<String, Object?> toJson() => <String, Object?>{
    'run_id': runId,
    'card_id': cardId,
    'violated': violated.name,
    'evidence': evidence,
    'detector_version': detectorVersion,
  };

  @override
  String toString() =>
      'ContentTypeGateAuditRecord(run: $runId, card: $cardId, '
      'violated: ${violated.name})';
}

/// Приёмник записей аудита гейта.
abstract interface class ContentTypeGateAuditSink {
  /// Принимает запись (синхронно: приёмка карточки не ждёт I/O).
  void record(ContentTypeGateAuditRecord record);
}

/// Production-дефолт: аудит выключен, запись никуда не уходит.
final class NullContentTypeGateAuditSink implements ContentTypeGateAuditSink {
  /// Создаёт пустой sink (константа — дефолт конструктора стадии).
  const NullContentTypeGateAuditSink();

  @override
  void record(ContentTypeGateAuditRecord record) {}
}
