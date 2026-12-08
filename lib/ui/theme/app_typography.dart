import 'package:material_ui/material_ui.dart';

import 'package:tezo/ui/theme/app_tokens.dart';

/// Типографика TEZO (ADR-038, аудит v4 V8/V40).
///
/// Шрифт — Inter (переменный, SIL OFL 1.1, `assets/fonts/Inter-Variable.ttf`).
/// Шкала — одна система уровней, а не набор случайных кеглей:
///
/// * `displayLarge` 38 — hero-числа, крупные экраны состояния;
/// * `displayMedium` 30 — заголовок страницы (адаптивно до 37–44 на 2K/4K);
/// * `displaySmall`/`headlineLarge` 26 — заголовок раздела/диалога;
/// * `headlineMedium` 22 — вопрос карточки по умолчанию;
/// * `titleLarge` 21 — заголовок панели;
/// * `titleMedium` 18 — имя колоды, подзаголовок;
/// * `titleSmall` 16 — компактный заголовок;
/// * `bodyLarge` 17 — основной текст (на FullHD не мельче 16);
/// * `bodyMedium` 15 — вторичный текст;
/// * `bodySmall` 14 — подписи;
/// * `labelLarge` 15 — текст кнопок;
/// * `labelMedium`/`labelSmall` 13 — надзаголовки и микроподписи.
///
/// Все размеры умножаются на [scale] — адаптивную ступень экрана
/// ([AppAdaptive]): на 2K шкала крупнее в 1,24 раза, на 4K — в 1,45.
/// Пользовательский масштаб текста (`TextScaler`) действует поверх темы.
///
/// Шрифт для дислексии перекрывает семейство (`ThemeData.textTheme.apply`), но
/// размеры/веса/интерлиньяж остаются те же — переключатель доступности не ломает
/// визуальную иерархию.
abstract final class AppTypography {
  /// Семейный шрифт интерфейса.
  static const String fontFamily = 'Inter';

  /// Семейный шрифт заголовков и цифр главной страницы (REDESIGN-04, ADR-077).
  static const String displayFontFamily = 'Manrope';

  /// Шрифт для дислексии (перекрывает любое семейство, ADR-019 §6).
  static const String dyslexiaFontFamily = 'OpenDyslexic';

  /// Цифры фиксированной ширины для счётчиков и KPI.
  static const List<FontFeature> tabularFigures = <FontFeature>[
    FontFeature.tabularFigures(),
  ];

  /// Кегль вопроса карточки сессии (лицевая сторона), базовый уровень.
  static const double reviewQuestionSize = 32;

  /// Кегль ответа карточки сессии (обратная сторона), базовый уровень.
  ///
  /// Аудит v4 (V4): ответ — главный текст оборота, он не может быть мельче
  /// повторённого вопроса. На 2K адаптивный множитель поднимает его до ~27.
  static const double reviewAnswerSize = 24;

  /// Кегль повторённого вопроса на обороте карточки.
  static const double reviewQuestionEchoSize = 16;

  /// Собирает [TextTheme] из шкалы.
  ///
  /// [scale] — адаптивный множитель размера экрана (1,0 / 1,24 / 1,45).
  static TextTheme textTheme({double scale = 1}) {
    const FontWeight regular = FontWeight.w400;
    const FontWeight medium = FontWeight.w500;
    const FontWeight semibold = FontWeight.w600;
    const FontWeight bold = FontWeight.w700;

    TextStyle style(
      double size,
      double height,
      FontWeight weight, {
      double letterSpacing = 0,
    }) => TextStyle(
      fontFamily: fontFamily,
      fontSize: size * scale,
      height: height / size,
      fontWeight: weight,
      letterSpacing: letterSpacing * scale,
    );

    return TextTheme(
      displayLarge: style(38, 46, bold, letterSpacing: -0.9),
      displayMedium: style(30, 38, bold, letterSpacing: -0.6),
      displaySmall: style(26, 34, semibold, letterSpacing: -0.5),
      headlineLarge: style(26, 34, semibold, letterSpacing: -0.5),
      headlineMedium: style(22, 31, semibold, letterSpacing: -0.3),
      headlineSmall: style(19, 27, semibold, letterSpacing: -0.2),
      titleLarge: style(21, 29, semibold, letterSpacing: -0.2),
      titleMedium: style(18, 26, semibold, letterSpacing: -0.15),
      titleSmall: style(16, 23, semibold, letterSpacing: -0.1),
      bodyLarge: style(17, 25, regular),
      bodyMedium: style(15, 22, regular),
      // F04/V4: подписи не мельче 13 даже при пользовательском масштабе 90 %
      // (14,5 × 0,9 = 13,05); раньше 13 × 0,9 = 11,7.
      bodySmall: style(14.5, 20, regular),
      labelLarge: style(15, 20, semibold, letterSpacing: 0.1),
      labelMedium: style(14.5, 19, semibold, letterSpacing: 0.4),
      labelSmall: style(14.5, 19, medium, letterSpacing: 0.2),
    );
  }

