import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';

import 'package:cardflow/api/prompts/intent_router_prompt.dart';
import 'package:cardflow/data/db/app_database.dart';
import 'package:cardflow/data/transfer/media_store.dart';
import 'package:cardflow/domain/generation/generation_error.dart';
import 'package:cardflow/domain/generation/generation_job.dart';
import 'package:cardflow/domain/generation/generation_run.dart';
import 'package:cardflow/domain/text/document_format.dart';
import 'package:cardflow/domain/text/parsed_document.dart';
import 'package:cardflow/ui/state/app_providers.dart';

import '../helpers/fake_http_adapter.dart';
import '../helpers/generation_fakes.dart';
import '../helpers/settings_fakes.dart';

/// Production-проводка + ограничение `<wishes>` (итерация «Строгая
/// фильтрация», ШАГ 1).
///
/// Проверяется **фактическое тело запроса** к модели: при пожелании «только
/// работа №5» провайдер не должен получить материал других работ. Это
/// сквозной тест стыка «просьба пользователя → план → HTTP-тело», а не тест
/// отдельного слоя: дефект владельца (44 карточки вместо работы №5) родился
/// именно на стыке.
void main() {
  late AppDatabase database;
  late ProviderContainer container;
  late FakeHttpAdapter httpAdapter;
  late Directory mediaDirectory;

  ParsedDocument journal() {
    final List<String> sections = <String>[
      'Оформление отчёта. Все надписи выполняют чернилами.',
      'Работа №4. Трансформатор. Опыт холостого хода трансформатора.',
      'Работа №5. Асинхронный двигатель с короткозамкнутым ротором.',
      'Работа №2. Резонанс напряжений в цепи переменного тока.',
    ];
    final StringBuffer buffer = StringBuffer();
    final List<ParsedSection> parsed = <ParsedSection>[];
    for (var index = 0; index < sections.length; index++) {
      if (index > 0) buffer.write('\n\n');
      final int start = buffer.length;
      buffer.write(sections[index]);
      parsed.add(ParsedSection(start: start, end: buffer.length));
    }
    return ParsedDocument(
      format: DocumentFormat.pdf,
      fileName: 'журнал.pdf',
      text: buffer.toString(),
      sections: parsed,
    );
  }

  Map<String, Object?> openAiPayload() => <String, Object?>{
    'choices': <Object?>[
      <String, Object?>{
        'message': <String, Object?>{
          'role': 'assistant',
          'content': jsonEncode(<String, Object?>{
            'cards': <Object?>[
              <String, Object?>{
                'front': 'Как рассчитывают скольжение ротора?',
                'back': r'$s = (n_1 - n_2)/n_1$',
                'hint': null,
                'tags': <Object?>['асинхронный двигатель'],
                'card_type': 'basic',
                'source_excerpt': null,
                'source_file': 'журнал.pdf',
                'image_id': null,
                'image_query': null,
              },
            ],
          }),
        },
        'finish_reason': 'stop',
      },
    ],
    'usage': <String, Object?>{'total_tokens': 40},
  };

  setUp(() {
    database = AppDatabase.inMemory();
    mediaDirectory = Directory.systemTemp.createTempSync('cardflow_scope_');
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

  /// Запрос LLM-роутера пожеланий: его <units> намеренно содержат заголовки
  /// всех работ (иначе выбор невозможен). Проверка утечки материала смотрит
  /// только запросы генерации карточек.
  bool isRouterRequest(RequestOptions options) {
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
        first['content'] == intentRouterSystemPrompt;
  }

  /// Пользовательские сообщения запросов **генерации** (без роутера).
  ///
  /// Системный промпт не включается: в нём есть примеры слов, которые не
  /// должны влиять на проверку материала.
  String requestText() {
    final List<String> messages = <String>[];
    for (final options in httpAdapter.requests) {
      if (isRouterRequest(options)) continue;
      Object? data = options.data;
      if (data is String) {
        try {
          data = jsonDecode(data);
        } on FormatException {
          continue;
        }
      }
      if (data is! Map<String, Object?>) continue;
      final Object? rawMessages = data['messages'];
      if (rawMessages is! List<Object?>) continue;
      for (final Object? raw in rawMessages) {
        if (raw is! Map<String, Object?>) continue;
        if (raw['role'] != 'user') continue;
        final Object? content = raw['content'];
        if (content is String) messages.add(content);
      }
    }
    return messages.join('\n---\n');
  }

  test('пожелание «только работа №5»: тело запроса без других работ', () async {
    await container
        .read(generationRunnerProvider)
        .run(
          GenerationRunRequest(
            documents: <ParsedDocument>[journal()],
            account: testProviderAccount(
              presetId: 'openai',
              modelId: 'gpt-4o-mini',
            ),
            deckName: 'Электротехника',
            wishes: 'Сделай 10 карточек только по работе №5',
            requestedCards: 10,
          ),
        );

    expect(httpAdapter.requests, isNotEmpty);
    final String body = requestText();
    expect(body, contains('Работа №5'));
    expect(body, contains('Асинхронный двигатель'));
    expect(
      body,
      isNot(contains('Трансформатор')),
      reason: 'материал работы №4 не должен уходить провайдеру',
    );
    expect(body, isNot(contains('Резонанс')));
    expect(body, isNot(contains('Оформление отчёта')));
  });

  test(
    'названного раздела нет: ошибка wishesScopeNotFound, запроса нет',
    () async {
      await expectLater(
        container
            .read(generationRunnerProvider)
            .run(
              GenerationRunRequest(
                documents: <ParsedDocument>[journal()],
                account: testProviderAccount(
                  presetId: 'openai',
                  modelId: 'gpt-4o-mini',
                ),
                deckName: 'Электротехника',
                wishes: 'Сделай 10 карточек только по Работе №9',
                requestedCards: 10,
              ),
            ),
        throwsA(
          isA<GenerationException>().having(
            (GenerationException error) => error.code,
            'code',
            GenerationErrorCode.wishesScopeNotFound,
          ),
        ),
      );
      expect(
        httpAdapter.requests.where(
          (RequestOptions options) => !isRouterRequest(options),
        ),
        isEmpty,
        reason:
            'генерация карточек не должна получать материал по чужой теме '
            '(роутер видит только оглавление)',
      );
      final GenerationJobRow row = await database
          .select(database.generationJobs)
          .getSingle();
      expect(row.status, GenerationJobStatus.error.name);
      expect(row.errorCode, GenerationErrorCode.wishesScopeNotFound.name);
    },
  );

  test('без ограничения материал уходит целиком', () async {
    await container
        .read(generationRunnerProvider)
        .run(
          GenerationRunRequest(
            documents: <ParsedDocument>[journal()],
            account: testProviderAccount(
              presetId: 'openai',
              modelId: 'gpt-4o-mini',
            ),
            deckName: 'Электротехника',
            wishes: 'Сделай 10 карточек',
            requestedCards: 10,
          ),
        );

    final String body = requestText();
    expect(body, contains('Трансформатор'));
    expect(body, contains('Резонанс'));
    expect(body, contains('Работа №5'));
  });
}
