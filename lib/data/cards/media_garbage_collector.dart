import 'package:cardflow/data/db/app_database.dart';
import 'package:cardflow/data/transfer/media_store.dart';
import 'package:cardflow/domain/cards/card_media_json.dart';

/// Удаляет только доказанно несвязанные медиа (ADR-017).
///
/// С ADR-069 файлы **не удаляются**: потерявшие связь с БД (аварийное
/// восстановление создаёт новую пустую БД, и все файлы выглядят сиротами)
/// переносятся в `media-quarantine/<дата>/` — пользователь может восстановить
/// их вручную. Строки `media`, не связанные ни с одной карточкой, удаляются:
/// это производные данные БД, а не байты пользователя.
class MediaGarbageCollector {
  MediaGarbageCollector(
    this.database,
    this.mediaStore, {
    DateTime Function()? now,
  }) : now = now ?? DateTime.now;

  final AppDatabase database;
  final MediaStore mediaStore;

  /// Часы (инжектируются в тестах для стабильного имени карантина).
  final DateTime Function() now;

  Future<int> collect() async {
    var deletedRows = 0;
    final retainedPaths = <String>{};
    await database.transaction(() async {
      final cards = await database.select(database.cards).get();
      final referencedByCard = <String, Set<String>>{};
      final malformedCards = <String>{};
      for (final card in cards) {
        // 7.19: `media_json` v2 (стороны) и legacy-массив поддерживаются одним
        // разбором; битая карточка не должна привести к удалению её медиа.
        final CardMediaSides? sides = CardMediaSides.tryDecode(card.mediaJson);
        if (sides == null) {
          malformedCards.add(card.id);
        } else {
          referencedByCard[card.id] = sides.all.toSet();
        }
      }
      final rows = await database.select(database.media).get();
      for (final row in rows) {
        final linked =
            malformedCards.contains(row.cardId) ||
            (referencedByCard[row.cardId]?.contains(row.id) ?? false);
        if (linked) {
          retainedPaths.add(row.path);
          continue;
        }
        await (database.delete(
          database.media,
        )..where((table) => table.id.equals(row.id))).go();
        deletedRows++;
      }
    });
    final String stamp = _stamp(now());
    var moved = 0;
    // Сначала собираем метаданные: перенос файла уносит и его `.meta.json`,
    // поэтому список берётся до переноса.
    final List<String> metadataPaths = await mediaStore.listMetadata();
    for (final path in await mediaStore.listMedia()) {
      if (retainedPaths.contains(path)) continue;
      final String? quarantined = await mediaStore.quarantineMedia(
        path,
        stamp: stamp,
      );
      if (quarantined != null) moved++;
    }
    // Побочные метаданные без живого медиафайла — тоже в карантин.
    for (final path in metadataPaths) {
      final String mediaPath = path.substring(
        0,
        path.length - MediaStore.metadataSuffix.length,
      );
      if (retainedPaths.contains(mediaPath)) continue;
      final String? quarantined = await mediaStore.quarantineMetadata(
        path,
        stamp: stamp,
      );
      if (quarantined != null) moved++;
    }
    return deletedRows + moved;
  }

  String _stamp(DateTime value) {
    String two(int number) => number.toString().padLeft(2, '0');
    return '${value.year}${two(value.month)}${two(value.day)}_'
        '${two(value.hour)}${two(value.minute)}${two(value.second)}';
  }
}
