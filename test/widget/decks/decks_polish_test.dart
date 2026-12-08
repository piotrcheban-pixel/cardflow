import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' hide Card;

import 'package:tezo/domain/decks/deck_summary.dart';
import 'package:tezo/l10n/app_localizations.dart';
import 'package:tezo/ui/decks/deck_showcase_card.dart';

import '../../helpers/decks_fakes.dart';
import '../../helpers/pump_app.dart';

/// REDESIGN-04.1: визуальная полировка главной страницы.
///
/// Контракт доработки:
/// * в верхней панели нет дубля создания («+»), создание — «Новая колода»/
///   «Создать колоду»;
/// * подзаголовка с числом колод нет, KPI «Колод» склоняется ICU-плюрализацией;
/// * фильтры на телефоне — компактные чипы по содержимому (REDESIGN-05),
///   все четыре видны, зона ≥ 44;
/// * от строки «КОЛОДЫ» до первой карточки — 20 px (± 4).
void main() {
  Future<void> pumpAt(
    WidgetTester tester,
    Size size, {
    List<DeckSummary>? summaries,
    double textScale = 1,
    bool viaShell = false,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    addTearDown(tester.view.reset);
    final List<DeckSummary> decks =
        summaries ??
        <DeckSummary>[
          makeSummary(
            id: 'deck-1',
            name: 'Электротехника',
            totalCards: 32,
            dueCards: 4,
          ),
        ];
    await tester.pumpWidget(
      viaShell
          ? appWithAppRouter(
              overrides: decksOverrides(
                deckRepository: FakeDeckRepository(summaries: decks),
              ),
              initialLocation: '/',
            )
          : appWithRouter(
              overrides: decksOverrides(
                deckRepository: FakeDeckRepository(summaries: decks),
              ),
              routes: decksRoutes(),
            ),
    );
    await tester.pumpAndSettle();
  }

  List<Rect> chipRects(WidgetTester tester) => <Rect>[
    for (final String name in <String>[
      'all',
      'withNewCards',
      'inProgress',
      'due',
    ])
      tester.getRect(find.byKey(ValueKey<String>('decks-filter-$name'))),
  ];

  testWidgets('верхняя панель без «+»: создание — только «Новая колода»', (
    WidgetTester tester,
  ) async {
    await pumpAt(tester, const Size(390, 844), viaShell: true);
    final AppLocalizations l10n = l10nOf(tester);

    expect(find.byKey(const ValueKey<String>('shell-new-card')), findsNothing);
    // Боковое меню сохранено (бургер на узком экране).
    expect(find.byTooltip(l10n.shellOpenNavTooltip), findsOneWidget);
    final Finder create = find.byKey(const ValueKey<String>('decks-new-deck'));
    expect(create, findsOneWidget);

    // Создание работает и ведёт в тот же диалог.
    await tester.tap(create);
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey<String>('deck-name-submit')),
      findsOneWidget,
    );
    await tester.tap(find.text(l10n.cancel));
    await tester.pumpAndSettle();
  });

  testWidgets('пустое состояние: «+» нет, создание — «Создать колоду»', (
    WidgetTester tester,
  ) async {
    await pumpAt(
      tester,
      const Size(390, 844),
      summaries: const <DeckSummary>[],
      viaShell: true,
    );
    final AppLocalizations l10n = l10nOf(tester);

    expect(find.byKey(const ValueKey<String>('shell-new-card')), findsNothing);
    expect(find.byKey(const ValueKey<String>('decks-new-deck')), findsNothing);
    expect(
      find.byKey(const ValueKey<String>('decks-empty-create')),
      findsOneWidget,
    );
    expect(
      find.widgetWithText(FilledButton, l10n.decksCreateDeckAction),
      findsOneWidget,
    );
  });

  for (final Size size in const <Size>[
    Size(360, 800),
    Size(390, 844),
    Size(430, 932),
  ]) {
    testWidgets('фильтры ${size.width.toInt()} px: одна строка с прокруткой', (
      WidgetTester tester,
    ) async {
      await pumpAt(tester, size);
      expect(tester.takeException(), isNull);
      final List<Rect> rects = chipRects(tester);
      final List<Rect> visualOrder = List<Rect>.of(rects)
        ..sort((Rect a, Rect b) {
          final int byTop = a.top.compareTo(b.top);
          return byTop != 0 ? byTop : a.left.compareTo(b.left);
        });
      expect(visualOrder, rects);
      for (final Rect rect in rects) {
        expect(rect.height, greaterThanOrEqualTo(44), reason: 'зона нажатия');
        expect(rect.width, lessThan(size.width - 40));
      }
      final Finder strip = find.byKey(
        const ValueKey<String>('decks-filter-strip'),
      );
      await tester.drag(strip, const Offset(-1000, 0));
      await tester.pumpAndSettle();
      expect(
        tester
            .getRect(find.byKey(const ValueKey<String>('decks-filter-due')))
            .right,
        lessThanOrEqualTo(size.width - 20 + 0.01),
      );
    });
  }

  for (final Size size in const <Size>[Size(360, 800), Size(390, 844)]) {
    for (final double scale in <double>[1.3, 1.5]) {
      testWidgets(
        'фильтры ${size.width.toInt()} px, кегль ${(scale * 100).round()} %: '
        'без переполнения, лента прокручивается',
        (WidgetTester tester) async {
          await pumpAt(tester, size, textScale: scale);
          expect(tester.takeException(), isNull);
          final Finder strip = find.byKey(
            const ValueKey<String>('decks-filter-strip'),
          );
          await tester.drag(strip, const Offset(-1000, 0));
          await tester.pumpAndSettle();
          for (final String name in <String>[
            'all',
            'withNewCards',
            'inProgress',
            'due',
          ]) {
            expect(
              find.byKey(ValueKey<String>('decks-filter-$name')),
              findsOneWidget,
            );
          }
          expect(
            tester
                .getRect(find.byKey(const ValueKey<String>('decks-filter-due')))
                .right,
            lessThanOrEqualTo(size.width - 20 + 0.01),
          );
          expect(tester.takeException(), isNull);
        },
      );
    }
  }

  testWidgets('от «КОЛОДЫ» до первой карточки — 20 px', (
    WidgetTester tester,
  ) async {
    await pumpAt(tester, const Size(390, 844));
    expect(find.byType(DeckShowcaseCard), findsOneWidget);

    final Rect header = tester.getRect(
      find.byKey(const ValueKey<String>('decks-sort-header')),
    );
    final Rect card = tester.getRect(find.byType(DeckShowcaseCard).first);
    final double gap = card.top - header.bottom;
    expect(gap, greaterThanOrEqualTo(18));
    expect(gap, lessThanOrEqualTo(26), reason: 'ориентир 20–24 px, факт $gap');
  });

  testWidgets('склонение «Колод» в KPI: 1 / 2 / 5', (
    WidgetTester tester,
  ) async {
    for (final int count in <int>[1, 2, 5]) {
      await pumpAt(
        tester,
        const Size(390, 844),
        summaries: <DeckSummary>[
          for (int index = 0; index < count; index++)
            makeSummary(id: 'deck-$index', name: 'Колода $index'),
        ],
      );
      final AppLocalizations l10n = l10nOf(tester);
      expect(
        find.descendant(
          of: find.byKey(const ValueKey<String>('decks-kpi-decks')),
          matching: find.text(l10n.decksMetricDecksLabel(count).toUpperCase()),
        ),
        findsOneWidget,
        reason: '$count колод',
      );
      expect(find.text(l10n.decksSubtitleDecks(count)), findsNothing);
    }
  });
}
