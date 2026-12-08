import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import 'package:tezo/ui/motion.dart';
import 'package:tezo/ui/theme/app_tokens.dart';
import 'package:tezo/ui/theme/app_typography.dart';

/// Единый чип фильтра (дизайн-система v3, ADR-045).
///
/// REDESIGN-04: визуал приведён к утверждённому макету главной страницы
/// (Deck First) — высота 34 при зоне 44, тинт `deckPrimaryTint` вместо серой
/// поверхности, бейдж-счётчик на белом, кольцо клавиатурного фокуса. Единственный
/// потребитель в `lib/` — экран «Колоды», поэтому рестайл не затрагивает
/// остальные экраны.
///
/// Зафиксированы: базовая высота 34 у всех чипов и область нажатия
/// ([AppSizes.minTouchTarget]); текст и счётчик — одна строка по центру
/// (счётчик отдельным круглым бейджем, не сдвигает подпись); состояния
/// selected / unselected / hover / pressed / focused / disabled; длинная
/// подпись переносится или обрезается по [maxWidth].
///
/// REDESIGN-27: высота чипа — минимум, а не жёсткие 34: при 130–150 % круг
/// счётчика может вырасти, и чип обязан увеличиться вместе с ним, иначе бейдж
/// сплющится в овал. В обычном масштабе визуальная высота остаётся 34.
class AppFilterChip extends StatefulWidget {
  /// Создаёт чип фильтра.
  const AppFilterChip({
    required this.label,
    required this.selected,
    required this.onPressed,
    this.count,
    this.icon,
    this.enabled = true,
    this.maxWidth,
    super.key,
  });

  /// Подпись фильтра (без счётчика).
  final String label;

  /// Значение счётчика; `null` — бейджа нет.
  final int? count;

  /// Выбран ли фильтр.
  final bool selected;

  /// Обработчик выбора.
  final VoidCallback onPressed;

  /// Иконка слева (необязательно).
  final IconData? icon;

  /// Доступен ли чип.
  final bool enabled;

  /// Максимальная ширина подписи (на узком экране).
  final double? maxWidth;

  /// Визуальная высота чипа (зона нажатия — 44).
  static const double height = 34;

  /// Минимальный диаметр круглого счётчика (REDESIGN-27).
  ///
  /// Бейдж — настоящий круг: диаметр не меньше [countBadgeMinDiameter] и растёт
  /// только если число не помещается (см. `_CountBadge`).
  static const double countBadgeMinDiameter = 24;

  /// Симметричный внутренний отступ числа внутри круга.
  static const double countBadgeInset = 4;

  /// Ключ круглого бейджа-счётчика (геометрические тесты).
  static const Key countBadgeKey = ValueKey<String>('filter-count-badge');

  @override
  State<AppFilterChip> createState() => _AppFilterChipState();
}

