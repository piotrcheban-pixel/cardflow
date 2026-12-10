/// Стадия приёмки P5: происхождение карточки определяет приложение.
///
/// Заменяет идею «модель сообщает `source_unit_id`»: unit, для которого
/// отправлен запрос, назначает вызывающий слой ([AcceptanceCard.sourceUnitId]).
/// Поле `source_unit_id` из payload не читается вообще.
///
/// Проверка цитаты:
/// * `source_excerpt` нормализуется (`normalizeText`: пробелы, ё→е, переносы);
/// * цитата не короче [kSourceExcerptMinLiteralLength] ищется подстрокой в
///   тексте **своего** unit;
/// * короткая цитата проверяется по термам: каждый терм обязан встречаться в
///   тексте unit;
/// * не найдена в своём и нигде — [CardReasonCode.excerptNotInUnit];
/// * найдена в тексте другого unit прогона — [CardReasonCode.excerptFromOtherUnit]
///   и счётчик [crossUnitLeak] (прямое доказательство утечки охвата).
library;

import 'package:tezo/domain/generation/acceptance/pipeline.dart';
import 'package:tezo/domain/generation/card_reason_code.dart';
import 'package:tezo/domain/generation/text/normalize.dart';

/// Минимальная длина цитаты (после нормализации), проверяемой подстрокой.
///
/// Короче — проверить дословно нельзя: «2,5 А» может встретиться в любом
/// месте; такая цитата проверяется по всем термам.
const int kSourceExcerptMinLiteralLength = 40;

/// Проверка цитаты по unit-контексту прогона.
final class SourceProvenanceStage implements CardAcceptanceStage {
  /// Создаёт стадию; [unitTexts] — тексты всех unit-ов прогона по id.
  ///
  /// Карта должна содержать все unit-ы прогона: иначе утечку в непереданный
  /// unit стадия не увидит (это ошибка вызывающего слоя, а не правило).
  SourceProvenanceStage({required Map<String, String> unitTexts})
    : _unitTexts = Map<String, String>.unmodifiable(unitTexts);

  final Map<String, String> _unitTexts;

  var _excerptNotInUnitDropped = 0;
  var _crossUnitLeak = 0;

  /// Сколько карточек отклонено как «цитаты нет ни в одном unit».
  int get excerptNotInUnitDropped => _excerptNotInUnitDropped;

  /// Сколько раз цитата найдена в чужом unit (утечка охвата).
  int get crossUnitLeak => _crossUnitLeak;

  @override
  Future<CardVerdict> evaluate(AcceptanceCard card) async {
    final String? sourceUnitId = card.sourceUnitId;
    final Object? rawExcerpt = card.payload['source_excerpt'];
    if (sourceUnitId == null ||
        rawExcerpt is! String ||
        rawExcerpt.trim().isEmpty) {
      _excerptNotInUnitDropped++;
      return const CardVerdict.rejected(CardReasonCode.excerptNotInUnit);
    }
    final String? ownText = _unitTexts[sourceUnitId];
    if (ownText == null) {
      _excerptNotInUnitDropped++;
      return const CardVerdict.rejected(CardReasonCode.excerptNotInUnit);
    }
    if (excerptMatchesUnit(rawExcerpt, ownText)) {
      return const CardVerdict.accepted();
    }
    for (final MapEntry<String, String> unit in _unitTexts.entries) {
      if (unit.key == sourceUnitId) continue;
      if (excerptMatchesUnit(rawExcerpt, unit.value)) {
        _crossUnitLeak++;
        return const CardVerdict.rejected(CardReasonCode.excerptFromOtherUnit);
      }
    }
    _excerptNotInUnitDropped++;
    return const CardVerdict.rejected(CardReasonCode.excerptNotInUnit);
  }
}

/// true — цитата [excerpt] есть в тексте юнита [unitText].
///
/// Предикат **общий** для приёмки (`SourceProvenanceStage`) и маршрутизации
/// карточек упакованного запроса (`routePackReply`): если маршрутизатор
/// пользуется другим правилом, «утечка» охвата становится возможной. Один
/// предикат — одна семантика: подстрокой (цитата ≥
/// [kSourceExcerptMinLiteralLength] после нормализации) либо по термам
/// (короткая цитата — каждый терм обязан встречаться в тексте).
bool excerptMatchesUnit(String excerpt, String unitText) {
  final String normalizedExcerpt = normalizeText(excerpt);
  if (normalizedExcerpt.isEmpty) return false;
  final String normalizedUnit = normalizeText(unitText);
  if (normalizedExcerpt.length >= kSourceExcerptMinLiteralLength) {
    return normalizedUnit.contains(normalizedExcerpt);
  }
  final List<String> excerptTerms = normalizeTerms(normalizedExcerpt);
  if (excerptTerms.isEmpty) return false;
  final Set<String> unitTerms = normalizeTerms(normalizedUnit).toSet();
  for (final String term in excerptTerms) {
    if (!unitTerms.contains(term)) return false;
  }
  return true;
}
