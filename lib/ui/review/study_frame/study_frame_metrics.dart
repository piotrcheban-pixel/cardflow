/// Геометрия общего каркаса Study (REDESIGN-17, Wave 3).
///
/// Один источник ширины колонки, верхней привязки и порогов адаптива. Значения
/// не образуют новую палитру и не дублируют Classic: ширина = ширина сцены
/// Classic (350 на телефоне, до 880 на десктопе), отступы — шкала `AppSpacing`.
library;

import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import 'package:tezo/ui/theme/app_tokens.dart';

/// Метрики Study-сцены и дока действий.
abstract final class StudyFrameMetrics {
  /// Поле страницы по бокам (как у карточки Classic).
  static const double pagePadding = 20;

  /// Верхний отступ содержимого под шапкой (верхняя привязка, не центрирование).
  static const double topGap = 16;

  /// Верхний отступ при системном кегле 130–150 %, чтобы текст не упирался
  /// в шапку на низких окнах.
  static const double compactTopGap = 12;

  /// Нижний отступ содержимого над доком.
  static const double bottomGap = 20;

  /// Максимальная ширина колонки Study (ширина сцены Classic).
  static const double maxContentWidth = 880;

  /// Минимальная высота действия в доке.
  static const double buttonHeight = 52;

  /// Минимальная высота строки варианта ответа.
  static const double optionMinHeight = 52;

  /// Расстояние между действиями дока.
  static const double actionGap = 8;

  /// Верхний отступ дока над кнопками.
  static const double dockTopPadding = 8;

  /// Нижний отступ дока под кнопками.
  static const double dockBottomPadding = 12;

  /// Отступ дока от сцены.
  static const double dockGap = 8;

  /// Зазор между вопросом и вариантами.
  static const double questionGap = 16;

  /// Половина зазора между строками вариантов (12 px между строками).
  static const double optionGap = 6;

  /// Панель обратной связи: внутренние отступы.
  static const double feedbackPadding = 14;

  /// Панель обратной связи: скругление (как у полей ввода).
  static const double feedbackRadius = AppRadii.input;

  /// Зазор между вариантами и панелью обратной связи.
  static const double feedbackGap = 16;

  /// Порог системного масштаба, после которого действия встают в колонку.
  static const double stackTextScale = 1.3;

  /// Порог ширины окна, после которого действия стоят в ряд.
  static const double stackWidth = 420;

  /// Ширина колонки Study для окна [windowWidth].
  ///
  /// Повторяет ширину сцены Classic: телефон — окно минус 40, десктоп —
  /// [`AppSizes.studyCardWidth`], но не шире [maxContentWidth].
  static double contentWidthFor(double windowWidth) {
    if (!windowWidth.isFinite || windowWidth <= 0) return maxContentWidth;
    if (windowWidth < AppSizes.mobileBreakpoint) {
      return math.max(
        0,
        math.min(windowWidth - pagePadding * 2, maxContentWidth),
      );
    }
    final double classic = math.min(
      AppSizes.studyCardWidth(windowWidth),
      maxContentWidth,
    );
    return math.max(0, classic);
  }

  /// Ширина колонки Study для текущего окна.
  static double contentWidth(BuildContext context) =>
      contentWidthFor(MediaQuery.sizeOf(context).width);

  /// Верхний отступ содержимого с учётом системного масштаба текста.
  static double topGapFor(BuildContext context) =>
      MediaQuery.textScalerOf(context).scale(1) >= stackTextScale
      ? compactTopGap
      : topGap;

  /// Действия дока — в колонку: 130 % системного кегля или окно уже 420 px.
  static bool stacksActions({
    required double textScale,
    required double width,
  }) => textScale >= stackTextScale || width < stackWidth;

  /// Действия дока — в колонку для текущего окна.
  static bool stacksActionsIn(BuildContext context) => stacksActions(
    textScale: MediaQuery.textScalerOf(context).scale(1),
    width: MediaQuery.sizeOf(context).width,
  );
}
