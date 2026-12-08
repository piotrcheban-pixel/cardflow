// REDESIGN-18 final integration audit — матрица экранов (реальные рендеры).
//
//   $env:AUDIT18='matrix'; fvm flutter test tool/audit18/matrix_test.dart \
//       --no-pub --update-goldens --tags golden
//
// Пишет PNG в Redesign/audit/final/integration/screenshots/ и TSV
// Redesign/audit/final/integration/evidence/matrix.tsv. Только аудит.
@Tags(<String>['golden'])
library;

import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' hide Card;

import 'package:tezo/domain/cards/card.dart' as domain;
import 'package:tezo/domain/decks/deck_summary.dart';
import 'package:tezo/ui/review/feed_session_screen.dart';
import 'package:tezo/ui/review/review_session_screen.dart';

import '../../test/helpers/decks_fakes.dart';
import '../../test/helpers/pump_app.dart';
import '../../test/helpers/review_fakes.dart';
import 'support.dart';

late Uint8List _portrait;

List<Override> _overrides(
  List<domain.Card> cards, {
  List<DeckSummary>? summaries,
  FakeReviewRepository? reviews,
  FakePracticeRepository? practice,
}) {
  return decksOverrides(
    deckRepository: FakeDeckRepository(summaries: summaries ?? oneSummary()),
    cardRepository: FakeCardRepository(cards: cards),
    reviewRepository:
        reviews ??
        (cards.isEmpty
            ? FakeReviewRepository()
            : (FakeReviewRepository()..previousCard = cards.first)),
    practiceRepository: practice ?? FakePracticeRepository(),
    cardMediaRepository: FakeCardMediaRepository(
      bytesById: <String, Uint8List>{'media-portrait': _portrait},
      metadataById: auditMediaMetadata,
    ),
  );
}

