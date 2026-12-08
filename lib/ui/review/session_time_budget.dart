/// Бюджет времени классической сессии: одна точка отсчёта срока.
///
/// Time Budget (SPEC A6.7, ADR-018 §5) — не «таймер на N минут», а
/// **абсолютный срок** от начала сессии: [deadline] = [startedAt] + [limit]
/// (ADR-082). Остаток считается от срока, поэтому его можно пересчитать в
/// любой момент, не полагаясь на то, срабатывал ли периодический таймер или
/// `Timer` вообще: так Undo из сводки завершения возвращает состояние сессии,
/// но не потраченное время.
///
/// Модель ничего не пишет в БД и не знает об оценках: время — производная
/// величина от часов экрана (`widget.clock`/`DateTime.now`), а не хранимое
/// состояние сессии.
class SessionTimeBudget {
  /// Начинает бюджет в [startedAt]; [limit] `null` — сессия без ограничения.
  SessionTimeBudget({required this.startedAt, this.limit})
    : assert(
        limit == null || limit >= Duration.zero,
        'Бюджет времени не бывает отрицательным',
      );

  /// Момент старта сессии (тот же отсчёт, что и в часах движка: UTC).
  final DateTime startedAt;

  /// Исходная длительность бюджета; `null` — Time Budget не задан.
  ///
  /// Значение неизменно на всю сессию: Undo и возврат из фона его не меняют.
  final Duration? limit;

  /// Бюджет задан (лимит минут в плане сессии).
  bool get isLimited => limit != null;

  /// Абсолютный срок бюджета; `null` — без ограничения.
  ///
  /// Не меняется при Undo, повторных оценках и возврате из фона: это и есть
  /// гарантия «Undo не создаёт новый временной бюджет».
  DateTime? get deadline {
    final Duration? limit = this.limit;
    return limit == null ? null : startedAt.add(limit);
  }

  /// Сколько времени осталось до срока на момент [now]; `null` — без лимита.
  ///
  /// Никогда не отрицательна. `now == deadline` — срок наступил (остаток
  /// `Duration.zero`), `now > deadline` — тоже. Если часы переведены назад
  /// раньше [startedAt], остаток ограничен исходным бюджетом: бюджет не растёт
  /// от изменения системных часов.
  Duration? remainingAt(DateTime now) {
    final Duration? limit = this.limit;
    final DateTime? deadline = this.deadline;
    if (limit == null || deadline == null) return null;
    final Duration remaining = deadline.difference(now);
    if (remaining.isNegative) return Duration.zero;
    return remaining > limit ? limit : remaining;
  }

  /// Срок бюджета уже наступил (или наступает ровно в [now]).
  ///
  /// Без лимита — `false`: сессия без Time Budget не завершается по времени.
  bool isExpiredAt(DateTime now) {
    final Duration? remaining = remainingAt(now);
    return remaining != null && remaining == Duration.zero;
  }

  /// Сколько прошло от начала сессии до [now]; отрицательное время — ноль.
  Duration elapsedAt(DateTime now) {
    final Duration elapsed = now.difference(startedAt);
    return elapsed.isNegative ? Duration.zero : elapsed;
  }

  @override
  String toString() =>
      'SessionTimeBudget(startedAt: $startedAt, '
      'limit: $limit, deadline: $deadline)';
}
