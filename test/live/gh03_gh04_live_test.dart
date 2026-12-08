// Живые проверки GH-03/GH-04 с реальным ключом владельца.
//
// Запуск (по умолчанию skip):
//   $env:DEEPSEEK_API_KEY=...; $env:TEZO_LIVE_TESTS='1'
//   fvm flutter test --no-pub test/live/gh03_gh04_live_test.dart
//
// Ключ никогда не печатается и не пишется в файлы.
library;

import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:tezo/api/generation/card_generation_service.dart';
import 'package:tezo/api/generation/generation_p_path.dart';
import 'package:tezo/api/generation/payload_card_caller.dart';
import 'package:tezo/api/http/generation_http_client.dart';
import 'package:tezo/api/http/retry_policy.dart';
import 'package:tezo/api/parsers/docx_parser.dart';
import 'package:tezo/api/parsers/pdf_parser.dart';
import 'package:tezo/api/providers/generation_adapters.dart';
import 'package:tezo/data/db/app_database.dart';
import 'package:tezo/data/generation/drift_generation_run_store.dart';
import 'package:tezo/domain/generation/document_image.dart';
import 'package:tezo/domain/generation/generated_card.dart';
import 'package:tezo/domain/generation/generation_request.dart';
import 'package:tezo/domain/generation/generation_result.dart';
import 'package:tezo/domain/generation/generation_run.dart';
import 'package:tezo/domain/generation/provider_account.dart';
import 'package:tezo/domain/generation/provider_preset.dart';
import 'package:tezo/domain/generation/ports.dart';
import 'package:tezo/domain/text/document_format.dart';
import 'package:tezo/domain/text/parsed_document.dart';

import '../helpers/generation_fakes.dart';
import '../unit/api/parsers/fixtures/document_fixtures.dart';
import 'support/live_test_config.dart';

void main() {
  final Map<String, String> env = Platform.environment;
  final String? apiKey = env['DEEPSEEK_API_KEY'];
  final String? skipReason = liveDetailedTestsSkipReason(
    apiKey: apiKey,
    keyVariable: 'DEEPSEEK_API_KEY',
    environment: env,
  );
  final String baseUrl = env['DEEPSEEK_BASE_URL'] ?? 'https://api.deepseek.com';
  final String model = env['DEEPSEEK_MODEL'] ?? 'deepseek-chat';

  ProviderAccount account() => ProviderAccount.fromPreset(
    providerPresetById('deepseek')!,
    id: 'deepseek-live',
  ).copyWith(baseUrl: baseUrl, modelId: model);

  test('GH-03: дословное извлечение Q&A не вызывает модель', () async {
    final String text = <String>[
      'Вопросы к работе 5',
      '1. Что такое асинхронный двигатель?',
      '2. Как устроен ротор?',
      '',
      'Теоретический материал',
      'Двигатель преобразует энергию.',
      '',
      'Ответы к работе 5',
      '1. Асинхронный двигатель — машина переменного тока.',
      '2. Ротор состоит из сердечника и обмотки.',
    ].join('\n');
    final AppDatabase db = AppDatabase.inMemory();
    addTearDown(db.close);
    final _CountingCaller caller = _CountingCaller();
    final GenerationPPathRunner runner = GenerationPPathRunner(
      caller: caller,
      runStore: DriftGenerationRunStore(db),
      clock: const _FixedClock(),
    );
    final ParsedDocument document = ParsedDocument(
      format: DocumentFormat.txt,
      fileName: 'metodichka.txt',
      text: text,
      sections: <ParsedSection>[
        ParsedSection(start: 0, end: text.length, title: 'Работа 5'),
      ],
    );
    final GenerationRunResult result = await runner.run(
      GenerationRunRequest(
        documents: <ParsedDocument>[document],
        account: account(),
        deckName: 'Работа 5',
        wishes:
            'Извлеки вопросы из начала методички и соответствующие ответы '
            'из конца дословно, ничего не меняя',
        requestedCards: 10,
      ),
      runId: 'live-gh03',
    );
    expect(caller.calls, 0, reason: 'извлечение детерминированное');
    expect(result.cards.map((GeneratedCard card) => card.front), <String>[
      '1. Что такое асинхронный двигатель?',
      '2. Как устроен ротор?',
    ]);
    expect(result.cards.first.back, contains('машина переменного тока'));
  }, skip: skipReason);

  test('GH-04: DOCX/PDF-изображения доходят до модели и до карточек', () async {
    final Dio dio = Dio(
      BaseOptions(
        connectTimeout: const Duration(seconds: 20),
        receiveTimeout: const Duration(minutes: 5),
      ),
    );
    addTearDown(() => dio.close(force: true));
    final AppDatabase db = AppDatabase.inMemory();
    addTearDown(db.close);
    final CardGenerationService service = CardGenerationService(
      adapters: generationAdapters,
      apiKeyStore: FakeApiKeyStore(<String, String>{'deepseek-live': apiKey!}),
      httpClient: GenerationHttpClient(dio: dio, retryPolicy: RetryPolicy()),
    );
    final Uint8List png = pngFixture(width: 420, height: 320);
    final ParsedDocument docx = await const DocxParser().parse(
      buildDocxWithImage(
        paragraphs: <String>[
          'Лабораторная работа 5. Асинхронный двигатель.',
          'На схеме показано устройство асинхронного двигателя.',
        ],
        imageBytes: png,
        caption: 'Схема устройства асинхронного двигателя',
      ),
      fileName: 'lab5.docx',
    );
    final ParsedDocument pdf = await const PdfParser().parse(
      buildPdfWithEmbeddedImage(
        imageBytes: jpegFixture(width: 420, height: 320),
        text:
            'Scheme of asynchronous motor connection. '
            'The drawing shows winding connection.',
      ),
      fileName: 'lab5.pdf',
    );
    final GenerationPPathRunner runner = GenerationPPathRunner(
      caller: service,
      runStore: DriftGenerationRunStore(db),
      clock: const _FixedClock(),
    );
    final GenerationRunResult result = await runner.run(
      GenerationRunRequest(
        documents: <ParsedDocument>[docx, pdf],
        documentImages: <DocumentImage>[...docx.images, ...pdf.images],
        account: account(),
        deckName: 'Работа 5',
        wishes:
            'Сделай 4 карточки по схемам из документов. В карточках, где '
            'уместна схема, обязательно укажи её в question_image_ids.',
        requestedCards: 4,
      ),
      runId: 'live-gh04',
    );
    expect(result.cards, isNotEmpty);
    final int withImages = result.cards
        .where((GeneratedCard card) => card.questionImages.isNotEmpty)
        .length;
    expect(
      withImages,
      greaterThan(0),
      reason:
          'ни одна карточка не получила изображение; '
          'cards=${result.cards.length} '
          'ids=${result.cards.map((GeneratedCard c) => c.front).toList()}',
    );
  }, skip: skipReason);
}

final class _CountingCaller implements PayloadCardCaller {
  int calls = 0;

  @override
  String get promptVersion => 'live-gh03';

  @override
  Future<GenerationResult> generate(
    GenerationRequest request, {
    CancelToken? cancelToken,
    CardPayloadSink? payloadSink,
  }) {
    calls++;
    throw StateError('модель не должна вызываться при извлечении');
  }
}

class _FixedClock implements Clock {
  const _FixedClock();

  @override
  DateTime now() => DateTime.utc(2026, 12, 8, 13);
}
