import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart' hide Card;

import 'package:cardflow/domain/decks/deck.dart';
import 'package:cardflow/domain/decks/deck_summary.dart';
import 'package:cardflow/l10n/app_localizations.dart';
import 'package:cardflow/ui/components/app_dialogs.dart';
import 'package:cardflow/ui/components/app_layout.dart';
import 'package:cardflow/ui/components/app_surfaces.dart';
import 'package:cardflow/ui/decks/deck_actions.dart';
import 'package:cardflow/ui/decks/deck_card_tile.dart';
import 'package:cardflow/ui/router/app_router.dart';
import 'package:cardflow/ui/state/app_providers.dart';
import 'package:cardflow/ui/state/decks_ui_providers.dart';
import 'package:cardflow/ui/theme/app_tokens.dart';

/// Действие меню архивной колоды.
enum _ArchiveDeckAction {
  /// Вернуть колоду в активные (`archived_at = null`).
  restore,

  /// Удалить безвозвратно (после подтверждения).
  deleteForever,
}

/// Экран «Архив» (итерация «Фикс BottomSheet и Экран Архива»).
///
/// Показывает только колоды с `archived_at != null` той же карточкой, что и
/// главный экран ([AppDeckCardTile]). Действия — из меню карточки: «Восстановить»
/// (обнуляет время архивации, колода возвращается в список) и «Удалить
/// навсегда» (общий диалог подтверждения удаления колоды). Тап по карточке
/// открывает то же меню: архивная колода не запускает сессию.
class ArchiveScreen extends ConsumerWidget {
  /// Создаёт экран архива.
  const ArchiveScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final AsyncValue<List<DeckSummary>> archived = ref.watch(
      archivedDeckSummariesProvider,
    );
    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          key: const ValueKey<String>('archive-back'),
          tooltip: l10n.archiveBackTooltip,
          icon: const Icon(Icons.arrow_back, size: AppSizes.navIcon),
          onPressed: () {
            if (context.canPop()) {
              context.pop();
            } else {
              context.go(AppRoutes.decksPath);
            }
          },
        ),
        title: Text(l10n.navArchive),
      ),
      body: SafeArea(
        top: false,
        child: archived.when(
          loading: () => AppPageScaffold(
            header: AppPageHeader(title: l10n.archiveTitle),
            slivers: <Widget>[const _ArchiveLoading()],
          ),
          error: (Object error, StackTrace stackTrace) => AppPageScaffold(
            header: AppPageHeader(title: l10n.archiveTitle),
            slivers: <Widget>[
              AppErrorState(
                message: l10n.archiveErrorTitle,
                retryLabel: l10n.retry,
                onRetry: () => ref.invalidate(archivedDeckSummariesProvider),
              ),
            ],
          ),
          data: (List<DeckSummary> loaded) => AppPageScaffold(
            header: AppPageHeader(
              title: l10n.archiveTitle,
              subtitle: Text(l10n.archiveSubtitleDecks(loaded.length)),
            ),
            slivers: <Widget>[
              if (loaded.isEmpty)
                const _ArchiveEmpty()
              else
                _ArchiveGrid(
                  decks: loaded,
                  onOpen: (Deck deck) =>
                      unawaited(_showDeckActions(context, ref, deck)),
                  onRestore: (Deck deck) =>
                      unawaited(_restoreDeck(context, ref, deck)),
                  onMenu: (Deck deck) =>
                      unawaited(_showDeckActions(context, ref, deck)),
                ),
            ],
          ),
        ),
      ),
    );
  }

  /// Меню архивной колоды; выбор действия выполняет [onSelect].
  Future<void> _showDeckActions(
    BuildContext context,
    WidgetRef ref,
    Deck deck,
  ) async {
    final _ArchiveDeckAction? action = await _showArchivedDeckMenu(
      context,
      deckName: deck.name,
    );
    if (action == null || !context.mounted) return;
    switch (action) {
      case _ArchiveDeckAction.restore:
        await _restoreDeck(context, ref, deck);
      case _ArchiveDeckAction.deleteForever:
        await _deleteDeckForever(context, ref, deck);
    }
  }

  /// Возвращает колоду из архива и сообщает результат.
  Future<void> _restoreDeck(
    BuildContext context,
    WidgetRef ref,
    Deck deck,
  ) async {
    final AppLocalizations l10n = AppLocalizations.of(context);
    try {
      await ref.read(deckRepositoryProvider).unarchiveDeck(deck.id);
      if (context.mounted) showAppMessage(context, l10n.archiveRestoredMessage);
    } on Object {
      if (context.mounted) showAppMessage(context, l10n.genericError);
    }
  }

  /// Безвозвратное удаление архивной колоды — только после подтверждения.
  Future<void> _deleteDeckForever(
    BuildContext context,
    WidgetRef ref,
    Deck deck,
  ) async {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final bool deleted = await deleteDeckWithConfirmation(
      context,
      ref,
      deck: deck,
    );
    if (deleted && context.mounted) {
      showAppMessage(context, l10n.archiveDeletedMessage);
    }
  }
}

