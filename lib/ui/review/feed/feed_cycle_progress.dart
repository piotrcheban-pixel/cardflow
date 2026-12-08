import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import 'package:tezo/l10n/app_localizations.dart';

import 'package:tezo/ui/motion.dart';
import 'package:tezo/ui/review/feed/feed_theme.dart';
import 'package:tezo/ui/theme/app_tokens.dart';

/// Тонкий индикатор позиции внутри цикла (ADR-087).
///
/// Заменил вертикальную рейку справа: она выглядела как «непонятная полоса».
/// Тонкая полоса живёт под шапкой, не занимает место справа и не перекрывает
/// карточку. Сегменты — только индикатор: без жеста и без кнопок.
class FeedCycleProgress extends StatelessWidget {
  /// Создаёт индикатор.
  const FeedCycleProgress({
    required this.total,
    required this.currentIndex,
    super.key,
  });

  /// Размер пула (карточек в цикле).
  final int total;

  /// Текущая позиция (0-based).
  final int currentIndex;

  /// Сколько сегментов рисовать до группировки.
  static const int maxSegments = 24;

  @override
  Widget build(BuildContext context) {
    if (total <= 0) return const SizedBox.shrink();
    final int segments = math.min(total, maxSegments);
    final int groupSize = (total / segments).ceil();
    final int active = (currentIndex ~/ groupSize).clamp(0, segments - 1);
    final Color primary = FeedTheme.primary(context);
    final Color track = FeedTheme.track(context);
    return Semantics(
      label: AppLocalizations.of(context)
          .feedProgressSemantics((currentIndex + 1).clamp(1, total), total),
      excludeSemantics: true,
      child: SizedBox(
        key: const ValueKey<String>('feed-cycle-progress'),
        height: 4,
        child: Row(
          children: <Widget>[
            for (var index = 0; index < segments; index++)
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 1),
                  child: AnimatedContainer(
                    duration: AppMotion.duration(context, AppDurations.quick),
                    curve: AppMotion.feedback,
                    height: index == active ? 4 : 2,
                    decoration: BoxDecoration(
                      color: index <= active ? primary : track,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
