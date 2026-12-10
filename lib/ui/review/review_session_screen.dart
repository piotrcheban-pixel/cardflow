import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart' hide Card;

import 'package:tezo/domain/cards/card.dart';
import 'package:tezo/domain/decks/deck.dart';
import 'package:tezo/domain/review/daily_limits.dart';
import 'package:tezo/domain/review/review_queue.dart';
import 'package:tezo/domain/scheduling/rating.dart';
import 'package:tezo/domain/session/session_origin.dart';
import 'package:tezo/domain/session/session_plan.dart';
import 'package:tezo/l10n/app_localizations.dart';
import 'package:tezo/ui/motion.dart';
import 'package:tezo/ui/review/classic/classic_study_app_bar.dart';
import 'package:tezo/ui/review/classic/classic_study_card.dart';
import 'package:tezo/ui/review/classic/classic_study_scene.dart';
import 'package:tezo/ui/review/classic/classic_study_theme.dart';
import 'package:tezo/ui/review/classic/classic_waiting_view.dart';
import 'package:tezo/ui/review/completion/review_completion_empty_view.dart';
import 'package:tezo/ui/review/completion/session_completion_data.dart';
import 'package:tezo/ui/review/completion/session_completion_view.dart';
import 'package:tezo/ui/review/review_chrome.dart';
import 'package:tezo/ui/review/session_media.dart';
import 'package:tezo/ui/review/review_session_engine.dart';
import 'package:tezo/ui/review/session_keyboard.dart';
import 'package:tezo/ui/review/session_notice.dart';
import 'package:tezo/ui/review/session_time_budget.dart';
import 'package:tezo/ui/router/app_router.dart';
import 'package:tezo/ui/state/app_providers.dart';
import 'package:tezo/ui/state/decks_ui_providers.dart';
import 'package:tezo/ui/state/review_limits.dart';

/// Экран классической сессии повторения (SPEC A6.4, A7.2).
///
/// Каркас: линейный прогресс, undo, выход с диалогом, «Почему?» (неактивна без
/// `source_excerpt`), карточка с 3D-flip, панель 4 кнопок с прогнозом.
/// Данные пишутся в БД движком по одной оценке (транзакция, SPEC A5).
class ReviewSessionScreen extends ConsumerStatefulWidget {
  /// Создаёт экран сессии для колоды [deckId] (режим колоды, ADR-008).
  ///
  /// [plan] — очередь конструктора (SPEC A6.7, ADR-018); при наличии
  /// загруженной колоды не требуется.
  ///
  /// [ignoreDailyLimits] — пользователь подтвердил «Продолжить без лимита»
  /// (ADR-028, итерация 7.12): дневные лимиты не читаются и очередь не
  /// ограничивается.
  const ReviewSessionScreen({
    this.deckId,
    this.plan,
    this.ignoreDailyLimits = false,
    this.clock,
    super.key,
  });

  /// Идентификатор колоды.
  final String? deckId;

  /// План сессии конструктора; `null` — очередь из колоды.
  final SessionPlan? plan;

  /// Игнорировать дневные лимиты (`?limits=ignore`, ADR-028).
  final bool ignoreDailyLimits;

  /// Источник текущего времени движка; `null` — системные часы.
  ///
  /// Инжектируется тестами, чтобы ожидание Learning/Relearning не зависело от
  /// реальных минут (SM-007). Продакшен параметр не передаёт.
  final DateTime Function()? clock;

  @override
  ConsumerState<ReviewSessionScreen> createState() =>
      _ReviewSessionScreenState();
}

