import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' hide Card;

import 'package:tezo/domain/decks/deck_summary.dart';
import 'package:tezo/l10n/app_localizations.dart';
import 'package:tezo/ui/decks/deck_showcase_card.dart';

import '../../helpers/decks_fakes.dart';
import '../../helpers/pump_app.dart';

/// REDESIGN-04: нижний лист «⋯» главной страницы.
///
/// Пункты обязаны быть рабочими: сортировка и вид меняют реальные провайдеры,
/// импорт вызывает существующий `importDeckZip`. Лист — единственный путь к
/// этим действиям, «мёртвых» строк быть не может.
void main() {
  Future<void> pumpDecks(WidgetTester tester) async {
    await tester.pumpWidget(
      appWithRouter(
        overrides: decksOverrides(
          deckRepository: FakeDeckRepository(
            summaries: <DeckSummary>[
              makeSummary(id: 'deck-1', name: 'Испанский', totalCards: 2),
              makeSummary(
                id: 'deck-2',
                name: 'История',
                totalCards: 20,
                dueCards: 3,
              ),
            ],
          ),
          fileGateway: FakeFileGateway()..importPath = null,
        ),
        routes: decksRoutes(),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> openSheet(WidgetTester tester) async {
    await tester.tap(find.byKey(const ValueKey<String>('decks-controls-menu')));
    await tester.pumpAndSettle();
  }

  testWidgets('лист: заголовок, текущие значения и все три группы', (
    WidgetTester tester,
  ) async {
    await pumpDecks(tester);
    final AppLocalizations l10n = l10nOf(tester);
    await openSheet(tester);

    expect(find.text(l10n.decksActionsTitle), findsOneWidget);
    expect(find.text(l10n.decksSortTooltip.toUpperCase()), findsOneWidget);
    expect(find.text(l10n.decksViewTitle.toUpperCase()), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('decks-import')), findsOneWidget);

    final ListTile sortDue = tester.widget<ListTile>(
      find.byKey(const ValueKey<String>('decks-sort-due')),
    );
    expect(sortDue.selected, isTrue);
    final ListTile viewGrid = tester.widget<ListTile>(
      find.byKey(const ValueKey<String>('decks-view-grid')),
    );
    expect(viewGrid.selected, isTrue);
  });

  testWidgets('вид: список применяется и лист закрывается', (
    WidgetTester tester,
  ) async {
    await pumpDecks(tester);
    final AppLocalizations l10n = l10nOf(tester);
    expect(find.byType(DeckShowcaseCard), findsNWidgets(2));

    await openSheet(tester);
    await tester.tap(find.byKey(const ValueKey<String>('decks-view-list')));
    await tester.pumpAndSettle();

    expect(find.text(l10n.decksActionsTitle), findsNothing);
    expect(find.byType(DeckShowcaseCard), findsNothing);
    expect(find.text('Испанский'), findsOneWidget);
    expect(find.text('История'), findsOneWidget);

    // Возврат к сетке — через тот же лист.
    await openSheet(tester);
    await tester.tap(find.byKey(const ValueKey<String>('decks-view-grid')));
    await tester.pumpAndSettle();
    expect(find.byType(DeckShowcaseCard), findsNWidgets(2));
  });

  testWidgets('сортировка по объёму меняет порядок строк', (
    WidgetTester tester,
  ) async {
    await pumpDecks(tester);
    await openSheet(tester);
    await tester.tap(find.byKey(const ValueKey<String>('decks-view-list')));
    await tester.pumpAndSettle();

    await openSheet(tester);
    final ListTile byCards = tester.widget<ListTile>(
      find.byKey(const ValueKey<String>('decks-sort-cards')),
    );
    expect(byCards.selected, isFalse);
    await tester.tap(find.byKey(const ValueKey<String>('decks-sort-cards')));
    await tester.pumpAndSettle();

    // По объёму первой идёт «История» (20 карточек против 2).
    expect(
      tester.getTopLeft(find.text('История')).dy,
      lessThan(tester.getTopLeft(find.text('Испанский')).dy),
    );

    // Выбор сохранён в листе.
    await openSheet(tester);
    final ListTile selected = tester.widget<ListTile>(
      find.byKey(const ValueKey<String>('decks-sort-cards')),
    );
    expect(selected.selected, isTrue);
  });

  testWidgets('импорт: пункт листа вызывает существующий importDeckZip', (
    WidgetTester tester,
  ) async {
    await pumpDecks(tester);
    final AppLocalizations l10n = l10nOf(tester);
    await openSheet(tester);
    await tester.tap(find.byKey(const ValueKey<String>('decks-import')));
    await tester.pumpAndSettle();

    // Пикер вернул null — тот же тихий no-op с сообщением, что и раньше.
    expect(find.text(l10n.deckImportCancelled), findsOneWidget);
    expect(find.text(l10n.decksActionsTitle), findsNothing);
  });
}
