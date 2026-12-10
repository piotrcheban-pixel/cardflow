/// Идентичность изображения для «глобального сет» одной стадии изображений.
///
/// Зачем отдельный модуль (P2 итерации «Release Candidate»). Правило продукта:
/// одна и та же картинка не должна попадать в две карточки одного прогона.
/// Провайдеры отдают один и тот же файл по разным адресам (зеркала, ресайзы,
/// редиректы со `/` на конце, трекинг-параметры), поэтому сравнение «как есть»
/// пропускает дубли. Здесь две независимые идентичности:
///
/// - **URL** — нормализованный адрес: схема и хост в нижнем регистре, порт по
///   умолчанию отброшен, фрагмент отброшен, трекинг-параметры удалены,
///   параметры отсортированы, хвостовой `/` снят;
/// - **содержимое** — SHA-256 байтов: один файл под разными URL тоже дубль.
///
/// Модуль чистый (без Flutter, сети и файловой системы): одна реализация для
/// `ImageStage` и для поиска.
library;

import 'package:tezo/domain/generation/document_image.dart';

/// Параметры запроса, которые не меняют отдаваемый файл.
///
/// Список намеренно узкий: удаляются только известные трекеры рекламы и
/// статистики. Параметры, которые могут выбирать версию файла (`w`, `size`,
/// `format`, `page`, `v`), сохраняются — иначе разные картинки склеятся.
const Set<String> _trackingParams = <String>{
  'fbclid',
  'gclid',
  'yclid',
  'msclkid',
  'dclid',
  'mc_cid',
  'mc_eid',
  'igshid',
  '_ga',
  '_gl',
  'wprov',
  'spm',
  'ref_src',
  'ref_url',
  'trk',
  'trk_portal',
  'sourceid',
  'story_key',
};

/// true — параметр не влияет на содержимое файла.
bool _isTrackingParam(String name) {
  final String lower = name.toLowerCase();
  if (lower.startsWith('utm_')) return true;
  return _trackingParams.contains(lower);
}

/// Нормализованный URL изображения.
///
/// Не-URL (относительный путь, пустая строка) возвращается в нижнем регистре
/// без изменений структуры: сравнивать такие значения всё равно нужно
/// детерминированно.
String normalizeImageUrl(String raw) {
  final String trimmed = raw.trim();
  if (trimmed.isEmpty) return '';
  final Uri? uri = Uri.tryParse(trimmed);
  if (uri == null || uri.host.isEmpty) return trimmed.toLowerCase();

  final String scheme = uri.scheme.toLowerCase();
  final String host = uri.host.toLowerCase();
  final int defaultPort = scheme == 'https'
      ? 443
      : scheme == 'http'
      ? 80
      : 0;

  final StringBuffer buffer = StringBuffer('$scheme://$host');
  if (uri.hasPort && uri.port != 0 && uri.port != defaultPort) {
    buffer.write(':${uri.port}');
  }

  String path = uri.path;
  if (path.length > 1 && path.endsWith('/')) {
    path = path.substring(0, path.length - 1);
  }
  buffer.write(path);

  final List<String> pairs = <String>[
    for (final String pair in uri.query.split('&'))
      if (pair.isNotEmpty && !_isTrackingParam(pair.split('=').first)) pair,
  ]..sort();
  if (pairs.isNotEmpty) buffer.write('?${pairs.join('&')}');
  return buffer.toString();
}

/// SHA-256 байтов изображения (нижний регистр, hex).
///
/// Единственная реализация — `documentImageDigest`: ею же пользуются парсеры
/// документов, поэтому «та же картинка» понимается одинаково везде.
String imageContentDigest(List<int> bytes) => documentImageDigest(bytes);
