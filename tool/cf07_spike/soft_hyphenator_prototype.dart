// CF-07 технический spike: прототип расстановки мягких переносов.
//
// НЕ production-код и НЕ кандидат на копирование в `lib/`: это эксперимент
// для оценки качества правил. Чистый Dart (без Flutter).
//
// Алгоритм: слогоделение по сонорности + список допустимых начал слога,
// ограничения `minLeft`/`minRight`. Латинские слова, числа, аббревиатуры,
// LaTeX, cloze, URL и e-mail не трогаются.
import 'dart:convert';

const String kSoftHyphen = '\u00AD';

/// Правила переноса (параметры эксперимента).
class SoftHyphenationRules {
  const SoftHyphenationRules({
    this.minWordLength = 7,
    this.minLeft = 2,
    this.minRight = 2,
  });

  /// Слова короче не трогаем: перенос короткого слова — визуальный шум.
  final int minWordLength;

  /// Минимум букв слева от переноса (TeX hyphenmin left = 2).
  final int minLeft;

  /// Минимум букв справа от переноса (TeX hyphenmin right = 2).
  final int minRight;

  SoftHyphenationRules copyWith({
    int? minWordLength,
    int? minLeft,
    int? minRight,
  }) => SoftHyphenationRules(
    minWordLength: minWordLength ?? this.minWordLength,
    minLeft: minLeft ?? this.minLeft,
    minRight: minRight ?? this.minRight,
  );
}

const Set<String> _vowels = <String>{
  'а',
  'е',
  'ё',
  'и',
  'о',
  'у',
  'ы',
  'э',
  'ю',
  'я',
};

const Set<String> _sonorants = <String>{'й', 'м', 'н', 'л', 'р'};

const Set<String> _voiced = <String>{'б', 'в', 'г', 'д', 'ж', 'з'};

/// Сонорность: гласная 5, сонорная 4, звонкая 3, глухая 2.
int _sonority(String letter) {
  if (_vowels.contains(letter)) return 5;
  if (_sonorants.contains(letter)) return 4;
  if (_voiced.contains(letter)) return 3;
  return 2;
}

/// Начала слога из двух согласных, которые реально встречаются в начале
/// русских слов. Список — эвристика, не словарь.
const Set<String> _twoConsonantOnsets = <String>{
  'бл',
  'бр',
  'вз',
  'вл',
  'вр',
  'вс',
  'гл',
  'гр',
  'дв',
  'др',
  'зв',
  'зл',
  'зн',
  'зр',
  'кв',
  'кл',
  'кр',
  'мл',
  'мн',
  'пл',
  'пр',
  'ск',
  'сл',
  'см',
  'сн',
  'сп',
  'ср',
  'ст',
  'тв',
  'тр',
  'фл',
  'фр',
  'хл',
  'хр',
  'цв',
  'шк',
  'шл',
  'шп',
  'шт',
};

/// Начала слога из трёх согласных.
const Set<String> _threeConsonantOnsets = <String>{
  'взб',
  'взг',
  'взд',
  'взр',
  'скв',
  'скл',
  'скр',
  'спл',
  'спр',
  'стр',
  'схв',
  'ств',
};

bool _isRussianVowel(String letter) => _vowels.contains(letter);

bool _isRussianLetter(int rune) {
  return (rune >= 0x0410 && rune <= 0x044F) || rune == 0x0401 || rune == 0x0451;
}

bool _isCyrillicWord(String word) {
  if (word.isEmpty) return false;
  for (final int rune in word.runes) {
    if (!_isRussianLetter(rune)) return false;
  }
  return true;
}

bool _isUppercaseAbbreviation(String word) {
  if (word.length < 2) return false;
  for (final int rune in word.runes) {
    final String ch = String.fromCharCode(rune);
    if (ch.toUpperCase() != ch) return false;
  }
  return true;
}

