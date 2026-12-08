import 'package:material_ui/material_ui.dart';

import 'package:tezo/l10n/app_localizations.dart';
import 'package:tezo/ui/components/app_dialogs.dart';
import 'package:tezo/ui/state/decks_ui_providers.dart';
import 'package:tezo/ui/theme/app_tokens.dart';
import 'package:tezo/ui/theme/app_typography.dart';

/// Выбор в нижнем листе действий главной страницы (REDESIGN-04).
sealed class DecksSheetSelection {
  const DecksSheetSelection();
}

/// Выбрана сортировка списка.
final class DecksSortSelection extends DecksSheetSelection {
  /// Создаёт выбор сортировки.
  const DecksSortSelection(this.value);

  /// Новый порядок.
  final DecksSort value;
}

/// Выбран режим отображения.
final class DecksViewSelection extends DecksSheetSelection {
  /// Создаёт выбор режима отображения.
  const DecksViewSelection(this.value);

  /// Новый режим.
  final DecksViewMode value;
}

/// Выбран импорт ZIP.
final class DecksImportSelection extends DecksSheetSelection {
  /// Создаёт выбор импорта.
  const DecksImportSelection();
}

/// Нижний лист «⋯» главной страницы: сортировка, вид, импорт (эталон §11).
///
/// Все пункты рабочие и вызывают существующие функции: смена провайдеров
/// сортировки/вида и `importDeckZip`. Лист построен на общей обёртке
/// [showAppSheet] (одна компактная ручка, учёт клавиатуры и safe-area).
Future<DecksSheetSelection?> showDecksActionsSheet(
  BuildContext context, {
  required DecksSort sort,
  required DecksViewMode viewMode,
}) {
  return showAppSheet<DecksSheetSelection>(
    context: context,
    builder: (BuildContext sheetContext) =>
        _DecksActionsSheet(sort: sort, viewMode: viewMode),
  );
}

class _DecksActionsSheet extends StatelessWidget {
  const _DecksActionsSheet({required this.sort, required this.viewMode});

  final DecksSort sort;
  final DecksViewMode viewMode;

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final ColorScheme scheme = Theme.of(context).colorScheme;
    final Color primary = AppColors.deckPrimary(scheme);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        AppSheetHeader(
          title: l10n.decksActionsTitle,
          icon: Icons.tune,
          trailing: IconButton(
            tooltip: l10n.cancel,
            icon: const Icon(Icons.close, size: AppSizes.icon),
            onPressed: () => Navigator.of(context).pop(),
          ),
        ),
        _SectionLabel(text: l10n.decksSortTooltip),
        for (final DecksSort value in DecksSort.values)
          ListTile(
            key: ValueKey<String>('decks-sort-${value.name}'),
            selected: sort == value,
            leading: Icon(
              _sortIcon(value),
              size: AppSizes.icon,
              color: sort == value ? primary : scheme.onSurfaceVariant,
            ),
            title: Text(_sortLabel(l10n, value)),
            trailing: sort == value
                ? Icon(Icons.check, size: AppSizes.icon, color: primary)
                : null,
            onTap: () => Navigator.of(context).pop(DecksSortSelection(value)),
          ),
        const Divider(height: AppSpacing.xl),
        _SectionLabel(text: l10n.decksViewTitle),
        for (final DecksViewMode value in DecksViewMode.values)
          ListTile(
            key: ValueKey<String>('decks-view-${value.name}'),
            selected: viewMode == value,
            leading: Icon(
              value == DecksViewMode.grid ? Icons.grid_view : Icons.view_list,
              size: AppSizes.icon,
              color: viewMode == value ? primary : scheme.onSurfaceVariant,
            ),
            title: Text(
              value == DecksViewMode.grid
                  ? l10n.decksViewGrid
                  : l10n.decksViewList,
            ),
            trailing: viewMode == value
                ? Icon(Icons.check, size: AppSizes.icon, color: primary)
                : null,
            onTap: () => Navigator.of(context).pop(DecksViewSelection(value)),
          ),
        const Divider(height: AppSpacing.xl),
        ListTile(
          key: const ValueKey<String>('decks-import'),
          leading: const Icon(
            Icons.file_download_outlined,
            size: AppSizes.icon,
          ),
          title: Text(l10n.decksImportZipAction),
          onTap: () => Navigator.of(context).pop(const DecksImportSelection()),
        ),
        const SizedBox(height: AppSpacing.sm),
      ],
    );
  }

  static String _sortLabel(AppLocalizations l10n, DecksSort sort) =>
      switch (sort) {
        DecksSort.due => l10n.decksSortDue,
        DecksSort.progress => l10n.decksSortProgress,
        DecksSort.cards => l10n.decksSortCards,
        DecksSort.name => l10n.decksSortName,
      };

  static IconData _sortIcon(DecksSort sort) => switch (sort) {
    DecksSort.due => Icons.schedule,
    DecksSort.progress => Icons.trending_up,
    DecksSort.cards => Icons.style_outlined,
    DecksSort.name => Icons.sort_by_alpha,
  };
}

class _SectionLabel extends StatelessWidget {
  const _SectionLabel({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.md,
        AppSpacing.sm,
        AppSpacing.md,
        AppSpacing.xxs,
      ),
      child: Text(
        text.toUpperCase(),
        style: AppTypography.deckLabelSection(
          context,
          color: AppColors.deckTextSecondary(Theme.of(context).colorScheme),
        ),
      ),
    );
  }
}
