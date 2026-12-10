/// Перемешивание порядка карточек для **новой** сессии (P5).
///
/// Правило продукта: каждый новый запуск Classic, Feed, Тест, Ввод,
/// Верно-Неверно, Пары и Тренировка показывает карточки в новом случайном
/// порядке; продолжение уже начатой сессии порядок не меняет.
///
/// Как это устроено:
/// - порядок формируют чистые сборщики очередей (`ReviewQueue`,
///   `buildStudyQueue`, `PracticeQueue`) — перемешивание применяется **после**
///   фильтрации eligibility (FSRS, `suspended`, `buried`), поэтому ни одно
///   правило доступа не нарушается;
/// - seed приходит снаружи ([SessionSeedSource]): в production — случайный на
///   каждую новую сессию, в тестах — фиксированный, чтобы проверять конкретную
///   перестановку;
/// - `null` означает «не перемешивать»: так ведут себя вызовы, которым нужен
///   только факт наличия очереди (счётчики, проверки пустоты), и старые тесты,
///   фиксирующие базовый порядок ADR-008.
library;

import 'dart:math' as math;

/// Источник seed-ов перемешивания.
///
/// `null` — «не перемешивать» (диагностические вызовы и тесты базового
/// порядка). Интерфейс отдельный, чтобы production-случайность не протекала в
/// тесты, а тестовая детерминированность — в production.
abstract interface class SessionSeedSource {
  /// Seed для одной новой сессии.
  int? nextSeed();
}

/// Production-источник: новый случайный seed на каждую сессию.
///
/// Счётчик-соль гарантирует, что два подряд запуска не получат одно и то же
/// значение даже при совпадении случайных чисел.
final class RandomSessionSeedSource implements SessionSeedSource {
  /// Создаёт источник; [random] инжектируется тестами.
  RandomSessionSeedSource([math.Random? random])
    : _random = random ?? math.Random();

  final math.Random _random;
  int _counter = 0;

  @override
  int? nextSeed() {
    final int salt = (_counter++ * 0x9E3779B1) & 0x7FFFFFFF;
    return _random.nextInt(1 << 31) ^ salt;
  }
}

/// Тестовый источник: выдаёт заданные seed-ы по порядку.
///
/// Когда список исчерпан, повторяется **последний** элемент: тест, которому
/// важен только первый seed, не падает от лишнего вызова.
final class FixedSessionSeedSource implements SessionSeedSource {
  /// Создаёт источник из последовательности seed-ов.
  FixedSessionSeedSource(List<int?> seeds)
    : assert(seeds.isNotEmpty, 'нужен хотя бы один seed'),
      _seeds = List<int?>.unmodifiable(seeds);

  final List<int?> _seeds;
  int _index = 0;

  /// Сколько раз запрашивали seed.
  int get calls => _index;

  @override
  int? nextSeed() {
    final int? value = _seeds[math.min(_index, _seeds.length - 1)];
    _index++;
    return value;
  }
}

/// Fisher–Yates с `Random(seed)`: возвращает новый список.
///
/// Тот же алгоритм, что в `SessionBuilder`, — единая точка, чтобы порядок
/// сессии не зависел от того, какой сборщик её создал.
List<T> shuffleForSession<T>(List<T> items, int seed) {
  if (items.length < 2) return List<T>.unmodifiable(items);
  final List<T> result = List<T>.of(items);
  final math.Random random = math.Random(seed);
  for (int index = result.length - 1; index > 0; index--) {
    final int swapWith = random.nextInt(index + 1);
    final T current = result[index];
    result[index] = result[swapWith];
    result[swapWith] = current;
  }
  return List<T>.unmodifiable(result);
}

/// Перемешивает, только если [seed] задан; иначе возвращает исходный порядок.
List<T> shuffledBySeed<T>(List<T> items, int? seed) =>
    seed == null ? List<T>.unmodifiable(items) : shuffleForSession(items, seed);
