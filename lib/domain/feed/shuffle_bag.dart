/// Shuffle Bag бесконечной ленты (SM-008, ADR-080).
///
/// Лента — бесконечная последовательность независимых посещений карточек
/// фиксированного пула. Каждый цикл — новая перестановка всего пула: каждая
/// карточка встречается ровно один раз за цикл, внутри цикла нет повторов, а
/// на границе двух циклов нет одной и той же карточки подряд (если в пуле
/// больше одной карточки).
///
/// Генерация ленивая: цикл создаётся только тогда, когда запрошено посещение
/// из него. Уже созданный цикл хранится как список индексов пула, поэтому
/// повторный запрос возвращает тот же порядок, а память не дублирует [Card].
/// Доменный слой без Flutter и БД.
library;

import 'dart:math';

import 'package:tezo/domain/cards/card.dart';

/// Пул ленты и его ленивые циклы-перестановки.
///
/// Последовательность посещений адресуется одним целым индексом:
/// `цикл = index ~/ poolSize`, `позиция в цикле = index % poolSize`.
/// Такой индекс — стабильная идентичность посещения в рамках сессии: одна и
/// та же карточка в разных циклах получает разные индексы.
class ShuffleBag {
  /// Создаёт bag поверх фиксированного [pool].
  ///
  /// [seed] делает последовательность детерминированной (тесты и
  /// воспроизводимость). [warmupCardIds] — карточки, которые должны открывать
  /// **первый** цикл (разминка конструктора); остальные циклы их не выделяют.
  /// [interleave] включает round-robin по колодам в каждом цикле: карточки
  /// внутри колоды перемешиваются, затем колоды чередуются.
  ShuffleBag({
    required List<Card> pool,
    int seed = 0,
    List<String> warmupCardIds = const <String>[],
    this.interleave = false,
  }) : _pool = List<Card>.unmodifiable(pool),
       _random = Random(seed),
       _warmupIndices = _resolveWarmup(pool, warmupCardIds),
       _deckGroups = _groupByDeck(pool);

  /// Единственный цикл пула из одной карточки; хранить его незачем.
  static const List<int> _singleCycle = <int>[0];

  final List<Card> _pool;
  final Random _random;

  /// Чередовать колоды в каждом цикле (round-robin).
  final bool interleave;

  final List<int> _warmupIndices;
  final List<List<int>> _deckGroups;

  /// Созданные циклы: индексы пула в порядке показа.
  final List<List<int>> _cycles = <List<int>>[];

  /// Фиксированный пул сессии.
  List<Card> get pool => _pool;

  /// Размер пула (не число посещений).
  int get poolSize => _pool.length;

  /// Пустой пул — отдельное состояние; посещений нет.
  bool get isEmpty => _pool.isEmpty;

  /// Сколько циклов уже сгенерировано (для проверки ленивости).
  int get generatedCycles => _cycles.length;

  /// Карточка посещения [visitIndex].
  ///
  /// Отрицательный индекс и пустой пул — ошибка вызывающего кода: пустое
  /// состояние обрабатывается движком до любого обращения.
  Card cardAt(int visitIndex) {
    if (visitIndex < 0) {
      throw RangeError.index(visitIndex, this, 'visitIndex');
    }
    if (isEmpty) {
      throw StateError('Пустой пул ленты не имеет посещений');
    }
    if (_pool.length == 1) return _pool.first;
    final List<int> order = _cycleOrder(visitIndex ~/ _pool.length);
    return _pool[order[visitIndex % _pool.length]];
  }

  /// Номер цикла посещения [visitIndex] (0-based).
  int cycleOf(int visitIndex) {
    if (visitIndex < 0) {
      throw RangeError.index(visitIndex, this, 'visitIndex');
    }
    if (isEmpty) {
      throw StateError('Пустой пул ленты не имеет посещений');
    }
    return visitIndex ~/ _pool.length;
  }

  /// Позиция внутри цикла для посещения [visitIndex] (0-based).
  int positionOf(int visitIndex) {
    if (visitIndex < 0) {
      throw RangeError.index(visitIndex, this, 'visitIndex');
    }
    if (isEmpty) {
      throw StateError('Пустой пул ленты не имеет посещений');
    }
    return visitIndex % _pool.length;
  }

  /// Порядок цикла [cycleIndex]; генерирует его лениво.
  List<Card> cycleOrder(int cycleIndex) {
    if (cycleIndex < 0) {
      throw RangeError.index(cycleIndex, this, 'cycleIndex');
    }
    if (isEmpty) {
      throw StateError('Пустой пул ленты не имеет циклов');
    }
    if (_pool.length == 1) return _pool;
    return List<Card>.unmodifiable(<Card>[
      for (final int index in _cycleOrder(cycleIndex)) _pool[index],
    ]);
  }

  List<int> _cycleOrder(int cycleIndex) {
    if (_pool.length <= 1) return _singleCycle;
    while (_cycles.length <= cycleIndex) {
      _cycles.add(_generateCycle(_cycles.length));
    }
    return _cycles[cycleIndex];
  }

