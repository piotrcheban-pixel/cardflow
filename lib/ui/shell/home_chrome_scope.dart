import 'package:material_ui/material_ui.dart';

/// Признак того, что заголовок и создание колоды уже нарисованы оболочкой.
///
/// На главной REDESIGN-26 заголовок «Мои колоды» и компактное создание живут в
/// одной верхней панели с меню. Экран не должен рисовать второй заголовок.
/// В standalone-тестах/иных оболочках скоуп отсутствует — тогда экран рисует
/// собственный компактный заголовок.
class HomeChromeScope extends InheritedWidget {
  /// Создаёт скоуп.
  const HomeChromeScope({
    required this.providesHeader,
    required super.child,
    super.key,
  });

  /// Оболочка уже показывает заголовок и создание колоды.
  final bool providesHeader;

  /// Ближайший скоуп, если он есть.
  static HomeChromeScope? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<HomeChromeScope>();

  @override
  bool updateShouldNotify(HomeChromeScope oldWidget) =>
      oldWidget.providesHeader != providesHeader;
}
