import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import 'package:tezo/domain/cards/card.dart' as domain;
import 'package:tezo/domain/decks/deck_query.dart';
import 'package:tezo/domain/decks/deck_summary.dart';
import 'package:tezo/domain/generation/provider_account.dart';
import 'package:tezo/domain/session/session_plan.dart';
import 'package:tezo/l10n/app_localizations.dart';
import 'package:tezo/ui/components/app_aura.dart';
import 'package:tezo/ui/components/app_layout.dart';
import 'package:tezo/ui/components/app_surfaces.dart';
import 'package:tezo/ui/decks/deck_actions.dart';
import 'package:tezo/ui/decks/deck_card_tile.dart';
import 'package:tezo/ui/decks/deck_filter_strip.dart';
import 'package:tezo/ui/decks/deck_library_layout.dart';
import 'package:tezo/ui/decks/deck_modes_sheet.dart';
import 'package:tezo/ui/decks/deck_showcase_card.dart';
import 'package:tezo/ui/decks/deck_study_summary.dart';
import 'package:tezo/ui/decks/decks_actions_sheet.dart';
import 'package:tezo/ui/decks/global_review.dart';
import 'package:tezo/ui/format/app_dates.dart';
import 'package:tezo/ui/router/app_router.dart';
import 'package:tezo/ui/settings/provider_banner.dart';
import 'package:tezo/ui/shell/home_chrome_scope.dart';
import 'package:tezo/ui/state/app_providers.dart';
import 'package:tezo/ui/state/decks_ui_providers.dart';
import 'package:tezo/ui/state/review_limits.dart';
import 'package:tezo/ui/theme/app_tokens.dart';
import 'package:tezo/ui/theme/app_typography.dart';

/// Экран «Мои колоды» (SPEC A6.2, ADR-038; REDESIGN-04).
///
/// Утверждённый макет Deck First: шапка с H1 и «Новая колода», строка четырёх
/// метрик, постоянно видимый поиск с фильтром внутри, чипы фильтра, строка
/// «КОЛОДЫ / По срочности» и карточки-витрины. Функциональность сохранена
/// полностью: создание, поиск, фильтры, сортировка, импорт, сетка/список,
/// запуск сессии, просмотр выученной/пустой колоды, меню действий, свайп-архив
/// с undo, баннер провайдера и все состояния загрузки/ошибки/пустоты.
class DecksScreen extends ConsumerWidget {
  /// Создаёт экран.
  const DecksScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final DeckQuery query = ref.watch(decksQueryProvider);
    final DecksSort sort = ref.watch(decksSortProvider);
    final DecksViewMode viewMode = ref.watch(decksViewModeProvider);
    final AsyncValue<List<DeckSummary>> summaries = ref.watch(
      deckSummariesProvider,
    );
    final AsyncValue<List<DeckSummary>> allSummaries = ref.watch(
      allDeckSummariesProvider,
    );
    final List<DeckSummary> decks = allSummaries.value ?? const <DeckSummary>[];
    final List<DeckSummary> loadedDecks =
        summaries.value ?? const <DeckSummary>[];

    final int totalCards = decks.fold<int>(
      0,
      (int sum, DeckSummary deck) => sum + deck.totalCards,
    );
    final int dueCards = decks.fold<int>(
      0,
      (int sum, DeckSummary deck) => sum + deck.dueCards,
    );
    final int studiedCards = decks.fold<int>(
      0,
      (int sum, DeckSummary deck) => sum + deck.totalCards - deck.newCards,
    );
    final bool loaded = summaries.hasValue;
    final Size window = MediaQuery.sizeOf(context);
    // Аудит v4 (V29): на низком окне шапка+метрики+панели съедали первый экран.
    final bool veryCompact = window.height < 560;
    final bool filteredEmpty =
        loaded &&
        decks.isNotEmpty &&
        (query.normalizedSearch.isNotEmpty || query.filter != DeckFilter.all) &&
        loadedDecks.isEmpty;
    // Первый запуск: пустая база без фильтров. Метрики, поиск и заголовок
    // списка не показываются — первым видно пустое состояние (макет).
    final bool firstLaunch =
        loaded &&
        loadedDecks.isEmpty &&
        decks.isEmpty &&
        query.normalizedSearch.isEmpty &&
        query.filter == DeckFilter.all;
    final bool showChrome = !firstLaunch;
    final ProviderAccount? activeProvider = ref
        .watch(providerAccountsProvider)
        .value
        ?.active;
    final bool providerBroken =
        activeProvider != null && !activeProvider.isConfigured;
    final double bottomInset = MediaQuery.viewPaddingOf(context).bottom;
    final bool shellHeader =
        HomeChromeScope.maybeOf(context)?.providesHeader ?? false;
    final double horizontalPadding = AppSizes.libraryHorizontalPadding(
      window.width,
    );
    final double contentWidth = AppSizes.libraryContentWidth(context);
    final bool wideToolbar = contentWidth >= 880;

