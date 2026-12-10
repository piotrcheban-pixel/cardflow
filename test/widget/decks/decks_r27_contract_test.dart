import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' hide Card;

import 'package:tezo/domain/decks/deck_summary.dart';
import 'package:tezo/ui/components/app_filter_chip.dart';
import 'package:tezo/ui/theme/app_tokens.dart';

import '../../helpers/decks_fakes.dart';
import '../../helpers/pump_app.dart';
import '../../helpers/test_fonts.dart';

/// REDESIGN-27: счётчики фильтров главной — настоящие круги.
///
/// Тест идёт по production-проводке (`appWithAppRouter` + `DecksScreen` +
/// `DeckFilterStrip` + `AppFilterChip`), а не по отдельному helper: проверяется
/// фактическая геометрия бейджа в дереве виджетов при 100 % и 150 %,
/// в выбранном/невыбранном состоянии и после перестроения layout.
void main() {
  setUpAll(loadTestFonts);

  const List<String> filterNames = <String>[
    'all',
    'withNewCards',
    'inProgress',
    'due',
  ];

  Finder chip(String name) =>
      find.byKey(ValueKey<String>('decks-filter-$name'));

  Finder badge(String name) => find.descendant(
    of: chip(name),
    matching: find.byKey(AppFilterChip.countBadgeKey),
  );

  Rect chipVisual(WidgetTester tester, String name) => tester.getRect(
    find.descendant(of: chip(name), matching: find.byType(AnimatedContainer)),
  );

  List<DeckSummary> fiveDecks() => <DeckSummary>[
    makeSummary(
      id: 'd1',
      name: 'История России',
      totalCards: 120,
      newCards: 40,
      inProgressCards: 80,
      dueCards: 25,
    ),
    makeSummary(
      id: 'd2',
      name: 'Органическая химия',
      totalCards: 20,
      newCards: 20,
      inProgressCards: 0,
      dueCards: 0,
    ),
    makeSummary(
      id: 'd3',
      name: 'Квантовая механика',
      totalCards: 48,
      newCards: 28,
      inProgressCards: 20,
      dueCards: 12,
    ),
    makeSummary(
      id: 'd4',
      name: 'Электротехника',
      totalCards: 32,
      newCards: 28,
      inProgressCards: 4,
      dueCards: 4,
    ),
    makeSummary(
      id: 'd5',
      name: 'Английские идиомы',
      totalCards: 64,
      newCards: 0,
      inProgressCards: 64,
      dueCards: 0,
    ),
  ];

  Future<void> pumpHome(
    WidgetTester tester, {
    Size size = const Size(360, 800),
    double textScale = 1,
  }) async {
    final double dpr = size.width >= 800 ? 1 : 2;
    tester.view.physicalSize = size * dpr;
    tester.view.devicePixelRatio = dpr;
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      appWithAppRouter(
        overrides: decksOverrides(
          deckRepository: FakeDeckRepository(summaries: fiveDecks()),
        ),
        initialLocation: '/',
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('360×800: четыре круга 24 px, выбранный и невыбранные', (
    WidgetTester tester,
  ) async {
    await pumpHome(tester);
    expect(tester.takeException(), isNull);

    final ColorScheme scheme = Theme.of(tester.element(chip('all')))
        .colorScheme;
    const Map<String, String> counts = <String, String>{
      'all': '5',
      'withNewCards': '4',
      'inProgress': '4',
      'due': '3',
    };

    for (final String name in filterNames) {
      expect(badge(name), findsOneWidget, reason: name);
      final Rect badgeRect = tester.getRect(badge(name));
      final Rect chipRect = chipVisual(tester, name);

      expect(
        badgeRect.width,
        closeTo(badgeRect.height, 0.5),
        reason: '$name: овал ${badgeRect.width} × ${badgeRect.height}',
      );
      expect(badgeRect.width, closeTo(24, 0.5), reason: name);
      expect(
        badgeRect.height,
        lessThan(chipRect.height - 2),
        reason: '$name: бейдж растянут по высоте чипа',
      );
      expect(
        badgeRect.center.dy,
        closeTo(chipRect.center.dy, 0.5),
        reason: '$name: бейдж не по центру чипа',
      );

      final BoxDecoration decoration =
          tester
                  .widget<DecoratedBox>(
                    find.descendant(
                      of: badge(name),
                      matching: find.byType(DecoratedBox),
                    ),
                  )
                  .decoration
              as BoxDecoration;
      expect(decoration.shape, BoxShape.circle, reason: name);
      expect(decoration.color, AppColors.deckSurface(scheme), reason: name);

      // Число не обрезано и стоит по центру круга.
      final Finder number = find.descendant(
        of: badge(name),
        matching: find.text(counts[name]!),
      );
      expect(number, findsOneWidget, reason: name);
      final Rect numberRect = tester.getRect(number);
      expect(numberRect.center.dx, closeTo(badgeRect.center.dx, 0.5));
      expect(numberRect.center.dy, closeTo(badgeRect.center.dy, 0.5));
      expect(numberRect.width, lessThanOrEqualTo(badgeRect.width));

      final Text text = tester.widget<Text>(number);
      expect(
        text.style?.color,
        name == 'all'
            ? AppColors.deckPrimary(scheme)
            : AppColors.deckTextSecondary(scheme),
        reason: name,
      );
    }
  });

  testWidgets('360×800: выбор фильтра не деформирует счётчики', (
    WidgetTester tester,
  ) async {
    await pumpHome(tester);
    final List<Rect> before = <Rect>[
      for (final String name in filterNames) tester.getRect(badge(name)),
    ];

    await tester.tap(chip('inProgress'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    for (int index = 0; index < filterNames.length; index++) {
      final String name = filterNames[index];
      final Rect badgeRect = tester.getRect(badge(name));
      final Rect chipRect = chipVisual(tester, name);
      expect(
        badgeRect.width,
        closeTo(badgeRect.height, 0.5),
        reason: 'после выбора $name бейдж перестал быть кругом',
      );
      expect(
        badgeRect.width,
        closeTo(before[index].width, 0.5),
        reason: 'диаметр $name изменился при выборе',
      );
      expect(
        badgeRect.center.dy,
        closeTo(chipRect.center.dy, 0.5),
        reason: '$name: центрирование сбилось после выбора',
      );
    }

    // Логика фильтрации не изменилась: выбранный чип скрывает колоду без
    // карточек в процессе.
    expect(find.text('Органическая химия'), findsNothing);
  });

  testWidgets(
    '320×720 @150 %: круги растут, чипы переносятся и видны целиком',
    (WidgetTester tester) async {
      await pumpHome(tester, size: const Size(320, 720), textScale: 1.5);
      expect(tester.takeException(), isNull);

      for (final String name in filterNames) {
        final Rect badgeRect = tester.getRect(badge(name));
        final Rect chipRect = chipVisual(tester, name);
        expect(
          badgeRect.width,
          closeTo(badgeRect.height, 0.5),
          reason: '150 %: $name деформирован',
        );
        expect(
          badgeRect.width,
          greaterThan(24),
          reason: '150 %: $name не вырос вместе с текстом',
        );
        expect(
          badgeRect.center.dy,
          closeTo(chipRect.center.dy, 0.5),
          reason: '150 %: $name не по центру чипа',
        );
      }

      // ADR-091: чипы переносятся, а не прокручиваются; каждый виден целиком.
      final Finder strip = find.byKey(
        const ValueKey<String>('decks-filter-strip'),
      );
      expect(strip, findsOneWidget);
      expect(
        find.descendant(of: strip, matching: find.byType(Scrollable)),
        findsNothing,
        reason: 'полоса фильтров не прокручивается',
      );
      for (final String name in <String>[
        'all',
        'withNewCards',
        'inProgress',
        'due',
      ]) {
        final Rect rect = tester.getRect(chip(name));
        expect(
          rect.right,
          lessThanOrEqualTo(320 - 20 + 0.01),
          reason: '$name: чип внутри поля на 320 px',
        );
      }
      final Rect chipTop = tester.getRect(chip('all'));
      expect(
        chipTop.height,
        lessThan(60),
        reason: 'чип не должен раздуваться из-за бейджа',
      );

      expect(badge('due'), findsOneWidget);
      final Rect dueBadge = tester.getRect(badge('due'));
      expect(dueBadge.width, closeTo(dueBadge.height, 0.5));
    },
  );

  testWidgets('390→320 px: перестроение layout не делает бейдж овалом', (
    WidgetTester tester,
  ) async {
    await pumpHome(tester, size: const Size(390, 844));
    final Rect before = tester.getRect(badge('all'));
    expect(before.width, closeTo(before.height, 0.5));

    tester.view.physicalSize = const Size(320, 720) * 2;
    await tester.pumpAndSettle();

    final Rect after = tester.getRect(badge('all'));
    expect(
      after.width,
      closeTo(after.height, 0.5),
      reason: 'после resize бейдж стал овалом',
    );
    expect(after.width, closeTo(before.width, 0.5));
  });

  testWidgets('1280×800: desktop-лента сохраняет круглые счётчики', (
    WidgetTester tester,
  ) async {
    await pumpHome(tester, size: const Size(1280, 800));
    expect(tester.takeException(), isNull);

    for (final String name in filterNames) {
      final Rect badgeRect = tester.getRect(badge(name));
      expect(badgeRect.width, closeTo(badgeRect.height, 0.5), reason: name);
      expect(badgeRect.width, closeTo(24, 0.5), reason: name);
      expect(
        badgeRect.height,
        lessThan(AppFilterChip.height),
        reason: '$name: бейдж растянут до высоты чипа',
      );
    }
  });
}
