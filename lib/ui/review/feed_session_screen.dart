import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart' hide Card;

import 'package:tezo/domain/cards/card.dart';
import 'package:tezo/domain/decks/deck.dart';
import 'package:tezo/domain/session/session_origin.dart';
import 'package:tezo/domain/session/session_plan.dart';
import 'package:tezo/l10n/app_localizations.dart';
import 'package:tezo/ui/motion.dart';
import 'package:tezo/ui/review/completion/review_completion_empty_view.dart';
import 'package:tezo/ui/review/completion/session_completion_data.dart';
import 'package:tezo/ui/review/completion/session_completion_view.dart';
import 'package:tezo/ui/review/feed/feed_chrome.dart';
import 'package:tezo/ui/review/feed/feed_cycle_progress.dart';
import 'package:tezo/ui/review/feed/feed_theme.dart';
import 'package:tezo/ui/review/feed_card_view.dart';
import 'package:tezo/ui/review/feed_keyboard.dart';
import 'package:tezo/ui/review/feed_session_engine.dart';
import 'package:tezo/ui/review/review_chrome.dart';
import 'package:tezo/ui/review/session_media.dart';
import 'package:tezo/ui/review/session_notice.dart';
import 'package:tezo/ui/state/app_providers.dart';
import 'package:tezo/ui/theme/app_tokens.dart';

/// Экран режима «Лента» C+ / Visual Feed (ADR-044, ADR-078).
class FeedSessionScreen extends ConsumerStatefulWidget {
  /// Создаёт экран ленты для колоды [deckId].
  const FeedSessionScreen({this.deckId, this.plan, super.key});

  /// Идентификатор колоды.
  final String? deckId;

  /// План сессии конструктора; `null` — вся колода.
  final SessionPlan? plan;

  @override
  ConsumerState<FeedSessionScreen> createState() => _FeedSessionScreenState();
}

