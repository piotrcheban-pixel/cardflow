import 'package:flutter/foundation.dart';

import 'package:tezo/domain/cards/card.dart';
import 'package:tezo/domain/cards/card_scheduling.dart';
import 'package:tezo/domain/review/review.dart';
import 'package:tezo/domain/review/review_queue.dart';
import 'package:tezo/domain/review/review_repository.dart';
import 'package:tezo/domain/scheduling/scheduler.dart';
import 'package:tezo/domain/study/study_fsrs_policy.dart';

/// Haptic-токен оценки по таблице SPEC A7.2.
enum ReviewHaptic {
  /// «Не знаю» — `heavyImpact`.
  heavy,

  /// «Сложно» / «Знаю» — `lightImpact`.
  light,

  /// «Легко» — `selectionClick`.
  selection,
}

/// Haptic для оценки (SPEC A7.2).
ReviewHaptic reviewHapticFor(Rating rating) => switch (rating) {
  Rating.again => ReviewHaptic.heavy,
  Rating.hard || Rating.good => ReviewHaptic.light,
  Rating.easy => ReviewHaptic.selection,
};

/// Элемент очереди: карточка и её актуальный снимок для планировщика.
class ReviewSessionItem {
  /// Создаёт элемент.
  const ReviewSessionItem({required this.card, required this.scheduling});

  /// Доменная карточка.
  final Card card;

  /// Снимок FSRS-состояния: на старте — из `fsrs_json`, после оценки — результат
  /// [Scheduler.review] без повторного расчёта.
  final SchedulingCard scheduling;
}

/// Фаза классической сессии (SM-007).
enum ReviewSessionPhase {
  /// Основной проход: доступные на старте новые и due-карточки.
  main,

  /// Обработка доступных повторов Learning/Relearning.
  repeats,

  /// Ожидание следующего шага Learning/Relearning (основной проход завершён).
  waiting,

  /// Все очереди исчерпаны.
  completed,
}

/// Состояние классической сессии (SPEC A6.4, A7.2, SM-007).
class ReviewSessionState {
  /// Создаёт состояние.
  const ReviewSessionState({
    required this.items,
    required this.index,
    required this.revealed,
    required this.busy,
    required this.undoCount,
    required this.phase,
    required this.now,
    this.preview,
    this.repeats = const <ReviewSessionItem>[],
    this.repeatSteps = 0,
    this.nextDueAt,
    this.current,
  });

  /// Очередь основного прохода (снимок на момент старта, порядок ADR-008).
  final List<ReviewSessionItem> items;

  /// Сколько карточек основного прохода оценено; `items.length` — проход
  /// завершён.
  final int index;

  /// Показан ли ответ текущей карточки.
  final bool revealed;

  /// Идёт запись в БД (кнопки/undo заблокированы).
  final bool busy;

  /// Сколько откатов доступно (стек undo).
  final int undoCount;

  /// Текущая фаза сессии.
  final ReviewSessionPhase phase;

  /// Показания часов на момент формирования состояния.
  final DateTime now;

  /// Прогноз интервалов текущей карточки над кнопками (SPEC A7.2).
  final Map<Rating, Duration>? preview;

  /// Ожидающие элементы Learning/Relearning в порядке предъявления.
  final List<ReviewSessionItem> repeats;

  /// Сколько повторов Learning/Relearning уже оценено в этой сессии.
  final int repeatSteps;

  /// Ближайший `due` ожидающих повторов; `null` — очередь пуста.
  final DateTime? nextDueAt;

  /// Активная карточка; `null` в ожидании и после завершения.
  final ReviewSessionItem? current;

  /// Всего карточек основного прохода.
  int get total => items.length;

  /// Сколько карточек основного прохода оценено.
  int get ratedCount => index;

  /// Основной проход выполнен полностью.
  bool get isMainPassComplete => index >= items.length;

  /// Ожидание следующего повтора.
  bool get isWaiting => phase == ReviewSessionPhase.waiting;

  /// Сессия завершена.
  bool get isCompleted => phase == ReviewSessionPhase.completed;

  /// Сколько ожидающих повторов Learning/Relearning осталось.
  int get pendingRepeatCount => repeats.length;

  /// Время до ближайшего повтора; `null` — ожидания нет. Никогда не
  /// отрицательное.
  Duration? get untilNextDue {
    final DateTime? due = nextDueAt;
    if (due == null) return null;
    final Duration remaining = due.difference(now);
    return remaining.isNegative ? Duration.zero : remaining;
  }
}

