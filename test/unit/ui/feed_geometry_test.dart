import 'package:flutter_test/flutter_test.dart';

import 'package:tezo/ui/review/feed/feed_theme.dart';

/// GH-01 (P0): вертикальная рейка ленты не пересекает карточку.
///
/// На ширине ≥ 600 px карточка центрируется, а рейка живёт справа; расчёт
/// [FeedTheme.cardWidthFor] и [FeedTheme.railRightFor] обязан оставлять зазор.
void main() {
  test('рейка справа от карточки на всех широких окнах', () {
    for (final double width in <double>[
      600,
      640,
      700,
      768,
      800,
      900,
      1000,
      1024,
      1280,
      1536,
    ]) {
      final double cardWidth = FeedTheme.cardWidthFor(width);
      final double cardEdge = (width - cardWidth) / 2;
      final double railRight = FeedTheme.railRightFor(width);
      expect(
        railRight + FeedTheme.railWidth,
        lessThanOrEqualTo(cardEdge + 0.001),
        reason:
            'ширина $width: рейка (right=$railRight, width=44) пересекает '
            'карточку (правый край на $cardEdge от края окна)',
      );
      expect(cardWidth, greaterThan(0));
    }
  });

  test('навигационная рейка не пересекает вертикальную при ≥1200', () {
    for (final double width in <double>[1200, 1280, 1536]) {
      final double? navRight = FeedTheme.navRailRightFor(width);
      expect(navRight, isNotNull, reason: 'ширина $width');
      final double railRight = FeedTheme.railRightFor(width);
      expect(
        navRight! + FeedTheme.navRailWidth,
        lessThanOrEqualTo(railRight + 0.001),
        reason:
            'ширина $width: навигация (right=$navRight) должна быть правее '
            'рейки (right=$railRight)',
      );
    }
    for (final double width in <double>[1000, 1024, 1100]) {
      expect(FeedTheme.navRailRightFor(width), isNull);
    }
  });

  test('телефонный жёлоб рейки сохранён', () {
    for (final double width in <double>[320, 360, 390, 430, 590]) {
      expect(FeedTheme.cardRightFor(width), greaterThanOrEqualTo(44));
      expect(
        FeedTheme.cardLeftFor(width) +
            FeedTheme.cardWidthFor(width) +
            FeedTheme.cardRightFor(width),
        lessThanOrEqualTo(width + 0.001),
        reason: 'карточка и жёлоб влезают в окно $width',
      );
    }
  });
}
