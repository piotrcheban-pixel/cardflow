import 'dart:math' as math;

import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import 'package:tezo/l10n/app_localizations.dart';
import 'package:tezo/ui/theme/app_tokens.dart';
import 'package:tezo/ui/theme/app_typography.dart';

/// Верхний блок главной: «37 к повторению» + три остальных KPI.
///
/// REDESIGN-26 / концепция C. На 360 px при 100 % все четыре показателя стоят
/// в одну строку: due-блок 116 px и три метрики. При 130–150 % (или ширине
/// меньше 320) блок перестраивается: due на всю ширину, метрики в 2–3 колонки.
/// Все подписи измеряются реальным `TextStyle`/`TextScaler`, без ellipsis и без
/// уменьшения кегля.
class DeckStudySummary extends StatelessWidget {
  /// Создаёт блок.
  const DeckStudySummary({
    required this.totalCards,
    required this.dueCards,
    required this.studiedCards,
    required this.decksCount,
    required this.onStudy,
    super.key,
  });

  /// Всего карточек.
  final int totalCards;

  /// Карточек к повторению.
  final int dueCards;

  /// Изучено карточек.
  final int studiedCards;

  /// Количество колод.
  final int decksCount;

  /// Запуск общей очереди; `null` — повторять нечего.
  final VoidCallback? onStudy;

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final double textScale = MediaQuery.textScalerOf(context).scale(1);
    final NumberFormat number = NumberFormat.decimalPattern('ru');

    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        final double width = constraints.maxWidth;
        final List<_MetricData> metrics = <_MetricData>[
          _MetricData(
            keyName: 'decks-kpi-total',
            value: number.format(totalCards),
            label: l10n.decksMetricTotal,
          ),
          _MetricData(
            keyName: 'decks-kpi-studied',
            value: number.format(studiedCards),
            label: l10n.decksMetricStudied,
          ),
          _MetricData(
            keyName: 'decks-kpi-decks',
            value: number.format(decksCount),
            label: l10n.decksMetricDecksLabel(decksCount),
          ),
        ];
        final String dueLabel = dueCards == 0
            ? l10n.deckAllReviewed
            : l10n.deckCounterDue.toLowerCase();
        // AUD-18-04 / P3 (REDESIGN-30): порог 1,25 пропускал кегли 1,15–1,24 —
        // в одной строке из четырёх блоков ячейки становились уже самого
        // длинного слова («КАРТОЧЕК» 72,4 px в ячейке 65,3 px) и Flutter рвал
        // слово по буквам. Решение о раскладке принимается по фактическим
        // ширинам, порог остаётся только дополнительным условием.
        final bool fourInRow = _fourInRowFits(
          context,
          width: width,
          metrics: metrics,
          dueLabel: dueLabel,
        );
        final bool stacked = width < 320 || textScale >= 1.25 || !fourInRow;
        final Widget due = _DueBlock(
          due: dueCards,
          onStudy: dueCards > 0 ? onStudy : null,
          label: dueLabel,
        );

        if (!stacked) {
          return Align(
            alignment: Alignment.centerLeft,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 620),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  SizedBox(width: 108, child: due),
                  const SizedBox(width: AppSpacing.xs + 2),
                  Expanded(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        for (int index = 0; index < metrics.length; index++)
                          Expanded(
                            child: Padding(
                              padding: EdgeInsets.only(
                                left: index == 0 ? 2 : AppSpacing.sm,
                              ),
                              child: _MetricCell(data: metrics[index]),
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          );
        }

        final double maxLabel = _maxLabelWidth(context, metrics);
        // Считаем по самому длинному слову: перенос по границе слов разрешён,
        // а внутри слова — нет. +8 px внутреннего воздуха на ячейку.
        final double columnSlot = maxLabel + 8;
        final int columns =
            ((width + AppSpacing.sm) / (columnSlot + AppSpacing.sm))
                .floor()
                .clamp(1, 3);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            due,
            const SizedBox(height: AppSpacing.xs),
            Wrap(
              spacing: AppSpacing.sm,
              runSpacing: AppSpacing.xs,
              children: <Widget>[
                for (final _MetricData metric in metrics)
                  SizedBox(
                    width: (width - AppSpacing.sm * (columns - 1)) / columns,
                    child: _MetricCell(data: metric),
                  ),
              ],
            ),
          ],
        );
      },
    );
  }

  /// Максимальная ширина подписи KPI в текущем стиле и масштабе.
  static double _maxLabelWidth(
    BuildContext context,
    List<_MetricData> metrics,
  ) {
    double maxWidth = 0;
    for (final _MetricData metric in metrics) {
      final double width = _labelMinWidth(context, metric.label);
      if (width > maxWidth) maxWidth = width;
    }
    return maxWidth;
  }

  /// Минимальная ширина подписи: самое длинное её слово в текущем стиле.
  ///
  /// Перенос по границе слов разрешён, разрыв внутри слова — нет, поэтому
  /// критерий ширины ячейки — самое длинное слово.
  static double _labelMinWidth(BuildContext context, String label) {
    final TextStyle style = AppTypography.deckCounterLabel(
      context,
      color: Theme.of(context).colorScheme.onSurface,
    );
    double maxWidth = 0;
    for (final String word in label.toUpperCase().split(' ')) {
      if (word.isEmpty) continue;
      final TextPainter painter = TextPainter(
        text: TextSpan(text: word, style: style),
        textDirection: Directionality.of(context),
        textScaler: MediaQuery.textScalerOf(context),
        maxLines: 1,
      )..layout();
      if (painter.width > maxWidth) maxWidth = painter.width;
      painter.dispose();
    }
    return maxWidth;
  }

  /// Ширина блока «к повторению» в разложенной в строку ветке.
  static const double _dueBlockWidth = 108;

  /// Зазор между due-блоком и метриками в разложенной в строку ветке.
  static const double _rowGap = AppSpacing.xs + 2;

  /// Помещаются ли четыре блока в одну строку при текущем кегле.
  ///
  /// Проверяется каждая ячейка отдельно: её собственное самое длинное слово
  /// должно помещаться в фактическую ширину этой ячейки (у первой слева отступ
  /// 2 px, у остальных — 12 px).
  static bool _fourInRowFits(
    BuildContext context, {
    required double width,
    required List<_MetricData> metrics,
    required String dueLabel,
  }) {
    final double available = math.min(width, 620);
    final double dueInner = _dueBlockWidth - AppSpacing.xs * 2;
    if (_labelMinWidth(context, dueLabel) > dueInner + 0.5) return false;
    if (metrics.isEmpty) return true;
    final double metricsArea = available - _dueBlockWidth - _rowGap;
    if (!metricsArea.isFinite || metricsArea <= 0) return false;
    final double slot = metricsArea / metrics.length;
    for (int index = 0; index < metrics.length; index++) {
      final double inner = slot - (index == 0 ? 2 : AppSpacing.sm);
      if (inner <= 0) return false;
      if (_labelMinWidth(context, metrics[index].label) > inner + 0.5) {
        return false;
      }
    }
    return true;
  }
}

