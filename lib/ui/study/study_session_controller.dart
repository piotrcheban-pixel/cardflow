/// Общий контроллер новых режимов изучения (итерация 7.15).
///
/// Очередь, прогресс, итоги и политика FSRS — в одном месте, чтобы «Тест»,
/// «Ввод ответа» и «Верно/Неверно» (7.16) не дублировали логику:
/// - первоначальное прохождение: карточка, которую пора повторять (due или
///   новая), оценивается через FSRS (`Scheduler` + `ReviewRepository`);
/// - карточка с `due` в будущем в первоначальном прохождении работает как
///   тренировка (`PracticeRepository`: только `review_logs`, без
///   `cards.state`/`fsrs_json`/`due`);
/// - повтор ошибочных карточек (`repeatMistakes`) — всегда тренировка: фаза
///   `StudySessionPhase.retry` запрещает `Scheduler` и FSRS-запись, поэтому
///   расписание и дневной лимит не расходуются второй раз (SM-002);
/// - результаты фаз раздельны: `initialResult` не пересчитывается Retry
///   (SM-005), `wrongCards` выводится из ответов активного прохода (SM-004);
/// - в журнал пишется `mode` режима (7.15); для Retry — `practice` (ADR-025);
/// - режим без журнала (`StudyMode.writesReviewLog = false` — лента/пары)
///   не пишет ничего: прогресс остаётся в памяти сессии (ADR-044, SM-011).
library;

import 'package:flutter/foundation.dart';

import 'package:tezo/domain/cards/card.dart';
import 'package:tezo/domain/cards/card_scheduling.dart';
import 'package:tezo/domain/review/practice_repository.dart';
import 'package:tezo/domain/review/review.dart';
import 'package:tezo/domain/review/review_repository.dart';
import 'package:tezo/domain/scheduling/scheduler.dart';
import 'package:tezo/domain/study/study_fsrs_policy.dart';
import 'package:tezo/domain/study/study_mode.dart';
import 'package:tezo/domain/study/study_queue.dart';

/// Элемент очереди режима: карточка и её снимок FSRS на момент старта.
class StudySessionItem {
  /// Создаёт элемент.
  const StudySessionItem({
    required this.card,
    required this.scheduling,
    required this.writesFsrs,
  });

  /// Карточка.
  final Card card;

  /// Снимок FSRS-состояния на старт сессии.
  final SchedulingCard scheduling;

  /// Писать ли оценку в FSRS. Фиксируется при создании прохода: в Retry
  /// всегда `false` и не пересчитывается по `due` (SM-002).
  final bool writesFsrs;
}

/// Фаза прохождения сессии.
///
/// Первоначальное прохождение подчиняется политике FSRS (`StudyFsrsPolicy`):
/// новая/due-карточка оценивается `Scheduler` + `ReviewRepository`. Повтор
/// ошибочных карточек — тренировка: Scheduler не вызывается, запись идёт только
/// через `PracticeRepository` (SM-002).
enum StudySessionPhase {
  /// Первоначальное прохождение очереди.
  initial,

  /// Повтор ошибочных карточек первоначального прохождения.
  retry,
}

/// Итог одного прохода: первоначального или повтора ошибок.
///
/// Результаты фаз не смешиваются: точность Retry не пересчитывает точность
/// первого прохождения (SM-005).
class StudySessionResult {
  /// Создаёт итог прохода.
  const StudySessionResult({
    required this.phase,
    required this.total,
    required this.answeredCount,
    required this.correctCount,
    required this.wrongCount,
    required this.wrongCards,
  });

  /// Пустой итог (сессия ещё не начата).
  static const StudySessionResult empty = StudySessionResult(
    phase: StudySessionPhase.initial,
    total: 0,
    answeredCount: 0,
    correctCount: 0,
    wrongCount: 0,
    wrongCards: <Card>[],
  );

  /// Фаза, итог которой посчитан.
  final StudySessionPhase phase;

  /// Сколько карточек было в проходе.
  final int total;

  /// Сколько карточек пройдено.
  final int answeredCount;

  /// Верных ответов.
  final int correctCount;