/// Движок классической сессии: основная очередь, повторы Learning/Relearning,
/// ожидание следующего шага, раскрытие ответа, оценки и undo.
///
/// Держит только состояние экрана; все записи — через [ReviewRepository]
/// (транзакционно, SPEC A5). Ошибки БД пробрасываются вызывающему коду:
/// экран показывает сообщение из ARB, карточка остаётся текущей.
///
/// **Основной проход** — [ReviewSessionState.items] в порядке ADR-008: каждая
/// карточка оценивается один раз и повторами не прерывается.
/// **Повторы** — карточка попадает в очередь, только если **результат**
/// [Scheduler.review] оставил её в `learning`/`relearning`; переход в `review`
/// окончательно удаляет ожидающий элемент. Для карточки всегда не более одного
/// элемента, снимок расписания — фактический результат Scheduler.
class ReviewSessionEngine extends ChangeNotifier {
  /// Создаёт движок поверх снимка карточек колоды.
  ///
  /// [seed] (P5, ADR-088) — seed перемешивания очереди новой сессии. Один и
  /// тот же seed на весь жизненный цикл движка: повторный `start()`/`refresh()`
  /// сохраняет порядок, а новая сессия получает новый seed от экрана.
  /// `null` — базовый порядок ADR-008 (тесты порядка и `prebuilt`-план).
  ReviewSessionEngine({
    required this.cards,
    required this.scheduler,
    required this.reviewRepository,
    required this.clock,
    this.mode = reviewModeClassic,
    this.prebuilt = false,
    this.newLimit,
    this.reviewLimit,
    this.seed,
  });

  /// Снимок карточек колоды на момент старта сессии.
  final List<Card> cards;

  /// Планировщик интервалов.
  final Scheduler scheduler;

  /// Порт записи повторений (транзакция на оценку).
  final ReviewRepository reviewRepository;

  /// Источник текущего времени (в тестах — управляемый).
  final DateTime Function() clock;

  /// Режим, записываемый в `review_logs.mode`.
  final String mode;

  /// `true` — [cards] уже отфильтрованы и упорядочены конструктором (A6.7,
  /// ADR-018) и не пересобираются [ReviewQueue]; `false` — очередь строится
  /// по ADR-008 (due/new). Флаг сохраняет **порядок и лимиты** плана, но не
  /// заменяет проверку FSRS-доступности и состояния карточки: `start()`
  /// одинаково отбрасывает карточки с будущим `due` (SM-001) и
  /// приостановленные (`suspended`, F-07) — план не является доказательством
  /// пригодности карточки.
  final bool prebuilt;

  /// Остаток дневного лимита новых карточек на момент старта сессии
  /// (A6.6, ADR-019 §8); `null` — без лимита, `0` — лимит дня исчерпан.
  final int? newLimit;

  /// Остаток дневного лимита повторных карточек; `null` — без лимита.
  final int? reviewLimit;

  /// Seed перемешивания очереди (P5); `null` — базовый порядок ADR-008.
  ///
  /// Для `prebuilt`-плана не используется: порядок задан конструктором
  /// (A6.7), и движок обязан его сохранить.
  final int? seed;

  static final DateTime _epoch = DateTime.fromMillisecondsSinceEpoch(
    0,
    isUtc: true,
  );

  ReviewSessionState _state = ReviewSessionState(
    items: const <ReviewSessionItem>[],
    index: 0,
    revealed: false,
    busy: false,
    undoCount: 0,
    phase: ReviewSessionPhase.completed,
    now: _epoch,
  );

  /// Основной проход: неизменяемый снимок очереди и позиция.
  List<ReviewSessionItem> _items = const <ReviewSessionItem>[];
  int _index = 0;

  /// Ожидающие повторы Learning/Relearning, отсортированные по предъявлению.
  List<_RepeatEntry> _repeats = const <_RepeatEntry>[];

  /// Монотонный номер добавления в очередь повторов (стабильный тай-брейк).
  int _nextSequence = 0;

  /// Сколько повторов Learning/Relearning оценено в сессии.
  int _repeatSteps = 0;

  final List<_UndoEntry> _undoStack = <_UndoEntry>[];
  bool _revealed = false;
  bool _busy = false;
  DateTime _shownAt = _epoch;

