/// S6-P5.2 · Скорер ELI5-рубрики (`tool/orch3/eval/eli5_rubric.md`).
///
/// Чистый Dart: ни Flutter, ни сети — арифметика порогов и чтение одного
/// файла blacklist ([loadBlacklist]); больше файлов нет.
/// Используется офлайн-пересчётом S11 (`eli5_recompute.dart`) и live судьёй
/// P5.4: контракт тот же, что у рубрики, поэтому оценка карточки — это просто
/// пять чисел.
///
/// Семантика оценок: целые 1–5; значение меньше 1 ([kEli5MissingValue], то есть
/// -1) означает «критерий отсутствует». Такое значение не входит в средние и
/// делает отчёт непрошедшим с причиной `missing:<критерий>`: полноценная приёмка
/// требует всех пяти критериев у всех карточек. Пустой список карточек —
/// `passed = false`, единственная причина `no_cards`.
///
/// Причины в [Eli5Report.failures] упорядочены так: сначала `missing:*` в
/// порядке [kEli5Criteria], затем `below_mean`, `below_correctness`,
/// `below_no_jargon`. Пороги включительные (`>=`).
library;

import 'dart:io';

/// Порог среднего по пяти критериям (включительно, `>=`).
const double kEli5MeanThreshold = 3.8;

/// Порог среднего `correctness` (включительно, `>=`).
const double kEli5CorrectnessThreshold = 4.0;

/// Порог среднего `no_jargon` (включительно, `>=`).
const double kEli5NoJargonThreshold = 4.0;

/// Значение «критерий не оценён»: полнота отсутствует в пересчёте S11.
const int kEli5MissingValue = -1;

/// Порядок критериев в отчётах и причинах отказа.
const List<String> kEli5Criteria = <String>[
  'simplicity',
  'no_jargon',
  'correctness',
  'age_appropriate',
  'completeness',
];

/// Маркеры аналогии/примера, снимающие штраф [jargonPenalty].
const List<String> _analogyMarkers = <String>[
  'как ',
  'похож',
  'словно',
  'представь',
  'например',
  'вроде',
];

/// Загружает blacklist ELI5 (`tool/orch3/eval/eli5_blacklist.txt`).
///
/// Один термин на строку; пустые строки и `#`-комментарии пропускаются,
/// термин нормализуется в нижний регистр. Набор неизменяем и передаётся в
/// [jargonPenalty].
Set<String> loadBlacklist(String path) {
  final Set<String> terms = <String>{};
  for (final String raw in File(path).readAsLinesSync()) {
    final String term = raw.replaceFirst('\uFEFF', '').trim().toLowerCase();
    if (term.isEmpty || term.startsWith('#')) {
      continue;
    }
    terms.add(term);
  }
  return Set<String>.unmodifiable(terms);
}

/// Штраф за термин из [blacklist], употреблённый без пояснения.
///
/// Если в тексте есть термин и нет пояснения (скобок с расшифровкой, оборота
/// «— это» или аналогии), оценка ограничивается четырьмя: `min(judgeScore, 4)`.
/// Пояснение в той же карточке снимает штраф; чистый текст возвращает оценку
/// без изменений.
int jargonPenalty(String text, Set<String> blacklist, int judgeScore) {
  final String lower = text.toLowerCase();
  final bool explained = _hasExplanation(lower);
  for (final String raw in blacklist) {
    final String term = raw.trim().toLowerCase();
    if (term.isEmpty || !lower.contains(term)) {
      continue;
    }
    return explained || judgeScore < 4 ? judgeScore : 4;
  }
  return judgeScore;
}

/// Пояснение термина: скобки с текстом, оборот «— это» или маркер аналогии.
bool _hasExplanation(String text) {
  if (RegExp(r'\([^)]{2,}\)').hasMatch(text)) {
    return true;
  }
  if (text.contains('— это') ||
      text.contains('– это') ||
      text.contains(' - это')) {
    return true;
  }
  for (final String marker in _analogyMarkers) {
    if (text.contains(marker)) {
      return true;
    }
  }
  return false;
}

/// Оценки одной карточки по пяти критериям ELI5 (1–5; -1 — отсутствует).
final class Eli5CardScore {
  /// Создаёт оценки; значения не клампятся — контракт 1–5, [kEli5MissingValue]
  /// означает отсутствие критерия.
  const Eli5CardScore({
    required this.simplicity,
    required this.noJargon,
    required this.correctness,
    required this.ageAppropriate,
    required this.completeness,
  });

  /// Простота языка: средняя длина предложения и объяснённость терминов.
  final int simplicity;

  /// Отсутствие жаргона без пояснения (blacklist рубрики).
  final int noJargon;

