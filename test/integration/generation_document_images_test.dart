import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:tezo/api/generation/generation_p_path.dart';
import 'package:tezo/api/generation/payload_card_caller.dart';
import 'package:tezo/data/db/app_database.dart';
import 'package:tezo/data/generation/drift_generation_run_store.dart';
import 'package:tezo/domain/generation/document_image.dart';
import 'package:tezo/domain/generation/generated_card.dart';
import 'package:tezo/domain/generation/generation_attachment.dart';
import 'package:tezo/domain/generation/generation_provider.dart';
import 'package:tezo/domain/generation/generation_request.dart';
import 'package:tezo/domain/generation/generation_result.dart';
import 'package:tezo/domain/generation/generation_run.dart';
import 'package:tezo/domain/generation/ports.dart';
import 'package:tezo/domain/text/document_format.dart';
import 'package:tezo/domain/text/parsed_document.dart';

import '../helpers/generation_fakes.dart';

/// GH-04: изображение из документа доходит до модели и до карточки.
///
/// Проверяется сквозной путь: `ParsedDocument.images` → `request.documentImages`
/// → каталог `<images>`/Vision-часть запроса → `image_id` модели → проверка
/// против каталога → байты в `GeneratedCard.questionImages`.
void main() {
  late AppDatabase database;

  setUp(() {
    database = AppDatabase.inMemory();
  });

  tearDown(() async {
    await database.close();
  });

  const String sentence =
      'Электродвигатель преобразует электрическую энергию в механическую.';

  ParsedDocument documentWithImage(Uint8List bytes) {
    final String text =
        'Лабораторная работа № 5. Электрические машины\n$sentence';
    return ParsedDocument(
      format: DocumentFormat.docx,
      fileName: 'lab5.docx',
      text: text,
      sections: <ParsedSection>[
        ParsedSection(start: 0, end: text.length, title: 'Работа 5'),
      ],
      images: <DocumentImage>[
        DocumentImage(
          fileName: 'lab5.docx',
          bytes: bytes,
          mediaType: AttachmentMediaType.png,
          caption: 'Устройство электродвигателя',
          context: 'Схема электродвигателя постоянного тока',
          order: 0,
        ),
      ],
    );
  }

  test('изображение документа: каталог, Vision и байты в карточке', () async {
    final Uint8List pngBytes = Uint8List.fromList(<int>[1, 2, 3, 4, 5]);
    final ParsedDocument document = documentWithImage(pngBytes);
    final _ImageCaller caller = _ImageCaller(sentence);
    final GenerationPPathRunner runner = GenerationPPathRunner(
      caller: caller,
      runStore: DriftGenerationRunStore(database),
      clock: const _FixedClock(),
    );
    final GenerationRunResult result = await runner.run(
      GenerationRunRequest(
        documents: <ParsedDocument>[document],
        documentImages: document.images,
        account: testProviderAccount(modelId: 'deepseek-chat'),
        deckName: 'Работа 5',
        requestedCards: 1,
      ),
      runId: 'run-images-1',
    );

    expect(caller.requests, isNotEmpty);
    expect(
      caller.requests.first.documentImages,
      hasLength(1),
      reason: 'каталог документа уходит в запрос',
    );
    expect(result.cards, hasLength(1));
    final GeneratedCard card = result.cards.single;
    expect(
      card.questionImages,
      hasLength(1),
      reason: 'image_id разрешён в байты, а не отброшен',
    );
    expect(card.questionImages.single.bytes, pngBytes);
    expect(card.questionImages.single.provider, 'file');
    expect(
      card.issues.contains(CardIssueCode.imageIdUnknown),
      isFalse,
      reason: 'id из каталога юнита известен',
    );
  });

  test('неизвестный image_id не выдумывает иллюстрацию', () async {
    const String text =
        'Лабораторная работа № 5. Электрические машины\n$sentence';
    final ParsedDocument document = ParsedDocument(
      format: DocumentFormat.docx,
      fileName: 'lab5.docx',
      text: text,
      sections: <ParsedSection>[
        ParsedSection(start: 0, end: text.length, title: 'Работа 5'),
      ],
    );
    final _ImageCaller caller = _ImageCaller(sentence);
    final GenerationPPathRunner runner = GenerationPPathRunner(
      caller: caller,
      runStore: DriftGenerationRunStore(database),
      clock: const _FixedClock(),
    );
    final GenerationRunResult result = await runner.run(
      GenerationRunRequest(
        documents: <ParsedDocument>[document],
        // В документе нет изображений: `img1` модели не из чего разрешить —
        // карточка остаётся без иллюстрации и с честной пометкой.
        account: testProviderAccount(modelId: 'deepseek-chat'),
        deckName: 'Работа 5',
        requestedCards: 1,
      ),
      runId: 'run-images-2',
    );

    expect(result.cards, hasLength(1));
    expect(result.cards.single.questionImages, isEmpty);
    expect(
      result.cards.single.issues.contains(CardIssueCode.imageIdUnknown),
      isTrue,
      reason: 'id вне каталога не превращается в картинку',
    );
  });

  test('prompt-only/скан: image_id разрешается в байты (B1)', () async {
    final Uint8List bytes = Uint8List.fromList(<int>[5, 5, 5]);
    final DocumentImage image = DocumentImage(
      fileName: 'scan.png',
      bytes: bytes,
      mediaType: AttachmentMediaType.png,
      caption: 'Страница скана',
    );
    final _ImageCaller caller = _ImageCaller(sentence);
    final GenerationPPathRunner runner = GenerationPPathRunner(
      caller: caller,
      runStore: DriftGenerationRunStore(database),
      clock: const _FixedClock(),
    );
    final GenerationRunResult result = await runner.run(
      GenerationRunRequest(
        documents: const <ParsedDocument>[],
        documentImages: <DocumentImage>[image],
        account: testProviderAccount(modelId: 'deepseek-chat'),
        deckName: 'Скан',
        wishes: 'Электрические машины',
        requestedCards: 1,
      ),
      runId: 'run-images-4',
    );
    expect(result.cards, hasLength(1));
    expect(result.cards.single.questionImages.single.bytes, bytes);
    expect(
      result.cards.single.issues.contains(CardIssueCode.imageIdUnknown),
      isFalse,
    );
  });

  test('несколько изображений: порядок id и байт совпадает', () async {
    final Uint8List first = Uint8List.fromList(<int>[1, 1, 1]);
    final Uint8List second = Uint8List.fromList(<int>[2, 2, 2]);
    final ParsedDocument base = documentWithImage(first);
    final ParsedDocument document = ParsedDocument(
      format: base.format,
      fileName: base.fileName,
      text: base.text,
      sections: base.sections,
      images: <DocumentImage>[
        DocumentImage(
          fileName: 'lab5.docx',
          bytes: first,
          mediaType: AttachmentMediaType.png,
          caption: 'Первая схема',
          order: 0,
        ),
        DocumentImage(
          fileName: 'lab5.docx',
          bytes: second,
          mediaType: AttachmentMediaType.png,
          caption: 'Вторая схема',
          order: 1,
        ),
      ],
    );
    final _ImageCaller caller = _ImageCaller(
      sentence,
      imageIds: const <String>['img2', 'img1'],
    );
    final GenerationPPathRunner runner = GenerationPPathRunner(
      caller: caller,
      runStore: DriftGenerationRunStore(database),
      clock: const _FixedClock(),
    );
    final GenerationRunResult result = await runner.run(
      GenerationRunRequest(
        documents: <ParsedDocument>[document],
        documentImages: document.images,
        account: testProviderAccount(modelId: 'deepseek-chat'),
        deckName: 'Работа 5',
        requestedCards: 1,
      ),
      runId: 'run-images-5',
    );
    final GeneratedCard card = result.cards.single;
    expect(card.questionImageIds, <String>['img2', 'img1']);
    expect(card.questionImages, hasLength(2));
    expect(card.questionImages[0].bytes, second);
    expect(card.questionImages[1].bytes, first);
  });
  test(
    'отдельное изображение пользователя попадает в каталог юнита (B3)',
    () async {
      final Uint8List bytes = Uint8List.fromList(<int>[8, 8, 8]);
      const String text =
          'Лабораторная работа № 5. Электрические машины\n$sentence';
      final ParsedDocument document = ParsedDocument(
        format: DocumentFormat.docx,
        fileName: 'lab5.docx',
        text: text,
        sections: <ParsedSection>[
          ParsedSection(start: 0, end: text.length, title: 'Работа 5'),
        ],
      );
      final _ImageCaller caller = _ImageCaller(sentence);
      final GenerationPPathRunner runner = GenerationPPathRunner(
        caller: caller,
        runStore: DriftGenerationRunStore(database),
        clock: const _FixedClock(),
      );
      final GenerationRunResult result = await runner.run(
        GenerationRunRequest(
          documents: <ParsedDocument>[document],
          images: <GenerationAttachment>[
            GenerationAttachment(
              fileName: 'figure.png',
              mediaType: AttachmentMediaType.png,
              bytes: bytes,
            ),
          ],
          account: testProviderAccount(modelId: 'deepseek-chat'),
          deckName: 'Работа 5',
          requestedCards: 1,
        ),
        runId: 'run-images-orphan',
      );
      expect(caller.requests.first.documentImages, hasLength(1));
      expect(result.cards.single.questionImages.single.bytes, bytes);
    },
  );
  test(
    'каталог берётся из документа, если request.documentImages пуст',
    () async {
      final Uint8List bytes = Uint8List.fromList(<int>[7, 7, 7]);
      final ParsedDocument document = documentWithImage(bytes);
      final _ImageCaller caller = _ImageCaller(sentence);
      final GenerationPPathRunner runner = GenerationPPathRunner(
        caller: caller,
        runStore: DriftGenerationRunStore(database),
        clock: const _FixedClock(),
      );
      final GenerationRunResult result = await runner.run(
        GenerationRunRequest(
          documents: <ParsedDocument>[document],
          account: testProviderAccount(modelId: 'deepseek-chat'),
          deckName: 'Работа 5',
          requestedCards: 1,
        ),
        runId: 'run-images-3',
      );
      expect(result.cards.single.questionImages.single.bytes, bytes);
    },
  );
}

