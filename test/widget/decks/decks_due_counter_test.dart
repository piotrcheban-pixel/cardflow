import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart' hide Card;

import 'package:tezo/domain/decks/deck_summary.dart';

import '../../helpers/decks_fakes.dart';
import '../../helpers/pump_app.dart';
import '../../helpers/review_fakes.dart';

/// P1 (ADR-094): верхний декоративный счётчик «N к повторению».
///
/// Прежняя реализация держала капсулу фиксированной шириной 108 px и рисовала
/// иконку `Positioned` **поверх** числа: при 4–6 цифрах последние цифры уходили
/// под иконку и обрезались `Material(clipBehavior: antiAlias)`. Тест фиксирует
/// геометрию: число целиком внутри капсулы и не пересекается с иконкой — на
/// всех ширинах, кеглях и крайних значениях счётчика.
void main() {
  List<Override> overrides(int dueCards) => decksOverrides(
    deckRepository: FakeDeckRepository(
      summaries: <DeckSummary>[
        makeSummary(
          id: 'deck-1',
          name: 'Колода',
          totalCards: 123456,
          newCards: 4321,
          dueCards: dueCards,
        ),
      ],
    ),
    cardRepository: FakeCardRepository(),
    reviewRepository: FakeReviewRepository(),
  );

  Future<void> pump(WidgetTester tester, int dueCards, Size size) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      appWithRouter(
        overrides: overrides(dueCards),
        routes: decksRoutes(),
        initialLocation: '/',
      ),
    );
    await tester.pumpAndSettle();
  }

  const List<int> values = <int>[0, 1, 12, 123, 1234, 12345, 123456];
  const List<Size> sizes = <Size>[
    Size(320, 720),
    Size(360, 800),
    Size(390, 844),
    Size(430, 932),
    Size(620, 900),
    Size(800, 900),
  ];

  for (final Size size in sizes) {
    for (final double scale in <double>[1, 1.15, 1.3, 1.5]) {
      testWidgets('${size.width.toInt()} px × ${(scale * 100).round()} %: '
          'число целиком видно и не под иконкой', (WidgetTester tester) async {
        tester.platformDispatcher.textScaleFactorTestValue = scale;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        for (final int value in values) {
          await pump(tester, value, size);
          final String where =
              '${size.width.toInt()}×${(scale * 100).round()}% value=$value';
          expect(tester.takeException(), isNull, reason: where);

          final Finder capsule = find.byKey(
            const ValueKey<String>('decks-kpi-due'),
          );
          final Finder number = find.byKey(
            const ValueKey<String>('decks-kpi-due-value'),
          );
          expect(capsule, findsOneWidget, reason: where);
          expect(number, findsOneWidget, reason: where);

          final Rect capsuleRect = tester.getRect(capsule);
          final Rect numberRect = tester.getRect(number);
          expect(
            numberRect.left,
            greaterThanOrEqualTo(capsuleRect.left - 0.5),
            reason: '$where: число не выходит влево',
          );
          expect(
            numberRect.right,
            lessThanOrEqualTo(capsuleRect.right + 0.5),
            reason: '$where: число не выходит вправо за капсулу',
          );

          final Iterable<Element> icons = find
              .descendant(of: capsule, matching: find.byType(Icon))
              .evaluate();
          expect(icons, isNotEmpty, reason: '$where: иконка на месте');
          for (final Element element in icons) {
            final Rect iconRect = tester.getRect(
              find.byElementPredicate((Element candidate) {
                return candidate == element;
              }),
            );
            expect(
              numberRect.overlaps(iconRect),
              isFalse,
              reason:
                  '$where: число не пересекается с иконкой '
                  '($numberRect vs $iconRect)',
            );
          }

          // Число отрисовано в локализованном формате — все цифры на месте.
          expect(
            find.descendant(
              of: capsule,
              matching: find.text(
                NumberFormat.decimalPattern('ru').format(value),
              ),
            ),
            findsOneWidget,
            reason: where,
          );
          expect(tester.takeException(), isNull, reason: where);
        }
      });
    }
  }
}
