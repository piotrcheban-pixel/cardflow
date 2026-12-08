/// Геометрия сетки «Подбора пар» (REDESIGN-17, CF-17, MA-01/MA-03).
///
/// Сетка не берёт колонки из окна напрямую: ширина колонки Study уже ограничена
/// (320–350 на телефоне, 768 на 800, 880 на 1280). Здесь считается, сколько
/// плиток встаёт в эту ширину и какой высоты должна быть плитка, чтобы длинный
/// русский текст («Определение») оставался читаемым без посимвольного разрыва:
///
/// * на телефоне — **минимум две колонки** при любом системном масштабе;
/// * высота плитки ограничена 170 px (аудит MA-01) и растёт вместе с кеглем,
///   чтобы 1–2 строки текста помещались без ellipsis;
/// * на 800 × 600 — четыре колонки, на 1280 × 800 — 4–6.
///
/// Значения не образуют новую палитру и не дублируют `StudyFrameMetrics`:
/// зазоры — `AppSpacing`, ширина колонки — `StudyFrameMetrics`.
library;

import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import 'package:tezo/ui/theme/app_tokens.dart';

/// Метрики сетки плиток «Подбора пар».
abstract final class MatchGridMetrics {
  /// Зазор между плитками по горизонтали и вертикали.
  static const double gap = AppSpacing.xs;

  /// Минимальное число колонок на любом экране (аудит MA-01: не 1).
  static const int minColumns = 2;

  /// Максимальное число колонок на очень широком окне.
  static const int maxColumns = 6;

  /// Целевая ширина плитки: по ней считается число колонок.
  static const double idealTileWidth = 175;

  /// Верхняя граница высоты плитки (аудит MA-01: не больше 170).
  static const double maxTileHeight = 170;

  /// Нижняя граница высоты плитки: кнопка/зона нажатия не меньше 120.
  static const double minTileHeight = 128;

  /// Отношение ширины к высоте плитки при 100 % (1,2–1,35 из плана).
  static const double _aspect = 1.28;

  /// Число колонок для ширины сетки [contentWidth].
  ///
  /// Возвращает 2…6: 2 на телефоне (включая 360 × 150 %), 4 на 800 × 600,
  /// 5 на 1280 × 800 (колонка 880).
  static int columnsFor(double contentWidth) {
    if (!contentWidth.isFinite || contentWidth <= 0) return minColumns;
    final int raw = (contentWidth / idealTileWidth).floor();
    return raw.clamp(minColumns, maxColumns);
  }

  /// Ширина одной плитки для [columns] колонок в [contentWidth].
  static double tileWidthFor(double contentWidth, int columns) {
    final int safeColumns = columns.clamp(minColumns, maxColumns);
    if (!contentWidth.isFinite || contentWidth <= 0) return 0;
    final double width = (contentWidth - gap * (safeColumns - 1)) / safeColumns;
    return math.max(0, width);
  }

  /// Высота плитки: до 170 px, с запасом под системный кегль 130–150 %.
  static double tileHeightFor({
    required double contentWidth,
    required int columns,
    required double textScale,
  }) {
    final double tileWidth = tileWidthFor(contentWidth, columns);
    if (tileWidth <= 0) return minTileHeight;
    final double base = math.max(minTileHeight, tileWidth / _aspect);
    final double scale = textScale.clamp(1.0, 1.5);
    // 100 % — 1,0; 130 % — ≈1,13; 150 % — ≈1,21. Дальше — кламп 170.
    final double grow = 1 + (scale - 1) * 0.42;
    return math.min(maxTileHeight, base * grow);
  }

  /// Внутренние отступы плитки: на 130–150 % уже, чтобы слово не рвалось.
  ///
  /// При 150 % горизонтальный отступ 4 px: иначе «Определение» (Inter 600,
  /// 21 px) шире текстовой колонки и Flutter рвёт слово по символам
  /// («Определени/е»). Зона нажатия — вся плитка, а не только текст.
  static EdgeInsets paddingFor(double textScale) {
    final double horizontal = textScale >= 1.5
        ? 4
        : textScale >= 1.3
        ? 6
        : 12;
    return EdgeInsets.symmetric(
      horizontal: horizontal,
      vertical: AppSpacing.xs,
    );
  }

  /// Самое длинное слово среди текстов плиток.
  static String longestWord(Iterable<String> texts) {
    var longest = '';
    for (final String text in texts) {
      for (final String word in text.split(RegExp(r'\s+'))) {
        if (word.length > longest.length) longest = word;
      }
    }
    return longest;
  }

  /// Кегль текста плитки, при котором самое длинное слово помещается в
  /// [maxWidth] одной строкой.
  ///
  /// Обычно это [preferred] (14): пользовательский масштаб не уменьшается.
  /// Уменьшение включается только там, где слово физически не влезает:
  /// кириллица в OpenDyslexic на 130–150 % заметно шире Inter, и без этого
  /// Flutter рвёт слово посередине. Минимум [minimum] — текст остаётся
  /// читаемым, а `TextScaler` продолжает действовать.
  static double fitFontSize({
    required Iterable<String> texts,
    required TextStyle style,
    required double maxWidth,
    required TextScaler textScaler,
    double preferred = 14,
    double minimum = 10.5,
  }) {
    if (!maxWidth.isFinite || maxWidth <= 0) return minimum;
    final String longest = longestWord(texts);
    if (longest.isEmpty) return preferred;
    final double target = maxWidth * 0.98;
    var size = preferred;
    while (size > minimum) {
      final TextPainter painter = TextPainter(
        text: TextSpan(
          text: longest,
          style: style.copyWith(fontSize: size),
        ),
        textDirection: TextDirection.ltr,
        textScaler: textScaler,
      )..layout();
      final double width = painter.width;
      painter.dispose();
      if (width <= target) return size;
      size -= 0.5;
    }
    return minimum;
  }
}