  /// Точность относительно источника.
  final int correctness;

  /// Понятность ребёнку 10–12 лет и наличие аналогий.
  final int ageAppropriate;

  /// Раскрытие ключевого концепта, а не только его названия.
  final int completeness;

  /// Все пять критериев оценены (среди них нет [kEli5MissingValue]).
  bool get isComplete =>
      simplicity > 0 &&
      noJargon > 0 &&
      correctness > 0 &&
      ageAppropriate > 0 &&
      completeness > 0;
}

/// Агрегат [scoreEli5]: средние, вердикт и причины отказа.
final class Eli5Report {
  /// Создаёт отчёт; обычно его возвращает [scoreEli5], вручную не собирается.
  const Eli5Report({
    required this.mean,
    required this.correctness,
    required this.noJargon,
    required this.passed,
    required this.failures,
  });

  /// Среднее по всем оценённым значениям пяти критериев.
  ///
  /// При отсутствии критерия (`-1`) его значения не входят в среднее, поэтому
  /// это «частичное» среднее доступных оценок. У полного прогона (все пять
  /// критериев у всех карточек) совпадает со средним пяти критериев.
  final double mean;

  /// Среднее `correctness` по оценённым карточкам.
  final double correctness;

  /// Среднее `no_jargon` по оценённым карточкам.
  final double noJargon;

  /// Прошла ли колода все три порога и полна ли она по критериям.
  final bool passed;

  /// Причины отказа; пуст, когда [passed].
  final List<String> failures;
}

/// Считает ELI5-отчёт по оценкам карточек.
///
/// Контракт порогов: `mean >= [meanThreshold]`, `correctness >=
/// [correctnessThreshold]` и `noJargon >= [noJargonThreshold]`; сравнения
/// включительные. Оценка меньше 1 считается отсутствующим критерием и
/// добавляет причину `missing:<ключ>` из [kEli5Criteria] (см. [Eli5CardScore]).
Eli5Report scoreEli5(
  List<Eli5CardScore> cards, {
  double meanThreshold = kEli5MeanThreshold,
  double correctnessThreshold = kEli5CorrectnessThreshold,
  double noJargonThreshold = kEli5NoJargonThreshold,
}) {
  if (cards.isEmpty) {
    return const Eli5Report(
      mean: 0,
      correctness: 0,
      noJargon: 0,
      passed: false,
      failures: <String>['no_cards'],
    );
  }
  final List<int> simplicity = _present(
    cards,
    (Eli5CardScore card) => card.simplicity,
  );
  final List<int> noJargon = _present(
    cards,
    (Eli5CardScore card) => card.noJargon,
  );
  final List<int> correctness = _present(
    cards,
    (Eli5CardScore card) => card.correctness,
  );
  final List<int> ageAppropriate = _present(
    cards,
    (Eli5CardScore card) => card.ageAppropriate,
  );
  final List<int> completeness = _present(
    cards,
    (Eli5CardScore card) => card.completeness,
  );
  final List<String> failures = <String>[];
  if (simplicity.length != cards.length) {
    failures.add('missing:simplicity');
  }
  if (noJargon.length != cards.length) {
    failures.add('missing:no_jargon');
  }
  if (correctness.length != cards.length) {
    failures.add('missing:correctness');
  }
  if (ageAppropriate.length != cards.length) {
    failures.add('missing:age_appropriate');
  }
  if (completeness.length != cards.length) {
    failures.add('missing:completeness');
  }
  final double mean = _meanOf(<int>[
    ...simplicity,
    ...noJargon,
    ...correctness,
    ...ageAppropriate,
    ...completeness,
  ]);
  final double correctnessMean = _meanOf(correctness);
  final double noJargonMean = _meanOf(noJargon);
  if (mean < meanThreshold) {
    failures.add('below_mean');
  }
  if (correctnessMean < correctnessThreshold) {
    failures.add('below_correctness');
  }
  if (noJargonMean < noJargonThreshold) {
    failures.add('below_no_jargon');
  }
  return Eli5Report(
    mean: mean,
    correctness: correctnessMean,
    noJargon: noJargonMean,
    passed: failures.isEmpty,
    failures: List<String>.unmodifiable(failures),
  );
}

/// Оценённые значения критерия: всё, что больше 0 (контракт 1–5).
List<int> _present(
  List<Eli5CardScore> cards,
  int Function(Eli5CardScore card) read,
) => cards.map(read).where((int value) => value > 0).toList(growable: false);

/// Среднее значение; для пустого списка — 0.
double _meanOf(List<int> values) {
  if (values.isEmpty) {
    return 0;
  }
  var sum = 0;
  for (final int value in values) {
    sum += value;
  }
  return sum / values.length;
}