class _AppFilterChipState extends State<AppFilterChip> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    final bool enabled = widget.enabled;
    final bool selected = widget.selected;
    final Color background = !enabled
        ? AppColors.deckPrimaryTint(scheme).withValues(alpha: 0.6)
        : selected
        ? AppColors.deckPrimary(scheme)
        : AppColors.deckPrimaryTint(scheme);
    final Color foreground = !enabled
        ? AppColors.deckTextSecondary(scheme).withValues(alpha: 0.6)
        : selected
        ? AppColors.deckOnPrimary(scheme)
        : AppColors.deckTextPrimary(scheme);
    final Color focusRing = AppColors.deckPrimary(scheme);

    final Widget chip = Semantics(
      button: true,
      selected: selected,
      enabled: enabled,
      label: widget.label,
      value: widget.count?.toString(),
      excludeSemantics: true,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: enabled ? widget.onPressed : null,
          focusColor: Colors.transparent,
          splashFactory: InkSparkle.splashFactory,
          borderRadius: BorderRadius.circular(AppRadii.input),
          overlayColor: WidgetStateProperty.resolveWith<Color?>((
            Set<WidgetState> states,
          ) {
            if (states.contains(WidgetState.pressed)) {
              return selected
                  ? AppColors.deckOnPrimary(scheme).withValues(alpha: 0.16)
                  : AppColors.deckPrimaryTintPressed(scheme);
            }
            return null;
          }),
          onFocusChange: (bool value) {
            if (value == _focused) return;
            setState(() => _focused = value);
          },
          child: AnimatedContainer(
            duration: AppMotion.duration(context, AppDurations.quick),
            curve: AppMotion.feedback,
            // Не фиксированная высота: при 130–150 % круг счётчика может
            // потребовать больше 34 px, и чип обязан вырасти, иначе бейдж
            // сплющится в овал. В покое высота остаётся 34.
            constraints: const BoxConstraints(minHeight: AppFilterChip.height),
            padding: EdgeInsets.only(
              left: widget.icon == null ? AppSpacing.sm : AppSpacing.xs + 2,
              right: widget.count == null ? AppSpacing.sm : AppSpacing.xs,
            ),
            decoration: BoxDecoration(
              color: background,
              borderRadius: BorderRadius.circular(AppRadii.input),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.center,
              children: <Widget>[
                if (widget.icon != null) ...<Widget>[
                  Icon(
                    widget.icon,
                    size: AppSizes.iconSmall,
                    color: foreground,
                  ),
                  const SizedBox(width: 6),
                ],
                // Flexible + ellipsis: на узком экране и при крупном шрифте
                // длинная подпись не выдавливает счётчик и не переполняет чип.
                Flexible(
                  fit: FlexFit.loose,
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                      maxWidth: widget.maxWidth ?? double.infinity,
                    ),
                    child: Text(
                      widget.label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTypography.deckChipLabel(
                        context,
                        color: foreground,
                      ),
                    ),
                  ),
                ),
                if (widget.count != null) ...<Widget>[
                  const SizedBox(width: 6),
                  _CountBadge(
                    count: widget.count!,
                    selected: selected,
                    enabled: enabled,
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );

    // Кольцо фокуса живёт в постоянном 2 px бордюре (прозрачном в покое):
    // вёрстка не сдвигается, контраст кольца ≥ 3:1 к поверхности.
    // Вертикальные поля 5 px дают зону нажатия 44 px при визуальной высоте 34.
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(AppRadii.input + 2),
          border: Border.all(
            color: _focused ? focusRing : Colors.transparent,
            width: 2,
          ),
        ),
        child: chip,
      ),
    );
  }
}

/// Счётчик чипа: круглый бейдж, табличные цифры, не переносится и не смещает
/// подпись.
///
/// REDESIGN-27: раньше это был `Container(alignment: center)` внутри `Row`
/// высотой чипа 34. `Align` внутри `Container` при ограниченной по высоте
/// входящей констрейнте растягивался на все 34 px, а ширина оставалась по
/// содержимому (~17,5 px) — получался овал с `borderRadius` 999.
///
/// Теперь диаметр считается по фактической метрике цифр (тот же TextStyle и
/// TextScaler, что и у [Text]): `max(24, размер текста + 2 × 4)`, а сам бейдж —
/// `SizedBox` с равными стороной и `BoxShape.circle`. Круг не зависит от высоты
/// чипа и не деформируется при выборе, смене числа или TextScaler.
class _CountBadge extends StatelessWidget {
  const _CountBadge({
    required this.count,
    required this.selected,
    required this.enabled,
  });

  final int count;
  final bool selected;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    final Color foreground = !enabled
        ? AppColors.deckTextSecondary(scheme).withValues(alpha: 0.6)
        : selected
        ? AppColors.deckPrimary(scheme)
        : AppColors.deckTextSecondary(scheme);

    // Тот же стиль, что реально получит Text: сначала сливаем с
    // DefaultTextStyle, как это делает сам Text, затем меряем этим же стилем.
    final TextStyle style = DefaultTextStyle.of(context).style.merge(
      AppTypography.deckBadgeLabel(
        context,
        color: foreground,
      ).copyWith(fontFeatures: AppTypography.tabularFigures, height: 1.1),
    );
    final TextScaler textScaler = MediaQuery.textScalerOf(context);
    final String number = count.toString();

    final TextPainter painter = TextPainter(
      text: TextSpan(text: number, style: style),
      textScaler: textScaler,
      textDirection: Directionality.of(context),
      locale: Localizations.maybeLocaleOf(context),
      maxLines: 1,
    )..layout();
    final double content = math.max(painter.width, painter.height);
    painter.dispose();

    // Одинаковые width и height всегда: диаметр — одна и та же величина.
    final double diameter = math
        .max(
          AppFilterChip.countBadgeMinDiameter,
          content + 2 * AppFilterChip.countBadgeInset,
        )
        .ceilToDouble();

    return SizedBox.square(
      key: AppFilterChip.countBadgeKey,
      dimension: diameter,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: AppColors.deckSurface(scheme),
          shape: BoxShape.circle,
        ),
        child: Center(
          child: Text(
            number,
            maxLines: 1,
            softWrap: false,
            textAlign: TextAlign.center,
            textScaler: textScaler,
            style: style,
          ),
        ),
      ),
    );
  }
}