    final ColorScheme scheme = Theme.of(context).colorScheme;
    final Color canvas = AppColors.deckCanvas(scheme);
    return Scaffold(
      backgroundColor: canvas,
      body: DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            // Остановки непрозрачные (ADR-092): иначе в тёмной теме сквозь
            // полупрозрачный тинт просвечивал светлый фон окна.
            colors: AppColors.deckCanvasGradient(scheme),
          ),
        ),
        // B3 (ORCH3): аура в шапке — фоновый слой над градиентом холста и под
        // содержимым страницы; раскладку не меняет и указатель не перехватывает.
        child: Stack(
          children: <Widget>[
            const Positioned.fill(child: AppHeaderAura()),
            AppPageScaffold(
              maxWidth: contentWidth + horizontalPadding * 2,
              horizontalPadding: horizontalPadding,
              headerPadding: EdgeInsets.zero,
              bottomPadding: AppSpacing.md + bottomInset,
              header: shellHeader
                  ? const SizedBox.shrink()
                  : _DecksHeader(showCreate: !firstLaunch),
              slivers: <Widget>[
                if (providerBroken) const PrimaryProviderBanner(),
                if (showChrome)
                  _DeckControls(
                    loaded: loaded,
                    showMetrics: loaded && !veryCompact,
                    showListHeader:
                        loaded && !filteredEmpty && loadedDecks.isNotEmpty,
                    totalCards: totalCards,
                    dueCards: dueCards,
                    studiedCards: studiedCards,
                    decksCount: decks.length,
                    query: query,
                    sort: sort,
                    counts: _FilterCounts.fromSummaries(decks),
                    wideToolbar: wideToolbar,
                    onOpenActions: () => _openActionsSheet(context, ref),
                    onStudyGlobal: () => _startGlobalStudy(context, ref),
                  ),
                summaries.when(
                  loading: () => const _DecksLoading(),
                  error: (Object error, StackTrace stackTrace) => AppErrorState(
                    message: l10n.decksErrorTitle,
                    retryLabel: l10n.retry,
                    onRetry: () => ref.invalidate(deckSummariesProvider),
                  ),
                  data: (List<DeckSummary> visibleDecks) {
                    if (visibleDecks.isEmpty) {
                      if (filteredEmpty) {
                        return ConstrainedBox(
                          constraints: BoxConstraints(
                            minHeight: AppSizes.studyCardMinHeightFor(context),
                          ),
                          child: SizedBox(
                            width: double.infinity,
                            child: AppEmptyState(
                              hero: true,
                              icon: Icons.search_off,
                              title: query.normalizedSearch.isNotEmpty
                                  ? l10n.decksNoResultsForQuery(
                                      query.normalizedSearch,
                                    )
                                  : l10n.decksNoResults,
                              message: l10n.decksFilterEmptyHint,
                              actions: <Widget>[
                                FilledButton(
                                  key: const ValueKey<String>(
                                    'decks-reset-filters',
                                  ),
                                  onPressed: () {
                                    ref
                                        .read(decksQueryProvider.notifier)
                                        .clearSearch();
                                    ref
                                        .read(decksQueryProvider.notifier)
                                        .setFilter(DeckFilter.all);
                                  },
                                  child: Text(l10n.decksSearchResetAction),
                                ),
                              ],
                            ),
                          ),
                        );
                      }
                      return const _DecksEmptyState();
                    }
                    return _DeckCollection(
                      summaries: _sortDecks(visibleDecks, sort),
                      viewMode: viewMode,
                      onOpen: (DeckSummary summary) =>
                          context.push('/decks/${summary.deck.id}'),
                      onStudy: (DeckSummary summary) =>
                          _startStudy(context, ref, summary),
                      onMenu: (DeckSummary summary) =>
                          _showContextMenu(context, ref, summary),
                      onArchive: (DeckSummary summary) =>
                          _archiveDeck(context, ref, summary),
                    );
                  },
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  /// Запуск общей очереди повторения с главной (REDESIGN-26).
  ///
  /// Использует существующий `ReviewQueue.build` (порядок due/id и остаток
  /// дневного лимита) и существующий маршрут `/session/classic` с `SessionPlan`.
  /// Это не обучение первой колоды и не копия FSRS.
  Future<void> _startGlobalStudy(BuildContext context, WidgetRef ref) async {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final List<DeckSummary> summaries =
        ref.read(allDeckSummariesProvider).value ?? const <DeckSummary>[];
    if (summaries.isEmpty) {
      showAppMessage(context, l10n.decksEmptyTitle);
      return;
    }
    final GlobalReviewPlanner planner = GlobalReviewPlanner(
      cardRepository: ref.read(cardRepositoryProvider),
      readLimits: () => readRemainingReviewLimits(ref),
    );
    try {
      final SessionPlan? plan = await planner.build(
        deckIds: <String>[
          for (final DeckSummary summary in summaries) summary.deck.id,
        ],
        now: DateTime.now(),
        // P5 (ADR-088): новая сессия — новый порядок карточек.
        shuffleSeed: ref.read(sessionSeedSourceProvider).nextSeed(),
      );
      if (!context.mounted) return;
      if (plan == null) {
        showAppMessage(context, l10n.reviewDailyLimitTitle);
        return;
      }
      await context.push(AppRoutes.sessionClassicPath, extra: plan);
    } on Object {
      if (context.mounted) showAppMessage(context, l10n.genericError);
    }
  }

  /// Лист «⋯»: сортировка, вид, импорт (эталон §11).
  Future<void> _openActionsSheet(BuildContext context, WidgetRef ref) async {
    final DecksSheetSelection? selection = await showDecksActionsSheet(
      context,
      sort: ref.read(decksSortProvider),
      viewMode: ref.read(decksViewModeProvider),
    );
    if (selection == null || !context.mounted) return;
    switch (selection) {
      case DecksSortSelection(:final value):
        ref.read(decksSortProvider.notifier).set(value);
      case DecksViewSelection(:final value):
        ref.read(decksViewModeProvider.notifier).set(value);
      case DecksImportSelection():
        await importDeckZip(context, ref);
    }
  }

  static List<DeckSummary> _sortDecks(List<DeckSummary> decks, DecksSort sort) {
    final List<DeckSummary> sorted = List<DeckSummary>.of(decks);
    int studied(DeckSummary deck) => deck.totalCards - deck.newCards;
    switch (sort) {
      case DecksSort.due:
        sorted.sort((DeckSummary a, DeckSummary b) {
          final int byDue = b.dueCards.compareTo(a.dueCards);
          return byDue != 0 ? byDue : a.deck.name.compareTo(b.deck.name);
        });
      case DecksSort.progress:
        sorted.sort((DeckSummary a, DeckSummary b) {
          final double aProgress = a.totalCards == 0
              ? 0
              : studied(a) / a.totalCards;
          final double bProgress = b.totalCards == 0
              ? 0
              : studied(b) / b.totalCards;
          final int byProgress = bProgress.compareTo(aProgress);
          return byProgress != 0
              ? byProgress
              : a.deck.name.compareTo(b.deck.name);
        });
      case DecksSort.cards:
        sorted.sort((DeckSummary a, DeckSummary b) {
          final int byCards = b.totalCards.compareTo(a.totalCards);
          return byCards != 0 ? byCards : a.deck.name.compareTo(b.deck.name);
        });
      case DecksSort.name:
        sorted.sort(
          (DeckSummary a, DeckSummary b) =>
              a.deck.name.toLowerCase().compareTo(b.deck.name.toLowerCase()),
        );
    }
    return sorted;
  }

  Future<void> _archiveDeck(
    BuildContext context,
    WidgetRef ref,
    DeckSummary summary,
  ) async {
    final AppLocalizations l10n = AppLocalizations.of(context);
    try {
      await ref.read(deckRepositoryProvider).archiveDeck(summary.deck.id);
    } catch (_) {
      if (context.mounted) showAppMessage(context, l10n.genericError);
      return;
    }
    if (context.mounted) {
      showArchivedUndoSnackbar(context, ref, deckId: summary.deck.id);
    }
  }

  /// Запуск сессии из карточки колоды: лист режимов (аудит v4, V5).
  Future<void> _startStudy(
    BuildContext context,
    WidgetRef ref,
    DeckSummary summary,
  ) async {
    final AppLocalizations l10n = AppLocalizations.of(context);
    if (summary.totalCards == 0) {
      showAppMessage(context, l10n.deckEmptySnack);
      return;
    }
    final List<domain.Card> cards;
    try {
      cards = await ref
          .read(cardRepositoryProvider)
          .watchCards(summary.deck.id)
          .first;
    } on Object {
      if (context.mounted) showAppMessage(context, l10n.genericError);
      return;
    }
    if (!context.mounted) return;
    final DeckSessionMode? mode = await showDeckModesSheet(
      context,
      availability: DeckModeAvailability.fromCards(cards),
    );
    if (mode == null || !context.mounted) return;
    final String deckId = summary.deck.id;
    switch (mode) {
      case DeckSessionMode.classic:
        await context.push(AppRoutes.studyPath(deckId));
      case DeckSessionMode.feed:
        await context.push(AppRoutes.feedPath(deckId));
      case DeckSessionMode.practice:
        await context.push(AppRoutes.practicePath(deckId));
      case DeckSessionMode.test:
        await context.push(AppRoutes.testPath(deckId));
      case DeckSessionMode.typing:
        await context.push(AppRoutes.typingPath(deckId));
      case DeckSessionMode.match:
        await context.push(AppRoutes.matchPath(deckId));
      case DeckSessionMode.trueFalse:
        await context.push(AppRoutes.trueFalsePath(deckId));
      case DeckSessionMode.constructor:
        await context.push(AppRoutes.constructorDeckPath(deckId));
    }
  }

  Future<void> _showContextMenu(
    BuildContext context,
    WidgetRef ref,
    DeckSummary summary,
  ) async {
    final DeckMenuAction? action = await showDeckContextMenu(
      context,
      deckName: summary.deck.name,
    );
    if (action == null || !context.mounted) return;
    switch (action) {
      case DeckMenuAction.archive:
        await _archiveDeck(context, ref, summary);
      case DeckMenuAction.rename:
        await renameDeck(context, ref, deck: summary.deck);
      case DeckMenuAction.export:
        await exportDeckZip(context, ref, deck: summary.deck);
      case DeckMenuAction.delete:
        await deleteDeckWithConfirmation(context, ref, deck: summary.deck);
    }
  }
}

/// Шапка страницы: H1 и основное действие справа.
///
/// REDESIGN-04.1: подзаголовок «N колод в работе» убран — количество колод
/// показывает KPI «Колод», дублирование информации не нужно.
/// Q3 (REDESIGN-04): на пустой базе кнопка «Новая колода» скрыта — единственный
/// основной CTA находится в пустом состоянии («Создать колоду»), дубля нет.
class _DecksHeader extends ConsumerWidget {
  const _DecksHeader({required this.showCreate});

  final bool showCreate;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final ColorScheme scheme = Theme.of(context).colorScheme;
    final double width = MediaQuery.sizeOf(context).width;
    final double textScale = MediaQuery.textScalerOf(context).scale(1);
    final bool iconOnly = textScale > 1.2 || width < 360;
    final bool wide = width >= AppSizes.railBreakpoint;
    final Widget title = Text(
      l10n.decksTitle,
      maxLines: null,
      softWrap: true,
      overflow: TextOverflow.visible,
      style: AppTypography.deckBarTitle(
        context,
        wide: wide,
        color: AppColors.deckTextPrimary(scheme),
      ),
    );

    final Widget? create = !showCreate
        ? null
        : iconOnly
        ? IconButton(
            key: const ValueKey<String>('decks-new-deck'),
            tooltip: l10n.decksNewDeck,
            onPressed: () => createDeckManually(context, ref),
            icon: const Icon(Icons.add, size: AppSizes.icon),
            style: IconButton.styleFrom(
              backgroundColor: AppColors.deckPrimary(scheme),
              foregroundColor: AppColors.deckOnPrimary(scheme),
              shape: const CircleBorder(),
              minimumSize: const Size(
                AppSizes.minTouchTarget,
                AppSizes.minTouchTarget,
              ),
            ),
          )
        : FilledButton.icon(
            key: const ValueKey<String>('decks-new-deck'),
            onPressed: () => createDeckManually(context, ref),
            icon: const Icon(Icons.add, size: AppSizes.icon),
            label: Text(l10n.decksNewDeck),
            style: FilledButton.styleFrom(
              minimumSize: const Size(0, AppSizes.buttonHeight),
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.sm + 2,
              ),
              backgroundColor: AppColors.deckPrimary(scheme),
              foregroundColor: AppColors.deckOnPrimary(scheme),
              textStyle: AppTypography.deckButtonMd(context),
              shape: const RoundedRectangleBorder(
                borderRadius: BorderRadius.all(Radius.circular(AppRadii.input)),
              ),
            ),
          );

    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.xs),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: <Widget>[
          Expanded(child: title),
          if (create != null) ...<Widget>[
            const SizedBox(width: AppSpacing.sm),
            create,
          ],
        ],
      ),
    );
  }
}

