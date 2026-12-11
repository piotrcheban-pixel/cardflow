import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:tezo/api/generation/generation_audit.dart';
import 'package:tezo/api/generation/generation_p_path.dart';
import 'package:tezo/api/generation/generation_runner.dart';
import 'package:tezo/api/generation/payload_card_caller.dart';
import 'package:tezo/api/generation/uice_preflight.dart';
import 'package:tezo/core/intent/intent_audit.dart';
import 'package:tezo/data/db/app_database.dart';
import 'package:tezo/data/generation/drift_generation_plan_store.dart';
import 'package:tezo/data/generation/drift_generation_run_store.dart';
import 'package:tezo/domain/generation/generated_card.dart';
import 'package:tezo/domain/generation/generation_attachment.dart';
import 'package:tezo/domain/generation/generation_job.dart';
import 'package:tezo/domain/generation/generation_provider.dart';
import 'package:tezo/domain/generation/generation_request.dart';
import 'package:tezo/domain/generation/generation_result.dart';
import 'package:tezo/domain/generation/generation_run.dart';
import 'package:tezo/domain/generation/ports.dart';
import 'package:tezo/domain/text/document_format.dart';
import 'package:tezo/domain/text/parsed_document.dart';

import '../helpers/generation_fakes.dart';
import '../helpers/distinct_questions.dart';

/// Production-проводка единственного P-пути: без выбора «новый/прежний»,
/// без «понимания» документа, с отчётом и живыми prompt-only/сканами.
void main() {
  late AppDatabase database;

  setUp(() {
    database = AppDatabase.inMemory();
  });

  tearDown(() async {
    await database.close();
  });

  PPathGenerationRunner runnerFor(
    _FakeCaller caller, {
    GenerationAuditLog? audit,
    String Function()? jobId,
    UicePreflight? preflight,
  }) {
    final DriftGenerationPlanStore planStore = DriftGenerationPlanStore(
      database,
    );
    return PPathGenerationRunner(
      path: GenerationPPathRunner(
        caller: caller,
        runStore: DriftGenerationRunStore(database),
        planStore: planStore,
        clock: const _FixedClock(),
        audit: audit,
      ),
      planStore: planStore,
      jobIdFactory: jobId ?? () => 'run-p-${caller.calls}',
      uicePreflight: preflight ?? const UicePreflight(),
    );
  }

  test('run(): run_id аудита UICE — jobId раннера, а не adhoc', () async {
    final _RecordingIntentAuditSink sink = _RecordingIntentAuditSink();
    final GenerationRunResult result = await runnerFor(
      _FakeCaller(),
      preflight: UicePreflight(auditSink: sink),
    ).run(_materialRequest(1).copyWith(wishes: 'Сделай карточки cloze'));

    expect(
      sink.records,
      isNotEmpty,
      reason: 'успешный route с явным маркером обязан попасть в аудит',
    );
    for (final IntentAuditRecord record in sink.records) {
      expect(
        record.runId,
        isNot('adhoc'),
        reason: 'preflight получает реальный id прогона, не fallback',
      );
      expect(
        record.runId,
        result.jobId,
        reason: 'id аудита и id результата — один и тот же прогон',
      );
    }
    expect(sink.records.first.runId, 'run-p-0');
  });

  test(
    'материал идёт P-путём: без Understanding, отчёт в результате',
    () async {
      final _FakeCaller caller = _FakeCaller();
      final List<String> auditLines = <String>[];
      final GenerationAuditLog audit = GenerationAuditLog(
        onLine: auditLines.add,
      );
      final PPathGenerationRunner runner = runnerFor(caller, audit: audit);

      final GenerationRunResult first = await runner.run(_materialRequest(1));
      final GenerationRunResult second = await runner.run(_materialRequest(1));
      audit.dispose();

      expect(
        caller.calls,
        2,
        reason: 'один запрос на юнит плана в каждом прогоне',
      );
      expect(first.report, isNotNull, reason: 'отчёт доезжает до результата');
      expect(first.report!.requested, 1);
      expect(first.report!.accepted, 1);
      expect(first.cards, hasLength(1));
      expect(first.cards.single.unitId, isNotNull);
      expect(second.report!.accepted, 1);
      final String auditText = auditLines.join('\n');
      expect(
        auditText,
        contains('P-путь'),
        reason: 'журнал называет единственный путь явно',
      );
      expect(
        auditText,
        isNot(contains('v3')),
        reason: 'строк про выбор v3/legacy в журнале быть не должно',
      );
      expect(auditText, isNot(contains('legacy')));
    },
  );

  test('ready при недоборе — partial, а не ложный done', () async {
    final _FakeCaller caller = _FakeCaller(
      cardsForCall: (int callIndex, int limit) =>
          callIndex == 0 ? (limit < 1 ? limit : 1) : 0,
    );
    final GenerationRunResult result = await runnerFor(caller)
        .run(_materialRequest(2));

    expect(result.report!.accepted, 1);
    expect(result.report!.requested, 2);
    expect(result.report!.isComplete, isFalse);
    expect(result.status, GenerationJobStatus.partial);
  });

  test(
    'prompt-only: P-путь без документа, материал пуст, тема в пожеланиях',
    () async {
      final _FakeCaller caller = _FakeCaller();
      final GenerationRunResult result = await runnerFor(caller).run(
        GenerationRunRequest(
          documents: const <ParsedDocument>[],
          account: testProviderAccount(modelId: 'deepseek-chat'),
          deckName: 'Тема',
          wishes: 'Сделай 2 карточки по электродинамике',
          requestedCards: 2,
        ),
      );

      expect(result.cards, hasLength(2));
      expect(result.report!.accepted, 2);
      expect(caller.requests, hasLength(1));
      expect(
        caller.requests.single.materialsText,
        isEmpty,
        reason: 'prompt-only не притворяется материалом',
      );
      expect(caller.requests.single.wishes, contains('электродинамике'));
    },
  );

  test(
    'скан без текста: вложения уходят модели, карточки принимаются',
    () async {
      final _FakeCaller caller = _FakeCaller();
      final GenerationRunResult result = await runnerFor(caller)
          .run(_scanRequest());

      expect(result.cards, hasLength(1));
      expect(caller.requests, hasLength(1));
      expect(
        caller.requests.single.images,
        hasLength(1),
        reason: 'страница скана — материал запроса',
      );
      expect(caller.requests.single.materialsText, isEmpty);
    },
  );
}

