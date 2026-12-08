import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import 'package:tezo/l10n/app_localizations.dart';
import 'package:tezo/ui/motion.dart';
import 'package:tezo/ui/review/feed/feed_theme.dart';
import 'package:tezo/ui/theme/app_tokens.dart';

/// Вертикальная рейка прогресса цикла C+ (ADR-078, ADR-080 §5.4).
///
/// Рейка — **только индикатор** положения внутри цикла: у неё нет `onSeek`, её
/// нельзя нажать, и она не изображает завершение сессии (после последней
/// карточки цикла начинается следующий цикл). Каждая зона — не меньше 44 px по
/// высоте; для длинных пулов карточки группируются (не больше 12 групп).
/// Рейка вынесена за карточку, поэтому вертикальный жест остаётся у `PageView`.
class FeedProgressRail extends StatelessWidget {
  /// Создаёт рейку.
  const FeedProgressRail({
    required this.total,
    required this.currentIndex,
    super.key,
  });

  /// Размер пула (карточек в цикле).
  final int total;

  /// Текущая позиция внутри цикла (0-based).
  final int currentIndex;

  /// Максимум групп.
  static const int maxGroups = 12;

  @override
  Widget build(BuildContext context) {
    if (total <= 0) return const SizedBox.shrink();
    final AppLocalizations l10n = AppLocalizations.of(context);
    final Color primary = FeedTheme.primary(context);
    final Color mint = FeedTheme.mintFill(context);
    final Color track = FeedTheme.track(context);
    final int position = currentIndex.clamp(0, total - 1);
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        final double height = constraints.maxHeight.isFinite
            ? constraints.maxHeight
            : 480;
        final int byHeight = math.max(
          1,
          (height / FeedTheme.minTouchTarget).floor(),
        );
        final int groups = math.min(total, math.min(maxGroups, byHeight));
        final int groupSize = (total / groups).ceil();
        final int active = (position ~/ groupSize).clamp(0, groups - 1);
        return SizedBox(
          width: FeedTheme.railWidth,
          height: height,
          child: Stack(
            alignment: Alignment.center,
            children: <Widget>[
              Positioned(
                top: 6,
                bottom: 6,
                child: Container(
                  width: 2,
                  decoration: BoxDecoration(
                    color: track,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              Column(
                children: <Widget>[
                  for (int index = 0; index < groups; index++)
                    Expanded(
                      child: _RailZone(
                        key: ValueKey<String>('feed-progress-rail-$index'),
                        label: l10n.feedProgressSemantics(
                          math.min(total, index * groupSize + 1),
                          total,
                        ),
                        active: index == active,
                        color: index == active
                            ? primary
                            : (index < active ? mint : track),
                      ),
                    ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }
}

/// Одна зона рейки: цветная точка без жеста и без роли кнопки.
class _RailZone extends StatelessWidget {
  const _RailZone({
    required this.label,
    required this.active,
    required this.color,
    super.key,
  });

  final String label;
  final bool active;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final Widget dot = AnimatedContainer(
      duration: AppDurations.quick,
      curve: AppMotion.feedback,
      width: active ? 10 : 6,
      height: active ? 10 : 6,
      decoration: BoxDecoration(
        color: color,
        shape: BoxShape.circle,
        boxShadow: active
            ? <BoxShadow>[
                BoxShadow(
                  color: color.withValues(alpha: 0.22),
                  blurRadius: 0,
                  spreadRadius: 4,
                ),
              ]
            : null,
      ),
    );
    return Semantics(
      label: label,
      child: ConstrainedBox(
        constraints: const BoxConstraints(
          minWidth: FeedTheme.minTouchTarget,
          minHeight: FeedTheme.minTouchTarget,
        ),
        child: Center(child: dot),
      ),
    );
  }
}
