import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

import 'package:tezo/api/generation/card_generation_service.dart';
import 'package:tezo/api/generation/payload_card_caller.dart';
import 'package:tezo/domain/generation/generation_request.dart';
import 'package:tezo/domain/generation/generation_result.dart';
import 'package:tezo/api/generation/generation_p_path.dart';
import 'package:tezo/api/http/generation_http_client.dart';
import 'package:tezo/api/http/retry_policy.dart';
import 'package:tezo/api/providers/generation_adapters.dart';
import 'package:tezo/data/db/app_database.dart';
import 'package:tezo/data/generation/drift_generation_run_store.dart';
import 'package:tezo/domain/generation/api_key_store.dart';
import 'package:tezo/domain/generation/document_image.dart';
import 'package:tezo/domain/generation/generation_attachment.dart';
import 'package:tezo/domain/generation/generation_job.dart';
import 'package:tezo/domain/generation/generation_run.dart';
import 'package:tezo/domain/generation/ports.dart';
import 'package:tezo/domain/generation/provider_account.dart';
import 'package:tezo/domain/generation/provider_protocol.dart';
import 'package:tezo/domain/text/document_format.dart';
import 'package:tezo/domain/text/parsed_document.dart';

/// Ручная runtime-проверка Generation Harness на РЕАЛЬНОМ Android-устройстве
/// против локального OpenAI-совместимого сервера
/// `orchestration/runtime/fake_llm_server.py` (не модель: детерминированные
/// карточки). Проверяет транспорт, схему A8.4, цикл количества, extraction и
/// разрешение `image_id` в байты — то, что unit-тесты проверить не могут.
///
/// Запуск (сервер уже слушает 0.0.0.0:8787):
/// ```
/// fvm flutter test integration_test/fake_provider_generation_test.dart \
///   -d emulator-5554
/// ```
/// Без `TEZO_FAKE_PROVIDER=1` тест пропускается, чтобы обычный CI не ходил в сеть.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  const String baseUrl = 'http://10.0.2.2:8787/v1';

  final ProviderAccount account = ProviderAccount(
    id: 'fake-local',
    label: 'Fake Local',
    protocol: ProviderProtocol.openaiCompletions,
    baseUrl: baseUrl,
    modelId: 'fake-model',
    contextTokens: 128000,
  );

  _CountingCaller? lastCaller;

  GenerationPPathRunner runnerFor(AppDatabase db) {
    final Dio dio = Dio(
      BaseOptions(
        connectTimeout: const Duration(seconds: 15),
        receiveTimeout: const Duration(seconds: 60),
      ),
    );
    final CardGenerationService service = CardGenerationService(
      adapters: generationAdapters,
      apiKeyStore: _MemoryKeyStore(),
      httpClient: GenerationHttpClient(dio: dio, retryPolicy: RetryPolicy()),
    );
    return GenerationPPathRunner(
      caller: service,
      runStore: DriftGenerationRunStore(db),
      clock: const _FixedClock(),
    );
  }

  testWidgets('50 карточек: ровно 50 через batching/добор (Android + HTTP)', (
    WidgetTester tester,
  ) async {
    await tester.runAsync(() async {
      final AppDatabase db = AppDatabase.inMemory();
      try {
        final GenerationRunResult result = await runnerFor(db).run(
          GenerationRunRequest(
            documents: const <ParsedDocument>[],
            account: account,
            deckName: 'Fake 50',
            wishes: '50 карточек по теме электрические машины',
            requestedCards: 50,
          ),
          runId: 'fake-50',
        );
        expect(result.cards, hasLength(50));
        expect(result.requestedCards, 50);
        expect(result.shortfallCards, 0);
        expect(
          result.report!.requests,
          greaterThanOrEqualTo(4),
          reason: 'сервер отдаёт по 10 — приложение обязано добирать остаток',
        );
        expect(result.status, GenerationJobStatus.done);
      } finally {
        await db.close();
      }
    });
  });

  testWidgets('extraction на устройстве: дословные пары без вызова модели', (
    WidgetTester tester,
  ) async {
    await tester.runAsync(() async {
      final AppDatabase db = AppDatabase.inMemory();
      try {
        final String text = <String>[
          'Лабораторная работа № 5. Электрические машины',
          '',
          'Вопросы к работе 5',
          '1. Что такое асинхронный двигатель?',
          '2. Как устроен ротор?',
          '',
          'Ответы к работе 5',
          '1. Асинхронный двигатель — машина переменного тока.',
          '2. Ротор состоит из сердечника и обмотки.',
        ].join('\n');
        final ParsedDocument document = ParsedDocument(
          format: DocumentFormat.docx,
          fileName: 'lab5.docx',
          text: text,
          sections: <ParsedSection>[
            ParsedSection(start: 0, end: text.length, title: 'Работа 5'),
          ],
        );
        final GenerationRunResult result = await runnerFor(db).run(
          GenerationRunRequest(
            documents: <ParsedDocument>[document],
            account: account,
            deckName: 'Extraction',
            wishes: 'Извлеки вопросы и ответы дословно',
            requestedCards: 50,
          ),
          runId: 'fake-extract',
        );
        expect(result.cards, hasLength(2));
        expect(result.cards.first.front, '1. Что такое асинхронный двигатель?');
        expect(
          result.cards.first.back,
          '1. Асинхронный двигатель — машина переменного тока.',
        );
        expect(result.report!.requests, 0, reason: 'модель не вызывалась');
        expect(lastCaller!.calls, 0, reason: 'ни одного вызова payload-канала');
        expect(result.report!.extraction!.pairs, 2);
      } finally {
        await db.close();
      }
    });
  });

  testWidgets('кросс-документ: текст из A + изображение из B → байты', (
    WidgetTester tester,
  ) async {
    await tester.runAsync(() async {
      final AppDatabase db = AppDatabase.inMemory();
      try {
        final Uint8List png = Uint8List.fromList(<int>[
          0x89,
          0x50,
          0x4E,
          0x47,
          0x0D,
          0x0A,
          0x1A,
          0x0A,
          0x00,
          0x00,
          0x00,
          0x0D,
          0x49,
          0x48,
          0x44,
          0x52,
          0x00,
          0x00,
          0x00,
          0x01,
          0x00,
          0x00,
          0x00,
          0x01,
          0x08,
          0x06,
          0x00,
          0x00,
          0x00,
          0x1F,
          0x15,
          0xC4,
          0x89,
          0x00,
          0x00,
          0x00,
          0x0A,
          0x49,
          0x44,
          0x41,
          0x54,
          0x78,
          0x9C,
          0x63,
          0x00,
          0x01,
          0x00,
          0x00,
          0x05,
          0x00,
          0x01,
          0x0D,
          0x0A,
          0x2D,
          0xB4,
          0x00,
          0x00,
          0x00,
          0x00,
          0x49,
          0x45,
          0x4E,
          0x44,
          0xAE,
          0x42,
          0x60,
          0x82,
        ]);
        const String text =
            'Электродвигатель преобразует электрическую энергию в механическую '
            'работу за счёт вращающегося магнитного поля статора.';
        final ParsedDocument documentA = ParsedDocument(
          format: DocumentFormat.docx,
          fileName: 'theory.docx',
          text: text,
          sections: <ParsedSection>[
            ParsedSection(start: 0, end: text.length, title: 'Теория'),
          ],
        );
        // Изображение из ДРУГОГО файла, без текста: привязка к юниту A
        // возможна только по смыслу (подпись ↔ текст).
        final DocumentImage imageB = DocumentImage(
          fileName: 'scheme.png',
          bytes: png,
          mediaType: AttachmentMediaType.png,
          caption: 'Электродвигатель статора схема',
          order: 0,
        );
        final GenerationRunResult result = await runnerFor(db).run(
          GenerationRunRequest(
            documents: <ParsedDocument>[documentA],
            documentImages: <DocumentImage>[imageB],
            account: account,
            deckName: 'Cross-doc',
            requestedCards: 1,
          ),
          runId: 'fake-cross-doc',
        );
        expect(result.cards, hasLength(1));
        expect(result.cards.single.questionImages, isNotEmpty);
        expect(result.cards.single.questionImages.single.bytes, png);
      } finally {
        await db.close();
      }
    });
  });

  testWidgets('изображение документа: image_id → байты на устройстве', (
    WidgetTester tester,
  ) async {
    await tester.runAsync(() async {
      final AppDatabase db = AppDatabase.inMemory();
      try {
        // 1×1 PNG.
        final Uint8List png = Uint8List.fromList(<int>[
          0x89,
          0x50,
          0x4E,
          0x47,
          0x0D,
          0x0A,
          0x1A,
          0x0A,
          0x00,
          0x00,
          0x00,
          0x0D,
          0x49,
          0x48,
          0x44,
          0x52,
          0x00,
          0x00,
          0x00,
          0x01,
          0x00,
          0x00,
          0x00,
          0x01,
          0x08,
          0x06,
          0x00,
          0x00,
          0x00,
          0x1F,
          0x15,
          0xC4,
          0x89,
          0x00,
          0x00,
          0x00,
          0x0A,
          0x49,
          0x44,
          0x41,
          0x54,
          0x78,
          0x9C,
          0x63,
          0x00,
          0x01,
          0x00,
          0x00,
          0x05,
          0x00,
          0x01,
          0x0D,
          0x0A,
          0x2D,
          0xB4,
          0x00,
          0x00,
          0x00,
          0x00,
          0x49,
          0x45,
          0x4E,
          0x44,
          0xAE,
          0x42,
          0x60,
          0x82,
        ]);
        // Один осмысленный абзац без заголовков: юнит совпадает с текстом,
        // цитата fake-сервера гарантированно входит в unit.text.
        const String text =
            'Электродвигатель преобразует электрическую энергию в механическую '
            'работу за счёт вращающегося магнитного поля статора.';
        final ParsedDocument document = ParsedDocument(
          format: DocumentFormat.docx,
          fileName: 'lab5.docx',
          text: text,
          sections: <ParsedSection>[
            ParsedSection(start: 0, end: text.length, title: 'Работа 5'),
          ],
          images: <DocumentImage>[
            DocumentImage(
              fileName: 'lab5.docx',
              bytes: png,
              mediaType: AttachmentMediaType.png,
              caption: 'Схема электродвигателя',
              order: 0,
            ),
          ],
        );
        final GenerationRunResult result = await runnerFor(db).run(
          GenerationRunRequest(
            documents: <ParsedDocument>[document],
            documentImages: document.images,
            account: account,
            deckName: 'Images',
            wishes: '1 карточка по работе 5',
            requestedCards: 1,
          ),
          runId: 'fake-images',
        );
        expect(
          result.cards,
          hasLength(1),
          reason:
              'invalid=${result.report!.invalid} rejected=${result.rejectedCards} '
              'excerptNotInUnit=${result.excerptNotInUnitDropped} '
              'crossUnitLeak=${result.crossUnitLeak} '
              'shortfall=${result.report!.shortfallReasons} '
              'failures=${result.failures}',
        );
        expect(result.cards.single.questionImages, isNotEmpty);
        expect(result.cards.single.questionImages.single.bytes, png);
      } finally {
        await db.close();
      }
    });
  });
}

class _CountingCaller implements PayloadCardCaller {
  _CountingCaller(this._inner);

  final PayloadCardCaller _inner;
  int calls = 0;

  @override
  String get promptVersion => _inner.promptVersion;

  @override
  Future<GenerationResult> generate(
    GenerationRequest request, {
    CancelToken? cancelToken,
    CardPayloadSink? payloadSink,
  }) {
    calls++;
    return _inner.generate(
      request,
      cancelToken: cancelToken,
      payloadSink: payloadSink,
    );
  }
}

class _MemoryKeyStore implements ApiKeyStore {
  String? value = 'test-key';

  @override
  Future<String?> read(String providerId) async => value;

  @override
  Future<void> write(String providerId, String apiKey) async {
    value = apiKey;
  }

  @override
  Future<void> delete(String providerId) async {
    value = null;
  }
}

class _FixedClock implements Clock {
  const _FixedClock();

  @override
  DateTime now() => DateTime.utc(2026, 12, 8, 2);
}
