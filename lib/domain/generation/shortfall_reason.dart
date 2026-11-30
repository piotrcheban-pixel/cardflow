/// Причина недобора карточек в ответе модели (промпт `gen-ru-v13`, A8.1).
///
/// `<cards>N</cards>` — цель ответа, а не потолок: если разных фактов в
/// материале меньше N, модель возвращает сколько есть и называет причину.
/// Поле `shortfall_reason` стоит в корне ответа; `null` означает, что цель N
/// достигнута. Домен не зависит от Flutter.
library;

/// Закрытый список причин недобора (`shortfall_reason`).
enum ShortfallReason {
  /// В материале меньше N разных фактов.
  fewFacts('fewFacts'),

  /// Оставшиеся факты повторяют уже созданные карточки или друг друга.
  duplicates('duplicates'),

  /// Материал вне темы и `<focus>`.
  outOfScope('outOfScope');

  /// Создаёт значение с wire-именем.
  const ShortfallReason(this.wireName);

  /// Wire-имя в ответе модели и в JSON-схеме.
  final String wireName;

  /// Разбирает значение из ответа модели.
  ///
  /// `null`, пустая строка и неизвестное значение дают `null`: причина
  /// недобора — подсказка для отчёта, а не повод отбрасывать ответ.
  static ShortfallReason? fromWire(Object? value) {
    if (value is! String) return null;
    final String trimmed = value.trim();
    for (final ShortfallReason reason in values) {
      if (reason.wireName == trimmed) return reason;
    }
    return null;
  }
}
