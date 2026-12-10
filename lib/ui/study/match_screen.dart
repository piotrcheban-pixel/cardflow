import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart' hide Card;

import 'package:tezo/domain/cards/card.dart';
import 'package:tezo/domain/study/match_game.dart';
import 'package:tezo/l10n/app_localizations.dart';
import 'package:tezo/ui/cards/content/card_text.dart';
import 'package:tezo/ui/motion.dart';
import 'package:tezo/ui/review/classic/classic_study_app_bar.dart';
import 'package:tezo/ui/review/classic/classic_study_theme.dart';
import 'package:tezo/ui/review/completion/session_completion_theme.dart';
import 'package:tezo/ui/review/review_chrome.dart';
import 'package:tezo/ui/review/session_notice.dart';
import 'package:tezo/ui/review/study_frame/study_action_dock.dart';
import 'package:tezo/ui/review/study_frame/study_frame_metrics.dart';
import 'package:tezo/ui/review/study_frame/study_scene.dart';
import 'package:tezo/ui/state/app_providers.dart';
import 'package:tezo/ui/study/match_grid.dart';
import 'package:tezo/ui/theme/app_tokens.dart';
import 'package:tezo/ui/theme/app_typography.dart';

/// Игровой режим «Подбор пар» (7.16).
///
/// Сетка из 6 пар: вопрос и ответ вперемешку. Совпавшая пара исчезает,
/// несовпавшая встряхивается. Таймер идёт с первого тапа, лучший результат
/// колоды хранится локально (`app_settings`, JSON v1). В FSRS ничего не
/// пишется: режим игровой (ADR-032, `StudyMode.match`).
///
/// REDESIGN-17 (CF-17, этап Match): экран переведён на общий каркас Study —
/// `ClassicStudyAppBar` (заголовок и выход, без счётчика/прогресса) и
/// `StudyScene` с тёплым canvas и верхней привязкой. Сетка адаптивная: не
/// меньше двух колонок на телефоне (включая 360 × 150 %), высота плитки ≤ 170;
/// после удаления найденной пары `ScrollController` клампит прокрутку, чтобы
/// верхний ряд не уезжал под шапку. Статистика — компактные плашки на токенах,
/// завершение — панель на `SessionCompletionTheme` с крупным временем и mint-
/// «лучшим». Механика режима (правила пар, перемешивание, ходы, scoring,
/// лучшее время) не меняется; таймеры ошибки/тика отменяются в `dispose`,
/// `_restart`, завершении и выходе.
///
/// RM-14 (F-12): тик часов больше не перестраивает экран. Раньше
/// `Timer.periodic(100 мс)` вызывал `setState`, и каждый тик пересобирал всю
/// сцену — 10 видимых плиток с `CardText`, блок статистики и
/// `MatchGridMetrics.fitFontSize` (до 7 `TextPainter.layout`). Теперь тик
/// обновляет только `_elapsed` ([ValueNotifier]), а слушает его одна плашка
/// времени. Кегль и геометрия плиток пересчитываются только на реальные
/// изменения (тап, размер окна, `TextScaler`); игровые правила, `Stopwatch`,
/// рекорд и последовательность пар не затронуты.
class MatchScreen extends ConsumerStatefulWidget {
  /// Создаёт экран для колоды [deckId].
  const MatchScreen({required this.deckId, this.stopwatch, super.key});

  /// Колода.
  final String deckId;

  /// Тестовый шов часов игры; `null` — системный [Stopwatch].
  ///
  /// Нужен, чтобы RED/GREEN проверяли реальный ход времени и остановку на
  /// завершении, не завися от настенных часов в `flutter_test`. Механика и
  /// поведение при `null` не меняются.
  final Stopwatch? stopwatch;

  @override
  ConsumerState<MatchScreen> createState() => _MatchScreenState();
}

