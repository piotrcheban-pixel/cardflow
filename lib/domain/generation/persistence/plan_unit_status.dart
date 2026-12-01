/// Состояние юнита в персистентном плане прогона P7 (ADR-068).
///
/// Значения — wire-формат колонки `generation_plan_units.status`:
/// `pending | in_progress | done | exhausted | failed`. Причина отказа/исчерпания
/// хранится **отдельно** (`last_reason`), а не внутри статуса: строка статуса
/// остаётся машинно-проверяемой, причина — открытый словарь.
library;

/// Состояние юнита плана.
enum PlanUnitStatus {
  /// Юнит в плане, запросов по нему ещё не было.
  pending('pending'),

  /// По юниту идёт работа: есть принятые карточки или отправленный запрос.
  inProgress('in_progress'),

  /// Квота юнита закрыта (в том числе нулевая квота).
  done('done'),

  /// Материал исчерпан (`fewFacts` дважды): остаток квоты перераспределён.
  exhausted('exhausted'),

  /// Запрос по юниту завершился ошибкой, которую не повторяют (4xx кроме 429,
  /// сбой хранилища и т.п.).
  failed('failed');

  const PlanUnitStatus(this.wireName);

  /// Значение в БД (`generation_plan_units.status`).
  final String wireName;

  /// true — юнит больше не участвует в прогоне.
  bool get isTerminal => this == done || this == exhausted || this == failed;

  /// true — юнит ещё может быть запрошен (pending/in_progress).
  bool get isOpen => this == pending || this == inProgress;

  /// Значение по wire-имени; `null` — неизвестное.
  static PlanUnitStatus? tryParse(String value) {
    for (final PlanUnitStatus status in values) {
      if (status.wireName == value) return status;
    }
    return null;
  }

  /// Значение по wire-имени; неизвестное — [FormatException] (строгое чтение БД:
  /// испорченный статус не подменяется «pending»).
  static PlanUnitStatus fromWire(String value) {
    final PlanUnitStatus? status = tryParse(value);
    if (status == null) {
      throw FormatException('Неизвестный статус юнита плана: $value');
    }
    return status;
  }
}
