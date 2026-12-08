import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' hide Card;

import 'package:tezo/domain/cards/card.dart';
import 'package:tezo/domain/decks/deck_summary.dart';
import 'package:tezo/l10n/app_localizations.dart';

import '../../helpers/decks_fakes.dart';
import '../../helpers/pump_app.dart';

/// CF-15 (REDESIGN-16, Wave 2): подпись режима «Классический» в листе режимов
/// соответствует экрану — интервалы в Classic B+ убраны (ADR-045), обещать
/// «прогноз интервала» нельзя.
void main() {
  testWidgets('описание Classic: вопрос, ответ и четыре оценки', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      appWithAppRouter(
        overrides: decksOverrides(
          deckRepository: FakeDeckRepository(
            summaries: <DeckSummary>[
              makeSummary(
                id: 'deck-1',
                name: 'Биология клетки',
                totalCards: 9,
                dueCards: 9,
              ),
            ],
          ),
          cardRepository: FakeCardRepository(
            cards: <Card>[
              for (int index = 1; index <= 9; index++)
                makeCard(
                  id: 'card-$index',
                  deckId: 'deck-1',
                  front: 'Вопрос $index',
                  back: 'Ответ $index',
                ),
            ],
          ),
        ),
        initialLocation: '/decks/deck-1',
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey<String>('deck-start-session')));
    await tester.pumpAndSettle();

    final AppLocalizations l10n = l10nOf(tester);
    expect(find.text(l10n.deckStudyModesTitle), findsWidgets);
    expect(find.text(l10n.reviewModeClassicSubtitle), findsOneWidget);
    expect(l10n.reviewModeClassicSubtitle, contains('четыре оценки'));
    expect(l10n.reviewModeClassicSubtitle, isNot(contains('прогноз')));
    expect(tester.takeException(), isNull);
  });
}
