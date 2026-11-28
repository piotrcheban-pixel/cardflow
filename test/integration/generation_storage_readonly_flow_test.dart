// Интеграционный срез: генерация на **настоящей read-only БД** (ADR-059).
//
// Воспроизводит окружение владельца, в котором приложение запущено
// Low-integrity процессом из каталога проекта: SQLite открывается read-only,
// чтение библиотеки работает, первая запись падает
// `attempt to write a readonly database`.
//
// Проводка — production-классы хранилища: `openAppDatabaseWithRecovery`,
// `DriftGenerationJobRepository`, `DriftGenerationCardStore`, `MediaStore`.
// Вызов модели заменён фейком: в CI нет сети и ключей (ADR-014), а дефект —
// в слое хранения, не у провайдера.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'package:cardflow/api/generation/generation_pipeline.dart';
import 'package:cardflow/api/generation/system_prompt.dart';
import 'package:cardflow/data/db/app_database.dart';
import 'package:cardflow/data/db/database_opener.dart';
import 'package:cardflow/data/generation/drift_generation_card_store.dart';
import 'package:cardflow/data/generation/drift_generation_job_repository.dart';
import 'package:cardflow/data/transfer/media_store.dart';
import 'package:cardflow/domain/generation/generated_card.dart';
import 'package:cardflow/domain/generation/generation_chunker.dart';
import 'package:cardflow/domain/generation/generation_error.dart';
import 'package:cardflow/domain/generation/generation_job.dart';
import 'package:cardflow/domain/generation/generation_provider.dart';
import 'package:cardflow/domain/generation/generation_result.dart';
import 'package:cardflow/domain/generation/generation_run.dart';
import 'package:cardflow/domain/text/document_format.dart';
import 'package:cardflow/domain/text/parsed_document.dart';

import '../helpers/file_permissions.dart';
import '../helpers/generation_fakes.dart';
import '../helpers/generation_plan_fakes.dart';

void main() {
  late Directory base;
  late Directory mediaRoot;
  late AppDatabase database;
  late File databaseFile;
  final DateTime now = DateTime.utc(2026, 11, 29, 1);

  setUp(() async {
    base = await Directory.systemTemp.createTemp('cardflow_ro_flow_');
    mediaRoot = await Directory.systemTemp.createTemp('cardflow_ro_media_');
    // Схема создаётся обычной записью и затем файл переводится в read-only.
    final AppDatabase writer = await openAppDatabase(baseDirectory: base);
    await writer.close();
    databaseFile = File(
      p.join(base.path, appDataDirectoryName, appDatabaseFileName),
    );
    await setFileReadOnly(databaseFile, readOnly: true);

    final OpenedDatabase opened = await openAppDatabaseWithRecovery(
      baseDirectory: base,
    );
    expect(
      opened.storageReadOnly,
      isTrue,
      reason: 'проба обязана распознать недоступность записи',
    );
    database = opened.database;
  });

  tearDown(() async {
    await database.close();
    if (databaseFile.existsSync()) {
      await setFileReadOnly(databaseFile, readOnly: false);
    }
    for (final Directory dir in <Directory>[base, mediaRoot]) {
      if (dir.existsSync()) await dir.delete(recursive: true);
    }
  });

  GenerationRunRequest request() {
    const String text = 'Материал лекции про FSRS и интервальное повторение.';
    return GenerationRunRequest(
      documents: <ParsedDocument>[
        ParsedDocument(
          format: DocumentFormat.txt,
          fileName: 'лекция.txt',
          text: text,
          sections: <ParsedSection>[ParsedSection(start: 0, end: text.length)],
        ),
      ],
      account: testProviderAccount(presetId: 'openai', modelId: 'gpt-4o'),
      deckName: 'Колода read-only',
    );
  }

  GenerationPipeline pipelineWith(FakeGenerationCaller caller) {
    return GenerationPipeline(
      caller: caller,
      jobRepository: DriftGenerationJobRepository(database),
      cardStore: DriftGenerationCardStore(
        database,
        mediaStore: MediaStore(mediaRoot),
      ),
      planFactory: fixedPlanFactory(<GenerationChunk>[
        const GenerationChunk(
          index: 1,
          materialsText: 'Материал лекции про FSRS и интервальное повторение.',
          sourceFiles: <String>['лекция.txt'],
          limit: 10,
        ),
      ]),
      now: () => now,
      jobIdFactory: () => 'job-readonly',
    );
  }

  test(
    'read-only БД: карточки возвращаются, журнал помечен недоступным',
    () async {
      final FakeGenerationCaller caller = FakeGenerationCaller(
        responses: <Object>[
          GenerationResult(
            provider: GenerationProvider.openai,
            model: 'gpt-4o',
            promptVersion: systemPromptVersion,
            cards: <GeneratedCard>[makeGeneratedCard()],
            usage: const TokenUsage(
              promptTokens: 10,
              completionTokens: 20,
              totalTokens: 30,
            ),
          ),
        ],
      );

      // Ожидалось (ADR-059): генерация не падает из-за журнала — карточки
      // доходят до предпросмотра, причина остаётся в диагностике.
      final GenerationRunResult result = await pipelineWith(caller)
          .run(request());

      expect(result.cards, hasLength(1));
      expect(result.journalUnavailable, isTrue);
      expect(
        await database.select(database.generationJobs).get(),
        isEmpty,
        reason: 'в read-only БД журнал не мог быть записан',
      );
    },
  );

  test('read-only БД: импорт честно сообщает storageUnavailable', () async {
    final DriftGenerationCardStore store = DriftGenerationCardStore(
      database,
      mediaStore: MediaStore(mediaRoot),
    );

    // Данные пользователя не подменяются: сохранить карточку нельзя — это
    // отдельная фатальная ошибка (ADR-048 §3 остаётся в силе для карточек).
    await expectLater(
      store.importGeneratedCards(
        deckId: null,
        deckName: 'Колода read-only',
        cards: <GeneratedCard>[makeGeneratedCard()],
        jobId: 'job-readonly',
        now: now,
      ),
      throwsA(
        isA<GenerationException>().having(
          (GenerationException error) => error.code,
          'code',
          GenerationErrorCode.storageUnavailable,
        ),
      ),
    );
    expect(
      await database.select(database.cards).get(),
      isEmpty,
      reason: 'транзакция откатилась, частичных записей нет',
    );
  });

  test('read-only БД: реальная причина сбоя — в details исключения', () async {
    final DriftGenerationJobRepository jobs = DriftGenerationJobRepository(
      database,
    );

    Object? caught;
    try {
      await jobs.save(
        GenerationJob(
          id: 'job-readonly',
          status: GenerationJobStatus.running,
          createdAt: now,
        ),
      );
    } on Object catch (error) {
      caught = error;
    }

    expect(caught, isA<GenerationException>());
    final GenerationException failure = caught! as GenerationException;
    expect(failure.code, GenerationErrorCode.storageUnavailable);
    expect(failure.details, contains('save generation_jobs'));
    // Сырой текст системной ошибки сохраняется в details (не в UI): по нему
    // диагност отличает readonly от нехватки места и блокировки.
    expect(
      failure.details!.toLowerCase(),
      anyOf(contains('readonly'), contains('read-only'), contains('locked')),
    );
  });
}
