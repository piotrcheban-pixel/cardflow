import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import 'package:tezo/l10n/app_localizations.dart';
import 'package:tezo/ui/theme/app_tokens.dart';
import 'package:tezo/ui/theme/app_typography.dart';

/// Геометрия и палитра классического изучения (REDESIGN-08, B+).
///
/// Цвета — не новая палитра: это семантический фасад над уже утверждёнными
/// Friendly Premium токенами главной (`AppColors.deck*`). Если изменится
/// утверждённый токен, классика изменится вместе с ним. Теней/градиентов
/// здесь нет: они берутся из [AppShadows.card].
abstract final class ClassicStudyTheme {
  /// Поля страницы по бокам (20; на телефоне карточка = ширина − 40).
  static const double pagePadding = AppSpacing.lg;

  /// Ориентир высоты текстовой сцены (не жёсткий размер).
  static const double textCardHeight = 500;

  /// Ориентир высоты сцены с изображением.
  static const double mediaCardHeight = 640;

  /// Высота нижнего дока с сеткой 2 × 2.
  ///
  /// 168, а не 158: при системном кегле 150 % подпись «Насколько легко
  /// вспомнилось?» занимает 27 px, и 158 давали 1 px переполнения. Запас 9 px
  /// сохраняет все четыре кнопки без сжатия.
  ///
  /// Это **базовая** высота: [dockHeightFor] добавляет строку, если подсказка
  /// не помещается в одну строку (P3-02, REDESIGN-30).
  static const double dockHeight = 168;

  /// Запас высоты дока под кнопки: округление строк и фокусное кольцо.
  static const double _dockSafety = 2;

  /// Компактный док для низкого/альбомного окна: один ряд.
  static const double compactDockHeight = 48;

  /// Высота основной кнопки в доке.
  static const double revealHeight = 52;

  /// Высота кнопки оценки в обычной сетке.
  static const double ratingHeight = 58;

  /// Высота кнопки оценки в компактном ряду.
  static const double compactRatingHeight = 48;

  /// Зазор между карточкой и доком.
  static const double stageGap = 12;

  /// Верхний отступ короткого содержимого стороны (CF-22).
  ///
  /// Сцена 500 не меняется, но короткий вопрос/ответ больше не центрируется:
  /// если в области прокрутки остаётся хотя бы два таких отступа свободного
  /// места, содержимое начинается от верхнего края. Решение принимается по
  /// фактической высоте после раскладки (ширина, кегль и переносы учтены), а
  /// не по числу символов. Диапазон 24–32 — из
  /// `Redesign/audit/final/ISSUES_REGISTER.md` §CF-22 (вариант A).
  static const double shortContentTopInset = AppSpacing.xxl;

  /// Радиус карточки.
  static const double cardRadius = AppRadii.panel;

  /// Радиус кнопок дока.
  static const double controlRadius = AppRadii.input;

  /// Фон сцены: чистый белый (светлая) / почти чёрный (тёмная).
  static Color canvas(BuildContext context) =>
      AppColors.deckCanvas(Theme.of(context).colorScheme);

  /// Поверхность карточки (белая / тёмная).
  static Color surface(BuildContext context) =>
      AppColors.deckSurface(Theme.of(context).colorScheme);

  /// Основной акцент Friendly Premium.
  static Color primary(BuildContext context) =>
      AppColors.deckPrimary(Theme.of(context).colorScheme);

  /// Текст на акценте.
  static Color onPrimary(BuildContext context) =>
      AppColors.deckOnPrimary(Theme.of(context).colorScheme);

  /// Основной текст карточки.
  static Color ink(BuildContext context) =>
      AppColors.deckTextPrimary(Theme.of(context).colorScheme);

  /// Вторичный текст.
  static Color muted(BuildContext context) =>
      AppColors.deckTextSecondary(Theme.of(context).colorScheme);

  /// Мятный прогресс.
  static Color mint(BuildContext context) =>
      AppColors.deckMintFill(Theme.of(context).colorScheme);

  /// Трек прогресса/разделители.
  static Color track(BuildContext context) =>
      AppColors.deckTrack(Theme.of(context).colorScheme);

  /// Тонкий разделитель.
  static Color divider(BuildContext context) =>
      AppColors.deckCardDivider(Theme.of(context).colorScheme);

  /// Мягкая тень карточки; на тёмной теме — пусто.
  static List<BoxShadow> shadow(BuildContext context) =>
      AppShadows.card(Theme.of(context).brightness);