/// Панель управления: блок обучения/KPI, поиск, фильтры и сортировка.
class _DeckControls extends ConsumerWidget {
  const _DeckControls({
    required this.loaded,
    required this.showMetrics,
    required this.showListHeader,
    required this.totalCards,
    required this.dueCards,
    required this.studiedCards,
    required this.decksCount,
    required this.query,
    required this.sort,
    required this.counts,
    required this.wideToolbar,
    required this.onOpenActions,
    required this.onStudyGlobal,
  });

  final bool loaded;
  final bool showMetrics;
  final bool showListHeader;
  final int totalCards;
  final int dueCards;
  final int studiedCards;
  final int decksCount;
  final DeckQuery query;
  final DecksSort sort;
  final _FilterCounts counts;
  final bool wideToolbar;
  final VoidCallback onOpenActions;
  final VoidCallback onStudyGlobal;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final bool filtersVisible = ref.watch(decksFiltersVisibleProvider);
    final Widget filters = DeckFilterStrip(
      items: <DeckFilterItem>[
        DeckFilterItem(
          filter: DeckFilter.all,
          label: l10n.decksFilterAll,
          count: counts.all,
        ),
        DeckFilterItem(
          filter: DeckFilter.withNewCards,
          label: l10n.decksFilterNew,
          count: counts.withNew,
        ),
        DeckFilterItem(
          filter: DeckFilter.inProgress,
          label: l10n.decksFilterInProgress,
          count: counts.inProgress,
        ),
        DeckFilterItem(
          filter: DeckFilter.due,
          label: l10n.decksFilterDue,
          count: counts.due,
        ),
      ],
      selected: query.filter,
      onSelected: (DeckFilter value) =>
          ref.read(decksQueryProvider.notifier).setFilter(value),
      semanticsLabel: l10n.decksFilterTooltip,
    );

