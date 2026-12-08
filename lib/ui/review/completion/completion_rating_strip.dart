import 'package:material_ui/material_ui.dart';

import 'package:tezo/domain/scheduling/rating.dart';
import 'package:tezo/l10n/app_localizations.dart';
import 'package:tezo/ui/review/completion/session_completion_data.dart';
import 'package:tezo/ui/review/completion/session_completion_layout.dart';
import 'package:tezo/ui/review/completion/session_completion_theme.dart';
import 'package:tezo/ui/theme/app_tokens.dart';

/// Ширина листа, если ограничение ширины неизвестно (узкий телефон).
const double _legendFallbackWidth = 288;

/// Полоса распределения оценок и легенда 4 / 2 × 2.
class CompletionRatingStrip extends StatelessWidget {
  /// Создаёт полосу.
  const CompletionRatingStrip({
    required this.counts,
    this.twoColumns = false,
    super.key,
  });

  /// Разбивка оценок.
  final SessionRatingCounts counts;

  /// Легенда в 2 × 2 (130–150 %, узкий экран).
  final bool twoColumns;

  Color _segmentColor(BuildContext context, Rating rating) {
    return switch (rating) {
      Rating.again => SessionCompletionTheme.againSegment(context),
      Rating.hard => SessionCompletionTheme.hardSegment(context),
      Rating.good => SessionCompletionTheme.goodSegment(context),
      Rating.easy => SessionCompletionTheme.easySegment(context),
    };
  }

  Color _labelColor(BuildContext context, Rating rating) {
    return switch (rating) {
      Rating.again => SessionCompletionTheme.againInk(context),
      Rating.hard => SessionCompletionTheme.hardInk(context),
      Rating.good => SessionCompletionTheme.primary(context),
      Rating.easy => SessionCompletionTheme.mintText(context),
    };
  }

  int _countFor(Rating rating) => switch (rating) {
    Rating.again => counts.again,
    Rating.hard => counts.hard,
    Rating.good => counts.good,
    Rating.easy => counts.easy,
  };

  /// Подпись легенды (ARB).
  static String _legendLabel(AppLocalizations l10n, Rating rating) =>
      switch (rating) {
        Rating.again => l10n.ratingAgain,
        Rating.hard => l10n.ratingHard,
        Rating.good => l10n.ratingGood,
        Rating.easy => l10n.ratingEasy,
      };

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    if (counts.total == 0) return const SizedBox.shrink();
    return Column(
      key: const ValueKey<String>('completion-rating-strip'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        ExcludeSemantics(
          child: ClipRRect(
            borderRadius: BorderRadius.circular(99),
            child: SizedBox(
              height: 9,
              child: Row(
                children: <Widget>[
                  for (final Rating rating in Rating.values)
                    if (_countFor(rating) > 0)
                      Expanded(
                        flex: _countFor(rating),
                        child: ColoredBox(
                          color: _segmentColor(context, rating),
                          child: const SizedBox.expand(),
                        ),
                      ),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(height: AppSpacing.xs + 2),
        LayoutBuilder(
          builder: (BuildContext context, BoxConstraints constraints) {
            // P3-01 (REDESIGN-30): колонки выбираются по фактической ширине
            // самого широкого слова подписи в её реальном стиле и с текущим
            // `TextScaler`. Раньше число колонок было жёстким (2 или 4), и
            // при OpenDyslexic на узком экране «Затрудняюсь» (148,6 px против
            // ячейки 138 px) обрезалось по краю: `maxLines: 1` +
            // `softWrap: false` + `clip`.
            final int maxColumns = twoColumns ? 2 : 4;
            // Широкий экран сохраняет прежний плотный зазор 8; узкий — 12.
            final double gap = twoColumns ? AppSpacing.sm : AppSpacing.xs;
            final TextStyle labelStyle = SessionCompletionTheme.legendLabel(
              context,
            );
            final TextScaler textScaler = MediaQuery.textScalerOf(context);
            final int columns = completionLegendColumns(
              availableWidth: constraints.maxWidth.isFinite
                  ? constraints.maxWidth
                  : _legendFallbackWidth,
              minCellWidths: completionMetricMinWidths(
                labels: <String>[
                  for (final Rating rating in Rating.values)
                    _legendLabel(l10n, rating),
                ],
                style: labelStyle,
                textScaler: textScaler,
              ),
              maxColumns: maxColumns,
              gap: gap,
            );
            final double itemWidth = constraints.maxWidth.isFinite
                ? (constraints.maxWidth - gap * (columns - 1)) / columns
                : 80;
            return Wrap(
              spacing: gap,
              runSpacing: columns >= 4 ? 2 : 7,
              children: <Widget>[
                for (final Rating rating in Rating.values)
                  SizedBox(
                    key: ValueKey<String>('completion-legend-${rating.name}'),
                    width: itemWidth,
                    child: _LegendItem(
                      count: _countFor(rating),
                      label: _legendLabel(l10n, rating),
                      color: _labelColor(context, rating),
                    ),
                  ),
              ],
            );
          },
        ),
      ],
    );
  }
}

class _LegendItem extends StatelessWidget {
  const _LegendItem({
    required this.count,
    required this.label,
    required this.color,
  });

  final int count;
  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Container(
              width: 6,
              height: 6,
              decoration: BoxDecoration(color: color, shape: BoxShape.circle),
            ),
            const SizedBox(width: 5),
            Text(
              count.toString(),
              style: SessionCompletionTheme.legendValue(context),
            ),
          ],
        ),
        const SizedBox(height: 1),
        // Перенос — только между словами; обрезки и ellipsis нет
        // (P3-01, REDESIGN-30). Ширина ячейки гарантирует, что самое широкое
        // слово подписи помещается целиком, поэтому разрыва по буквам не
        // возникает — даже в OpenDyslexic на 320 px при 150 %.
        Text(
          label,
          maxLines: 2,
          softWrap: true,
          style: SessionCompletionTheme.legendLabel(context),
        ),
      ],
    );
  }
}