  /// Неверных ответов.
  final int wrongCount;

  /// Ошибочные карточки прохода (в порядке ответов, без дублей).
  final List<Card> wrongCards;

  /// Проход завершён, когда отвечены все карточки.
  bool get isCompleted => answeredCount >= total;

  /// Точность в процентах (0 — нет ответов).
  int get accuracy =>
      answeredCount == 0 ? 0 : (correctCount * 100 / answeredCount).round();
}

/// Состояние сессии нового режима.
class StudySessionState {
  /// Создаёт состояние.
  const StudySessionState({
    required this.items,
    required this.index,
    required this.busy,
    required this.undoCount,
    required this.correctCount,
    required this.wrongCount,
    this.undoPhase,
  });

  /// Очередь.
  final List<StudySessionItem> items;

  /// Индекс текущей карточки; `items.length` — завершено.
  final int index;

  /// Идёт запись в БД.
  final bool busy;

  /// Сколько откатов доступно.
  final int undoCount;

  /// Верных ответов в активном проходе (без откатанных).
  final int correctCount;

  /// Неверных ответов в активном проходе.
  final int wrongCount;

  /// Фаза записи, которую отменит следующий Undo; `null` — истории нет.
  ///
  /// RM-05: типизированная информация о целевой записи отмены. Позволяет UI
  /// заранее назвать проход, к которому относится действие, не выводя фазу из
  /// позиционных индексов в виджете.
  final StudySessionPhase? undoPhase;

  /// Всего карточек.
  int get total => items.length;

  /// Сколько карточек пройдено.
  int get answeredCount => correctCount + wrongCount;

  /// Сессия завершена.
  bool get isCompleted => index >= items.length;

  /// Текущая карточка; `null` после завершения.
  StudySessionItem? get current => isCompleted ? null : items[index];

  /// Точность в процентах (0 — нет ответов).
  int get accuracy =>
      answeredCount == 0 ? 0 : (correctCount * 100 / answeredCount).round();
}

/// Контроллер очереди/оценок нового режима.
class StudySessionController extends ChangeNotifier {
  /// Создаёт контроллер.
  ///
  /// [seed] (P5, ADR-088) — seed перемешивания очереди новой сессии; экран
  /// берёт его из `sessionSeedSourceProvider`. `null` — базовый порядок
  /// (тесты порядка и диагностические вызовы).
  StudySessionController({
    required this.cards,
    required this.mode,
    required this.scheduler,
    required this.reviewRepository,
    required this.practiceRepository,
    required this.clock,
    this.seed,
  }) : assert(mode != StudyMode.constructor, 'Конструктор — не сессия');

  /// Снимок карточек колоды на момент старта.
  final List<Card> cards;

  /// Режим (пишется в `review_logs.mode` первоначального прохождения).
  final StudyMode mode;

  /// Планировщик FSRS.
  final Scheduler scheduler;

  /// Порт записей FSRS (только первоначальное прохождение).
  final ReviewRepository reviewRepository;

  /// Порт записей тренировки (future-due и все попытки Retry).
  final PracticeRepository practiceRepository;

  /// Источник времени (в тестах — управляемый).
  final DateTime Function() clock;

  /// Seed перемешивания очереди (P5); `null` — базовый порядок.
  final int? seed;

  StudySessionState _state = const StudySessionState(
    items: <StudySessionItem>[],
    index: 0,
    busy: false,
    undoCount: 0,
    correctCount: 0,
    wrongCount: 0,
  );

  /// Проходы в порядке создания: первый — первоначальный, далее — Retry.
  final List<_StudyRound> _rounds = <_StudyRound>[];
  int _roundIndex = 0;
  final List<_UndoEntry> _undoStack = <_UndoEntry>[];
  DateTime _shownAt = DateTime.fromMillisecondsSinceEpoch(0, isUtc: true);
  bool _initialized = false;
  bool _disposed = false;

  /// Текущее состояние.
  StudySessionState get state => _state;

  /// Фаза активного прохода.
  StudySessionPhase get phase =>
      _rounds.isEmpty ? StudySessionPhase.initial : _active.phase;

