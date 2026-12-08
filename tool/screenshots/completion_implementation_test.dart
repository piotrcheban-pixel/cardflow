// REDESIGN-13: реальные скриншоты реализации C · Motivational Finish.
//
// Только аудит: harness не входит в CI. `*_demo` — production-widget с
// демонстрационными числами; остальные кадры — реальные маршруты/сценарии.
//
//   fvm flutter test tool/screenshots/completion_implementation_test.dart \
//       --no-pub --update-goldens --tags golden
//
// PNG: Redesign/implementation/completion/screenshots/ (DPR 2).
@Tags(<String>['golden'])
library;

import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' hide Card;

import 'package:tezo/domain/cards/card.dart' as domain;
import 'package:tezo/domain/decks/deck_summary.dart';
import 'package:tezo/domain/session/session_origin.dart';
import 'package:tezo/domain/session/session_plan.dart';
import 'package:tezo/l10n/app_localizations.dart';
import 'package:tezo/ui/review/completion/review_completion_empty_view.dart';
import 'package:tezo/ui/review/completion/session_completion_data.dart';
import 'package:tezo/ui/review/completion/session_completion_view.dart';
import 'package:tezo/ui/review/feed_session_screen.dart';
import 'package:tezo/ui/review/review_session_screen.dart';

import '../../test/helpers/decks_fakes.dart';
import '../../test/helpers/pump_app.dart';
import '../../test/helpers/review_fakes.dart';

const String _shotDir = '../../Redesign/implementation/completion/screenshots';
const String _assetDir = 'build/windows/x64/runner/Debug/data/flutter_assets';

Future<void> _loadFonts() async {
  Future<void> load(String family, String path) async {
    final File file = File(path);
    if (!file.existsSync()) return;
    final Uint8List bytes = file.readAsBytesSync();
    final FontLoader loader = FontLoader(family)
      ..addFont(Future<ByteData>.value(ByteData.view(bytes.buffer)));
    await loader.load();
  }

  await load('Inter', 'assets/fonts/Inter-Variable.ttf');
  await load('Manrope', 'assets/fonts/Manrope-Variable.ttf');
  final File icons = File('$_assetDir/fonts/MaterialIcons-Regular.otf');
  if (icons.existsSync()) {
    await load('MaterialIcons', icons.path);
  } else {
    await load(
      'MaterialIcons',
      'C:/Users/piotr/fvm/versions/3.47.9/bin/cache/artifacts/material_fonts/'
          'materialicons-regular.otf',
    );
  }
}

domain.Card _card(String id) => makeCard(
  id: id,
  deckId: 'deck-1',
  front: 'Вопрос $id',
  back: 'Ответ $id',
  createdAt: DateTime.utc(2026, 11, 14, 10, int.parse(id)),
);

List<domain.Card> _cards(int count) => <domain.Card>[
  for (int index = 1; index <= count; index++) _card('$index'),
];

List<DeckSummary> _summaries(int total) => <DeckSummary>[
  makeSummary(
    id: 'deck-1',
    name: 'Биология клетки',
    totalCards: total,
    inProgressCards: total,
    dueCards: total,
  ),
];

