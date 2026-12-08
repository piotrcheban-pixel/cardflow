import 'package:material_ui/material_ui.dart';

import 'package:tezo/l10n/app_localizations.dart';
import 'package:tezo/ui/components/app_buttons.dart';
import 'package:tezo/ui/review/completion/completion_seal.dart';
import 'package:tezo/ui/review/completion/session_completion_theme.dart';
import 'package:tezo/ui/theme/app_tokens.dart';

/// Пустое состояние только review-сессий (REDESIGN-13).
///
/// Глобальные `ReviewEmptyView` и `AppEmptyState` не используются и не
/// изменяются: Study-режимы должны остаться на прежней реализации.
class ReviewCompletionEmptyView extends StatelessWidget {
  /// Создаёт пустое состояние.
  const ReviewCompletionEmptyView({
    required this.title,
    required this.message,
    required this.onBack,
    this.onContinue,
    this.onPractice,
    this.notice,
    super.key,
  });

  /// Заголовок.
  final String title;

  /// Пояснение.
  final String message;

  /// Возврат назад.
  final VoidCallback onBack;

  /// «Продолжить без лимита» (только дневной лимит).
  final VoidCallback? onContinue;

  /// «Тренировать» (только дневной лимит).
  final VoidCallback? onPractice;

  /// Сообщение сессии в собственном in-flow слоте (REDESIGN-22, AUD-18-01-R3).
  ///
  ///  `null` — сообщения нет; нижний лист не резервирует место.
  final Widget? notice;

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final bool hasAlternatives = onContinue != null || onPractice != null;
    final Widget actions = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        if (onContinue != null) ...<Widget>[
          FilledButton(
            key: const ValueKey<String>('review-empty-continue'),
            onPressed: onContinue,
            style: AppButtons.large(context).copyWith(
              backgroundColor: WidgetStatePropertyAll<Color>(
                SessionCompletionTheme.primary(context),
              ),
              foregroundColor: WidgetStatePropertyAll<Color>(
                SessionCompletionTheme.onPrimary(context),
              ),
            ),
            child: Text(l10n.reviewDailyLimitContinueAction),
          ),
          const SizedBox(height: AppSpacing.sm),
        ],
        if (onPractice != null) ...<Widget>[
          OutlinedButton(
            key: const ValueKey<String>('review-empty-practice'),
            onPressed: onPractice,
            style: OutlinedButton.styleFrom(
              minimumSize: const Size(0, AppSizes.buttonHeightLarge),
              foregroundColor: SessionCompletionTheme.primary(context),
              side: BorderSide(color: SessionCompletionTheme.primary(context)),
              shape: const RoundedRectangleBorder(
                borderRadius: BorderRadius.all(
                  Radius.circular(AppRadii.control),
                ),
              ),
            ),
            child: Text(l10n.practiceStartAction),
          ),
          const SizedBox(height: AppSpacing.sm),
        ],
        if (hasAlternatives)
          TextButton(
            key: const ValueKey<String>('review-empty-back'),
            onPressed: onBack,
            child: Text(l10n.reviewBack),
          )
        else
          FilledButton(
            key: const ValueKey<String>('review-empty-back'),
            onPressed: onBack,
            style: AppButtons.large(context).copyWith(
              backgroundColor: WidgetStatePropertyAll<Color>(
                SessionCompletionTheme.primary(context),
              ),
              foregroundColor: WidgetStatePropertyAll<Color>(
                SessionCompletionTheme.onPrimary(context),
              ),
            ),
            child: Text(l10n.reviewBack),
          ),
      ],
    );
    return ColoredBox(
      color: SessionCompletionTheme.canvas(context),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Container(
            decoration: BoxDecoration(
              color: SessionCompletionTheme.mintSurface(context),
              borderRadius: const BorderRadius.vertical(
                bottom: Radius.circular(34),
              ),
            ),
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.lg,
              AppSpacing.lg,
              AppSpacing.lg,
              AppSpacing.xxl,
            ),
            child: Column(
              children: <Widget>[
                const CompletionSeal(compact: true),
                const SizedBox(height: AppSpacing.sm),
                Text(
                  title,
                  textAlign: TextAlign.center,
                  style: SessionCompletionTheme.emptyTitle(context),
                ),
                const SizedBox(height: AppSpacing.xs),
                Text(
                  message,
                  textAlign: TextAlign.center,
                  style: SessionCompletionTheme.emptyMessage(context),
                ),
              ],
            ),
          ),
          Expanded(
            child: Container(
              width: double.infinity,
              decoration: BoxDecoration(
                color: SessionCompletionTheme.surface(context),
                borderRadius: const BorderRadius.vertical(
                  top: Radius.circular(24),
                ),
                boxShadow: SessionCompletionTheme.sheetShadow(context),
              ),
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(
                  AppSpacing.lg,
                  AppSpacing.lg,
                  AppSpacing.lg,
                  AppSpacing.lg,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    if (notice != null) ...<Widget>[
                      notice!,
                      const SizedBox(height: AppSpacing.md),
                    ],
                    actions,
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
