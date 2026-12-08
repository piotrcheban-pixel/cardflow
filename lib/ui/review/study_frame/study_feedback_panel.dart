/// Единая обратная связь Study-режимов (REDESIGN-17, SH-05).
///
/// Три тона: «верно», «неверно», «почти». Цвета — существующие
/// `AppColors.feedback*`, радиус и отступы — общая дизайн-система. Режим
/// передаёт свой заголовок и содержимое (правильный ответ, пояснение), панель
/// отвечает только за тон, типографику и объявление результата скринридеру.
library;

import 'package:material_ui/material_ui.dart';

import 'package:tezo/ui/review/study_frame/study_frame_metrics.dart';
import 'package:tezo/ui/theme/app_tokens.dart';

/// Тон обратной связи.
enum StudyFeedbackTone {
  /// Ответ верный.
  correct,

  /// Ответ неверный.
  wrong,

  /// Ответ почти верный (орфография/опечатка).
  almost,
}

/// Панель результата ответа.
class StudyFeedbackPanel extends StatelessWidget {
  /// Создаёт панель.
  const StudyFeedbackPanel({
    required this.tone,
    required this.title,
    required this.child,
    this.titleKey,
    super.key,
  });

  /// Тон (цвет фона/иконки).
  final StudyFeedbackTone tone;

  /// Заголовок результата («Верно», «Неверно», «Почти!»).
  final String title;

  /// Содержимое режима: правильный ответ, пояснение и т. п.
  final Widget child;

  /// Ключ заголовка (контракты режимов сохраняют свои ключи).
  final Key? titleKey;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;
    final (Color background, Color foreground, IconData icon) = switch (tone) {
      StudyFeedbackTone.correct => (
        AppColors.feedbackCorrectBackground(scheme),
        AppColors.feedbackCorrectForeground(scheme),
        Icons.check_circle,
      ),
      StudyFeedbackTone.wrong => (
        AppColors.feedbackWrongBackground(scheme),
        AppColors.feedbackWrongForeground(scheme),
        Icons.cancel,
      ),
      StudyFeedbackTone.almost => (
        AppColors.feedbackAlmostBackground(scheme),
        AppColors.feedbackAlmostForeground(scheme),
        Icons.info_outline,
      ),
    };
    return Semantics(
      liveRegion: true,
      container: true,
      child: Container(
        padding: const EdgeInsets.all(StudyFrameMetrics.feedbackPadding),
        decoration: BoxDecoration(
          color: background,
          borderRadius: BorderRadius.circular(StudyFrameMetrics.feedbackRadius),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Icon(icon, size: AppSizes.icon, color: foreground),
                const SizedBox(width: AppSpacing.xs),
                Expanded(
                  child: Text(
                    title,
                    key: titleKey,
                    style: theme.textTheme.titleSmall?.copyWith(
                      color: foreground,
                    ),
                  ),
                ),
              ],
            ),
            DefaultTextStyle.merge(
              style: theme.textTheme.bodyMedium?.copyWith(color: foreground),
              child: Padding(
                padding: const EdgeInsets.only(top: AppSpacing.xxs),
                child: child,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
