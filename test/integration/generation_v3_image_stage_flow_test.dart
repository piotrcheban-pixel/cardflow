import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:path/path.dart' as p;

import 'package:cardflow/api/generation/cards_batch_engine.dart';
import 'package:cardflow/api/generation/content_model.dart';
import 'package:cardflow/api/generation/content_model_builder.dart';
import 'package:cardflow/api/generation/generation_v3_facade.dart';
import 'package:cardflow/api/generation/image_stage_verifier.dart';
import 'package:cardflow/api/generation/understanding_service.dart';
import 'package:cardflow/data/cards/media_garbage_collector.dart';
import 'package:cardflow/data/cards/drift_card_media_repository.dart';
import 'package:cardflow/data/db/app_database.dart';
import 'package:cardflow/data/generation/drift_generation_card_store.dart';
import 'package:cardflow/data/generation/drift_generation_run_store.dart';
import 'package:cardflow/data/generation/image_stage_store.dart';
import 'package:cardflow/data/transfer/media_store.dart';
import 'package:cardflow/domain/cards/card.dart';
import 'package:cardflow/domain/cards/card_media_json.dart';
import 'package:cardflow/domain/generation/allocation.dart';
import 'package:cardflow/domain/generation/card_image_finder.dart';
import 'package:cardflow/domain/generation/card_image_kind.dart';
import 'package:cardflow/domain/generation/cards_batch.dart';
import 'package:cardflow/domain/generation/generated_card.dart';
import 'package:cardflow/domain/generation/generated_card_image.dart';
import 'package:cardflow/domain/generation/generation_attachment.dart';
import 'package:cardflow/domain/generation/generation_card_store.dart';
import 'package:cardflow/domain/generation/generation_ledger.dart';
import 'package:cardflow/domain/generation/generation_provider.dart';
import 'package:cardflow/domain/generation/generation_result.dart';
import 'package:cardflow/domain/generation/generation_run.dart';
import 'package:cardflow/domain/generation/images/image_stage.dart';
import 'package:cardflow/domain/generation/images/image_stage_models.dart';
import 'package:cardflow/domain/generation/images/image_stage_ports.dart';
import 'package:cardflow/domain/generation/images/image_strategy.dart';
import 'package:cardflow/domain/generation/knowledge_map.dart';
import 'package:cardflow/domain/generation/model_profile.dart';
import 'package:cardflow/domain/generation/ports.dart';
import 'package:cardflow/domain/generation/provider_account.dart';
import 'package:cardflow/domain/generation/provider_protocol.dart';
import 'package:cardflow/domain/generation/replenish_stage.dart';
import 'package:cardflow/domain/generation/validation/semantic_matcher.dart';
import 'package:cardflow/domain/text/document_format.dart';
import 'package:cardflow/domain/text/parsed_document.dart';

