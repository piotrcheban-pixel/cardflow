/// Локальное хранилище картинок стадии изображений (P8, шаг 2).
///
/// Байты пишутся в каталог приложения `image-staging/<runId>/<uuid>.<ext>`;
/// черновик карточки хранит **относительный путь** (не URL). При импорте
/// `DriftGenerationCardStore` читает файл по пути, пишет его в `media/` и
/// удаляет staging-копию.
library;

import 'package:uuid/uuid.dart';

import 'package:cardflow/data/transfer/media_store.dart';
import 'package:cardflow/domain/cards/media_metadata.dart';
import 'package:cardflow/domain/generation/generated_card_image.dart';
import 'package:cardflow/domain/generation/image_bytes.dart';
import 'package:cardflow/domain/generation/images/image_stage_ports.dart';

/// Реализация [ImageStageStore] поверх [MediaStore] приложения.
class DriftImageStageStore implements ImageStageStore {
  /// Создаёт хранилище.
  DriftImageStageStore(this.mediaStore, {Uuid? uuid})
    : _uuid = uuid ?? const Uuid();

  /// Файловое хранилище приложения (корень — каталог данных).
  final MediaStore mediaStore;

  final Uuid _uuid;

  @override
  Future<String> save({
    required String runId,
    required GeneratedCardImage image,
  }) async {
    if (!isSupportedImageBytes(image.bytes) ||
        !imageBytesMatchMediaType(image.bytes, image.mediaType)) {
      throw ArgumentError.value(
        image.mimeType,
        'image',
        'Байты не являются поддерживаемым изображением',
      );
    }
    final String path =
        'image-staging/${_safeSegment(runId)}/'
        '${_uuid.v4()}.${image.fileExtension}';
    await mediaStore.writeMedia(relativePath: path, bytes: image.bytes);
    try {
      await mediaStore.writeMetadata(
        relativePath: path,
        metadata: MediaMetadata(
          provider: image.provider,
          sourceUrl: image.sourceUrl,
          author: image.author,
          license: image.license,
          query: image.query.trim().isEmpty ? null : image.query.trim(),
          fallbackQuery: image.fallbackQuery,
          kind: image.kind,
        ),
      );
    } on Object {
      // Метаданные атрибуции — побочный файл: без них картинка остаётся.
    }
    return path;
  }

  /// Безопасный сегмент пути из `runId` (без `..`, слэшей и дисков).
  String _safeSegment(String value) {
    final String cleaned = value.replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '_');
    return cleaned.isEmpty ? 'run' : cleaned;
  }
}
