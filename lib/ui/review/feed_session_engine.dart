import 'dart:math';

import 'package:flutter/foundation.dart';

import 'package:tezo/domain/cards/card.dart';
import 'package:tezo/domain/feed/shuffle_bag.dart';
import 'package:tezo/domain/session/session_plan.dart';

/// Одно посещение карточки в ленте.
///
/// Посещение — это позиция в бесконечной последовательности, а не карточка:
/// одна и та же карточка встречается в каждом цикле новым посещением со своим
/// состоянием раскрытия (SM-009, ADR-080).
class FeedVisit {
  /// Создаёт посещение.
  const FeedVisit({
    required this.index,
    required this.card,
    required this.cycleNumber,
    required this.position,
    required this.revealed,
  });

  /// Стабильный индекс посещения в последовательности (0-based).
  ///
  /// Он же — идентичность посещения: разные встречи одной карточки имеют
  /// разные индексы, повторное обращение к тому же индексу — тот же визит.
  final int index;

  /// Доменная карточка.
  final Card card;

  /// Номер цикла, 1-based.
  final int cycleNumber;

  /// Позиция внутри цикла, 1-based.
  final int position;

  /// Показан ли ответ именно у этого посещения.
  final bool revealed;

  /// Идентичность посещения для ключей виджетов/состояния.
  String get id => 'visit-$index';

  /// Копия с изменённым состоянием раскрытия.
  FeedVisit copyWith({bool? revealed}) => FeedVisit(
    index: index,
    card: card,
    cycleNumber: cycleNumber,
    position: position,
    revealed: revealed ?? this.revealed,
  );
}

/// Состояние ленты для UI-слоя (ADR-044, ADR-080).
class FeedSessionState {
  /// Создаёт состояние.
  const FeedSessionState({
    required this.index,
    required this.poolSize,
    this.visit,
  });

  /// Индекс текущего посещения.
  final int index;

  /// Размер фиксированного пула (не число посещений).
  final int poolSize;

  /// Текущее посещение; `null` — лента пуста.
  final FeedVisit? visit;

  /// Текущее посещение; `null` — лента пуста.
  FeedVisit? get current => visit;

  /// Пул пуст — отдельное пустое состояние.
  bool get isEmpty => poolSize == 0;

  /// Номер текущего цикла, 1-based (0 — пустая лента).
  int get cycleNumber => visit?.cycleNumber ?? 0;

  /// Позиция внутри цикла, 1-based (0 — пустая лента).
  int get positionInCycle => visit?.position ?? 0;

  /// Следующее посещение существует всегда, пока пул не пуст: лента
  /// бесконечна и не имеет конечной страницы.
  bool get canGoNext => poolSize > 0;

  /// Есть ли предыдущее посещение (граница последовательности).
  bool get canGoPrevious => index > 0;
}

/// Движок ленты свободного просмотра (ADR-044, ADR-080).
///
/// Отличия от классической сессии и от прежней «Ленты» ADR-016:
///
/// * **не пишет в FSRS и `review_logs`**: нет ни `ReviewRepository`, ни
///   планировщика, ни режима `feed` в журнале; свайп/листание не могут
///   изменить `due`, `fsrs_json` или историю повторений;
/// * **не оценивает карточки**: нет `Rating`, нет undo, нет авто-продвижения;
/// * **бесконечная лента**: фиксированный пул бесконечно проходит циклами
///   [ShuffleBag]; каждый цикл — новая перестановка всего пула, на границе
///   циклов карточка не повторяется (пул > 1);
/// * **состояние раскрытия принадлежит посещению**, поэтому новая встреча той
///   же карточки начинается закрытой, а возврат назад восстанавливает состояние
///   конкретного визита;
/// * в очередь входят **все** карточки, кроме приостановленных (`suspended`),
///   без ограничения по `due` и дневным лимитам.
class FeedSessionEngine extends ChangeNotifier {
  /// Создаёт движок поверх снимка карточек колоды.
  ///
  /// [prebuilt] — [cards] уже отобраны конструктором (пул плана); движок не
  /// пересобирает порядок, но исключает приостановленные карточки на старте.
  /// [seed] фиксирует циклы (тесты); `null` — случайный seed сессии.
  /// [warmupCardIds] действуют только в первом цикле, [interleave] включает
  /// round-robin по колодам в каждом цикле.
  FeedSessionEngine({
    required this.cards,
    this.prebuilt = false,
    int? seed,
    this.warmupCardIds = const <String>[],
    this.interleave = false,
  }) : _seed = seed ?? Random().nextInt(1 << 31);

  /// Движок по плану конструктора (ADR-018, ADR-080).
  factory FeedSessionEngine.fromPlan(SessionPlan plan) => FeedSessionEngine(
    cards: plan.cards,
    prebuilt: true,
    seed: plan.feedSeed,
    warmupCardIds: plan.feedWarmupIds,
    interleave: plan.feedInterleave,
  );

  /// Снимок карточек колоды на момент открытия ленты.
  final List<Card> cards;

