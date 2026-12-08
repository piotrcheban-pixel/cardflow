import 'package:material_ui/material_ui.dart';

import 'package:tezo/l10n/app_localizations.dart';
import 'package:tezo/ui/components/app_surfaces.dart';
import 'package:tezo/ui/review/classic/classic_study_theme.dart';

/// Прогресс классической сессии.
///
/// Для небольших сессий (≤ 12 карточек) — сегменты, где заполнение совпадает с
/// текущей позицией. Для длинных — непрерывная полоса: 30 сегментов на 390 px
/// были бы неразличимы. Это одна и та же семантика «1 / N», не «оценено / N».
class ClassicProgressIndicator extends StatelessWidget {
  /// Создаёт индикатор.
  const ClassicProgressIndicator({
    required this.current,
    required this.total,
    super.key,
  });

  /// Текущая карточка, 1-based.
  final int current;

  /// Всего карточек.
  final int total;

  /// Максимум сегментов; дальше — непрерывная полоса.
  static const int maxSegments = 12;

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    if (total <= 0) return const SizedBox.shrink();
    final int safeCurrent = current.clamp(1, total);
    final String semantics = l10n.reviewCardCounter(safeCurrent, total);
    if (total > maxSegments) {
      return Semantics(
        key: const ValueKey<String>('review-progress'),
        label: semantics,
        child: AppProgressBar(
          value: safeCurrent / total,
          height: 4,
          color: ClassicStudyTheme.mint(context),
          trackColor: ClassicStudyTheme.track(context),
          semanticsLabel: semantics,
        ),
      );
    }
    return Semantics(
      key: const ValueKey<String>('review-progress'),
      label: semantics,
      child: Row(
        key: const ValueKey<String>('review-progress-segments'),
        children: <Widget>[
          for (int index = 0; index < total; index++) ...<Widget>[
            if (index > 0) const SizedBox(width: 4),
            Expanded(
              child: Container(
                height: 4,
                decoration: BoxDecoration(
                  color: index < safeCurrent
                      ? ClassicStudyTheme.mint(context)
                      : ClassicStudyTheme.track(context),
                  borderRadius: BorderRadius.circular(99),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
