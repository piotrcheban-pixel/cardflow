// Тестовые часы игры «Подбор пар»: время двигается явно.
//
// `tester.pump(Duration)` двигает `Timer`, но не настенный `Stopwatch`,
// поэтому секунды в тестах не ожидаются: тест сам решает, сколько реального
// времени прошло (включая «возврат из фона», когда тики отсутствовали).
library;

/// Управляемые часы для экранов с внедряемым `Stopwatch`.
class FakeStopwatch extends Stopwatch {
  Duration _elapsed = Duration.zero;
  bool _running = false;

  /// Добавляет [value] к прошедшему времени, если часы идут.
  void advance(Duration value) {
    if (_running) _elapsed += value;
  }

  @override
  Duration get elapsed => _elapsed;

  @override
  int get elapsedMilliseconds => _elapsed.inMilliseconds;

  @override
  void start() {
    _running = true;
  }

  @override
  void stop() {
    _running = false;
  }

  @override
  void reset() {
    _elapsed = Duration.zero;
  }

  @override
  bool get isRunning => _running;
}
