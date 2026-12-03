import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';

import 'package:cardflow/data/db/app_database.dart';
import 'package:cardflow/data/generation/drift_generation_card_store.dart';
import 'package:cardflow/data/generation/drift_generation_job_repository.dart';
import 'package:cardflow/data/transfer/media_store.dart';
import 'package:cardflow/api/prompts/system_prompt.dart';
import 'package:cardflow/domain/generation/generation_attachment.dart';
import 'package:cardflow/domain/generation/generation_error.dart';
import 'package:cardflow/domain/generation/generation_job.dart';
import 'package:cardflow/domain/generation/generation_run.dart';
import 'package:cardflow/domain/generation/provider_account.dart';
import 'package:cardflow/domain/text/document_format.dart';
import 'package:cardflow/domain/text/parsed_document.dart';
import 'package:cardflow/ui/state/app_providers.dart';

import '../helpers/fake_http_adapter.dart';
import '../helpers/generation_fakes.dart';
import '../helpers/settings_fakes.dart';

/// Интеграционный срез 3c на production-проводке (урок H1 итерации 2):
/// `app_providers` → `GenerationPipeline` → `CardGenerationService` → fake HTTP →
/// валидация A8.4 → `generation_jobs` (реальная drift-БД) → импорт карточек.
void main() {
  late AppDatabase database;
  late ProviderContainer container;
  late FakeHttpAdapter httpAdapter;
  late Directory mediaDirectory;

  Map<String, Object?> cardJson() => <String, Object?>{
    'front': 'Для чего нужен FSRS?',
    'back': 'Алгоритм интервального повторения.',
    'hint': null,
    'tags': <Object?>['fsrs'],
    'card_type': 'basic',
    // P5: цитата обязана быть в тексте своего юнита — иначе карточка
    // отклоняется (проверка происхождения). Текст документа ниже.
    'source_excerpt': 'Материал лекции про FSRS и интервальное повторение.',
    'source_file': 'лекция.txt',
    'image_id': null,
    'image_query': null,
  };

  Map<String, Object?> openAiPayload() => <String, Object?>{
    'choices': <Object?>[
      <String, Object?>{
        'message': <String, Object?>{
          'role': 'assistant',
          'content': jsonEncode(<String, Object?>{
            'cards': <Object?>[cardJson()],
          }),
        },
        'finish_reason': 'stop',
      },
    ],
    'usage': <String, Object?>{
      'prompt_tokens': 10,
      'completion_tokens': 20,
      'total_tokens': 30,
    },
  };

  setUp(() {
    database = AppDatabase.inMemory();
    mediaDirectory = Directory.systemTemp.createTempSync('cardflow_gen_flow_');
    httpAdapter = FakeHttpAdapter((options) => jsonResponse(openAiPayload()));
    container = ProviderContainer(
      overrides: <Override>[
        appDatabaseProvider.overrideWithValue(database),
        effectiveAppSettingsProvider.overrideWithValue(generationSettings()),
        mediaStoreProvider.overrideWithValue(MediaStore(mediaDirectory)),
        generationDioProvider.overrideWithValue(dioWithAdapter(httpAdapter)),
        apiKeyStoreProvider.overrideWithValue(
          FakeApiKeyStore(<String, String>{'openai': 'test-key-openai'}),
        ),
        generationSettingsStoreProvider.overrideWithValue(
          FakeGenerationSettingsStore(),
        ),
      ],
    );
  });

  tearDown(() async {
    container.dispose();
    await database.close();
    if (mediaDirectory.existsSync()) {
      mediaDirectory.deleteSync(recursive: true);
    }
  });

  ParsedDocument document() {
    const String text = 'Материал лекции про FSRS и интервальное повторение.';
    return ParsedDocument(
      format: DocumentFormat.txt,
      fileName: 'лекция.txt',
      text: text,
      sections: <ParsedSection>[ParsedSection(start: 0, end: text.length)],
    );
  }

  GenerationRunRequest request({
    String? targetDeckId,
    List<GenerationAttachment> images = const <GenerationAttachment>[],
    bool includeDocument = true,
    String presetId = 'openai',
    String modelId = 'gpt-4o-mini',
    ProviderAccount? account,
    int? requestedCards,
  }) {
    return GenerationRunRequest(
      documents: includeDocument
          ? <ParsedDocument>[document()]
          : const <ParsedDocument>[],
      images: images,
      account:
          account ?? testProviderAccount(presetId: presetId, modelId: modelId),
      deckName: 'Сгенерированная колода',
      targetDeckId: targetDeckId,
      requestedCards: requestedCards,
    );
  }

  /// Запрос генерации карточек, а не P8-классификатора изображений.
  bool isCardGeneration(RequestOptions options) {
    Object? data = options.data;
    if (data is String) {
      try {
        data = jsonDecode(data);
      } on FormatException {
        return false;
      }
    }
    if (data is! Map<String, Object?>) return false;
    final Object? messages = data['messages'];
    if (messages is! List<Object?> || messages.isEmpty) return false;
    final Object? first = messages.first;
    return first is Map<String, Object?> &&
        first['content'] == systemPromptGenRuV13;
  }

  Iterable<RequestOptions> cardRequests(FakeHttpAdapter adapter) =>
      adapter.requests.where(isCardGeneration);

  test(
    'production-граф: генерация → job done в БД → импорт в новую колоду',
    () async {
      final result = await container
          .read(generationRunnerProvider)
          .run(request());

      expect(result.status, GenerationJobStatus.done);
      expect(result.cards, hasLength(1));
      expect(result.tokensUsed, 30);
      expect(result.duplicatesRemoved, 0);
      expect(cardRequests(httpAdapter), hasLength(1));

      final GenerationJob job = (await container
          .read(generationJobRepositoryProvider)
          .jobById(result.jobId))!;
      expect(job.status, GenerationJobStatus.done);
      expect(job.provider, 'openai');
      expect(job.model, 'gpt-4o-mini');
      expect(job.tokensUsed, 30);
      expect(job.cardsCount, 1);
      expect(job.chunkCount, 1);
      expect(job.files, <String>['лекция.txt']);
      expect(job.promptVersion, systemPromptVersion);

      final imported = await container
          .read(generationCardStoreProvider)
          .importGeneratedCards(
            deckId: null,
            deckName: 'Сгенерированная колода',
            cards: result.cards,
            jobId: result.jobId,
            now: DateTime.utc(2026, 11, 14, 10),
          );
      expect(imported.importedCards, 1);
      expect(imported.skippedDuplicates, 0);

      final deckRows = await database.select(database.decks).get();
      expect(deckRows, hasLength(1));
      expect(deckRows.single.id, imported.deckId);
      final cardRows = await database.select(database.cards).get();
      expect(cardRows, hasLength(1));
      expect(cardRows.single.front, 'Для чего нужен FSRS?');
      expect(cardRows.single.deckId, imported.deckId);

      final importedJob = (await container
          .read(generationJobRepositoryProvider)
          .jobById(result.jobId))!;
      expect(importedJob.resultDeckId, imported.deckId);
      expect(importedJob.cardsCount, 1);
    },
  );

  test(
    'повторная генерация в ту же колоду отсеивает существующую карточку',
    () async {
      final first = await container
          .read(generationRunnerProvider)
          .run(request());
      final imported = await container
          .read(generationCardStoreProvider)
          .importGeneratedCards(
            deckId: null,
            deckName: 'Колода',
            cards: first.cards,
            jobId: first.jobId,
            now: DateTime.utc(2026),
          );

      // P-путь генерирует заново (сверки с колодой внутри него нет — это
      // обязанность импорта, SPEC A8.5 шаги 9–11); дубль отсекается при
      // сохранении в ту же колоду.
      final second = await container
          .read(generationRunnerProvider)
          .run(request(targetDeckId: imported.deckId));
      expect(second.cards, isNotEmpty);

      final secondImport = await container
          .read(generationCardStoreProvider)
          .importGeneratedCards(
            deckId: imported.deckId,
            deckName: 'Колода',
            cards: second.cards,
            jobId: second.jobId,
            now: DateTime.utc(2026, 1, 2),
          );
      expect(secondImport.importedCards, 0);
      expect(secondImport.skippedDuplicates, 1);
    },
  );

  test(
    'аккаунт DeepSeek: сохранённый ключ → запрос на https://api.deepseek.com',
    () async {
      // Ключ пишется в secure-storage-фейк так же, как это делает экран
      // провайдеров (ADR-020): id аккаунта === ключ хранилища.
      await container
          .read(apiKeyStoreProvider)
          .write('deepseek', 'sk-ds-test-key');

      final result = await container
          .read(generationRunnerProvider)
          .run(
            GenerationRunRequest(
              documents: <ParsedDocument>[document()],
              account: testProviderAccount(
                presetId: 'deepseek',
                modelId: 'deepseek-chat',
              ),
              deckName: 'DeepSeek колода',
            ),
          );

      expect(result.status, GenerationJobStatus.done);
      expect(result.cards, hasLength(1));
      expect(cardRequests(httpAdapter), hasLength(1));
      final sent = cardRequests(httpAdapter).single;
      expect(
        sent.uri.toString(),
        'https://api.deepseek.com/chat/completions',
        reason: 'запрос должен уйти на адрес аккаунта DeepSeek',
      );
      expect(sent.headers['Authorization'], 'Bearer sk-ds-test-key');
      final body = jsonDecode(sent.data! as String) as Map<String, Object?>;
      expect(body['model'], 'deepseek-chat');

      final GenerationJob job = (await container
          .read(generationJobRepositoryProvider)
          .jobById(result.jobId))!;
      expect(job.status, GenerationJobStatus.done);
      expect(job.provider, 'deepseek', reason: 'id аккаунта в generation_jobs');
      expect(job.model, 'deepseek-chat');
      expect(job.tokensUsed, 30);
    },
  );

  test('изображение + Vision: production-граф шлёт image_url, job.files хранит файл', () async {
    final GenerationAttachment image = GenerationAttachment(
      fileName: 'схема.png',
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
      ]),
    );

    final result = await container
        .read(generationRunnerProvider)
        .run(
          request(
            includeDocument: false,
            images: <GenerationAttachment>[image],
            modelId: 'gpt-4o',
            requestedCards: 1,
          ),
        );

    expect(result.status, GenerationJobStatus.done);
    expect(result.cards, hasLength(1));
    expect(cardRequests(httpAdapter), hasLength(1));
    final body = jsonDecode(
      cardRequests(httpAdapter).single.data! as String,
    ) as Map<String, Object?>;
    final messages = body['messages']! as List<Object?>;
    final user = messages[1]! as Map<String, Object?>;
    final content = user['content']! as List<Object?>;
    final imagePart = content[1]! as Map<String, Object?>;
    expect(imagePart['type'], 'image_url');
    expect(
      (imagePart['image_url']! as Map<String, Object?>)['url'],
      startsWith('data:image/png;base64,'),
    );

    final job = (await container
        .read(generationJobRepositoryProvider)
        .jobById(result.jobId))!;
    expect(job.files, <String>['схема.png']);
  });

  test('изображение + модель без Vision: ошибка без HTTP-запроса', () async {
    await container
        .read(apiKeyStoreProvider)
        .write('deepseek', 'sk-ds-test-key');
    final GenerationAttachment image = GenerationAttachment(
      fileName: 'схема.png',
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
      ]),
    );

    // TASK 02B-FINAL: план строится до запросов; изображения без Vision —
    // невалидный план, а не «упавший фрагмент» после сетевого вызова.
    await expectLater(
      container
          .read(generationRunnerProvider)
          .run(
            request(
              includeDocument: false,
              images: <GenerationAttachment>[image],
              // Подтверждённое отсутствие Vision — пользовательская настройка;
              // неизвестность (без visionConfigured) обрабатывается отдельно.
              account: testProviderAccount(
                presetId: 'deepseek',
                modelId: 'deepseek-chat',
              ).copyWith(supportsVision: false, visionConfigured: true),
            ),
          ),
      throwsA(
        isA<GenerationException>().having(
          (GenerationException error) => error.code,
          'code',
          GenerationErrorCode.visionUnsupported,
        ),
      ),
    );
    expect(httpAdapter.requests, isEmpty);
  });

  // Итерация 7.11 (owner-note): страницы PDF-скана уходят модели как image
  // parts одного фрагмента, а `job.files` хранит имя PDF один раз.
  test('PDF-скан: страницы PNG уходят как image parts', () async {
    final Uint8List png = Uint8List.fromList(<int>[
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
    ]);
    final List<GenerationAttachment> pages = <GenerationAttachment>[
      for (var page = 1; page <= 3; page++)
        GenerationAttachment(
          fileName: 'скан.pdf',
          mediaType: AttachmentMediaType.png,
          bytes: png,
          pageNumber: page,
          groupKey: '/tmp/скан.pdf',
        ),
    ];

    final GenerationRunResult result = await container
        .read(generationRunnerProvider)
        .run(
          request(
            includeDocument: false,
            images: pages,
            modelId: 'gpt-4o',
            requestedCards: 1,
          ),
        );

    expect(result.status, GenerationJobStatus.done);
    expect(cardRequests(httpAdapter), hasLength(1));
    final Map<String, Object?> body = jsonDecode(
      cardRequests(httpAdapter).single.data! as String,
    ) as Map<String, Object?>;
    final List<Object?> messages = body['messages']! as List<Object?>;
    final Map<String, Object?> user = messages[1]! as Map<String, Object?>;
    final List<Object?> content = user['content']! as List<Object?>;
    expect(content, hasLength(4), reason: 'текст + 3 страницы');
    expect((content.first! as Map<String, Object?>)['type'], 'text');
    for (final Object? part in content.skip(1)) {
      final Map<String, Object?> map = part! as Map<String, Object?>;
      expect(map['type'], 'image_url');
      expect(
        (map['image_url']! as Map<String, Object?>)['url'],
        startsWith('data:image/png;base64,'),
      );
    }

    final GenerationJob job = (await container
        .read(generationJobRepositoryProvider)
        .jobById(result.jobId))!;
    expect(job.files, <String>[
      'скан.pdf',
    ], reason: 'страницы одного PDF считаются одним файлом');
  });

  test('production-граф собирает реальные реализации генерации', () {
    expect(
      container.read(generationJobRepositoryProvider),
      isA<DriftGenerationJobRepository>(),
    );
    expect(
      container.read(generationCardStoreProvider),
      isA<DriftGenerationCardStore>(),
    );
    expect(container.read(documentGatewayProvider), isNotNull);
  });

  // Итерация 7.10, ADR-024: генерация по теме без единого файла.
  test(
    'production-граф: prompt-only — пустой <materials> и тема в <wishes>',
    () async {
      final FakeHttpAdapter adapter = FakeHttpAdapter(
        (options) => jsonResponse(openAiPayload()),
      );
      final ProviderContainer local = ProviderContainer(
        overrides: <Override>[
          appDatabaseProvider.overrideWithValue(database),
          effectiveAppSettingsProvider.overrideWithValue(generationSettings()),
          mediaStoreProvider.overrideWithValue(MediaStore(mediaDirectory)),
          generationDioProvider.overrideWithValue(dioWithAdapter(adapter)),
          apiKeyStoreProvider.overrideWithValue(
            FakeApiKeyStore(<String, String>{'openai': 'test-key-openai'}),
          ),
          generationSettingsStoreProvider.overrideWithValue(
            FakeGenerationSettingsStore(),
          ),
        ],
      );
      addTearDown(local.dispose);

      final GenerationRunResult result = await local
          .read(generationRunnerProvider)
          .run(
            GenerationRunRequest(
              documents: const <ParsedDocument>[],
              account: testProviderAccount(
                presetId: 'openai',
                modelId: 'gpt-4o-mini',
              ),
              deckName: 'Фотосинтез',
              wishes: 'Фотосинтез: световая и темновая фазы',
              requestedCards: 1,
            ),
          );

      expect(result.status, GenerationJobStatus.done);
      expect(result.cards, hasLength(1));
      final Iterable<RequestOptions> generation = adapter.requests.where(
        isCardGeneration,
      );
      expect(generation, hasLength(1));
      final body =
          jsonDecode(generation.single.data! as String) as Map<String, Object?>;
      final messages = body['messages']! as List<Object?>;
      final userContent =
          (messages[1]! as Map<String, Object?>)['content']! as String;
      expect(userContent, contains('<materials></materials>'));
      expect(
        userContent,
        contains('<wishes>\nФотосинтез: световая и темновая фазы\n</wishes>'),
      );

      final GenerationJob job = (await local
          .read(generationJobRepositoryProvider)
          .jobById(result.jobId))!;
      expect(job.status, GenerationJobStatus.done);
      expect(job.files, isEmpty);
      expect(job.promptVersion, systemPromptVersion);
      expect(job.cardsCount, 1);
    },
  );
}