    final Widget? metrics = showMetrics
        ? DeckStudySummary(
            totalCards: totalCards,
            dueCards: dueCards,
            studiedCards: studiedCards,
            decksCount: decksCount,
            onStudy: onStudyGlobal,
          )
        : null;

    if (wideToolbar) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          if (metrics != null) ...<Widget>[
            metrics,
            const SizedBox(height: AppSpacing.sm),
          ],
          Row(
            children: <Widget>[
              const SizedBox(width: 300, child: _DecksSearchField()),
              const SizedBox(width: AppSpacing.xs + 2),
              Expanded(
                child: loaded && filtersVisible
                    ? filters
                    : const SizedBox.shrink(),
              ),
              const SizedBox(width: AppSpacing.xs),
              _DeckSortButton(
                key: const ValueKey<String>('decks-sort-toolbar'),
                sort: sort,
              ),
              _DeckActionsButton(onOpenActions: onOpenActions),
            ],
          ),
          if (showListHeader) ...<Widget>[
            const SizedBox(height: AppSpacing.sm),
            const _DeckListHeader(showSort: false),
          ],
        ],
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        if (metrics != null) ...<Widget>[
          metrics,
          const SizedBox(height: AppSpacing.sm),
        ],
        _DeckSearchRow(onOpenActions: onOpenActions),
        if (loaded && filtersVisible) ...<Widget>[
          const SizedBox(height: AppSpacing.xs),
          SizedBox(width: double.infinity, child: filters),
        ],
        if (showListHeader) ...<Widget>[
          const SizedBox(height: AppSpacing.sm + 2),
          _DeckListHeader(sort: sort),
        ],
      ],
    );
  }
}

/// Строка поиска (всегда видима) + кнопка «⋯» листа действий.
class _DeckSearchRow extends StatelessWidget {
  const _DeckSearchRow({required this.onOpenActions});

  final VoidCallback onOpenActions;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: <Widget>[
        const Expanded(child: _DecksSearchField()),
        const SizedBox(width: AppSpacing.xs),
        _DeckActionsButton(onOpenActions: onOpenActions),
      ],
    );
  }
}

/// Поле поиска колод: лупа, ввод, очистка и кнопка фильтра внутри поля.
class _DecksSearchField extends ConsumerStatefulWidget {
  const _DecksSearchField();

  @override
  ConsumerState<_DecksSearchField> createState() => _DecksSearchFieldState();
}

class _DecksSearchFieldState extends ConsumerState<_DecksSearchField> {
  final TextEditingController _controller = TextEditingController();
  final FocusNode _focusNode = FocusNode(debugLabel: 'decks-search');
  int _focusToken = 0;

  @override
  void initState() {
    super.initState();
    _focusNode.addListener(_onFocusChanged);
  }