  /// Карточка, для которой [_shownAt] — момент фактического предъявления;
  /// `null` — предъявленной карточки нет (ожидание/завершение). Нужна, чтобы
  /// `refresh()` при уже показанной карточке не сдвигал отсчёт (F-06).
  ReviewSessionItem? _presented;
  bool _initialized = false;
  bool _disposed = false;

  /// Текущее состояние сессии.
  ReviewSessionState get state => _state;

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }

  /// Строит очередь и готовит первую карточку. Вызывается один раз экраном.
  void start() {
    if (_initialized) return;
    final DateTime now = clock().toUtc();
    // План конструктора (A6.7, ADR-018) приходит уже отфильтрованным и
    // упорядоченным: пересборка `ReviewQueue` отбросила бы порядок и лимиты.
    final List<Card> built = prebuilt
        ? List<Card>.unmodifiable(cards)
        : ReviewQueue.build(
            cards,
            now: now,
            newLimit: newLimit,
            reviewLimit: reviewLimit,
            shuffleSeed: seed,
          );
    // `prebuilt` — не доказательство FSRS-доступности (SM-001) и не
    // доказательство состояния карточки: очередь одинаково проверяется для
    // плана и для обычной сборки, до первого вызова Scheduler и до любой
    // записи. Классика обрабатывает только новые карточки и карточки с
    // наступившим сроком (`isDueForStudy`) и не берёт приостановленные
    // (`suspended`) и отложенные (`buriedUntil > now`) даже из плана — как
    // `FeedSessionEngine.start` (F-07/RM-08) и как `ReviewQueue.build`
    // (ADR-008; F-10, defense-in-depth RM-12). Конструктор и
    // `GlobalReviewPlanner` фильтруют сами, но движок не доверяет плану.
    final List<Card> queue = <Card>[
      for (final Card card in built)
        if (!card.suspended &&
            !_isBuried(card, now) &&
            isDueForStudy(card, now))
          card,
    ];
    _items = List<ReviewSessionItem>.unmodifiable(<ReviewSessionItem>[
      for (final Card card in queue)
        ReviewSessionItem(
          card: card,
          scheduling: CardSchedulingMapper.toSchedulingCard(card, now: now),
        ),
    ]);
    _index = 0;
    _repeats = const <_RepeatEntry>[];
    _nextSequence = 0;
    _repeatSteps = 0;
    _shownAt = now;
    _initialized = true;
    _emit();
  }

  /// Отложена ли карточка на момент [now] (`buriedUntil > now`).
  ///
  /// Граница та же, что в `ReviewQueue.build` и `SessionBuilder._matches`:
  /// момент, равный `buriedUntil`, уже доступен (`isAfter`, а не
  /// `isAtSameMoment`), поэтому движок и билдер не расходятся на границе.
  static bool _isBuried(Card card, DateTime now) {
    final DateTime? buried = card.buriedUntil;
    return buried != null && buried.isAfter(now);
  }

  /// Раскрывает ответ текущей карточки (тап/пробел).
  void reveal() {
    if (!_initialized || _busy || _state.current == null || _revealed) return;
    _revealed = true;
    _emit();
  }

  /// Оценивает текущую карточку и переходит к следующей.
  ///
  /// Возвращает `false`, если карточки нет, сессия завершена, идёт запись или
  /// ответ ещё не раскрыт. Гейт раскрытия — в движке, а не только в экране
  /// (F-08): новый вызывающий код не запишет FSRS-оценку по невидимому ответу.
  Future<bool> rate(Rating rating) async {
    if (!_initialized || _busy) return false;
    // Последняя линия защиты (F-08). Undo оставляет карточку раскрытой
    // (`_revealed = true`), поэтому повторная оценка после Undo проходит.
    if (!_revealed) return false;
    final ReviewSessionItem? item = _state.current;
    if (item == null) return false;
    final DateTime reviewedAt = clock().toUtc();
    // Инвариант очереди: недоступная карточка не доходит до Scheduler.
    // Проверка стоит до вычисления расписания и до записи review-лога (SM-001).
    assert(
      isDueForStudy(item.card, reviewedAt),
      'Classic не обрабатывает карточку с будущим due: ${item.card.id}',
    );
    final SchedulingCard outcome = scheduler
        .review(item.scheduling, rating, now: reviewedAt)
        .card;
    // Снимок «до оценки» — единственный источник точного Undo: очереди, фаза и
    // счётчики восстанавливаются побитово, без пересчёта расписания.
    final _Snapshot snapshot = _Snapshot(
      index: _index,
      repeats: List<_RepeatEntry>.of(_repeats),
      nextSequence: _nextSequence,
      repeatSteps: _repeatSteps,
      shownAt: _shownAt,
      presented: _presented,
    );
    final bool fromMain = _state.phase == ReviewSessionPhase.main;

    _busy = true;
    _emit();
    final ReviewUndo undo;
    try {
      undo = await reviewRepository.recordReview(
        cardId: item.card.id,
        rating: rating,
        reviewedAt: reviewedAt,
        outcome: outcome,
        mode: mode,
        elapsed: reviewedAt.difference(_shownAt),
      );
    } catch (_) {
      _busy = false;
      _emit();
      rethrow;
    }
    _undoStack.add(_UndoEntry(undo: undo, snapshot: snapshot));
    _applyOutcome(
      item: item,
      outcome: outcome,
      reviewedAt: reviewedAt,
      fromMain: fromMain,
    );
    _shownAt = clock().toUtc();
    _busy = false;
    _revealed = false;
    _emit();
    return true;
  }

  /// Применяет фактический результат Scheduler к очередям сессии.
  ///
  /// Решение о повторе принимается **только** по [outcome].`state`:
  /// `learning`/`relearning` — ожидающий элемент создаётся или обновляется,
  /// `review` — элемент карточки удаляется окончательно.
  void _applyOutcome({
    required ReviewSessionItem item,
    required SchedulingCard outcome,
    required DateTime reviewedAt,
    required bool fromMain,
  }) {
    final String cardId = item.card.id;
    if (fromMain) {
      _index += 1;
    } else {
      _repeats = <_RepeatEntry>[
        for (final _RepeatEntry entry in _repeats)
          if (entry.item.card.id != cardId) entry,
      ];
      _repeatSteps += 1;
    }
    // Актуальная карточка: state/due/fsrs_json — из результата Scheduler, без
    // повторного расчёта по старому снимку.
    final ReviewSessionItem updated = ReviewSessionItem(
      card: CardSchedulingMapper.applyOutcome(
        item.card,
        outcome,
        updatedAt: reviewedAt,
      ),
      scheduling: outcome,
    );
    final bool stillLearning =
        outcome.state == CardState.learning ||
        outcome.state == CardState.relearning;
    int? existingSequence;
    final List<_RepeatEntry> kept = <_RepeatEntry>[];
    for (final _RepeatEntry entry in _repeats) {
      if (entry.item.card.id == cardId) {
        existingSequence = entry.sequence;
      } else {
        kept.add(entry);
      }
    }
    if (stillLearning) {
      // Один ожидающий элемент на карточку: прежний удалён выше, порядок
      // добавления сохранён (стабильный тай-брейк при одинаковом due).
      kept.add(
        _RepeatEntry(
          item: updated,
          sequence: existingSequence ?? _nextSequence++,
        ),
      );
      kept.sort(_compareRepeats);
    }
    _repeats = List<_RepeatEntry>.unmodifiable(kept);
  }

  /// Откатывает последнюю оценку; `false` — откатывать нечего/идёт запись.
  Future<bool> undo() async {
    if (!_initialized || _busy || _undoStack.isEmpty) return false;
    _busy = true;
    _emit();
    final _UndoEntry entry;
    try {
      entry = _undoStack.last;
      // Сначала подтверждённая компенсация в БД; при ошибке состояние памяти
      // не меняется вовсе (атомарность §7.4).
      await reviewRepository.undoReview(entry.undo);
    } catch (_) {
      _busy = false;
      _emit();
      rethrow;
    }
    _undoStack.removeLast();
    _index = entry.snapshot.index;
    _repeats = List<_RepeatEntry>.unmodifiable(entry.snapshot.repeats);
    _nextSequence = entry.snapshot.nextSequence;
    _repeatSteps = entry.snapshot.repeatSteps;
    // Ответ уже был показан пользователю — карточка возвращается раскрытой
    // (поведение ADR-008, сохранено).
    _revealed = true;
    // Время показа восстанавливается из снимка: повторная оценка после Undo
    // снова считает elapsed от момента, когда карточка была показана.
    _shownAt = entry.snapshot.shownAt;
    _presented = entry.snapshot.presented;
    _busy = false;
    _emit();
    return true;
  }

  /// Перепроверяет актуальное время и состояние очередей.
  ///
  /// Вызывается таймером ожидания и возвращением приложения из фона. Не меняет
  /// расписание и не пишет в БД; при наступлении `due` делает доступную
  /// карточку текущей. Идемпотентен: повторный вызов не создаёт второго
  /// предъявления.
  void refresh() {
    if (!_initialized || _busy) return;
    _emit();
  }

  /// Сравнение ожидающих повторов: `due`, затем порядок добавления, затем id.
  static int _compareRepeats(_RepeatEntry a, _RepeatEntry b) {
    final int byDue = a.item.scheduling.due.compareTo(b.item.scheduling.due);
    if (byDue != 0) return byDue;
    final int bySequence = a.sequence.compareTo(b.sequence);
    if (bySequence != 0) return bySequence;
    return a.item.card.id.compareTo(b.item.card.id);
  }

  void _emit() {
    // Асинхронная запись может завершиться уже после закрытия экрана: не
    // дёргаем notifyListeners у освобождённого ChangeNotifier.
    if (_disposed) return;
    final DateTime now = clock().toUtc();
    final ReviewSessionItem? mainCurrent = _index < _items.length
        ? _items[_index]
        : null;
    final _RepeatEntry? available = mainCurrent == null
        ? _availableRepeat(now)
        : null;
    final ReviewSessionItem? current = mainCurrent ?? available?.item;
    if (current == null) {
      _presented = null;
    } else if (!identical(current, _presented)) {
      // Предъявление новой карточки — начало отсчёта `elapsed` («время от
      // показа карточки до оценки», ReviewRepository). Для повтора это момент,
      // когда истёк Learning/Relearning-шаг и карточка стала доступна, а не
      // предыдущая оценка (F-06). Повторный `refresh()` при уже показанной
      // карточке отсчёт не сдвигает.
      _presented = current;
      _shownAt = now;
    }
    final ReviewSessionPhase phase;
    if (mainCurrent != null) {
      phase = ReviewSessionPhase.main;
    } else if (available != null) {
      phase = ReviewSessionPhase.repeats;
    } else if (_repeats.isNotEmpty) {
      phase = ReviewSessionPhase.waiting;
    } else {
      phase = ReviewSessionPhase.completed;
    }
    _state = ReviewSessionState(
      items: _items,
      index: _index,
      revealed: _revealed,
      busy: _busy,
      undoCount: _undoStack.length,
      phase: phase,
      now: now,
      preview: current == null
          ? null
          : scheduler.previewIntervals(current.scheduling, now: now),
      repeats: List<ReviewSessionItem>.unmodifiable(<ReviewSessionItem>[
        for (final _RepeatEntry entry in _repeats) entry.item,
      ]),
      repeatSteps: _repeatSteps,
      nextDueAt: _repeats.isEmpty ? null : _repeats.first.item.scheduling.due,
      current: current,
    );
    notifyListeners();
  }

  /// Самый ранний ожидающий повтор, у которого срок уже наступил.
  ///
  /// Список отсортирован по `due`, поэтому достаточно первого элемента;
  /// `due == now` считается доступным.
  _RepeatEntry? _availableRepeat(DateTime now) {
    if (_repeats.isEmpty) return null;
    final _RepeatEntry first = _repeats.first;
    return first.item.scheduling.due.isAfter(now) ? null : first;
  }

  @override
  String toString() =>
      'ReviewSessionEngine(mode: $mode, cards: ${cards.length}, '
      'rated: $_index, phase: ${_state.phase.name}, '
      'pending: ${_repeats.length})';
}

/// Ожидающий повтор: элемент и номер добавления в очередь.
class _RepeatEntry {
  const _RepeatEntry({required this.item, required this.sequence});

  final ReviewSessionItem item;
  final int sequence;
}

/// Снимок состояния движка перед оценкой — точный Undo динамической очереди.
class _Snapshot {
  const _Snapshot({
    required this.index,
    required this.repeats,
    required this.nextSequence,
    required this.repeatSteps,
    required this.shownAt,
    required this.presented,
  });

  final int index;
  final List<_RepeatEntry> repeats;
  final int nextSequence;
  final int repeatSteps;
  final DateTime shownAt;
  final ReviewSessionItem? presented;
}

/// Стек Undo: токен БД и снимок очередей/фазы до оценки.
class _UndoEntry {
  const _UndoEntry({required this.undo, required this.snapshot});

  final ReviewUndo undo;
  final _Snapshot snapshot;
}
