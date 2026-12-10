import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' hide Card;

import 'package:tezo/ui/review/feed/feed_index_badge.dart';
import 'package:tezo/ui/review/feed_card_view.dart';
import 'package:tezo/ui/theme/app_typography.dart';

import '../../helpers/pump_app.dart';

/// B1 (orchestration ORCH3): номер карточки в ленте не обрезается.
///
/// Декоративный индекс «01» набран кеглем 62, но жил в строке заголовка
/// высотой 44 px (`FeedTheme.minTouchTarget`) с интерлиньяжем `62 / 62`.
/// Глиф крупного кегля выше строки, поэтому `RenderParagraph` сжимался
/// родителем и обрезался сверху/снизу — на «1», «9» заметнее, при системном
/// кегле 130–150 % сильнее. Тест фиксирует фактическую высоту текста
/// (TextPainter) и равенство ширин цифр.
void main() {
  const List<int> numbers = <int>[1, 9, 99, 100, 999, 1000];

  Future<void> pumpCard(
    WidgetTester tester, {
    required int position,
    double scale = 1,
    Size size = const Size(390, 844),
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      appWithHome(
        overrides: const <Override>[],
        home: MediaQuery(
          data: MediaQueryData(
            size: size,
            textScaler: TextScaler.linear(scale),
          ),
          child: Scaffold(
            body: Center(
              child: SizedBox(
                width: size.width,
                height: size.height - 100,
                child: FeedCardView(
                  front: 'Что такое митохондрия?',
                  back: 'Органелла, синтезирующая АТФ.',
                  revealed: false,
                  position: position,
                  total: 1000,
                  onTap: () {},
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
  }

  /// Высота текста, которую отрисовал бы `RenderParagraph` без ограничений.
  double intrinsicHeight(WidgetTester tester, Finder finder, double scale) {
    final Text text = tester.widget<Text>(finder);
    final TextPainter painter = TextPainter(
      text: TextSpan(text: text.data, style: text.style),
      textDirection: TextDirection.ltr,
      textScaler: TextScaler.linear(scale),
      maxLines: 1,
    )..layout();
    final double height = painter.height;
    painter.dispose();
    return height;
  }

  testWidgets('индекс 1…1000 при 100 %: текст целиком, без клипа и overflow', (
    WidgetTester tester,
  ) async {
    for (final int position in numbers) {
      await pumpCard(tester, position: position);
      expect(tester.takeException(), isNull, reason: 'позиция $position');

      final Finder index = find.byKey(
        const ValueKey<String>('feed-card-index'),
      );
      expect(index, findsOneWidget, reason: 'позиция $position');
      final Rect indexRect = tester.getRect(index);
      final double expected = intrinsicHeight(tester, index, 1);
      expect(
        indexRect.height,
        closeTo(expected, 0.51),
        reason:
            'позиция $position: RenderParagraph сжат контейнером '
            '(${indexRect.height} < $expected) — глиф обрезан',
      );
      // Номер не выходит за карточку ленты.
      final Rect cardRect = tester.getRect(
        find.byKey(const ValueKey<String>('feed-card')),
      );
      expect(indexRect.top, greaterThanOrEqualTo(cardRect.top - 0.5));
      expect(indexRect.bottom, lessThanOrEqualTo(cardRect.bottom + 0.5));
    }
  });

  testWidgets('цифры табличные: ширина не скачет между числами', (
    WidgetTester tester,
  ) async {
    await pumpCard(tester, position: 1);
    final Finder index = find.byKey(const ValueKey<String>('feed-card-index'));
    final Text text = tester.widget<Text>(index);
    expect(
      text.style!.fontFeatures,
      contains(const FontFeature.tabularFigures()),
      reason: 'B1: у индекса должны быть tabular figures',
    );

    // Разная ширина разрядов заставила бы «01» и «99» прыгать по ширине.
    double widthOf(String label) {
      final TextPainter painter = TextPainter(
        text: TextSpan(text: label, style: text.style),
        textDirection: TextDirection.ltr,
        textScaler: TextScaler.linear(1),
        maxLines: 1,
      )..layout();
      final double width = painter.width;
      painter.dispose();
      return width;
    }

    expect(
      widthOf('01'),
      closeTo(widthOf('99'), 0.01),
      reason: 'B1: табличные цифры — одинаковая ширина',
    );
    expect(AppTypography.tabularFigures, isNotEmpty);
  });

  testWidgets('130 % и 150 %: индекс скрыт по Q3 — номер не обрезается вовсе', (
    WidgetTester tester,
  ) async {
    for (final double scale in <double>[1.3, 1.5]) {
      await pumpCard(tester, position: 1000, scale: scale);
      expect(tester.takeException(), isNull, reason: 'кегль $scale');
      expect(
        find.byKey(const ValueKey<String>('feed-card-index')),
        findsNothing,
        reason: 'Q3: декор скрыт при $scale, обрезать нечего',
      );
    }
  });

  // Сам декор в карточке на 130–150 % скрыт (Q3). Но высота строки заголовка
  // считается по TextPainter для любого кегля — проверяем её на самом виджете:
  // если однажды декор снова покажут при крупном кегле, номер не обрежется.
  group('FeedIndexBadge: любой системный кегль', () {
    Future<void> pumpBadge(
      WidgetTester tester, {
      required int position,
      required double scale,
    }) async {
      const Size size = Size(400, 300);
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        appWithHome(
          overrides: const <Override>[],
          home: MediaQuery(
            data: MediaQueryData(
              size: size,
              textScaler: TextScaler.linear(scale),
            ),
            child: Scaffold(
              body: Center(child: FeedIndexBadge(position: position)),
            ),
          ),
        ),
      );
      await tester.pump();
    }

    testWidgets('1…1000 при 100/130/150 %: номер целиком внутри контейнера', (
      WidgetTester tester,
    ) async {
      for (final double scale in <double>[1.0, 1.3, 1.5]) {
        for (final int position in numbers) {
          await pumpBadge(tester, position: position, scale: scale);
          final String reason = 'позиция $position @ $scale';
          expect(tester.takeException(), isNull, reason: reason);

          final Finder text = find.byKey(FeedIndexBadge.textKey);
          final Finder badge = find.byKey(
            const ValueKey<String>('feed-index-badge'),
          );
          expect(text, findsOneWidget, reason: reason);
          expect(badge, findsOneWidget, reason: reason);
          expect(
            find.text(position.toString().padLeft(2, '0')),
            findsOneWidget,
            reason: reason,
          );

          final Rect textRect = tester.getRect(text);
          final Rect badgeRect = tester.getRect(badge);
          final double expected = intrinsicHeight(tester, text, scale);
          expect(
            textRect.height,
            closeTo(expected, 0.51),
            reason: '$reason: номер сжат контейнером',
          );
          expect(
            textRect.top,
            greaterThanOrEqualTo(badgeRect.top - 0.5),
            reason: reason,
          );
          expect(
            textRect.bottom,
            lessThanOrEqualTo(badgeRect.bottom + 0.5),
            reason: reason,
          );
          expect(
            textRect.right,
            lessThanOrEqualTo(badgeRect.right + 0.5),
            reason: reason,
          );
          expect(
            badgeRect.height,
            greaterThanOrEqualTo(expected),
            reason: '$reason: контейнер ниже глифа',
          );
        }
      }
    });
  });
}