/// Позиции переноса внутри слова: `p` означает «после буквы p-1».
///
/// Возвращает индексы в исходной строке (0 < p < word.length).
List<int> russianBreakPoints(
  String word, {
  SoftHyphenationRules rules = const SoftHyphenationRules(),
}) {
  final String lower = word.toLowerCase();
  final List<String> letters = lower.split('');
  final int n = letters.length;
  if (n < rules.minWordLength) return const <int>[];
  if (!_isCyrillicWord(lower)) return const <int>[];
  if (_isUppercaseAbbreviation(word)) return const <int>[];

  final List<int> points = <int>[];
  for (int index = 0; index < n; index++) {
    if (!_isRussianVowel(letters[index])) continue;
    // Ищем следующую гласную.
    int nextVowel = index + 1;
    while (nextVowel < n && !_isRussianVowel(letters[nextVowel])) {
      nextVowel++;
    }
    if (nextVowel >= n) break;
    final String cluster = letters.sublist(index + 1, nextVowel).join();
    for (final int point in _breakPointsBetween(
      index,
      nextVowel,
      cluster,
      rules,
    )) {
      if (!_isAllowedBreak(letters, point, rules)) continue;
      if (!points.contains(point)) points.add(point);
    }
  }
  points.sort();
  // Никаких одно- и двухбуквенных «огрызков» между соседними переносами:
  // если две точки стоят рядом, оставляем только первую.
  final List<int> filtered = <int>[];
  for (final int point in points) {
    if (filtered.isEmpty) {
      filtered.add(point);
      continue;
    }
    if (point - filtered.last < 2) continue;
    filtered.add(point);
  }
  return filtered;
}

/// Финальный фильтр: hyphenmins и запреты правил переноса.
bool _isAllowedBreak(
  List<String> letters,
  int point,
  SoftHyphenationRules rules,
) {
  final int n = letters.length;
  if (point < rules.minLeft || n - point < rules.minRight) return false;
  if (point <= 0 || point >= n) return false;
  final String left = letters[point - 1];
  final String right = letters[point];
  // Нельзя отрывать ь/ъ/й от предыдущей буквы.
  if (right == 'ь' || right == 'ъ' || right == 'й') return false;
  // Нельзя отрывать согласную от следующей гласной.
  if (!_isRussianVowel(left) && _isRussianVowel(right)) return false;
  // Слог не может начинаться с ы (в русском нет слов на «ы», но внутри —
  // перенос перед ы означал бы слог «ы…», это запрещено).
  if (right == 'ы') return false;
  return true;
}

/// Точка(и) разрыва между гласной `leftVowel` и гласной `rightVowel`.
Iterable<int> _breakPointsBetween(
  int leftVowel,
  int rightVowel,
  String cluster,
  SoftHyphenationRules rules,
) sync* {
  final int boundary =
      rightVowel; // позиция между последней согласной и гласной
  if (cluster.isEmpty) {
    // Гласная+гласная: перенос между ними, если хватает букв.
    if (boundary >= rules.minLeft && rightVowel <= rightVowel) {
      yield boundary;
    }
    return;
  }
  if (cluster.length == 1) {
    yield boundary - 1;
    return;
  }
  if (cluster.length == 2) {
    if (_twoConsonantOnsets.contains(cluster)) {
      yield boundary - 2;
    } else {
      yield boundary - 1;
    }
    return;
  }
  // 3 и больше согласных: пробуем самое длинное допустимое начало (до 3).
  for (int size = 3; size >= 1; size--) {
    if (cluster.length < size) continue;
    final String onset = cluster.substring(cluster.length - size);
    final bool valid =
        size == 1 ||
        (size == 2 && _twoConsonantOnsets.contains(onset)) ||
        (size == 3 && _threeConsonantOnsets.contains(onset));
    if (!valid) continue;
    // Левая часть не должна остаться без гласной (защита от «вс|плеск»).
    final int point = boundary - size;
    if (point < rules.minLeft) continue;
    if (_sonority(onset.substring(0, 1)) <
        _sonority(onset.substring(onset.length - 1))) {
      continue;
    }
    yield point;
    return;
  }
  yield boundary - 1;
}