/// P8, шаг 4: production-проводка стадии изображений — после приёмки, до
/// импорта; путь в черновике v2; перезапуск не теряет байты; второй прогон
/// без сети ничего не меняет.
void main() {
  const ModelProfile profile = ModelProfile(
    id: 'fake-model',
    provider: 'fake',
    contextWindow: 128000,
    maxOutputTokens: 8192,
    supportsJsonSchema: true,
    supportsVision: false,
    concurrency: 1,
  );

  const ProviderAccount account = ProviderAccount(
    id: 'fake-account',
    label: 'Фейк',
    protocol: ProviderProtocol.openai,
    baseUrl: 'https://example.invalid',
    modelId: 'fake-model',
  );

  late Directory temp;
  late File databaseFile;
  late MediaStore mediaStore;
  late AppDatabase db;

  final DateTime now = DateTime.utc(2026, 12, 1, 12);
  final Uint8List png = Uint8List.fromList(
    img.encodePng(img.Image(width: 500, height: 400)),
  );

  setUp(() async {
    temp = Directory.systemTemp.createTempSync('cardflow_p8_flow_');
    databaseFile = File(p.join(temp.path, 'cardflow.sqlite'));
    db = AppDatabase(NativeDatabase(databaseFile));
    mediaStore = MediaStore(temp);
  });

  tearDown(() async {
    await db.close();
    if (temp.existsSync()) temp.deleteSync(recursive: true);
  });

  ParsedDocument document() {
    const String text =
        'Момент силы равен произведению силы на плечо.\n\n'
        'Ферма — стержневая конструкция из треугольных ячеек.';
    return ParsedDocument(
      format: DocumentFormat.txt,
      fileName: 'лекция.txt',
      text: text,
      sections: <ParsedSection>[ParsedSection(start: 0, end: text.length)],
    );
  }

  Future<UnderstandingResult> understand(
    Document document, {
    String? wishes,
  }) async {
    final List<Block> blocks = document.contentBlocks.toList();
    return UnderstandingResult(
      map: KnowledgeMap(
        documentId: document.fileName,
        units: <KnowledgeUnit>[
          for (var index = 0; index < blocks.length; index++)
            KnowledgeUnit(
              id: 'ku:$index',
              sectionId: blocks[index].sectionId,
              topic: 'тема $index',
              kind: KnowledgeUnitKind.definition,
              statement: blocks[index].text,
              anchors: <KnowledgeAnchor>[
                KnowledgeAnchor(
                  blockId: blocks[index].id,
                  quote: blocks[index].text,
                ),
              ],
              salience: 0.9,
            ),
        ],
      ),
      usage: const TokenUsage(promptTokens: 10, completionTokens: 10),
    );
  }

  test('стадия → черновик v2 → импорт → перезапуск: байты на месте', () async {
    final DriftGenerationRunStore runs = DriftGenerationRunStore(db);
    await runs.openRun(
      runId: 'run-img',
      stage: GenerationStage.planned,
      now: now,
      batches: GenerationLedger.fromBudgets(<int>[2]).batches,
    );
    final GenerationRunCardSink sink = GenerationRunCardSink(
      store: runs,
      runId: 'run-img',
      clock: () => now,
    );
    final _FakeLlmPort port = _FakeLlmPort();
    final GenerationV3Facade facade = GenerationV3Facade(
      engine: CardsBatchEngine(
        port: port,
        account: account,
        sink: sink,
        promptVersion: 'gen-cards-v3',
      ),
      replenish: ReplenishStage(
        port: port,
        account: account,
        clock: _FixedClock(now),
        outputTokensPerCard: 80,
      ),
      profile: profile,
      understanding: understand,
      sink: sink,
      imageSink: sink,
      imageStage: ImageStage(
        classifier: _StrategyClassifier(),
        finder: _PngFinder(png),
        verifier: const StrictImageVerifier(),
        store: DriftImageStageStore(mediaStore),
      ),
      importer: (String runId) async {
        final GenerationImportResult result = await DriftGenerationCardStore(
          db,
          mediaStore: mediaStore,
        ).importRunCards(runId: runId, deckId: null, deckName: 'P8', now: now);
        return result.importedCards;
      },
      matcher: const SemanticMatcher(similarityThreshold: 1),
      promptVersions: const <String, String>{'generating': 'gen-cards-v3'},
    );

    final GenerationV3Run run = await facade.run(
      runId: 'run-img',
      requestedCards: 2,
      document: const ContentModelBuilder().build(document()),
    );

    expect(run.imported, 2);
    final ImageStageReport imageReport = run.report.imageStage!;
    expect(imageReport.concrete, 1);
    expect(imageReport.abstract, 1);
    expect(imageReport.none, 0);
    expect(imageReport.withImage, 2);
    expect(imageReport.withoutImage, 0);

    // Черновик v2 хранит путь (не URL и не байты) — и он существовал до импорта.
    final List<CardDraftRow> drafts = await db.select(db.cardDrafts).get();
    expect(drafts, hasLength(2));
    for (final CardDraftRow row in drafts) {
      final Map<String, Object?> json =
          jsonDecode(row.cardJson) as Map<String, Object?>;
      expect(json['version'], 2);
      expect(json['image_strategy'], isNotNull);
      final List<Object?> images = json['question_images']! as List<Object?>;
      expect(images, hasLength(1));
      final Map<String, Object?> image = images.single! as Map<String, Object?>;
      expect(image['path'], startsWith('image-staging/run-img/'));
      expect(jsonEncode(json), isNot(contains('http')));
    }

    // Импорт: файлы в media/, строки media, media_json v2 на карточках.
    final List<MediaRow> mediaRows = await db.select(db.media).get();
    expect(mediaRows, hasLength(2));
    final List<Uint8List> storedImages = <Uint8List>[
      for (final MediaRow row in mediaRows)
        (await mediaStore.readMedia(row.path))!,
    ];
    expect(storedImages, hasLength(2));
    expect(
      storedImages.map(base64Encode).toSet(),
      hasLength(2),
      reason: 'второй кадр уникален по байтам (ADR-074), дубль не прикреплён',
    );
    expect(
      storedImages.any(
        (Uint8List bytes) => base64Encode(bytes) == base64Encode(png),
      ),
      isTrue,
    );
    final List<CardRow> cards = await db.select(db.cards).get();
    expect(cards, hasLength(2));
    for (final CardRow card in cards) {
      expect(CardMediaSides.decode(card.mediaJson).question, isNotEmpty);
    }
    // Staging удалён после успешного импорта.
    for (final CardDraftRow row in drafts) {
      final Map<String, Object?> json =
          jsonDecode(row.cardJson) as Map<String, Object?>;
      final List<Object?> images = json['question_images']! as List<Object?>;
      final String path =
          (images.single! as Map<String, Object?>)['path']! as String;
      expect(await mediaStore.readMedia(path), isNull);
    }

    // Перезапуск: новая БД поверх того же файла, чтение по media.id.
    final List<String> mediaIds = <String>[
      for (final CardRow card in cards)
        ...CardMediaSides.decode(card.mediaJson).question,
    ];
    await db.close();
    db = AppDatabase(NativeDatabase(databaseFile));
    final Map<String, Uint8List> afterRestart = await DriftCardMediaRepository(
      db,
      mediaStore,
    ).readMedia(mediaIds);
    expect(afterRestart, hasLength(2));
    expect(afterRestart.values.map(base64Encode).toSet(), hasLength(2));
    expect(afterRestart.values.map(base64Encode), contains(base64Encode(png)));

    // Второй «прогон» без сети: GC не удаляет, байты не меняются.
    await MediaGarbageCollector(db, mediaStore).collect();
    final Map<String, Uint8List> afterOffline = await DriftCardMediaRepository(
      db,
      mediaStore,
    ).readMedia(mediaIds);
    expect(afterOffline, hasLength(2));
    expect(
      afterOffline.values.map(base64Encode).toSet(),
      afterRestart.values.map(base64Encode).toSet(),
    );
  });
}