  /// Итог первоначального прохождения; Retry его не меняет (SM-005).
  StudySessionResult get initialResult =>
      _rounds.isEmpty ? StudySessionResult.empty : _rounds.first.result;

  /// Итог активного повтора ошибок; `null` в первоначальной фазе.
  StudySessionResult? get retryResult {
    if (_rounds.isEmpty) return null;
    final _StudyRound round = _active;
    return round.phase == StudySessionPhase.retry ? round.result : null;
  }

  /// Ошибочные карточки активного прохода (выводятся из его ответов).
  List<Card> get wrongCards => _rounds.isEmpty
      ? const <Card>[]
      : List<Card>.unmodifiable(_active.wrongCards);

  /// Совокупный итог всех раундов повтора ошибок; `null` — повтора не было.
  ///
  /// RM-05: итоговый экран показывает основной проход и повторение отдельно,
  /// поэтому повторение суммируется по всем своим раундам, а не теряет
  /// результаты предыдущего раунда. `total` — число запланированных попыток
  /// фазы (сумма по раундам), `answeredCount` — фактические ответы;
  /// `wrongCards` — уникальные карточки фазы в порядке первого неверного
  /// ответа (`wrongCount` при этом считает сами неверные ответы).
  StudySessionResult? get retryPhaseResult {
    final List<_StudyRound> retryRounds = <_StudyRound>[
      for (final _StudyRound round in _rounds)
        if (round.phase == StudySessionPhase.retry) round,
    ];
    if (retryRounds.isEmpty) return null;
    var total = 0;
    var answered = 0;
    var correct = 0;
    var wrong = 0;
    final Map<String, Card> wrongCards = <String, Card>{};
    for (final _StudyRound round in retryRounds) {
      final StudySessionResult result = round.result;
      total += result.total;
      answered += result.answeredCount;
      correct += result.correctCount;
      wrong += result.wrongCount;
      for (final Card card in result.wrongCards) {
        wrongCards.putIfAbsent(card.id, () => card);
      }
    }
    return StudySessionResult(
      phase: StudySessionPhase.retry,
      total: total,
      answeredCount: answered,
      correctCount: correct,
      wrongCount: wrong,
      wrongCards: List<Card>.unmodifiable(wrongCards.values),
    );
  }

