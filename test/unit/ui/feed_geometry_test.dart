import 'package:flutter_test/flutter_test.dart';

import 'package:tezo/ui/review/feed/feed_theme.dart';

/// ADR-087: вертикальной рейки справа больше нет, карточка строго по центру.
void main() {
  test('карточка центрирована на всех ширинах', () {
    for (final double width in <double>[
      320,
      360,
      390,
      430,
      590,
      600,
      700,
      900,
      1024,
      1280,
      1536,
    ]) {
      final double left = FeedTheme.cardLeftFor(width);
      final double right = FeedTheme.cardRightFor(width);
      final double cardWidth = FeedTheme.cardWidthFor(width);
      expect(left, closeTo(right, 0.001), reason: 'ширина $width: поля равны');
      expect(
        left + cardWidth + right,
        lessThanOrEqualTo(width + 0.001),
        reason: 'ширина $width: карточка помещается',
      );
      if (width < 600) {
        expect(
          left + cardWidth + right,
          closeTo(width, 0.001),
          reason: 'ширина $width: карточка занимает поле по центру',
        );
      }
      expect(cardWidth, greaterThan(0));
    }
  });

  test('навигационная рейка не пересекает центрированную карточку', () {
    for (final double width in <double>[1200, 1280, 1536]) {
      final double? navRight = FeedTheme.navRailRightFor(width);
      expect(navRight, isNotNull, reason: 'ширина $width');
      final double cardWidth = FeedTheme.cardWidthFor(width);
      final double cardLeft = (width - cardWidth) / 2;
      final double cardRightEdge = cardLeft + cardWidth;
      final double navLeft = width - navRight! - FeedTheme.navRailWidth;
      expect(
        navLeft,
        greaterThanOrEqualTo(cardRightEdge - 0.001),
        reason: 'ширина $width: навигация ($navLeft) не поверх карточки',
      );
    }
    for (final double width in <double>[1000, 1024, 1100]) {
      expect(FeedTheme.navRailRightFor(width), isNull);
    }
  });
}
