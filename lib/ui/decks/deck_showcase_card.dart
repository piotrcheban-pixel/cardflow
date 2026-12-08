import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart' hide Card;

import 'package:tezo/domain/decks/deck_summary.dart';
import 'package:tezo/l10n/app_localizations.dart';
import 'package:tezo/ui/components/app_surfaces.dart';
import 'package:tezo/ui/decks/deck_card_tile.dart';
import 'package:tezo/ui/format/app_dates.dart';
import 'package:tezo/ui/theme/app_tokens.dart';
import 'package:tezo/ui/theme/app_typography.dart';

/// Компактная карточка колоды главной (REDESIGN-26, концепция C).
///
/// Высота ориентира — около 127 px при 100 %: монограмма, название, дата,
/// три показателя, прогресс и действие. Название не обрезается: при длинном
/// имени карточка растёт по высоте. Счётчики и CTA перестраиваются при
/// системном кегле 130–150 %.
class DeckShowcaseCard extends StatelessWidget {
  /// Создаёт карточку.
  const DeckShowcaseCard({
    required this.summary,
    required this.onOpen,
    required this.onStudy,
    required this.onMenu,
    super.key,
  });

  /// Сводка колоды.
  final DeckSummary summary;

  /// Открыть экран колоды.
  final VoidCallback onOpen;

  /// «Учить» — лист режимов конкретной колоды.
  final VoidCallback onStudy;

