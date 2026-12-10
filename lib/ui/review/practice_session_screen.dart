import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart' hide Card;

import 'package:tezo/domain/cards/card.dart';
import 'package:tezo/domain/scheduling/rating.dart';
import 'package:tezo/domain/session/session_origin.dart';
import 'package:tezo/l10n/app_localizations.dart';
import 'package:tezo/ui/motion.dart';
import 'package:tezo/ui/review/classic/classic_study_app_bar.dart';
import 'package:tezo/ui/review/classic/classic_study_card.dart'
    show kClassicStudyFlipDuration;
import 'package:tezo/ui/review/classic/classic_study_scene.dart';
import 'package:tezo/ui/review/classic/classic_study_theme.dart';
import 'package:tezo/ui/review/completion/review_completion_empty_view.dart';
import 'package:tezo/ui/review/completion/session_completion_data.dart';
import 'package:tezo/ui/review/completion/session_completion_view.dart';
import 'package:tezo/ui/review/practice_session_engine.dart';
import 'package:tezo/ui/review/review_chrome.dart';
import 'package:tezo/ui/review/review_session_engine.dart'
    show ReviewHaptic, reviewHapticFor;
import 'package:tezo/ui/review/session_keyboard.dart';
import 'package:tezo/ui/review/session_media.dart';
import 'package:tezo/ui/review/session_notice.dart';
import 'package:tezo/ui/state/app_providers.dart';

/// Экран режима «Тренировка» (ADR-025, итерация 7.11).
///
/// Проходит любые карточки колоды независимо от FSRS: ни `due`, ни дневные
/// лимиты не учитываются, а оценки пишутся только в журнал с
/// `mode = 'practice'` — расписание повторения не меняется.
///
/// REDESIGN-17 (CF-16): представление переведено на Classic-сцену/док/шапку;
/// движок, порты и семантика тренировки не менялись.
class PracticeSessionScreen extends ConsumerStatefulWidget {
  /// Создаёт экран тренировки для колоды [deckId].
  const PracticeSessionScreen({required this.deckId, super.key});

  /// Идентификатор колоды.
  final String deckId;

  @override
  ConsumerState<PracticeSessionScreen> createState() =>
      _PracticeSessionScreenState();
}

