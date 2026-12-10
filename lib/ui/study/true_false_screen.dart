import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart' hide Card;

import 'package:tezo/domain/cards/card.dart';
import 'package:tezo/domain/scheduling/rating.dart';
import 'package:tezo/domain/study/study_mode.dart';
import 'package:tezo/domain/study/study_queue.dart';
import 'package:tezo/domain/study/true_false_question.dart';
import 'package:tezo/l10n/app_localizations.dart';
import 'package:tezo/ui/cards/content/card_content_view.dart';
import 'package:tezo/ui/cards/content/card_text.dart';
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
import 'package:tezo/ui/theme/app_tokens.dart';
import 'package:tezo/ui/theme/app_typography.dart';

/// Режим «Верно/Неверно» (7.16).
///
/// Показывает front и утверждение (правильный ответ или дистрактор 50/50).
/// Кнопки ✓/✗ и свайп вправо/влево. FSRS пишется только для due-карточек:
/// верно → Good, неверно → Again (ADR-032).
///
/// REDESIGN-17 (CF-17): экран переведён на общий каркас Study — шапка
/// [ClassicStudyAppBar] с позицией, [StudyScene] с верхней привязкой,
/// [StudyQuestionCard] и одна панель обратной связи [StudyFeedbackPanel].
/// Кнопки «Верно/Неверно» остаются собственным взаимодействием режима: при
/// системном кегле ≥ 130 % или нехватке ширины они встают в колонку; после
/// ответа выбранная кнопка сохраняет состояние, а вторая показывает правильный
/// вариант. Механика (свайп, проверка, FSRS/тренировка, undo, завершение) не
/// меняется.
class TrueFalseScreen extends ConsumerStatefulWidget {
  /// Создаёт экран для колоды [deckId].
  const TrueFalseScreen({required this.deckId, super.key});

  /// Колода.
  final String deckId;

  @override
  ConsumerState<TrueFalseScreen> createState() => _TrueFalseScreenState();
}

