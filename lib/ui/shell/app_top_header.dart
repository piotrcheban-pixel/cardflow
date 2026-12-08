import 'package:material_ui/material_ui.dart';

import 'package:tezo/l10n/app_localizations.dart';
import 'package:tezo/ui/theme/app_tokens.dart';

/// Верхняя панель приложения (ADR-038): глобальные действия.
///
/// REDESIGN-26: на главной панель совмещает меню, заголовок «Мои колоды» и
/// компактное создание колоды — отдельной страничной шапки с отступом 24 px
/// больше нет. Остальные экраны используют прежний вариант без заголовка:
/// параметры [title]/[trailing] необязательны и не меняют их вид.
class AppTopHeader extends StatelessWidget {
  /// Создаёт панель.
  const AppTopHeader({
    this.onOpenNav,
    this.showBorder = true,
    this.backgroundColor,
    this.title,
    this.titleStyle,
    this.trailing,
    this.height,
    super.key,
  });

  /// Открыть навигацию на узком экране; `null` — панель постоянная.
  final VoidCallback? onOpenNav;

  /// Рисовать ли нижнюю рамку (REDESIGN-04, Q4).
  final bool showBorder;

  /// Фон панели; `null` — поверхность темы.
  final Color? backgroundColor;

  /// Заголовок раздела; `null` — прежняя пустая панель.
  final String? title;

  /// Стиль заголовка; `null` — `titleLarge` темы.
  final TextStyle? titleStyle;

  /// Действие справа (например, «Новая колода»).
  final Widget? trailing;

  /// Минимальная высота; `null` — прежняя адаптивная высота панели.
  ///
  /// При наличии [title] это именно минимум: при системном кегле 130–150 %
  /// заголовок может занять две строки, и панель растёт, а не обрезает текст.
  final double? height;

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final ColorScheme scheme = Theme.of(context).colorScheme;
    final double baseHeight = height ?? AppSizes.headerHeightFor(context);
    final bool hasTitle = title != null;
    final double horizontal = onOpenNav == null ? AppSpacing.lg : AppSpacing.sm;

    final Widget content = Row(
      children: <Widget>[
        if (onOpenNav != null)
          IconButton(
            tooltip: l10n.shellOpenNavTooltip,
            icon: const Icon(Icons.menu, size: AppSizes.navIcon),
            onPressed: onOpenNav,
          ),
        if (hasTitle) ...<Widget>[
          if (onOpenNav != null) const SizedBox(width: AppSpacing.xxs),
          Expanded(
            child: Text(
              title!,
              maxLines: null,
              softWrap: true,
              overflow: TextOverflow.visible,
              style:
                  titleStyle ??
                  Theme.of(context).textTheme.titleLarge
                      ?.copyWith(color: scheme.onSurface),
            ),
          ),
        ],
        ?trailing,
      ],
    );

    return Container(
      height: hasTitle ? null : baseHeight,
      constraints: hasTitle
          ? BoxConstraints(minHeight: baseHeight)
          : const BoxConstraints(),
      padding: EdgeInsets.symmetric(
        horizontal: horizontal,
        vertical: hasTitle ? AppSpacing.xxs : 0,
      ),
      decoration: BoxDecoration(
        color: backgroundColor ?? scheme.surfaceContainerLowest,
        border: showBorder
            ? Border(
                bottom: BorderSide(
                  color: scheme.outlineVariant,
                  width: AppSizes.borderWidth,
                ),
              )
            : null,
      ),
      child: content,
    );
  }
}