class _MatchScreenState extends ConsumerState<MatchScreen>
    with SessionNoticeMixin<MatchScreen> {
  MatchGame? _game;
  int? _bestMs;
  bool _loading = true;
  bool _loadFailed = false;
  bool _started = false;
  bool _completed = false;

  /// Seed партии (P5, ADR-088). Раньше начинался с нуля, поэтому каждая новая
  /// партия «Пары» раскладывала плитки в одном и том же порядке. Теперь новый
  /// seed приходит от источника сессии, а «Заново» инкрементирует его.
  int _seed = 0;
  late final Stopwatch _stopwatch;
  Timer? _ticker;
  Timer? _mismatchTimer;

  /// Время игры для отображения; меняется тиком, слушается одной плашкой.
  ///
  /// RM-14 (F-12): отдельный [ValueNotifier] вместо `setState` экрана — тик
  /// не перестраивает сетку и не пересчитывает кегль плиток.
  final ValueNotifier<int> _elapsed = ValueNotifier<int>(0);
  final ScrollController _gridController = ScrollController();
  bool _clampScheduled = false;

  bool get _hapticsEnabled => ref.read(effectiveAppSettingsProvider).haptics;

  @override
  void initState() {
    super.initState();
    _stopwatch = widget.stopwatch ?? Stopwatch();
    _seed = ref.read(sessionSeedSourceProvider).nextSeed() ?? 0;
    unawaited(_load());
  }

  @override
  void dispose() {
    _cancelTimers();
    _stopwatch.stop();
    _elapsed.dispose();
    _gridController.dispose();
    super.dispose();
  }

  /// Отменяет оба таймера: тик и снятие ошибки.
  void _cancelTimers() {
    _ticker?.cancel();
    _ticker = null;
    _mismatchTimer?.cancel();
    _mismatchTimer = null;
  }

  Future<void> _load() async {
    _cancelTimers();
    _stopwatch
      ..stop()
      ..reset();
    _elapsed.value = 0;
    setState(() {
      _loading = true;
      _loadFailed = false;
      _completed = false;
      _started = false;
    });
    try {
      final List<Card> cards = await ref
          .read(cardRepositoryProvider)
          .cardsByDeck(widget.deckId);
      final int? best = await ref
          .read(matchBestStoreProvider)
          .bestMs(widget.deckId);
      if (!mounted) return;
      setState(() {
        _game = MatchGame.build(cards: cards, seed: _seed);
        _bestMs = best;
        _loading = false;
      });
      _scheduleScrollReset();
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _loadFailed = true;
      });
    }
  }

  void _startTimer() {
    if (_started) return;
    _started = true;
    _stopwatch.start();
    _ticker = Timer.periodic(const Duration(milliseconds: 100), (_) {
      if (!mounted) return;
      // RM-14 (F-12): только значение таймера, без `setState` экрана.
      _elapsed.value = _stopwatch.elapsedMilliseconds;
    });
  }

  void _select(int index) {
    final MatchGame? game = _game;
    if (game == null || game.mismatch.isNotEmpty) return;
    // Совпавшая пара уже удалена из сетки; страховка от «фантомного» тапа.
    if (game.matched.contains(index)) return;
    _startTimer();
    final MatchSelectionResult result = game.select(index);
    switch (result) {
      case MatchSelectionResult.matched:
        if (_hapticsEnabled) unawaited(HapticFeedback.selectionClick());
        _scheduleClamp();
        break;
      case MatchSelectionResult.mismatch:
        if (_hapticsEnabled) unawaited(HapticFeedback.heavyImpact());
        _mismatchTimer?.cancel();
        _mismatchTimer = Timer(const Duration(milliseconds: 450), () {
          if (!mounted) return;
          _mismatchTimer = null;
          game.clearMismatch();
          setState(() {});
        });
        break;
      case MatchSelectionResult.selected:
      case MatchSelectionResult.ignored:
        break;
    }
    if (game.isCompleted && !_completed) {
      _completed = true;
      _ticker?.cancel();
      _ticker = null;
      _mismatchTimer?.cancel();
      _mismatchTimer = null;
      _stopwatch.stop();
      _elapsed.value = _stopwatch.elapsedMilliseconds;
      unawaited(_saveBest(_elapsed.value));
      if (_hapticsEnabled) unawaited(HapticFeedback.mediumImpact());
    }
    setState(() {});
  }

  /// Кламп прокрутки после удаления пары или изменения высоты окна.
  void _scheduleClamp() {
    if (_clampScheduled) return;
    _clampScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _clampScheduled = false;
      if (!mounted || !_gridController.hasClients) return;
      final ScrollPosition position = _gridController.position;
      if (position.pixels > position.maxScrollExtent) {
        _gridController.jumpTo(position.maxScrollExtent);
      } else if (position.pixels < position.minScrollExtent) {
        _gridController.jumpTo(position.minScrollExtent);
      }
    });
  }

  void _scheduleScrollReset() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_gridController.hasClients) return;
      if (_gridController.offset != 0) _gridController.jumpTo(0);
    });
  }

  Future<void> _saveBest(int elapsed) async {
    try {
      await ref
          .read(matchBestStoreProvider)
          .saveIfBetter(widget.deckId, elapsed);
      final int? best = await ref
          .read(matchBestStoreProvider)
          .bestMs(widget.deckId);
      if (mounted) setState(() => _bestMs = best);
    } catch (_) {
      // Игровой результат не критичен для приложения.
    }
  }

  void _restart() {
    _cancelTimers();
    _stopwatch
      ..stop()
      ..reset();
    _elapsed.value = 0;
    setState(() {
      _seed++;
      _completed = false;
      _started = false;
    });
    unawaited(_reloadGame());
  }

  Future<void> _reloadGame() async {
    try {
      final List<Card> cards = await ref
          .read(cardRepositoryProvider)
          .cardsByDeck(widget.deckId);
      if (!mounted) return;
      setState(() {
        _game = MatchGame.build(cards: cards, seed: _seed);
      });
      _scheduleScrollReset();
    } catch (_) {
      // RM-10 (F-05): ошибка повторного чтения не должна всплывать
      // необработанной async-ошибкой. Показываем то же состояние ошибки, что
      // и первичная загрузка; «Повторить» снова вызывает `_load`.
      if (!mounted) return;
      setState(() {
        _loading = false;
        _loadFailed = true;
      });
    }
  }

  /// Выход из игры с подтверждением: результат не сохранится.
  Future<void> _confirmExit() async {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final bool playing =
        _started && !_completed && (_game?.isPlayable ?? false);
    if (!playing) {
      _cancelTimers();
      _stopwatch.stop();
      if (mounted && context.canPop()) context.pop();
      return;
    }
    final bool confirmed = await confirmReviewExit(
      context,
      kind: SessionExitKind.study,
      title: l10n.matchExitTitle,
      message: l10n.matchExitMessage,
    );
    if (!confirmed) return;
    _cancelTimers();
    _stopwatch.stop();
    if (mounted && context.canPop()) context.pop();
  }

  /// Только значение времени с единицами — для «Лучшее» и итога.
  String _formatValue(int milliseconds) {
    if (milliseconds >= Duration.millisecondsPerMinute) {
      final int minutes = milliseconds ~/ Duration.millisecondsPerMinute;
      final String seconds =
          ((milliseconds % Duration.millisecondsPerMinute) / 1000)
              .toStringAsFixed(1)
              .replaceAll('.', ',');
      return AppLocalizations.of(context)
          .matchDurationMinutes(minutes, seconds);
    }
    final String seconds = (milliseconds / 1000)
        .toStringAsFixed(1)
        .replaceAll('.', ',');
    return AppLocalizations.of(context).matchDurationSeconds(seconds);
  }

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final bool playable = _game?.isPlayable ?? false;
    // Загрузка/ошибка — шапка с выходом; пустая колода и завершение — без неё.
    final bool terminal =
        !_loading && !_loadFailed && _game != null && (_completed || !playable);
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
                title: l10n.matchTitle,
                current: 1,
                total: 0,
                showProgress: false,
                undoEnabled: false,
                onUndo: () {},
                onClose: () => unawaited(_confirmExit()),
              ),
        body: terminal
            ? SafeArea(child: _buildBody(context, l10n))
            : _buildBody(context, l10n),
      ),
    );
  }

  Widget _buildBody(BuildContext context, AppLocalizations l10n) {
    if (_loading) return const ReviewLoadingView();
    if (_loadFailed) {
      return ReviewLoadErrorView(onRetry: () => unawaited(_load()));
    }
    final MatchGame game = _game!;
    if (!game.isPlayable) {
      return ReviewEmptyView(
        title: l10n.matchEmptyTitle,
        message: l10n.matchEmptyMessage,
        onBack: () {
          if (context.canPop()) context.pop();
        },
      );
    }
    if (_completed) return _buildCompletion(context, l10n);
    return _buildGame(context, l10n, game);
  }

  Widget _buildGame(
    BuildContext context,
    AppLocalizations l10n,
    MatchGame game,
  ) {
    final double textScale = MediaQuery.textScalerOf(context).scale(1);
    // Совпавшие плитки убираются из сетки, а не оставляют дыры.
    final List<int> visible = <int>[
      for (var index = 0; index < game.tiles.length; index++)
        if (!game.matched.contains(index)) index,
    ];
    return StudyScene(
      scrollable: false,
      // AUD-18-01: pending-сообщение показывается в игровой сцене над сеткой;
      // на итогах notice не нужен (сообщение уже отработано, док завершения
      // не должен смещаться).
      notice: _buildNotice(l10n),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          _MatchStats(
            key: const ValueKey<String>('match-stats'),
            elapsed: _elapsed,
            pairs: l10n.matchProgress(
              game.matched.length ~/ 2,
              game.tiles.length ~/ 2,
            ),
            moves: l10n.matchMoves(game.moves),
            best: _bestMs == null
                ? null
                : l10n.matchBest(_formatValue(_bestMs!)),
          ),
          const SizedBox(height: AppSpacing.xs),
          Expanded(
            child: LayoutBuilder(
              builder: (BuildContext context, BoxConstraints constraints) {
                final int columns = MatchGridMetrics.columnsFor(
                  constraints.maxWidth,
                );
                final double tileHeight = MatchGridMetrics.tileHeightFor(
                  contentWidth: constraints.maxWidth,
                  columns: columns,
                  textScale: textScale,
                );
                final EdgeInsets tilePadding = MatchGridMetrics.paddingFor(
                  textScale,
                );
                final double tileWidth = MatchGridMetrics.tileWidthFor(
                  constraints.maxWidth,
                  columns,
                );
                // OpenDyslexic на 130–150 % шире Inter: на 360 × 150 %
                // «Определение» не влезает в две колонки и рвётся по
                // символам. Кегль понижается только когда слово физически
                // не помещается; TextScaler при этом не клампится.
                final double tileFontSize = MatchGridMetrics.fitFontSize(
                  texts: <String>[
                    for (final int index in visible) game.tiles[index].text,
                  ],
                  style: AppTypography.deckButtonMd(context),
                  maxWidth: tileWidth - tilePadding.horizontal,
                  textScaler: MediaQuery.textScalerOf(context),
                );
                // Прокрутка могла «переехать» после удаления пары или роста
                // окна — кламп выполняем после раскладки, когда известен
                // новый maxScrollExtent.
                _scheduleClamp();
                return GridView.builder(
                  key: const ValueKey<String>('match-grid'),
                  controller: _gridController,
                  padding: const EdgeInsets.only(bottom: AppSpacing.xs),
                  gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: columns,
                    mainAxisSpacing: MatchGridMetrics.gap,
                    crossAxisSpacing: MatchGridMetrics.gap,
                    mainAxisExtent: tileHeight,
                  ),
                  itemCount: visible.length,
                  itemBuilder: (BuildContext context, int position) {
                    return _buildTile(
                      context,
                      game,
                      visible[position],
                      padding: tilePadding,
                      fontSize: tileFontSize,
                    );
                  },
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  /// Сообщение сессии над игровой сценой (REDESIGN-21, AUD-18-01).
  Widget? _buildNotice(AppLocalizations _) {
    if (sessionNotice == null) return null;
    return buildSessionNotice();
  }

  Widget _buildTile(
    BuildContext context,
    MatchGame game,
    int index, {
    required EdgeInsets padding,
    required double fontSize,
  }) {
    final MatchTile tile = game.tiles[index];
    final bool selected = game.selected == index;
    final bool mismatch = game.mismatch.contains(index);
    final ColorScheme scheme = Theme.of(context).colorScheme;
    final Color background = selected
        ? AppColors.deckMintSurface(scheme)
        : mismatch
        ? scheme.errorContainer
        : ClassicStudyTheme.surface(context);
    final Color foreground = mismatch
        ? scheme.onErrorContainer
        : ClassicStudyTheme.ink(context);
    final Color borderColor = selected
        ? ClassicStudyTheme.mint(context)
        : mismatch
        ? scheme.error
        : ClassicStudyTheme.track(context);
    final double borderWidth = selected || mismatch
        ? 1.6
        : AppSizes.borderWidth;
    return _ShakeTile(
      key: ValueKey<String>('match-tile-$index'),
      shake: mismatch,
      child: Semantics(
        button: true,
        selected: selected,
        label: tile.text,
        excludeSemantics: true,
        child: AnimatedContainer(
          key: ValueKey<String>('match-tile-face-$index'),
          duration: AppMotion.duration(context, AppDurations.base),
          curve: AppMotion.curve(context, AppMotion.standard),
          decoration: BoxDecoration(
            color: background,
            borderRadius: BorderRadius.circular(AppRadii.card),
            border: Border.all(color: borderColor, width: borderWidth),
          ),
          child: Material(
            type: MaterialType.transparency,
            child: InkWell(
              borderRadius: BorderRadius.circular(AppRadii.card),
              onTap: () => _select(index),
              child: Padding(
                padding: padding,
                child: Center(
                  child: CardText(
                    source: tile.text,
                    style: AppTypography.deckButtonMd(
                      context,
                      color: foreground,
                    ).copyWith(fontSize: fontSize),
                    textAlign: TextAlign.center,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildCompletion(BuildContext context, AppLocalizations l10n) {
    final int? best = _bestMs;
    return StudyScene(
      scrollable: true,
      dock: StudyActionDock(
        primary: _primaryAction(
          context,
          buttonKey: const ValueKey<String>('match-restart'),
          label: l10n.matchRestart,
          onPressed: _restart,
        ),
        secondary: _secondaryAction(
          context,
          buttonKey: const ValueKey<String>('match-done'),
          label: l10n.matchDone,
          onPressed: () {
            if (context.canPop()) context.pop();
          },
        ),
      ),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: SessionCompletionTheme.surface(context),
          borderRadius: BorderRadius.circular(AppRadii.panel),
          border: Border.all(color: SessionCompletionTheme.divider(context)),
          boxShadow: SessionCompletionTheme.sheetShadow(context),
        ),
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.xl),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Icon(
                Icons.extension_outlined,
                size: AppSpacing.xxxl,
                color: SessionCompletionTheme.primary(context),
              ),
              const SizedBox(height: AppSpacing.sm),
              Text(
                l10n.matchCompletedTitle,
                key: const ValueKey<String>('match-completed'),
                textAlign: TextAlign.center,
                style: SessionCompletionTheme.heroTitle(context),
              ),
              const SizedBox(height: AppSpacing.md),
              Text(
                _formatValue(_elapsed.value),
                key: const ValueKey<String>('match-completed-time'),
                textAlign: TextAlign.center,
                style: SessionCompletionTheme.heroNumber(context)
                    .copyWith(fontSize: 44, height: 1.1, letterSpacing: -1.2),
              ),
              const SizedBox(height: AppSpacing.xxs),
              Text(
                l10n.matchTimeLabel,
                textAlign: TextAlign.center,
                style: SessionCompletionTheme.metricLabel(context),
              ),
              if (best != null) ...<Widget>[
                const SizedBox(height: AppSpacing.md),
                Container(
                  constraints: const BoxConstraints(maxWidth: 260),
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.sm,
                    vertical: AppSpacing.xs,
                  ),
                  decoration: BoxDecoration(
                    color: SessionCompletionTheme.mintSurface(context),
                    borderRadius: BorderRadius.circular(AppRadii.input),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      Icon(
                        Icons.emoji_events_outlined,
                        size: AppSizes.iconSmall,
                        color: SessionCompletionTheme.mintText(context),
                      ),
                      const SizedBox(width: AppSpacing.xxs + 2),
                      Flexible(
                        child: Text(
                          l10n.matchBest(_formatValue(best)),
                          key: const ValueKey<String>('match-best-result'),
                          style: SessionCompletionTheme.legendValue(context)
                              .copyWith(
                                color: SessionCompletionTheme.mintText(context),
                                fontWeight: FontWeight.w600,
                              ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _primaryAction(
    BuildContext context, {
    required Key buttonKey,
    required String label,
    required VoidCallback onPressed,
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
    required VoidCallback onPressed,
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

/// Время игры строкой с единицами (аудит 2.0, P2-23): «2,6 с» / «1 мин 05 с».
///
/// Вынесено на верхний уровень: подпись таймера собирает построитель
/// [ValueListenableBuilder] на своём `context` (RM-14), а не `State` экрана.
String _formatMatchDuration(AppLocalizations l10n, int milliseconds) {
  if (milliseconds >= Duration.millisecondsPerMinute) {
    final int minutes = milliseconds ~/ Duration.millisecondsPerMinute;
    final String seconds =
        ((milliseconds % Duration.millisecondsPerMinute) / 1000)
            .toStringAsFixed(1)
            .replaceAll('.', ',');
    return l10n.matchTimeMinutes(minutes, seconds);
  }
  final String seconds = (milliseconds / 1000)
      .toStringAsFixed(1)
      .replaceAll('.', ',');
  return l10n.matchTimeSeconds(seconds);
}

/// Компактная статистика режима: время, пары, ходы и лучшее время.
///
/// RM-14 (F-12): время меняется 10 раз в секунду, но от него зависит только
/// одна плашка. [elapsed] приходит как [ValueNotifier] и слушается
/// построителем — тик перестраивает плашку таймера, а не этот блок и не сетку.
class _MatchStats extends StatelessWidget {
  const _MatchStats({
    required this.elapsed,
    required this.pairs,
    required this.moves,
    required this.best,
    super.key,
  });

  /// Время игры в миллисекундах.
  final ValueNotifier<int> elapsed;

  /// Пары, ходы и лучшее время — строки, готовые к показу.
  final String pairs;
  final String moves;
  final String? best;

  @override
  Widget build(BuildContext context) {
    final String? bestValue = best;
    return Wrap(
      alignment: WrapAlignment.center,
      spacing: AppSpacing.xs,
      runSpacing: AppSpacing.xxs,
      children: <Widget>[
        ValueListenableBuilder<int>(
          valueListenable: elapsed,
          builder: (BuildContext context, int milliseconds, Widget? child) {
            return _MatchStat(
              key: const ValueKey<String>('match-timer'),
              icon: Icons.timer_outlined,
              label: _formatMatchDuration(
                AppLocalizations.of(context),
                milliseconds,
              ),
            );
          },
        ),
        _MatchStat(
          key: const ValueKey<String>('match-progress'),
          icon: Icons.extension_outlined,
          label: pairs,
        ),
        _MatchStat(
          key: const ValueKey<String>('match-moves'),
          icon: Icons.touch_app_outlined,
          label: moves,
        ),
        if (bestValue != null)
          _MatchStat(
            key: const ValueKey<String>('match-best'),
            icon: Icons.emoji_events_outlined,
            label: bestValue,
          ),
      ],
    );
  }
}

/// Плашка служебного значения режима («Время», «Пары», «Ходов», «Лучшее»).
class _MatchStat extends StatelessWidget {
  const _MatchStat({required this.icon, required this.label, super.key});

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: ClassicStudyTheme.surface(context),
        borderRadius: BorderRadius.circular(AppRadii.control),
        border: Border.all(color: ClassicStudyTheme.track(context)),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.xs - 2,
          vertical: AppSpacing.xxs + 1,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Icon(
              icon,
              size: AppSizes.iconSmall,
              color: ClassicStudyTheme.muted(context),
            ),
            const SizedBox(width: AppSpacing.xxs),
            Flexible(
              child: Text(
                label,
                style: AppTypography.deckChipLabel(
                  context,
                  color: ClassicStudyTheme.ink(context),
                ).copyWith(fontFeatures: AppTypography.tabularFigures),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Плитка с анимацией встряхивания при несовпадении пары.
class _ShakeTile extends StatefulWidget {
  const _ShakeTile({required this.shake, required this.child, super.key});

  final bool shake;
  final Widget child;

  @override
  State<_ShakeTile> createState() => _ShakeTileState();
}

class _ShakeTileState extends State<_ShakeTile>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: AppDurations.base,
  );

  @override
  void didUpdateWidget(_ShakeTile oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Reduced motion: без встряхивания — только цветовая вспышка.
    if (widget.shake && !oldWidget.shake && !AppMotion.reduce(context)) {
      _controller.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _controller,
      builder: (BuildContext context, Widget? child) {
        final double offset =
            math.sin(_controller.value * math.pi * 6) *
            6 *
            (1 - _controller.value);
        return Transform.translate(offset: Offset(offset, 0), child: child);
      },
      child: widget.child,
    );
  }
}
