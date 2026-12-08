import 'package:material_ui/material_ui.dart';

import 'package:tezo/domain/scheduling/rating.dart';
import 'package:tezo/l10n/app_localizations.dart';
import 'package:tezo/ui/motion.dart';
import 'package:tezo/ui/review/classic/classic_study_theme.dart';
import 'package:tezo/ui/review/review_toolbar.dart';
import 'package:tezo/ui/theme/app_tokens.dart';
import 'package:tezo/ui/theme/app_typography.dart';

/// Нижний док классической карточки (B+).
///
/// До ответа — «Показать ответ», после переворота — четыре существующие
/// оценки 2 × 2. Оценки всегда живут в доке, а не в карточке: текст ответа не
/// уходит под панель. Интервалы намеренно не печатаются (ADR-045).
///
/// В низком/альбомном окне док становится одним рядом из четырёх кнопок —
/// иначе от карточки не остаётся читаемой высоты.
class ClassicControlDock extends StatelessWidget {
  /// Создаёт док.
  const ClassicControlDock({
    required this.revealed,
    required this.showRatings,
    required this.enabled,
    required this.onReveal,
    required this.onRating,
    this.revealKey,
    super.key,
  });

  /// Ответ раскрыт (карточка уже может ещё переворачиваться).
  final bool revealed;

  /// Переворот завершён; только теперь показываем оценки.
  final bool showRatings;

  /// Доступны ли действия (нет записи в БД).
  final bool enabled;

  /// Раскрыть ответ.
  final VoidCallback onReveal;

  /// Оценка.
  final ValueChanged<Rating> onRating;

  /// Ключ кнопки «Показать ответ»; `null` — `review-reveal`.
  ///
  /// Аддитивно (REDESIGN-17, Q1): Practice сохраняет свой ключ
  /// `practice-reveal`, Classic не передаёт параметр и остаётся прежним.
  final Key? revealKey;

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final bool compact = ClassicStudyTheme.compact(context);
    final double height = ClassicStudyTheme.dockHeightFor(context);
    return SizedBox(
      key: const ValueKey<String>('review-dock'),
      height: height,
      child: AnimatedSwitcher(
        duration: AppDurations.base,
        switchInCurve: AppMotion.enter,
        switchOutCurve: AppMotion.enter,
        child: revealed && !showRatings
            ? const SizedBox.shrink()
            : revealed
            ? _Ratings(
                key: const ValueKey<String>('review-rating-panel'),
                enabled: enabled,
                compact: compact,
                onRating: onRating,
              )
            : _Reveal(
                key: const ValueKey<String>('review-reveal-panel'),
                label: l10n.reviewAnswerHidden,
                compact: compact,
                onReveal: onReveal,
                buttonKey: revealKey ?? const ValueKey<String>('review-reveal'),
              ),
      ),
    );
  }
}

class _Reveal extends StatelessWidget {
  const _Reveal({
    required this.label,
    required this.compact,
    required this.onReveal,
    required this.buttonKey,
    super.key,
  });

  final String label;
  final bool compact;
  final VoidCallback onReveal;
  final Key buttonKey;

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final double buttonHeight = compact
        ? ClassicStudyTheme.compactDockHeight
        : ClassicStudyTheme.revealHeight;
    final Widget button = SizedBox(
      width: double.infinity,
      height: buttonHeight,
      child: FilledButton(
        key: buttonKey,
        style: FilledButton.styleFrom(
          backgroundColor: ClassicStudyTheme.primary(context),
          foregroundColor: ClassicStudyTheme.onPrimary(context),
          minimumSize: Size(0, buttonHeight),
          padding: EdgeInsets.zero,
          elevation: 0,
          shape: const RoundedRectangleBorder(
            borderRadius: BorderRadius.all(
              Radius.circular(ClassicStudyTheme.controlRadius),
            ),
          ),
          textStyle: AppTypography.studyRatingLabel(context),
        ),
        onPressed: onReveal,
        child: Text(l10n.reviewRevealAction),
      ),
    );
    if (compact) return button;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Text(
          label,
          style: AppTypography.studyDockPrompt(
            context,
            color: ClassicStudyTheme.muted(context),
          ),
        ),
        const Spacer(),
        button,
      ],
    );
  }
}

class _Ratings extends StatelessWidget {
  const _Ratings({
    required this.enabled,
    required this.compact,
    required this.onRating,
    super.key,
  });

  final bool enabled;
  final bool compact;
  final ValueChanged<Rating> onRating;

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    if (compact) {
      return Row(
        key: const ValueKey<String>('review-rating-panel'),
        children: <Widget>[
          for (final Rating rating in Rating.values) ...<Widget>[
            if (rating != Rating.values.first) const SizedBox(width: 8),
            Expanded(
              child: RatingButton(
                rating: rating,
                enabled: enabled,
                height: ClassicStudyTheme.compactRatingHeight,
                fontSize: 14,
                compact: true,
                onPressed: () => onRating(rating),
              ),
            ),
          ],
        ],
      );
    }
    final bool phone =
        MediaQuery.sizeOf(context).width < AppSizes.mobileBreakpoint;
    final double gap = ClassicStudyTheme.dockRowGap(context);
    final double labelSize = phone ? 16 : 18;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        // P3-02 (REDESIGN-30): подсказка переносится по словам. Раньше
        // `maxLines: 1` + `softWrap: false` + `clip` обрезали её на 320 px при
        // 150 % («…вспомнилос»). Высота дока при этом уже учитывает число
        // строк (`ClassicStudyTheme.dockHeightFor`), поэтому кнопки не
        // сдвигаются и не обрезаются.
        Text(
          l10n.reviewRatePrompt,
          style: AppTypography.studyDockPrompt(
            context,
            color: ClassicStudyTheme.muted(context),
          ),
        ),
        const SizedBox(height: 8),
        for (final (int row, List<Rating> ratings) in <List<Rating>>[
          <Rating>[Rating.again, Rating.hard],
          <Rating>[Rating.good, Rating.easy],
        ].indexed) ...<Widget>[
          if (row > 0) SizedBox(height: gap),
          Row(
            children: <Widget>[
              for (final (int index, Rating rating)
                  in ratings.indexed) ...<Widget>[
                if (index > 0) SizedBox(width: gap),
                Expanded(
                  child: RatingButton(
                    rating: rating,
                    enabled: enabled,
                    height: ClassicStudyTheme.ratingHeight,
                    fontSize: labelSize,
                    scale: AppSizes.controlScale(context),
                    onPressed: () => onRating(rating),
                  ),
                ),
              ],
            ],
          ),
        ],
      ],
    );
  }
}
