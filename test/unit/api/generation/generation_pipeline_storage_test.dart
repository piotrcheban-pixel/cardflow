// Сбой локального хранилища в генерации: ADR-048 → ADR-059.
//
// Итерация «Фикс сохранения данных генерации»: журнал `generation_jobs` —
// диагностическая запись, а не условие выдачи карточек. Сбой записи/чтения
// журнала (например `attempt to write a readonly database`, когда приложение
// запущено Low-integrity процессом из каталога проекта) больше не отменяет
// генерацию: карточки доходят до предпросмотра, реальная причина попадает в
// debug-диагностику, результат помечается `journalUnavailable`.
//
// Сбой записи **карточек** остаётся фатальным — это данные пользователя
// (проверяется в `test/integration/generation_storage_readonly_flow_test.dart`).
import 'package:flutter_test/flutter_test.dart';

import 'package:cardflow/api/generation/generation_diagnostics.dart';
import 'package:cardflow/api/generation/generation_pipeline.dart';
import 'package:cardflow/api/generation/system_prompt.dart';
import 'package:cardflow/domain/generation/generated_card.dart';
import 'package:cardflow/domain/generation/generation_chunker.dart';
import 'package:cardflow/domain/generation/generation_error.dart';
import 'package:cardflow/domain/generation/generation_job.dart';
import 'package:cardflow/domain/generation/generation_provider.dart';
import 'package:cardflow/domain/generation/generation_result.dart';
import 'package:cardflow/domain/generation/generation_run.dart';
import 'package:cardflow/domain/text/document_format.dart';
import 'package:cardflow/domain/text/parsed_document.dart';

import '../../../helpers/generation_fakes.dart';
import '../../../helpers/generation_plan_fakes.dart';

/// Материал с одним разделом — минимум для плана из одного фрагмента.
ParsedDocument docOf(String text) {
  return ParsedDocument(
    format: DocumentFormat.txt,
    fileName: 'материал.txt',
    text: text,
    sections: <ParsedSection>[ParsedSection(start: 0, end: text.length)],
  );
}

/// Ответ модели с одной карточкой — штатный успешный фрагмент.
GenerationResult resultWithCard() {
  return GenerationResult(
    provider: GenerationProvider.openai,
    model: 'gpt-4o',
    promptVersion: systemPromptVersion,
    cards: <GeneratedCard>[makeGeneratedCard()],
    usage: const TokenUsage(
      promptTokens: 10,
      completionTokens: 20,
      totalTokens: 30,
    ),
  );
}

void main() {
  GenerationChunk chunk() => const GenerationChunk(
    index: 1,
    materialsText: 'материал лекции',
    sourceFiles: <String>['материал.txt'],
    limit: 10,
  );

  GenerationRunRequest request() => GenerationRunRequest(
    documents: <ParsedDocument>[docOf('материал лекции')],
    account: testProviderAccount(presetId: 'openai', modelId: 'gpt-4o'),
    deckName: 'Диагностика',
    wishes: 'Покороче',
  );

  GenerationPipeline pipelineWith({
    required GenerationJobRepository jobs,
    FakeGenerationCaller? caller,
    GenerationDiagnostics diagnostics = const GenerationDiagnostics(
      enabled: false,
    ),
  }) {
    return GenerationPipeline(
      caller:
          caller ?? FakeGenerationCaller(responses: <Object>[resultWithCard()]),
      jobRepository: jobs,
      cardStore: FakeGenerationCardStore(),
      planFactory: fixedPlanFactory(<GenerationChunk>[chunk()]),
      diagnostics: diagnostics,
      now: () => DateTime.utc(2026, 11, 29, 1),
      jobIdFactory: () => 'job-1',
    );
  }

  test('сбой записи журнала не отменяет карточки', () async {
    final FakeGenerationJobRepository jobs = FakeGenerationJobRepository(
      saveError: Exception('attempt to write a readonly database'),
    );

    // Ожидалось (ADR-059): генерация завершается и отдаёт карточки, несмотря
    // на сбой журнала; раньше здесь выбрасывался storageUnavailable.
    final GenerationRunResult result = await pipelineWith(jobs: jobs)
        .run(request());

    expect(result.cards, hasLength(1));
    expect(result.cards.single.front, 'Что такое FSRS?');
    expect(result.journalUnavailable, isTrue);
    expect(jobs.saved, isEmpty, reason: 'журнал недоступен — записей нет');
  });

  test('реальная причина сбоя журнала попадает в debug-диагностику', () async {
    final FakeGenerationJobRepository jobs = FakeGenerationJobRepository(
      saveError: Exception('attempt to write a readonly database'),
    );
    final List<String> messages = <String>[];

    await pipelineWith(
      jobs: jobs,
      diagnostics: GenerationDiagnostics(enabled: true, sink: messages.add),
    ).run(request());

    final String log = messages.join('\n');
    // Пользователю сырой текст не показывается (ADR-024), но диагност обязан
    // видеть настоящую системную ошибку, а не общую строку.
    expect(log, contains('сбой локального хранилища'));
    expect(log, contains('attempt to write a readonly database'));
  });

  test('сбой чтения журнала при повторе не блокирует добор', () async {
    final FakeGenerationJobRepository jobs = FakeGenerationJobRepository(
      readError: Exception('database is locked'),
    );
    final GenerationRunResult previous = GenerationRunResult(
      jobId: 'job-1',
      status: GenerationJobStatus.partial,
      cards: const <GeneratedCard>[],
      failures: <GenerationChunkFailure>[
        const GenerationChunkFailure(
          chunkIndex: 1,
          code: GenerationErrorCode.network,
          materialsText: 'материал лекции',
          limit: 10,
        ),
      ],
      tokensUsed: 0,
      estimatedTokens: 0,
      duplicatesRemoved: 0,
      chunkCount: 1,
      cancelled: false,
    );

    final GenerationRunResult result = await pipelineWith(jobs: jobs)
        .retryFailed(request(), previous);

    expect(result.cards, hasLength(1));
    expect(result.journalUnavailable, isTrue);
  });

  test('сеть и ответ модели не превращаются в storageUnavailable', () async {
    final FakeGenerationJobRepository jobs = FakeGenerationJobRepository();
    final FakeGenerationCaller caller = FakeGenerationCaller(
      responses: <Object>[
        const GenerationException(
          GenerationErrorCode.network,
          details: 'ошибка соединения',
        ),
      ],
    );
    final GenerationPipeline pipeline = pipelineWith(
      jobs: jobs,
      caller: caller,
    );

    final GenerationRunResult result = await pipeline.run(request());
    expect(result.cards, isEmpty);
    expect(result.failures, isNotEmpty);
    expect(result.failures.first.code, GenerationErrorCode.network);
    expect(result.journalUnavailable, isFalse, reason: 'журнал доступен');
    expect(
      result.failures.map((GenerationChunkFailure f) => f.code),
      isNot(contains(GenerationErrorCode.storageUnavailable)),
    );
  });
}
