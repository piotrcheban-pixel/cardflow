/// Глобальный сет занятых изображений одного прогона (P2).
///
/// Сет ведёт две идентичности одновременно — нормализованный URL и SHA-256
/// содержимого (см. `image_identity.dart`). Выделение **атомарно**: проверка и
/// вставка происходят в одном синхронном вызове `reserve`, поэтому два
/// параллельных воркера стадии не могут занять одну картинку. Освобождение
/// (`release`) выполняется, если файл не удалось сохранить: иначе неудачная
/// попытка навсегда блокировала бы картинку.
///
/// Модуль чистый (без Flutter и сети): тестируется отдельно от стадии.
library;

import 'package:tezo/domain/generation/images/image_identity.dart';

/// Выделенный резерв: то, что нужно снять при откате.
final class ImageIdentityLease {
  /// Создаёт резерв.
  const ImageIdentityLease({this.url, this.hash});

  /// Нормализованный URL (уже в каноническом виде), `null` — адреса нет.
  final String? url;

  /// SHA-256 содержимого, `null` — байтов нет.
  final String? hash;

  @override
  String toString() => 'ImageIdentityLease($url, $hash)';
}

/// Сет занятых идентичностей изображений.
final class ImageIdentityLedger {
  /// Создаёт пустой сет.
  ImageIdentityLedger();

  final Set<String> _urls = <String>{};
  final Set<String> _hashes = <String>{};

  /// Занятые нормализованные URL.
  Set<String> get reservedUrls => Set<String>.unmodifiable(_urls);

  /// Занятые SHA-256.
  Set<String> get reservedHashes => Set<String>.unmodifiable(_hashes);

  /// true — этот адрес уже занят.
  bool containsUrl(String raw) => _urls.contains(normalizeImageUrl(raw));

  /// true — это содержимое уже занято.
  bool containsHash(String hash) => _hashes.contains(hash);

  /// Занят ли адрес или содержимое.
  bool contains({String? url, String? hash}) {
    if (url != null && url.trim().isNotEmpty && containsUrl(url)) return true;
    return hash != null && containsHash(hash);
  }

  /// Атомарно занимает адрес и содержимое.
  ///
  /// Возвращает `null`, если занята хотя бы одна из идентичностей: частичного
  /// резерва не бывает. При пустом адресе и пустом хэше резерв пустой, но
  /// валидный — вызывающий слой его просто отпустит.
  ImageIdentityLease? reserve({String? url, String? hash}) {
    final String? key = (url == null || url.trim().isEmpty)
        ? null
        : normalizeImageUrl(url);
    if (key != null && _urls.contains(key)) return null;
    if (hash != null && _hashes.contains(hash)) return null;
    if (key != null) _urls.add(key);
    if (hash != null) _hashes.add(hash);
    return ImageIdentityLease(url: key, hash: hash);
  }

  /// Снимает резерв (откат неудачной попытки).
  void release(ImageIdentityLease lease) {
    final String? url = lease.url;
    if (url != null) _urls.remove(url);
    final String? hash = lease.hash;
    if (hash != null) _hashes.remove(hash);
  }

  /// Занимает идентичности безусловно — для изображений, которые уже есть у
  /// карточек до начала поиска.
  void seed({String? url, String? hash}) => reserve(url: url, hash: hash);

  /// true — пара «URL + хэш» уже занята целиком (повторная встреча).
  bool isDuplicate({String? url, String? hash}) =>
      contains(url: url, hash: hash);
}