  /// Стиль крупной цифры KPI (30/38, tabular).
  static TextStyle kpi(BuildContext context) =>
      Theme.of(context).textTheme.displayMedium!
          .copyWith(fontFeatures: tabularFigures, fontWeight: FontWeight.w600);

  /// Крупная цифра KPI 38 px (статистика).
  static TextStyle kpiLarge(BuildContext context) =>
      kpi(context).copyWith(fontSize: 38 * _scaleOf(context));

  /// Микроподпись 13/18 (чипы версий, легенды, подписи в панели).
  ///
  /// Аудит v4 (V40): кеглей меньше 13 в продукте больше нет.
  static TextStyle caption(BuildContext context, {Color? color}) =>
      Theme.of(context).textTheme.labelSmall!
          .copyWith(height: 1.35, letterSpacing: 0.2, color: color);

  /// Стиль мелкой подписи-надзаголовка (13/18, uppercase, 0.05em).
  static TextStyle overline(BuildContext context, {Color? color}) =>
      Theme.of(context).textTheme.labelMedium!.copyWith(
        // Текст, а не граница: outline (#777587) на светлой поверхности
        // даёт 4.27:1 — ниже AA для мелких подписей.
        color: color ?? Theme.of(context).colorScheme.onSurfaceVariant,
        letterSpacing: 0.6,
      );

  /// Стиль цифр в строках/прогрессе (tabular).
  static TextStyle numeric(BuildContext context, {Color? color}) =>
      Theme.of(context).textTheme.bodyMedium!.copyWith(
        fontFeatures: tabularFigures,
        fontWeight: FontWeight.w600,
        color: color,
      );

  /// Адаптивный множитель текущего окна (тема уже учитывает его).
  static double _scaleOf(BuildContext context) =>
      AppAdaptive.factorForContext(context);

  // --- Главная страница «Мои колоды» (REDESIGN-04, ADR-077) ----------------
  //
  // Локальные семантические токены утверждённого макета (решение Q7):
  // глобальный TextTheme не переписывается. Размеры умножаются на адаптивную
  // ступень окна, пользовательский TextScaler действует поверх. Заголовки и
  // цифры — Manrope, остальное — Inter. Шрифт дислексии перекрывает оба
  // семейства: тема — единственный источник правды о семействе.

  /// Семейство основного текста главной страницы.
  ///
  /// `Inter` в стандартной теме; при включённом шрифте дислексии — семейство
  /// темы (`OpenDyslexic`), иначе переключатель доступности не действовал бы
  /// на новые подписи и нарушал ADR-019 §6.
  static String deckTextFamily(BuildContext context) {
    final String? family = Theme.of(context).textTheme.bodyMedium?.fontFamily;
    return family == dyslexiaFontFamily ? dyslexiaFontFamily : fontFamily;
  }

  /// Семейство заголовков и цифр главной страницы.
  ///
  /// `Manrope` в стандартной теме; при включённом шрифте дислексии — семейство
  /// темы (`OpenDyslexic`), чтобы переключатель доступности не ломал иерархию.
  static String deckDisplayFamily(BuildContext context) {
    final String? family = Theme.of(context).textTheme.bodyMedium?.fontFamily;
    return family == dyslexiaFontFamily
        ? dyslexiaFontFamily
        : displayFontFamily;
  }

  static TextStyle _deckStyle(
    BuildContext context, {
    required double size,
    required double height,
    FontWeight weight = FontWeight.w400,
    double letterSpacing = 0,
    Color? color,
    bool display = false,
  }) {
    final double scale = _scaleOf(context);
    return TextStyle(
      fontFamily: display
          ? deckDisplayFamily(context)
          : deckTextFamily(context),
      fontSize: size * scale,
      height: height / size,
      fontWeight: weight,
      letterSpacing: letterSpacing * scale,
      color: color,
    );
  }

  /// H1 «Мои колоды»: 24/30, Manrope 700, −0.015em.
  static TextStyle deckScreenTitle(BuildContext context, {Color? color}) =>
      _deckStyle(
        context,
        display: true,
        size: 24,
        height: 30,
        weight: FontWeight.w700,
        letterSpacing: -0.36,
        color: color,
      );

  /// H1 главной в верхней панели: 22/28 на телефоне, 26/32 на desktop.
  ///
  /// Локальный токен REDESIGN-26: заголовок живёт в одной строке с меню и
  /// созданием колоды, поэтому кегль меньше страничного H1, но иерархия
  /// сохраняется. Масштабируется через [TextScaler], как остальные токены.
  static TextStyle deckBarTitle(
    BuildContext context, {
    Color? color,
    bool wide = false,
  }) => _deckStyle(
    context,
    display: true,
    size: wide ? 26 : 22,
    height: wide ? 32 : 28,
    weight: FontWeight.w700,
    letterSpacing: wide ? -0.5 : -0.33,
    color: color,
  );

