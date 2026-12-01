/// Стабильный id принятой карточки P7 (ADR-068).
///
/// Одна функция для store и цикла раундов: id карточки детерминирован ключом
/// части-попытки `(jobId, unitId, partIndex, attempt, cardIndex)`, поэтому
/// повторная приёмка того же ответа после падения даёт тот же id — дублей нет,
/// а покрытие ссылается на уже существующую карточку, а не на «вторую копию».
library;

/// id карточки в формате `p7:<jobId>|<unitId>|<part>|<attempt>|<index>`.
///
/// Строка непрозрачна (никто не разбирает её обратно): id — только ключ
/// покрытия и `generation_cards.card_id`.
String planCardId({
  required String jobId,
  required String unitId,
  required int partIndex,
  required int attempt,
  required int cardIndex,
}) {
  if (jobId.isEmpty) {
    throw ArgumentError.value(jobId, 'jobId', 'Пустой id прогона');
  }
  if (unitId.isEmpty) {
    throw ArgumentError.value(unitId, 'unitId', 'Пустой id юнита');
  }
  if (partIndex < 0) {
    throw ArgumentError.value(partIndex, 'partIndex', 'Номер части < 0');
  }
  if (attempt < 1) {
    throw ArgumentError.value(attempt, 'attempt', 'Номер попытки < 1');
  }
  if (cardIndex < 0) {
    throw ArgumentError.value(cardIndex, 'cardIndex', 'Индекс карточки < 0');
  }
  return 'p7:$jobId|$unitId|$partIndex|$attempt|$cardIndex';
}