class _ReviewSessionScreenState extends ConsumerState<ReviewSessionScreen>
    with SessionNoticeMixin<ReviewSessionScreen>, WidgetsBindingObserver {
  ReviewSessionEngine? _engine;

  /// Прокрутка содержимого карточки клавиатурой (аудит v2, D1).
  final Map<String, ScrollController> _cardScrolls =
      <String, ScrollController>{};

  /// Контроллер прокрутки конкретной карточки.
  ///
  /// У каждой карточки свой контроллер: `AnimatedSwitcher` держит в дереве две
  /// карточки во время перехода, и общий контроллер давал два ScrollPosition
  /// при `Scrollbar.thumbVisibility` (F27).
  ScrollController _scrollFor(String cardId) =>
      _cardScrolls.putIfAbsent(cardId, ScrollController.new);

  /// Одноразовый таймер бюджета: всегда вооружён на остаток исходного срока.
  ///
  /// Создаётся и перевооружается только в [_checkTimeBudget]; физический
  /// объект не переиспользуется, важна семантика срока (ADR-082 §4).
  Timer? _budgetTimer;

  /// Таймер ожидания следующего повтора Learning/Relearning (SM-007).
  ///
  /// Один точный таймер на ближайший `due`: он переводит сессию к карточке.
  Timer? _waitTimer;

  /// Обновление видимого countdown раз в секунду, пока сессия ждёт повтор.
  ///
  /// Отдельный таймер нужен, потому что `state.now` фиксируется в момент
  /// последней оценки; без него «через 10:00» оставалось бы на экране, пока
  /// пользователь ждёт. Снимается вместе с [_waitTimer].
  Timer? _countdownTimer;

  /// Пользователь досрочно завершил сессию из ожидания повтора.
  bool _finishedEarly = false;

  /// Оценки в доке показываются только после завершения переворота.
  Timer? _flipTimer;
  bool _ratingDockVisible = false;
  bool _timeExpired = false;
  bool _planMissing = false;
  bool _loading = true;
  bool _loadFailed = false;
  bool _limitReached = false;
  bool _ignoreLimits = false;
  bool _completionHapticPlayed = false;
  SessionMedia _media = SessionMedia.empty;

  /// Оценки основного прохода (аудит 2.0, P2-25).
  ///
  /// Считается на экране: движок пишет оценки в `review_logs`, а для сводки
  /// достаточно локальной истории (undo снимает последнюю запись). Повторы
  /// Learning/Relearning в разбивку не входят — они показываются отдельной
  /// метрикой (SM-007), иначе число оценок расходилось бы с числом оценённых
  /// карточек основного прохода.
  final List<Rating> _ratingHistory = <Rating>[];

  /// Защита от повторного запуска Undo, пока транзакция БД не завершилась.
  ///
  /// Движок блокирует повторный `undo()` флагом `busy`, но экранная проверка
  /// нужна раньше: два тапа по действию завершения не должны порождать вторую
  /// ошибку/сообщение (SM-013).
  bool _undoRunning = false;

  /// Фаза, в которой сделана каждая оценка, — чтобы Undo снял запись из
  /// правильного счётчика (основной проход или повтор).
  final List<bool> _ratingFromMain = <bool>[];

  /// Бюджет времени сессии: начало, исходная длительность и срок (ADR-082).
  ///
  /// Единственная точка семантики времени на экране: остаток всегда считается
  /// от [SessionTimeBudget.deadline], поэтому Undo из сводки завершения не
  /// создаёт новый бюджет и не обнуляет потраченное время.
  SessionTimeBudget? _timeBudget;

  /// Прошедшее время сессии по часам экрана; `Duration.zero` до загрузки.
  ///
  /// Считается от начала сессии, а не от последнего действия: сводка
  /// завершения показывает фактическую длительность сессии.
  Duration get _elapsedNow => _timeBudget?.elapsedAt(_now()) ?? Duration.zero;

  /// Снимок длительности в момент завершения/time-up.
  ///
  /// Не вычисляется в `build`: значение не должно «плыть» после последнего
  /// rebuild.
  Duration? _sessionElapsed;

  bool get _hasSource => widget.plan != null || widget.deckId != null;

  /// Источник сессии для CTA завершения.
  ///
  /// План несёт origin с момента создания (`GlobalReviewPlanner` → план,
  /// конструктор → план); маршрут колоды плана не создаёт — это сессия
  /// колоды. Косвенных признаков (число колод, route name) здесь нет
  /// (REDESIGN-28).
  SessionOrigin get _origin => widget.plan?.origin ?? SessionOrigin.deck;

  /// Haptics включены в настройках (A6.6, ADR-019 §2).
  bool get _hapticsEnabled => ref.read(effectiveAppSettingsProvider).haptics;

  /// Seed перемешивания очереди этой сессии (P5, ADR-088).
  ///
  /// Читается **один раз** при открытии экрана: продолжение уже начатой сессии
  /// (повторная загрузка карточек после сбоя, `refresh()`) сохраняет порядок.
  /// Для `prebuilt`-плана конструктора seed не используется — порядок задан
  /// планом (A6.7).
  int? _seed;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _ignoreLimits = widget.ignoreDailyLimits;
    _seed = ref.read(sessionSeedSourceProvider).nextSeed();
    unawaited(_load());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _budgetTimer?.cancel();
    _flipTimer?.cancel();
    _waitTimer?.cancel();
    _waitTimer = null;
    _countdownTimer?.cancel();
    _countdownTimer = null;
    _engine?.removeListener(_onEngineChanged);
    _engine?.dispose();
    for (final ScrollController scroll in _cardScrolls.values) {
      scroll.dispose();
    }
    super.dispose();
  }

  Future<void> _load() async {
    if (!_hasSource) {
      setState(() {
        _loading = false;
        _loadFailed = false;
        _planMissing = true;
      });
      return;
    }
    _waitTimer?.cancel();
    _waitTimer = null;
    _countdownTimer?.cancel();
    _countdownTimer = null;
    setState(() {
      _loading = true;
      _loadFailed = false;
      _planMissing = false;
      _timeExpired = false;
      _finishedEarly = false;
    });
    try {
      final SessionPlan? plan = widget.plan;
      final List<Card> cards = plan != null
          ? plan.cards
          : await ref.read(cardRepositoryProvider).cardsByDeck(widget.deckId!);
      final SessionMedia media = await loadSessionMedia(ref, cards);
      // Дневные лимиты A6.6 — остаток на локальный календарный день по
      // `review_logs`, а не свежий лимит на каждую сессию (ADR-019 §8, L45).
      // Расчёт тот же, что использует экран колоды (итерация 7.11): иначе
      // предварительная проверка и сессия расходятся, и пользователь видит
      // пустую сессию без причины. `?limits=ignore` (ADR-028) отключает лимиты
      // по подтверждению пользователя.
      final RemainingReviewLimits? limits = _ignoreLimits
          ? null
          : await readRemainingReviewLimits(ref);
      if (!mounted) return;
      // Пустая очередь при непустой колоде = исчерпан дневной лимит: экран
      // объясняет причину и предлагает тренировку или продолжение без лимита
      // (ADR-025/ADR-028).
      final DateTime queueNow = DateTime.now().toUtc();
      final bool prebuilt = plan != null;
      final List<Card> unlimitedQueue = prebuilt
          ? cards
          : ReviewQueue.build(cards, now: queueNow);
      final List<Card> limitedQueue = prebuilt
          ? cards
          : ReviewQueue.build(
              cards,
              now: queueNow,
              newLimit: limits?.newCards,
              reviewLimit: limits?.reviews,
            );
      final bool limitReached =
          !_ignoreLimits &&
          !prebuilt &&
          unlimitedQueue.isNotEmpty &&
          limitedQueue.isEmpty;
      final engine = ReviewSessionEngine(
        cards: cards,
        scheduler: ref.read(schedulerProvider),
        reviewRepository: ref.read(reviewRepositoryProvider),
        clock: widget.clock ?? DateTime.now,
        prebuilt: prebuilt,
        newLimit: limits?.newCards,
        reviewLimit: limits?.reviews,
        seed: _seed,
      )..addListener(_onEngineChanged);
      engine.start();
      // Начало бюджета — момент готовности экрана сессии (как и раньше,
      // ADR-018 §5): не создание движка и не первая оценка. Отсчёт идёт по тем
      // же часам, что у движка ожидания Learning/Relearning (`_now()`), — один
      // источник времени на экран (ADR-082 §1).
      final DateTime startedAt = _now();
      setState(() {
        _engine = engine;
        _media = media;
        _limitReached = limitReached;
        _loading = false;
        _timeBudget = SessionTimeBudget(
          startedAt: startedAt,
          limit: plan?.timeBudget,
        );
        _sessionElapsed = null;
        _ratingHistory.clear();
        _ratingFromMain.clear();
      });
      _checkTimeBudget();
      _syncWaitTimer();
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _loadFailed = true;
      });
    }
  }

  /// Пересчитывает бюджет по часам и вооружает один точный таймер на остаток.
  ///
  /// Единственная точка, где бюджет превращается в таймер: старт сессии, Undo
  /// из сводки завершения и возврат приложения из фона (ADR-082). Остаток
  /// считается от исходного срока [SessionTimeBudget.deadline], поэтому новый
  /// полный бюджет не создаётся: после Undo таймер получает ровно то время,
  /// которое осталось от сессии, а уже наступивший срок применяет Time Up
  /// сразу.
  void _checkTimeBudget() {
    _budgetTimer?.cancel();
    _budgetTimer = null;
    if (!mounted || _timeExpired) return;
    final SessionTimeBudget? budget = _timeBudget;
    if (budget == null || !budget.isLimited) return;
    final Duration remaining = budget.remainingAt(_now())!;
    if (remaining == Duration.zero) {
      _applyTimeUp();
      return;
    }
    _budgetTimer = Timer(remaining, _onBudgetElapsed);
  }

  /// Одноразовый таймер бюджета: путь завершения по монотонному времени.
  void _onBudgetElapsed() {
    _budgetTimer = null;
    _applyTimeUp();
  }

  /// Лимит минут (SPEC A6.7): по истечении сессия завершается, оценки после
  /// не принимаются; непройденные карточки остаются на следующий раз.
  ///
  /// Инварианты (ADR-082 §3): Time Up — не более одного раза на сессию;
  /// завершённая сессия (сводка Classic Complete или досрочный выход) не
  /// превращается в Time Up задним числом — Undo из сводки сначала отменяет
  /// оценку, затем [_checkTimeBudget] применяет наступивший срок.
  void _applyTimeUp() {
    if (!mounted || _timeExpired) return;
    final ReviewSessionState? state = _engine?.state;
    if (state == null || state.isCompleted || _finishedEarly) return;
    _budgetTimer?.cancel();
    _budgetTimer = null;
    _waitTimer?.cancel();
    _waitTimer = null;
    _countdownTimer?.cancel();
    _countdownTimer = null;
    _sessionElapsed ??= _elapsedNow;
    setState(() => _timeExpired = true);
  }

  void _onEngineChanged() {
    if (!mounted) return;
    setState(() {});
    _syncWaitTimer();
  }

  void _retry() {
    _budgetTimer?.cancel();
    _flipTimer?.cancel();
    _waitTimer?.cancel();
    _waitTimer = null;
    _countdownTimer?.cancel();
    _countdownTimer = null;
    _ratingDockVisible = false;
    _engine?.removeListener(_onEngineChanged);
    _engine?.dispose();
    _engine = null;
    unawaited(_load());
  }

  Future<void> _rate(Rating rating) async {
    final ReviewSessionEngine? engine = _engine;
    if (engine == null || _timeExpired) return;
    // Оценка до раскрытия ответа запрещена и здесь: движок — последняя линия
    // защиты, даже если UI-условие когда-нибудь ослабят (находка F1 аудита).
    if (!engine.state.revealed) return;
    final bool fromMain = engine.state.phase == ReviewSessionPhase.main;
    try {
      final bool rated = await engine.rate(rating);
      if (!rated) return;
      // F-04 (RM-07): запись в БД могла завершиться уже после выхода с экрана.
      // Раньше продолжение безусловно шло дальше и `_playHaptic` читал настройки
      // через `ref` на размонтированном State — Riverpod бросал StateError
      // (его проглатывал catch ниже). После dispose продолжения нет: haptic,
      // сообщения и учёт завершения — только для живого экрана.
      if (!mounted) return;
      _flipTimer?.cancel();
      _ratingDockVisible = false;
      _ratingFromMain.add(fromMain);
      // Сводка завершения — только основной проход: повторы считает движок
      // (`state.repeatSteps`), поэтому счётчики не дублируются.
      if (fromMain) _ratingHistory.add(rating);
      _playHaptic(rating);
      _syncWaitTimer();
      if (engine.state.isCompleted) {
        _sessionElapsed ??= _elapsedNow;
        if (!_completionHapticPlayed && _hapticsEnabled) {
          _completionHapticPlayed = true;
          unawaited(HapticFeedback.mediumImpact());
        }
      }
    } catch (_) {
      if (mounted) {
        showSessionNotice(AppLocalizations.of(context).reviewSaveError);
      }
    }
  }

  Future<void> _undo() async {
    final ReviewSessionEngine? engine = _engine;
    if (engine == null || _undoRunning) return;
    _undoRunning = true;
    try {
      final bool undone = await engine.undo();
      if (undone && mounted) {
        _flipTimer?.cancel();
        _ratingDockVisible = true;
        final bool? undoneFromMain = _ratingFromMain.isEmpty
            ? null
            : _ratingFromMain.removeLast();
        if (undoneFromMain == true && _ratingHistory.isNotEmpty) {
          _ratingHistory.removeLast();
        }
        _completionHapticPlayed = false;
        // Сводка завершения больше не актуальна: после возврата в активную
        // сессию длительность фиксируется заново при новом завершении (SM-013).
        _sessionElapsed = null;
        _syncWaitTimer();
        // Time Budget не восстанавливается вместе с сессией: срок тот же, и
        // если он уже наступил, сессия завершается существующим Time Up
        // (ADR-082 §3). Иначе таймер вооружается на фактический остаток.
        _checkTimeBudget();
        showSessionNotice(AppLocalizations.of(context).reviewUndoneMessage);
        setState(() {});
      }
    } catch (_) {
      if (mounted) {
        showSessionNotice(AppLocalizations.of(context).reviewUndoError);
      }
    } finally {
      _undoRunning = false;
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Возврат из фона: периодического таймера нет, поэтому время
    // перепроверяется сразу по часам движка (SM-007, §5.4), а бюджет — по
    // исходному сроку (ADR-082 §5): срок мог наступить, пока приложение было
    // свёрнуто, и тогда применяется существующий Time Up.
    if (state != AppLifecycleState.resumed) return;
    final ReviewSessionEngine? engine = _engine;
    if (engine == null) return;
    engine.refresh();
    _checkTimeBudget();
    _syncWaitTimer();
  }

  /// Ставит один точный таймер на ближайший `due` ожидающих повторов.
  ///
  /// Вызывается при каждом изменении состояния движка, при возврате из фона и
  /// после досрочного завершения (там таймер снимается). Повторные вызовы
  /// идемпотентны: предыдущий таймер отменяется до планирования нового.
  void _syncWaitTimer() {
    _waitTimer?.cancel();
    _waitTimer = null;
    _countdownTimer?.cancel();
    _countdownTimer = null;
    if (!mounted) return;
    final ReviewSessionState? state = _engine?.state;
    if (state == null ||
        !state.isWaiting ||
        state.busy ||
        _timeExpired ||
        _finishedEarly) {
      return;
    }
    final Duration remaining = _remainingUntilNextDue(state);
    _waitTimer = Timer(remaining, () {
      if (!mounted) return;
      _engine?.refresh();
      _syncWaitTimer();
    });
    _countdownTimer = Timer.periodic(const Duration(seconds: 1), (Timer timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }
      setState(() {});
    });
  }

  /// Источник текущего времени экрана: проброс часов движка или системные.
  DateTime _now() => (widget.clock ?? DateTime.now)().toUtc();

  /// Время до ближайшего повтора по актуальным часам (не по `state.now`).
  Duration _remainingUntilNextDue(ReviewSessionState state) {
    final DateTime? due = state.nextDueAt;
    if (due == null) return Duration.zero;
    final Duration remaining = due.difference(_now());
    return remaining.isNegative ? Duration.zero : remaining;
  }

  /// Досрочно завершает сессию из ожидания (SM-007, §5.1).
  ///
  /// Расписание ожидающих карточек не меняется: FSRS-записи и `due` остаются
  /// в БД, сессия просто закрывается.
  void _finishEarly() {
    if (!mounted) return;
    _waitTimer?.cancel();
    _waitTimer = null;
    _countdownTimer?.cancel();
    _countdownTimer = null;
    _sessionElapsed ??= _elapsedNow;
    if (!_completionHapticPlayed && _hapticsEnabled) {
      _completionHapticPlayed = true;
      unawaited(HapticFeedback.mediumImpact());
    }
    setState(() => _finishedEarly = true);
  }

  /// Раскрывает ответ с haptic `selectionClick` (SPEC A4.4: раскрытие карточки).
  void _reveal() {
    final ReviewSessionEngine? engine = _engine;
    final ReviewSessionItem? current = engine?.state.current;
    // В ожидании/завершении активной карточки нет: пробел не должен падать и
    // не раскрывает ничего (SM-007).
    if (engine == null ||
        current == null ||
        _timeExpired ||
        engine.state.revealed ||
        engine.state.isCompleted) {
      return;
    }
    if (_hapticsEnabled) unawaited(HapticFeedback.selectionClick());
    engine.reveal();
    final String cardId = current.card.id;
    _flipTimer?.cancel();
    _ratingDockVisible = false;
    final Duration delay = AppMotion.reduce(context)
        ? Duration.zero
        : kClassicStudyFlipDuration;
    _flipTimer = Timer(delay, () {
      if (!mounted) return;
      final ReviewSessionState? current = _engine?.state;
      if (current == null ||
          !current.revealed ||
          current.current?.card.id != cardId) {
        return;
      }
      setState(() => _ratingDockVisible = true);
    });
  }

  void _playHaptic(Rating rating) {
    if (!_hapticsEnabled) return;
    switch (reviewHapticFor(rating)) {
      case ReviewHaptic.heavy:
        unawaited(HapticFeedback.heavyImpact());
      case ReviewHaptic.light:
        unawaited(HapticFeedback.lightImpact());
      case ReviewHaptic.selection:
        unawaited(HapticFeedback.selectionClick());
    }
  }

  KeyEventResult _handleKey(FocusNode node, KeyEvent event) {
    final ReviewSessionState? state = _engine?.state;
    if (state == null) return KeyEventResult.ignored;
    return handleReviewSessionKey(
      event: event,
      revealed: state.revealed,
      // SM-013: после завершения Undo тоже доступен — экран завершения
      // предлагает то же действие. Истёкшее время и досрочный выход в
      // контракт отмены не входят.
      canUndo:
          state.undoCount > 0 &&
          !state.busy &&
          !_timeExpired &&
          !_finishedEarly,
      onReveal: _reveal,
      onRate: (Rating rating) => unawaited(_rate(rating)),
      onUndo: () => unawaited(_undo()),
      scroll: state.current == null ? null : _scrollFor(state.current!.card.id),
    );
  }

  Future<void> _confirmExit() async {
    final ReviewSessionState? state = _engine?.state;
    // Завершённая/пустая сессия и истёкший лимит: терять нечего, диалог —
    // лишний барьер (находка N7 аудита).
    if (state == null ||
        state.isCompleted ||
        state.isWaiting ||
        state.total == 0 ||
        _timeExpired ||
        _finishedEarly ||
        _planMissing ||
        _loadFailed) {
      _leave();
      return;
    }
    final bool confirmed = await confirmReviewExit(context);
    if (confirmed && mounted) _leave();
  }

  /// Переход в тренировку из состояния «дневной лимит исчерпан».
  void _startPractice(String deckId) {
    context.pushReplacement(AppRoutes.practicePath(deckId));
  }

  /// Продолжает изучение без дневного лимита (ADR-028): перечитывает колоду и
  /// строит очередь без ограничений.
  void _continueWithoutLimits() {
    _ignoreLimits = true;
    _retry();
  }

  void _leave() {
    if (context.canPop()) context.pop();
  }

  /// Повтор чтения медиа карточки после ошибки изображения (7.19).
  Future<void> _retryMedia(Card card) async {
    final SessionMedia updated = await reloadSessionMedia(ref, <Card>[
      card,
    ], _media);
    if (!mounted) return;
    setState(() => _media = updated);
  }

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final ReviewSessionState? state = _engine?.state;
    final String? rawExcerpt = state?.current?.card.sourceExcerpt;
    final String? excerpt = (rawExcerpt == null || rawExcerpt.trim().isEmpty)
        ? null
        : rawExcerpt;
    final Deck? deck = widget.deckId == null
        ? null
        : ref.watch(deckProvider(widget.deckId!)).value;
    final bool terminalEmpty =
        !_loading && !_loadFailed && state != null && state.total == 0;
    final bool terminalCompletion =
        _timeExpired || _finishedEarly || (state?.isCompleted ?? false);
    final bool hideAppBar =
        !_loading && !_loadFailed && (terminalEmpty || terminalCompletion);
    // F13: в терминальных состояниях («пусто», «завершено», «время истекло»,
    // «план не найден») выход уже есть действием панели — крестик скрыт.
    final bool terminalState =
        _planMissing || terminalEmpty || terminalCompletion;
    // Единая точка выхода (M2 ревью): системный back и кнопка AppBar не должны
    // обходить диалог SPEC A6.4.
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (bool didPop, Object? result) {
        if (didPop) return;
        unawaited(_confirmExit());
      },
      child: Scaffold(
        backgroundColor: ClassicStudyTheme.canvas(context),
        appBar: hideAppBar
            ? null
            : ClassicStudyAppBar(
                title: deck?.name ?? l10n.reviewTitle,
                current: state == null
                    ? 1
                    : (state.ratedCount + 1).clamp(
                        1,
                        state.total == 0 ? 1 : state.total,
                      ),
                total: state?.total ?? 0,
                showProgress: !terminalState && !_loading && state != null,
                undoEnabled:
                    !terminalState &&
                    state != null &&
                    state.undoCount > 0 &&
                    !state.busy,
                onUndo: _undo,
                whyExcerpt: excerpt,
                onClose: _confirmExit,
                showClose: !terminalState,
              ),
        body: Focus(
          autofocus: true,
          onKeyEvent: _handleKey,
          child: hideAppBar
              ? SafeArea(child: _buildBody(context, l10n, state))
              : _buildBody(context, l10n, state),
        ),
      ),
    );
  }

  Widget _buildBody(
    BuildContext context,
    AppLocalizations l10n,
    ReviewSessionState? state,
  ) {
    if (_loading) return const ReviewLoadingView();
    if (_planMissing) return ReviewPlanMissingView(onBack: _leave);
    if (_loadFailed || state == null) {
      return ReviewLoadErrorView(onRetry: _retry);
    }
    if (state.total == 0) {
      // Причина пустоты: исчерпанный дневной лимит (итерация 7.11) или
      // «всё повторено». В первом случае даём тренировку и продолжение без
      // лимита (ADR-025, ADR-028).
      final String? deckId = widget.deckId;
      return ReviewCompletionEmptyView(
        title: _limitReached
            ? l10n.reviewDailyLimitTitle
            : l10n.reviewEmptyTitle,
        message: _limitReached
            ? l10n.reviewDailyLimitMessage
            : l10n.reviewEmptyMessage,
        onContinue: _limitReached && deckId != null
            ? _continueWithoutLimits
            : null,
        onPractice: _limitReached && deckId != null
            ? () => _startPractice(deckId)
            : null,
        onBack: _leave,
        notice: sessionNotice == null ? null : buildSessionNotice(),
      );
    }
    if (state.isCompleted || _finishedEarly) {
      // Основной прогресс (18 / 25) намеренно отделён от повторных шагов:
      // динамическая очередь не создаёт ложный общий процент (SM-007).
      //
      // SM-013: завершение после последней оценки даёт отменить её и вернуться
      // к карточке; после Time Up и досрочного завершения действие не
      // показывается — там итог не является следствием одной оценки.
      final bool canUndoCompletion =
          state.isCompleted &&
          !_timeExpired &&
          !_finishedEarly &&
          state.undoCount > 0;
      return SessionCompletionView(
        data: ClassicCompletion(
          ratedCount: state.ratedCount,
          totalCount: state.total,
          ratingCounts: SessionRatingCounts.fromRatings(_ratingHistory),
          elapsed: _sessionElapsed ?? Duration.zero,
          origin: _origin,
          repeatCount: state.repeatSteps,
        ),
        onPrimary: _leave,
        onUndo: canUndoCompletion ? _undo : null,
        undoEnabled: !state.busy,
        notice: sessionNotice == null ? null : buildSessionNotice(),
      );
    }
    if (_timeExpired) {
      return SessionCompletionView(
        data: ClassicTimeUpCompletion(
          ratedCount: state.ratedCount,
          totalCount: state.total,
          ratingCounts: SessionRatingCounts.fromRatings(_ratingHistory),
          elapsed: _sessionElapsed ?? Duration.zero,
          origin: _origin,
          repeatCount: state.repeatSteps,
        ),
        onPrimary: _leave,
      );
    }
    if (state.isWaiting) {
      return ClassicWaitingView(
        mainRated: state.ratedCount,
        mainTotal: state.total,
        repeatSteps: state.repeatSteps,
        pendingCount: state.pendingRepeatCount,
        untilNextDue: _remainingUntilNextDue(state),
        onFinish: _finishEarly,
      );
    }
    final ReviewSessionItem? currentItem = state.current;
    if (currentItem == null) {
      // Запись в БД уже выполняется/состояние пересчитывается: сохраняем
      // геометрию сцены скелетоном, а не пустым экраном между фазами.
      return const ReviewLoadingView();
    }
    final Card currentCard = currentItem.card;
    return ClassicStudyScene(
      card: currentCard,
      revealed: state.revealed,
      showRatings: state.revealed && _ratingDockVisible,
      enabled: !state.busy,
      onTap: _reveal,
      onReveal: _reveal,
      onRating: (Rating rating) => unawaited(_rate(rating)),
      scrollController: _scrollFor(currentCard.id),
      mediaBytes: _media.bytes,
      mediaMetadata: _media.metadata,
      onRetryMedia: () => _retryMedia(currentCard),
      // CF-22: короткий вопрос/ответ начинается под надзаголовком стороны,
      // а не по центру сцены. Сцена 500/640, док и переворот не меняются.
      anchorShortContent: true,
      notice: sessionNotice == null ? null : buildSessionNotice(),
    );
  }
}