class _DueBlock extends StatelessWidget {
  const _DueBlock({
    required this.due,
    required this.label,
    required this.onStudy,
  });

  final int due;
  final String label;
  final VoidCallback? onStudy;

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final ColorScheme scheme = Theme.of(context).colorScheme;
    final bool enabled = onStudy != null;
    final Color background = enabled
        ? AppColors.deckPrimary(scheme)
        : AppColors.deckPrimaryTint(scheme);
    final Color foreground = enabled
        ? AppColors.deckOnPrimary(scheme)
        : AppColors.deckTextPrimary(scheme);
    final Color secondary = enabled
        ? AppColors.deckOnPrimary(scheme).withValues(alpha: 0.82)
        : AppColors.deckTextSecondary(scheme);
    final String dueText = '$due';

    return KeyedSubtree(
      key: const ValueKey<String>('decks-kpi-due'),
      child: Semantics(
        key: const ValueKey<String>('decks-global-study'),
        button: enabled,
        enabled: enabled,
        label: enabled
            ? '${l10n.deckStudyAction}: ${l10n.shellDueToday(due)}'
            : l10n.deckAllReviewed,
        child: Tooltip(
          message: enabled ? l10n.deckStudyAction : l10n.deckAllReviewed,
          child: Material(
            color: background,
            borderRadius: BorderRadius.circular(AppRadii.input),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              key: const ValueKey<String>('decks-global-study-button'),
              onTap: onStudy,
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 48),
                child: Stack(
                  children: <Widget>[
                    Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: AppSpacing.xs,
                        vertical: 4,
                      ),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Text(
                            dueText,
                            maxLines: 1,
                            style: AppTypography.deckDueValue(
                              context,
                              color: foreground,
                            ),
                          ),
                          const SizedBox(height: 1),
                          Text(
                            label,
                            key: const ValueKey<String>('decks-kpi-due-label'),
                            maxLines: 2,
                            softWrap: true,
                            overflow: TextOverflow.visible,
                            style: AppTypography.deckCounterLabel(
                              context,
                              color: secondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Positioned(
                      right: AppSpacing.xs,
                      top: 6,
                      child: Icon(
                        enabled ? Icons.play_arrow : Icons.check,
                        size: AppSizes.iconSmall,
                        color: foreground,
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

class _MetricData {
  const _MetricData({
    required this.keyName,
    required this.value,
    required this.label,
  });

  final String keyName;
  final String value;
  final String label;
}

class _MetricCell extends StatelessWidget {
  const _MetricCell({required this.data});

  final _MetricData data;

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    return Semantics(
      key: ValueKey<String>(data.keyName),
      label: '${data.value} ${data.label}',
      excludeSemantics: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Text(
            data.value,
            maxLines: 1,
            style: AppTypography.deckMetric(
              context,
              color: AppColors.deckTextPrimary(scheme),
            ),
          ),
          const SizedBox(height: 2),
          Text(
            data.label.toUpperCase(),
            maxLines: null,
            softWrap: true,
            overflow: TextOverflow.visible,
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
