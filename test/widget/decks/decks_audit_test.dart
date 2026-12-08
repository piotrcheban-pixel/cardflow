import 'package:tezo/domain/decks/deck_summary.dart';
import 'package:tezo/l10n/app_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../helpers/decks_fakes.dart';
import '../../helpers/pump_app.dart';

/// Аудит 1.0 (D17/D18): пустой результат поиска и сообщения о пустой колоде.
void main() {
  Future<void> pumpDecks(
    WidgetTester tester, {
    required FakeDeckRepository repository,
  }) async {
    await tester.pumpWidget(
      appWithRouter(
        overrides: decksOverrides(deckRepository: repository),
        routes: decksRoutes(),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('D17: пустой результат поиска — запрос и «Сбросить поиск»', (
    WidgetTester tester,
  ) async {
    await pumpDecks(
      tester,
      repository: FakeDeckRepository(
        summaries: <DeckSummary>[
          makeSummary(id: 'deck-1', name: 'Ёжики'),
          makeSummary(id: 'deck-2', name: 'История'),
        ],
      ),
    );
    final AppLocalizations l10n = l10nOf(tester);

    // REDESIGN-04: поле поиска видно всегда.
    expect(
      find.byKey(const ValueKey<String>('decks-search-field')),
      findsOneWidget,
    );
    await tester.enterText(
      find.byKey(const ValueKey<String>('decks-search-field')),
      'to',
    );
    await tester.pumpAndSettle();

    expect(find.text(l10n.decksNoResultsForQuery('to')), findsOneWidget);
    expect(find.text(l10n.decksSearchResetAction), findsOneWidget);
    expect(find.text(l10n.decksWelcomeMessage), findsNothing);

    // Пустое состояние может быть ниже сгиба (шапка + баннер провайдера):
    // прокручиваем к действию, как это сделал бы пользователь.
    await tester.ensureVisible(find.text(l10n.decksSearchResetAction));
    await tester.pumpAndSettle();
    await tester.tap(find.text(l10n.decksSearchResetAction));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('История'),
      240,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Ёжики'), findsOneWidget);
    expect(find.text('История'), findsOneWidget);
  });

  testWidgets('D18: пустая колода — одно нейтральное сообщение', (
    WidgetTester tester,
  ) async {
    await pumpDecks(
      tester,
      repository: FakeDeckRepository(
        summaries: <DeckSummary>[makeSummary(id: 'deck-1', name: 'Пустая')],
      ),
    );
    final AppLocalizations l10n = l10nOf(tester);

    expect(find.text(l10n.deckCardsEmpty), findsOneWidget);
    expect(find.text(l10n.deckCardCount(0)), findsNothing);
    expect(find.text(l10n.deckDueCount(0)), findsNothing);
  });
  testWidgets('A1 v2: 390×844 при 150 % (260×562) — без переполнения, '
      'сортировка и вид в меню', (WidgetTester tester) async {
    tester.view.physicalSize = const Size(260, 562);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await pumpDecks(
      tester,
      repository: FakeDeckRepository(
        summaries: <DeckSummary>[makeSummary(id: 'deck-1', name: 'Физика')],
      ),
    );
    expect(tester.takeException(), isNull);

    final Finder menu = find.byKey(
      const ValueKey<String>('decks-controls-menu'),
    );
    expect(menu, findsOneWidget);
    await tester.ensureVisible(menu);
    await tester.pumpAndSettle();
    await tester.tap(find.descendant(of: menu, matching: find.byType(Icon)));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(
      find.byKey(const ValueKey<String>('decks-sort-due')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey<String>('decks-view-list')),
      findsOneWidget,
    );
  });

  testWidgets('A1 v2: 390×844 (логические) — тулбар без переполнения', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await pumpDecks(
      tester,
      repository: FakeDeckRepository(
        summaries: <DeckSummary>[makeSummary(id: 'deck-1', name: 'Физика')],
      ),
    );
    expect(tester.takeException(), isNull);
    expect(find.text('Физика'), findsOneWidget);
  });
}
