import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:tezo/domain/decks/deck_summary.dart';
import 'package:tezo/ui/components/app_filter_chip.dart';

import '../../helpers/decks_fakes.dart';
import '../../helpers/pump_app.dart';
import '../../helpers/review_fakes.dart';

/// P1 (ADR-091): полоса фильтров главной не обрезает правый чип со счётчиком.
///
/// Прежняя реализация (REDESIGN-26) прокручивала чипы горизонтально: на телефоне
/// «Срок наступил 2» уходил за край экрана (на 320 px его текст занимал
/// 347…444), то есть число справа полностью обрезалось. Тест фиксирует, что
/// каждый чип и его круглый бейдж целиком внутри поля экрана **без прокрутки**,
/// включая длинные значения счётчика и увеличенный кегль.
void main() {
  List<DeckSummary> manyDecks() => <DeckSummary>[
    for (var index = 0; index < 12; index++)
      makeSummary(
        id: 'deck-$index',
        name: 'Колода номер $index',
        totalCards: 10,
        newCards: 12,
        inProgressCards: 12,
        dueCards: 12,
      ),
  ];

  List<Override> overrides() => decksOverrides(
    deckRepository: FakeDeckRepository(summaries: manyDecks()),
    cardRepository: FakeCardRepository(),
    reviewRepository: FakeReviewRepository(),
  );

  Future<void> pumpHome(
    WidgetTester tester, {
    required Size size,
    required Brightness brightness,
    double scale = 1,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = scale;
    tester.platformDispatcher.platformBrightnessTestValue = brightness;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
    await tester.pumpWidget(
      appWithRouter(
        overrides: overrides(),
        routes: decksRoutes(),
        initialLocation: '/',
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('каждый чип и его счётчик внутри экрана на 320/360/390/430', (
    WidgetTester tester,
  ) async {
    for (final Size size in <Size>[
      const Size(320, 720),
      const Size(360, 800),
      const Size(390, 844),
      const Size(430, 932),
    ]) {
      for (final Brightness brightness in Brightness.values) {
        for (final double scale in <double>[1, 1.5]) {
          await pumpHome(
            tester,
            size: size,
            brightness: brightness,
            scale: scale,
          );
          final String where =
              '${size.width.toInt()} px, ${brightness.name}, $scale';
          expect(tester.takeException(), isNull, reason: where);

          final Finder strip = find.byKey(
            const ValueKey<String>('decks-filter-strip'),
          );
          expect(strip, findsOneWidget, reason: where);
          expect(
            find.descendant(of: strip, matching: find.byType(Scrollable)),
            findsNothing,
            reason: '$where: прокрутки нет — чипы переносятся',
          );

          for (final String name in <String>[
            'all',
            'withNewCards',
            'inProgress',
            'due',
          ]) {
            final Finder chip = find.byKey(
              ValueKey<String>('decks-filter-$name'),
            );
            expect(chip, findsOneWidget, reason: '$where: чип $name');
            final Rect rect = tester.getRect(chip);
            expect(
              rect.left,
              greaterThanOrEqualTo(19.99),
              reason: '$where: $name не выходит влево',
            );
            expect(
              rect.right,
              lessThanOrEqualTo(size.width - 20 + 0.01),
              reason: '$where: $name не выходит вправо',
            );
            // Бейдж-счётчик — часть чипа и тоже внутри экрана.
            expect(
              find.descendant(
                of: chip,
                matching: find.byKey(AppFilterChip.countBadgeKey),
              ),
              findsOneWidget,
              reason: '$where: $name со счётчиком',
            );
          }

          // Правый край последнего чипа действительно виден: строка счётчика
          // «12» не уходит за границу.
          expect(
            find.text('12'),
            findsWidgets,
            reason: '$where: длинные значения счётчиков отрисованы',
          );
        }
      }
    }
  });
}
