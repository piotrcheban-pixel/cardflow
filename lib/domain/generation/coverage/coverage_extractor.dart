/// Детерминированное извлечение образовательных элементов из раздела (P3).
///
/// Извлечение не использует модель: только структурные маркеры текста
/// (определения, формулы, числа с единицами, классификации, связи, процедуры).
/// Служебные разделы (оглавление, список литературы, …) пропускаются через
/// существующий `SectionFeatures`; «Контрольные вопросы» — полноценный
/// материал. Домен не зависит от Flutter.
library;

import 'package:cardflow/domain/generation/card_allocator.dart';
import 'package:cardflow/domain/generation/coverage/coverage_element.dart';
import 'package:cardflow/domain/generation/plan/unit.dart';

/// Максимум элементов на один раздел (приоритет: formula, definition, numeric).
const int kMaxCoverageElementsPerUnit = 40;

/// Нумерованный шаг процедуры («1. …», «2) …»).
final RegExp _numberedStep = RegExp(r'^\s*\d+[.)]\s+');

/// Граница предложения: знак конца, за которым идёт пробел.
final RegExp _sentenceBreak = RegExp(r'(?<=[.!?;])\s+');

/// Начало слова для кириллицы/латиницы.
///
/// `\b` в ECMAScript-регулярках Dart считает словом только ASCII, поэтому для
/// русских слов нужны явные lookaround-границы.
const String _wordStart = r'(?<![A-Za-zА-Яа-яЁё0-9])';

/// Конец слова для кириллицы/латиницы (см. [_wordStart]).
const String _wordEnd = r'(?![A-Za-zА-Яа-яЁё0-9])';

/// Формула: LaTeX, математические символы или строка с «=».
final RegExp _formulaPattern = RegExp(r'\$[^$]+\$|\\[a-zA-Z]+|[=≈≠≤≥±×÷∞∑∫√→]');

/// Определение: «X — это», «называется», «представляет собой».
final RegExp _definitionPattern = RegExp(
  '(?:—|–|-)\\s*это$_wordEnd|$_wordStartэто\\s+(?:есть|означает)$_wordEnd|'
  '$_wordStartназыва(?:ется|ют)$_wordEnd|'
  '$_wordStartпредставляет\\s+собой$_wordEnd|'
  '$_wordStartопределяется\\s+как$_wordEnd|'
  '$_wordStartпонимается\\s+как$_wordEnd',
  caseSensitive: false,
);

/// Число с единицей измерения.
final RegExp _numericPattern = RegExp(
  '\\d+(?:[.,]\\d+)?\\s*(?:(?:мм|см|дм|км|кг|мг|г|т|мс|мин|ч|кпа|мпа|па|'
  'квт|вт|ом|дж|кдж|рад|м/с|м2|м3|м³|%|°c|°с)|(?:н|в|а|к|с|м)$_wordEnd)',
  caseSensitive: false,
);

/// Классификация: «делится на», «бывает», перечисления видов.
final RegExp _classificationPattern = RegExp(
  '$_wordStart(?:делится|делятся)\\s+на$_wordEnd|'
  '$_wordStartбывает$_wordEnd|$_wordStartбывают$_wordEnd|'
  '$_wordStartподраздел(?:яют|яются)$_wordEnd|'
  '$_wordStartклассифицируют(?:ся)?$_wordEnd|'
  '$_wordStartвиды$_wordEnd|$_wordStartтипы$_wordEnd|'
  '$_wordStartразновидности$_wordEnd',
  caseSensitive: false,
);

/// Связь: влияние, зависимость, следствие.
final RegExp _relationPattern = RegExp(
  '$_wordStartвлияет\\s+на$_wordEnd|'
  '$_wordStartзависит\\s+от$_wordEnd|'
  '$_wordStartприводит\\s+к$_wordEnd|$_wordStartвызывает$_wordEnd|'
  '$_wordStartобусловливает$_wordEnd|'
  '$_wordStartследует\\s+из$_wordEnd|$_wordStartопределяет$_wordEnd',
  caseSensitive: false,
);

/// Императивы процедуры.
final RegExp _procedurePattern = RegExp(
  '$_wordStart(?:включите|проверьте|измерьте|подключите|установите|'
  'нажмите|откройте|закройте|снимите|выполните|запишите|выберите|'
  'убедитесь|поставьте|соедините|отпустите|поверните|затяните|'
  'отключите)$_wordEnd',
  caseSensitive: false,
);

/// Кандидат-элемент до применения капа.
final class _Candidate {
  const _Candidate(this.index, this.anchor, this.kind);

  final int index;
  final String anchor;
  final TargetKind kind;
}

/// Legacy-вход P3: элементы раздела парсера.
///
/// Оставлен, чтобы прежние тесты и P3-проводка не ломались; новый код
/// (P3.1/P4) использует [extractFromUnits].
///
/// Кап — [kMaxCoverageElementsPerUnit]; при переполнении сохраняются формулы,
/// определения и числа с единицами, затем остальные виды. Порядок элементов
/// всегда текстовый: нумерация «элемент №1» остаётся стабильной.
List<CoverageElement> extractFromCoverageUnits(CoverageUnit unit) {
  if (unit.text.trim().isEmpty) return const <CoverageElement>[];
  final SectionFeatures features = SectionFeatures.of(
    title: unit.title,
    text: unit.text,
  );
  if (features.service) return const <CoverageElement>[];
  return _extract(unitId: unit.id, text: unit.text);
}

