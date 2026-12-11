/// S5-P4.0 · RED: `UicePreflight` пишет аудит каждого решения в sink.
///
/// Контракт (брифа S5-P4.0-T, §3):
/// * `UicePreflight({this.auditSink = const NullIntentAuditSink()})`;
/// * `evaluate(request, {String? runId})` — [runId] попадает в запись, а без
///   него `run_id` всё равно непустой;
/// * успешный route (явные маркеры, `confidence >= 0.75`) → запись
///   `source: 'rules'`, `llmCalled: false`, `confidence >= 0.75`;
/// * `ValidationAmbiguous` → запись с непустым `reasonCode` и `llmCalled:
///   false` (LLM-классификатор не включён, платных вызовов нет).
///
/// API `auditSink:` и `runId:` ещё не существуют: RED — compile-level, имена
/// зафиксированы здесь по брифу. Ни одного сетевого вызова в тесте нет.
library;

import 'package:flutter_test/flutter_test.dart';

import 'package:tezo/api/generation/uice_preflight.dart';
import 'package:tezo/core/intent/intent_audit.dart';
import 'package:tezo/domain/generation/generation_run.dart';
import 'package:tezo/domain/text/document_format.dart';
import 'package:tezo/domain/text/parsed_document.dart';

import '../helpers/generation_fakes.dart';

const String _article = '''
# Глава 1
Фотосинтез — это процесс преобразования энергии света в химическую энергию.

# Глава 2
F = m * a — второй закон Ньютона.

# Глава 3
Масса зависит от объёма тела.
''';

/// Sink-шпион: копит записи в памяти, на диск ничего не пишет.
final class _RecordingIntentAuditSink implements IntentAuditSink {
  /// Все принятые записи в порядке поступления.
  final List<IntentAuditRecord> records = <IntentAuditRecord>[];

  @override
  void record(IntentAuditRecord r) => records.add(r);
}

GenerationRunRequest _request(String wishes) {
  return GenerationRunRequest(
    documents: <ParsedDocument>[
      ParsedDocument(
        format: DocumentFormat.txt,
        fileName: 'article.txt',
        text: _article,
        sections: <ParsedSection>[
          ParsedSection(start: 0, end: _article.length),
        ],
      ),
    ],
    account: testProviderAccount(modelId: 'deepseek-flash'),
    deckName: 'UICE audit',
    wishes: wishes,
    requestedCards: 20,
  );
}

/// Проверяет, что `request_sha` — 64-hex sha256 (без проверки прообраза:
/// `UicePreflight` может брать текст пожеланий или запроса).
void _expectSha256(Object? sha) {
  expect(sha, isA<String>(), reason: 'request_sha должен быть строкой');
  final String value = sha! as String;
  expect(
    RegExp(r'^[0-9a-f]{64}$').hasMatch(value),
    isTrue,
    reason: 'request_sha ожидается sha256 hex (64 символа): $value',
  );
}

void main() {
  late _RecordingIntentAuditSink sink;
  late UicePreflight preflight;

  setUp(() {
    sink = _RecordingIntentAuditSink();
    preflight = UicePreflight(auditSink: sink);
  });

  test('маркер cloze: успешный route, source=rules, llmCalled=false, '
      'confidence≥0.75', () async {
    final UicePreflightDecision decision = await preflight.evaluate(
      _request('Сделай карточки cloze'),
      runId: 'run-cloze-1',
    );

    expect(decision.bypass, isFalse, reason: 'явный маркер cloze — не bypass');
    expect(decision.rejected, isNull);
    expect(decision.rulesBlock, isNotNull);
    expect(sink.records, isNotEmpty, reason: 'route обязан попасть в аудит');

    final IntentAuditRecord record = sink.records.last;
    expect(record.runId, 'run-cloze-1');
    expect(record.requestSha, isNotNull);
    _expectSha256(record.requestSha);
    expect(record.source, 'rules');
    expect(record.llmCalled, isFalse);
    expect(record.confidence, greaterThanOrEqualTo(0.75));
    expect(record.reasonCode, isNull);
  });

  test('«Карточки без слов»: ValidationAmbiguous → запись '
      'contradictoryFormat, llmCalled=false', () async {
    final UicePreflightDecision decision = await preflight.evaluate(
      _request('Карточки без слов'),
    );

    expect(decision.rejected, isNotNull);
    expect(decision.rejected!.reasonCode.name, 'contradictoryFormat');
    expect(sink.records, isNotEmpty, reason: 'остановка тоже пишется в аудит');

    final IntentAuditRecord record = sink.records.last;
    expect(record.reasonCode, 'contradictoryFormat');
    expect(record.llmCalled, isFalse);
    // runId не передан — в записи всё равно непустой идентификатор.
    expect(record.runId, isNotEmpty);
    _expectSha256(record.requestSha);
  });

  test('«Переведи документ на английский»: outOfDomainIntent, '
      'llmCalled=false', () async {
    final UicePreflightDecision decision = await preflight.evaluate(
      _request('Переведи документ на английский'),
    );

    expect(decision.rejected, isNotNull);
    expect(decision.rejected!.reasonCode.name, 'outOfDomainIntent');
    expect(sink.records, isNotEmpty, reason: 'внедоменный stop пишется');

    final IntentAuditRecord record = sink.records.last;
    expect(record.reasonCode, 'outOfDomainIntent');
    expect(record.llmCalled, isFalse);
    _expectSha256(record.requestSha);
  });
}
