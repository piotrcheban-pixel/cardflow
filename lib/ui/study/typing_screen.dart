import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart' hide Card;

import 'package:tezo/domain/cards/card.dart';
import 'package:tezo/domain/scheduling/rating.dart';
import 'package:tezo/domain/study/answer_matcher.dart';
import 'package:tezo/domain/study/answer_type.dart';
import 'package:tezo/domain/study/study_mode.dart';
import 'package:tezo/domain/study/study_queue.dart';
import 'package:tezo/l10n/app_localizations.dart';
import 'package:tezo/ui/cards/content/card_content_view.dart';
import 'package:tezo/ui/review/classic/classic_study_app_bar.dart';
import 'package:tezo/ui/review/classic/classic_study_theme.dart';
import 'package:tezo/ui/review/review_chrome.dart';
import 'package:tezo/ui/review/session_media.dart';
import 'package:tezo/ui/review/session_notice.dart';
import 'package:tezo/ui/review/study_frame/study_action_dock.dart';
import 'package:tezo/ui/review/study_frame/study_feedback_panel.dart';
import 'package:tezo/ui/review/study_frame/study_frame_metrics.dart';
import 'package:tezo/ui/review/study_frame/study_scene.dart';
import 'package:tezo/ui/state/app_providers.dart';
import 'package:tezo/ui/study/study_session_chrome.dart';
import 'package:tezo/ui/study/study_session_controller.dart';
import 'package:tezo/ui/study/typing_answer_comparison.dart';
import 'package:tezo/ui/theme/app_tokens.dart';
import 'package:tezo/ui/theme/app_typography.dart';

/// Режим «Ввод ответа» (7.15): вспомнил и ввёл, как в Quizlet Write.
///
/// exact — зелёное, Good; almost — жёлтое «Почти!», Hard; wrong — красное с
/// понятным сравнением, Again. «Я был прав» после wrong/almost меняет оценку на
/// Good (undo + повторная запись), «Показать ответ» — сдался, Again.
///
/// REDESIGN-17 (CF-17, этап Typing): экран переведён на общий каркас Study —
/// шапка Classic с позицией/сегментами, `StudyScene` с верхней привязкой,
/// одна панель обратной связи и нижний док действий. Механика режима не
/// меняется: сравнение (`matchCardAnswer`), оценки, «Показать ответ»,
/// «Я был прав», undo, FSRS/тренировка по due и итоги — прежние. Меняется
/// представление: поле ввода подписано «Ваш ответ», после проверки становится
/// `readOnly` (а не выключенным), а сравнение показывает две подписанные строки
/// вместо нечитаемого посимвольного diff в одну строку.
class TypingScreen extends ConsumerStatefulWidget {
  /// Создаёт экран для колоды [deckId].
  const TypingScreen({required this.deckId, super.key});

  /// Колода.
  final String deckId;

  @override
  ConsumerState<TypingScreen> createState() => _TypingScreenState();
}

