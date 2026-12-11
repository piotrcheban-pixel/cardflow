import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import 'package:tezo/ui/theme/app_tokens.dart';
import 'package:tezo/ui/theme/app_typography.dart';

/// Токены и геометрия режима «Лента» C+ / Visual Feed (ADR-078).
///
/// Палитра — семантический фасад над Friendly Premium токенами
/// ([AppColors.deck*]); глобальные токены не меняются. Типографика —
/// Manrope для вопроса/ответа/цифр, Inter для подписей и тела.
abstract final class FeedTheme {
  /// Высота шапки C+.
  static const double headerHeight = 56;

  /// Ширина зоны вертикальной рейки (цель 44 px).
  static const double railWidth = 44;

  /// Радиус карточки C+.
  static const double cardRadius = 28;

  /// Внутренние поля карточки C+.
  static const double cardPadding = 24;

  /// Вертикальный отступ сцены от края доступной области.
  static const double stageInset = 8;

  /// Длительность переворота (ориентир Q5).
  static const Duration flipDuration = Duration(milliseconds: 220);

  /// Минимальная цель нажатия.
  static const double minTouchTarget = 44;

  /// Резерв под полосу прокрутки текста в карточке.
  ///
  /// Резервируется **всегда** (и для короткого текста): ширина колонки текста
  /// постоянна, поэтому появление/исчезновение ползунка не сдвигает строки.
  static const double textScrollGutter = 10;

  /// Максимальная высота градиента обрезки текста.
  static const double textFadeMaxHeight = 48;

  /// Ширина карточки для окна [windowWidth].
  static double cardWidthFor(double windowWidth) {
    if (windowWidth <= 0 || !windowWidth.isFinite) return 320;
    final double side = windowWidth < 370 ? 12 : 14;
    // Симметричные поля: карточка строго по центру экрана.
    if (windowWidth < AppSizes.mobileBreakpoint) {
      return math.max(0, windowWidth - 2 * side);
    }
    // На широком окне карточка ограничена 920 px и центрируется; рейка
    // прогресса переехала в шапку, поэтому резервировать право не нужно.
    final double maxWithMargins = math.max(320, windowWidth - 2 * side);
    return math.min(
      math.min(AppSizes.studyCardWidth(windowWidth), 920),
      maxWithMargins,
    );
  }

  /// Левое поле карточки на телефоне.
  static double cardLeftFor(double windowWidth) => windowWidth < 370 ? 12 : 14;

  /// Правое поле карточки: симметрично левому, карточка строго по центру.
  static double cardRightFor(double windowWidth) => cardLeftFor(windowWidth);

  /// Ширина навигационной рейки «предыдущая/следующая».
  static const double navRailWidth = 48;

  /// Правый отступ навигационной рейки; `null` — места справа нет.
  ///
  /// GH-01: при 1000–1159 px жёлоб (52 px) уже рейки прогресса (44) и
  /// навигации (48) вместе — они перекрывали друг друга. Навигация
  /// показывается только там, где справа реально есть место.
  static double? navRailRightFor(double windowWidth) {
    if (!windowWidth.isFinite || windowWidth < 1200) return null;
    final double cardWidth = cardWidthFor(windowWidth);
    final double gutter = math.max(0, (windowWidth - cardWidth) / 2);
    final double right = gutter - railWidth - navRailWidth - 16;
    return right >= 8 ? right : null;
  }

  /// Правый отступ вертикальной рейки.
  ///
  /// На телефоне рейка живёт в правом поле карточки; на широком экране —
  /// сразу за карточкой, чтобы не отрываться от сцены.
  static double railRightFor(double windowWidth) {
    if (windowWidth < AppSizes.mobileBreakpoint) return 8;
    final double cardWidth = cardWidthFor(windowWidth);
    final double gutter = math.max(0, (windowWidth - cardWidth) / 2);
    // GH-01: рейка 44 px + зазор 8 px целиком справа от карточки. Прежний
    // сдвиг `gutter - 30` заводил точки рейки внутрь карточки при width ≥ 600.
    return math.max(8, gutter - railWidth - 8);
  }

