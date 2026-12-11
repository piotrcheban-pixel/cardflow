/// S5-P4.0 · RED: аудит UICE — запись `intent_audit.jsonl` (модель P4.0b).
///
/// Фиксирует контракт `lib/core/intent/intent_audit.dart`, который создаёт
/// Implementer:
/// * `IntentAuditRecord.toJson()` — **ровно 8 ключей** `run_id, request_sha,
///   source, confidence, llm_called, tokens, cost_cny, reason_code`;
/// * отсутствующие значения **не опускаются**, а пишутся `null` (один вариант
///   из брифа: JSONL-строка всегда одной формы);
/// * `NullIntentAuditSink` — production-дефолт: принимает запись и молчит;
/// * `request_sha` — sha256 hex (64 символа) от текста запроса.
///
/// Сам sha256 считает `UicePreflight` (см. `uice_preflight_audit_test.dart`),
/// поэтому здесь проверяется формат и то, что значение доходит до JSON
/// без искажений.
library;

import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:tezo/core/intent/intent_audit.dart';

/// Ключи JSON-строки аудита — ровно по контракту брифа.
const Set<String> _auditKeys = <String>{
  'run_id',
  'request_sha',
  'source',
  'confidence',
  'llm_called',
  'tokens',
  'cost_cny',
  'reason_code',
};

/// sha256 hex от текста запроса (так его считает production-путь).
String _shaOf(String text) => sha256.convert(utf8.encode(text)).toString();

IntentAuditRecord _record({String? reasonCode}) {
  return IntentAuditRecord(
    runId: 'run-7',
    requestSha: _shaOf('Сделай 10 карточек cloze'),
    source: 'rules',
    confidence: 0.91,
    llmCalled: false,
    tokens: 1234,
    costCny: 0.0042,
    reasonCode: reasonCode,
  );
}

void main() {
  group('IntentAuditRecord.toJson', () {
    test('содержит ровно 8 ключей контракта и значения полей', () {
      final Map<String, Object?> json = _record(
        reasonCode: 'contradictoryFormat',
      ).toJson();

      expect(json.keys.toSet(), _auditKeys);
      expect(json['run_id'], 'run-7');
      expect(json['source'], 'rules');
      expect(json['confidence'], 0.91);
      expect(json['llm_called'], isFalse);
      expect(json['tokens'], 1234);
      expect(json['cost_cny'], closeTo(0.0042, 1e-12));
      expect(json['reason_code'], 'contradictoryFormat');
    });

    test('без tokens/cost_cny/reason_code ключи остаются, значения null', () {
      final IntentAuditRecord record = IntentAuditRecord(
        runId: 'run-8',
        requestSha: _shaOf('Карточки без слов'),
        source: 'llm',
        confidence: 0.8,
        llmCalled: true,
      );
      final Map<String, Object?> json = record.toJson();

      // Один вариант из брифа: JSONL-строка всегда одной формы — 8 ключей,
      // отсутствующее значение — null.
      expect(json.keys.toSet(), _auditKeys);
      expect(json['tokens'], isNull);
      expect(json['cost_cny'], isNull);
      expect(json['reason_code'], isNull);
    });

    test(
      'request_sha — sha256 hex (64 символа) и доходит до JSON как есть',
      () {
        final String digest = _shaOf('Переведи документ на английский');
        expect(
          RegExp(r'^[0-9a-f]{64}$').hasMatch(digest),
          isTrue,
          reason: 'sha256 hex ожидается 64 символа [0-9a-f]: $digest',
        );

        final IntentAuditRecord record = IntentAuditRecord(
          runId: 'run-sha',
          requestSha: digest,
          source: 'rules',
          confidence: 0.97,
          llmCalled: false,
        );
        final Object? stored = record.toJson()['request_sha'];

        expect(stored, digest);
        expect(stored, isA<String>());
        final String sha = stored! as String;
        expect(sha.length, 64);
        expect(
          RegExp(r'^[0-9a-f]{64}$').hasMatch(sha),
          isTrue,
          reason: 'request_sha в JSON — тот же 64-hex sha256: $sha',
        );
      },
    );
  });

  test('NullIntentAuditSink принимает запись и не падает', () {
    final IntentAuditSink sink = NullIntentAuditSink();

    expect(() => sink.record(_record()), returnsNormally);
  });
}