  _StudyRound get _active => _rounds[_roundIndex];

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }

  /// Строит первоначальную очередь. Вызывается один раз экраном.
  void start() {
    if (_initialized) return;
    final DateTime now = clock().toUtc();
    _rounds
      ..clear()
      ..add(
        _buildRound(
          buildStudyQueue(cards, now: now, shuffleSeed: seed),
          now,
          phase: StudySessionPhase.initial,
        ),
      );
    _roundIndex = 0;
    _shownAt = now;
    _initialized = true;
    _emit(busy: false);
  }

  /// Запускает повтор только ошибочных карточек активного прохода.
  ///
  /// Создаёт новый раунд фазы [StudySessionPhase.retry]; результаты и
  /// undo-история предыдущих проходов сохраняются. Повторный вызов до
  /// завершения активного прохода игнорируется.
  void repeatMistakes() {
    if (!_initialized || _state.busy || !_state.isCompleted) return;
    final List<Card> mistakes = _active.wrongCards;
    if (mistakes.isEmpty) return;
    final DateTime now = clock().toUtc();
    _rounds.add(_buildRound(mistakes, now, phase: StudySessionPhase.retry));
    _roundIndex = _rounds.length - 1;
    _shownAt = now;
    _emit(busy: false);
  }

  /// Записывает ответ на текущую карточку и переходит к следующей.
  ///
  /// [rating] — оценка FSRS (для тренировочной карточки просто журнал),
  /// [wasCorrect] — для итогов режима.
  Future<bool> answer({
    required Rating rating,
    required bool wasCorrect,
  }) async {
    if (!_initialized || _state.busy || _state.isCompleted) return false;
    final _StudyRound round = _active;
    final StudySessionItem item = round.current!;
    assert(
      round.phase == StudySessionPhase.initial || !item.writesFsrs,
      'Retry не вызывает Scheduler (SM-002)',
    );
    final DateTime reviewedAt = clock().toUtc();
    _emit(busy: true);
    try {
      if (item.writesFsrs) {
        final SchedulingCard outcome = scheduler
            .review(item.scheduling, rating, now: reviewedAt)
            .card;
        final ReviewUndo undo = await reviewRepository.recordReview(
          cardId: item.card.id,
          rating: rating,
          reviewedAt: reviewedAt,
          outcome: outcome,
          mode: mode.wireName,
          elapsed: reviewedAt.difference(_shownAt),
        );
        _undoStack.add(
          _UndoEntry.fsrs(round: _roundIndex, phase: round.phase, undo: undo),
        );
      } else if (mode.writesReviewLog) {
        // Retry — тренировочная попытка (ADR-025): mode `practice`, без
        // FSRS-полей. Первоначальная тренировочная ветка (future-due)
        // сохраняет mode режима для истории.
        final String writeMode = round.phase == StudySessionPhase.retry
            ? reviewModePractice
            : mode.wireName;
        final String logId = await practiceRepository.recordPractice(
          cardId: item.card.id,
          rating: rating,
          reviewedAt: reviewedAt,
          elapsed: reviewedAt.difference(_shownAt),
          mode: writeMode,
        );
        _undoStack.add(
          _UndoEntry.practice(
            round: _roundIndex,
            phase: round.phase,
            logId: logId,
            mode: writeMode,
          ),
        );
      } else {
        // Режим без журнала (лента/пары, ADR-044): пишется только прогресс
        // сессии в памяти — ни FSRS, ни `review_logs` (SM-011).
        _undoStack.add(
          _UndoEntry.silent(round: _roundIndex, phase: round.phase),
        );
      }
    } catch (_) {
      _emit(busy: false);
      rethrow;
    }
    round.outcomes.add(wasCorrect);
    _shownAt = clock().toUtc();
    _emit(busy: false);
    return true;
  }

  /// Откатывает последний ответ.
  ///
  /// Undo следует LIFO через фазы: сначала попадают попытки Retry, затем —
  /// первоначального прохождения. Сначала компенсируется запись в БД, и только
  /// потом меняется состояние памяти; ошибка БД оставляет сессию неизменной.
  Future<bool> undo() async {
    if (!_initialized || _state.busy || _undoStack.isEmpty) return false;
    _emit(busy: true);
    final _UndoEntry entry = _undoStack.last;
    try {
      if (entry.kind == _UndoKind.fsrs) {
        await reviewRepository.undoReview(entry.fsrsUndo!);
      } else if (entry.kind == _UndoKind.practice) {
        await practiceRepository.undoPractice(entry.logId!, mode: entry.mode!);
      }
    } catch (_) {
      _emit(busy: false);
      rethrow;
    }
    _undoStack.removeLast();
    if (_roundIndex != entry.roundIndex) {
      // LIFO: в раундах позже отменяемого не осталось отвеченных попыток —
      // ни результатов, ни undo-записей, поэтому пустые раунды отбрасываются.
      assert(
        _rounds
            .skip(entry.roundIndex + 1)
            .every((_StudyRound round) => round.outcomes.isEmpty),
        'Переход в предыдущую фазу возможен только после отмены всех попыток',
      );
      _rounds.removeRange(entry.roundIndex + 1, _rounds.length);
      _roundIndex = entry.roundIndex;
    }
    final _StudyRound round = _active;
    assert(round.outcomes.isNotEmpty, 'У отменяемой оценки есть outcome');
    round.outcomes.removeLast();
    _shownAt = clock().toUtc();
    _emit(busy: false);
    return true;
  }

  /// Создаёт раунд: `writesFsrs` фиксируется здесь и не пересчитывается.
  _StudyRound _buildRound(
    List<Card> queue,
    DateTime now, {
    required StudySessionPhase phase,
  }) {
    return _StudyRound(
      phase: phase,
      items: List<StudySessionItem>.unmodifiable(<StudySessionItem>[
        for (final Card card in queue)
          StudySessionItem(
            card: card,
            scheduling: CardSchedulingMapper.toSchedulingCard(card, now: now),
            writesFsrs:
                phase == StudySessionPhase.initial &&
                shouldWriteFsrs(card, now, modeSupportsFsrs: mode.canWriteFsrs),
          ),
      ]),
    );
  }

  void _emit({required bool busy}) {
    if (_disposed) return;
    final _StudyRound round = _active;
    var correct = 0;
    var wrong = 0;
    for (final bool outcome in round.outcomes) {
      if (outcome) {
        correct++;
      } else {
        wrong++;
      }
    }
    _state = StudySessionState(
      items: round.items,
      index: round.index,
      busy: busy,
      undoCount: _undoStack.length,
      correctCount: correct,
      wrongCount: wrong,
      undoPhase: _undoStack.isEmpty ? null : _undoStack.last.phase,
    );
    notifyListeners();
  }
}

