/// P9: строка сводки результата генерации над списком карточек.
///
/// Текст — только из ARB: домен отдаёт исход и числа, виджет не придумывает
/// формулировок. Одна строка; при нехватке ширины переносится.
library;

import 'package:material_ui/material_ui.dart';

import 'package:cardflow/domain/generation/generation_result_summary.dart';
import 'package:cardflow/l10n/app_localizations.dart';
import 'package:cardflow/ui/theme/app_tokens.dart';

/// Текст сводки для [summary] (без побочных эффектов, удобно тестировать).
String generationResultSummaryText(
  AppLocalizations l10n,
  GenerationResultSummary summary,
) {
  final int accepted = summary.accepted;
  final int requested = summary.requested;
  if (requested <= 0) {
    return l10n.generationResultSummaryAuto(accepted);
  }
  return switch (summary.outcome) {
    GenerationResultOutcome.complete => l10n.generationResultSummaryComplete(
      accepted,
      requested,
    ),
    GenerationResultOutcome.exhaustedSection =>
      summary.exhaustedSectionTitle == null
          ? l10n.generationResultSummaryExhausted(accepted, requested)
          : l10n.generationResultSummaryExhaustedSection(
              accepted,
              requested,
              summary.exhaustedSectionTitle!,
            ),
    GenerationResultOutcome.failedFragments =>
      l10n.generationResultSummaryFailed(
        accepted,
        requested,
        summary.failedFragments,
      ),
    GenerationResultOutcome.fewFacts => l10n.generationResultSummaryFewFacts(
      accepted,
      requested,
    ),
    GenerationResultOutcome.imagesMissing =>
      l10n.generationResultSummaryImagesMissing(
        accepted,
        requested,
        summary.missingImages,
      ),
    GenerationResultOutcome.incomplete =>
      l10n.generationResultSummaryIncomplete(accepted, requested),
  };
}

/// Сводка результата: одна строка над списком карточек.
class GenerationResultSummaryView extends StatelessWidget {
  /// Создаёт строку сводки.
  const GenerationResultSummaryView({required this.summary, super.key});

  /// Исход и числа прогона.
  final GenerationResultSummary summary;

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final ThemeData theme = Theme.of(context);
    return Padding(
      key: const ValueKey<String>('generation-result-summary'),
      padding: const EdgeInsets.only(bottom: AppSpacing.xs),
      child: Text(
        generationResultSummaryText(l10n, summary),
        key: const ValueKey<String>('generation-result-summary-text'),
        style: theme.textTheme.titleSmall,
      ),
    );
  }
}