/// Меню действий архивной колоды: «Восстановить» и «Удалить навсегда».
///
/// Лист один на тап по карточке и на «⋮»: одни ключи
/// (`archive-deck-restore`, `archive-deck-delete-forever`) и порядок действий.
Future<_ArchiveDeckAction?> _showArchivedDeckMenu(
  BuildContext context, {
  required String deckName,
}) {
  final AppLocalizations l10n = AppLocalizations.of(context);
  final ColorScheme scheme = Theme.of(context).colorScheme;
  return showAppSheet<_ArchiveDeckAction>(
    context: context,
    builder: (BuildContext sheetContext) => Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        AppSheetHeader(
          title: deckName,
          subtitle: l10n.deckArchivedMessage,
          icon: Icons.archive_outlined,
        ),
        ListTile(
          key: const ValueKey<String>('archive-deck-restore'),
          leading: const Icon(Icons.unarchive_outlined),
          title: Text(l10n.archiveRestoreAction),
          onTap: () =>
              Navigator.of(sheetContext).pop(_ArchiveDeckAction.restore),
        ),
        ListTile(
          key: const ValueKey<String>('archive-deck-delete-forever'),
          leading: Icon(Icons.delete_forever_outlined, color: scheme.error),
          title: Text(
            l10n.archiveDeleteForeverAction,
            style: TextStyle(color: scheme.error),
          ),
          onTap: () =>
              Navigator.of(sheetContext).pop(_ArchiveDeckAction.deleteForever),
        ),
        const SizedBox(height: AppSpacing.xs),
      ],
    ),
  );
}

/// Сетка архивных колод: та же карточка и те же колонки, что на экране
/// «Колоды» ([deckGridColumns]).
class _ArchiveGrid extends StatelessWidget {
  const _ArchiveGrid({
    required this.decks,
    required this.onOpen,
    required this.onRestore,
    required this.onMenu,
  });

  final List<DeckSummary> decks;
  final ValueChanged<Deck> onOpen;
  final ValueChanged<Deck> onRestore;
  final ValueChanged<Deck> onMenu;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        final int columns = deckGridColumns(constraints.maxWidth);
        final double gap = AppSpacing.md;
        final double width =
            (constraints.maxWidth - gap * (columns - 1)) / columns;
        // Явная ширина: иначе `Wrap` сжимается до числа карточек, а
        // `AppContentWidth` центрирует его — единственная архивная колода
        // «уезжала» в центр, тогда как заголовок выровнен по левому краю.
        return SizedBox(
          width: constraints.maxWidth,
          child: Wrap(
            alignment: WrapAlignment.start,
            crossAxisAlignment: WrapCrossAlignment.start,
            spacing: gap,
            runSpacing: gap,
            children: <Widget>[
              for (final DeckSummary summary in decks)
                SizedBox(
                  width: width,
                  child: AppDeckCardTile(
                    summary: summary,
                    onOpen: () => onOpen(summary.deck),
                    onRestore: () => onRestore(summary.deck),
                    onMenu: () => onMenu(summary.deck),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}

/// Пустой архив: объясняет, как колода сюда попадает, и возвращает к колодам.
class _ArchiveEmpty extends StatelessWidget {
  const _ArchiveEmpty();

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    return ConstrainedBox(
      constraints: BoxConstraints(
        minHeight: AppSizes.studyCardMinHeightFor(context),
      ),
      child: SizedBox(
        width: double.infinity,
        child: AppEmptyState(
          hero: true,
          icon: Icons.archive_outlined,
          title: l10n.archiveEmptyTitle,
          message: l10n.archiveEmptyMessage,
          actions: <Widget>[
            FilledButton(
              key: const ValueKey<String>('archive-empty-decks'),
              onPressed: () => context.go(AppRoutes.decksPath),
              child: Text(l10n.archiveEmptyAction),
            ),
          ],
        ),
      ),
    );
  }
}

/// Скелетон архива: геометрия карточек, пока данные читаются.
class _ArchiveLoading extends StatelessWidget {
  const _ArchiveLoading();

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: AppSpacing.sm),
      child: LayoutBuilder(
        builder: (BuildContext context, BoxConstraints constraints) {
          final int columns = deckGridColumns(constraints.maxWidth);
          final double gap = AppSpacing.md;
          final double width =
              (constraints.maxWidth - gap * (columns - 1)) / columns;
          return Wrap(
            spacing: gap,
            runSpacing: gap,
            children: <Widget>[
              for (int index = 0; index < columns * 2; index++)
                AppCardSkeleton(width: width, height: 230),
            ],
          );
        },
      ),
    );
  }
}