  /// Фон сцены.
  static Color canvas(BuildContext context) =>
      AppColors.deckCanvas(Theme.of(context).colorScheme);

  /// Белая поверхность вопроса.
  static Color surface(BuildContext context) =>
      AppColors.deckSurface(Theme.of(context).colorScheme);

  /// Мятная поверхность ответа.
  static Color answerSurface(BuildContext context) =>
      AppColors.deckMintSurface(Theme.of(context).colorScheme);

  /// Основной акцент.
  static Color primary(BuildContext context) =>
      AppColors.deckPrimary(Theme.of(context).colorScheme);

  /// Текст на акценте.
  static Color onPrimary(BuildContext context) =>
      AppColors.deckOnPrimary(Theme.of(context).colorScheme);

  /// Основной текст.
  static Color ink(BuildContext context) =>
      AppColors.deckTextPrimary(Theme.of(context).colorScheme);

  /// Вторичный текст.
  static Color muted(BuildContext context) =>
      AppColors.deckTextSecondary(Theme.of(context).colorScheme);

  /// Мятный текст/иконки.
  static Color mintText(BuildContext context) =>
      AppColors.deckMintText(Theme.of(context).colorScheme);

  /// Мятная заливка (кнопка ответа/полоса).
  static Color mintFill(BuildContext context) =>
      AppColors.deckMintFill(Theme.of(context).colorScheme);

  /// Трек/разделитель.
  static Color track(BuildContext context) =>
      AppColors.deckTrack(Theme.of(context).colorScheme);

  /// Тонкий разделитель.
  static Color divider(BuildContext context) =>
      AppColors.deckCardDivider(Theme.of(context).colorScheme);

  /// Мягкая тень карточки. Рисуется на внешней оболочке (Q5).
  static List<BoxShadow> shadow(BuildContext context) =>
      AppShadows.card(Theme.of(context).brightness);

  /// Водяной знак/индекс — очень светлый тон.
  static Color decor(BuildContext context) =>
      AppColors.deckTrack(Theme.of(context).colorScheme);

  /// Системный масштаб текста (без клампа — Q3).
  static double textScale(BuildContext context) =>
      MediaQuery.textScalerOf(context).scale(1);

  /// Можно ли показывать декоративный индекс.
  ///
  /// Q3: на 360 px с кеглем 130–150 % и на любом экране при 130 %+ декор
  /// убирается, чтобы не конкурировать с текстом.
  static bool showsIndex(BuildContext context) =>
      MediaQuery.sizeOf(context).width >= 360 && textScale(context) <= 1.15;

  /// Можно ли показывать водяной «?».
  static bool showsWatermark(BuildContext context) =>
      MediaQuery.sizeOf(context).width >= 390 && textScale(context) <= 1.15;

  /// Кегль вопроса: 32/36/38 в зависимости от ширины.
  static double questionSize(BuildContext context) {
    final double width = MediaQuery.sizeOf(context).width;
    if (width < 370) return 32;
    if (width >= 420) return 38;
    return 36;
  }

  /// Кегль ответа.
  static double answerSize(BuildContext context) {
    final double width = MediaQuery.sizeOf(context).width;
    if (width < 370) return 24;
    if (width >= 420) return 28;
    return 26;
  }

  /// Вертикальный хром панели текста в медиа-раскладке.
  ///
  /// Считается из фактических элементов панели (поля 18 + 16, строка метки
  /// 44, зазор и футер 54) плюс запас на системный масштаб текста. Прежний
  /// резерв «185 px» не учитывал 44 px кнопки «Читать целиком» и хром 112 px,
  /// поэтому обещание «при 150 % слот не съедает текст» не выполнялось.
  static double mediaPanelChrome(BuildContext context, {required bool dense}) {
    final double scale = textScale(context);
    final double padding = 18 + 16;
    final double header = minTouchTarget;
    final double gap = dense ? 4 : 10;
    final double footer = dense ? 0 : 54;
    final double scaleReserve = math.max(0, scale - 1) * 24;
    return padding + header + gap + footer + scaleReserve;
  }

