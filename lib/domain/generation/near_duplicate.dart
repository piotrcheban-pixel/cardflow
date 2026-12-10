/// Почти-дубли карточек: SimHash 64-bit по нормализованному `front` (P5).
///
/// Точный дубль уже ловится хешем `front + back` (`content_hash`). Здесь —
/// случай, когда модель переформулировала тот же вопрос: другой порядок слов,
/// синоним, другая пунктуация. SimHash устойчив к малым правкам: у похожих
/// текстов отличается мало бит, у разных — много.
///
/// Порог [kNearDuplicateHammingThreshold] — 3 бита из 64. Он не настраивается
/// на данных: это детерминированное правило, проверенное сценарием P5
/// (10 почти-дублей находятся, 10 разных карточек одной темы — нет).
library;

import 'package:tezo/domain/generation/text/normalize.dart';

/// Максимальное расстояние Хэмминга, при котором карточки считаются дублем.
const int kNearDuplicateHammingThreshold = 3;

/// Число бит SimHash.
const int kSimHashBits = 64;

/// Смещение FNV-1a 64-bit (`0xcbf29ce484222325`) как знаковый int.
const int _fnvOffset64 = -3750763034362895579;

/// Простое FNV-1a 64-bit (`0x100000001b3`).
const int _fnvPrime64 = 1099511628211;

/// 64-битный SimHash нормализованного текста.
///
/// Признаки — значимые термы `normalizeTerms` (нижний регистр, ё→е, без
/// стоп-листа, стеммер). Каждый терм даёт FNV-1a-хеш; бит итога — знак суммы
/// вкладов всех термов. Пустой текст — 0 (у него нет признаков; вызывающий
/// слой не должен считать такой текст дублем).
int simHash64(String text) {
  final List<String> terms = normalizeTerms(text);
  if (terms.isEmpty) return 0;
  final List<int> weights = List<int>.filled(kSimHashBits, 0);
  for (final String term in terms) {
    final int hash = _fnv1a64(term);
    for (var bit = 0; bit < kSimHashBits; bit++) {
      weights[bit] += ((hash >> bit) & 1) == 1 ? 1 : -1;
    }
  }
  var result = 0;
  for (var bit = 0; bit < kSimHashBits; bit++) {
    if (weights[bit] >= 0) result |= 1 << bit;
  }
  return result;
}

/// Расстояние Хэмминга между двумя 64-битными значениями.
int hammingDistance64(int left, int right) {
  var value = left ^ right;
  var count = 0;
  while (value != 0) {
    count += value & 1;
    value = value >>> 1;
  }
  return count;
}

/// Индекс уже известных `front`-ов: принятые в прогоне и карточки колоды.
///
/// Индекс не хранит текст и не меняет карточки: вызывающий слой добавляет
/// `front` после принятия (`remember`), а карточки целевой колоды передаёт
/// конструктором.
final class NearDuplicateIndex {
  /// Создаёт индекс; [existingFronts] — карточки целевой колоды.
  NearDuplicateIndex({Iterable<String> existingFronts = const <String>[]}) {
    for (final String front in existingFronts) {
      remember(front);
    }
  }

  final List<int> _hashes = <int>[];

  /// Сколько `front`-ов в индексе.
  int get size => _hashes.length;

  /// true — `front` почти совпадает с одним из известных.
  bool isDuplicate(String front) => matchingIndex(front) != null;

  /// Индекс первого почти-совпавшего `front`; `null` — уникален.
  ///
  /// Пустой набор термов не считается дублем: сравнивать нечего.
  int? matchingIndex(String front) {
    if (normalizeTerms(front).isEmpty) return null;
    final int hash = simHash64(front);
    for (var index = 0; index < _hashes.length; index++) {
      if (hammingDistance64(hash, _hashes[index]) <=
          kNearDuplicateHammingThreshold) {
        return index;
      }
    }
    return null;
  }

  /// Минимальное расстояние Хэмминга до известных `front`-ов.
  ///
  /// [kSimHashBits] — индекс пуст (сравнивать не с чем). Нужен детерминированному
  /// пропуску критика (S3-A3): карточка с расстоянием `threshold + 2` и меньше
  /// считается рискованной и уходит критику, даже если её цитата точная.
  int nearestDistance(String front) {
    if (_hashes.isEmpty) return kSimHashBits;
    final int hash = simHash64(front);
    var best = kSimHashBits;
    for (final int known in _hashes) {
      final int distance = hammingDistance64(hash, known);
      if (distance < best) best = distance;
    }
    return best;
  }

  /// Запоминает принятый `front`; пустой — пропускается.
  void remember(String front) {
    if (normalizeTerms(front).isEmpty) return;
    _hashes.add(simHash64(front));
  }
}

/// FNV-1a 64-bit для одного терма.
int _fnv1a64(String value) {
  var hash = _fnvOffset64;
  for (final int codeUnit in value.codeUnits) {
    hash ^= codeUnit;
    hash *= _fnvPrime64;
  }
  return hash;
}
