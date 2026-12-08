import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' hide Card;

import 'package:tezo/domain/decks/deck_summary.dart';
import 'package:tezo/l10n/app_localizations.dart';
import 'package:tezo/ui/decks/deck_showcase_card.dart';

import '../../helpers/decks_fakes.dart';
import '../../helpers/pump_app.dart';

/// REDESIGN-04: адаптивность главной страницы.
///
/// Матрица задания: 360 × 800, 390 × 844, 430 × 932; системный кегль 130 % и
/// 150 %; одна и шесть колод; длинное имя; большие значения статистики.
/// Тесты ловят переполнения и проверяют доступность ключевых элементов.
void main() {
  Future<void> pumpAt(
    WidgetTester tester,
    Size size, {
    double textScale = 1,
    List<DeckSummary>? summaries,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      appWithRouter(
        overrides: decksOverrides(
          deckRepository: FakeDeckRepository(
            summaries:
                summaries ??
                <DeckSummary>[
                  makeSummary(
                    id: 'deck-1',
                    name: 'Электротехника',
                    totalCards: 32,
                    newCards: 28,
                    dueCards: 4,
                  ),
                ],
          ),
        ),
        routes: decksRoutes(),
      ),
    );
    await tester.pumpAndSettle();
  }

  for (final Size size in const <Size>[
    Size(360, 800),
    Size(390, 844),
    Size(430, 932),
  ]) {
    testWidgets(
      '${size.width.toInt()}×${size.height.toInt()}: без переполнений, '
      'витрина и кнопка целиком в экране',
      (WidgetTester tester) async {
        await pumpAt(tester, size);
        expect(tester.takeException(), isNull);

        final Finder create = find.byKey(
          const ValueKey<String>('decks-new-deck'),
        );
        expect(create, findsOneWidget);
        final Rect createRect = tester.getRect(create);
        expect(createRect.left, greaterThanOrEqualTo(0));
        expect(createRect.right, lessThanOrEqualTo(size.width));

        await tester.scrollUntilVisible(
          find.byKey(const ValueKey<String>('deck-study-deck-1')),
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();
        final Rect study = tester.getRect(
          find.byKey(const ValueKey<String>('deck-study-deck-1')),
        );
        expect(study.right, lessThanOrEqualTo(size.width));
        expect(study.height, greaterThanOrEqualTo(44));
        expect(tester.takeException(), isNull);
      },
    );
  }

  for (final double scale in <double>[1.3, 1.5]) {
    testWidgets('390×844 при кегле ${(scale * 100).round()} %: без overflow, '
        'метрики перестраиваются, CTA доступен', (WidgetTester tester) async {
      await pumpAt(tester, const Size(390, 844), textScale: scale);
      expect(tester.takeException(), isNull);

      // При кегле ≥ 130 % блок обучения встаёт над метриками: due выше
      // «Всего карточек», значения не теряются.
      final Rect due = tester.getRect(
        find.byKey(const ValueKey<String>('decks-global-study')),
      );
      final Rect total = tester.getRect(
        find.byKey(const ValueKey<String>('decks-kpi-total')),
      );
      expect(due.top, lessThan(total.top));
      expect(find.text('4'), findsWidgets);

      await tester.scrollUntilVisible(
        find.byKey(const ValueKey<String>('deck-study-deck-1')),
        300,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      final AppLocalizations l10n = l10nOf(tester);
      expect(find.text(l10n.deckStudyAction), findsWidgets);
    });
  }

  testWidgets(
    '360×800 при кегле 150 %: кнопка-иконка и заголовок без обрезки',
    (WidgetTester tester) async {
      await pumpAt(tester, const Size(360, 800), textScale: 1.5);
      expect(tester.takeException(), isNull);
      final Finder create = find.byKey(
        const ValueKey<String>('decks-new-deck'),
      );
      expect(create, findsOneWidget);
      expect(tester.getRect(create).width, lessThanOrEqualTo(48));
      final Text title = tester.widget<Text>(
        find.text(l10nOf(tester).decksTitle),
      );
      expect(title.maxLines, isNull);
      expect(title.overflow, TextOverflow.visible);
    },
  );

  testWidgets('длинное название: полное имя, карточка растёт по высоте', (
    WidgetTester tester,
  ) async {
    const String longName =
        'Очень длинное название колоды про электромагнитные переходные '
        'процессы в трёхфазных цепях переменного тока';
    await pumpAt(
      tester,
      const Size(390, 844),
      summaries: <DeckSummary>[
        makeSummary(id: 'deck-1', name: longName, totalCards: 32, dueCards: 4),
      ],
    );
    expect(tester.takeException(), isNull);
    final Finder name = find.text(longName);
    expect(name, findsOneWidget);
    final Text widget = tester.widget<Text>(name);
    expect(widget.maxLines, isNull);
    expect(widget.overflow, isNot(TextOverflow.ellipsis));
    expect(
      tester.getRect(find.byType(DeckShowcaseCard)).height,
      greaterThan(127),
    );
  });

  testWidgets('большие значения статистики не ломают строку метрик', (
    WidgetTester tester,
  ) async {
    await pumpAt(
      tester,
      const Size(390, 844),
      summaries: <DeckSummary>[
        makeSummary(
          id: 'deck-1',
          name: 'Электротехника',
          totalCards: 12345,
          newCards: 6000,
          dueCards: 999,
        ),
      ],
    );
    expect(tester.takeException(), isNull);
    expect(find.byType(DeckShowcaseCard), findsOneWidget);
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey<String>('deck-study-deck-1')),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('шесть колод: список прокручивается до последней карточки', (
    WidgetTester tester,
  ) async {
    await pumpAt(
      tester,
      const Size(390, 844),
      summaries: <DeckSummary>[
        for (int index = 0; index < 6; index++)
          makeSummary(
            id: 'deck-$index',
            name: 'Колода $index',
            totalCards: 10 + index,
            dueCards: index,
          ),
      ],
    );
    expect(tester.takeException(), isNull);
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey<String>('deck-study-deck-5')),
      400,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    final Rect last = tester.getRect(
      find.byKey(const ValueKey<String>('deck-study-deck-5')),
    );
    expect(last.bottom, lessThanOrEqualTo(844));
    expect(tester.takeException(), isNull);
  });

  testWidgets('десктоп-смоук 1280×800: три колонки без переполнения', (
    WidgetTester tester,
  ) async {
    await pumpAt(
      tester,
      const Size(1280, 800),
      summaries: <DeckSummary>[
        for (int index = 0; index < 4; index++)
          makeSummary(
            id: 'deck-$index',
            name: 'Колода $index',
            totalCards: 10 + index,
          ),
      ],
    );
    expect(tester.takeException(), isNull);
    expect(find.byType(DeckShowcaseCard), findsNWidgets(4));
  });
}
