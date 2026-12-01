/// Виртуальные часы для тестов пауз (P7.2, `Retry-After`).
///
/// Подменяют реальное ожидание: [delay] записывает паузу и сдвигает [now].
/// Глобального времени не вводят — в `GenerationHttpClient` единственная
/// временная точка это инжектируемый `delay`, в `RetryPolicy` — `jitter`,
/// в `parseRetryAfter` — `now`; `fake_async` не нужен (ADR-068 §7, вопрос 6).
library;

/// Часы с записываемыми паузами.
final class FakeClock {
  /// Создаёт часы; [start] — начальный момент (по умолчанию фиксированный).
  FakeClock([DateTime? start]) : _now = start ?? DateTime.utc(2026, 12, 1, 9);

  DateTime _now;

  /// Текущее виртуальное время.
  DateTime get now => _now;

  /// Записанные паузы в порядке запроса.
  final List<Duration> waits = <Duration>[];

  /// Суммарно прошедшее виртуальное время.
  Duration get elapsed {
    var total = Duration.zero;
    for (final Duration wait in waits) {
      total += wait;
    }
    return total;
  }

  /// Инжектируется как `GenerationHttpClient.delay`.
  Future<void> delay(Duration duration) async {
    waits.add(duration);
    _now = _now.add(duration);
  }
}