final RegExp _formulaDouble = RegExp(r'\$\$[\s\S]*?\$\$');
final RegExp _formulaInline = RegExp(r'\$[^$\n]*\$');
final RegExp _parenFormula = RegExp(r'\\\([\s\S]*?\\\)');
final RegExp _bracketFormula = RegExp(r'\\\[[\s\S]*?\\\]');
final RegExp _cloze = RegExp(r'\{\{[\s\S]*?\}\}');
final RegExp _url = RegExp(r'(?:https?://|www\.)\S+');
final RegExp _email = RegExp(r'[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}');

/// Защищённые диапазоны: LaTeX, cloze, URL, e-mail.
List<List<int>> protectedRanges(String text) {
  final List<List<int>> ranges = <List<int>>[];
  for (final RegExp pattern in <RegExp>[
    _formulaDouble,
    _formulaInline,
    _parenFormula,
    _bracketFormula,
    _cloze,
    _url,
    _email,
  ]) {
    for (final RegExpMatch match in pattern.allMatches(text)) {
      ranges.add(<int>[match.start, match.end]);
    }
  }
  ranges.sort((List<int> a, List<int> b) => a[0].compareTo(b[0]));
  return ranges;
}

/// Вставляет U+00AD в допустимых местах. Идемпотентна: слово, уже содержащее
/// мягкий перенос, пропускается.
String insertSoftHyphens(
  String text, {
  SoftHyphenationRules rules = const SoftHyphenationRules(),
  Map<String, String>? cache,
}) {
  final List<List<int>> protected = protectedRanges(text);
  final StringBuffer out = StringBuffer();
  int index = 0;
  int protectedIndex = 0;
  while (index < text.length) {
    while (protectedIndex < protected.length &&
        protected[protectedIndex][1] <= index) {
      protectedIndex++;
    }
    if (protectedIndex < protected.length &&
        protected[protectedIndex][0] <= index) {
      final int end = protected[protectedIndex][1];
      out.write(text.substring(index, end));
      index = end;
      continue;
    }
    final int rune = text.codeUnitAt(index);
    if (_isRussianLetter(rune)) {
      int end = index;
      while (end < text.length && _isRussianLetter(text.codeUnitAt(end))) {
        end++;
      }
      final String word = text.substring(index, end);
      out.write(_hyphenateWord(word, rules: rules, cache: cache));
      index = end;
      continue;
    }
    out.writeCharCode(rune);
    index++;
  }
  return out.toString();
}

String _hyphenateWord(
  String word, {
  required SoftHyphenationRules rules,
  Map<String, String>? cache,
}) {
  if (word.contains(kSoftHyphen)) return word;
  final String? cached = cache?[word];
  if (cached != null) return cached;
  final List<int> points = russianBreakPoints(word, rules: rules);
  if (points.isEmpty) {
    cache?[word] = word;
    return word;
  }
  final StringBuffer buffer = StringBuffer();
  int pointIndex = 0;
  for (int index = 0; index < word.length; index++) {
    buffer.write(word[index]);
    while (pointIndex < points.length && points[pointIndex] == index + 1) {
      buffer.write(kSoftHyphen);
      pointIndex++;
    }
  }
  final String result = buffer.toString();
  cache?[word] = result;
  return result;
}

/// Убирает U+00AD (для semantics и проверок).
String stripSoftHyphens(String text) => text.replaceAll(kSoftHyphen, '');

/// Позиции мягких переносов в строке.
List<int> softHyphenPositions(String text) {
  final List<int> positions = <int>[];
  for (int index = 0; index < text.length; index++) {
    if (text.codeUnitAt(index) == 0x00AD) positions.add(index);
  }
  return positions;
}

/// Слово с мягкими переносами, записанное как «вы-со-ко-тем-пе-ра-тур-ная».
String visualized(String text) => text.replaceAll(kSoftHyphen, '-');

/// JSON-совместимый снимок словаря (для отчёта).
String wordsToJson(Map<String, String> words) => jsonEncode(
  words.map(
    (String key, String value) =>
        MapEntry<String, String>(key, visualized(value)),
  ),
);