class _TrueFalseScreenState extends ConsumerState<TrueFalseScreen>
    with SessionNoticeMixin<TrueFalseScreen> {
  StudySessionController? _controller;
  Map<String, TrueFalseQuestion> _questions =
      const <String, TrueFalseQuestion>{};
  SessionMedia _media = SessionMedia.empty;
  bool _loading = true;
  bool _loadFailed = false;
  bool _completionHapticPlayed = false;
  bool? _userSaysTrue;
  bool? _wasCorrect;
  Card? _answeredCard;

  /// Seed новой сессии (P5, ADR-088): перемешивает очередь и выбор
  /// альтернативного ответа, чтобы повторный запуск не повторял задание.
  int? _seed;

  bool get _hapticsEnabled => ref.read(effectiveAppSettingsProvider).haptics;

  @override
  void initState() {
    super.initState();
    _seed = ref.read(sessionSeedSourceProvider).nextSeed();
    unawaited(_load());
  }

  @override
  void dispose() {
    _controller?.removeListener(_onChanged);
    _controller?.dispose();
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
      // RM-01: вопросы и альтернативы строятся только по Study-eligible
      // набору, тому же, что использует счётчик доступности листа режимов.
      final List<Card> eligible = studyEligibleCards(
        cards,
        now: DateTime.now(),
      );
      final List<TrueFalseQuestion> questions = buildTrueFalseQuestions(
        cards: eligible,
        // P5: альтернатива тоже выбирается по seed-у сессии, а не по номеру
        // колоды — иначе каждое новое прохождение повторяло бы ту же пару.
        seed: _seed ?? widget.deckId.hashCode,
      );
      final Map<String, TrueFalseQuestion> byCard = <String, TrueFalseQuestion>{
        for (final TrueFalseQuestion question in questions)
          question.card.id: question,
      };
      final List<Card> queue = <Card>[
        for (final Card card in eligible)
          if (byCard.containsKey(card.id)) card,
      ];
      final SessionMedia media = await loadSessionMedia(ref, queue);
      if (!mounted) return;
      final StudySessionController controller = StudySessionController(
        cards: queue,
        mode: StudyMode.trueFalse,
        scheduler: ref.read(schedulerProvider),
        reviewRepository: ref.read(reviewRepositoryProvider),
        practiceRepository: ref.read(practiceRepositoryProvider),
        clock: DateTime.now,
        seed: _seed,
      )..addListener(_onChanged);
      controller.start();
      setState(() {
        _controller = controller;
        _questions = byCard;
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

  /// Сообщение сессии над доком (REDESIGN-21, AUD-18-01).
  Widget? _buildNotice(AppLocalizations _) {
    if (sessionNotice == null) return null;
    return buildSessionNotice();
  }

  void _resetAnswer() {
    _userSaysTrue = null;
    _wasCorrect = null;
    _answeredCard = null;
  }

  void _answer(bool userSaysTrue) {
    final StudySessionController? controller = _controller;
    if (controller == null || controller.state.busy || _userSaysTrue != null) {
      return;
    }
    final StudySessionItem? item = controller.state.current;
    if (item == null) return;
    final TrueFalseQuestion? question = _questions[item.card.id];
    if (question == null) return;
    final bool correct = userSaysTrue == question.isTrue;
    setState(() {
      _userSaysTrue = userSaysTrue;
      _wasCorrect = correct;
      _answeredCard = item.card;
    });
    if (_hapticsEnabled) {
      unawaited(
        correct ? HapticFeedback.lightImpact() : HapticFeedback.heavyImpact(),
      );
    }
    unawaited(_record(correct));
    // Находка F9: правильный ответ больше не улетает через 0,9 с — плашка
    // результата остаётся до явного «Далее», как и у ошибки. Единый паттерн
    // обратной связи в обоих случаях.
  }

  Future<void> _record(bool correct) async {
    final StudySessionController? controller = _controller;
    if (controller == null) return;
    try {
      await controller.answer(
        rating: correct ? Rating.good : Rating.again,
        wasCorrect: correct,
      );
      if (mounted) setState(() {});
    } catch (_) {
      if (!mounted) return;
      setState(_resetAnswer);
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

  void _onHorizontalDragEnd(DragEndDetails details) {
    final double velocity = details.primaryVelocity ?? 0;
    final double dx = details.localPosition.dx;
    if (velocity.abs() < 250 && dx.abs() < 40) return;
    _answer(velocity > 0 || dx > 0);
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
    final StudySessionState? state = _controller?.state;
    final Card? current = _answeredCard ?? state?.current?.card;
    final String? rawExcerpt = current?.sourceExcerpt;
    final String? excerpt = (rawExcerpt == null || rawExcerpt.trim().isEmpty)
        ? null
        : rawExcerpt;
    final int total = state?.total ?? 0;
    final bool answered = _userSaysTrue != null;
    final bool terminal =
        !_loading &&
        !_loadFailed &&
        state != null &&
        (state.total == 0 || (state.isCompleted && !answered));
    // Пока на экране отвеченный вопрос, счётчик показывает его номер
    // (аудит 2.0, P2-02), а не следующий.
    final int answeredCount = state?.answeredCount ?? 0;
    final int currentIndex = total == 0
        ? 1
        : (answered ? answeredCount : answeredCount + 1).clamp(1, total);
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
                title: l10n.trueFalseTitle,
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
        body: Column(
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
        title: l10n.trueFalseEmptyTitle,
        message: l10n.trueFalseEmptyMessage,
        onBack: () {
          if (context.canPop()) context.pop();
        },
      );
    }
    if (state.isCompleted && _userSaysTrue == null) {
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
    final TrueFalseQuestion question = _questions[card.id]!;
    final bool? correct = _wasCorrect;
    final bool answered = correct != null;
    final bool showExplanation = !answered || !correct || !question.isTrue;
    final Color ink = ClassicStudyTheme.ink(context);

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onHorizontalDragEnd: answered ? null : _onHorizontalDragEnd,
      child: StudyScene(
        notice: _buildNotice(l10n),
        dock: answered
            ? StudyActionDock(
                key: const ValueKey<String>('study-action-dock'),
                primary: FilledButton(
                  key: const ValueKey<String>('tf-next'),
                  style: FilledButton.styleFrom(
                    backgroundColor: ClassicStudyTheme.primary(context),
                    foregroundColor: ClassicStudyTheme.onPrimary(context),
                    minimumSize: const Size.fromHeight(
                      StudyFrameMetrics.buttonHeight,
                    ),
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.lg,
                    ),
                    elevation: 0,
                    shape: const RoundedRectangleBorder(
                      borderRadius: BorderRadius.all(
                        Radius.circular(ClassicStudyTheme.controlRadius),
                      ),
                    ),
                    textStyle: AppTypography.studyRatingLabel(context),
                  ),
                  onPressed: _next,
                  child: Text(l10n.trueFalseNext),
                ),
              )
            : null,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            StudyQuestionCard(
              studyFrame: true,
              child: CardContentView(
                key: ValueKey<String>('tf-question-${card.id}'),
                card: card,
                side: card.front,
                revealed: false,
                showAllFormulas: true,
                faceKey: const ValueKey<String>('tf-question-face'),
                questionStyle: AppTypography.studyTaskQuestion(
                  context,
                  color: ink,
                ),
                mediaBytes: _media.bytes,
                mediaMetadata: _media.metadata,
                onRetryMedia: () => _retryMedia(card),
              ),
            ),
            const SizedBox(height: StudyFrameMetrics.questionGap),
            DecoratedBox(
              decoration: BoxDecoration(
                color: ClassicStudyTheme.canvas(context),
                borderRadius: BorderRadius.circular(AppRadii.input),
                border: Border.all(
                  color: ClassicStudyTheme.divider(context),
                  width: AppSizes.borderWidth,
                ),
              ),
              child: Padding(
                padding: const EdgeInsets.all(AppSpacing.md),
                child: SizedBox(
                  width: double.infinity,
                  child: CardText(
                    key: const ValueKey<String>('tf-statement'),
                    source: l10n.trueFalseStatement(question.shownAnswer),
                    textAlign: TextAlign.center,
                    style: AppTypography.studyTaskBody(context, color: ink),
                  ),
                ),
              ),
            ),
            if (!answered) ...<Widget>[
              const SizedBox(height: AppSpacing.xs),
              // Аудит 2.0 (P3-09): подсказка о свайпе бессмысленна после
              // ответа — карточка уже не принимает жестов.
              Semantics(
                label: l10n.trueFalseSwipeHint,
                container: true,
                child: ExcludeSemantics(
                  child: Text(
                    l10n.trueFalseSwipeHint,
                    textAlign: TextAlign.center,
                    style: AppTypography.studyDockPrompt(
                      context,
                      color: ClassicStudyTheme.muted(context),
                    ),
                  ),
                ),
              ),
            ],
            const SizedBox(height: StudyFrameMetrics.questionGap),
            _TrueFalseChoices(
              question: question,
              selected: _userSaysTrue,
              correct: correct,
              onSelected: answered || state.busy ? null : _answer,
            ),
            if (answered) ...<Widget>[
              const SizedBox(height: StudyFrameMetrics.feedbackGap),
              StudyFeedbackPanel(
                key: const ValueKey<String>('tf-feedback-panel'),
                titleKey: const ValueKey<String>('tf-feedback'),
                tone: correct
                    ? StudyFeedbackTone.correct
                    : StudyFeedbackTone.wrong,
                title: correct ? l10n.trueFalseCorrect : l10n.trueFalseWrong,
                child: showExplanation
                    ? CardText(
                        key: const ValueKey<String>('tf-explanation'),
                        source: l10n.trueFalseExplanation(question.card.back),
                        style: AppTypography.studyTaskBody(context),
                      )
                    : const SizedBox.shrink(),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Две кнопки бинарного выбора: ряд или колонка по доступной ширине.
class _TrueFalseChoices extends StatelessWidget {
  const _TrueFalseChoices({
    required this.question,
    required this.selected,
    required this.correct,
    required this.onSelected,
  });

  final TrueFalseQuestion question;
  final bool? selected;
  final bool? correct;
  final ValueChanged<bool>? onSelected;

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        final bool stacked = _stacksFor(context, constraints.maxWidth);
        final Widget trueButton = _TrueFalseChoice(
          value: true,
          label: l10n.trueFalseTrueAction,
          visual: _visualFor(true),
          selected: selected == true,
          onPressed: onSelected == null ? null : () => onSelected!(true),
        );
        final Widget falseButton = _TrueFalseChoice(
          value: false,
          label: l10n.trueFalseFalseAction,
          visual: _visualFor(false),
          selected: selected == false,
          onPressed: onSelected == null ? null : () => onSelected!(false),
        );
        if (stacked) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              trueButton,
              const SizedBox(height: StudyFrameMetrics.actionGap),
              falseButton,
            ],
          );
        }
        return IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Expanded(child: trueButton),
              const SizedBox(width: StudyFrameMetrics.actionGap),
              Expanded(child: falseButton),
            ],
          ),
        );
      },
    );
  }

  _ChoiceVisual _visualFor(bool value) {
    final bool? wasCorrect = correct;
    if (wasCorrect == null) return _ChoiceVisual.neutral;
    if (selected == value) {
      return wasCorrect ? _ChoiceVisual.correct : _ChoiceVisual.wrong;
    }
    // После ошибки правильный вариант остаётся видимым и подсвечен, но
    // выбранным не считается.
    if (value == question.isTrue) return _ChoiceVisual.correct;
    return _ChoiceVisual.neutral;
  }

  /// Колонка — при 130–150 % системного кегля или когда измеренная подпись
  /// с иконкой не помещается в половину реальной доступной ширины.
  bool _stacksFor(BuildContext context, double availableWidth) {
    final TextScaler scaler = MediaQuery.textScalerOf(context);
    if (scaler.scale(1) >= StudyFrameMetrics.stackTextScale) return true;
    final AppLocalizations l10n = AppLocalizations.of(context);
    final TextStyle style = AppTypography.studyRatingLabel(context);
    final double labelWidth = math.max(
      _textWidth(l10n.trueFalseTrueAction, style, scaler),
      _textWidth(l10n.trueFalseFalseAction, style, scaler),
    );
    final double needed =
        labelWidth +
        AppSizes.icon +
        AppSpacing.xs +
        AppSpacing.md * 2 +
        AppSizes.borderWidth * 4;
    final double perButton = (availableWidth - StudyFrameMetrics.actionGap) / 2;
    return perButton < needed;
  }

  double _textWidth(String text, TextStyle style, TextScaler scaler) {
    final TextPainter painter = TextPainter(
      text: TextSpan(text: text, style: style),
      textDirection: TextDirection.ltr,
      textScaler: scaler,
      maxLines: 1,
    )..layout();
    final double width = painter.width;
    painter.dispose();
    return width;
  }
}

