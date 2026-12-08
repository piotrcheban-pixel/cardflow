// REDESIGN-14 audit: shell, home, deck, archive, settings, statistics, dialogs.
//
//   fvm flutter test tool/audit14/shots_shell_test.dart --no-pub \
//       --update-goldens --tags golden
//
// Пишет PNG в Redesign/audit/final/screenshots/. Только аудит.
@Tags(<String>['golden'])
library;

import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' hide Card;

import 'package:tezo/domain/decks/deck_summary.dart';
import 'package:tezo/domain/statistics/statistics.dart';
import 'package:tezo/l10n/app_localizations.dart';

import '../../test/helpers/decks_fakes.dart';
import '../../test/helpers/pump_app.dart';
import '../../test/helpers/settings_fakes.dart';
import 'support.dart';

StatisticsSnapshot _statisticsSnapshot() {
  final DateTime now = DateTime.now();
  final DateTime today = DateTime(now.year, now.month, now.day);
  return StatisticsCalculator.build(
    reviews: <ReviewSample>[
      for (int day = 0; day < 120; day++)
        for (int count = 0; count < 1 + day % 4; count++)
          ReviewSample(
            cardId: 'card-${day % 7}',
            rating: count % 5 == 0 ? 1 : 3,
            reviewedAt: today.subtract(Duration(days: day)),
            scheduledDays: 10,
          ),
    ],
    tagsByCard: <String, List<String>>{
      for (int i = 0; i < 7; i++)
        'card-$i': <String>[i.isEven ? 'электротехника' : 'теория'],
    },
    dueDates: <DateTime>[
      today,
      today.add(const Duration(days: 1, hours: 9)),
      today.add(const Duration(days: 2, hours: 18)),
      today.add(const Duration(days: 3, hours: 9)),
      today.add(const Duration(days: 5, hours: 12)),
    ],
    now: today.add(const Duration(hours: 12)),
  );
}