  /// Геометрия медиа-раскладки: фото сверху, панель текста снизу.
  ///
  /// Инварианты (GH-01):
  /// 1. `imageHeight + panelHeight == height` — наложение невозможно.
  /// 2. Тексту вопроса/ответа отведено не меньше трёх строк текущего кегля
  ///    (если высота карточки это позволяет).
  /// 3. При коротком тексте фото остаётся крупным (до 66 % вопроса).
  static FeedMediaGeometry mediaGeometry(
    BuildContext context, {
    required double height,
    required double width,
    required String text,
    required bool isAnswer,
  }) {
    final double safeHeight = height.isFinite && height > 0 ? height : 640;
    // Ширина колонки текста — с учётом постоянного резерва под полосу
    // прокрутки (`FeedTextBlock`): измерение и фактическая вёрстка должны
    // совпадать, иначе оценка «сколько строк помещается» завышается.
    final double textWidth = math.max(
      80,
      width - cardPadding * 2 - textScrollGutter,
    );
    final double scale = textScale(context);
    final TextStyle style = isAnswer
        ? imageAnswer(context)
        : imageQuestion(context);
    final double lineHeight =
        (style.fontSize ?? 20) * (style.height ?? 1.4) * scale;
    final double measured = _measureTextHeight(text, style, textWidth, scale);
    // Короткая карточка: футер и подсказка скрываются, но текст остаётся.
    final bool dense = safeHeight < 420;
    final double chrome = mediaPanelChrome(context, dense: dense);
    final double targetText = math.max(
      lineHeight * 3,
      math.min(measured, safeHeight * 0.42),
    );
    final double panelMin = chrome + targetText;
    final double targetImage = safeHeight * (isAnswer ? 0.60 : 0.66);
    final double imageHeight = math.min(
      targetImage,
      math.max(0, safeHeight - panelMin),
    );
    final double panelHeight = safeHeight - imageHeight;
    return FeedMediaGeometry(
      imageHeight: imageHeight,
      panelHeight: panelHeight,
      dense: dense,
    );
  }

  static double _measureTextHeight(
    String text,
    TextStyle style,
    double maxWidth,
    double scale,
  ) {
    if (text.isEmpty || maxWidth <= 0) return 0;
    final TextPainter painter = TextPainter(
      text: TextSpan(text: text, style: style),
      textDirection: TextDirection.ltr,
      textScaler: TextScaler.linear(scale),
    )..layout(maxWidth: maxWidth);
    final double height = painter.height;
    painter.dispose();
    return height;
  }

  /// Стиль вопроса: Manrope 700, крупный, постерный.
  static TextStyle question(BuildContext context) => TextStyle(
    fontFamily: AppTypography.deckDisplayFamily(context),
    fontSize: questionSize(context),
    height: 1.32,
    fontWeight: FontWeight.w700,
    letterSpacing: -1,
    color: ink(context),
  );

  /// Стиль ответа: Manrope 600, крупный, но спокойнее вопроса.
  static TextStyle answer(BuildContext context) => TextStyle(
    fontFamily: AppTypography.deckDisplayFamily(context),
    fontSize: answerSize(context),
    height: 1.42,
    fontWeight: FontWeight.w600,
    letterSpacing: -0.5,
    color: ink(context),
  );

  /// Вопрос на карточке с изображением: компактнее, чтобы поместиться в листе.
  static TextStyle imageQuestion(BuildContext context) {
    final double width = MediaQuery.sizeOf(context).width;
    final double size = width < 370 ? 22 : 24;
    return TextStyle(
      fontFamily: AppTypography.deckDisplayFamily(context),
      fontSize: size,
      height: 1.42,
      fontWeight: FontWeight.w700,
      letterSpacing: -0.4,
      color: ink(context),
    );
  }

  /// Ответ на карточке с изображением.
  static TextStyle imageAnswer(BuildContext context) {
    final double width = MediaQuery.sizeOf(context).width;
    final double size = width < 370 ? 17 : 19;
    return TextStyle(
      fontFamily: AppTypography.deckDisplayFamily(context),
      fontSize: size,
      height: 1.52,
      fontWeight: FontWeight.w600,
      letterSpacing: -0.2,
      color: ink(context),
    );
  }

