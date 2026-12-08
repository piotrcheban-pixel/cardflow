// SM-012 · Точка входа «Подбор пар»: лист режимов не обещает игру,
// в которой приостановленные карточки не участвуют (ADR-033).
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' hide Card;

import 'package:tezo/domain/cards/card.dart';
import 'package:tezo/domain/decks/deck_summary.dart';
import 'package:tezo/l10n/app_localizations.dart';

import '../../helpers/decks_fakes.dart';
import '../../helpers/pump_app.dart';

List<Card> _cards({int count = 6, int? suspendedIndex}) {
  return <Card>[
    for (var index = 0; index < count; index++)
      makeCard(
        id: 'card-$index',
        deckId: 'deck-1',
        front: 'Вопрос $index',
        back: 'Ответ $index',
        suspended: index == suspendedIndex,
      ),
  ];
}

Future<void> _openModesSheet(
  WidgetTester tester, {
  required List<Card> cards,
}) async {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    appWithAppRouter(
      overrides: decksOverrides(
        deckRepository: FakeDeckRepository(
          summaries: <DeckSummary>[
            makeSummary(
              id: 'deck-1',
              name: 'Биология клетки',
              totalCards: cards.length,
              dueCards: cards.length,
              newCards: cards.length,
            ),
          ],
        ),
        cardRepository: FakeCardRepository(cards: cards),
      ),
      initialLocation: '/decks/deck-1',
    ),
  );
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(const ValueKey<String>('deck-start-session')));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('шесть карточек с одной приостановленной — режим недоступен', (
    WidgetTester tester,
  ) async {
    await _openModesSheet(tester, cards: _cards(suspendedIndex: 2));
    final AppLocalizations l10n = l10nOf(tester);

    final ListTile matchTile = tester.widget<ListTile>(
      find.byKey(const ValueKey<String>('review-mode-match')),
    );
    final Finder matchMode = find.byKey(
      const ValueKey<String>('review-mode-match'),
    );
    expect(
      matchTile.enabled,
      isFalse,
      reason: 'играбельных карточек пять, а не шесть',
    );
    expect(
      find.descendant(
        of: matchMode,
        matching: find.textContaining(l10n.studyModeMatchNotEnough),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: matchMode,
        matching: find.textContaining(l10n.studyModeAvailableCount(5)),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: matchMode,
        matching: find.textContaining(l10n.studyModeAvailableCount(6)),
      ),
      findsNothing,
    );
  });

  testWidgets('семь карточек с одной приостановленной — режим доступен', (
    WidgetTester tester,
  ) async {
    await _openModesSheet(tester, cards: _cards(count: 7, suspendedIndex: 6));
    final AppLocalizations l10n = l10nOf(tester);

    final ListTile matchTile = tester.widget<ListTile>(
      find.byKey(const ValueKey<String>('review-mode-match')),
    );
    final Finder matchMode = find.byKey(
      const ValueKey<String>('review-mode-match'),
    );
    expect(matchTile.enabled, isTrue);
    expect(
      find.descendant(
        of: matchMode,
        matching: find.textContaining(l10n.studyModeMatchSubtitle),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: matchMode,
        matching: find.textContaining(l10n.studyModeAvailableCount(6)),
      ),
      findsOneWidget,
    );
  });
}
