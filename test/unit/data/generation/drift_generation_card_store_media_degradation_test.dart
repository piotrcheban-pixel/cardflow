// Иллюстрация не теряет карточку при импорте (ADR-059, часть 2).
//
// Owner-note «фикс сохранения данных генерации»: если каталог медиа недоступен
// (нет прав, занят, стал файлом после сбоя синхронизации), импорт не должен
// падать целиком. Карточка сохраняется без картинки, а `failedImages` считает
// потерю — «тихий недобор» запрещён (ретро TASK 04).
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'package:cardflow/data/db/app_database.dart';
import 'package:cardflow/data/generation/drift_generation_card_store.dart';
import 'package:cardflow/data/generation/drift_generation_job_repository.dart';
import 'package:cardflow/data/transfer/media_store.dart';
import 'package:cardflow/domain/generation/generated_card.dart';
import 'package:cardflow/domain/generation/generated_card_image.dart';
import 'package:cardflow/domain/generation/generation_attachment.dart';
import 'package:cardflow/domain/generation/generation_card_store.dart';
import 'package:cardflow/domain/generation/generation_job.dart';

import '../../../helpers/generation_fakes.dart';

/// JPEG-байты, проходящие проверку сигнатуры (`image_bytes.dart`).
Uint8List jpegBytes() =>
    Uint8List.fromList(<int>[0xFF, 0xD8, 0xFF, 0xE0, 1, 2, 3]);

void main() {
  late AppDatabase database;
  late Directory root;
  final DateTime now = DateTime.utc(2026, 11, 29, 1);

  setUp(() async {
    database = AppDatabase.inMemory();
    root = await Directory.systemTemp.createTemp('cardflow_media_degraded_');
    // Каталог медиа заменён обычным файлом: `Directory.create(recursive: true)`
    // внутри `MediaStore.writeMedia` падает — эмуляция недоступной папки.
    File(p.join(root.path, 'media')).writeAsStringSync('not a directory');
    await DriftGenerationJobRepository(database).save(
      GenerationJob(
        id: 'job-1',
        status: GenerationJobStatus.done,
        createdAt: now,
      ),
    );
  });

  tearDown(() async {
    await database.close();
    if (root.existsSync()) await root.delete(recursive: true);
  });

  test('недоступный каталог медиа: карточка сохраняется без картинки', () async {
    final DriftGenerationCardStore store = DriftGenerationCardStore(
      database,
      mediaStore: MediaStore(root),
    );
    final GeneratedCard card = makeGeneratedCard(
      questionImages: <GeneratedCardImage>[
        GeneratedCardImage(
          bytes: jpegBytes(),
          mediaType: AttachmentMediaType.jpeg,
          query: 'fsrs diagram',
        ),
      ],
    );

    // Ожидалось (ADR-059): импорт завершён, карточка записана, потеря картинки
    // посчитана. Раньше исключение записи файла отменяло всю транзакцию.
    final GenerationImportResult result = await store.importGeneratedCards(
      deckId: null,
      deckName: 'Колода',
      cards: <GeneratedCard>[card],
      jobId: 'job-1',
      now: now,
    );

    expect(result.importedCards, 1);
    expect(result.failedImages, 1);

    final List<CardRow> rows = await database.select(database.cards).get();
    expect(rows, hasLength(1));
    expect(rows.single.front, card.front);
    expect(await database.select(database.media).get(), isEmpty);
  });

  test('карточки без картинок не задеты сбоем медиа', () async {
    final DriftGenerationCardStore store = DriftGenerationCardStore(
      database,
      mediaStore: MediaStore(root),
    );

    final GenerationImportResult result = await store.importGeneratedCards(
      deckId: null,
      deckName: 'Колода',
      cards: <GeneratedCard>[makeGeneratedCard(front: 'Без картинки')],
      jobId: 'job-1',
      now: now,
    );

    expect(result.importedCards, 1);
    expect(result.failedImages, 0);
  });
}