  /// Длинный текст: Inter 16/28, левая ось.
  static TextStyle longText(BuildContext context) => TextStyle(
    fontFamily: AppTypography.deckTextFamily(context),
    fontSize: 16,
    height: 1.75,
    fontWeight: FontWeight.w400,
    letterSpacing: -0.05,
    color: ink(context),
  );

  /// Заголовок стороны/капс.
  static TextStyle label(BuildContext context, {Color? color}) => TextStyle(
    fontFamily: AppTypography.deckTextFamily(context),
    fontSize: 11,
    height: 14 / 11,
    fontWeight: FontWeight.w700,
    letterSpacing: 1.1,
    color: color ?? mintText(context),
  );

  /// Подсказка жестов.
  static TextStyle hint(BuildContext context, {Color? color}) => TextStyle(
    fontFamily: AppTypography.deckTextFamily(context),
    fontSize: 12,
    height: 17 / 12,
    fontWeight: FontWeight.w500,
    color: color ?? muted(context),
  );

  /// Счётчик позиции.
  static TextStyle counter(BuildContext context, {Color? color}) => TextStyle(
    fontFamily: AppTypography.deckDisplayFamily(context),
    fontSize: 14,
    height: 20 / 14,
    fontWeight: FontWeight.w700,
    letterSpacing: -0.2,
    fontFeatures: AppTypography.tabularFigures,
    color: color ?? ink(context),
  );

  /// Индекс «01» — крупный, но бледный.
  ///
  /// B1 (ORCH3): интерлиньяж 1,16 — «воздух» под выносные элементы глифов
  /// крупного кегля. Прежний `62 / 62` давал строку ровно в кегль, и глиф
  /// выходил за неё; вместе с жёсткой строкой 44 px номер обрезался.
  /// Цифры — табличные (`tabularFigures`), чтобы «1» и «1000» не меняли
  /// ширину разряда.
  static TextStyle index(BuildContext context) => TextStyle(
    fontFamily: AppTypography.deckDisplayFamily(context),
    fontSize: 62,
    height: 1.16,
    fontWeight: FontWeight.w700,
    letterSpacing: -2,
    fontFeatures: AppTypography.tabularFigures,
    color: decor(context),
  );

  /// Высота строки индекса по фактическому глифу (B1).
  ///
  /// Считается `TextPainter`-ом в текущем системном кегле: жёсткие 44/48 px
  /// не вмещают кегль 62 (ни при 100 %, ни тем более при 130–150 %).
  /// Результат — не меньше цели нажатия и с запасом 1 px на округление
  /// растеризации при дробном кегле.
  static double indexLineHeight(BuildContext context) {
    final TextPainter painter = TextPainter(
      text: TextSpan(text: '0123456789', style: index(context)),
      textDirection: TextDirection.ltr,
      textScaler: MediaQuery.textScalerOf(context),
      maxLines: 1,
    )..layout();
    final double height = painter.height;
    painter.dispose();
    return math.max(minTouchTarget, height.ceilToDouble() + 1);
  }

  /// Высота строки заголовка стороны.
  ///
  /// [reserveIndex] — строка обязана вместить индекс во всех состояниях
  /// (он виден или уступил место «Читать целиком»), поэтому высота постоянна
  /// и не сдвигает текст при появлении кнопки (GH-01, F5).
  static double faceHeaderHeight(
    BuildContext context, {
    required bool reserveIndex,
  }) => reserveIndex ? indexLineHeight(context) : minTouchTarget;

  /// Водяной «?».
  static TextStyle watermark(BuildContext context) => TextStyle(
    fontFamily: AppTypography.deckDisplayFamily(context),
    fontSize: 190,
    height: 190 / 190,
    fontWeight: FontWeight.w700,
    color: decor(context),
  );
}

/// Результат расчёта медиа-раскладки карточки ленты (GH-01).
///
/// [imageHeight] и [panelHeight] в сумме дают высоту карточки — панель не
/// может наложиться на изображение. [dense] означает низкую карточку: футер
/// и подсказки скрыты ради текста.
class FeedMediaGeometry {
  const FeedMediaGeometry({
    required this.imageHeight,
    required this.panelHeight,
    required this.dense,
  });

  final double imageHeight;
  final double panelHeight;
  final bool dense;
}