class _FeedSessionScreenState extends ConsumerState<FeedSessionScreen>
    with SessionNoticeMixin<FeedSessionScreen> {
  final PageController _pageController = PageController();
  FeedSessionEngine? _engine;
  Deck? _deck;
  int _deckCount = 1;
  bool _loading = true;
  bool _loadFailed = false;
  bool _planMissing = false;
  bool _timeExpired = false;
  bool _animating = false;

  /// Подсказка о свайпе видна только до первого пользовательского drag (Q4).
  bool _swipeHintDismissed = false;
  bool _dragStarted = false;

  /// Индекс страницы, которую видит пользователь.
  int _visibleIndex = 0;
  double _wheelAccumulator = 0;
  Timer? _wheelReset;
  Timer? _budgetTimer;
  SessionMedia _media = SessionMedia.empty;

  bool get _hasSource => widget.plan != null || widget.deckId != null;

  /// Источник сессии для CTA завершения (REDESIGN-28).
  ///
  /// План несёт origin с момента создания; маршрут колоды плана не создаёт —
  /// это сессия колоды.
  SessionOrigin get _origin => widget.plan?.origin ?? SessionOrigin.deck;

  /// Haptics включены в настройках (A6.6, ADR-019 §2).
  bool get _hapticsEnabled => ref.read(effectiveAppSettingsProvider).haptics;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  @override
  void dispose() {
    _wheelReset?.cancel();
    _budgetTimer?.cancel();
    _engine?.removeListener(_onEngineChanged);
    _engine?.dispose();
    _pageController.dispose();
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
    setState(() {
      _loading = true;
      _loadFailed = false;
      _planMissing = false;
      _timeExpired = false;
      _swipeHintDismissed = false;
    });
    try {
      final SessionPlan? plan = widget.plan;
      final List<Card> cards = plan != null
          ? plan.cards
          : await ref.read(cardRepositoryProvider).cardsByDeck(widget.deckId!);
      final List<String> deckIds = plan != null
          ? <String>{for (final Card card in cards) card.deckId}
                .toList(growable: false)
          : <String>[widget.deckId!];
      final Deck? deck = deckIds.length == 1
          ? await ref.read(deckRepositoryProvider).deckById(deckIds.single)
          : null;
      final SessionMedia media = await loadSessionMedia(ref, cards);
      if (!mounted) return;
      final FeedSessionEngine engine = plan != null
          ? FeedSessionEngine.fromPlan(plan)
          : FeedSessionEngine(cards: cards);
      engine.addListener(_onEngineChanged);
      engine.start();
      setState(() {
        _deck = deck;
        _deckCount = deckIds.length;
        _engine = engine;
        _media = media;
        _loading = false;
      });
      _startBudgetTimer(plan?.timeBudget);
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _loadFailed = true;
      });
    }
  }

  void _startBudgetTimer(Duration? budget) {
    _budgetTimer?.cancel();
    _budgetTimer = null;
    if (budget == null) return;
    _budgetTimer = Timer(budget, () {
      if (!mounted) return;
      setState(() => _timeExpired = true);
    });
  }

  void _retry() {
    _budgetTimer?.cancel();
    _engine?.removeListener(_onEngineChanged);
    _engine?.dispose();
    _engine = null;
    unawaited(_load());
  }

  void _onEngineChanged() {
    if (mounted) setState(() {});
  }

  Future<void> _goTo(int index) async {
    final FeedSessionEngine? engine = _engine;
    if (engine == null ||
        _animating ||
        !_pageController.hasClients ||
        _timeExpired ||
        engine.state.isEmpty ||
        index < 0 ||
        index == _visibleIndex) {
      return;
    }
    _animating = true;
    try {
      if (AppMotion.reduce(context)) {
        _pageController.jumpToPage(index);
      } else {
        await _pageController.animateToPage(
          index,
          duration: AppMotion.duration(context, AppDurations.quick),
          curve: AppMotion.enter,
        );
      }
    } finally {
      _animating = false;
    }
  }

  void _onPageChanged(int index) {
    final bool userSwipe = _dragStarted && index != _visibleIndex;
    _dragStarted = false;
    _visibleIndex = index;
    if (userSwipe) _dismissSwipeHint();
    _engine?.visit(index);
  }

  /// Первый пользовательский вертикальный drag скрывает подсказку Q4.
  void _dismissSwipeHint() {
    if (_swipeHintDismissed || !mounted) return;
    setState(() => _swipeHintDismissed = true);
  }

  void _onPointerSignal(PointerSignalEvent event) {
    if (event is! PointerScrollEvent) return;
    if (event.scrollDelta.dy == 0) return;
    GestureBinding.instance.pointerSignalResolver.register(event, (
      PointerSignalEvent resolved,
    ) {
      if (resolved is! PointerScrollEvent) return;
      final FeedSessionEngine? engine = _engine;
      if (engine == null || _timeExpired) return;
      final double dy = resolved.scrollDelta.dy;
      if (dy == 0) return;
      if (_wheelAccumulator != 0 && _wheelAccumulator.sign != dy.sign) {
        _wheelAccumulator = 0;
      }
      _wheelAccumulator += dy;
      _wheelReset?.cancel();
      _wheelReset = Timer(const Duration(milliseconds: 220), () {
        _wheelAccumulator = 0;
      });
      if (_wheelAccumulator.abs() < 40) return;
      final int direction = _wheelAccumulator > 0 ? 1 : -1;
      _wheelAccumulator = 0;
      unawaited(_goTo(engine.state.index + direction));
    });
  }

  void _toggleReveal() {
    final FeedSessionEngine? engine = _engine;
    if (engine == null || _timeExpired) return;
    _toggleRevealAt(engine.state.index);
  }

  void _toggleRevealAt(int index) {
    final FeedSessionEngine? engine = _engine;
    if (engine == null || _timeExpired || index < 0) return;
    final bool willReveal = !engine.revealedAt(index);
    engine.toggleRevealAt(index);
    if (willReveal && _hapticsEnabled) {
      unawaited(HapticFeedback.selectionClick());
    }
  }

  KeyEventResult _handleKey(FocusNode node, KeyEvent event) {
    final FeedSessionEngine? engine = _engine;
    if (engine == null) return KeyEventResult.ignored;
    return handleFeedSessionKey(
      event: event,
      onNext: () => unawaited(_goTo(engine.state.index + 1)),
      onPrevious: () => unawaited(_goTo(engine.state.index - 1)),
      onReveal: _toggleReveal,
      onFirst: () => unawaited(_goTo(0)),
      onClose: () => unawaited(_confirmExit()),
    );
  }

  Future<void> _confirmExit() async {
    final FeedSessionEngine? engine = _engine;
    if (engine == null || engine.state.isEmpty || _timeExpired) {
      _leave();
      return;
    }
    final bool confirmed = await confirmReviewExit(
      context,
      kind: SessionExitKind.feed,
    );
    if (confirmed && mounted) _leave();
  }

  void _leave() {
    if (context.canPop()) context.pop();
  }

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
    final FeedSessionState? state = _engine?.state;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (bool didPop, Object? result) {
        if (didPop) return;
        unawaited(_confirmExit());
      },
      child: Scaffold(
        backgroundColor: FeedTheme.canvas(context),
        body: SafeArea(
          child: Focus(
            autofocus: true,
            onKeyEvent: _handleKey,
            child: _buildBody(context, l10n, state),
          ),
        ),
      ),
    );
  }

  Widget _buildBody(
    BuildContext context,
    AppLocalizations l10n,
    FeedSessionState? state,
  ) {
    if (_loading) return const FeedSkeleton();
    if (_planMissing) return FeedPlanMissingView(onBack: _leave);
    if (_loadFailed || state == null) {
      return FeedErrorView(onRetry: _retry);
    }
    if (state.isEmpty || state.visit == null) {
      return ReviewCompletionEmptyView(
        title: l10n.sessionCompletionFeedEmpty,
        message: l10n.feedEmptyMessage,
        onBack: _leave,
        notice: sessionNotice == null ? null : buildSessionNotice(),
      );
    }
    if (_timeExpired) {
      return SessionCompletionView(
        data: FeedTimeUpCompletion(
          currentPosition: state.positionInCycle,
          totalCount: state.poolSize,
          origin: _origin,
        ),
        onPrimary: _leave,
      );
    }
    final String deckLabel =
        _deck?.name ??
        (_deckCount > 1
            ? l10n.sessionDeckCountLabel(_deckCount)
            : l10n.reviewModeFeed);
    final double width = MediaQuery.sizeOf(context).width;
    final double cardWidth = FeedTheme.cardWidthFor(width);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Expanded(
          child: LayoutBuilder(
            builder: (BuildContext context, BoxConstraints constraints) {
              final double bodyHeight = constraints.maxHeight.isFinite
                  ? constraints.maxHeight
                  : MediaQuery.sizeOf(context).height;
              final double cardLeft = FeedTheme.cardLeftFor(width);
              final double cardRight = FeedTheme.cardRightFor(width);
              final double stageHeight = math.max(
                240,
                bodyHeight - FeedTheme.headerHeight - FeedTheme.stageInset * 2,
              );
              final bool compact = stageHeight < 560;
              Widget page(Widget child) {
                // PageView всегда занимает всю высоту, а карточка получает
                // верхний отступ под overlay-шапку.
                return Padding(
                  padding: EdgeInsets.only(
                    top: FeedTheme.headerHeight,
                    left: cardLeft,
                    right: cardRight,
                  ),
                  child: Center(
                    child: SizedBox(
                      width: cardWidth,
                      height: stageHeight,
                      child: child,
                    ),
                  ),
                );
              }

              return Stack(
                children: <Widget>[
                  Positioned.fill(
                    child: NotificationListener<ScrollNotification>(
                      onNotification: (ScrollNotification notification) {
                        if (notification is ScrollStartNotification &&
                            notification.dragDetails != null) {
                          _dragStarted = true;
                        } else if (notification is ScrollEndNotification) {
                          // Если drag не привёл к смене страницы, подсказка
                          // остаётся: Q4 требует именно успешный свайп.
                          _dragStarted = false;
                        }
                        return false;
                      },
                      // Бесконечная лента (ADR-080): `itemCount` не задаётся,
                      // конечной страницы нет. `PageScrollPhysics` снапит не
                      // больше одной страницы за жест; последовательность
                      // посещений от порядка вызовов itemBuilder не зависит.
                      child: PageView.builder(
                        key: const ValueKey<String>('feed-page-view'),
                        controller: _pageController,
                        scrollDirection: Axis.vertical,
                        physics: const _SnappyPageScrollPhysics(),
                        allowImplicitScrolling: false,
                        onPageChanged: _onPageChanged,
                        itemBuilder: (BuildContext context, int index) {
                          final FeedVisit? visit = _engine?.visitAt(index);
                          if (visit == null) return const SizedBox.shrink();
                          return Listener(
                            behavior: HitTestBehavior.opaque,
                            onPointerSignal: _onPointerSignal,
                            child: page(
                              FeedCardView(
                                key: ValueKey<String>('feed-card-${visit.id}'),
                                front: visit.card.front,
                                back: visit.card.back,
                                card: visit.card,
                                mediaBytes: _media.bytes,
                                mediaMetadata: _media.metadata,
                                onRetryMedia: () => _retryMedia(visit.card),
                                revealed: visit.revealed,
                                compact: compact,
                                position: visit.position,
                                total: state.poolSize,
                                showSwipeHint:
                                    !_swipeHintDismissed &&
                                    index == 0 &&
                                    state.poolSize > 1,
                                onTap: () => _toggleRevealAt(index),
                                // Длинный вопрос прокручивается в карточке;
                                // докрученный до края жест листает ленту.
                                onNavigate: (int delta) =>
                                    unawaited(_goTo(index + delta)),
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                  ),
                  Positioned(
                    top: 0,
                    left: 0,
                    right: 0,
                    child: FeedHeader(
                      title: deckLabel,
                      position: state.positionInCycle,
                      total: state.poolSize,
                      cycleNumber: state.cycleNumber,
                      onClose: _confirmExit,
                    ),
                  ),
                  Positioned(
                    left: 14,
                    right: 14,
                    top: FeedTheme.headerHeight - 8,
                    child: IgnorePointer(
                      child: FeedCycleProgress(
                        total: state.poolSize,
                        currentIndex: math.max(0, state.positionInCycle - 1),
                      ),
                    ),
                  ),
                  if (FeedTheme.navRailRightFor(width) != null &&
                      state.poolSize > 1)
                    Positioned(
                      right: FeedTheme.navRailRightFor(width)!,
                      top: FeedTheme.headerHeight,
                      bottom: 0,
                      child: Center(
                        child: _FeedNavRail(
                          canPrevious: state.canGoPrevious,
                          canNext: state.canGoNext,
                          onPrevious: () => unawaited(_goTo(state.index - 1)),
                          onNext: () => unawaited(_goTo(state.index + 1)),
                        ),
                      ),
                    ),
                ],
              );
            },
          ),
        ),
        // AUD-18-01-R2: сообщение — отдельный in-flow слот под сценой, а не
        // Positioned поверх карточки/рейки. Высота забирается у PageView,
        // поэтому прямоугольник сообщения не пересекает карточку; при
        // закрытии слот исчезает без пустого места.
        if (sessionNotice != null)
          Padding(
            padding: EdgeInsets.fromLTRB(
              FeedTheme.cardLeftFor(width),
              0,
              FeedTheme.cardRightFor(width),
              AppSpacing.md,
            ),
            child: Center(
              child: ConstrainedBox(
                constraints: BoxConstraints(maxWidth: cardWidth),
                child: buildSessionNotice(),
              ),
            ),
          ),
      ],
    );
  }
}

/// Вертикальная рейка-шевроны для мыши (десктоп, сохранённый контракт).
class _FeedNavRail extends StatelessWidget {
  const _FeedNavRail({
    required this.canPrevious,
    required this.canNext,
    required this.onPrevious,
    required this.onNext,
  });

  final bool canPrevious;
  final bool canNext;
  final VoidCallback onPrevious;
  final VoidCallback onNext;

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final ColorScheme scheme = Theme.of(context).colorScheme;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        IconButton(
          key: const ValueKey<String>('feed-previous'),
          tooltip: l10n.feedPreviousTooltip,
          onPressed: canPrevious ? onPrevious : null,
          style: IconButton.styleFrom(
            backgroundColor: FeedTheme.surface(context),
            disabledForegroundColor: scheme.outlineVariant,
            side: BorderSide(color: FeedTheme.divider(context)),
          ),
          icon: const Icon(Icons.keyboard_arrow_up, size: AppSizes.iconLarge),
        ),
        const SizedBox(height: AppSpacing.xs),
        IconButton(
          key: const ValueKey<String>('feed-next'),
          tooltip: l10n.feedNextTooltip,
          onPressed: canNext ? onNext : null,
          style: IconButton.styleFrom(
            backgroundColor: FeedTheme.surface(context),
            disabledForegroundColor: scheme.outlineVariant,
            side: BorderSide(color: FeedTheme.divider(context)),
          ),
          icon: const Icon(Icons.keyboard_arrow_down, size: AppSizes.iconLarge),
        ),
      ],
    );
  }
}

/// Быстрый снап страницы: пружина жёстче стандартной PageScrollPhysics.
class _SnappyPageScrollPhysics extends PageScrollPhysics {
  const _SnappyPageScrollPhysics();

  @override
  Simulation? createBallisticSimulation(
    ScrollMetrics position,
    double velocity,
  ) {
    final Tolerance tolerance = toleranceFor(position);
    if (position.outOfRange) {
      return super.createBallisticSimulation(position, velocity);
    }
    double page = position.pixels / position.viewportDimension;
    if (velocity < -tolerance.velocity) {
      page -= 0.5;
    } else if (velocity > tolerance.velocity) {
      page += 0.5;
    }
    final double target = (page.roundToDouble() * position.viewportDimension)
        .clamp(position.minScrollExtent, position.maxScrollExtent);
    if ((target - position.pixels).abs() < tolerance.distance) return null;
    return ScrollSpringSimulation(
      SpringDescription.withDampingRatio(mass: 0.5, stiffness: 420, ratio: 1),
      position.pixels,
      target,
      velocity,
      tolerance: tolerance,
    );
  }
}
