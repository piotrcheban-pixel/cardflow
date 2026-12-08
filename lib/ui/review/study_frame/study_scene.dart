/// Сцена Study-режимов: тёплый canvas, колонка Classic, верхняя привязка.
///
/// REDESIGN-17 (CF-17, SH-03): раньше вопрос «висел» в середине экрана
/// (330–380 px пустоты сверху). Сцена не центрирует содержимое по вертикали:
/// оно начинается под шапкой (12–20 px) и прокручивается при нехватке высоты.
/// Нижний слот (`dock`) забирает свою высоту из колонки, поэтому карточка и
/// док никогда не перекрываются.
library;

import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import 'package:tezo/ui/review/classic/classic_study_theme.dart';
import 'package:tezo/ui/review/study_frame/study_frame_metrics.dart';

/// Сцена Study-режима.
class StudyScene extends StatelessWidget {
  /// Создаёт сцену.
  const StudyScene({
    required this.child,
    this.dock,
    this.notice,
    this.scrollable = true,
    this.scrollController,
    this.padding,
    super.key,
  });

  /// Содержимое режима (вопрос, варианты, обратная связь).
  final Widget child;

  /// Нижний док действий; `null` — дока нет (до выбора ответа).
  final Widget? dock;

  /// Сообщение сессии над доком (REDESIGN-21, AUD-18-01).
  ///
  /// Живёт в потоке колонки: док забирает свою высоту, notice — свою, поэтому
  /// сообщение не перекрывает кнопки и карточку. `null` — сообщения нет.
  final Widget? notice;

  /// Прокручивать ли содержимое; `false` — режим сам управляет прокруткой.
  final bool scrollable;

  /// Контроллер прокрутки (клавиатура/скролл экрана).
  final ScrollController? scrollController;

  /// Переопределение отступов содержимого.
  final EdgeInsetsGeometry? padding;

  @override
  Widget build(BuildContext context) {
    final double columnWidth = StudyFrameMetrics.contentWidth(context);
    final EdgeInsetsGeometry resolvedPadding =
        padding ??
        EdgeInsets.only(
          top: StudyFrameMetrics.topGapFor(context),
          bottom: StudyFrameMetrics.bottomGap,
        );
    final Widget content = LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        final double width = constraints.maxWidth.isFinite
            ? math.min(columnWidth, constraints.maxWidth)
            : columnWidth;
        return SizedBox(width: width, child: child);
      },
    );
    final Widget canvasChild = scrollable
        ? SingleChildScrollView(
            key: const ValueKey<String>('study-scene-scroll'),
            controller: scrollController,
            padding: resolvedPadding,
            child: Align(
              alignment: AlignmentDirectional.topCenter,
              child: content,
            ),
          )
        : Padding(
            padding: resolvedPadding,
            child: Align(
              alignment: AlignmentDirectional.topCenter,
              child: content,
            ),
          );
    final Widget? bottom = dock;
    final Widget? message = notice;
    return ColoredBox(
      key: const ValueKey<String>('study-scene'),
      color: ClassicStudyTheme.canvas(context),
      child: SafeArea(
        top: false,
        child: LayoutBuilder(
          builder: (BuildContext context, BoxConstraints constraints) {
            // AUD-18-01: notice — отдельный элемент колонки над доком, а не
            // overlay. Кнопки дока не перекрываются, высота забирается у
            // прокручиваемого содержимого. Потолок 40 % высоты сцены — чтобы
            // длинное сообщение + док не вытеснили контент и не дали
            // RenderFlex overflow при открытой клавиатуре.
            final double noticeLimit = constraints.maxHeight.isFinite
                ? math.max(0, constraints.maxHeight * 0.4)
                : double.infinity;
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Expanded(child: canvasChild),
                if (message != null)
                  ConstrainedBox(
                    key: const ValueKey<String>('study-scene-notice-slot'),
                    constraints: BoxConstraints(maxHeight: noticeLimit),
                    child: message,
                  ),
                ?bottom,
              ],
            );
          },
        ),
      ),
    );
  }
}
