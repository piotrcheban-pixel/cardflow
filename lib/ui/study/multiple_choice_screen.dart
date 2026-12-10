import 'dart:async';

import 'package:flutter/physics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart' hide Card;

import 'package:tezo/domain/cards/card.dart';
import 'package:tezo/domain/cards/latex_markup.dart';
import 'package:tezo/domain/scheduling/rating.dart';
import 'package:tezo/domain/study/answer_type.dart';
import 'package:tezo/domain/study/distractor_generator.dart';
import 'package:tezo/domain/study/study_mode.dart';
import 'package:tezo/domain/study/study_queue.dart';
import 'package:tezo/l10n/app_localizations.dart';
import 'package:tezo/ui/cards/content/card_content_view.dart';
import 'package:tezo/ui/cards/content/card_text.dart';
import 'package:tezo/ui/motion.dart';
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

/// Снимок отвеченной карточки: вопрос остаётся на экране до «Далее».
class _AnsweredQuestion {
  const _AnsweredQuestion({
    required this.card,
    required this.options,
    required this.selectedIndex,
    required this.correct,
  });

  final Card card;
  final DistractorSet options;
  final int selectedIndex;
  final bool correct;
}

/// Режим «Тест» (SPEC A7.2-аналог, 7.15): вопрос и четыре варианта ответа.
///
/// REDESIGN-17 (CF-17): экран переведён на общий каркас Study — шапка Classic
/// с позицией/сегментами, `StudyScene` с верхней привязкой, одна панель
/// обратной связи и нижний док действий. Механика режима не меняется: выбор
/// варианта, проверка, FSRS/тренировка по due, клавиши 1–4/Enter, undo и
/// итоги — прежние.
class MultipleChoiceScreen extends ConsumerStatefulWidget {
  /// Создаёт экран для колоды [deckId].
  const MultipleChoiceScreen({required this.deckId, super.key});

  /// Колода.
  final String deckId;

  @override
  ConsumerState<MultipleChoiceScreen> createState() =>
      _MultipleChoiceScreenState();
}