class _FakeLlmPort implements LlmPort {
  @override
  Future<GenerationResult> generate(
    CardsBatch batch, {
    required ProviderAccount account,
    int? maxOutputTokens,
  }) async {
    final Map<String, KnowledgeUnit> units = <String, KnowledgeUnit>{
      for (final KnowledgeUnit unit in batch.units) unit.id: unit,
    };
    final List<GeneratedCard> cards = <GeneratedCard>[];
    for (final AllocatedCard planned in batch.cards) {
      final KnowledgeUnit? unit = units[planned.unitId];
      if (unit == null) continue;
      cards.add(
        GeneratedCard(
          front: 'Вопрос ${planned.unitId}',
          back: unit.statement,
          cardType: CardType.basic,
          unitId: unit.id,
          quoteRef: unit.anchors.first.quote,
        ),
      );
    }
    return GenerationResult(
      provider: GenerationProvider.openai,
      model: 'fake-model',
      promptVersion: 'gen-cards-v3',
      cards: cards,
      usage: const TokenUsage(promptTokens: 100, completionTokens: 50),
    );
  }
}

class _StrategyClassifier implements ImageStrategyClassifier {
  @override
  Future<List<ImageStrategyDecision>> classify(
    List<ImageClassifyCard> cards, {
    required ProviderAccount account,
  }) async {
    return <ImageStrategyDecision>[
      for (final ImageClassifyCard card in cards)
        switch (card.key) {
          '0' => ImageStrategyDecision(
            strategy: ImageStrategy.concrete,
            reason: 'конкретный объект',
            query: 'query ${card.key}',
            fallbackQuery: 'fallback ${card.key}',
            kind: GeneratedCardImageKind.photo,
          ),
          _ => ImageStrategyDecision(
            strategy: ImageStrategy.abstract,
            reason: 'абстракция',
            query: 'query ${card.key}',
            fallbackQuery: 'fallback ${card.key}',
            kind: GeneratedCardImageKind.diagram,
          ),
        },
    ];
  }
}

class _PngFinder implements CardImageFinder {
  _PngFinder(this.bytes);

  final Uint8List bytes;
  int _calls = 0;

  /// Второй кадр уникален по байтам: P8 не должен прикреплять один файл
  /// к двум карточкам (ADR-074).
  late final Uint8List _second = Uint8List.fromList(
    img.encodePng(img.Image(width: 520, height: 420)),
  );

  @override
  Future<GeneratedCardImage?> findImage(
    String query, {
    String? fallbackQuery,
    GeneratedCardImageKind kind = GeneratedCardImageKind.photo,
    Set<String>? excludedSourceUrls,
  }) async {
    final Uint8List selected = _calls++ == 0 ? bytes : _second;
    return GeneratedCardImage(
      bytes: selected,
      mediaType: AttachmentMediaType.png,
      query: query,
      kind: kind,
      provider: 'fake',
    );
  }
}

class _FixedClock implements Clock {
  _FixedClock(this._now);

  final DateTime _now;

  @override
  DateTime now() => _now;
}