void main() {
  setUpAll(() async {
    Directory(_shotDir).createSync(recursive: true);
    await _loadFonts();
  });

  Future<void> setView(
    WidgetTester tester, {
    required Size logicalSize,
    double textScale = 1,
  }) async {
    tester.view.physicalSize = logicalSize * 2;
    tester.view.devicePixelRatio = 2;
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    addTearDown(tester.view.reset);
  }

  Future<void> shoot(WidgetTester tester, String name) async {
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('$_shotDir/$name.png'),
    );
  }

  List<Override> overrides(
    List<domain.Card> cards,
    FakeReviewRepository reviews,
  ) {
    return decksOverrides(
      deckRepository: FakeDeckRepository(summaries: _summaries(cards.length)),
      cardRepository: FakeCardRepository(cards: cards),
      reviewRepository: reviews,
      practiceRepository: FakePracticeRepository(),
      cardMediaRepository: FakeCardMediaRepository(),
    );
  }

  Future<void> pumpDirect(
    WidgetTester tester,
    Widget child, {
    required Size size,
    double textScale = 1,
  }) async {
    await setView(tester, logicalSize: size, textScale: textScale);
    await tester.pumpWidget(
      appWithHome(
        overrides: const <Override>[],
        home: Scaffold(body: SafeArea(child: child)),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('classic complete — реальный маршрут 390×844', (
    WidgetTester tester,
  ) async {
    final List<domain.Card> cards = _cards(2);
    final FakeReviewRepository reviews = FakeReviewRepository();
    await setView(tester, logicalSize: const Size(390, 844));
    await tester.pumpWidget(
      appWithRouter(
        overrides: overrides(cards, reviews),
        routes: decksRoutes(),
        initialLocation: '/decks/deck-1/study',
      ),
    );
    await tester.pumpAndSettle();
    for (final domain.Card card in cards) {
      reviews.previousCard = card;
      await tester.tap(find.byKey(const ValueKey<String>('review-card')));
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey<String>('review-rating-good')),
      );
      await tester.pumpAndSettle();
    }
    await shoot(tester, '01_classic_complete_390x844');
  });

  testWidgets('classic time up — реальный план 390×844', (
    WidgetTester tester,
  ) async {
    final List<domain.Card> cards = _cards(3);
    await setView(tester, logicalSize: const Size(390, 844));
    await tester.pumpWidget(
      appWithHome(
        overrides: overrides(cards, FakeReviewRepository()),
        home: ReviewSessionScreen(
          plan: SessionPlan(
            cards: cards,
            origin: SessionOrigin.constructor,
            timeBudget: const Duration(milliseconds: 1),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.pump(const Duration(milliseconds: 2));
    await tester.pump();
    await shoot(tester, '02_classic_timeup_390x844');
  });

  testWidgets('practice complete — реальный маршрут 390×844', (
    WidgetTester tester,
  ) async {
    final List<domain.Card> cards = _cards(2);
    await setView(tester, logicalSize: const Size(390, 844));
    await tester.pumpWidget(
      appWithRouter(
        overrides: overrides(cards, FakeReviewRepository()),
        routes: decksRoutes(),
        initialLocation: '/decks/deck-1/practice',
      ),
    );
    await tester.pumpAndSettle();
    for (int index = 0; index < cards.length; index++) {
      await tester.tap(find.byKey(const ValueKey<String>('practice-card')));
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey<String>('review-rating-good')),
      );
      await tester.pumpAndSettle();
    }
    await shoot(tester, '03_practice_complete_390x844');
  });

  testWidgets('feed end — реальный маршрут 390×844', (
    WidgetTester tester,
  ) async {
    final List<domain.Card> cards = _cards(2);
    await setView(tester, logicalSize: const Size(390, 844));
    await tester.pumpWidget(
      appWithRouter(
        overrides: overrides(cards, FakeReviewRepository()),
        routes: decksRoutes(),
        initialLocation: '/decks/deck-1/feed',
      ),
    );
    await tester.pumpAndSettle();
    final Finder pageView = find.byKey(
      const ValueKey<String>('feed-page-view'),
    );
    for (int index = 0; index < cards.length; index++) {
      await tester.fling(pageView, const Offset(0, -420), 1400);
      await tester.pumpAndSettle();
    }
    await shoot(tester, '04_feed_end_390x844');
  });

  testWidgets('feed time up — реальный план 390×844', (
    WidgetTester tester,
  ) async {
    final List<domain.Card> cards = _cards(2);
    await setView(tester, logicalSize: const Size(390, 844));
    await tester.pumpWidget(
      appWithHome(
        overrides: overrides(cards, FakeReviewRepository()),
        home: FeedSessionScreen(
          plan: SessionPlan(
            cards: cards,
            origin: SessionOrigin.constructor,
            timeBudget: const Duration(milliseconds: 1),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.pump(const Duration(milliseconds: 2));
    await tester.pump();
    await shoot(tester, '05_feed_timeup_390x844');
  });

  testWidgets('empty daily limit — production view 390×844', (
    WidgetTester tester,
  ) async {
    await pumpDirect(
      tester,
      Builder(
        builder: (BuildContext context) {
          final AppLocalizations l10n = AppLocalizations.of(context);
          return ReviewCompletionEmptyView(
            title: l10n.reviewDailyLimitTitle,
            message: l10n.reviewDailyLimitMessage,
            onContinue: () {},
            onPractice: () {},
            onBack: () {},
          );
        },
      ),
      size: const Size(390, 844),
    );
    await shoot(tester, '06_empty_daily_limit_390x844');
  });

  testWidgets('adaptive matrix — classic C 100/130/150 %', (
    WidgetTester tester,
  ) async {
    const ClassicCompletion data = ClassicCompletion(
      ratedCount: 12,
      totalCount: 12,
      ratingCounts: SessionRatingCounts(again: 3, hard: 2, good: 5, easy: 2),
      elapsed: Duration(minutes: 4, seconds: 12),
      origin: SessionCompletionOrigin.deck,
    );
    final List<(Size, double, String)> variants = <(Size, double, String)>[
      (const Size(360, 800), 1, '07_classic_360x800_100'),
      (const Size(430, 932), 1, '08_classic_430x932_100'),
      (const Size(390, 844), 1.3, '09_classic_390x844_130'),
      (const Size(390, 844), 1.5, '10_classic_390x844_150'),
      (const Size(360, 800), 1.5, '11_classic_360x800_150'),
      (const Size(430, 932), 1.5, '12_classic_430x932_150'),
    ];
    for (final (Size size, double scale, String name) in variants) {
      await pumpDirect(
        tester,
        SessionCompletionView(data: data, onPrimary: () {}),
        size: size,
        textScale: scale,
      );
      await shoot(tester, name);
    }
  });

  testWidgets('feed end 150 % — CTA и свайп-совместимая раскладка', (
    WidgetTester tester,
  ) async {
    const FeedEndCompletion data = FeedEndCompletion(
      totalCount: 9,
      origin: SessionCompletionOrigin.deck,
    );
    await pumpDirect(
      tester,
      const SessionCompletionView(
        data: data,
        onPrimary: _noop,
        allowSheetScroll: false,
      ),
      size: const Size(360, 800),
      textScale: 1.5,
    );
    await shoot(tester, '13_feed_end_360x800_150');
  });

  testWidgets('Другие сценарии на 150 %', (WidgetTester tester) async {
    const PracticeCompletion practice = PracticeCompletion(
      ratedCount: 8,
      totalCount: 8,
      origin: SessionCompletionOrigin.deck,
    );
    await pumpDirect(
      tester,
      const SessionCompletionView(data: practice, onPrimary: _noop),
      size: const Size(360, 800),
      textScale: 1.5,
    );
    await shoot(tester, '14_practice_360x800_150');

    const ClassicTimeUpCompletion timeUp = ClassicTimeUpCompletion(
      ratedCount: 7,
      totalCount: 20,
      ratingCounts: SessionRatingCounts(again: 2, hard: 1, good: 3, easy: 1),
      elapsed: Duration(minutes: 3),
      origin: SessionCompletionOrigin.constructor,
    );
    await pumpDirect(
      tester,
      const SessionCompletionView(data: timeUp, onPrimary: _noop),
      size: const Size(390, 844),
      textScale: 1.5,
    );
    await shoot(tester, '15_classic_timeup_390x844_150');

    const FeedTimeUpCompletion feedTimeUp = FeedTimeUpCompletion(
      currentPosition: 3,
      totalCount: 9,
      origin: SessionCompletionOrigin.deck,
    );
    await pumpDirect(
      tester,
      const SessionCompletionView(data: feedTimeUp, onPrimary: _noop),
      size: const Size(390, 844),
      textScale: 1.5,
    );
    await shoot(tester, '16_feed_timeup_390x844_150');
  });

  testWidgets('empty: все действия и 150 %', (WidgetTester tester) async {
    await pumpDirect(
      tester,
      Builder(
        builder: (BuildContext context) {
          final AppLocalizations l10n = AppLocalizations.of(context);
          return ReviewCompletionEmptyView(
            title: l10n.reviewDailyLimitTitle,
            message: l10n.reviewDailyLimitMessage,
            onContinue: () {},
            onPractice: () {},
            onBack: () {},
          );
        },
      ),
      size: const Size(360, 800),
      textScale: 1.5,
    );
    await shoot(tester, '17_empty_daily_limit_360x800_150');
  });
}

void _noop() {}
