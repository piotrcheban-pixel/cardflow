import 'package:material_ui/material_ui.dart';

import 'package:tezo/ui/theme/app_tokens.dart';
import 'package:tezo/ui/theme/app_typography.dart';

/// Каркас страницы: шапка с заголовком и действиями + прокручиваемый контент
/// одной колонкой с адаптивной шириной ([AppSizes.pageWidth]).
///
/// Все основные экраны (колоды, колода, статистика, настройки, генерация,
/// конструктор) собираются из этих виджетов, поэтому отступы, ширина контента
/// и ритм вертикальных интервалов совпадают.
class AppPageScaffold extends StatelessWidget {
  /// Создаёт каркас страницы.
  const AppPageScaffold({
    required this.header,
    required this.slivers,
    this.maxWidth,
    this.bottomPadding = AppSpacing.xxl,
    this.horizontalPadding,
    this.headerPadding,
    super.key,
  });

  /// Шапка страницы (обычно [AppPageHeader]).
  final Widget header;

  /// Прокручиваемое содержимое страницы.
  final List<Widget> slivers;

  /// Максимальная ширина контента; `null` — адаптивная [AppSizes.pageWidth].
  final double? maxWidth;

  /// Нижний отступ списка.
  final double bottomPadding;

  /// Горизонтальные поля страницы; `null` — адаптивные 16/24.
  ///
  /// Главная страница «Мои колоды» передаёт 20 (margin.page макета), не меняя
  /// поведение остальных экранов (REDESIGN-04).
  final double? horizontalPadding;

  /// Поля шапки; `null` — прежние `24/16` сверху и снизу.
  ///
  /// REDESIGN-26: на главной заголовок уже в верхней панели оболочки, поэтому
  /// шапка страницы нулевая и контент начинается сразу под ней.
  final EdgeInsetsGeometry? headerPadding;

  @override
  Widget build(BuildContext context) {
    final double width = maxWidth ?? AppSizes.pageWidth(context);
    final double horizontal = horizontalPadding ?? _horizontalPadding(context);
    return CustomScrollView(
      slivers: <Widget>[
        SliverToBoxAdapter(
          child: AppContentWidth(
            maxWidth: width,
            padding:
                headerPadding ??
                EdgeInsets.fromLTRB(
                  horizontal,
                  AppSpacing.xl,
                  horizontal,
                  AppSpacing.md,
                ),
            child: header,
          ),
        ),
        SliverList(
          delegate: SliverChildListDelegate(<Widget>[
            // Находка D19: контент ограничен шириной макета и на широких
            // экранах, а не растянут на всю ширину окна (строки по 1200+ px).
            for (final Widget sliver in slivers)
              AppContentWidth(
                maxWidth: width,
                padding: EdgeInsets.fromLTRB(
                  horizontal,
                  0,
                  horizontal,
                  AppSpacing.md,
                ),
                child: sliver,
              ),
            SizedBox(height: bottomPadding - AppSpacing.md),
          ]),
        ),
      ],
    );
  }

  static double _horizontalPadding(BuildContext context) =>
      MediaQuery.sizeOf(context).width >= AppSizes.sidebarBreakpoint
      ? AppSpacing.xl
      : AppSpacing.md;
}

/// Центрирует контент и ограничивает его ширину макета.
class AppContentWidth extends StatelessWidget {
  /// Создаёт ограничитель ширины.
  const AppContentWidth({
    required this.child,
    this.maxWidth,
    this.padding = const EdgeInsets.symmetric(horizontal: AppSpacing.md),
    super.key,
  });

  /// Содержимое.
  final Widget child;

  /// Максимальная ширина; `null` — адаптивная [AppSizes.pageWidth].
  final double? maxWidth;

  /// Внутренние отступы.
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: maxWidth ?? AppSizes.pageWidth(context),
        ),
        child: Padding(padding: padding, child: child),
      ),
    );
  }
}