  /// Заголовок пустого состояния: 24/30 на телефоне, 30/36 на desktop.
  static TextStyle deckEmptyTitle(
    BuildContext context, {
    Color? color,
    bool wide = false,
  }) => _deckStyle(
    context,
    display: true,
    size: wide ? 30 : 24,
    height: wide ? 36 : 30,
    weight: FontWeight.w700,
    letterSpacing: wide ? -0.45 : -0.36,
    color: color,
  );

  /// Название колоды в компактной карточке: 17/22, Manrope 700.
  static TextStyle deckCardTitle(BuildContext context, {Color? color}) =>
      _deckStyle(
        context,
        display: true,
        size: 17,
        height: 22,
        weight: FontWeight.w700,
        letterSpacing: -0.2,
        color: color,
      );

  /// Крупное число «к повторению» в блоке обучения: 22/24, Manrope 700.
  static TextStyle deckDueValue(BuildContext context, {Color? color}) =>
      _deckStyle(
        context,
        display: true,
        size: 22,
        height: 24,
        weight: FontWeight.w700,
        letterSpacing: -0.3,
        color: color,
      );

  /// Число в трёх счётчиках карточки: 14/18, Manrope 700.
  static TextStyle deckCounterValue(BuildContext context, {Color? color}) =>
      _deckStyle(
        context,
        display: true,
        size: 14,
        height: 18,
        weight: FontWeight.w700,
        color: color,
      );

  /// Подпись счётчика карточки/KPI: 11/14, Inter 600.
  ///
  /// Это локальный компактный токен концепции C: на 360 px он позволяет
  /// четырём KPI остаться в одной строке и не рвать слова «ИЗУЧЕНО»/
  /// «КАРТОЧЕК». Контраст текста к canvas/карточке проверен (AA).
  static TextStyle deckCounterLabel(BuildContext context, {Color? color}) =>
      _deckStyle(
        context,
        size: 11,
        height: 14,
        weight: FontWeight.w600,
        color: color,
      );

  /// Название колоды: 19/24, Manrope 700.
  static TextStyle deckTitle(BuildContext context, {Color? color}) =>
      _deckStyle(
        context,
        display: true,
        size: 19,
        height: 24,
        weight: FontWeight.w700,
        color: color,
      );

  /// Числа счётчиков и метрик: 18/22, Manrope 700.
  static TextStyle deckMetric(BuildContext context, {Color? color}) =>
      _deckStyle(
        context,
        display: true,
        size: 18,
        height: 22,
        weight: FontWeight.w700,
        color: color,
        letterSpacing: -0.1,
      );

  /// Процент изучения: 15/20, Manrope 700.
  static TextStyle deckMetricSmall(BuildContext context, {Color? color}) =>
      _deckStyle(
        context,
        display: true,
        size: 15,
        height: 20,
        weight: FontWeight.w700,
        color: color,
      );

  /// Caps-подпись счётчика/метрики: 12/16, Inter 600, 0.04em (Q5: минимум 12).
  static TextStyle deckLabelCaps(BuildContext context, {Color? color}) =>
      _deckStyle(
        context,
        size: 12,
        height: 16,
        weight: FontWeight.w600,
        letterSpacing: 0.48,
        color: color,
      );

  /// Заголовок секции «КОЛОДЫ»: 12/16, Inter 700, 0.06em.
  static TextStyle deckLabelSection(BuildContext context, {Color? color}) =>
      _deckStyle(
        context,
        size: 12,
        height: 16,
        weight: FontWeight.w700,
        letterSpacing: 0.72,
        color: color,
      );

  /// Подзаголовок страницы и «Обновлена …»: 12/16, Inter 400.
  static TextStyle deckBodySm(BuildContext context, {Color? color}) =>
      _deckStyle(context, size: 12, height: 16, color: color);

  /// «Изучено N из M», подписи меню: 13/18, Inter 400.
  static TextStyle deckBodyMd(BuildContext context, {Color? color}) =>
      _deckStyle(context, size: 13, height: 18, color: color);

  /// Сообщение пустого состояния: 14/20, Inter 400.
  static TextStyle deckBodyLg(BuildContext context, {Color? color}) =>
      _deckStyle(context, size: 14, height: 20, color: color);

  /// Текст поля поиска и плейсхолдер: 14/18, Inter 400.
  static TextStyle deckFieldText(BuildContext context, {Color? color}) =>
      _deckStyle(context, size: 14, height: 18, color: color);

