import 'package:material_ui/material_ui.dart';

import 'package:tezo/ui/theme/app_tokens.dart';
import 'package:tezo/ui/theme/app_typography.dart';

/// Локальная визуальная система завершения review-сессии (REDESIGN-13).
///
/// Палитра — семантический фасад над Friendly Premium токенами
/// [AppColors.deck*]. Глобальная тема не переписывается.
abstract final class SessionCompletionTheme {
  /// Тёплый фон страницы.
  static Color canvas(BuildContext context) =>
      AppColors.deckCanvas(Theme.of(context).colorScheme);

  /// Белая поверхность листа.
  static Color surface(BuildContext context) =>
      AppColors.deckSurface(Theme.of(context).colorScheme);

  /// Мятная сцена завершения.
  static Color mintSurface(BuildContext context) =>
      AppColors.deckMintSurface(Theme.of(context).colorScheme);

  /// Основной синий.
  static Color primary(BuildContext context) =>
      AppColors.deckPrimary(Theme.of(context).colorScheme);

  /// Текст на синем.
  static Color onPrimary(BuildContext context) =>
      AppColors.deckOnPrimary(Theme.of(context).colorScheme);

  /// Основной текст.
  static Color ink(BuildContext context) =>
      AppColors.deckTextPrimary(Theme.of(context).colorScheme);

  /// Вторичный текст.
  static Color muted(BuildContext context) =>
      AppColors.deckTextSecondary(Theme.of(context).colorScheme);

  /// Тёмная мята для подписей.
  static Color mintText(BuildContext context) =>
      AppColors.deckMintText(Theme.of(context).colorScheme);

  /// Мятный акцент.
  static Color mintFill(BuildContext context) =>
      AppColors.deckMintFill(Theme.of(context).colorScheme);

  /// Трек полосы.
  static Color track(BuildContext context) =>
      AppColors.deckTrack(Theme.of(context).colorScheme);

  /// Разделитель внутри листа.
  static Color divider(BuildContext context) =>
      AppColors.deckCardDivider(Theme.of(context).colorScheme);

  /// Фон мягкой плашки.
  static Color softTint(BuildContext context) =>
      AppColors.deckPrimaryTint(Theme.of(context).colorScheme);

  /// Сегмент «Не знаю»: семантический контейнер ошибки.
  ///
  /// ADR-095: раньше это был сырой hex с `brightness`-тернарником. Роли
  /// схемы дают согласованный тон в обеих темах и автоматически следуют
  /// палитре (включая повышенный контраст).
  static Color againSegment(BuildContext context) =>
      Theme.of(context).colorScheme.errorContainer;

  /// Сегмент «Затрудняюсь»: контейнер третичного (внимание) тона.
  static Color hardSegment(BuildContext context) =>
      Theme.of(context).colorScheme.tertiaryContainer;

  /// Сегмент «Знаю».
  static Color goodSegment(BuildContext context) => primary(context);

  /// Сегмент «Легко»: контейнер успеха.
  static Color easySegment(BuildContext context) =>
      Theme.of(context).colorScheme.secondaryContainer;

  /// Цвет точки/подписи «Не знаю»: текст на контейнере ошибки.
  static Color againInk(BuildContext context) =>
      Theme.of(context).colorScheme.onErrorContainer;

  /// Цвет точки/подписи «Затрудняюсь»: третий уровень текста.
  static Color hardInk(BuildContext context) =>
      AppColors.textTertiary(Theme.of(context).colorScheme);

  /// Стиль заголовка героя.
  static TextStyle heroTitle(BuildContext context) => TextStyle(
    fontFamily: AppTypography.deckDisplayFamily(context),
    fontSize: 28,
    height: 35 / 28,
    fontWeight: FontWeight.w700,
    letterSpacing: -0.6,
    color: ink(context),
  );

  /// Стиль крупного результата.
  static TextStyle heroNumber(BuildContext context) => TextStyle(
    fontFamily: AppTypography.deckDisplayFamily(context),
    fontSize: 64,
    height: 1,
    fontWeight: FontWeight.w700,
    letterSpacing: -2.2,
    fontFeatures: AppTypography.tabularFigures,
    color: ink(context),
  );

  /// Стиль крупного текстового результата (Feed Time Up).
  static TextStyle heroResultText(BuildContext context) => TextStyle(
    fontFamily: AppTypography.deckDisplayFamily(context),
    fontSize: 24,
    height: 32 / 24,
    fontWeight: FontWeight.w700,
    letterSpacing: -0.35,
    color: ink(context),
  );

  /// Подпись под результатом.
  static TextStyle heroLabel(BuildContext context) => TextStyle(
    fontFamily: AppTypography.deckTextFamily(context),
    fontSize: 13,
    height: 19 / 13,
    fontWeight: FontWeight.w500,
    color: muted(context),
  );

  /// Пояснение режима в герое.
  static TextStyle heroSubline(BuildContext context) => TextStyle(
    fontFamily: AppTypography.deckTextFamily(context),
    fontSize: 13,
    height: 19 / 13,
    color: muted(context),
  );

  /// Caps-подпись метрики (не мельче 12).
  static TextStyle metricLabel(BuildContext context) => TextStyle(
    fontFamily: AppTypography.deckTextFamily(context),
    fontSize: 12,
    height: 16 / 12,
    fontWeight: FontWeight.w700,
    letterSpacing: 0.5,
    color: muted(context),
  );

  /// Значение метрики.
  static TextStyle metricValue(BuildContext context) => TextStyle(
    fontFamily: AppTypography.deckDisplayFamily(context),
    fontSize: 19,
    height: 25 / 19,
    fontWeight: FontWeight.w700,
    letterSpacing: -0.2,
    fontFeatures: AppTypography.tabularFigures,
    color: ink(context),
  );

  /// Пояснение под значением метрики.
  static TextStyle metricHint(BuildContext context) => TextStyle(
    fontFamily: AppTypography.deckTextFamily(context),
    fontSize: 12,
    height: 16 / 12,
    color: muted(context),
  );

  /// Подпись строки разбивки.
  static TextStyle legendLabel(BuildContext context) => TextStyle(
    fontFamily: AppTypography.deckTextFamily(context),
    fontSize: 12,
    height: 16 / 12,
    color: muted(context),
  );

  /// Число в строке разбивки.
  static TextStyle legendValue(BuildContext context) => TextStyle(
    fontFamily: AppTypography.deckDisplayFamily(context),
    fontSize: 14,
    height: 18 / 14,
    fontWeight: FontWeight.w700,
    fontFeatures: AppTypography.tabularFigures,
    color: ink(context),
  );

  /// Основное пояснение листа.
  static TextStyle note(BuildContext context) => TextStyle(
    fontFamily: AppTypography.deckTextFamily(context),
    fontSize: 13,
    height: 19 / 13,
    fontWeight: FontWeight.w500,
    color: muted(context),
  );

  /// Подпись пустого состояния.
  static TextStyle emptyTitle(BuildContext context) => TextStyle(
    fontFamily: AppTypography.deckDisplayFamily(context),
    fontSize: 24,
    height: 31 / 24,
    fontWeight: FontWeight.w700,
    letterSpacing: -0.4,
    color: ink(context),
  );

  /// Пояснение пустого состояния.
  static TextStyle emptyMessage(BuildContext context) => TextStyle(
    fontFamily: AppTypography.deckTextFamily(context),
    fontSize: 14,
    height: 21 / 14,
    color: muted(context),
  );

  /// Тень белого листа; на тёмной теме — пусто.
  static List<BoxShadow> sheetShadow(BuildContext context) =>
      AppShadows.card(Theme.of(context).brightness);
}