  /// `true` — [cards] уже отобраны конструктором (ADR-018).
  final bool prebuilt;

  /// Карточки разминки: открывают только первый цикл (ADR-080).
  final List<String> warmupCardIds;

  /// Чередовать колоды в каждом цикле (interleave, ADR-080).
  final bool interleave;

  final int _seed;

  ShuffleBag? _bag;
  int _index = 0;
  bool _initialized = false;
  bool _disposed = false;

  /// Раскрытые посещения: только идентификаторы, без копий карточек.
  final Set<int> _revealed = <int>{};

  /// Текущее состояние ленты.
  FeedSessionState get state {
    final ShuffleBag? bag = _bag;
    final int poolSize = bag?.poolSize ?? 0;
    return FeedSessionState(
      index: _index,
      poolSize: poolSize,
      visit: bag == null || bag.isEmpty ? null : _visitAt(bag, _index),
    );
  }

  /// Строит пул и последовательность. Вызывается экраном один раз.
  void start() {
    if (_initialized) return;
    final List<Card> source = prebuilt
        ? List<Card>.unmodifiable(<Card>[
            for (final Card card in cards)
              if (!card.suspended) card,
          ])
        : buildBrowseQueue(cards);
    _bag = ShuffleBag(
      pool: source,
      seed: _seed,
      warmupCardIds: warmupCardIds,
      interleave: interleave,
    );
    _index = 0;
    _revealed.clear();
    _initialized = true;
    notifyListeners();
  }

  /// Очередь свободного просмотра: все карточки, кроме приостановленных.
  ///
  /// Порядок — `createdAt` ASC, тай-брек `id` ASC: стабильный снимок пула без
  /// перемешивания (циклы перемешивает [ShuffleBag]). Просмотр не зависит от
  /// `due`: карточка, которую по FSRS учить рано, остаётся доступной.
  static List<Card> buildBrowseQueue(List<Card> source) {
    final List<Card> eligible =
        <Card>[
          for (final Card card in source)
            if (!card.suspended) card,
        ]..sort((Card a, Card b) {
          final int byCreated = a.createdAt.compareTo(b.createdAt);
          return byCreated != 0 ? byCreated : a.id.compareTo(b.id);
        });
    return List<Card>.unmodifiable(eligible);
  }

  /// Посещение [index]; `null` — лента пуста или ещё не запущена.
  ///
  /// Генерация цикла ленивая: `PageView.builder` может запрашивать соседние
  /// страницы в любом порядке — последовательность от этого не меняется.
  FeedVisit? visitAt(int index) {
    final ShuffleBag? bag = _bag;
    if (bag == null || bag.isEmpty || index < 0) return null;
    return _visitAt(bag, index);
  }

  /// Переходит на посещение [index] (без записи и без оценки).
  ///
  /// Повторный вызов на тот же индекс ничего не делает (нет лишних rebuild);
  /// верхней границы нет — лента бесконечна.
  void visit(int index) {
    final ShuffleBag? bag = _bag;
    if (bag == null || bag.isEmpty || index < 0 || index == _index) return;
    _index = index;
    notifyListeners();
  }

  /// Раскрывает/скрывает ответ текущего посещения.
  void toggleReveal() => toggleRevealAt(_index);

  /// Раскрывает/скрывает ответ посещения [index].
  ///
  /// Индекс — из видимой страницы: во время анимации PageView может показать
  /// соседнюю карточку раньше, чем `onPageChanged` обновит текущий индекс, и
  /// тап обязан попадать в ту карточку, которую видит пользователь. Состояние
  /// хранится по идентичности посещения, а не карточки.
  void toggleRevealAt(int index) {
    final ShuffleBag? bag = _bag;
    if (bag == null || bag.isEmpty || index < 0) return;
    if (!_revealed.remove(index)) _revealed.add(index);
    notifyListeners();
  }

  /// Раскрыт ли ответ посещения [index].
  bool revealedAt(int index) => _revealed.contains(index);

  /// Закрывает ответ текущего посещения (если он был открыт).
  void hideAnswer() {
    final ShuffleBag? bag = _bag;
    if (bag == null || bag.isEmpty || !_revealed.contains(_index)) return;
    _revealed.remove(_index);
    notifyListeners();
  }

  FeedVisit _visitAt(ShuffleBag bag, int index) {
    return FeedVisit(
      index: index,
      card: bag.cardAt(index),
      cycleNumber: bag.cycleOf(index) + 1,
      position: bag.positionOf(index) + 1,
      revealed: _revealed.contains(index),
    );
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }

  @override
  void notifyListeners() {
    // Асинхронных записей в ленте нет, но экран может быть закрыт во время
    // кадра — защита от `notifyListeners` после dispose остаётся дешёвой.
    if (_disposed) return;
    super.notifyListeners();
  }

  @override
  String toString() =>
      'FeedSessionEngine(cards: ${cards.length}, '
      'pool: ${_bag?.poolSize ?? 0}, index: $_index, '
      'revealed: ${_revealed.length})';
}