Future<void> _pumpRoute(
  WidgetTester tester,
  AuditView view, {
  required String location,
  required List<Override> overrides,
}) async {
  setView(tester, view);
  await tester.pumpWidget(
    appWithAppRouter(overrides: overrides, initialLocation: location),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
}

Future<void> _pumpHome(
  WidgetTester tester,
  AuditView view, {
  required Widget home,
  required List<Override> overrides,
}) async {
  setView(tester, view);
  await tester.pumpWidget(appWithHome(overrides: overrides, home: home));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
}

Future<void> _revealClassic(WidgetTester tester) async {
  final Finder reveal = find.byKey(const ValueKey<String>('review-reveal'));
  if (reveal.evaluate().isNotEmpty) {
    await tester.tap(reveal);
  } else {
    await tester.tap(find.byKey(const ValueKey<String>('review-card')));
  }
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
  await tester.pump(const Duration(milliseconds: 400));
}

Future<void> _rateGood(WidgetTester tester) async {
  await tester.tap(find.byKey(const ValueKey<String>('review-rating-good')));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
}

void main() {
  final AuditRecorder recorder = AuditRecorder('matrix');

  setUpAll(() async {
    await loadAuditFonts();
    _portrait = File('journal/iteration-7.14/images/biology/02.png')
        .readAsBytesSync();
  });

  tearDownAll(() => recorder.flush());

  // --- A. Главная «Мои колоды» -------------------------------------------

  for (final AuditView view in <AuditView>[...kAllViews, ...kPhoneScales]) {
    testWidgets('home many ${view.tag}', (WidgetTester tester) async {
      await _pumpRoute(
        tester,
        view,
        location: '/',
        overrides: _overrides(<domain.Card>[], summaries: manySummaries()),
      );
      await shoot(
        tester,
        recorder: recorder,
        area: 'A_home',
        id: 'home_many_${view.tag}',
        view: view,
      );
    });
  }

  for (final AuditView view in <AuditView>[
    const AuditView(Size(320, 720), scale: 1.5),
    const AuditView(Size(360, 800), scale: 1.5),
    const AuditView(Size(390, 844)),
    const AuditView(Size(800, 600)),
    const AuditView(Size(1280, 800)),
  ]) {
    testWidgets('home empty ${view.tag}', (WidgetTester tester) async {
      await _pumpRoute(
        tester,
        view,
        location: '/',
        overrides: _overrides(
          <domain.Card>[],
          summaries: const <DeckSummary>[],
        ),
      );
      await shoot(
        tester,
        recorder: recorder,
        area: 'A_home',
        id: 'home_empty_${view.tag}',
        view: view,
      );
    });

    testWidgets('home one deck ${view.tag}', (WidgetTester tester) async {
      await _pumpRoute(
        tester,
        view,
        location: '/',
        overrides: _overrides(<domain.Card>[], summaries: oneSummary()),
      );
      await shoot(
        tester,
        recorder: recorder,
        area: 'A_home',
        id: 'home_one_${view.tag}',
        view: view,
      );
    });
  }

  for (final AuditView view in <AuditView>[
    const AuditView(Size(320, 720), scale: 1.5),
    const AuditView(Size(390, 844)),
    const AuditView(Size(1280, 800)),
  ]) {
    testWidgets('home long name ${view.tag}', (WidgetTester tester) async {
      await _pumpRoute(
        tester,
        view,
        location: '/',
        overrides: _overrides(<domain.Card>[], summaries: longNameSummary()),
      );
      await shoot(
        tester,
        recorder: recorder,
        area: 'A_home',
        id: 'home_longname_${view.tag}',
        view: view,
      );
    });

    testWidgets('home ten decks ${view.tag}', (WidgetTester tester) async {
      await _pumpRoute(
        tester,
        view,
        location: '/',
        overrides: _overrides(<domain.Card>[], summaries: tenSummaries()),
      );
      await shoot(
        tester,
        recorder: recorder,
        area: 'A_home',
        id: 'home_ten_${view.tag}',
        view: view,
      );
    });
  }

  testWidgets('home search 390', (WidgetTester tester) async {
    const AuditView view = AuditView(Size(390, 844));
    await _pumpRoute(
      tester,
      view,
      location: '/',
      overrides: _overrides(<domain.Card>[], summaries: manySummaries()),
    );
    await tester.enterText(
      find.byKey(const ValueKey<String>('decks-search-field')),
      'Био',
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await shoot(
      tester,
      recorder: recorder,
      area: 'A_home',
      id: 'home_search_390x844',
      view: view,
    );
  });

  testWidgets('home search no results 390', (WidgetTester tester) async {
    const AuditView view = AuditView(Size(390, 844));
    await _pumpRoute(
      tester,
      view,
      location: '/',
      overrides: _overrides(<domain.Card>[], summaries: manySummaries()),
    );
    await tester.enterText(
      find.byKey(const ValueKey<String>('decks-search-field')),
      'яяя',
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await shoot(
      tester,
      recorder: recorder,
      area: 'A_home',
      id: 'home_search_empty_390x844',
      view: view,
    );
  });

  for (final AuditView view in <AuditView>[
    const AuditView(Size(320, 720), scale: 1.5),
    const AuditView(Size(390, 844)),
  ]) {
    for (final String filter in <String>['due', 'new', 'studied']) {
      testWidgets('home filter $filter ${view.tag}', (
        WidgetTester tester,
      ) async {
        await _pumpRoute(
          tester,
          view,
          location: '/',
          overrides: _overrides(<domain.Card>[], summaries: manySummaries()),
        );
        final Finder chip = find.byKey(
          ValueKey<String>('decks-filter-$filter'),
        );
        if (chip.evaluate().isNotEmpty) {
          await tester.tap(chip);
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 300));
        }
        await shoot(
          tester,
          recorder: recorder,
          area: 'A_home',
          id: 'home_filter_${filter}_${view.tag}',
          view: view,
        );
      });
    }
  }

  for (final AuditView view in <AuditView>[
    const AuditView(Size(320, 720), scale: 1.5),
    const AuditView(Size(390, 844)),
    const AuditView(Size(1280, 800)),
  ]) {
    testWidgets('home actions sheet ${view.tag}', (WidgetTester tester) async {
      await _pumpRoute(
        tester,
        view,
        location: '/',
        overrides: _overrides(<domain.Card>[], summaries: manySummaries()),
      );
      await tester.tap(
        find.byKey(const ValueKey<String>('decks-controls-menu')),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await shoot(
        tester,
        recorder: recorder,
        area: 'A_home',
        id: 'home_sheet_${view.tag}',
        view: view,
      );
    });

    testWidgets('home create dialog ${view.tag}', (WidgetTester tester) async {
      await _pumpRoute(
        tester,
        view,
        location: '/',
        overrides: _overrides(<domain.Card>[], summaries: oneSummary()),
      );
      await tester.tap(find.byKey(const ValueKey<String>('decks-new-deck')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await shoot(
        tester,
        recorder: recorder,
        area: 'A_dialogs',
        id: 'dialog_create_deck_${view.tag}',
        view: view,
      );
    });

    testWidgets('archive ${view.tag}', (WidgetTester tester) async {
      await _pumpRoute(
        tester,
        view,
        location: '/archive',
        overrides: _overrides(
          <domain.Card>[],
          summaries: <DeckSummary>[
            makeSummary(
              id: 'a1',
              name: 'Курс физиологии (архив)',
              totalCards: 72,
              inProgressCards: 72,
              dueCards: 4,
              archivedAt: DateTime.utc(2026, 11, 30),
            ),
          ],
        ),
      );
      await shoot(
        tester,
        recorder: recorder,
        area: 'A_home',
        id: 'archive_${view.tag}',
        view: view,
      );
    });

    testWidgets('archive empty ${view.tag}', (WidgetTester tester) async {
      await _pumpRoute(
        tester,
        view,
        location: '/archive',
        overrides: _overrides(
          <domain.Card>[],
          summaries: const <DeckSummary>[],
        ),
      );
      await shoot(
        tester,
        recorder: recorder,
        area: 'A_home',
        id: 'archive_empty_${view.tag}',
        view: view,
      );
    });
  }

  for (final AuditView view in <AuditView>[
    const AuditView(Size(320, 720), scale: 1.5),
    const AuditView(Size(360, 800), scale: 1.5),
    const AuditView(Size(390, 844)),
    const AuditView(Size(800, 600)),
    const AuditView(Size(1280, 800)),
  ]) {
    testWidgets('deck screen ${view.tag}', (WidgetTester tester) async {
      await _pumpRoute(
        tester,
        view,
        location: '/decks/deck-1',
        overrides: _overrides(<domain.Card>[
          textCard(id: '1'),
          textCard(id: '2'),
        ], summaries: oneSummary()),
      );
      await shoot(
        tester,
        recorder: recorder,
        area: 'A_deck',
        id: 'deck_${view.tag}',
        view: view,
      );
    });

    testWidgets('deck modes sheet ${view.tag}', (WidgetTester tester) async {
      await _pumpRoute(
        tester,
        view,
        location: '/decks/deck-1',
        overrides: _overrides(<domain.Card>[textCard(id: '1')]),
      );
      await tester.tap(
        find.byKey(const ValueKey<String>('deck-start-session')),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await shoot(
        tester,
        recorder: recorder,
        area: 'A_dialogs',
        id: 'sheet_deck_modes_${view.tag}',
        view: view,
      );
    });
  }

  // --- B. Классический режим ---------------------------------------------

  for (final AuditView view in <AuditView>[...kAllViews, ...kPhoneScales]) {
    testWidgets('classic question ${view.tag}', (WidgetTester tester) async {
      await _pumpRoute(
        tester,
        view,
        location: '/decks/deck-1/study',
        overrides: _overrides(sessionWith(textCard())),
      );
      await shoot(
        tester,
        recorder: recorder,
        area: 'B_classic',
        id: 'classic_question_${view.tag}',
        view: view,
      );
    });

    testWidgets('classic answer ${view.tag}', (WidgetTester tester) async {
      await _pumpRoute(
        tester,
        view,
        location: '/decks/deck-1/study',
        overrides: _overrides(sessionWith(textCard())),
      );
      await _revealClassic(tester);
      await shoot(
        tester,
        recorder: recorder,
        area: 'B_classic',
        id: 'classic_answer_${view.tag}',
        view: view,
      );
    });
  }

  for (final AuditView view in <AuditView>[
    const AuditView(Size(320, 720), scale: 1.5),
    const AuditView(Size(360, 800), scale: 1.5),
    const AuditView(Size(390, 844)),
    const AuditView(Size(800, 600)),
    const AuditView(Size(1280, 800)),
  ]) {
    for (final (String name, domain.Card Function() build)
        in <(String, domain.Card Function())>[
          ('short', shortCard),
          ('longwords', longWordsCard),
          ('image', imageCard),
          ('formula', formulaCard),
          ('cloze', clozeCard),
        ]) {
      testWidgets('classic $name answer ${view.tag}', (
        WidgetTester tester,
      ) async {
        await _pumpRoute(
          tester,
          view,
          location: '/decks/deck-1/study',
          overrides: _overrides(sessionWith(build())),
        );
        await _revealClassic(tester);
        await shoot(
          tester,
          recorder: recorder,
          area: 'B_classic',
          id: 'classic_${name}_answer_${view.tag}',
          view: view,
        );
      });
    }
  }

  for (final AuditView view in <AuditView>[
    const AuditView(Size(320, 720), scale: 1.5),
    const AuditView(Size(360, 800)),
    const AuditView(Size(390, 844)),
    const AuditView(Size(1280, 800)),
  ]) {
    testWidgets('classic exit dialog ${view.tag}', (WidgetTester tester) async {
      await _pumpRoute(
        tester,
        view,
        location: '/decks/deck-1/study',
        overrides: _overrides(sessionWith(textCard())),
      );
      await tester.tap(find.byKey(const ValueKey<String>('review-close')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await shoot(
        tester,
        recorder: recorder,
        area: 'B_classic',
        id: 'classic_exit_dialog_${view.tag}',
        view: view,
      );
    });

    testWidgets('classic completion ${view.tag}', (WidgetTester tester) async {
      final List<domain.Card> cards = <domain.Card>[
        auditCardWith(id: '1', front: 'Вопрос 1', back: 'Ответ 1'),
        auditCardWith(id: '2', front: 'Вопрос 2', back: 'Ответ 2'),
      ];
      final FakeReviewRepository reviews = FakeReviewRepository();
      await _pumpRoute(
        tester,
        view,
        location: '/decks/deck-1/study',
        overrides: _overrides(cards, reviews: reviews),
      );
      for (final domain.Card card in cards) {
        reviews.previousCard = card;
        await _revealClassic(tester);
        await _rateGood(tester);
      }
      await shoot(
        tester,
        recorder: recorder,
        area: 'B_classic',
        id: 'classic_completion_${view.tag}',
        view: view,
      );
    });

    testWidgets('classic empty ${view.tag}', (WidgetTester tester) async {
      await _pumpRoute(
        tester,
        view,
        location: '/decks/deck-1/study',
        overrides: _overrides(const <domain.Card>[]),
      );
      await shoot(
        tester,
        recorder: recorder,
        area: 'B_classic',
        id: 'classic_empty_${view.tag}',
        view: view,
      );
    });
  }

  // Time-up: бюджет 1 мс, таймер срабатывает на втором кадре.
  for (final AuditView view in <AuditView>[
    const AuditView(Size(320, 720), scale: 1.5),
    const AuditView(Size(390, 844)),
    const AuditView(Size(1280, 800)),
  ]) {
    testWidgets('classic timeup ${view.tag}', (WidgetTester tester) async {
      final List<domain.Card> cards = <domain.Card>[
        auditCardWith(id: '1', front: 'Вопрос 1', back: 'Ответ 1'),
        auditCardWith(id: '2', front: 'Вопрос 2', back: 'Ответ 2'),
      ];
      await _pumpHome(
        tester,
        view,
        overrides: _overrides(cards),
        home: ReviewSessionScreen(plan: planWithBudget(cards)),
      );
      await tester.pump(const Duration(milliseconds: 5));
      await tester.pump();
      await shoot(
        tester,
        recorder: recorder,
        area: 'B_classic',
        id: 'classic_timeup_${view.tag}',
        view: view,
      );
    });
  }

  // --- C. Лента ----------------------------------------------------------

  for (final AuditView view in <AuditView>[...kAllViews, ...kPhoneScales]) {
    testWidgets('feed question ${view.tag}', (WidgetTester tester) async {
      await _pumpRoute(
        tester,
        view,
        location: '/decks/deck-1/feed',
        overrides: _overrides(sessionWith(textCard())),
      );
      await shoot(
        tester,
        recorder: recorder,
        area: 'C_feed',
        id: 'feed_question_${view.tag}',
        view: view,
      );
    });

    testWidgets('feed answer ${view.tag}', (WidgetTester tester) async {
      await _pumpRoute(
        tester,
        view,
        location: '/decks/deck-1/feed',
        overrides: _overrides(sessionWith(textCard())),
      );
      await tester.tap(find.byKey(const ValueKey<String>('feed-card')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await shoot(
        tester,
        recorder: recorder,
        area: 'C_feed',
        id: 'feed_answer_${view.tag}',
        view: view,
      );
    });
  }

  for (final AuditView view in <AuditView>[
    const AuditView(Size(320, 720), scale: 1.5),
    const AuditView(Size(360, 800), scale: 1.5),
    const AuditView(Size(390, 844)),
    const AuditView(Size(800, 600)),
    const AuditView(Size(1280, 800)),
  ]) {
    for (final (String name, domain.Card Function() build)
        in <(String, domain.Card Function())>[
          ('image', imageCard),
          ('imageboth', imageBothSidesCard),
          ('formula', formulaCard),
          ('longwords', longWordsCard),
          ('short', shortCard),
        ]) {
      testWidgets('feed $name ${view.tag}', (WidgetTester tester) async {
        await _pumpRoute(
          tester,
          view,
          location: '/decks/deck-1/feed',
          overrides: _overrides(sessionWith(build())),
        );
        await shoot(
          tester,
          recorder: recorder,
          area: 'C_feed',
          id: 'feed_${name}_${view.tag}',
          view: view,
        );
      });
    }

    testWidgets('feed answer long ${view.tag}', (WidgetTester tester) async {
      await _pumpRoute(
        tester,
        view,
        location: '/decks/deck-1/feed',
        overrides: _overrides(sessionWith(textCard())),
      );
      await tester.tap(find.byKey(const ValueKey<String>('feed-card')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await shoot(
        tester,
        recorder: recorder,
        area: 'C_feed',
        id: 'feed_answerlong_${view.tag}',
        view: view,
      );
    });

    testWidgets('feed end ${view.tag}', (WidgetTester tester) async {
      final List<domain.Card> cards = <domain.Card>[
        auditCardWith(id: '1', front: 'Вопрос 1', back: 'Ответ 1'),
        auditCardWith(id: '2', front: 'Вопрос 2', back: 'Ответ 2'),
      ];
      await _pumpRoute(
        tester,
        view,
        location: '/decks/deck-1/feed',
        overrides: _overrides(cards),
      );
      final Finder pageView = find.byKey(
        const ValueKey<String>('feed-page-view'),
      );
      for (int index = 0; index < cards.length; index++) {
        await tester.fling(pageView, const Offset(0, -420), 1400);
        await tester.pump();
        await tester.pumpAndSettle();
      }
      await shoot(
        tester,
        recorder: recorder,
        area: 'C_feed',
        id: 'feed_end_${view.tag}',
        view: view,
      );
    });

    testWidgets('feed empty ${view.tag}', (WidgetTester tester) async {
      await _pumpRoute(
        tester,
        view,
        location: '/decks/deck-1/feed',
        overrides: _overrides(const <domain.Card>[]),
      );
      await shoot(
        tester,
        recorder: recorder,
        area: 'C_feed',
        id: 'feed_empty_${view.tag}',
        view: view,
      );
    });
  }

  // --- D. Practice -------------------------------------------------------

  for (final AuditView view in <AuditView>[...kAllViews, ...kPhoneScales]) {
    testWidgets('practice question ${view.tag}', (WidgetTester tester) async {
      await _pumpRoute(
        tester,
        view,
        location: '/decks/deck-1/practice',
        overrides: _overrides(sessionWith(textCard())),
      );
      await shoot(
        tester,
        recorder: recorder,
        area: 'D_practice',
        id: 'practice_question_${view.tag}',
        view: view,
      );
    });

    testWidgets('practice answer ${view.tag}', (WidgetTester tester) async {
      await _pumpRoute(
        tester,
        view,
        location: '/decks/deck-1/practice',
        overrides: _overrides(sessionWith(textCard())),
      );
      final Finder reveal = find.byKey(
        const ValueKey<String>('practice-reveal'),
      );
      if (reveal.evaluate().isNotEmpty) {
        await tester.tap(reveal);
      } else {
        await tester.tap(find.byKey(const ValueKey<String>('practice-card')));
      }
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump(const Duration(milliseconds: 400));
      await shoot(
        tester,
        recorder: recorder,
        area: 'D_practice',
        id: 'practice_answer_${view.tag}',
        view: view,
      );
    });
  }

  for (final AuditView view in <AuditView>[
    const AuditView(Size(320, 720), scale: 1.5),
    const AuditView(Size(390, 844)),
    const AuditView(Size(800, 600)),
    const AuditView(Size(1280, 800)),
  ]) {
    testWidgets('practice completion ${view.tag}', (WidgetTester tester) async {
      final List<domain.Card> cards = <domain.Card>[
        auditCardWith(id: '1', front: 'Вопрос 1', back: 'Ответ 1'),
        auditCardWith(id: '2', front: 'Вопрос 2', back: 'Ответ 2'),
      ];
      await _pumpRoute(
        tester,
        view,
        location: '/decks/deck-1/practice',
        overrides: _overrides(cards),
      );
      for (int index = 0; index < cards.length; index++) {
        await tester.tap(find.byKey(const ValueKey<String>('practice-card')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
        await _rateGood(tester);
      }
      await shoot(
        tester,
        recorder: recorder,
        area: 'D_practice',
        id: 'practice_completion_${view.tag}',
        view: view,
      );
    });

    testWidgets('practice empty ${view.tag}', (WidgetTester tester) async {
      await _pumpRoute(
        tester,
        view,
        location: '/decks/deck-1/practice',
        overrides: _overrides(const <domain.Card>[]),
      );
      await shoot(
        tester,
        recorder: recorder,
        area: 'D_practice',
        id: 'practice_empty_${view.tag}',
        view: view,
      );
    });
  }

  // --- E. Study modes ----------------------------------------------------

  const List<AuditView> studyViews = <AuditView>[
    AuditView(Size(320, 720), scale: 1.5),
    AuditView(Size(360, 800), scale: 1.5),
    AuditView(Size(390, 844)),
    AuditView(Size(800, 600)),
    AuditView(Size(1280, 800)),
  ];

  for (final AuditView view in studyViews) {
    // Test (multiple choice).
    testWidgets('test question ${view.tag}', (WidgetTester tester) async {
      await _pumpRoute(
        tester,
        view,
        location: '/decks/deck-1/test',
        overrides: _overrides(modeCards(8)),
      );
      await shoot(
        tester,
        recorder: recorder,
        area: 'E_test',
        id: 'test_question_${view.tag}',
        view: view,
      );
    });

    testWidgets('test answered ${view.tag}', (WidgetTester tester) async {
      await _pumpRoute(
        tester,
        view,
        location: '/decks/deck-1/test',
        overrides: _overrides(modeCards(8)),
      );
      final Finder option = find.byKey(
        const ValueKey<String>('study-option-tap-0'),
      );
      if (option.evaluate().isNotEmpty) {
        await tester.tap(option);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));
        await tester.pump(const Duration(milliseconds: 400));
      }
      await shoot(
        tester,
        recorder: recorder,
        area: 'E_test',
        id: 'test_answered_${view.tag}',
        view: view,
      );
    });

    testWidgets('test results ${view.tag}', (WidgetTester tester) async {
      await _pumpRoute(
        tester,
        view,
        location: '/decks/deck-1/test',
        overrides: _overrides(modeCards(4)),
      );
      for (int index = 0; index < 4; index++) {
        final Finder option = find.byKey(
          const ValueKey<String>('study-option-tap-0'),
        );
        if (option.evaluate().isEmpty) break;
        await tester.tap(option);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        final Finder next = find.byKey(const ValueKey<String>('test-next'));
        if (next.evaluate().isNotEmpty) {
          await tester.tap(next);
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 300));
        }
      }
      await shoot(
        tester,
        recorder: recorder,
        area: 'E_test',
        id: 'test_results_${view.tag}',
        view: view,
      );
    });

    testWidgets('test empty ${view.tag}', (WidgetTester tester) async {
      await _pumpRoute(
        tester,
        view,
        location: '/decks/deck-1/test',
        overrides: _overrides(const <domain.Card>[]),
      );
      await shoot(
        tester,
        recorder: recorder,
        area: 'E_test',
        id: 'test_empty_${view.tag}',
        view: view,
      );
    });

    // Typing.
    testWidgets('typing question ${view.tag}', (WidgetTester tester) async {
      await _pumpRoute(
        tester,
        view,
        location: '/decks/deck-1/typing',
        overrides: _overrides(modeCards(6)),
      );
      await shoot(
        tester,
        recorder: recorder,
        area: 'E_typing',
        id: 'typing_question_${view.tag}',
        view: view,
      );
    });

    testWidgets('typing wrong ${view.tag}', (WidgetTester tester) async {
      await _pumpRoute(
        tester,
        view,
        location: '/decks/deck-1/typing',
        overrides: _overrides(modeCards(6)),
      );
      await tester.enterText(
        find.byKey(const ValueKey<String>('typing-input')),
        'Париж',
      );
      await tester.tap(find.byKey(const ValueKey<String>('typing-check')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await shoot(
        tester,
        recorder: recorder,
        area: 'E_typing',
        id: 'typing_wrong_${view.tag}',
        view: view,
      );
    });

    // Match.
    testWidgets('match start ${view.tag}', (WidgetTester tester) async {
      await _pumpRoute(
        tester,
        view,
        location: '/decks/deck-1/match',
        overrides: _overrides(modeCards(8)),
      );
      await shoot(
        tester,
        recorder: recorder,
        area: 'E_match',
        id: 'match_start_${view.tag}',
        view: view,
      );
    });

    testWidgets('match selected ${view.tag}', (WidgetTester tester) async {
      await _pumpRoute(
        tester,
        view,
        location: '/decks/deck-1/match',
        overrides: _overrides(modeCards(8)),
      );
      await tester.tap(find.byKey(const ValueKey<String>('match-tile-0')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await shoot(
        tester,
        recorder: recorder,
        area: 'E_match',
        id: 'match_selected_${view.tag}',
        view: view,
      );
    });

    // True/False.
    testWidgets('truefalse statement ${view.tag}', (WidgetTester tester) async {
      await _pumpRoute(
        tester,
        view,
        location: '/decks/deck-1/true-false',
        overrides: _overrides(modeCards(6)),
      );
      await shoot(
        tester,
        recorder: recorder,
        area: 'E_truefalse',
        id: 'truefalse_statement_${view.tag}',
        view: view,
      );
    });

    testWidgets('truefalse answered ${view.tag}', (WidgetTester tester) async {
      await _pumpRoute(
        tester,
        view,
        location: '/decks/deck-1/true-false',
        overrides: _overrides(modeCards(6)),
      );
      await tester.tap(find.byKey(const ValueKey<String>('tf-true')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await shoot(
        tester,
        recorder: recorder,
        area: 'E_truefalse',
        id: 'truefalse_answered_${view.tag}',
        view: view,
      );
    });
  }

  // Длинные тексты во всех режимах на узком экране 150 %.
  for (final AuditView view in <AuditView>[
    const AuditView(Size(320, 720), scale: 1.5),
    const AuditView(Size(390, 844), scale: 1.5),
  ]) {
    for (final (String mode, String path) in <(String, String)>[
      ('test', '/decks/deck-1/test'),
      ('typing', '/decks/deck-1/typing'),
      ('match', '/decks/deck-1/match'),
      ('truefalse', '/decks/deck-1/true-false'),
    ]) {
      testWidgets('$mode long text ${view.tag}', (WidgetTester tester) async {
        await _pumpRoute(
          tester,
          view,
          location: path,
          overrides: _overrides(modeCardsLong(6)),
        );
        await shoot(
          tester,
          recorder: recorder,
          area: 'E_$mode',
          id: '${mode}_longtext_${view.tag}',
          view: view,
        );
      });
    }
  }

  // --- F. Generation preview --------------------------------------------

  // Предпросмотр строится в generation_test.dart (нужен полный generation
  // harness); здесь — только пустой предпросмотр через прямой экран.

  // --- G. Навигация/оболочка --------------------------------------------

  const List<AuditView> shellViews = <AuditView>[
    AuditView(Size(320, 720), scale: 1.5),
    AuditView(Size(390, 844)),
    AuditView(Size(640, 800)),
    AuditView(Size(800, 600)),
    AuditView(Size(1024, 768)),
    AuditView(Size(1280, 800)),
    AuditView(Size(1600, 1000)),
  ];

  for (final AuditView view in shellViews) {
    testWidgets('shell home ${view.tag}', (WidgetTester tester) async {
      await _pumpRoute(
        tester,
        view,
        location: '/',
        overrides: _overrides(<domain.Card>[], summaries: manySummaries()),
      );
      await shoot(
        tester,
        recorder: recorder,
        area: 'G_navigation',
        id: 'shell_home_${view.tag}',
        view: view,
      );
    });

    testWidgets('shell settings ${view.tag}', (WidgetTester tester) async {
      await _pumpRoute(
        tester,
        view,
        location: '/settings',
        overrides: _overrides(<domain.Card>[], summaries: manySummaries()),
      );
      await shoot(
        tester,
        recorder: recorder,
        area: 'G_navigation',
        id: 'shell_settings_${view.tag}',
        view: view,
      );
    });
  }

  for (final AuditView view in <AuditView>[
    const AuditView(Size(320, 720), scale: 1.5),
    const AuditView(Size(390, 844)),
  ]) {
    testWidgets('shell drawer ${view.tag}', (WidgetTester tester) async {
      await _pumpRoute(
        tester,
        view,
        location: '/',
        overrides: _overrides(<domain.Card>[], summaries: manySummaries()),
      );
      final Finder menu = find.byIcon(Icons.menu);
      if (menu.evaluate().isNotEmpty) {
        await tester.tap(menu.first);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));
      }
      await shoot(
        tester,
        recorder: recorder,
        area: 'G_navigation',
        id: 'shell_drawer_${view.tag}',
        view: view,
      );
    });
  }

  for (final AuditView view in <AuditView>[
    const AuditView(Size(640, 800)),
    const AuditView(Size(800, 600)),
    const AuditView(Size(1024, 768)),
  ]) {
    testWidgets('rail expanded ${view.tag}', (WidgetTester tester) async {
      await _pumpRoute(
        tester,
        view,
        location: '/',
        overrides: _overrides(<domain.Card>[], summaries: manySummaries()),
      );
      final Finder toggle = find.byKey(
        const ValueKey<String>('shell-rail-toggle'),
      );
      if (toggle.evaluate().isNotEmpty) {
        await tester.tap(toggle.first);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));
      }
      await shoot(
        tester,
        recorder: recorder,
        area: 'G_navigation',
        id: 'rail_expanded_${view.tag}',
        view: view,
      );
    });
  }

  // --- H. Завершение сессии: согласованность ------------------------------

  for (final AuditView view in <AuditView>[
    const AuditView(Size(320, 720), scale: 1.5),
    const AuditView(Size(390, 844)),
    const AuditView(Size(800, 600)),
    const AuditView(Size(1280, 800)),
  ]) {
    testWidgets('feed timeup ${view.tag}', (WidgetTester tester) async {
      final List<domain.Card> cards = <domain.Card>[
        auditCardWith(id: '1', front: 'Вопрос 1', back: 'Ответ 1'),
        auditCardWith(id: '2', front: 'Вопрос 2', back: 'Ответ 2'),
      ];
      await _pumpHome(
        tester,
        view,
        overrides: _overrides(cards),
        home: FeedSessionScreen(plan: planWithBudget(cards)),
      );
      await tester.pump(const Duration(milliseconds: 5));
      await tester.pump();
      await shoot(
        tester,
        recorder: recorder,
        area: 'H_completion',
        id: 'feed_timeup_${view.tag}',
        view: view,
      );
    });
  }
}
