/// Чистое сопоставление карточки с образовательным элементом (P3).
///
/// Модель не участвует: нормализованные термы якоря сравниваются с термами
/// `front + back` (единый нормализатор домена). Доля совпавших термов якоря
/// задаёт статус: `≥ 0.6` — покрыт, `0.3–0.6` — частично, иначе ничего не
/// меняется. Домен не зависит от Flutter.
library;

import 'package:cardflow/domain/generation/coverage/coverage_element.dart';
import 'package:cardflow/domain/generation/text/normalize.dart';

/// Порог полного покрытия.
const double kCoveredRatio = 0.6;

/// Порог частичного покрытия.
const double kPartialRatio = 0.3;

/// Доля якорных термов, найденных в тексте карточки (`0..1`).
///
/// Пустой набор якорных термов (только стоп-слова) — `0`: элемент не может
/// быть покрыт по служебным словам.
double coverageOverlapRatio({
  required String anchor,
  required String cardText,
}) {
  final List<String> anchorTerms = normalizeTerms(anchor);
  if (anchorTerms.isEmpty) return 0;
  final Set<String> cardTerms = normalizeTerms(cardText).toSet();
  var matched = 0;
  for (final String term in anchorTerms) {
    if (cardTerms.contains(term)) matched++;
  }
  return matched / anchorTerms.length;
}

/// Термы якоря, найденные в карточке (для объединения нескольких карточек).
Set<String> matchedCoverageTerms({
  required String anchor,
  required String cardText,
}) {
  final Set<String> cardTerms = normalizeTerms(cardText).toSet();
  return <String>{
    for (final String term in normalizeTerms(anchor))
      if (cardTerms.contains(term)) term,
  };
}

/// Статус по доле совпадения.
CoverageStatus coverageStatusForRatio(double ratio) {
  if (ratio >= kCoveredRatio) return CoverageStatus.covered;
  if (ratio >= kPartialRatio) return CoverageStatus.partial;
  return CoverageStatus.uncovered;
}
