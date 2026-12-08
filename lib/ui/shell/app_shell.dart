/// Оболочка навигации приложения (SPEC A6.1, ADR-038).
///
/// Широкий экран (≥1024 px) — постоянная боковая панель 240 px и верхняя
/// панель 56 px вокруг ветки `StatefulShellRoute`. Узкий экран — та же панель
/// в выдвижном ящике (`Drawer`) и кнопка меню в верхней панели: так выглядит
/// эталонный макет Gemini/Stitch v2. Нижняя `NavigationBar` прежней оболочки
/// заменена осознанно (ADR-038), все маршруты и разделы сохранены.
///
/// Пункты «ИИ-генерация» и «Конструктор» живут вне ветвей (маршруты верхнего
/// уровня `/generate`, `/constructor`) и открываются поверх оболочки — это
/// существующая архитектура маршрутов, дублировать её второй копией нельзя.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart' show StatefulNavigationShell;
import 'package:material_ui/material_ui.dart';

import 'package:tezo/domain/decks/deck_summary.dart';
import 'package:tezo/l10n/app_localizations.dart';
import 'package:tezo/ui/decks/deck_actions.dart';
import 'package:tezo/ui/shell/app_sidebar.dart';
import 'package:tezo/ui/shell/app_top_header.dart';
import 'package:tezo/ui/shell/home_chrome_scope.dart';
import 'package:tezo/ui/state/decks_ui_providers.dart';
import 'package:tezo/ui/theme/app_tokens.dart';
import 'package:tezo/ui/theme/app_typography.dart';

/// Оболочка с тремя ветками: колоды, статистика, настройки.
class AppShell extends ConsumerWidget {
  /// Создаёт оболочку вокруг [navigationShell].
  const AppShell({required this.navigationShell, super.key});

  /// Текущая ветка `StatefulShellRoute`.
  final StatefulNavigationShell navigationShell;

  void _goBranch(int index) {
    navigationShell.goBranch(
      index,
      initialLocation: index == navigationShell.currentIndex,
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    final AppLocalizations l10n = AppLocalizations.of(context);
    final double width = MediaQuery.sizeOf(context).width;
    final bool wide = width >= AppSizes.sidebarBreakpoint;
    final bool compactRail = !wide && width >= AppSizes.railBreakpoint;
    final bool home = navigationShell.currentIndex == 0;
    final bool wideBar = width >= AppSizes.railBreakpoint;
    final AsyncValue<List<DeckSummary>> summaries = ref.watch(
      allDeckSummariesProvider,
    );
    final bool noDecks = summaries.hasValue && summaries.value!.isEmpty;

    final Widget homeCreate = wideBar
        ? FilledButton.icon(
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
          )
        : IconButton(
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
          );

    Widget topHeader(VoidCallback? onOpenNav) => AppTopHeader(
      onOpenNav: onOpenNav,
      showBorder: !home,
      backgroundColor: home ? AppColors.deckCanvas(scheme) : null,
      title: home ? l10n.decksTitle : null,
      titleStyle: home
          ? AppTypography.deckBarTitle(context, wide: wideBar)
          : null,
      trailing: home && !noDecks ? homeCreate : null,
      height: home ? (wideBar ? 56 : 52) : null,
    );

    final Widget branch = HomeChromeScope(
      providesHeader: home,
      child: navigationShell,
    );

    final Widget sidebar = AppSidebar(
      currentBranch: navigationShell.currentIndex,
      onSelectBranch: _goBranch,
      onSearch: () {
        ref.read(decksQueryProvider.notifier).clearSearch();
        ref.read(decksSearchFocusProvider.notifier).request();
        _goBranch(0);
      },
    );

    if (wide) {
      return Scaffold(
        body: SafeArea(
          bottom: false,
          child: Row(
            children: <Widget>[
              SizedBox(
                width: AppSizes.sidebarWidthFor(context),
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    border: Border(
                      right: BorderSide(
                        color: scheme.outlineVariant,
                        width: AppSizes.borderWidth,
                      ),
                    ),
                  ),
                  child: sidebar,
                ),
              ),
              Expanded(
                child: Column(
                  children: <Widget>[
                    topHeader(null),
                    Expanded(child: branch),
                  ],
                ),
              ),
            ],
          ),
        ),
      );
    }

    // 640–1024 px: постоянная компактная рейка (находка N6) — разделы видны
    // без «бургера», путь до главного меню остаётся одним действием.
    if (compactRail) {
      return Scaffold(
        body: SafeArea(
          bottom: false,
          child: Row(
            children: <Widget>[
              DecoratedBox(
                decoration: BoxDecoration(
                  border: Border(
                    right: BorderSide(
                      color: scheme.outlineVariant,
                      width: AppSizes.borderWidth,
                    ),
                  ),
                ),
                child: AppNavRail(
                  currentBranch: navigationShell.currentIndex,
                  onSelectBranch: _goBranch,
                  onSearch: () {
                    ref.read(decksQueryProvider.notifier).clearSearch();
                    ref.read(decksSearchFocusProvider.notifier).request();
                    _goBranch(0);
                  },
                ),
              ),
              Expanded(
                child: Column(
                  children: <Widget>[
                    topHeader(null),
                    Expanded(child: branch),
                  ],
                ),
              ),
            ],
          ),
        ),
      );
    }

    return Scaffold(
      drawer: Drawer(
        width: 288,
        backgroundColor: scheme.surfaceContainerLowest,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.horizontal(
            right: Radius.circular(AppRadii.panel),
          ),
        ),
        child: Builder(
          builder: (BuildContext drawerContext) => SafeArea(
            child: AppSidebar(
              currentBranch: navigationShell.currentIndex,
              onSelectBranch: _goBranch,
              onSearch: () {
                Navigator.of(drawerContext).pop();
                ref.read(decksQueryProvider.notifier).clearSearch();
                ref.read(decksSearchFocusProvider.notifier).request();
                _goBranch(0);
              },
              onNavigate: () => Navigator.of(drawerContext).pop(),
              onClose: () => Navigator.of(drawerContext).pop(),
            ),
          ),
        ),
      ),
      body: Builder(
        builder: (BuildContext bodyContext) => SafeArea(
          bottom: false,
          child: Column(
            children: <Widget>[
              topHeader(() => Scaffold.of(bodyContext).openDrawer()),
              Expanded(child: branch),
            ],
          ),
        ),
      ),
    );
  }
}