/// Один проход: очередь, ответы и выводимые из них итоги.
///
/// `index`, `wrongCards` и счётчики не хранятся отдельно — единственный
/// источник правды `items` + `outcomes` (SM-004/SM-005).
class _StudyRound {
  _StudyRound({required this.items, required this.phase});

  final List<StudySessionItem> items;
  final StudySessionPhase phase;
  final List<bool> outcomes = <bool>[];

  int get index => outcomes.length;

  bool get isCompleted => index >= items.length;

  StudySessionItem? get current => isCompleted ? null : items[index];

  List<Card> get wrongCards => <Card>[
    for (var index = 0; index < outcomes.length; index++)
      if (!outcomes[index]) items[index].card,
  ];

  StudySessionResult get result => StudySessionResult(
    phase: phase,
    total: items.length,
    answeredCount: outcomes.length,
    correctCount: outcomes.where((bool outcome) => outcome).length,
    wrongCount: outcomes.where((bool outcome) => !outcome).length,
    wrongCards: List<Card>.unmodifiable(wrongCards),
  );
}

/// Источник отката одной оценки.
enum _UndoKind {
  /// FSRS-транзакция (`ReviewUndo`: лог + снимок карточки).
  fsrs,

  /// Строка тренировки (`PracticeRepository`, точный `logId` и `mode`).
  practice,

  /// Режим без журнала (лента/пары): записывать было нечего.
  silent,
}

/// Откат одной оценки: точный источник, раунд, фаза и данные компенсации.
///
/// `wasCorrect` не хранится: удаление последнего outcome своего раунда
/// автоматически убирает карточку из выводимого `wrongCards`. `phase`
/// фиксируется при записи ответа и попадает в `StudySessionState.undoPhase`,
/// чтобы UI называл проход следующей отмены (RM-05).
class _UndoEntry {
  const _UndoEntry._({
    required this.roundIndex,
    required this.phase,
    required this.kind,
    this.mode,
    this.fsrsUndo,
    this.logId,
  });

  factory _UndoEntry.fsrs({
    required int round,
    required StudySessionPhase phase,
    required ReviewUndo undo,
  }) {
    return _UndoEntry._(
      roundIndex: round,
      phase: phase,
      kind: _UndoKind.fsrs,
      fsrsUndo: undo,
    );
  }

  factory _UndoEntry.practice({
    required int round,
    required StudySessionPhase phase,
    required String logId,
    required String mode,
  }) {
    return _UndoEntry._(
      roundIndex: round,
      phase: phase,
      kind: _UndoKind.practice,
      logId: logId,
      mode: mode,
    );
  }

  factory _UndoEntry.silent({
    required int round,
    required StudySessionPhase phase,
  }) {
    return _UndoEntry._(
      roundIndex: round,
      phase: phase,
      kind: _UndoKind.silent,
    );
  }

  final int roundIndex;

  /// Фаза, в которой сделан отменяемый ответ (фиксируется при записи).
  ///
  /// RM-05: это типизированная информация о цели Undo для UI, а не вывод из
  /// позиционного индекса раунда в виджете.
  final StudySessionPhase phase;

  final _UndoKind kind;

  /// Фактический `review_logs.mode` тренировочной записи (для точного undo).
  final String? mode;

  final ReviewUndo? fsrsUndo;
  final String? logId;
}
