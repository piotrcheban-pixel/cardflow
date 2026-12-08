import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import 'package:tezo/l10n/app_localizations.dart';
import 'package:tezo/ui/review/classic/classic_study_theme.dart';
import 'package:tezo/ui/review/completion/session_completion_data.dart';
import 'package:tezo/ui/review/completion/session_completion_theme.dart';
import 'package:tezo/ui/theme/app_tokens.dart';
import 'package:tezo/ui/theme/app_typography.dart';

/// Ожидание следующего шага Learning/Relearning в классической сессии (SM-007).
///
/// Показывается только после завершения основного прохода, когда все повторы
/// имеют будущий `due`. Оформление — та же классическая сцена (поверхность,
/// скругления, палитра), только вместо карточки: объяснение, countdown до
/// ближайшего повтора, раздельные счётчики прогресса и явное действие
/// «Завершить сессию» (расписание ожидающих карточек не меняется).
class ClassicWaitingView extends StatelessWidget {
  /// Создаёт состояние ожидания.
  const ClassicWaitingView({
    required this.mainRated,
    required this.mainTotal,
    required this.repeatSteps,
    required this.pendingCount,
    required this.untilNextDue,
    required this.onFinish,
    super.key,
  });

  /// Сколько карточек основного прохода оценено.
  final int mainRated;

  /// Всего карточек основного прохода.
  final int mainTotal;

  /// Сколько повторов Learning/Relearning уже оценено.
  final int repeatSteps;

  /// Сколько карточек ждут следующего шага.
  final int pendingCount;

  /// Время до ближайшего повтора; не отрицательное.
  final Duration untilNextDue;

  /// Досрочное завершение сессии.
  final VoidCallback onFinish;

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final String countdown = formatSessionDuration(untilNextDue);
    final Color ink = ClassicStudyTheme.ink(context);
    final Color muted = ClassicStudyTheme.muted(context);
    return ColoredBox(
      key: const ValueKey<String>('review-waiting'),
      color: ClassicStudyTheme.canvas(context),
      child: SafeArea(
        top: false,
        child: LayoutBuilder(
          builder: (BuildContext context, BoxConstraints constraints) {
            final double width = ClassicStudyTheme.cardWidth(context);
            return Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(AppSpacing.lg),
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    maxWidth: width,
                    // Карточка ожидания не ниже основной сцены на высоких
                    // окнах, но и не выталкивает кнопку за экран.
                    minHeight: math.min(
                      AppSizes.studyCardMinHeightFor(context),
                      constraints.maxHeight.isFinite
                          ? math.max(0, constraints.maxHeight - AppSpacing.lg)
                          : AppSizes.studyCardMinHeightFor(context),
                    ),
                  ),
                  child: Container(
                    padding: const EdgeInsets.all(AppSpacing.xl),
                    decoration: BoxDecoration(
                      color: ClassicStudyTheme.surface(context),
                      borderRadius: BorderRadius.circular(
                        ClassicStudyTheme.cardRadius,
                      ),
                      boxShadow: ClassicStudyTheme.shadow(context),
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: <Widget>[
                        const SizedBox(height: AppSpacing.sm),
                        Center(
                          child: Container(
                            width: 56,
                            height: 56,
                            decoration: BoxDecoration(
                              color: ClassicStudyTheme.mint(context)
                                  .withValues(alpha: 0.18),
                              shape: BoxShape.circle,
                            ),
                            child: Icon(
                              Icons.hourglass_top,
                              size: 28,
                              color: ClassicStudyTheme.primary(context),
                            ),
                          ),
                        ),
                        const SizedBox(height: AppSpacing.md),
                        Text(
                          l10n.reviewWaitingTitle,
                          textAlign: TextAlign.center,
                          style: SessionCompletionTheme.emptyTitle(context)
                              .copyWith(color: ink),
                        ),
                        const SizedBox(height: AppSpacing.xs),
                        Text(
                          l10n.reviewWaitingMessage(countdown),
                          key: const ValueKey<String>(
                            'review-waiting-countdown',
                          ),
                          textAlign: TextAlign.center,
                          style: SessionCompletionTheme.emptyMessage(context)
                              .copyWith(color: muted),
                        ),
                        const SizedBox(height: AppSpacing.xxs),
                        Text(
                          l10n.reviewWaitingNextHint,
                          textAlign: TextAlign.center,
                          style: AppTypography.caption(context, color: muted),
                        ),
                        const SizedBox(height: AppSpacing.lg),
                        Divider(
                          height: 1,
                          color: ClassicStudyTheme.divider(context),
                        ),
                        const SizedBox(height: AppSpacing.md),
                        _WaitingMetric(
                          key: const ValueKey<String>('review-waiting-main'),
                          label: l10n.reviewWaitingMainProgress(
                            mainRated,
                            mainTotal,
                          ),
                          color: ink,
                        ),
                        const SizedBox(height: AppSpacing.xs),
                        _WaitingMetric(
                          key: const ValueKey<String>('review-waiting-repeats'),
                          label: l10n.reviewWaitingRepeats(repeatSteps),
                          color: ink,
                        ),
                        const SizedBox(height: AppSpacing.xs),
                        _WaitingMetric(
                          key: const ValueKey<String>('review-waiting-pending'),
                          label: l10n.reviewWaitingPending(pendingCount),
                          color: ink,
                        ),
                        const SizedBox(height: AppSpacing.xl),
                        SizedBox(
                          height: AppSizes.buttonHeightLarge,
                          child: FilledButton(
                            key: const ValueKey<String>('review-finish-early'),
                            style: FilledButton.styleFrom(
                              backgroundColor: ClassicStudyTheme.primary(
                                context,
                              ),
                              foregroundColor: ClassicStudyTheme.onPrimary(
                                context,
                              ),
                              minimumSize: const Size(
                                double.infinity,
                                AppSizes.buttonHeightLarge,
                              ),
                              shape: const RoundedRectangleBorder(
                                borderRadius: BorderRadius.all(
                                  Radius.circular(
                                    ClassicStudyTheme.controlRadius,
                                  ),
                                ),
                              ),
                            ),
                            onPressed: onFinish,
                            child: Text(l10n.reviewFinishEarlyAction),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

/// Строка счётчика прогресса на экране ожидания: число уже входит в подпись
/// (ICU-плюрализация), второй раз оно не печатается.
class _WaitingMetric extends StatelessWidget {
  const _WaitingMetric({required this.label, required this.color, super.key});

  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: AlignmentDirectional.centerStart,
      child: Text(
        label,
        style: AppTypography.deckBodyMd(context, color: color),
      ),
    );
  }
}
