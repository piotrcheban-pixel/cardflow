import 'dart:io';
import 'dart:typed_data';

import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';

import 'package:cardflow/data/cards/media_garbage_collector.dart';
import 'package:cardflow/data/db/app_database.dart';
import 'package:cardflow/data/transfer/media_store.dart';
import 'package:cardflow/domain/cards/media_metadata.dart';

/// P8, шаг 3: критический дефект «потерянных картинок».
///
/// Аварийное восстановление создаёт новую пустую БД, после чего GC видел все
/// файлы сиротами и **удалял** их; исходную БД возвращали, а байты — нет.
/// Политика после ADR-069: файлы не удаляются, а переносятся в карантин
/// `media-quarantine/<дата>/`; пользователь может восстановить их вручную.
void main() {
  late Directory temp;
  late MediaStore store;
  late AppDatabase db;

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
  ]);

  setUp(() {
    temp = Directory.systemTemp.createTempSync('cardflow_p8_gc_');
    store = MediaStore(temp);
    db = AppDatabase.inMemory();
  });

  tearDown(() async {
    await db.close();
    if (temp.existsSync()) temp.deleteSync(recursive: true);
  });

  test(
    'пустая/восстановленная БД: файл не удаляется, а уходит в карантин',
    () async {
      await store.writeMedia(relativePath: 'media/photo.png', bytes: png);
      await store.writeMetadata(
        relativePath: 'media/photo.png',
        metadata: const MediaMetadata(
          provider: 'wikimedia',
          sourceUrl: 'https://example.test/photo.png',
        ),
      );

      final int moved = await MediaGarbageCollector(
        db,
        store,
        now: () => DateTime.utc(2026, 12, 1, 12, 30),
      ).collect();

      expect(moved, 1);
      expect(
        await store.readMedia('media/photo.png'),
        isNull,
        reason: 'файл не остаётся в media/',
      );
      const String quarantine = 'media-quarantine/20261201_123000/photo.png';
      expect(
        await store.readMedia(quarantine),
        png,
        reason: 'байты сохранены в карантине, а не удалены',
      );
      final MediaMetadata? metadata = await store.readMetadata(quarantine);
      expect(metadata, isNotNull);
      expect(metadata!.sourceUrl, 'https://example.test/photo.png');
    },
  );

  test('повторный GC не карантинит карантин снова', () async {
    await store.writeMedia(relativePath: 'media/photo.png', bytes: png);
    final MediaGarbageCollector gc = MediaGarbageCollector(
      db,
      store,
      now: () => DateTime.utc(2026, 12, 1, 12, 30),
    );
    await gc.collect();

    final int second = await gc.collect();
    expect(second, 0);
    expect(
      await store.readMedia('media-quarantine/20261201_123000/photo.png'),
      png,
    );
  });

  test('связанный файл остаётся в media/, сирота — в карантине', () async {
    // Живая карточка: deck + card + media + media_json v2.
    final int now = DateTime.utc(2026, 12, 1).millisecondsSinceEpoch;
    await db
        .into(db.decks)
        .insert(
          DecksCompanion.insert(
            id: 'deck-1',
            name: 'P8',
            createdAt: now,
            updatedAt: now,
          ),
        );
    await db
        .into(db.cards)
        .insert(
          CardsCompanion.insert(
            id: 'card-1',
            deckId: 'deck-1',
            front: 'Вопрос',
            back: 'Ответ',
            cardType: 'basic',
            state: 'new',
            createdAt: now,
            updatedAt: now,
            mediaJson: const Value<String>(
              '{"version":2,"question":["media-1"],"answer":[]}',
            ),
          ),
        );
    await db
        .into(db.media)
        .insert(
          MediaCompanion.insert(
            id: 'media-1',
            cardId: 'card-1',
            path: 'media/live.png',
            mimeType: 'image/png',
            size: png.length,
          ),
        );
    await store.writeMedia(relativePath: 'media/live.png', bytes: png);
    await store.writeMedia(relativePath: 'media/orphan.png', bytes: png);

    await MediaGarbageCollector(
      db,
      store,
      now: () => DateTime.utc(2026, 12, 1, 12, 30),
    ).collect();

    expect(await store.readMedia('media/live.png'), png);
    expect(await store.readMedia('media/orphan.png'), isNull);
    expect(
      await store.readMedia('media-quarantine/20261201_123000/orphan.png'),
      png,
    );
  });
}