class _MultipleChoiceScreenState extends ConsumerState<MultipleChoiceScreen>
    with SessionNoticeMixin<MultipleChoiceScreen> {
  StudySessionController? _controller;
  Map<String, DistractorSet> _options = const <String, DistractorSet>{};
  SessionMedia _media = SessionMedia.empty;
  bool _loading = true;
  bool _loadFailed = false;
  bool _completionHapticPlayed = false;
  _AnsweredQuestion? _answered;

  /// Seed новой сессии (P5, ADR-088): порядок карточек и вариантов ответа.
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
      _answered = null;
    });
    try {
      final List<Card> cards = await ref
          .read(cardRepositoryProvider)
          .cardsByDeck(widget.deckId);
      // RM-01: вопросы и дистракторы строятся только по Study-eligible набору,
      // тому же, что использует счётчик доступности листа режимов.
      final List<Card> eligible = studyEligibleCards(
        cards,
        now: DateTime.now(),
      );
      const DistractorGenerator generator = DistractorGenerator();
      final Map<String, DistractorSet> options = <String, DistractorSet>{};
      final List<Card> queue = <Card>[];
      for (final Card card in eligible) {
        if (!AnswerTypes.isChoice(card)) continue;
        final DistractorSet? set = generator.buildQuestion(
          card,
          eligible,
          // P5 (ADR-088): порядок вариантов задаётся seed-ом сессии, иначе
          // каждый новый «Тест» предлагал бы те же варианты в том же порядке.
          seed: _seed ?? 0,
        );
        if (set == null) continue;
        options[card.id] = set;
        queue.add(card);
      }
      final SessionMedia media = await loadSessionMedia(ref, queue);
      if (!mounted) return;
      final StudySessionController controller = StudySessionController(
        cards: queue,
        mode: StudyMode.test,
        scheduler: ref.read(schedulerProvider),
        reviewRepository: ref.read(reviewRepositoryProvider),
        practiceRepository: ref.read(practiceRepositoryProvider),
        clock: DateTime.now,
        seed: _seed,
      )..addListener(_onChanged);
      controller.start();
      setState(() {
        _controller = controller;
        _options = options;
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

  void _select(int index) {
    final StudySessionController? controller = _controller;
    if (controller == null || _answered != null || controller.state.busy) {
      return;
    }
    final StudySessionItem? item = controller.state.current;
    if (item == null) return;
    final DistractorSet? set = _options[item.card.id];
    if (set == null) return;
    final bool correct = index == set.correctIndex;
    if (_hapticsEnabled) {
      unawaited(
        correct ? HapticFeedback.lightImpact() : HapticFeedback.heavyImpact(),
      );
    }
    setState(() {
      _answered = _AnsweredQuestion(
        card: item.card,
        options: set,
        selectedIndex: index,
        correct: correct,
      );
    });
    unawaited(_record(correct));
    // Аудит 2.0 (P1-06): автопереход через 1,2 с не давал прочитать результат.
    // Теперь темп контролирует пользователь: «Далее» или Enter.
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
      setState(() => _answered = null);
      showSessionNotice(AppLocalizations.of(context).reviewSaveError);
    }
  }

  void _next() {
    if (!mounted) return;
    setState(() => _answered = null);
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
        setState(() => _answered = null);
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

  KeyEventResult _handleKey(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    final LogicalKeyboardKey key = event.logicalKey;
    if (key == LogicalKeyboardKey.enter ||
        key == LogicalKeyboardKey.numpadEnter) {
      if (_answered != null) {
        _next();
        return KeyEventResult.handled;
      }
      return KeyEventResult.ignored;
    }
    final int? index = switch (key) {
      LogicalKeyboardKey.digit1 || LogicalKeyboardKey.numpad1 => 0,
      LogicalKeyboardKey.digit2 || LogicalKeyboardKey.numpad2 => 1,
      LogicalKeyboardKey.digit3 || LogicalKeyboardKey.numpad3 => 2,
      LogicalKeyboardKey.digit4 || LogicalKeyboardKey.numpad4 => 3,
      _ => null,
    };
    if (index == null) return KeyEventResult.ignored;
    _select(index);
    return KeyEventResult.handled;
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
    final _AnsweredQuestion? answered = _answered;
    final Card? current = answered?.card ?? state?.current?.card;
    final String? rawExcerpt = current?.sourceExcerpt;
    final String? excerpt = (rawExcerpt == null || rawExcerpt.trim().isEmpty)
        ? null
        : rawExcerpt;
    final int total = state?.total ?? 0;
    final bool terminal =
        !_loading &&
        !_loadFailed &&
        state != null &&
        (state.total == 0 || (state.isCompleted && answered == null));
    // Пока на экране отвеченный вопрос, счётчик показывает его номер
    // (аудит 2.0, P2-02), а не следующий.
    final int answeredCount = state?.answeredCount ?? 0;
    final int currentIndex = total == 0
        ? 1
        : (answered == null ? answeredCount + 1 : answeredCount).clamp(
            1,
            total,
          );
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
                title: l10n.reviewModeTest,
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
          autofocus: true,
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
        title: l10n.testEmptyTitle,
        message: l10n.testEmptyMessage,
        onBack: () => context.canPop() ? context.pop() : null,
      );
    }
    final _AnsweredQuestion? answered = _answered;
    if (state.isCompleted && answered == null) {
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
                setState(() {});
              },
        onDone: () => context.canPop() ? context.pop() : null,
      );
    }
    final Card card = answered?.card ?? state.current!.card;
    final DistractorSet set =
        answered?.options ?? _options[card.id] ?? _options.values.first;
    return StudyScene(
      dock: answered == null
          ? null
          : StudyActionDock(
              key: const ValueKey<String>('study-action-dock'),
              primary: _nextButton(context, l10n),
            ),
      notice: _buildNotice(l10n),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          StudyQuestionCard(
            studyFrame: true,
            child: CardContentView(
              key: ValueKey<String>('mc-question-${card.id}'),
              card: card,
              side: card.front,
              revealed: false,
              showAllFormulas: true,
              faceKey: const ValueKey<String>('mc-question-face'),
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
          Text(
            l10n.studyChooseOne,
            key: const ValueKey<String>('test-choose-one'),
            style: AppTypography.studyDockPrompt(
              context,
              color: ClassicStudyTheme.muted(context),
            ),
          ),
          const SizedBox(height: AppSpacing.xs),
          for (var index = 0; index < set.options.length; index++)
            Padding(
              padding: const EdgeInsets.symmetric(
                vertical: StudyFrameMetrics.optionGap,
              ),
              child: _SpringOptionButton(
                key: ValueKey<String>('study-option-$index'),
                index: index,
                label: set.options[index],
                semanticLabel: l10n.testOptionLabel(
                  index + 1,
                  plainTextOfLatex(set.options[index]),
                ),
                selected: answered?.selectedIndex == index,
                state: _optionState(answered, set, index),
                onPressed: answered == null && !state.busy
                    ? () => _select(index)
                    : null,
              ),
            ),
          if (answered != null) ...<Widget>[
            const SizedBox(height: StudyFrameMetrics.feedbackGap),
            StudyFeedbackPanel(
              key: const ValueKey<String>('test-feedback'),
              titleKey: const ValueKey<String>('test-feedback-result'),
              tone: answered.correct
                  ? StudyFeedbackTone.correct
                  : StudyFeedbackTone.wrong,
              title: answered.correct
                  ? l10n.studyFeedbackCorrect
                  : l10n.studyFeedbackIncorrect,
              child: answered.correct
                  ? const SizedBox.shrink()
                  : Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        Text(
                          l10n.studyCorrectAnswerLabel,
                          style: Theme.of(context).textTheme.labelSmall,
                        ),
                        const SizedBox(height: 2),
                        CardText(
                          source: set.options[set.correctIndex],
                          style: AppTypography.studyTaskBody(context),
                        ),
                      ],
                    ),
            ),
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

  Widget _nextButton(BuildContext context, AppLocalizations l10n) {
    return FilledButton(
      key: const ValueKey<String>('test-next'),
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
      onPressed: _next,
      child: Text(l10n.testNext),
    );
  }

  _OptionVisual _optionState(
    _AnsweredQuestion? answered,
    DistractorSet set,
    int index,
  ) {
    if (answered == null) return _OptionVisual.neutral;
    if (index == set.correctIndex) return _OptionVisual.correct;
    if (index == answered.selectedIndex) return _OptionVisual.wrong;
    return _OptionVisual.neutral;
  }
}

/// Визуальное состояние варианта.
enum _OptionVisual { neutral, correct, wrong }

/// Вариант ответа с пружинной анимацией нажатия (SPEC A4.4).
class _SpringOptionButton extends StatefulWidget {
  const _SpringOptionButton({
    required this.label,
    required this.semanticLabel,
    required this.selected,
    required this.state,
    required this.onPressed,
    this.index = 0,
    super.key,
  });

  final String label;
  final String semanticLabel;
  final bool selected;
  final _OptionVisual state;
  final VoidCallback? onPressed;

  /// Порядковый номер варианта: буква A–D (аудит 2.0, P2-24).
  final int index;

  @override
  State<_SpringOptionButton> createState() => _SpringOptionButtonState();
}

class _SpringOptionButtonState extends State<_SpringOptionButton>
    with SingleTickerProviderStateMixin {
  late final AnimationController _scale = AnimationController.unbounded(
    vsync: this,
    value: 1,
  );

  @override
  void dispose() {
    _scale.dispose();
    super.dispose();
  }

  void _press() {
    _scale.value = 0.92;
    _scale.animateWith(
      SpringSimulation(AppMotion.standardSpring(), 0.92, 1, 0),
    );
    widget.onPressed?.call();
  }

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;
    final (Color? background, Color? foreground) = switch (widget.state) {
      _OptionVisual.correct => (
        AppColors.feedbackCorrectBackground(scheme),
        AppColors.feedbackCorrectForeground(scheme),
      ),
      _OptionVisual.wrong => (
        AppColors.feedbackWrongBackground(scheme),
        AppColors.feedbackWrongForeground(scheme),
      ),
      _OptionVisual.neutral => (null, null),
    };
    final bool neutral = widget.state == _OptionVisual.neutral;
    final Color fill = background ?? ClassicStudyTheme.surface(context);
    final Color text = foreground ?? ClassicStudyTheme.ink(context);
    final String letter = String.fromCharCode(0x41 + widget.index);
    final String? stateLabel = switch (widget.state) {
      _OptionVisual.correct => l10n.studyFeedbackCorrect,
      _OptionVisual.wrong => l10n.studyFeedbackIncorrect,
      _OptionVisual.neutral => null,
    };
    final IconData? feedbackIcon = switch (widget.state) {
      _OptionVisual.correct => Icons.check_circle,
      _OptionVisual.wrong => Icons.cancel,
      _OptionVisual.neutral => null,
    };
    final double minHeight =
        StudyFrameMetrics.optionMinHeight *
        AppAdaptive.factorForContext(context).clamp(1.0, 1.3);
    final BorderRadius radius = BorderRadius.circular(AppRadii.input);
    return Semantics(
      button: true,
      selected: widget.selected,
      // Цвет и иконка — не единственный носитель смысла: состояние остаётся
      // в семантике даже без текстовой подписи в строке (ST-02).
      label: stateLabel == null
          ? widget.semanticLabel
          : '${widget.semanticLabel}, $stateLabel',
      child: ExcludeSemantics(
        child: ScaleTransition(
          scale: _scale,
          child: Material(
            color: fill,
            shape: RoundedRectangleBorder(
              borderRadius: radius,
              side: BorderSide(
                color: neutral ? scheme.outlineVariant : text,
                width: neutral ? AppSizes.borderWidth : 2,
              ),
            ),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              key: ValueKey<String>('study-option-tap-${widget.index}'),
              onTap: widget.onPressed == null ? null : _press,
              child: ConstrainedBox(
                constraints: BoxConstraints(minHeight: minHeight),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.md,
                    vertical: AppSpacing.xs + 2,
                  ),
                  child: Row(
                    children: <Widget>[
                      // Буква + «радио»: вариант читается как выбор, а не
                      // строка списка (аудит 2.0, P2-24).
                      _OptionMarker(
                        letter: letter,
                        selected: widget.selected,
                        neutral: neutral,
                        color: text,
                        background: fill,
                      ),
                      const SizedBox(width: AppSpacing.sm),
                      Expanded(
                        child: CardText(
                          source: widget.label,
                          textAlign: TextAlign.start,
                          style: AppTypography.studyTaskBody(
                            context,
                            color: text,
                          ),
                        ),
                      ),
                      if (feedbackIcon != null) ...<Widget>[
                        const SizedBox(width: AppSpacing.xs),
                        Icon(feedbackIcon, size: AppSizes.icon, color: text),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Маркер варианта: буква A–D внутри круга-«радио».
class _OptionMarker extends StatelessWidget {
  const _OptionMarker({
    required this.letter,
    required this.selected,
    required this.neutral,
    required this.color,
    required this.background,
  });

  final String letter;
  final bool selected;
  final bool neutral;
  final Color color;
  final Color background;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;
    final Color border = neutral ? scheme.outline : color;
    return Container(
      width: 32,
      height: 32,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: selected ? border : Colors.transparent,
        border: Border.all(color: border, width: selected ? 2 : 1.5),
      ),
      child: Text(
        letter,
        style: theme.textTheme.labelLarge?.copyWith(
          color: selected ? background : (neutral ? scheme.onSurface : color),
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}
