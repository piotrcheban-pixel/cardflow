import 'dart:typed_data';

/// Кэш байтов изображений черновика предпросмотра по относительному пути.
///
/// Черновик прогона (`card_drafts.card_json` v2) и восстановленная карточка
/// P7 хранят **путь** файла, а не байты: `decodeGeneratedCardJson` возвращает
/// `GeneratedCardImage(bytes: Uint8List(0), localPath: 'image-staging/…')`.
/// Предпросмотр генерации показывал такие изображения как ошибку загрузки —
/// хотя файл на диске есть.
///
/// Кэш живёт на уровне провайдера: повторное открытие предпросмотра и любая
/// перерисовка карточки берут уже прочитанные байты, файл читается один раз.
/// Ключ — относительный путь в `MediaStore` (стабильный идентификатор файла:
/// импорт переносит файл в `media/<uuid>` и удаляет staging-копию).
///
/// Размер ограничен [maxEntries]: байты изображений крупные (сотни КБ), и
/// предпросмотр с несколькими прогонами за сеанс не должен расти бесконечно.
/// Вытесняется самая старая запись (FIFO).
class PreviewImageBytes {
  /// Создаёт кэш поверх функции чтения [read].
  PreviewImageBytes(this._read, {this.maxEntries = 24});

  /// Сколько путей держать в памяти.
  final int maxEntries;

  final Future<Uint8List?> Function(String relativePath) _read;
  final Map<String, Future<Uint8List?>> _cache = <String, Future<Uint8List?>>{};

  /// Читает байты по [relativePath]; `null` — файла нет/прочитать не удалось.
  Future<Uint8List?> load(String relativePath) {
    final Future<Uint8List?> existing =
        _cache[relativePath] ??
        _cache.putIfAbsent(
          relativePath,
          () => _read(relativePath).then<Uint8List?>(
            (Uint8List? bytes) => bytes == null || bytes.isEmpty ? null : bytes,
            onError: (Object error) => null,
          ),
        );
    while (_cache.length > maxEntries) {
      _cache.remove(_cache.keys.first);
    }
    return existing;
  }

  /// Сбрасывает запись (кнопка «Повторить» после ошибки).
  void evict(String relativePath) {
    _cache.remove(relativePath);
  }

  /// Сколько путей уже прочитано (диагностика/тесты).
  int get cachedCount => _cache.length;
}
