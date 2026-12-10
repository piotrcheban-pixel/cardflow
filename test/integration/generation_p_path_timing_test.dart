import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:tezo/api/generation/generation_audit.dart';
import 'package:tezo/api/generation/generation_p_path.dart';
import 'package:tezo/api/generation/payload_card_caller.dart';
import 'package:tezo/data/db/app_database.dart';
import 'package:tezo/data/generation/drift_generation_run_store.dart';
import 'package:tezo/domain/generation/generated_card.dart';
import 'package:tezo/domain/generation/generation_provider.dart';
import 'package:tezo/domain/generation/generation_report.dart';
import 'package:tezo/domain/generation/generation_request.dart';
import 'package:tezo/domain/generation/generation_result.dart';
import 'package:tezo/domain/generation/generation_run.dart';
import 'package:tezo/domain/generation/ports.dart';
import 'package:tezo/domain/text/document_format.dart';
import 'package:tezo/domain/text/parsed_document.dart';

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

  // S2-DoD-4: технический отчёт Production-пути показывает реальную цену
  // прогона в ¥, cache-hit и токены из фактического расхода модели, а не из
  // счётчиков экрана. Часы фиксированы на off-peak (18:00 Beijing).
  test('отчёт P-пути: цена ¥ и cache-hit из фактического расхода', () async {
    const TokenUsage usage = TokenUsage(
      promptTokens: 1000,
      completionTokens: 500,
      totalTokens: 1500,
      cacheHitTokens: 400,
      cacheMissTokens: 600,
    );
    final GenerationPPathRunner runner = GenerationPPathRunner(
      caller: _OneUnitCaller(usage: usage),
      runStore: DriftGenerationRunStore(database),
      clock: const _FixedClock(),
    );

    final GenerationRunResult result = await runner.run(
      _request(modelId: 'deepseek-flash'),
      runId: 'run-cost',
    );

    final GenerationReport report = result.report!;
    final TokenUsage aggregated =
        report.tokensByStage[GenerationStage.generating]!;
    expect(aggregated.cacheHitTokens, isNotNull, reason: 'cache-hit доехал');
    expect(aggregated.cacheMissTokens, isNotNull, reason: 'cache-miss доехал');
    expect(
      report.cacheHitTokens,
      aggregated.cacheHitTokens,
      reason: 'отчёт берёт cache-hit из tokensByStage',
    );
    expect(report.cacheMissTokens, aggregated.cacheMissTokens);
    expect(report.promptTokens, aggregated.promptTokens);
    // Off-peak flash: 0.02 / 1.00 / 4.00 ¥ за 1M токенов.
    final double expected =
        (aggregated.cacheHitTokens! * 0.02 +
            aggregated.cacheMissTokens! * 1.00 +
            aggregated.completionTokens! * 4.00) /
        1000000;
    expect(report.costCny, closeTo(expected, 1e-12));
  });
}

GenerationRunRequest _request({String modelId = 'deepseek-chat'}) {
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
    account: testProviderAccount(modelId: modelId),
    deckName: 'Тайминги',
    requestedCards: 2,
  );
}

class _OneUnitCaller implements PayloadCardCaller {
  _OneUnitCaller({
    this.usage = const TokenUsage(
      promptTokens: 10,
      completionTokens: 5,
      totalTokens: 15,
    ),
  });

  /// Расход, который «сообщил провайдер».
  final TokenUsage usage;

  @override
  String get promptVersion => 'gen-ru-v13';

  @override
  Future<GenerationResult> generate(
    GenerationRequest request, {
    CancelToken? cancelToken,
    CardPayloadSink? payloadSink,
  }) async {
    payloadSink?.call(<Map<String, Object?>>[
      for (var index = 0; index < request.limit; index++)
        <String, Object?>{
          'front': 'Вопрос $index?',
          'back': 'Ответ $index.',
          'card_type': 'basic',
          'source_excerpt': request.materialsText.split('\n').last,
        },
    ], null);
    return GenerationResult(
      provider: GenerationProvider.openai,
      model: request.account.modelId,
      promptVersion: promptVersion,
      cards: const <GeneratedCard>[],
      usage: usage,
    );
  }
}

class _FixedClock implements Clock {
  const _FixedClock();

  @override
  DateTime now() => DateTime.utc(2026, 12, 3, 10);
}