/// Шапка страницы: надзаголовок (breadcrumb/категория), название, пояснение и
/// действия. На узком экране действия переносятся под текст и прижимаются
/// к левому краю, чтобы не появлялось горизонтального скролла.
class AppPageHeader extends StatelessWidget {
  /// Создаёт шапку.
  const AppPageHeader({
    required this.title,
    this.breadcrumb,
    this.overline,
    this.subtitle,
    this.actions = const <Widget>[],
    this.titleTrailing,
    this.wrapTitle = false,
    super.key,
  });

  /// Заголовок страницы (`display-mobile` 28/34 на телефоне, 32 px на ПК).
  final String title;

  /// Надзаголовок-«хлебные крошки» (например, «Рабочее пространство / Колоды»).
  final String? breadcrumb;

  /// Акцентный надзаголовок (иконка + текст в primary).
  final Widget? overline;

  /// Пояснение под заголовком.
  final Widget? subtitle;

  /// Кнопки/меню справа от заголовка.
  final List<Widget> actions;

  /// Элемент рядом с заголовком (например, чип версии).
  final Widget? titleTrailing;

  /// Заголовок переносится по словам без ellipsis (P3-03, REDESIGN-30).
  ///
  /// По умолчанию `false`: H1 остаётся двухстрочным с ellipsis, как на
  /// остальных страницах. Экраны, где H1 — навигационный ориентир и не должен
  /// терять смысл на 320 px при 150 %, передают `true`.
  final bool wrapTitle;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    // Ниже 900 px действия уходят под заголовок: иначе три кнопки отнимают у
    // названия половину ширины, и заголовок переносится на две строки
    // (находка D16: на 800×600 контент уезжал под сгиб).
    final bool wide = MediaQuery.sizeOf(context).width >= 900;
    final Widget titleBlock = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        if (breadcrumb != null || overline != null) ...<Widget>[
          DefaultTextStyle.merge(
            style: AppTypography.overline(context),
            child: breadcrumb != null
                ? Text(breadcrumb!)
                : overline ?? const SizedBox.shrink(),
          ),
          const SizedBox(height: AppSpacing.xs),
        ],
        Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: <Widget>[
            Flexible(
              child: Text(
                title,
                // P3-03 (REDESIGN-30): H1 не обрезается ellipsis, если экран
                // объявил перенос. Остальные страницы сохраняют прежний
                // двухстрочный заголовок с ellipsis.
                maxLines: wrapTitle ? null : 2,
                overflow: wrapTitle ? null : TextOverflow.ellipsis,
                // F10: заголовок страницы — из адаптивной шкалы темы и всегда
                // крупнее KPI (displayLarge 38 против displayMedium 30).
                style:
                    (wide
                            ? theme.textTheme.displayLarge
                            : theme.textTheme.displayMedium)
                        ?.copyWith(height: 1.14, letterSpacing: -0.9),
              ),
            ),
            if (titleTrailing != null) ...<Widget>[
              const SizedBox(width: AppSpacing.sm),
              titleTrailing!,
            ],
          ],
        ),
        if (subtitle != null) ...<Widget>[
          const SizedBox(height: AppSpacing.xs),
          DefaultTextStyle.merge(
            style: theme.textTheme.bodyLarge?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
            child: subtitle!,
          ),
        ],
      ],
    );

    if (actions.isEmpty) return titleBlock;
    if (!wide) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          titleBlock,
          const SizedBox(height: AppSpacing.md),
          Wrap(
            spacing: AppSpacing.xs,
            runSpacing: AppSpacing.xs,
            children: actions,
          ),
        ],
      );
    }
    return Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: <Widget>[
        Expanded(child: titleBlock),
        const SizedBox(width: AppSpacing.md),
        Wrap(
          spacing: AppSpacing.xs,
          runSpacing: AppSpacing.xs,
          alignment: WrapAlignment.end,
          children: actions,
        ),
      ],
    );
  }
}