  void _onFocusChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _focusNode.removeListener(_onFocusChanged);
    _focusNode.dispose();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final ColorScheme scheme = Theme.of(context).colorScheme;
    final String search = ref.watch(decksQueryProvider).search;
    // «Найти колоду» в боковой панели не только показывает раздел, но и
    // передаёт фокус полю: пользователь сразу печатает запрос.
    final int focusToken = ref.watch(decksSearchFocusProvider);
    if (focusToken != _focusToken) {
      _focusToken = focusToken;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _focusNode.requestFocus();
      });
    }
    // Внешнее изменение запроса (кнопка поиска в панели, сброс) обновляет поле.
    if (_controller.text != search) {
      _controller.value = TextEditingValue(
        text: search,
        selection: TextSelection.collapsed(offset: search.length),
      );
    }
    final bool focused = _focusNode.hasFocus;
    final Color secondary = AppColors.deckTextSecondary(scheme);
    return Container(
      height: 44,
      padding: const EdgeInsets.only(left: AppSpacing.sm, right: 2),
      decoration: BoxDecoration(
        color: AppColors.deckSurface(scheme),
        borderRadius: BorderRadius.circular(AppRadii.input),
        border: focused
            ? Border.all(color: AppColors.deckPrimary(scheme), width: 1.5)
            : null,
      ),
      child: Row(
        children: <Widget>[
          Icon(
            Icons.search,
            size: AppSizes.icon,
            color: focused ? AppColors.deckPrimary(scheme) : secondary,
          ),
          const SizedBox(width: 6),
          Expanded(
            child: TextField(
              key: const ValueKey<String>('decks-search-field'),
              controller: _controller,
              focusNode: _focusNode,
              autofocus: false,
              onChanged: (String value) =>
                  ref.read(decksQueryProvider.notifier).setSearch(value),
              style: AppTypography.deckFieldText(
                context,
                color: AppColors.deckTextPrimary(scheme),
              ),
              cursorColor: AppColors.deckPrimary(scheme),
              decoration: InputDecoration(
                isDense: true,
                filled: false,
                border: InputBorder.none,
                enabledBorder: InputBorder.none,
                focusedBorder: InputBorder.none,
                contentPadding: EdgeInsets.zero,
                hintText: l10n.decksSearchHint,
                hintStyle: AppTypography.deckFieldText(
                  context,
                  color: secondary,
                ),
              ),
            ),
          ),
          if (search.isNotEmpty)
            IconButton(
              tooltip: l10n.decksSearchClearTooltip,
              icon: const Icon(Icons.close, size: AppSizes.iconSmall),
              constraints: const BoxConstraints(minWidth: 40, minHeight: 40),
              padding: EdgeInsets.zero,
              color: secondary,
              onPressed: () {
                _controller.clear();
                ref.read(decksQueryProvider.notifier).clearSearch();
                _focusNode.requestFocus();
              },
            ),
          IconButton(
            tooltip: l10n.decksFilterTooltip,
            icon: const Icon(Icons.tune, size: AppSizes.icon),
            color: secondary,
            constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
            padding: EdgeInsets.zero,
            onPressed: () =>
                ref.read(decksFiltersVisibleProvider.notifier).toggle(),
          ),
        ],
      ),
    );
  }
}

class _DeckActionsButton extends StatelessWidget {
  const _DeckActionsButton({required this.onOpenActions});

  final VoidCallback onOpenActions;

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final ColorScheme scheme = Theme.of(context).colorScheme;
    return IconButton(
      key: const ValueKey<String>('decks-controls-menu'),
      tooltip: l10n.decksActionsTooltip,
      onPressed: onOpenActions,
      icon: const Icon(Icons.more_horiz, size: AppSizes.icon),
      style: IconButton.styleFrom(
        foregroundColor: AppColors.deckTextSecondary(scheme),
        minimumSize: const Size(
          AppSizes.minTouchTarget,
          AppSizes.minTouchTarget,
        ),
      ),
    );
  }
}

/// Кнопка сортировки с меню четырёх значений.
class _DeckSortButton extends ConsumerWidget {
  const _DeckSortButton({required this.sort, super.key});

  final DecksSort sort;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final Color primary = AppColors.deckPrimary(Theme.of(context).colorScheme);
    return PopupMenuButton<DecksSort>(
      tooltip: l10n.decksSortTooltip,
      initialValue: sort,
      onSelected: (DecksSort value) =>
          ref.read(decksSortProvider.notifier).set(value),
      itemBuilder: (BuildContext context) => <PopupMenuEntry<DecksSort>>[
        for (final DecksSort value in DecksSort.values)
          CheckedPopupMenuItem<DecksSort>(
            key: ValueKey<String>('decks-sort-header-${value.name}'),
            value: value,
            checked: sort == value,
            child: Text(_sortLabel(l10n, value)),
          ),
      ],
      child: SizedBox(
        height: AppSizes.minTouchTarget,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Text(
              _sortLabel(l10n, sort),
              style: AppTypography.deckBodyMd(
                context,
                color: primary,
              ).copyWith(fontWeight: FontWeight.w600),
            ),
            // P4: иконка не должна касаться подписи — воздух 4 px.
            const SizedBox(width: AppSpacing.xxs),
            Icon(Icons.expand_more, size: 16, color: primary),
          ],
        ),
      ),
    );
  }

  static String _sortLabel(AppLocalizations l10n, DecksSort sort) =>
      switch (sort) {
        DecksSort.due => l10n.decksSortDue,
        DecksSort.progress => l10n.decksSortProgress,
        DecksSort.cards => l10n.decksSortCards,
        DecksSort.name => l10n.decksSortName,
      };
}

/// Строка «КОЛОДЫ» и (на телефоне) сортировка в один тап.
class _DeckListHeader extends StatelessWidget {
  const _DeckListHeader({this.sort, this.showSort = true});

  final DecksSort? sort;
  final bool showSort;

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final ColorScheme scheme = Theme.of(context).colorScheme;
    return Padding(
      // От строки «КОЛОДЫ» до первой карточки — 20 px (4 здесь + поле sliver).
      padding: const EdgeInsets.only(bottom: AppSpacing.xxs),
      child: Row(
        children: <Widget>[
          Expanded(
            child: Text(
              l10n.decksListTitle.toUpperCase(),
              style: AppTypography.deckLabelSection(
                context,
                color: AppColors.deckTextSecondary(scheme),
              ),
            ),
          ),
          if (showSort && sort != null)
            _DeckSortButton(
              key: const ValueKey<String>('decks-sort-header'),
              sort: sort!,
            ),
        ],
      ),
    );
  }
}