GenerationRunRequest _materialRequest(int cards) {
  const String text =
      'Момент силы равен произведению силы на плечо.\n'
      'Импульс тела равен произведению массы на скорость.';
  return GenerationRunRequest(
    documents: <ParsedDocument>[
      ParsedDocument(
        format: DocumentFormat.txt,
        fileName: 'лекция.txt',
        text: text,
        sections: <ParsedSection>[ParsedSection(start: 0, end: text.length)],
      ),
    ],
    account: testProviderAccount(modelId: 'deepseek-chat'),
    deckName: 'Колода',
    requestedCards: cards,
  );
}

GenerationRunRequest _scanRequest() {
  return GenerationRunRequest(
    documents: const <ParsedDocument>[],
    images: <GenerationAttachment>[
      GenerationAttachment(
        fileName: 'скан.png',
        mediaType: AttachmentMediaType.png,
        bytes: Uint8List.fromList(<int>[
          0x89,
          0x50,
          0x4E,
          0x47,
          0x0D,
          0x0A,
          0x1A,
          0x0A,
          1,
          2,
          3,
        ]),
      ),
    ],
    account: testProviderAccount(modelId: 'deepseek-chat'),
    deckName: 'Скан',
    wishes: 'Карточки по скану',
    requestedCards: 1,
  );
}

/// Фейк модели: запоминает запросы и отдаёт заданное число карточек.
class _FakeCaller implements PayloadCardCaller {
  _FakeCaller({this.cardsForCall});

  /// Сколько карточек вернуть: `(номер вызова, limit) → count`.
  final int Function(int callIndex, int limit)? cardsForCall;

  final List<GenerationRequest> requests = <GenerationRequest>[];
  int get calls => requests.length;
  int _sequence = 0;

  @override
  String get promptVersion => 'gen-ru-v13';

  @override
  Future<GenerationResult> generate(
    GenerationRequest request, {
    CancelToken? cancelToken,
    CardPayloadSink? payloadSink,
  }) async {
    final int callIndex = requests.length;
    final int count =
        cardsForCall?.call(callIndex, request.limit) ?? request.limit;
    final String excerpt = _excerptOf(request.materialsText, request.wishes);
    payloadSink?.call(<Map<String, Object?>>[
      for (var index = 0; index < count; index++)
        <String, Object?>{
          'front': distinctQuestion(_sequence + index),
          'back': distinctAnswer(_sequence + index),
          'card_type': 'basic',
          'source_excerpt': excerpt,
          'tags': <String>['физика'],
        },
    ], null);
    _sequence += count;
    requests.add(request);
    return GenerationResult(
      provider: GenerationProvider.openai,
      model: request.account.modelId,
      promptVersion: promptVersion,
      cards: const <GeneratedCard>[],
      usage: const TokenUsage(
        promptTokens: 50,
        completionTokens: 25,
        totalTokens: 75,
      ),
    );
  }

  /// Цитата из тела юнита; для prompt-only/скана цитата не проверяется.
  static String _excerptOf(String materials, String? wishes) {
    final List<String> lines = materials.split('\n');
    final int heading = lines.indexWhere(
      (String line) => line.trimLeft().startsWith('## ['),
    );
    final String body = (heading >= 0 ? lines.sublist(heading + 1) : lines)
        .join('\n')
        .trim();
    if (body.isNotEmpty) {
      return body.length <= 400 ? body : body.substring(0, 400);
    }
    final String topic = wishes?.trim() ?? '';
    return topic.isEmpty ? 'тема' : topic;
  }
}

class _FixedClock implements Clock {
  const _FixedClock();

  @override
  DateTime now() => DateTime.utc(2026, 12, 3, 11);
}

/// Sink-шпион аудита UICE: копит записи в памяти, на диск ничего не пишет.
final class _RecordingIntentAuditSink implements IntentAuditSink {
  /// Все принятые записи в порядке поступления.
  final List<IntentAuditRecord> records = <IntentAuditRecord>[];

  @override
  void record(IntentAuditRecord record) => records.add(record);
}