  /// Крупная кнопка («Учить», «Сгенерировать»): 15/20, Inter 600.
  static TextStyle deckButtonLg(BuildContext context, {Color? color}) =>
      _deckStyle(
        context,
        size: 15,
        height: 20,
        weight: FontWeight.w600,
        color: color,
      );

  /// Компактная кнопка («Новая колода», «Импорт»): 14/18, Inter 600.
  static TextStyle deckButtonMd(BuildContext context, {Color? color}) =>
      _deckStyle(
        context,
        size: 14,
        height: 18,
        weight: FontWeight.w600,
        color: color,
      );

  /// Подпись чипа фильтра: 13/18, Inter 600.
  static TextStyle deckChipLabel(BuildContext context, {Color? color}) =>
      _deckStyle(
        context,
        size: 13,
        height: 18,
        weight: FontWeight.w600,
        color: color,
      );

  /// Бейдж-счётчик в чипе: 12/14, Inter 700 (Q5: минимум 12).
  static TextStyle deckBadgeLabel(BuildContext context, {Color? color}) =>
      _deckStyle(
        context,
        size: 12,
        height: 14,
        weight: FontWeight.w700,
        color: color,
      );

  // --- Классическое изучение (REDESIGN-08, B+ Focused Balance) ---------------
  //
  // Локальные семантические токены карточки study. Семейства берутся из той же
  // развилки, что и главная страница: Manrope для вопроса, Inter для ответа,
  // OpenDyslexic при включённом шрифте дислексии. Глобальный TextTheme не
  // переписывается; пользовательский TextScaler действует поверх.

  /// Вопрос карточки: Manrope 700 31/42.
  static TextStyle studyQuestion(BuildContext context, {Color? color}) =>
      _deckStyle(
        context,
        display: true,
        size: 31,
        height: 42,
        weight: FontWeight.w700,
        letterSpacing: -0.7,
        color: color,
      );

  /// Ответ карточки: Inter 400 22/33.
  static TextStyle studyAnswer(BuildContext context, {Color? color}) =>
      _deckStyle(
        context,
        size: 22,
        height: 33,
        weight: FontWeight.w400,
        letterSpacing: -0.15,
        color: color,
      );

  /// Повтор вопроса на обороте: Manrope 600 17/24.
  static TextStyle studyEcho(BuildContext context, {Color? color}) =>
      _deckStyle(
        context,
        display: true,
        size: 17,
        height: 24,
        weight: FontWeight.w600,
        letterSpacing: -0.1,
        color: color,
      );

  /// Надзаголовок стороны: Inter 700 13/18, uppercase задаётся в виджете.
  static TextStyle studyLabel(BuildContext context, {Color? color}) =>
      _deckStyle(
        context,
        size: 13,
        height: 18,
        weight: FontWeight.w700,
        letterSpacing: 0.65,
        color: color,
      );

  /// Название колоды в шапке: Manrope 700 17/22.
  static TextStyle studyDeckTitle(BuildContext context, {Color? color}) =>
      _deckStyle(
        context,
        display: true,
        size: 17,
        height: 22,
        weight: FontWeight.w700,
        letterSpacing: -0.1,
        color: color,
      );

  /// Счётчик позиции: Inter 600 13/18, tabular.
  static TextStyle studyCounter(BuildContext context, {Color? color}) =>
      _deckStyle(
        context,
        size: 13,
        height: 18,
        weight: FontWeight.w600,
        color: color,
      ).copyWith(fontFeatures: tabularFigures);

  /// Подпись дока: Inter 500 13/18.
  static TextStyle studyDockPrompt(BuildContext context, {Color? color}) =>
      _deckStyle(context, size: 13, height: 18, color: color);

  /// Подпись оценки: Inter 600 16/20.
  static TextStyle studyRatingLabel(BuildContext context, {Color? color}) =>
      _deckStyle(
        context,
        size: 16,
        height: 20,
        weight: FontWeight.w600,
        color: color,
      );

  /// Вопрос задачи Study («Тест», «Ввод», «Верно/Неверно»): Manrope 700 27/37.
  ///
  /// REDESIGN-17 (Wave 3): вопрос режима — та же поверхность и типографика,
  /// что у карточки Classic; кегль 27 сохраняет прежний размер 32 × 0.85, но
  /// даёт заголовочное семейство и читаемый интерлиньяж.
  static TextStyle studyTaskQuestion(BuildContext context, {Color? color}) =>
      _deckStyle(
        context,
        display: true,
        size: 27,
        height: 37,
        weight: FontWeight.w700,
        letterSpacing: -0.4,
        color: color,
      );

  /// Текст варианта ответа/утверждения Study: Inter 400 17/26.
  static TextStyle studyTaskBody(BuildContext context, {Color? color}) =>
      _deckStyle(context, size: 17, height: 26, color: color);
}