class _TypingScreenState extends ConsumerState<TypingScreen>
    with SessionNoticeMixin<TypingScreen> {
  StudySessionController? _controller;
  SessionMedia _media = SessionMedia.empty;
  final TextEditingController _input = TextEditingController();

  /// Фокус экрана: после проверки клавиатура закрывается, а Enter («Далее»)
  /// продолжает работать — событие приходит в этот узел, а не в поле.
  final FocusNode _screenFocus = FocusNode(debugLabel: 'typing-screen');
  bool _loading = true;
  bool _loadFailed = false;
  bool _completionHapticPlayed = false;
  bool _gaveUp = false;
  bool _iWasRight = false;
  AnswerMatch? _match;
  Card? _answeredCard;

  /// Seed перемешивания очереди этой сессии (P5, ADR-088).
  int? _seed;

  bool get _hapticsEnabled => ref.read(effectiveAppSettingsProvider).haptics;

  @override
  void initState() {
    super.initState();
    // P5 (ADR-088): новый seed на каждую новую сессию. Хранится в состоянии
    // экрана, поэтому повторная загрузка после сбоя порядок не меняет.
    _seed = ref.read(sessionSeedSourceProvider).nextSeed();
    unawaited(_load());
  }

  @override
  void dispose() {
    _controller?.removeListener(_onChanged);
    _controller?.dispose();
    _input.dispose();
    _screenFocus.dispose();
    super.dispose();
  }

  void _onChanged() {
    if (mounted) setState(() {});
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _loadFailed = false;
      _resetAnswer();
    });
    try {
      final List<Card> cards = await ref
          .read(cardRepositoryProvider)
          .cardsByDeck(widget.deckId);
      // RM-01: очередь и счётчик доступности режима строятся по одному
      // Study-eligible набору (suspended/отложенные исключены).
      final List<Card> eligible = studyEligibleCards(
        cards,
        now: DateTime.now(),
      );
      final List<Card> typable = eligible
          .where(AnswerTypes.isTypable)
          .toList(growable: false);
      final SessionMedia media = await loadSessionMedia(ref, typable);
      if (!mounted) return;
      final StudySessionController controller = StudySessionController(
        cards: typable,
        mode: StudyMode.typing,
        scheduler: ref.read(schedulerProvider),
        reviewRepository: ref.read(reviewRepositoryProvider),
        practiceRepository: ref.read(practiceRepositoryProvider),
        clock: DateTime.now,
        seed: _seed,
      )..addListener(_onChanged);
      controller.start();
      setState(() {
        _controller = controller;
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

  void _retry() {
    _controller?.removeListener(_onChanged);
    _controller?.dispose();
    _controller = null;
    unawaited(_load());
  }

  void _resetAnswer() {
    _match = null;
    _answeredCard = null;
    _gaveUp = false;
    _iWasRight = false;
    _input.clear();
  }

  Future<void> _submit() async {
    final StudySessionController? controller = _controller;
    if (controller == null || controller.state.busy || _match != null) return;
    final StudySessionItem? item = controller.state.current;
    if (item == null) return;
    final String input = _input.text.trim();
    if (input.isEmpty) return;
    final AnswerMatch match = matchCardAnswer(item.card, input);
    setState(() {
      _match = match;
      _answeredCard = item.card;
      _gaveUp = false;
    });
    _screenFocus.requestFocus();
    if (_hapticsEnabled) {
      unawaited(switch (match.result) {
        AnswerMatchResult.exact => HapticFeedback.lightImpact(),
        AnswerMatchResult.almost => HapticFeedback.selectionClick(),
        AnswerMatchResult.wrong => HapticFeedback.heavyImpact(),
      });
    }
    await _record(match);
  }

  Future<void> _showAnswer() async {
    final StudySessionController? controller = _controller;
    if (controller == null || controller.state.busy || _match != null) return;
    final StudySessionItem? item = controller.state.current;
    if (item == null) return;
    final AnswerMatch match = AnswerMatch(
      result: AnswerMatchResult.wrong,
      expected: item.card.back,
      normalizedInput: '',
    );
    setState(() {
      _match = match;
      _answeredCard = item.card;
      _gaveUp = true;
    });
    _screenFocus.requestFocus();
    if (_hapticsEnabled) unawaited(HapticFeedback.heavyImpact());
    await _record(match);
  }

  Future<void> _record(AnswerMatch match) async {
    final StudySessionController? controller = _controller;
    if (controller == null) return;
    final Rating rating = switch (match.result) {
      AnswerMatchResult.exact => Rating.good,
      AnswerMatchResult.almost => Rating.hard,
      AnswerMatchResult.wrong => Rating.again,
    };
    try {
      await controller.answer(rating: rating, wasCorrect: match.isCorrect);
      if (mounted) setState(() {});
    } catch (_) {
      if (!mounted) return;
      setState(_resetAnswer);
      showSessionNotice(AppLocalizations.of(context).reviewSaveError);
    }
  }

  /// «Я был прав»: меняет последнюю оценку на Good (undo + повторная запись).
  Future<void> _overrideCorrect() async {
    final StudySessionController? controller = _controller;
    final AnswerMatch? match = _match;
    if (controller == null ||
        match == null ||
        match.result == AnswerMatchResult.exact ||
        _gaveUp) {
      return;
    }
    try {
      final bool undone = await controller.undo();
      if (!undone) return;
      final bool answered = await controller.answer(
        rating: Rating.good,
        wasCorrect: true,
      );
      if (!answered || !mounted) return;
      setState(() {
        _iWasRight = true;
        _match = AnswerMatch(
          result: AnswerMatchResult.exact,
          expected: match.expected,
          normalizedInput: match.normalizedInput,
          diff: const <AnswerDiffOp>[],
        );
      });
      if (_hapticsEnabled) unawaited(HapticFeedback.lightImpact());
    } catch (_) {
      if (!mounted) return;
      showSessionNotice(AppLocalizations.of(context).reviewSaveError);
    }
  }

  void _next() {
    if (!mounted) return;
    setState(_resetAnswer);
    final StudySessionController? controller = _controller;
    if (controller?.state.isCompleted ?? false) {
      if (!_completionHapticPlayed && _hapticsEnabled) {
        _completionHapticPlayed = true;
        unawaited(HapticFeedback.mediumImpact());
      }
    }
  }

  Future<void> _undo() async {
    final StudySessionController? controller = _controller;
    if (controller == null) return;
    try {
      final bool undone = await controller.undo();
      if (undone && mounted) {
        _completionHapticPlayed = false;
        setState(_resetAnswer);
        showSessionNotice(AppLocalizations.of(context).reviewUndoneMessage);
      }
    } catch (_) {
      if (mounted) {
        showSessionNotice(AppLocalizations.of(context).reviewUndoError);
      }
    }
  }

  Future<void> _confirmExit() async {
    // Итоги и пустая очередь: терять нечего — выходим без диалога (N7).
    final bool nothingToLose =
        (_controller?.state.isCompleted ?? true) ||
        (_controller?.state.total ?? 0) == 0;
    if (nothingToLose) {
      if (mounted && context.canPop()) context.pop();
      return;
    }
    final bool confirmed = await confirmReviewExit(
      context,
      kind: SessionExitKind.study,
    );
    if (confirmed && mounted && context.canPop()) context.pop();
  }

  /// Повтор чтения медиа карточки после ошибки изображения (7.19).
  Future<void> _retryMedia(Card card) async {
    final SessionMedia updated = await reloadSessionMedia(ref, <Card>[
      card,
    ], _media);
    if (!mounted) return;
    setState(() => _media = updated);
  }

  /// Enter: до проверки — отправить ответ, после — «Далее».
  ///
  /// Поле ввода перехватывает Enter, пока в нём фокус (штатная отправка), а
  /// этот обработчик отвечает за состояние после проверки, когда поле уже
  /// `readOnly` и фокуса не имеет.
  KeyEventResult _handleKey(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    final LogicalKeyboardKey key = event.logicalKey;
    if (key != LogicalKeyboardKey.enter &&
        key != LogicalKeyboardKey.numpadEnter) {
      return KeyEventResult.ignored;
    }
    if (_match != null) {
      _next();
      return KeyEventResult.handled;
    }
    if (_input.text.trim().isEmpty) return KeyEventResult.ignored;
    unawaited(_submit());
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final StudySessionState? state = _controller?.state;
    final AnswerMatch? match = _match;
    final Card? current = _answeredCard ?? state?.current?.card;
    final String? rawExcerpt = current?.sourceExcerpt;
    final String? excerpt = (rawExcerpt == null || rawExcerpt.trim().isEmpty)
        ? null
        : rawExcerpt;
    final int total = state?.total ?? 0;
    final bool terminal =
        !_loading &&
        !_loadFailed &&
        state != null &&
        (state.total == 0 || (state.isCompleted && match == null));
    // Пока на экране отвеченный вопрос, счётчик показывает его номер
    // (аудит 2.0, P2-02), а не следующий.
    final int answeredCount = state?.answeredCount ?? 0;
    final int currentIndex = total == 0
        ? 1
        : (match == null ? answeredCount + 1 : answeredCount).clamp(1, total);
    // RM-05: фаза записи, которую отменит следующее нажатие Undo.
    final StudySessionPhase? undoPhase = state != null && state.undoCount > 0
        ? state.undoPhase
        : null;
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
                title: l10n.typingTitle,
                current: currentIndex,
                total: total,
                showProgress: !_loading && !_loadFailed && total > 0,
                undoEnabled:
                    state != null && state.undoCount > 0 && !state.busy,
                onUndo: _undo,
                undoTooltip: undoPhase == StudySessionPhase.retry
                    ? l10n.studyUndoTargetRetry
                    : l10n.studyUndoTargetInitial,
                whyExcerpt: excerpt,
                onClose: _confirmExit,
              ),
        body: Focus(
          focusNode: _screenFocus,
          onKeyEvent: _handleKey,
          child: Column(
            children: <Widget>[
              if (!terminal && undoPhase != null)
                StudyUndoTargetHint(phase: undoPhase),
              Expanded(
                child: terminal
                    ? SafeArea(child: _buildBody(context, l10n, state))
                    : _buildBody(context, l10n, state),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildBody(
    BuildContext context,
    AppLocalizations l10n,
    StudySessionState? state,
  ) {
    if (_loading) return const ReviewLoadingView();
    if (_loadFailed || state == null) {
      return ReviewLoadErrorView(onRetry: _retry);
    }
    if (state.total == 0) {
      return ReviewEmptyView(
        title: l10n.typingEmptyTitle,
        message: l10n.typingEmptyMessage,
        onBack: () {
          if (context.canPop()) context.pop();
        },
      );
    }
    final AnswerMatch? match = _match;
    if (state.isCompleted && match == null) {
      // RM-05: лицевой результат — основной проход; повторение показывается
      // отдельным блоком и не подменяет результат теста.
      final StudySessionResult initial = _controller!.initialResult;
      return StudyResultsView(
        accuracy: initial.accuracy,
        correct: initial.correctCount,
        total: initial.answeredCount,
        retryResult: _controller!.retryPhaseResult,
        mistakes: _controller!.wrongCards,
        onRepeatMistakes: _controller!.wrongCards.isEmpty
            ? null
            : () {
                _controller!.repeatMistakes();
                _completionHapticPlayed = false;
                setState(_resetAnswer);
              },
        onDone: () {
          if (context.canPop()) context.pop();
        },
      );
    }
    final Card card = _answeredCard ?? state.current!.card;
    return StudyScene(
      dock: _buildDock(context, l10n, state, match),
      notice: _buildNotice(l10n),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          StudyQuestionCard(
            studyFrame: true,
            child: CardContentView(
              key: ValueKey<String>('typing-question-${card.id}'),
              card: card,
              side: card.front,
              revealed: false,
              showAllFormulas: true,
              faceKey: const ValueKey<String>('typing-question-face'),
              questionStyle: AppTypography.studyTaskQuestion(
                context,
                color: ClassicStudyTheme.ink(context),
              ),
              mediaBytes: _media.bytes,
              mediaMetadata: _media.metadata,
              onRetryMedia: () => _retryMedia(card),
            ),
          ),
          const SizedBox(height: StudyFrameMetrics.questionGap),
          _buildAnswerField(context, l10n, checked: match != null),
          if (match != null) ...<Widget>[
            const SizedBox(height: StudyFrameMetrics.feedbackGap),
            _buildFeedback(context, l10n, match),
          ],
        ],
      ),
    );
  }

  /// Сообщение сессии над доком (REDESIGN-21, AUD-18-01).
  Widget? _buildNotice(AppLocalizations _) {
    if (sessionNotice == null) return null;
    return buildSessionNotice();
  }

  /// Поле ввода ответа: до проверки — обычное, после — `readOnly`.
  ///
  /// TY-03: `enabled: false` красил введённый текст в цвет подсказки, и
  /// «проверено» выглядело как пустой placeholder. Поэтому ввод не выключается,
  /// а переходит в `readOnly`: текст остаётся обычного цвета, курсора и рамки
  /// фокуса нет, поле вне фокуса (клавиатура закрыта), но содержимое читаемо.
  Widget _buildAnswerField(
    BuildContext context,
    AppLocalizations l10n, {
    required bool checked,
  }) {
    final Color ink = ClassicStudyTheme.ink(context);
    final Color muted = ClassicStudyTheme.muted(context);
    final Color divider = ClassicStudyTheme.divider(context);
    final Color primary = ClassicStudyTheme.primary(context);
    // Граница активного поля — контрастный токен схемы (≥ 3:1), как у полей
    // приложения; после проверки поле перестаёт быть контролом, и достаточно
    // тонкого разделителя: оно не выглядит приглашением к вводу.
    final Color outline = Theme.of(context).colorScheme.outline;
    final BorderRadius radius = BorderRadius.circular(AppRadii.input);

    OutlineInputBorder border(Color color, [double width = 1]) =>
        OutlineInputBorder(
          borderRadius: radius,
          borderSide: BorderSide(color: color, width: width),
        );

    return ExcludeFocus(
      excluding: checked,
      child: TextField(
        key: const ValueKey<String>('typing-input'),
        controller: _input,
        autofocus: true,
        readOnly: checked,
        showCursor: !checked,
        textInputAction: TextInputAction.done,
        style: AppTypography.studyTaskBody(context, color: ink),
        onSubmitted: (_) => checked ? _next() : _submit(),
        decoration: InputDecoration(
          labelText: l10n.typingYourAnswer,
          // TY-03: после проверки подсказки нет — серый плейсхолдер в
          // завершённом поле и выглядел как «поле ещё не заполнено».
          hintText: checked ? null : l10n.typingInputLabel,
          floatingLabelBehavior: FloatingLabelBehavior.always,
          labelStyle: AppTypography.studyLabel(context, color: muted),
          hintStyle: AppTypography.studyTaskBody(
            context,
            color: muted.withValues(alpha: 0.72),
          ),
          filled: true,
          fillColor: checked
              ? ClassicStudyTheme.canvas(context)
              : ClassicStudyTheme.surface(context),
          contentPadding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.md,
            vertical: AppSpacing.sm + 2,
          ),
          border: border(checked ? divider : outline),
          enabledBorder: border(checked ? divider : outline),
          focusedBorder: checked ? border(divider) : border(primary, 1.6),
          disabledBorder: border(divider),
        ),
      ),
    );
  }

  /// Обратная связь: тон и заголовок режима + две подписанные строки.
  Widget _buildFeedback(
    BuildContext context,
    AppLocalizations l10n,
    AnswerMatch match,
  ) {
    final (StudyFeedbackTone tone, String title) = switch (match.result) {
      AnswerMatchResult.exact => (
        StudyFeedbackTone.correct,
        l10n.typingCorrect,
      ),
      AnswerMatchResult.almost => (StudyFeedbackTone.almost, l10n.typingAlmost),
      AnswerMatchResult.wrong => (StudyFeedbackTone.wrong, l10n.typingWrong),
    };
    final bool compare = _gaveUp || match.result != AnswerMatchResult.exact;
    return StudyFeedbackPanel(
      key: const ValueKey<String>('typing-feedback-panel'),
      titleKey: const ValueKey<String>('typing-feedback'),
      tone: tone,
      title: title,
      child: compare
          ? TypingAnswerComparison(match: match, gaveUp: _gaveUp)
          : const SizedBox.shrink(),
    );
  }

  /// Нижний док: до проверки — «Проверить»/«Показать ответ», после — «Далее»
  /// и «Я был прав» (если ответ ещё можно оспорить).
  Widget _buildDock(
    BuildContext context,
    AppLocalizations l10n,
    StudySessionState state,
    AnswerMatch? match,
  ) {
    if (match == null) {
      return StudyActionDock(
        key: const ValueKey<String>('study-action-dock'),
        primary: _primaryAction(
          context,
          buttonKey: const ValueKey<String>('typing-check'),
          label: l10n.typingCheck,
          onPressed: state.busy ? null : _submit,
        ),
        secondary: _secondaryAction(
          context,
          buttonKey: const ValueKey<String>('typing-show-answer'),
          label: l10n.typingShowAnswer,
          onPressed: state.busy ? null : _showAnswer,
        ),
      );
    }
    final bool canOverride =
        !_gaveUp && match.result != AnswerMatchResult.exact && !_iWasRight;
    return StudyActionDock(
      key: const ValueKey<String>('study-action-dock'),
      primary: _primaryAction(
        context,
        buttonKey: const ValueKey<String>('typing-next'),
        label: l10n.typingNext,
        onPressed: _next,
      ),
      secondary: canOverride
          ? _secondaryAction(
              context,
              buttonKey: const ValueKey<String>('typing-i-was-right'),
              label: l10n.typingIWasRight,
              onPressed: state.busy ? null : _overrideCorrect,
            )
          : null,
    );
  }

  Widget _primaryAction(
    BuildContext context, {
    required Key buttonKey,
    required String label,
    required VoidCallback? onPressed,
  }) {
    return FilledButton(
      key: buttonKey,
      style: FilledButton.styleFrom(
        backgroundColor: ClassicStudyTheme.primary(context),
        foregroundColor: ClassicStudyTheme.onPrimary(context),
        minimumSize: const Size.fromHeight(StudyFrameMetrics.buttonHeight),
        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
        elevation: 0,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.all(
            Radius.circular(ClassicStudyTheme.controlRadius),
          ),
        ),
        textStyle: AppTypography.studyRatingLabel(context),
      ),
      onPressed: onPressed,
      child: Text(label),
    );
  }

  Widget _secondaryAction(
    BuildContext context, {
    required Key buttonKey,
    required String label,
    required VoidCallback? onPressed,
  }) {
    return OutlinedButton(
      key: buttonKey,
      style: OutlinedButton.styleFrom(
        foregroundColor: ClassicStudyTheme.ink(context),
        minimumSize: const Size.fromHeight(StudyFrameMetrics.buttonHeight),
        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
        side: BorderSide(
          color: ClassicStudyTheme.divider(context),
          width: AppSizes.borderWidth,
        ),
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.all(
            Radius.circular(ClassicStudyTheme.controlRadius),
          ),
        ),
        textStyle: AppTypography.studyRatingLabel(context),
      ),
      onPressed: onPressed,
      child: Text(label),
    );
  }
}