  /// «⋯» — контекстное меню колоды.
  final VoidCallback onMenu;

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final ColorScheme scheme = Theme.of(context).colorScheme;
    final int total = summary.totalCards;
    final int newCards = summary.newCards;
    final int studied = total - newCards;
    final int due = summary.dueCards;
    final double progress = total == 0 ? 0 : studied / total;
    final int percent = (progress * 100).round();
    final bool hasWork = due > 0 || newCards > 0;
    final bool largeText = MediaQuery.textScalerOf(context).scale(1) >= 1.25;
    final double monogram = MediaQuery.sizeOf(context).width >= 600 ? 40 : 32;
    final NumberFormat number = NumberFormat.decimalPattern('ru');
    final String date = l10n.deckUpdated(
      formatRelativeDateInline(summary.deck.updatedAt),
    );
    final Widget action = _actionButton(
      context,
      l10n,
      scheme,
      hasWork: hasWork,
    );

    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        final bool stackBottom = largeText || constraints.maxWidth < 300;
        final Widget progressBlock = Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            AppProgressBar(
              value: progress,
              height: 4,
              color: AppColors.deckMintFill(scheme),
              trackColor: AppColors.deckTrack(scheme),
              semanticsLabel: l10n.decksProgressLabel,
            ),
            const SizedBox(height: 3),
            Row(
              children: <Widget>[
                Expanded(
                  child: Text(
                    l10n.deckStudiedOfTotal(studied, total),
                    style: AppTypography.deckBodySm(
                      context,
                      color: AppColors.deckTextSecondary(scheme),
                    ),
                  ),
                ),
                const SizedBox(width: AppSpacing.xs),
                Text(
                  l10n.decksProgressPercent(percent),
                  style: AppTypography.deckMetricSmall(
                    context,
                    color: progress >= 1
                        ? AppColors.deckMintText(scheme)
                        : AppColors.deckTextPrimary(scheme),
                  ),
                ),
              ],
            ),
          ],
        );

        return Material(
          key: ValueKey<String>('deck-tile-${summary.deck.id}'),
          color: AppColors.deckSurface(scheme),
          clipBehavior: Clip.antiAlias,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppRadii.card),
            side: BorderSide(
              color: scheme.outlineVariant,
              width: AppSizes.borderWidth,
            ),
          ),
          child: InkWell(
            onTap: onOpen,
            overlayColor: WidgetStateProperty.resolveWith<Color?>(
              (Set<WidgetState> states) => states.contains(WidgetState.pressed)
                  ? AppColors.deckCardPressed(scheme)
                  : null,
            ),
            child: Padding(
              padding: const EdgeInsets.all(6),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      AppDeckMonogram(
                        name: summary.deck.name,
                        size: monogram,
                        mint: true,
                      ),
                      const SizedBox(width: AppSpacing.xs),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: <Widget>[
                            Text(
                              summary.deck.name,
                              style: AppTypography.deckCardTitle(
                                context,
                                color: AppColors.deckTextPrimary(scheme),
                              ),
                            ),
                            const SizedBox(height: 1),
                            Text(
                              date,
                              style: AppTypography.deckBodySm(
                                context,
                                color: AppColors.deckTextSecondary(scheme),
                              ),
                            ),
                          ],
                        ),
                      ),
                      IconButton(
                        key: ValueKey<String>('deck-menu-${summary.deck.id}'),
                        tooltip: l10n.deckMoreActions,
                        icon: const Icon(Icons.more_horiz, size: AppSizes.icon),
                        onPressed: onMenu,
                        constraints: const BoxConstraints(
                          minWidth: AppSizes.minTouchTarget,
                          minHeight: AppSizes.minTouchTarget,
                        ),
                        padding: EdgeInsets.zero,
                        style: IconButton.styleFrom(
                          foregroundColor: AppColors.deckTextSecondary(scheme),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: AppSpacing.xxs),
                  if (total == 0) ...<Widget>[
                    Text(
                      l10n.deckCardsEmpty,
                      style: AppTypography.deckBodySm(
                        context,
                        color: AppColors.deckTextSecondary(scheme),
                      ),
                    ),
                    const SizedBox(height: AppSpacing.xs),
                    Align(alignment: Alignment.centerRight, child: action),
                  ] else ...<Widget>[
                    Wrap(
                      spacing: AppSpacing.sm,
                      runSpacing: 2,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: <Widget>[
                        _Counter(
                          value: number.format(due),
                          label: l10n.deckCounterDue.toUpperCase(),
                          color: due > 0
                              ? AppColors.deckPrimary(scheme)
                              : AppColors.deckTextPrimary(scheme),
                          scheme: scheme,
                        ),
                        _Counter(
                          value: number.format(studied),
                          label: l10n.deckCounterInProgress.toUpperCase(),
                          color: AppColors.deckTextPrimary(scheme),
                          scheme: scheme,
                        ),
                        _Counter(
                          value: number.format(newCards),
                          label: l10n.deckCounterNew.toUpperCase(),
                          color: AppColors.deckTextPrimary(scheme),
                          scheme: scheme,
                        ),
                      ],
                    ),
                    const SizedBox(height: AppSpacing.xxs),
                    if (stackBottom) ...<Widget>[
                      progressBlock,
                      const SizedBox(height: AppSpacing.xs),
                      action,
                    ] else
                      Row(
                        children: <Widget>[
                          Expanded(child: progressBlock),
                          const SizedBox(width: AppSpacing.xs),
                          action,
                        ],
                      ),
                  ],
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _actionButton(
    BuildContext context,
    AppLocalizations l10n,
    ColorScheme scheme, {
    required bool hasWork,
  }) {
    final OutlinedBorder shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(AppRadii.input),
    );
    final TextStyle labelStyle = AppTypography.deckButtonMd(context);
    if (hasWork) {
      return OutlinedButton.icon(
        key: ValueKey<String>('deck-study-${summary.deck.id}'),
        onPressed: onStudy,
        icon: const Icon(Icons.play_arrow, size: AppSizes.icon),
        label: Text(l10n.deckStudyAction),
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(0, AppSizes.buttonHeight),
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.sm),
          foregroundColor: AppColors.deckPrimary(scheme),
          side: BorderSide(color: AppColors.deckPrimary(scheme), width: 1.5),
          textStyle: labelStyle,
          shape: shape,
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        ),
      );
    }
    return OutlinedButton.icon(
      key: ValueKey<String>('deck-study-${summary.deck.id}'),
      onPressed: onOpen,
      icon: const Icon(Icons.visibility_outlined, size: AppSizes.icon),
      label: Text(l10n.deckReviewAction),
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(0, AppSizes.buttonHeight),
        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.sm),
        foregroundColor: AppColors.deckPrimary(scheme),
        side: BorderSide(color: AppColors.deckPrimary(scheme), width: 1.5),
        textStyle: labelStyle,
        shape: shape,
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      ),
    );
  }
}

class _Counter extends StatelessWidget {
  const _Counter({
    required this.value,
    required this.label,
    required this.color,
    required this.scheme,
  });

  final String value;
  final String label;
  final Color color;
  final ColorScheme scheme;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: '$value $label',
      excludeSemantics: true,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Text(
            value,
            style: AppTypography.deckCounterValue(context, color: color),
          ),
          const SizedBox(width: 3),
          Text(
            label,
            style: AppTypography.deckCounterLabel(
              context,
              color: AppColors.deckTextSecondary(scheme),
            ),
          ),
        ],
      ),
    );
  }
}