/// Извлекает элементы смысловых юнитов P1 (P3.1).
///
/// `unit.id` становится `unitId` элемента, якорь — дословная подстрока
/// `unit.text`. Служебный юнит (`kind=service`) элементов не даёт;
/// «Контрольные вопросы» — полноценный материал. Кап —
/// [kMaxCoverageElementsPerUnit] на юнит, порядок элементов — текстовый.
List<CoverageElement> extractFromUnits(List<Unit> units) {
  final List<CoverageElement> elements = <CoverageElement>[];
  for (final Unit unit in units) {
    if (unit.kind == UnitKind.service) continue;
    elements.addAll(_extract(unitId: unit.id, text: unit.text));
  }
  return elements;
}

/// Извлечение по маркерам из текста одного юнита/раздела.
List<CoverageElement> _extract({required String unitId, required String text}) {
  if (text.trim().isEmpty) return const <CoverageElement>[];

  final List<_Candidate> candidates = <_Candidate>[];
  final Set<String> seenAnchors = <String>{};
  var index = 0;
  for (final String sentence in _sentencesOf(text)) {
    final TargetKind? kind = _kindOf(sentence);
    if (kind == null) continue;
    final String anchor = _anchorOf(sentence);
    if (anchor.isEmpty || !seenAnchors.add(anchor)) continue;
    candidates.add(_Candidate(index++, anchor, kind));
    if (index > kMaxCoverageElementsPerUnit * 2) break;
  }
  if (candidates.isEmpty) return const <CoverageElement>[];

  final List<_Candidate> selected = _applyCap(candidates);
  return <CoverageElement>[
    for (var elementIndex = 0; elementIndex < selected.length; elementIndex++)
      CoverageElement(
        id: 'cov:$unitId#$elementIndex',
        unitId: unitId,
        kind: selected[elementIndex].kind,
        anchor: selected[elementIndex].anchor,
      ),
  ];
}

List<String> _sentencesOf(String text) {
  final List<String> result = <String>[];
  for (final String line in text.split(RegExp(r'\r?\n'))) {
    final String trimmed = line.trim();
    if (trimmed.isEmpty) continue;
    // Нумерованный шаг не дробим по точке после номера: «1. Сделайте…».
    if (_numberedStep.hasMatch(trimmed)) {
      result.add(trimmed);
      continue;
    }
    for (final String part in trimmed.split(_sentenceBreak)) {
      final String sentence = part.trim();
      if (sentence.isNotEmpty) result.add(sentence);
    }
  }
  return result;
}

TargetKind? _kindOf(String sentence) {
  if (_formulaPattern.hasMatch(sentence)) return TargetKind.formula;
  if (_definitionPattern.hasMatch(sentence)) return TargetKind.definition;
  if (_numericPattern.hasMatch(sentence)) return TargetKind.numeric;
  if (_classificationPattern.hasMatch(sentence)) {
    return TargetKind.classification;
  }
  if (_relationPattern.hasMatch(sentence)) return TargetKind.relation;
  if (_numberedStep.hasMatch(sentence) ||
      _procedurePattern.hasMatch(sentence)) {
    return TargetKind.procedure;
  }
  return null;
}

String _anchorOf(String sentence) {
  final String trimmed = sentence.trim();
  if (trimmed.length <= kCoverageAnchorLimit) return trimmed;
  final String cut = trimmed.substring(0, kCoverageAnchorLimit);
  final int lastSpace = cut.lastIndexOf(' ');
  return (lastSpace >= 40 ? cut.substring(0, lastSpace) : cut).trimRight();
}

List<_Candidate> _applyCap(List<_Candidate> candidates) {
  if (candidates.length <= kMaxCoverageElementsPerUnit) return candidates;
  const Set<TargetKind> highPriority = <TargetKind>{
    TargetKind.formula,
    TargetKind.definition,
    TargetKind.numeric,
  };
  final List<_Candidate> high = candidates
      .where((_Candidate candidate) => highPriority.contains(candidate.kind))
      .toList(growable: false);
  final List<_Candidate> low = candidates
      .where((_Candidate candidate) => !highPriority.contains(candidate.kind))
      .toList(growable: false);
  final Set<int> kept = <int>{};
  if (high.length >= kMaxCoverageElementsPerUnit) {
    for (final _Candidate candidate in high.take(kMaxCoverageElementsPerUnit)) {
      kept.add(candidate.index);
    }
  } else {
    for (final _Candidate candidate in high) {
      kept.add(candidate.index);
    }
    final int remaining = kMaxCoverageElementsPerUnit - kept.length;
    for (final _Candidate candidate in low.take(remaining)) {
      kept.add(candidate.index);
    }
  }
  return <_Candidate>[
    for (final _Candidate candidate in candidates)
      if (kept.contains(candidate.index)) candidate,
  ];
}
