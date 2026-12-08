/// Нижний док действий Study-режима (REDESIGN-17, SH-06).
///
/// Одно или два действия прижаты внизу колонки сцены. При системном кегле
/// 130–150 % или ширине окна < 420 px действия встают в колонку — подписи не
/// ломаются посередине слова, высота кнопок не расходится.
library;

import 'package:material_ui/material_ui.dart';

import 'package:tezo/ui/review/study_frame/study_frame_metrics.dart';

/// Док действий Study: `primary` — главное, `secondary` — дополнительное.
class StudyActionDock extends StatelessWidget {
  /// Создаёт док.
  const StudyActionDock({this.primary, this.secondary, super.key});

  /// Главное действие (например, «Далее»).
  final Widget? primary;

  /// Дополнительное действие (например, «Показать ответ»).
  final Widget? secondary;

  @override
  Widget build(BuildContext context) {
    final Widget? main = primary;
    final Widget? extra = secondary;
    if (main == null && extra == null) return const SizedBox.shrink();
    final bool stacked = StudyFrameMetrics.stacksActionsIn(context);
    final double width = StudyFrameMetrics.contentWidth(context);

    Widget slot(Widget action) => ConstrainedBox(
      constraints: const BoxConstraints(
        minHeight: StudyFrameMetrics.buttonHeight,
      ),
      child: SizedBox(width: double.infinity, child: action),
    );

    final List<Widget> actions = <Widget>[];
    if (main != null && extra != null && !stacked) {
      actions.add(
        IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Expanded(child: slot(extra)),
              const SizedBox(width: StudyFrameMetrics.actionGap),
              Expanded(child: slot(main)),
            ],
          ),
        ),
      );
    } else {
      if (main != null) actions.add(slot(main));
      if (extra != null) {
        if (actions.isNotEmpty) {
          actions.add(const SizedBox(height: StudyFrameMetrics.actionGap));
        }
        actions.add(slot(extra));
      }
    }

    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.only(
          top: StudyFrameMetrics.dockTopPadding,
          bottom: StudyFrameMetrics.dockBottomPadding,
        ),
        child: Center(
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: width),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: actions,
            ),
          ),
        ),
      ),
    );
  }
}