  /// Ширина сцены: телефон — ширина минус поля, десктоп — карточка сессии.
  static double cardWidth(BuildContext context) {
    final double window = MediaQuery.sizeOf(context).width;
    if (window < AppSizes.mobileBreakpoint) {
      return math.max(0, window - pagePadding * 2);
    }
    // До 1400 px держим утверждённую колонку 880; на 2K/4K сохраняем
    // прежнюю адаптивную ширину, чтобы карточка не стала полосой.
    if (window <= 1400) {
      return math.min(AppSizes.studyCardWidth(window), 880);
    }
    return AppSizes.studyCardWidth(window);
  }

  /// Низкое/альбомное окно: док в один ряд, чтобы не отнимать высоту.
  static bool compact(BuildContext context) =>
      MediaQuery.sizeOf(context).height < 600;

  /// Высота дока для текущего окна.
  ///
  /// Подсказка дока переносится по словам, а не обрезается (P3-02): если при
  /// текущей ширине колонки и текущем кегле ей нужно две строки, док получает
  /// ровно столько высоты, сколько нужно кнопкам и подсказке. Решение зависит
  /// только от ширины окна и масштаба текста, поэтому при перевороте карточки
  /// док и сцена не «прыгают».
  static double dockHeightFor(BuildContext context) {
    if (compact(context)) return compactDockHeight;
    final int lines = dockPromptLineCount(
      context,
      maxWidth: cardWidth(context),
    );
    final double prompt = lines * dockPromptLineHeight(context);
    final double needed =
        prompt + AppSpacing.xs + ratingHeight * 2 + dockRowGap(context);
    // Базовая высота сохраняется, пока подсказка и кнопки в неё влезают: у
    // большинства окон геометрия дока и сцены остаётся прежней. Запас
    // добавляется только когда док приходится увеличивать.
    return needed < dockHeight ? dockHeight : needed + _dockSafety;
  }

  /// Высота одной строки подсказки дока в её реальном стиле и масштабе.
  static double dockPromptLineHeight(BuildContext context) {
    final TextPainter painter = TextPainter(
      text: TextSpan(
        text: 'Насколько',
        style: AppTypography.studyDockPrompt(context),
      ),
      textDirection: TextDirection.ltr,
      textScaler: MediaQuery.textScalerOf(context),
      maxLines: 1,
    )..layout();
    final double height = painter.height;
    painter.dispose();
    return height;
  }

  /// Сколько строк займёт подсказка дока при доступной ширине [maxWidth].
  static int dockPromptLineCount(
    BuildContext context, {
    required double maxWidth,
  }) {
    final TextPainter painter = TextPainter(
      text: TextSpan(
        text: AppLocalizations.of(context).reviewRatePrompt,
        style: AppTypography.studyDockPrompt(context),
      ),
      textDirection: TextDirection.ltr,
      textScaler: MediaQuery.textScalerOf(context),
    )..layout(maxWidth: math.max(0, maxWidth));
    final int lines = painter.computeLineMetrics().length;
    painter.dispose();
    return math.max(1, lines);
  }

  /// Зазор между рядами кнопок оценок в доке 2 × 2.
  static double dockRowGap(BuildContext context) =>
      MediaQuery.sizeOf(context).width < AppSizes.mobileBreakpoint
      ? AppSpacing.xs
      : AppSpacing.sm;

  /// Высота кнопки оценки для текущего окна.
  static double ratingHeightFor(BuildContext context) =>
      compact(context) ? compactRatingHeight : ratingHeight;

  /// Высота карточки: ориентир 500/640, но не больше доступной сцены.
  ///
  /// [availableHeight] — высота, оставшаяся после шапки, дока и зазоров.
  /// Возвращает не меньше 120 px: на 562 × 260 карточка остаётся читаемой,
  /// а её содержимое прокручивается.
  static double cardHeightFor(
    BuildContext context, {
    required double availableHeight,
    required bool hasImage,
  }) {
    // На широком десктопе 500 px выглядят полосой; сохраняем 640 и для
    // текстовой сцены. На телефоне/1280 — утверждённые 500/640.
    final bool wide = MediaQuery.sizeOf(context).width >= 1400;
    final double preferred = hasImage || wide
        ? mediaCardHeight
        : textCardHeight;
    final double safe = math.max(120, availableHeight);
    return math.min(preferred, safe);
  }

  /// Бюджет одной картинки стороны.
  static double imageMaxHeight(double cardHeight) =>
      math.min(400, math.max(160, cardHeight * 0.68));
}
