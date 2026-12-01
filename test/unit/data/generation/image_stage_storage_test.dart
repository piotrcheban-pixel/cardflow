import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';

import 'package:cardflow/data/db/app_database.dart';
import 'package:cardflow/data/generation/drift_generation_card_store.dart';
import 'package:cardflow/data/generation/drift_generation_run_store.dart';
import 'package:cardflow/data/generation/image_stage_store.dart';
import 'package:cardflow/data/transfer/media_store.dart';
import 'package:cardflow/domain/cards/card.dart';
import 'package:cardflow/domain/cards/card_media_json.dart';
import 'package:cardflow/domain/generation/card_image_kind.dart';
import 'package:cardflow/domain/generation/generated_card.dart';
import 'package:cardflow/domain/generation/generated_card_image.dart';
import 'package:cardflow/domain/generation/generation_attachment.dart';
import 'package:cardflow/domain/generation/generation_card_store.dart';
import 'package:cardflow/domain/generation/generation_ledger.dart';
import 'package:cardflow/domain/generation/generation_run.dart';

/// P8, шаг 2: байты пишутся в файл, карточка/черновик хранит **путь**, не URL;
/// импорт переносит файл в `media/` и создаёт строку `media`.
void main() {
  late Directory temp;
  late MediaStore mediaStore;
  late AppDatabase db;
  late DriftGenerationRunStore runs;
  late DriftGenerationCardStore cardStore;
  late DriftImageStageStore stageStore;

  final DateTime now = DateTime.utc(2026, 12, 1, 10);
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
    3,
    4,
  ]);

  setUp(() {
    temp = Directory.systemTemp.createTempSync('cardflow_p8_stage_');
    mediaStore = MediaStore(temp);
    db = AppDatabase.inMemory();
    runs = DriftGenerationRunStore(db);
    cardStore = DriftGenerationCardStore(db, mediaStore: mediaStore);
    stageStore = DriftImageStageStore(mediaStore);
  });

  tearDown(() async {
    await db.close();
    if (temp.existsSync()) temp.deleteSync(recursive: true);
  });

  GeneratedCardImage image({String? localPath, Uint8List? bytes}) =>
      GeneratedCardImage(
        bytes: bytes ?? Uint8List(0),
        mediaType: AttachmentMediaType.png,
        query: 'truss bridge diagram',
        fallbackQuery: 'truss',
        kind: GeneratedCardImageKind.diagram,
        provider: 'wikimedia',
        sourceUrl: 'https://example.test/image.png',
        localPath: localPath,
      );

  Future<void> seedRun(String runId, GeneratedCard card) async {
    await runs.openRun(
      runId: runId,
      stage: GenerationStage.partial,
      now: now,
      batches: GenerationLedger.fromBudgets(<int>[1]).batches,
    );
    final GenerationRunCardSink sink = GenerationRunCardSink(
      store: runs,
      runId: runId,
      clock: () => now,
    );
    await sink.save(card, batchIndex: 0);
  }

  test(
    'DriftImageStageStore: файл по пути image-staging/<run>/ и метаданные',
    () async {
      final String path = await stageStore.save(
        runId: 'run-1',
        image: image(bytes: png),
      );

      expect(path, startsWith('image-staging/run-1/'));
      expect(path, endsWith('.png'));
      expect(await mediaStore.readMedia(path), png);
      final metadata = await mediaStore.readMetadata(path);
      expect(metadata, isNotNull);
      expect(metadata!.provider, 'wikimedia');
      expect(metadata.query, 'truss bridge diagram');
      expect(metadata.sourceUrl, 'https://example.test/image.png');
    },
  );

  test(
    'импорт v2: файл из staging → media/, строка media и media_json',
    () async {
      final String staging = await stageStore.save(
        runId: 'run-1',
        image: image(bytes: png),
      );
      await seedRun(
        'run-1',
        GeneratedCard(
          front: 'Что такое ферма?',
          back: 'Стержневая конструкция.',
          cardType: CardType.basic,
          unitId: 'unit-1',
          questionImages: <GeneratedCardImage>[image(localPath: staging)],
        ),
      );

      final GenerationImportResult result = await cardStore.importRunCards(
        runId: 'run-1',
        deckId: null,
        deckName: 'P8',
        now: now,
      );

      expect(result.importedCards, 1);
      expect(result.failedImages, 0);
      final List<MediaRow> rows = await db.select(db.media).get();
      expect(rows, hasLength(1));
      expect(await mediaStore.readMedia(rows.single.path), png);
      expect(
        await mediaStore.readMedia(staging),
        isNull,
        reason: 'staging удалён после успешного импорта',
      );
      final CardRow card = (await db.select(db.cards).get()).single;
      expect(card.mediaJson, contains(rows.single.id));
      final metadata = await mediaStore.readMetadata(rows.single.path);
      expect(metadata?.sourceUrl, 'https://example.test/image.png');
    },
  );

  test('импорт v2: пропавший staging-файл → карточка без картинки', () async {
    await seedRun(
      'run-1',
      GeneratedCard(
        front: 'Что такое ферма?',
        back: 'Стержневая конструкция.',
        cardType: CardType.basic,
        unitId: 'unit-1',
        questionImages: <GeneratedCardImage>[
          image(localPath: 'image-staging/run-1/missing.png'),
        ],
      ),
    );

    final GenerationImportResult result = await cardStore.importRunCards(
      runId: 'run-1',
      deckId: null,
      deckName: 'P8',
      now: now,
    );

    expect(result.importedCards, 1);
    expect(result.failedImages, 1);
    expect(await db.select(db.media).get(), isEmpty);
    final CardRow card = (await db.select(db.cards).get()).single;
    expect(CardMediaSides.decode(card.mediaJson).all, isEmpty);
  });
}
