// CF-07 spike: эталонные переносы по TeX-паттернам hyph-ru.tex (Liang).
//
// Файл паттернов НЕ коммитится (LPPL 1.2+): он скачивается в TEMP и
// используется только как эталон для оценки качества. Если файла нет —
// тест качества помечает сверку как пропущенную (см. README).
import 'dart:io';

import 'spike_support.dart';

/// Разобранные паттерны + исключения.
class LiangReference {
  LiangReference._(this._patterns, this._exceptions, this.letters);

  final Map<String, List<int>> _patterns;
  final Map<String, Set<int>> _exceptions;
  final Set<String> letters;
  int maxPatternLetters = 0;

  /// Количество паттернов (для отчёта).
  int get patternCount => _patterns.length;

  /// Количество исключений (для отчёта).
  int get exceptionCount => _exceptions.length;

  static LiangReference? load() {
    final File file = File('$kTempRoot/hyph-ru.tex');
    if (!file.existsSync()) return null;
    return parse(file.readAsStringSync());
  }

  static LiangReference parse(String source) {
    final Map<String, List<int>> patterns = <String, List<int>>{};
    final Map<String, Set<int>> exceptions = <String, Set<int>>{};
    final Set<String> letters = <String>{};
    final RegExp blocks = RegExp(
      r'\\patterns\{([\s\S]*?)\}|\\hyphenation\{([\s\S]*?)\}',
    );
    for (final RegExpMatch block in blocks.allMatches(source)) {
      final String? patternBlock = block.group(1);
      if (patternBlock != null) {
        for (final String line in patternBlock.split('\n')) {
          final int comment = line.indexOf('%');
          final String clean = comment >= 0 ? line.substring(0, comment) : line;
          for (final String token in clean.split(RegExp(r'\s+'))) {
            if (token.isEmpty) continue;
            // Паттерны с дефисом/цифрой 8 относятся к соседству с дефисом —
            // для отдельных слов не нужны.
            if (token.contains('-') || token.contains('8')) continue;
            final _Pattern? pattern = _Pattern.parse(token);
            if (pattern == null || pattern.key.length < 2) continue;
            patterns[pattern.key] = pattern.weights;
            letters.addAll(pattern.key.replaceAll('.', '').split(''));
          }
        }
      }
      final String? exceptionBlock = block.group(2);
      if (exceptionBlock != null) {
        for (final String line in exceptionBlock.split('\n')) {
          final int comment = line.indexOf('%');
          final String clean = comment >= 0 ? line.substring(0, comment) : line;
          for (final String token in clean.split(RegExp(r'\s+'))) {
            if (token.isEmpty) continue;
            final List<String> parts = token.split('-');
            final String word = parts.join('').toLowerCase();
            final Set<int> breaks = <int>{};
            int position = 0;
            for (int index = 0; index < parts.length - 1; index++) {
              position += parts[index].length;
              breaks.add(position);
            }
            exceptions[word] = breaks;
          }
        }
      }
    }
    final LiangReference reference = LiangReference._(
      patterns,
      exceptions,
      letters,
    );
    reference.maxPatternLetters = patterns.keys
        .map((String key) => key.replaceAll('.', '').length)
        .fold<int>(0, (int a, int b) => a > b ? a : b);
    return reference;
  }

  /// Позиции переноса (после буквы p-1) с учётом hyphenmins 2/2.
  List<int> hyphenate(String word, {int minLeft = 2, int minRight = 2}) {
    final String lower = word.toLowerCase();
    final Set<int>? exception = _exceptions[lower];
    final List<int> result;
    if (exception != null) {
      result = exception.where((int p) {
        return p >= minLeft && lower.length - p >= minRight;
      }).toList()..sort();
      return result;
    }
    final String padded = '.$lower.';
    final List<int> scores = List<int>.filled(padded.length + 1, 0);
    for (int start = 0; start < padded.length; start++) {
      final int maxLength = (padded.length - start).clamp(
        0,
        maxPatternLetters + 2,
      );
      for (int length = 1; length <= maxLength; length++) {
        final String key = padded.substring(start, start + length);
        final List<int>? weights = _patterns[key];
        if (weights == null) continue;
        for (int index = 0; index < weights.length; index++) {
          final int target = start + index;
          if (target >= scores.length) continue;
          if (weights[index] > scores[target]) scores[target] = weights[index];
        }
      }
    }
    final List<int> breaks = <int>[];
    for (int index = 0; index < scores.length; index++) {
      if (scores[index].isEven) continue;
      // index — граница перед padded[index]; в исходном слове — после
      // (index - 1) букв (padded[0] = '.').
      final int position = index - 1;
      if (position < minLeft) continue;
      if (lower.length - position < minRight) continue;
      if (position <= 0 || position >= lower.length) continue;
      if (!breaks.contains(position)) breaks.add(position);
    }
    breaks.sort();
    return breaks;
  }
}

class _Pattern {
  const _Pattern(this.key, this.weights);
  final String key;
  final List<int> weights;

  static _Pattern? parse(String token) {
    final StringBuffer key = StringBuffer();
    final List<int> weights = <int>[0];
    for (int index = 0; index < token.length; index++) {
      final String char = token.substring(index, index + 1);
      final int? digit = int.tryParse(char);
      if (digit != null) {
        weights[weights.length - 1] = digit;
        continue;
      }
      key.write(char);
      weights.add(0);
    }
    if (key.isEmpty) return null;
    return _Pattern(key.toString(), weights);
  }
}