/// Сетка/список карточек колод со свайп-архивацией.
class _DeckCollection extends StatelessWidget {
  const _DeckCollection({
    required this.summaries,
    required this.viewMode,
    required this.onOpen,
    required this.onStudy,
    required this.onMenu,
    required this.onArchive,
  });

  final List<DeckSummary> summaries;
  final DecksViewMode viewMode;
  final ValueChanged<DeckSummary> onOpen;
  final ValueChanged<DeckSummary> onStudy;
  final ValueChanged<DeckSummary> onMenu;
  final ValueChanged<DeckSummary> onArchive;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        if (viewMode == DecksViewMode.list) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              for (
                int index = 0;
                index < summaries.length;
                index++
              ) ...<Widget>[
                if (index > 0) const SizedBox(height: AppSpacing.xs),
                Dismissible(
                  key: ValueKey<String>(
                    'deck-card-${summaries[index].deck.id}',
                  ),
                  direction: DismissDirection.endToStart,
                  background: const _ArchiveSwipeBackground(),
                  onDismissed: (DismissDirection direction) =>
                      onArchive(summaries[index]),
                  child: _DeckListRow(
                    summary: summaries[index],
                    maxWidth: constraints.maxWidth,
                    onOpen: () => onOpen(summaries[index]),
                    onStudy: () => onStudy(summaries[index]),
                    onMenu: () => onMenu(summaries[index]),
                  ),
                ),
              ],
            ],
          );
        }
        final double width = deckLibraryCardWidth(
          constraints.maxWidth,
          summaries.length,
        );
        return SizedBox(
          width: constraints.maxWidth,
          child: Wrap(
            alignment: WrapAlignment.start,
            crossAxisAlignment: WrapCrossAlignment.start,
            spacing: kDeckGridGap,
            runSpacing: kDeckGridGap,
            children: <Widget>[
              for (final DeckSummary summary in summaries)
                SizedBox(
                  width: width,
                  child: Dismissible(
                    key: ValueKey<String>('deck-card-${summary.deck.id}'),
                    direction: DismissDirection.endToStart,
                    background: const _ArchiveSwipeBackground(),
                    onDismissed: (DismissDirection direction) =>
                        onArchive(summary),
                    child: DeckShowcaseCard(
                      summary: summary,
                      onOpen: () => onOpen(summary),
                      onStudy: () => onStudy(summary),
                      onMenu: () => onMenu(summary),
                    ),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}

/// Компактная строка колоды для режима «список» (макет её не покрывает:
/// структура сохранена, приведена к палитре и типографике главной).
class _DeckListRow extends StatelessWidget {
  const _DeckListRow({
    required this.summary,
    required this.maxWidth,
    required this.onOpen,
    required this.onStudy,
    required this.onMenu,
  });

  final DeckSummary summary;
  final double maxWidth;
  final VoidCallback onOpen;
  final VoidCallback onStudy;
  final VoidCallback onMenu;

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;
    final int total = summary.totalCards;
    final int studied = total - summary.newCards;
    final double progress = total == 0 ? 0 : studied / total;
    final bool hasWork = summary.dueCards > 0 || summary.newCards > 0;
    final bool narrow = maxWidth < 720;
    return Material(
      color: AppColors.deckSurface(scheme),
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppRadii.card),
      ),
      child: InkWell(
        onTap: onOpen,
        overlayColor: WidgetStateProperty.resolveWith<Color?>(
          (Set<WidgetState> states) => states.contains(WidgetState.pressed)
              ? AppColors.deckCardPressed(scheme)
              : null,
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.sm,
            AppSpacing.xs + 2,
            AppSpacing.xxs,
            AppSpacing.xs + 2,
          ),
          child: Row(
            children: <Widget>[
              AppDeckMonogram(name: summary.deck.name, size: 40, mint: true),
              const SizedBox(width: AppSpacing.xs),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Text(
                      summary.deck.name,
                      maxLines: null,
                      softWrap: true,
                      overflow: TextOverflow.visible,
                      style: AppTypography.deckButtonLg(
                        context,
                        color: AppColors.deckTextPrimary(scheme),
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      l10n.deckUpdated(
                        formatRelativeDateInline(summary.deck.updatedAt),
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTypography.deckBodySm(
                        context,
                        color: AppColors.deckTextSecondary(scheme),
                      ),
                    ),
                    if (!narrow) ...<Widget>[
                      const SizedBox(height: AppSpacing.xxs + 2),
                      AppProgressBar(
                        value: progress,
                        height: 4,
                        color: AppColors.deckMintFill(scheme),
                        trackColor: AppColors.deckTrack(scheme),
                        semanticsLabel: l10n.decksProgressLabel,
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: AppSpacing.xs),
              Text(
                l10n.decksProgressPercent((progress * 100).round()),
                style: AppTypography.deckMetricSmall(
                  context,
                  color: AppColors.deckTextPrimary(scheme),
                ),
              ),
              if (!narrow) ...<Widget>[
                const SizedBox(width: AppSpacing.xs),
                hasWork
                    ? FilledButton(
                        key: ValueKey<String>('deck-study-${summary.deck.id}'),
                        onPressed: onStudy,
                        style: ButtonStyle(
                          minimumSize: const WidgetStatePropertyAll<Size>(
                            Size(0, AppSizes.buttonHeight),
                          ),
                          padding:
                              const WidgetStatePropertyAll<EdgeInsetsGeometry>(
                                EdgeInsets.symmetric(horizontal: AppSpacing.sm),
                              ),
                          backgroundColor: WidgetStatePropertyAll<Color>(
                            AppColors.deckPrimary(scheme),
                          ),
                          foregroundColor: WidgetStatePropertyAll<Color>(
                            AppColors.deckOnPrimary(scheme),
                          ),
                          textStyle: WidgetStatePropertyAll<TextStyle>(
                            AppTypography.deckButtonMd(context),
                          ),
                        ),
                        child: Text(l10n.deckStudyAction),
                      )
                    : OutlinedButton(
                        key: ValueKey<String>('deck-study-${summary.deck.id}'),
                        onPressed: onOpen,
                        style: OutlinedButton.styleFrom(
                          minimumSize: const Size(0, AppSizes.buttonHeight),
                          foregroundColor: AppColors.deckPrimary(scheme),
                        ),
                        child: Text(l10n.deckReviewAction),
                      ),
              ],
              IconButton(
                key: ValueKey<String>('deck-menu-${summary.deck.id}'),
                tooltip: l10n.deckMoreActions,
                icon: const Icon(Icons.more_horiz, size: AppSizes.icon),
                onPressed: onMenu,
                style: IconButton.styleFrom(
                  foregroundColor: AppColors.deckTextSecondary(scheme),
                  minimumSize: const Size(
                    AppSizes.minTouchTarget,
                    AppSizes.minTouchTarget,
                  ),
                  padding: EdgeInsets.zero,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Фон свайпа «в архив»: светлая подложка акцента (макет §8).
class _ArchiveSwipeBackground extends StatelessWidget {
  const _ArchiveSwipeBackground();

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    return Container(
      decoration: BoxDecoration(
        color: AppColors.deckPrimaryTint(scheme),
        borderRadius: BorderRadius.circular(AppRadii.panel),
      ),
      alignment: AlignmentDirectional.centerEnd,
      padding: const EdgeInsetsDirectional.only(end: AppSpacing.lg),
      child: Icon(
        Icons.archive_outlined,
        color: AppColors.deckTextSecondary(scheme),
      ),
    );
  }
}

/// Скелетон списка колод: геометрия витрины вместо голого спиннера (F22).
class _DecksLoading extends StatelessWidget {
  const _DecksLoading();

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        final int columns = deckLibraryColumns(constraints.maxWidth);
        const double gap = kDeckGridGap;
        final double width =
            (constraints.maxWidth - gap * (columns - 1)) / columns;
        return Wrap(
          spacing: gap,
          runSpacing: gap,
          children: <Widget>[
            for (int index = 0; index < columns * 2; index++)
              SizedBox(
                width: width,
                child: Container(
                  padding: const EdgeInsets.all(AppSpacing.sm),
                  decoration: BoxDecoration(
                    color: AppColors.deckSurface(scheme),
                    borderRadius: BorderRadius.circular(AppRadii.card),
                  ),
                  child: const Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      AppSkeleton(width: 160, height: 18),
                      SizedBox(height: AppSpacing.xs),
                      AppSkeleton(width: 220, height: 14),
                      SizedBox(height: AppSpacing.xs),
                      AppSkeleton(height: 4),
                      SizedBox(height: AppSpacing.xs),
                      AppSkeleton(width: 120, height: 14),
                    ],
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}

/// Пустое состояние первого запуска (макет §10, решение Q3).
class _DecksEmptyState extends ConsumerWidget {
  const _DecksEmptyState();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final ColorScheme scheme = Theme.of(context).colorScheme;
    final bool stacked =
        MediaQuery.sizeOf(context).width < AppSizes.mobileBreakpoint;
    final double window = MediaQuery.sizeOf(context).width;
    final bool wide = window >= 1100;
    final double rightWidth = window >= 1280 ? 424 : 360;

    final Widget aiNote = Text(
      l10n.decksWelcomeAiNote,
      style: AppTypography.deckBodyMd(
        context,
        color: AppColors.deckTextSecondary(scheme),
      ),
    );
    final Widget aiAction = TextButton(
      key: const ValueKey<String>('decks-welcome-ai-setup'),
      style: TextButton.styleFrom(
        foregroundColor: AppColors.deckPrimary(scheme),
        textStyle: AppTypography.deckButtonMd(context),
      ),
      onPressed: () => context.push(AppRoutes.generationSettingsPath),
      child: Text(l10n.decksWelcomeAiAction),
    );
    final Widget aiPanel = Container(
      padding: const EdgeInsets.all(AppSpacing.sm),
      decoration: BoxDecoration(
        color: AppColors.deckPrimaryTint(scheme),
        borderRadius: BorderRadius.circular(AppRadii.input),
      ),
      child: stacked
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[aiNote, aiAction],
            )
          : Row(
              children: <Widget>[
                Expanded(child: aiNote),
                aiAction,
              ],
            ),
    );

    final BorderRadius radius = BorderRadius.circular(AppRadii.input);
    final ButtonStyle primaryStyle = FilledButton.styleFrom(
      minimumSize: const Size.fromHeight(AppSizes.buttonHeightLarge),
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
      backgroundColor: AppColors.deckPrimary(scheme),
      foregroundColor: AppColors.deckOnPrimary(scheme),
      textStyle: AppTypography.deckButtonLg(context),
      shape: RoundedRectangleBorder(borderRadius: radius),
    );
    final ButtonStyle outlinedStyle = OutlinedButton.styleFrom(
      minimumSize: const Size.fromHeight(AppSizes.buttonHeightLarge),
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
      foregroundColor: AppColors.deckPrimary(scheme),
      side: BorderSide(color: AppColors.deckPrimary(scheme), width: 1.5),
      textStyle: AppTypography.deckButtonLg(context),
      shape: RoundedRectangleBorder(borderRadius: radius),
    );

    final Widget actions = ConstrainedBox(
      constraints: BoxConstraints(maxWidth: wide ? 360 : 320),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          FilledButton.icon(
            key: const ValueKey<String>('decks-empty-create'),
            onPressed: () => createDeckManually(context, ref),
            icon: const Icon(Icons.add, size: AppSizes.icon),
            label: Text(l10n.decksCreateDeckAction),
            style: primaryStyle,
          ),
          const SizedBox(height: AppSpacing.sm + 2),
          OutlinedButton.icon(
            key: const ValueKey<String>('decks-empty-generate'),
            onPressed: () => context.push(AppRoutes.generationPath),
            icon: const Icon(Icons.auto_awesome_outlined),
            label: Text(l10n.decksCreateGenerate),
            style: outlinedStyle,
          ),
          const SizedBox(height: AppSpacing.xs),
          TextButton.icon(
            key: const ValueKey<String>('decks-empty-import'),
            onPressed: () => importDeckZip(context, ref),
            icon: const Icon(Icons.file_download_outlined),
            label: Text(l10n.decksImportButton),
            style: TextButton.styleFrom(
              foregroundColor: AppColors.deckPrimary(scheme),
              minimumSize: const Size.fromHeight(AppSizes.buttonHeight),
              textStyle: AppTypography.deckButtonMd(context),
            ),
          ),
        ],
      ),
    );

    final Widget icon = Container(
      width: 64,
      height: 64,
      decoration: BoxDecoration(
        color: AppColors.deckMintSurface(scheme),
        shape: BoxShape.circle,
      ),
      alignment: Alignment.center,
      child: Icon(
        Icons.layers_outlined,
        size: 28,
        color: AppColors.deckMintText(scheme),
      ),
    );

    final Widget intro = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: wide
          ? CrossAxisAlignment.start
          : CrossAxisAlignment.center,
      children: <Widget>[
        icon,
        const SizedBox(height: AppSpacing.xl),
        Text(
          l10n.decksEmptyTitle,
          textAlign: wide ? TextAlign.start : TextAlign.center,
          style: AppTypography.deckEmptyTitle(
            context,
            wide: wide,
            color: AppColors.deckTextPrimary(scheme),
          ),
        ),
        const SizedBox(height: AppSpacing.xs),
        ConstrainedBox(
          constraints: BoxConstraints(maxWidth: wide ? 380 : 300),
          child: Text(
            l10n.decksEmptyMessage,
            textAlign: wide ? TextAlign.start : TextAlign.center,
            style: AppTypography.deckBodyLg(
              context,
              color: AppColors.deckTextSecondary(scheme),
            ),
          ),
        ),
        const SizedBox(height: AppSpacing.xl),
        actions,
        if (!wide) ...<Widget>[
          const SizedBox(height: AppSpacing.xxl),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: aiPanel,
          ),
        ],
      ],
    );

    if (wide) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(48, 200, 48, AppSpacing.xxl),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Expanded(child: intro),
            const SizedBox(width: AppSpacing.xxxl),
            SizedBox(
              width: rightWidth,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  _EmptyStartCard(l10n: l10n),
                  const SizedBox(height: AppSpacing.md),
                  aiPanel,
                ],
              ),
            ),
          ],
        ),
      );
    }

    return Padding(
      padding: EdgeInsets.only(
        top: MediaQuery.sizeOf(context).height < 700 ? 48 : 120,
        bottom: AppSpacing.xxl,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: <Widget>[intro],
      ),
    );
  }
}

/// Памятка «С чего начать» на пустом desktop-экране (концепция C).
class _EmptyStartCard extends StatelessWidget {
  const _EmptyStartCard({required this.l10n});

  final AppLocalizations l10n;

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.all(AppSpacing.lg),
      decoration: BoxDecoration(
        color: AppColors.deckSurface(scheme),
        borderRadius: BorderRadius.circular(AppRadii.card),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Text(
            l10n.decksEmptyStartTitle.toUpperCase(),
            style: AppTypography.deckLabelSection(
              context,
              color: AppColors.deckTextSecondary(scheme),
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          _EmptyStartStep(
            number: 1,
            title: l10n.decksEmptyStartCreateTitle,
            body: l10n.decksEmptyStartCreateBody,
          ),
          const SizedBox(height: AppSpacing.md),
          _EmptyStartStep(
            number: 2,
            title: l10n.decksEmptyStartCardsTitle,
            body: l10n.decksEmptyStartCardsBody,
          ),
          const SizedBox(height: AppSpacing.md),
          _EmptyStartStep(
            number: 3,
            title: l10n.decksEmptyStartStudyTitle,
            body: l10n.decksEmptyStartStudyBody,
          ),
        ],
      ),
    );
  }
}

class _EmptyStartStep extends StatelessWidget {
  const _EmptyStartStep({
    required this.number,
    required this.title,
    required this.body,
  });

  final int number;
  final String title;
  final String body;

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    final String numberText = '$number';
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Container(
          width: 24,
          height: 24,
          decoration: BoxDecoration(
            color: AppColors.deckMintSurface(scheme),
            shape: BoxShape.circle,
          ),
          alignment: Alignment.center,
          child: Text(
            numberText,
            style: AppTypography.deckCounterValue(
              context,
              color: AppColors.deckMintText(scheme),
            ),
          ),
        ),
        const SizedBox(width: AppSpacing.sm),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Text(
                title,
                style: AppTypography.deckButtonMd(
                  context,
                  color: AppColors.deckTextPrimary(scheme),
                ),
              ),
              const SizedBox(height: 1),
              Text(
                body,
                style: AppTypography.deckBodySm(
                  context,
                  color: AppColors.deckTextSecondary(scheme),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// Счётчики для чипов фильтра.
class _FilterCounts {
  const _FilterCounts({
    required this.all,
    required this.withNew,
    required this.inProgress,
    required this.due,
  });

  factory _FilterCounts.fromSummaries(List<DeckSummary> decks) => _FilterCounts(
    all: decks.length,
    withNew: decks.where((DeckSummary deck) => deck.newCards > 0).length,
    inProgress: decks
        .where((DeckSummary deck) => deck.inProgressCards > 0)
        .length,
    due: decks.where((DeckSummary deck) => deck.dueCards > 0).length,
  );

  final int all;
  final int withNew;
  final int inProgress;
  final int due;
}
