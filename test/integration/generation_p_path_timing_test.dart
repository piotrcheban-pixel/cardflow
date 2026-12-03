import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:cardflow/api/generation/generation_audit.dart';
import 'package:cardflow/api/generation/generation_p_path.dart';
import 'package:cardflow/api/generation/payload_card_caller.dart';
import 'package:cardflow/data/db/app_database.dart';
import 'package:cardflow/data/generation/drift_generation_run_store.dart';
import 'package:cardflow/domain/generation/generated_card.dart';
import 'package:cardflow/domain/generation/generation_provider.dart';
import 'package:cardflow/domain/generation/generation_request.dart';
import 'package:cardflow/domain/generation/generation_result.dart';
import 'package:cardflow/domain/generation/generation_run.dart';
import 'package:cardflow/domain/generation/ports.dart';
import 'package:cardflow/domain/text/document_format.dart';
import 'package:cardflow/domain/text/parsed_document.dart';

import '../helpers/generation_fakes.dart';

/// Задача «Ускорение генерации», п. 4: журнал показывает время каждого этапа —
/// ROUTER, PLAN, GENERATION, CRITIC, IMAGES. Без этого нельзя понять, что
/// тормозит: сеть, критик или картинки.
void main() {
  late AppDatabase database;

  setUp(() {
    database = AppDatabase.inMemory();
  });

  tearDown(() async {
    await database.close();
  });

  test('тайминги этапов пишутся в журнал одной строкой', () async {
    final List<String> lines = <String>[];
    final GenerationAuditLog audit = GenerationAuditLog(onLine: lines.add);
    final GenerationPPathRunner runner = GenerationPPathRunner(
      caller: _OneUnitCaller(),
      runStore: DriftGenerationRunStore(database),
      importer: (String runId, String? deckId, String deckName) async => 0,
      clock: const _FixedClock(),
      audit: audit,
    );

    await runner.run(_request(), runId: 'run-timing');
    audit.dispose();

    final String text = lines.join('\n');
    for (final String stage in <String>[
      'ROUTER',
      'PLAN',
      'GENERATION',
      'CRITIC',
      'IMAGES',
    ]) {
      expect(
        text,
        matches(RegExp('$stage=\\d+ ms')),
        reason:
            'в журнале нет замера этапа $stage; '
            'строки тайминга:\n'
            '${lines.where((String line) => line.contains('=')).join('\n')}',
      );
    }
  });
}

GenerationRunRequest _request() {
  const String text =
      'Сила равна произведению массы на ускорение.\n'
      'Импульс тела сохраняется в замкнутой системе.';
  return GenerationRunRequest(
    documents: <ParsedDocument>[
      ParsedDocument(
        format: DocumentFormat.txt,
        fileName: 'физика.txt',
        text: text,
        sections: <ParsedSection>[ParsedSection(start: 0, end: text.length)],
      ),
    ],
    account: testProviderAccount(modelId: 'deepseek-chat'),
    deckName: 'Тайминги',
    requestedCards: 2,
  );
}

class _OneUnitCaller implements PayloadCardCaller {
  @override
  String get promptVersion => 'gen-ru-v13';

  @override
  Future<GenerationResult> generate(
    GenerationRequest request, {
    CancelToken? cancelToken,
    CardPayloadSink? payloadSink,
  }) async {
    payloadSink?.call(
      <Map<String, Object?>>[
        for (var index = 0; index < request.limit; index++)
          <String, Object?>{
            'front': 'Вопрос $index?',
            'back': 'Ответ $index.',
            'card_type': 'basic',
            'source_excerpt': request.materialsText.split('\n').last,
          },
      ],
      null,
    );
    return GenerationResult(
      provider: GenerationProvider.openai,
      model: request.account.modelId,
      promptVersion: promptVersion,
      cards: const <GeneratedCard>[],
      usage: const TokenUsage(
        promptTokens: 10,
        completionTokens: 5,
        totalTokens: 15,
      ),
    );
  }
}

class _FixedClock implements Clock {
  const _FixedClock();

  @override
  DateTime now() => DateTime.utc(2026, 12, 3, 10);
}