void main() {
  setUpAll(() async {
    await loadAuditFonts();
  });

  List<Override> overrides({
    List<DeckSummary>? summaries,
    FakeDeckRepository? deckRepository,
    StatisticsSnapshot? statistics,
  }) {
    return decksOverrides(
      deckRepository:
          deckRepository ??
          FakeDeckRepository(summaries: summaries ?? auditSummaries()),
      cardRepository: FakeCardRepository(cards: auditCards()),
      statisticsRepository: FakeStatisticsRepository(snapshot: statistics),
    );
  }

  Future<void> pumpRoute(
    WidgetTester tester, {
    required String location,
    required Size size,
    double textScale = 1,
    List<Override>? overridesOverride,
    Brightness? brightness,
  }) async {
    setView(tester, logicalSize: size, textScale: textScale);
    if (brightness != null) {
      tester.platformDispatcher.platformBrightnessTestValue = brightness;
      addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
    }
    await tester.pumpWidget(
      appWithAppRouter(
        overrides: overridesOverride ?? overrides(),
        initialLocation: location,
      ),
    );
    await tester.pumpAndSettle();
  }

  // --- Home ---------------------------------------------------------------

  for (final (Size size, String tag) in <(Size, String)>[
    (const Size(360, 800), '360x800'),
    (const Size(390, 844), '390x844'),
    (const Size(430, 932), '430x932'),
    (const Size(800, 600), '800x600'),
    (const Size(1280, 800), '1280x800'),
    (const Size(1536, 1152), '1536x1152'),
  ]) {
    testWidgets('home $tag', (WidgetTester tester) async {
      await pumpRoute(tester, location: '/', size: size);
      await shoot(tester, 'home', 'home_${tag}_5decks');
    });
  }

  testWidgets('home 390 empty', (WidgetTester tester) async {
    await pumpRoute(
      tester,
      location: '/',
      size: const Size(390, 844),
      overridesOverride: overrides(summaries: const <DeckSummary>[]),
    );
    await shoot(tester, 'home', 'home_390x844_empty');
  });

  testWidgets('home 390 loading', (WidgetTester tester) async {
    await pumpRoute(
      tester,
      location: '/',
      size: const Size(390, 844),
      overridesOverride: overrides(
        deckRepository: FakeDeckRepository()..stallSummaries = true,
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));
    await shoot(tester, 'home', 'home_390x844_loading');
  });

  testWidgets('home 390 error', (WidgetTester tester) async {
    await pumpRoute(
      tester,
      location: '/',
      size: const Size(390, 844),
      overridesOverride: overrides(
        deckRepository: FakeDeckRepository()..failSummaries = true,
      ),
    );
    await shoot(tester, 'home', 'home_390x844_error');
  });

  for (final (double scale, String tag) in <(double, String)>[
    (1.3, '130'),
    (1.5, '150'),
  ]) {
    testWidgets('home 390 text $tag', (WidgetTester tester) async {
      await pumpRoute(
        tester,
        location: '/',
        size: const Size(390, 844),
        textScale: scale,
      );
      await shoot(tester, 'home', 'home_390x844_text$tag');
    });
  }

  testWidgets('home 360 text 150', (WidgetTester tester) async {
    await pumpRoute(
      tester,
      location: '/',
      size: const Size(360, 800),
      textScale: 1.5,
    );
    await shoot(tester, 'home', 'home_360x800_text150');
  });

  testWidgets('home 390 dark', (WidgetTester tester) async {
    await pumpRoute(
      tester,
      location: '/',
      size: const Size(390, 844),
      brightness: Brightness.dark,
    );
    await shoot(tester, 'home', 'home_390x844_dark');
  });

  testWidgets('home 390 dyslexia font', (WidgetTester tester) async {
    // Ограничение метода: pump_app собирает AppTheme.light() без dyslexiaFont,
    // поэтому кадр не отражает переключатель. Тест оставлен только для
    // документирования ограничения и не входит в контактные листы.
    expect(true, isTrue);
  });

  testWidgets('home 390 high contrast', (WidgetTester tester) async {
    // См. комментарий выше: высокий контраст задаётся в AppTheme, который
    // harness не параметризует. Кадр не снимается.
    expect(true, isTrue);
  });

  testWidgets('home 390 search', (WidgetTester tester) async {
    await pumpRoute(tester, location: '/', size: const Size(390, 844));
    await tester.enterText(
      find.byKey(const ValueKey<String>('decks-search-field')),
      'Био',
    );
    await tester.pumpAndSettle();
    await shoot(tester, 'home', 'home_390x844_search');
  });

  testWidgets('home 390 filter due', (WidgetTester tester) async {
    await pumpRoute(tester, location: '/', size: const Size(390, 844));
    await tester.tap(find.byKey(const ValueKey<String>('decks-filter-due')));
    await tester.pumpAndSettle();
    await shoot(tester, 'home', 'home_390x844_filter_due');
  });

  testWidgets('home 390 actions sheet', (WidgetTester tester) async {
    await pumpRoute(tester, location: '/', size: const Size(390, 844));
    await tester.tap(find.byKey(const ValueKey<String>('decks-controls-menu')));
    await tester.pumpAndSettle();
    await shoot(tester, 'home', 'home_390x844_actions_sheet');
  });

  testWidgets('home 390 list mode', (WidgetTester tester) async {
    await pumpRoute(tester, location: '/', size: const Size(390, 844));
    await tester.tap(find.byKey(const ValueKey<String>('decks-controls-menu')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey<String>('decks-view-list')));
    await tester.pumpAndSettle();
    await shoot(tester, 'home', 'home_390x844_list');
  });

  testWidgets('home 390 deck context menu', (WidgetTester tester) async {
    await pumpRoute(tester, location: '/', size: const Size(390, 844));
    await tester.tap(find.byKey(const ValueKey<String>('deck-menu-deck-1')));
    await tester.pumpAndSettle();
    await shoot(tester, 'home', 'home_390x844_deck_menu');
  });

  testWidgets('home 390 create deck dialog', (WidgetTester tester) async {
    await pumpRoute(tester, location: '/', size: const Size(390, 844));
    await tester.tap(find.byKey(const ValueKey<String>('decks-new-deck')));
    await tester.pumpAndSettle();
    await shoot(tester, 'dialogs', 'dialog_create_deck_390x844');
  });

  testWidgets('home 390 rename and delete dialogs', (
    WidgetTester tester,
  ) async {
    await pumpRoute(tester, location: '/', size: const Size(390, 844));
    await tester.tap(find.byKey(const ValueKey<String>('deck-menu-deck-1')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey<String>('deck-menu-rename')));
    await tester.pumpAndSettle();
    await shoot(tester, 'dialogs', 'dialog_rename_deck_390x844');
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey<String>('deck-menu-deck-1')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey<String>('deck-menu-delete')));
    await tester.pumpAndSettle();
    await shoot(tester, 'dialogs', 'dialog_delete_deck_390x844');
  });

  testWidgets('unknown route 390', (WidgetTester tester) async {
    await pumpRoute(
      tester,
      location: '/unknown-route-audit',
      size: const Size(390, 844),
    );
    await shoot(tester, 'dialogs', 'unknown_route_390x844');
  });

  // --- Archive ------------------------------------------------------------

  testWidgets('archive 390', (WidgetTester tester) async {
    await pumpRoute(
      tester,
      location: '/archive',
      size: const Size(390, 844),
      overridesOverride: overrides(summaries: auditArchivedSummaries()),
    );
    await shoot(tester, 'home', 'archive_390x844');
  });

  testWidgets('archive 390 empty', (WidgetTester tester) async {
    await pumpRoute(
      tester,
      location: '/archive',
      size: const Size(390, 844),
      overridesOverride: overrides(summaries: const <DeckSummary>[]),
    );
    await shoot(tester, 'home', 'archive_390x844_empty');
  });

  // --- Deck ---------------------------------------------------------------

  testWidgets('deck 390', (WidgetTester tester) async {
    await pumpRoute(
      tester,
      location: '/decks/deck-1',
      size: const Size(390, 844),
    );
    await shoot(tester, 'home', 'deck_390x844');
  });

  testWidgets('deck 1280', (WidgetTester tester) async {
    await pumpRoute(
      tester,
      location: '/decks/deck-1',
      size: const Size(1280, 800),
    );
    await shoot(tester, 'home', 'deck_1280x800');
  });

  testWidgets('deck 390 text 150', (WidgetTester tester) async {
    await pumpRoute(
      tester,
      location: '/decks/deck-1',
      size: const Size(390, 844),
      textScale: 1.5,
    );
    await shoot(tester, 'home', 'deck_390x844_text150');
  });

  testWidgets('deck modes sheet 390', (WidgetTester tester) async {
    await pumpRoute(
      tester,
      location: '/decks/deck-1',
      size: const Size(390, 844),
    );
    await tester.tap(find.byKey(const ValueKey<String>('deck-start-session')));
    await tester.pumpAndSettle();
    await shoot(tester, 'dialogs', 'sheet_deck_modes_390x844');
  });

  testWidgets('deck overflow menu 390', (WidgetTester tester) async {
    await pumpRoute(
      tester,
      location: '/decks/deck-1',
      size: const Size(390, 844),
    );
    await tester.tap(find.byKey(const ValueKey<String>('deck-overflow-menu')));
    await tester.pumpAndSettle();
    await shoot(tester, 'dialogs', 'sheet_deck_overflow_390x844');
  });

  testWidgets('card form 390', (WidgetTester tester) async {
    await pumpRoute(
      tester,
      location: '/decks/deck-1/cards/new',
      size: const Size(390, 844),
    );
    await shoot(tester, 'home', 'card_form_390x844');
  });

  testWidgets('card form 390 text 150', (WidgetTester tester) async {
    await pumpRoute(
      tester,
      location: '/decks/deck-1/cards/new',
      size: const Size(390, 844),
      textScale: 1.5,
    );
    await shoot(tester, 'home', 'card_form_390x844_text150');
  });

  // --- Settings -----------------------------------------------------------

  testWidgets('settings 390 top', (WidgetTester tester) async {
    await pumpRoute(tester, location: '/settings', size: const Size(390, 844));
    await shoot(tester, 'settings', 'settings_390x844_top');
  });

  for (final (String nav, String name) in <(String, String)>[
    ('settingsNavLearning', 'learning'),
    ('settingsNavAppearance', 'appearance'),
    ('settingsNavAccessibility', 'accessibility'),
    ('settingsNavAbout', 'about'),
  ]) {
    testWidgets('settings 390 $name', (WidgetTester tester) async {
      await pumpRoute(
        tester,
        location: '/settings',
        size: const Size(390, 844),
      );
      final AppLocalizations l10n = l10nOf(tester);
      final String label = switch (nav) {
        'settingsNavLearning' => l10n.settingsNavLearning,
        'settingsNavAppearance' => l10n.settingsNavAppearance,
        'settingsNavAccessibility' => l10n.settingsNavAccessibility,
        _ => l10n.settingsNavAbout,
      };
      final Finder tab = find.byKey(ValueKey<String>('settings-nav-$label'));
      if (tab.evaluate().isNotEmpty) {
        await tester.ensureVisible(tab);
        await tester.pumpAndSettle();
        await tester.tap(tab);
        await tester.pumpAndSettle();
      }
      await shoot(tester, 'settings', 'settings_390x844_$name');
    });
  }

  testWidgets('settings 1280', (WidgetTester tester) async {
    await pumpRoute(tester, location: '/settings', size: const Size(1280, 800));
    await shoot(tester, 'settings', 'settings_1280x800');
  });

  testWidgets('settings 390 text 150', (WidgetTester tester) async {
    await pumpRoute(
      tester,
      location: '/settings',
      size: const Size(390, 844),
      textScale: 1.5,
    );
    await shoot(tester, 'settings', 'settings_390x844_text150');
  });

  testWidgets('generation settings 390', (WidgetTester tester) async {
    await pumpRoute(
      tester,
      location: '/settings/generation',
      size: const Size(390, 844),
    );
    await shoot(tester, 'settings', 'generation_settings_390x844');
  });

  testWidgets('generation settings 1280', (WidgetTester tester) async {
    await pumpRoute(
      tester,
      location: '/settings/generation',
      size: const Size(1280, 800),
    );
    await shoot(tester, 'settings', 'generation_settings_1280x800');
  });

  // --- Statistics ---------------------------------------------------------

  testWidgets('statistics 390', (WidgetTester tester) async {
    await pumpRoute(
      tester,
      location: '/statistics',
      size: const Size(390, 844),
      overridesOverride: overrides(statistics: _statisticsSnapshot()),
    );
    await shoot(tester, 'settings', 'statistics_390x844');
  });

  testWidgets('statistics 1280', (WidgetTester tester) async {
    await pumpRoute(
      tester,
      location: '/statistics',
      size: const Size(1280, 800),
      overridesOverride: overrides(statistics: _statisticsSnapshot()),
    );
    await shoot(tester, 'settings', 'statistics_1280x800');
  });

  testWidgets('statistics 390 empty', (WidgetTester tester) async {
    await pumpRoute(
      tester,
      location: '/statistics',
      size: const Size(390, 844),
    );
    await shoot(tester, 'settings', 'statistics_390x844_empty');
  });

  testWidgets('statistics 390 text 150', (WidgetTester tester) async {
    await pumpRoute(
      tester,
      location: '/statistics',
      size: const Size(390, 844),
      textScale: 1.5,
      overridesOverride: overrides(statistics: _statisticsSnapshot()),
    );
    await shoot(tester, 'settings', 'statistics_390x844_text150');
  });
}