/// Фейк модели: карточка с `question_image_ids: ['img1']` и точной цитатой.
class _ImageCaller implements PayloadCardCaller {
  _ImageCaller(this.excerpt, {this.imageIds = const <String>['img1']});

  final String excerpt;
  final List<String> imageIds;
  final List<GenerationRequest> requests = <GenerationRequest>[];

  @override
  String get promptVersion => 'gen-ru-v13';

  @override
  Future<GenerationResult> generate(
    GenerationRequest request, {
    CancelToken? cancelToken,
    CardPayloadSink? payloadSink,
  }) async {
    requests.add(request);
    final List<Map<String, Object?>> cards = <Map<String, Object?>>[
      for (var index = 0; index < request.limit; index++)
        <String, Object?>{
          'front':
              'Какую энергию преобразует электродвигатель '
              '(вариант ${index + 1})?',
          'back': 'Электрическую энергию в механическую.',
          'card_type': 'basic',
          'source_excerpt': excerpt,
          'question_image_ids': imageIds,
        },
    ];
    payloadSink?.call(cards, null);
    return GenerationResult(
      provider: GenerationProvider.openai,
      model: request.account.modelId,
      promptVersion: promptVersion,
      cards: const <GeneratedCard>[],
      usage: const TokenUsage(
        promptTokens: 100,
        completionTokens: 50,
        totalTokens: 150,
      ),
    );
  }
}

class _FixedClock implements Clock {
  const _FixedClock();

  @override
  DateTime now() => DateTime.utc(2026, 12, 7, 10);
}