class _PracticeSessionScreenState extends ConsumerState<PracticeSessionScreen>
    with SessionNoticeMixin<PracticeSessionScreen> {
  PracticeSessionEngine? _engine;

  /// Прокрутка содержимого текущей карточки (клавиатура/скролл).
  ///
  /// У каждой карточки свой контроллер: `AnimatedSwitcher` держит в дереве две
  /// карточки во время перехода, общий контроллер дал бы две позиции.
  final Map<String, ScrollController> _cardScrolls =
      <String, ScrollController>{};

  ScrollController _scrollFor(String cardId) =>
      _cardScrolls.putIfAbsent(cardId, ScrollController.new);

  /// Оценки в доке показываются после завершения переворота (как в Classic).
  Timer? _flipTimer;
  bool _ratingDockVisible = false;
  String? _lastCardId;
  bool _loading = true;
  bool _loadFailed = false;
  bool _completionHapticPlayed = false;

  /// Защита от повторного запуска Undo, пока транзакция БД не завершилась.
  bool _undoRunning = false;
  SessionMedia _media = SessionMedia.empty;

  /// Seed новой тренировки (P5, ADR-088): новый порядок на каждый запуск.
  int? _seed;

  /// Haptics включены в настройках (A6.6, ADR-019 §2).
  bool get _hapticsEnabled => ref.read(effectiveAppSettingsProvider).haptics;

  @override
  void initState() {
    super.initState();
    _seed = ref.read(sessionSeedSourceProvider).nextSeed();
    unawaited(_load());
  }

  @override
  void dispose() {
    _flipTimer?.cancel();
    _engine?.removeListener(_onEngineChanged);
    _engine?.dispose();
    for (final ScrollController controller in _cardScrolls.values) {
      controller.dispose();
    }
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _loadFailed = false;
      _ratingDockVisible = false;
      _lastCardId = null;
    });
    try {
      final List<Card> cards = await ref
          .read(cardRepositoryProvider)
          .cardsByDeck(widget.deckId);
      final SessionMedia media = await loadSessionMedia(ref, cards);
      if (!mounted) return;
      final PracticeSessionEngine engine = PracticeSessionEngine(
        cards: cards,
        practiceRepository: ref.read(practiceRepositoryProvider),
        clock: DateTime.now,
        seed: _seed,
      )..addListener(_onEngineChanged);
      engine.start();
      setState(() {
        _engine = engine;
        _media = media;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _loadFailed = true;
      });
    }
  }

  void _onEngineChanged() {
    final String? currentId = _engine?.state.current?.id;
    if (currentId != _lastCardId) {
      _lastCardId = currentId;
      _ratingDockVisible = false;
      _flipTimer?.cancel();
    }
    if (mounted) setState(() {});
  }

  void _retry() {
    _flipTimer?.cancel();
    _engine?.removeListener(_onEngineChanged);
    _engine?.dispose();
    _engine = null;
    unawaited(_load());
  }

  Future<void> _rate(Rating rating) async {
    final PracticeSessionEngine? engine = _engine;
    if (engine == null) return;
    // Оценка до раскрытия ответа запрещена (F1): движок — последняя защита.
    if (!engine.state.revealed) return;
    _flipTimer?.cancel();
    try {
      final bool rated = await engine.rate(rating);
      if (!rated) return;
      // F-04 (RM-07): запись могла завершиться уже после выхода с экрана.
      // Раньше продолжение безусловно вызывало `_playHaptic` (`ref.read`
      // настроек) на размонтированном State — Riverpod бросал StateError,
      // который проглатывал catch ниже. После dispose продолжения нет: haptic
      // и сообщения — только для живого экрана.
      if (!mounted) return;
      _playHaptic(rating);
      if (engine.state.isCompleted &&
          !_completionHapticPlayed &&
          _hapticsEnabled) {
        _completionHapticPlayed = true;
        unawaited(HapticFeedback.mediumImpact());
      }
    } catch (_) {
      if (mounted) {
        showSessionNotice(AppLocalizations.of(context).reviewSaveError);
      }
    }
  }

  Future<void> _undo() async {
    final PracticeSessionEngine? engine = _engine;
    if (engine == null || _undoRunning) return;
    _undoRunning = true;
    try {
      final bool undone = await engine.undo();
      if (undone && mounted) {
        _completionHapticPlayed = false;
        _lastCardId = engine.state.current?.id;
        _ratingDockVisible = engine.state.revealed;
        // Сводка завершения больше не актуальна: экран соберёт её заново из
        // очереди и счётчиков при новом завершении (SM-013).
        showSessionNotice(AppLocalizations.of(context).reviewUndoneMessage);
      }
    } catch (_) {
      if (mounted) {
        showSessionNotice(AppLocalizations.of(context).reviewUndoError);
      }
    } finally {
      _undoRunning = false;
    }
  }

  /// Раскрывает ответ с haptic `selectionClick` (SPEC A4.4).
  void _reveal() {
    final PracticeSessionEngine? engine = _engine;
    if (engine == null || engine.state.revealed || engine.state.isCompleted) {
      return;
    }
    if (_hapticsEnabled) unawaited(HapticFeedback.selectionClick());
    final String cardId = engine.state.current!.id;
    engine.reveal();
    _flipTimer?.cancel();
    _ratingDockVisible = false;
    final Duration delay = AppMotion.reduce(context)
        ? Duration.zero
        : kClassicStudyFlipDuration;
    _flipTimer = Timer(delay, () {
      if (!mounted) return;
      final PracticeSessionState? current = _engine?.state;
      if (current == null ||
          !current.revealed ||
          current.current?.id != cardId ||
          current.isCompleted) {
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
    final PracticeSessionState? state = _engine?.state;
    if (state == null) return KeyEventResult.ignored;
    return handleReviewSessionKey(
      event: event,
      revealed: state.revealed,
      // SM-013: на экране завершения тренировки Undo тоже доступен — это то же
      // действие, что и в шапке сессии.
      canUndo: state.undoCount > 0 && !state.busy,
      onReveal: _reveal,
      onRate: (Rating rating) => unawaited(_rate(rating)),
      onUndo: () => unawaited(_undo()),
      scroll: state.current == null ? null : _scrollFor(state.current!.id),
    );
  }

  Future<void> _confirmExit() async {
    final PracticeSessionState? state = _engine?.state;
    // Завершённая/пустая тренировка: выходить сразу, без лишнего диалога.
    if (state == null || state.isCompleted || state.total == 0 || _loadFailed) {
      _leave();
      return;
    }
    final bool confirmed = await confirmReviewExit(
      context,
      kind: SessionExitKind.practice,
    );
    if (confirmed && mounted) _leave();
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
    final PracticeSessionState? state = _engine?.state;
    final String? rawExcerpt = state?.current?.sourceExcerpt;
    final String? excerpt = (rawExcerpt == null || rawExcerpt.trim().isEmpty)
        ? null
        : rawExcerpt;
    final bool terminal =
        !_loading &&
        !_loadFailed &&
        state != null &&
        (state.total == 0 || state.isCompleted);
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (bool didPop, Object? result) {
        if (didPop) return;
        unawaited(_confirmExit());
      },
      child: Scaffold(
        backgroundColor: ClassicStudyTheme.canvas(context),
        appBar: terminal
            ? null
            : ClassicStudyAppBar(
                title: l10n.practiceTitle,
                current: state == null
                    ? 1
                    : (state.ratedCount + 1).clamp(
                        1,
                        state.total == 0 ? 1 : state.total,
                      ),
                total: state?.total ?? 0,
                showProgress:
                    !_loading &&
                    !_loadFailed &&
                    state != null &&
                    state.total > 0,
                undoEnabled:
                    state != null && state.undoCount > 0 && !state.busy,
                onUndo: _undo,
                whyExcerpt: excerpt,
                onClose: _confirmExit,
                // TASK 04 (M-10): смысл режима доступен по кнопке «i».
                infoMessage: l10n.practiceSubtitle,
                infoTooltip: l10n.practiceInfoTooltip,
              ),
        body: Focus(
          autofocus: true,
          onKeyEvent: _handleKey,
          child: terminal
              ? SafeArea(child: _buildBody(context, l10n, state))
              : _buildBody(context, l10n, state),
        ),
      ),
    );
  }

  Widget _buildBody(
    BuildContext context,
    AppLocalizations l10n,
    PracticeSessionState? state,
  ) {
    if (_loading) return const ReviewLoadingView();
    if (_loadFailed || state == null) {
      return ReviewLoadErrorView(onRetry: _retry);
    }
    if (state.total == 0) {
      return ReviewCompletionEmptyView(
        title: l10n.practiceEmptyTitle,
        message: l10n.practiceEmptyMessage,
        onBack: _leave,
        notice: sessionNotice == null ? null : buildSessionNotice(),
      );
    }
    if (state.isCompleted) {
      return SessionCompletionView(
        data: PracticeCompletion(
          ratedCount: state.ratedCount,
          totalCount: state.total,
          origin: SessionOrigin.deck,
        ),
        onPrimary: _leave,
        // SM-013: завершение после последней оценки даёт отменить её — движок
        // возвращает карточку и удаляет именно последнюю запись тренировки.
        onUndo: state.undoCount > 0 ? _undo : null,
        undoEnabled: !state.busy,
        notice: sessionNotice == null ? null : buildSessionNotice(),
      );
    }
    final Card card = state.current!;
    return ClassicStudyScene(
      card: card,
      revealed: state.revealed,
      showRatings: state.revealed && _ratingDockVisible,
      enabled: !state.busy,
      onTap: _reveal,
      onReveal: _reveal,
      onRating: (Rating rating) => unawaited(_rate(rating)),
      scrollController: _scrollFor(card.id),
      mediaBytes: _media.bytes,
      mediaMetadata: _media.metadata,
      onRetryMedia: () => _retryMedia(card),
      cardWrapperKey: const ValueKey<String>('practice-card'),
      revealKey: const ValueKey<String>('practice-reveal'),
      notice: sessionNotice == null ? null : buildSessionNotice(),
    );
  }
}