/// Визуальное состояние кнопки ответа.
enum _ChoiceVisual { neutral, correct, wrong }

/// Одна кнопка «Верно»/«Неверно» с иконкой и состоянием результата.
class _TrueFalseChoice extends StatelessWidget {
  const _TrueFalseChoice({
    required this.value,
    required this.label,
    required this.visual,
    required this.selected,
    required this.onPressed,
  });

  final bool value;
  final String label;
  final _ChoiceVisual visual;
  final bool selected;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;
    final (Color fill, Color foreground, IconData icon) = switch (visual) {
      _ChoiceVisual.neutral => (
        ClassicStudyTheme.surface(context),
        ClassicStudyTheme.ink(context),
        value ? Icons.check : Icons.close,
      ),
      _ChoiceVisual.correct => (
        AppColors.feedbackCorrectBackground(scheme),
        AppColors.feedbackCorrectForeground(scheme),
        Icons.check_circle,
      ),
      _ChoiceVisual.wrong => (
        AppColors.feedbackWrongBackground(scheme),
        AppColors.feedbackWrongForeground(scheme),
        Icons.cancel,
      ),
    };
    final Color iconColor = switch (visual) {
      _ChoiceVisual.neutral =>
        value ? AppColors.deckMintText(scheme) : scheme.error,
      _ChoiceVisual.correct => AppColors.feedbackCorrectForeground(scheme),
      _ChoiceVisual.wrong => AppColors.feedbackWrongForeground(scheme),
    };
    final Color borderColor = switch (visual) {
      _ChoiceVisual.neutral => ClassicStudyTheme.track(context),
      _ChoiceVisual.correct => AppColors.feedbackCorrectForeground(scheme),
      _ChoiceVisual.wrong => AppColors.feedbackWrongForeground(scheme),
    };
    final double borderWidth = switch (visual) {
      _ChoiceVisual.neutral => AppSizes.borderWidth,
      _ChoiceVisual.correct => selected ? 2 : 1.5,
      _ChoiceVisual.wrong => 2,
    };
    final String? stateLabel = switch (visual) {
      _ChoiceVisual.neutral => null,
      _ChoiceVisual.correct =>
        selected ? l10n.trueFalseCorrect : l10n.studyCorrectAnswerLabel,
      _ChoiceVisual.wrong => l10n.trueFalseWrong,
    };
    final String semanticsLabel = stateLabel == null
        ? label
        : '$label, $stateLabel';
    final String keyName = value ? 'tf-true' : 'tf-false';
    return Semantics(
      key: ValueKey<String>(keyName),
      button: true,
      selected: selected,
      label: semanticsLabel,
      child: ExcludeSemantics(
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 56),
          child: Material(
            key: ValueKey<String>('$keyName-face'),
            color: fill,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(AppRadii.input),
              side: BorderSide(color: borderColor, width: borderWidth),
            ),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: onPressed,
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.md,
                  vertical: AppSpacing.sm,
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Icon(icon, size: AppSizes.icon, color: iconColor),
                    const SizedBox(width: AppSpacing.xs),
                    Flexible(
                      child: Text(
                        label,
                        maxLines: 1,
                        softWrap: false,
                        overflow: TextOverflow.visible,
                        style: AppTypography.studyRatingLabel(
                          context,
                          color: foreground,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
