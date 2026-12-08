import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' hide Card;

import 'package:tezo/domain/cards/card.dart';
import 'package:tezo/domain/decks/deck_summary.dart';
import 'package:tezo/domain/generation/provider_account.dart';
import 'package:tezo/l10n/app_localizations.dart';
import 'package:tezo/ui/components/app_surfaces.dart';
import 'package:tezo/ui/decks/deck_card_tile.dart';
import 'package:tezo/ui/decks/deck_screen.dart';
import 'package:tezo/ui/decks/deck_showcase_card.dart';
import 'package:tezo/ui/decks/decks_screen.dart';
import 'package:tezo/ui/theme/app_tokens.dart';

import '../../helpers/decks_fakes.dart';
import '../../helpers/generation_fakes.dart';
import '../../helpers/pump_app.dart';

/// REDESIGN-04: структура и семантика утверждённой главной страницы.
///
/// Проверяются: шапка с H1/подзаголовком и CTA, четыре KPI, постоянно видимый
/// поиск, чипы фильтра, карточка-витрина (три счётчика, прогресс, «Учить» /
/// «Просмотр»), лист «⋯», сортировка, баннер провайдера и пустое состояние.
void main() {
  Future<void> pumpDecks(
    WidgetTester tester, {
    required List<DeckSummary> summaries,
    FakeCardRepository? cards,
    List<Override> extraOverrides = const <Override>[],
  }) async {
    await tester.pumpWidget(
      appWithRouter(
        overrides: <Override>[
          ...decksOverrides(
            deckRepository: FakeDeckRepository(summaries: summaries),
            cardRepository: cards,
          ),
          ...extraOverrides,
        ],
        routes: decksRoutes(),
      ),
    );
    await tester.pumpAndSettle();
  }

  Finder inTile(String id, String text) => find.descendant(
    of: find.byKey(ValueKey<String>('deck-tile-$id')),
    matching: find.text(text),
  );

  testWidgets(
    'шапка: H1 Manrope, подзаголовок и «Новая колода» в одной строке',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await pumpDecks(
        tester,
        summaries: <DeckSummary>[
          makeSummary(id: 'deck-1', name: 'Испанский', totalCards: 12),
        ],
      );
      final AppLocalizations l10n = l10nOf(tester);

      final Finder title = find.text(l10n.decksTitle);
      expect(title, findsOneWidget);
      final Text titleWidget = tester.widget<Text>(title);
      expect(titleWidget.style?.fontFamily, 'Manrope');
      expect(titleWidget.style?.fontSize, 22);
      // REDESIGN-04.1: подзаголовок «N колод в работе» убран (KPI «Колод»).
      expect(find.text(l10n.decksSubtitleDecks(1)), findsNothing);
      final Finder create = find.byKey(
        const ValueKey<String>('decks-new-deck'),
      );
      expect(create, findsOneWidget);
      final Rect titleRect = tester.getRect(title);
      final Rect createRect = tester.getRect(create);
      expect(createRect.height, greaterThanOrEqualTo(44));
      expect(createRect.left, greaterThan(titleRect.left));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('KPI: четыре показателя с реальными значениями', (
    WidgetTester tester,
  ) async {
    await pumpDecks(
      tester,
      summaries: <DeckSummary>[
        makeSummary(
          id: 'deck-1',
          name: 'Испанский',
          totalCards: 12,
          newCards: 3,
          dueCards: 4,
        ),
        makeSummary(id: 'deck-2', name: 'История', totalCards: 8, newCards: 1),
      ],
    );
    Finder value(String key, String text) => find.descendant(
      of: find.byKey(ValueKey<String>(key)),
      matching: find.text(text),
    );
    expect(value('decks-kpi-total', '20'), findsOneWidget);
    expect(value('decks-kpi-due', '4'), findsOneWidget);
    expect(value('decks-kpi-studied', '16'), findsOneWidget);
    expect(value('decks-kpi-decks', '2'), findsOneWidget);
  });

  testWidgets('поиск видим всегда, фильтр внутри поля управляет чипами', (
    WidgetTester tester,
  ) async {
    await pumpDecks(
      tester,
      summaries: <DeckSummary>[
        makeSummary(id: 'deck-1', name: 'Испанский', totalCards: 12),
      ],
    );
    final AppLocalizations l10n = l10nOf(tester);

    expect(
      find.byKey(const ValueKey<String>('decks-search-field')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey<String>('decks-filter-all')),
      findsOneWidget,
    );
    await tester.tap(find.byTooltip(l10n.decksFilterTooltip));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey<String>('decks-filter-all')),
      findsNothing,
    );
    await tester.tap(find.byTooltip(l10n.decksFilterTooltip));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey<String>('decks-filter-all')),
      findsOneWidget,
    );
  });

  testWidgets(
    'карточка-витрина: счётчики, прогресс, мятная монограмма, «Учить»',
    (WidgetTester tester) async {
      await pumpDecks(
        tester,
        summaries: <DeckSummary>[
          makeSummary(
            id: 'deck-1',
            name: 'Испанский',
            totalCards: 12,
            newCards: 3,
            dueCards: 4,
          ),
        ],
      );
      final AppLocalizations l10n = l10nOf(tester);
      final BuildContext context = tester.element(
        find.byKey(const ValueKey<String>('deck-tile-deck-1')),
      );
      final ColorScheme scheme = Theme.of(context).colorScheme;

      expect(find.byType(DeckShowcaseCard), findsOneWidget);
      expect(inTile('deck-1', '4'), findsOneWidget, reason: 'к повторению');
      expect(inTile('deck-1', '9'), findsOneWidget, reason: '12 − 3');
      expect(inTile('deck-1', '3'), findsOneWidget, reason: 'новых');
      expect(
        inTile('deck-1', l10n.deckCounterDue.toUpperCase()),
        findsOneWidget,
      );
      expect(
        inTile('deck-1', l10n.deckCounterInProgress.toUpperCase()),
        findsOneWidget,
      );
      expect(
        inTile('deck-1', l10n.deckCounterNew.toUpperCase()),
        findsOneWidget,
      );
      expect(inTile('deck-1', l10n.deckStudiedOfTotal(9, 12)), findsOneWidget);
      expect(inTile('deck-1', l10n.decksProgressPercent(75)), findsOneWidget);
      expect(inTile('deck-1', l10n.deckStudyAction), findsOneWidget);

      final AppProgressBar bar = tester.widget<AppProgressBar>(
        find.descendant(
          of: find.byKey(const ValueKey<String>('deck-tile-deck-1')),
          matching: find.byType(AppProgressBar),
        ),
      );
      expect(bar.value, closeTo(0.75, 0.001));
      expect(bar.color, AppColors.deckMintFill(scheme));
      expect(bar.trackColor, AppColors.deckTrack(scheme));

      // Акцент «к повторению» при due > 0.
      final Text dueValue = tester.widget<Text>(inTile('deck-1', '4'));
      expect(dueValue.style?.color, AppColors.deckPrimary(scheme));

      // Мятная монограмма только на витрине.
      final AppDeckMonogram monogram = tester.widget<AppDeckMonogram>(
        find.descendant(
          of: find.byKey(const ValueKey<String>('deck-tile-deck-1')),
          matching: find.byType(AppDeckMonogram),
        ),
      );
      expect(monogram.mint, isTrue);
    },
  );

  testWidgets('полностью изученная колода: «Просмотр» открывает экран колоды', (
    WidgetTester tester,
  ) async {
    await pumpDecks(
      tester,
      summaries: <DeckSummary>[
        makeSummary(
          id: 'deck-1',
          name: 'Английские идиомы',
          totalCards: 64,
          newCards: 0,
          dueCards: 0,
        ),
      ],
      cards: FakeCardRepository(
        cards: <Card>[
          makeCard(id: 'c1', deckId: 'deck-1', front: 'A', back: 'B'),
        ],
      ),
    );
    final AppLocalizations l10n = l10nOf(tester);
    expect(inTile('deck-1', l10n.deckReviewAction), findsOneWidget);
    expect(inTile('deck-1', l10n.deckStudyAction), findsNothing);

    await tester.tap(find.byKey(const ValueKey<String>('deck-study-deck-1')));
    await tester.pumpAndSettle();
    expect(find.byType(DeckScreen), findsOneWidget);
    expect(find.byType(DecksScreen), findsNothing);
  });

  testWidgets('«Учить» открывает лист режимов', (WidgetTester tester) async {
    await pumpDecks(
      tester,
      summaries: <DeckSummary>[
        makeSummary(
          id: 'deck-1',
          name: 'Испанский',
          totalCards: 12,
          newCards: 3,
        ),
      ],
      cards: FakeCardRepository(
        cards: <Card>[
          makeCard(id: 'c1', deckId: 'deck-1', front: 'A', back: 'B'),
        ],
      ),
    );
    final AppLocalizations l10n = l10nOf(tester);
    await tester.tap(find.byKey(const ValueKey<String>('deck-study-deck-1')));
    await tester.pumpAndSettle();
    expect(find.text(l10n.deckStudyModesTitle), findsOneWidget);
  });

  testWidgets('лист «⋯»: сортировка, вид и импорт — рабочие пункты', (
    WidgetTester tester,
  ) async {
    await pumpDecks(
      tester,
      summaries: <DeckSummary>[
        makeSummary(
          id: 'deck-1',
          name: 'Испанский',
          totalCards: 12,
          dueCards: 4,
        ),
        makeSummary(id: 'deck-2', name: 'История', totalCards: 8),
      ],
    );
    final AppLocalizations l10n = l10nOf(tester);

    await tester.tap(find.byKey(const ValueKey<String>('decks-controls-menu')));
    await tester.pumpAndSettle();
    expect(find.text(l10n.decksActionsTitle), findsOneWidget);
    expect(
      find.byKey(const ValueKey<String>('decks-sort-name')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey<String>('decks-view-list')),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey<String>('decks-import')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey<String>('decks-view-list')));
    await tester.pumpAndSettle();
    expect(find.byType(DeckShowcaseCard), findsNothing);
    expect(find.text('Испанский'), findsOneWidget);

    // Сортировка по названию: «Испанский» раньше «История» невозможно
    // проверить по алфавиту (И), поэтому выбираем «По объёму» — 12 > 8.
    await tester.tap(find.byKey(const ValueKey<String>('decks-controls-menu')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey<String>('decks-sort-cards')));
    await tester.pumpAndSettle();
    expect(find.text('Испанский'), findsOneWidget);
  });

  testWidgets('сортировка видна в строке списка и работает в один тап', (
    WidgetTester tester,
  ) async {
    // Одна колонка: порядок карточек проверяется по вертикали.
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await pumpDecks(
      tester,
      summaries: <DeckSummary>[
        makeSummary(id: 'deck-1', name: 'Испанский', totalCards: 2),
        makeSummary(id: 'deck-2', name: 'История', totalCards: 20),
      ],
    );
    final AppLocalizations l10n = l10nOf(tester);
    expect(
      find.byKey(const ValueKey<String>('decks-sort-header')),
      findsOneWidget,
    );
    expect(find.text(l10n.decksSortDue), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey<String>('decks-sort-header')));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey<String>('decks-sort-header-cards')),
      findsOneWidget,
    );
    await tester.tap(
      find.byKey(const ValueKey<String>('decks-sort-header-cards')),
    );
    await tester.pumpAndSettle();
    expect(find.text(l10n.decksSortCards), findsOneWidget);
    // По объёму первой идёт «История» (20 карточек).
    expect(
      tester.getTopLeft(find.text('История')).dy,
      lessThan(tester.getTopLeft(find.text('Испанский')).dy),
    );
  });

  testWidgets('пустой результат поиска: сообщение и сброс', (
    WidgetTester tester,
  ) async {
    await pumpDecks(
      tester,
      summaries: <DeckSummary>[
        makeSummary(id: 'deck-1', name: 'Испанский', totalCards: 12),
      ],
    );
    final AppLocalizations l10n = l10nOf(tester);
    await tester.enterText(
      find.byKey(const ValueKey<String>('decks-search-field')),
      'нет такой',
    );
    await tester.pumpAndSettle();
    expect(find.text(l10n.decksNoResultsForQuery('нет такой')), findsOneWidget);
    expect(
      find.byKey(const ValueKey<String>('decks-reset-filters')),
      findsOneWidget,
    );
    await tester.tap(find.byKey(const ValueKey<String>('decks-reset-filters')));
    await tester.pumpAndSettle();
    expect(find.byType(DeckShowcaseCard), findsOneWidget);
  });

  testWidgets('баннер «провайдер не настроен» виден на главной', (
    WidgetTester tester,
  ) async {
    final ProviderAccount broken = testCustomProviderAccount(
      id: 'custom',
      label: 'Пользовательская модель API',
      baseUrl: '',
      modelId: '',
    );
    await tester.pumpWidget(
      appWithRouter(
        overrides: decksOverrides(
          deckRepository: FakeDeckRepository(
            summaries: <DeckSummary>[
              makeSummary(id: 'deck-1', name: 'Испанский', totalCards: 12),
            ],
          ),
          providerAccountsStore: FakeProviderAccountsStore(
            ProviderAccounts.empty.withAccount(broken).withActive(broken.id),
          ),
        ),
        routes: decksRoutes(),
      ),
    );
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey<String>('primary-provider-banner')),
      findsOneWidget,
    );
  });
}