  /// Новый цикл: перестановка пула с учётом interleave, разминки и границы.
  List<int> _generateCycle(int cycleIndex) {
    List<int> order = interleave && _deckGroups.length > 1
        ? _roundRobinByDeck()
        : _shuffledAll();

    // Разминка — только префикс первого цикла: пул не меняется, дубликатов
    // нет, warm-up карточки остаются в цикле ровно один раз.
    if (cycleIndex == 0 && _warmupIndices.isNotEmpty) {
      order = _withWarmupPrefix(order);
    }

    if (cycleIndex > 0 && _pool.length > 1) {
      final String previousLastId = _pool[_cycles[cycleIndex - 1].last].id;
      _avoidSameBoundary(order, previousLastId);
      // Новый цикл — действительно новый порядок, если пул это позволяет.
      // Для пула из двух карточек порядок чередования уже задан границей.
      if (_pool.length >= 3 && _sameOrder(order, _cycles[cycleIndex - 1])) {
        order = <int>[...order.skip(1), order.first];
        _avoidSameBoundary(order, previousLastId);
      }
    }
    return order;
  }

  /// Перестановка всех карточек пула (Fisher–Yates, детерминировано seed-ом).
  List<int> _shuffledAll() {
    final List<int> order = List<int>.generate(
      _pool.length,
      (int index) => index,
    );
    _shuffle(order);
    return order;
  }

  /// Round-robin по колодам: внутри колоды — перемешивание, между колодами —
  /// чередование; закончившаяся колода просто выбывает.
  List<int> _roundRobinByDeck() {
    final List<List<int>> queues = <List<int>>[];
    for (final List<int> group in _deckGroups) {
      final List<int> queue = List<int>.of(group);
      _shuffle(queue);
      queues.add(queue);
    }
    final List<int> order = <int>[];
    for (int round = 0; ; round++) {
      bool added = false;
      for (final List<int> queue in queues) {
        if (round < queue.length) {
          order.add(queue[round]);
          added = true;
        }
      }
      if (!added) break;
    }
    return order;
  }

  void _shuffle(List<int> order) {
    for (int index = order.length - 1; index > 0; index--) {
      final int swap = _random.nextInt(index + 1);
      final int value = order[index];
      order[index] = order[swap];
      order[swap] = value;
    }
  }

  /// Разминка переносится в начало с сохранением её собственного порядка;
  /// относительный порядок остальных карточек не меняется.
  List<int> _withWarmupPrefix(List<int> order) {
    final Set<int> warm = _warmupIndices.toSet();
    return <int>[
      ..._warmupIndices,
      for (final int index in order)
        if (!warm.contains(index)) index,
    ];
  }

  /// На границе циклов первая карточка не может совпасть с последней
  /// карточкой предыдущего цикла. Меняем её с другой карточкой той же колоды —
  /// тогда round-robin (interleave) сохраняет чередование; если в колоде одна
  /// карточка, берём первую отличную (граница важнее узора колод).
  void _avoidSameBoundary(List<int> order, String previousLastId) {
    if (order.isEmpty || _pool[order.first].id != previousLastId) return;
    final String firstDeck = _pool[order.first].deckId;
    int? fallback;
    for (int index = 1; index < order.length; index++) {
      final Card candidate = _pool[order[index]];
      if (candidate.id == previousLastId) continue;
      if (candidate.deckId == firstDeck) {
        _swap(order, index);
        return;
      }
      fallback ??= index;
    }
    if (fallback != null) _swap(order, fallback);
  }

  void _swap(List<int> order, int index) {
    final int value = order[0];
    order[0] = order[index];
    order[index] = value;
  }

  static bool _sameOrder(List<int> a, List<int> b) {
    if (a.length != b.length) return false;
    for (int index = 0; index < a.length; index++) {
      if (a[index] != b[index]) return false;
    }
    return true;
  }

  static List<int> _resolveWarmup(List<Card> pool, List<String> warmupCardIds) {
    if (warmupCardIds.isEmpty || pool.isEmpty) return const <int>[];
    final Map<String, int> indexById = <String, int>{};
    for (int index = 0; index < pool.length; index++) {
      indexById.putIfAbsent(pool[index].id, () => index);
    }
    final Set<int> seen = <int>{};
    final List<int> result = <int>[];
    for (final String id in warmupCardIds) {
      final int? index = indexById[id];
      if (index != null && seen.add(index)) result.add(index);
    }
    return List<int>.unmodifiable(result);
  }

  /// Группы индексов по колодам в порядке первого появления в пуле.
  static List<List<int>> _groupByDeck(List<Card> pool) {
    final Map<String, List<int>> byDeck = <String, List<int>>{};
    for (int index = 0; index < pool.length; index++) {
      byDeck.putIfAbsent(pool[index].deckId, () => <int>[]).add(index);
    }
    return <List<int>>[...byDeck.values];
  }

  @override
  String toString() =>
      'ShuffleBag(pool: $poolSize, generated: $generatedCycles, '
      'interleave: $interleave, warmup: ${_warmupIndices.length})';
}
