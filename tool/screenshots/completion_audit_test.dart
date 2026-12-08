// REDESIGN-11, этап A: реальные скриншоты текущих состояний завершения.
//
// Только аудит: harness не меняет `lib/` и не входит в CI. Числовые значения в
// кадрах `*_demo` — демонстрационные и помечены в имени файла и README.
//
//   fvm flutter test tool/screenshots/completion_audit_test.dart --no-pub \
//       --update-goldens
//
// PNG: `Redesign/screens/completion/current/` (DPR 2).
@Tags(<String>['golden'])
library;

import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' hide Card;

import 'package:tezo/domain/cards/card.dart' as domain;
import 'package:tezo/domain/decks/deck_summary.dart';
import 'package:tezo/domain/scheduling/rating.dart';
import 'package:tezo/domain/session/session_origin.dart';
import 'package:tezo/domain/session/session_plan.dart';
import 'package:tezo/ui/review/feed_session_screen.dart';
import 'package:tezo/ui/review/classic/classic_study_app_bar.dart';
import 'package:tezo/ui/review/classic/classic_study_theme.dart';
import 'package:tezo/ui/review/completion/session_completion_data.dart';
import 'package:tezo/ui/review/completion/session_completion_view.dart';

import '../../test/helpers/decks_fakes.dart';
import '../../test/helpers/pump_app.dart';
import '../../test/helpers/review_fakes.dart';

const String _shotDir = '../../Redesign/screens/completion/current';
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

domain.Card _card(String id, {String? front, String? back}) => makeCard(
  id: id,
  deckId: 'deck-1',
  front: front ?? 'Контрольный вопрос $id',
  back: back ?? 'Контрольный ответ $id',
  state: domain.CardState.review,
  due: DateTime.utc(2025, 1, 1).add(Duration(minutes: int.parse(id))),
  createdAt: DateTime.utc(2025, 1, 1),
);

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

  Future<void> pumpClassicState(
    WidgetTester tester, {
    required Size logicalSize,
    required Widget body,
    required int current,
    required int total,
    double textScale = 1,
  }) async {
    await setView(tester, logicalSize: logicalSize, textScale: textScale);
    await tester.pumpWidget(
      appWithHome(
        overrides: const <Override>[],
        home: Builder(
          builder: (BuildContext context) => Scaffold(
            backgroundColor: ClassicStudyTheme.canvas(context),
            appBar: ClassicStudyAppBar(
              title: 'Биология клетки',
              current: current,
              total: total,
              onClose: () {},
              undoEnabled: false,
              onUndo: () {},
              showClose: false,
              showProgress: false,
            ),
            body: body,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> shoot(WidgetTester tester, String name) async {
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('$_shotDir/$name.png'),
    );
  }

  Future<void> pumpRoute(
    WidgetTester tester,
    String location,
    List<domain.Card> cards, {
    Size logicalSize = const Size(390, 844),
  }) async {
    await setView(tester, logicalSize: logicalSize);
    await tester.pumpWidget(
      appWithRouter(
        overrides: decksOverrides(
          deckRepository: FakeDeckRepository(
            summaries: _summaries(cards.length),
          ),
          cardRepository: FakeCardRepository(cards: cards),
          reviewRepository: FakeReviewRepository(),
          practiceRepository: FakePracticeRepository(),
          cardMediaRepository: FakeCardMediaRepository(),
        ),
        routes: decksRoutes(),
        initialLocation: location,
      ),
    );
    await tester.pumpAndSettle();
  }

  const Map<Rating, int> standardCounts = <Rating, int>{
    Rating.again: 3,
    Rating.hard: 2,
    Rating.good: 5,
    Rating.easy: 2,
  };
  const Map<Rating, int> lowCounts = <Rating, int>{
    Rating.again: 4,
    Rating.hard: 2,
    Rating.good: 2,
    Rating.easy: 0,
  };

  SessionRatingCounts countsOf(Map<Rating, int> counts) => SessionRatingCounts(
    again: counts[Rating.again] ?? 0,
    hard: counts[Rating.hard] ?? 0,
    good: counts[Rating.good] ?? 0,
    easy: counts[Rating.easy] ?? 0,
  );

  Widget completed({
    int rated = 12,
    Map<Rating, int> counts = standardCounts,
    Duration elapsed = const Duration(minutes: 4, seconds: 12),
  }) => SessionCompletionView(
    data: ClassicCompletion(
      ratedCount: rated,
      totalCount: rated,
      ratingCounts: countsOf(counts),
      elapsed: elapsed,
      origin: SessionCompletionOrigin.deck,
    ),
    onPrimary: () {},
  );

  testWidgets('390×844: классическая сессия завершена (демо)', (
    WidgetTester tester,
  ) async {
    await pumpClassicState(
      tester,
      logicalSize: const Size(390, 844),
      current: 12,
      total: 12,
      body: completed(),
    );
    await shoot(tester, 'classic_completed_390x844_demo');
  });

  testWidgets('360×800: классическая сессия завершена (демо)', (
    WidgetTester tester,
  ) async {
    await pumpClassicState(
      tester,
      logicalSize: const Size(360, 800),
      current: 12,
      total: 12,
      body: completed(),
    );
    await shoot(tester, 'classic_completed_360x800_demo');
  });

  testWidgets('430×932: классическая сессия завершена (демо)', (
    WidgetTester tester,
  ) async {
    await pumpClassicState(
      tester,
      logicalSize: const Size(430, 932),
      current: 12,
      total: 12,
      body: completed(),
    );
    await shoot(tester, 'classic_completed_430x932_demo');
  });

  testWidgets('390×844: завершение, кегль 130 % (демо)', (
    WidgetTester tester,
  ) async {
    await pumpClassicState(
      tester,
      logicalSize: const Size(390, 844),
      current: 12,
      total: 12,
      textScale: 1.3,
      body: completed(),
    );
    await shoot(tester, 'classic_completed_390x844_text130_demo');
  });

  testWidgets('390×844: завершение, кегль 150 % (демо)', (
    WidgetTester tester,
  ) async {
    await pumpClassicState(
      tester,
      logicalSize: const Size(390, 844),
      current: 12,
      total: 12,
      textScale: 1.5,
      body: completed(),
    );
    await shoot(tester, 'classic_completed_390x844_text150_demo');
  });

  testWidgets('390×844: низкая успешность (демо)', (WidgetTester tester) async {
    await pumpClassicState(
      tester,
      logicalSize: const Size(390, 844),
      current: 8,
      total: 8,
      body: completed(
        rated: 8,
        counts: lowCounts,
        elapsed: const Duration(minutes: 3, seconds: 8),
      ),
    );
    await shoot(tester, 'classic_completed_low_390x844_demo');
  });

  testWidgets('390×844: высокая успешность (демо)', (
    WidgetTester tester,
  ) async {
    await pumpClassicState(
      tester,
      logicalSize: const Size(390, 844),
      current: 16,
      total: 16,
      body: completed(
        rated: 16,
        counts: const <Rating, int>{
          Rating.again: 0,
          Rating.hard: 1,
          Rating.good: 9,
          Rating.easy: 6,
        },
        elapsed: const Duration(minutes: 5, seconds: 26),
      ),
    );
    await shoot(tester, 'classic_completed_high_390x844_demo');
  });

  testWidgets('390×844: маленькая сессия (демо)', (WidgetTester tester) async {
    await pumpClassicState(
      tester,
      logicalSize: const Size(390, 844),
      current: 2,
      total: 2,
      body: completed(
        rated: 2,
        counts: const <Rating, int>{
          Rating.again: 0,
          Rating.hard: 0,
          Rating.good: 1,
          Rating.easy: 1,
        },
        elapsed: const Duration(seconds: 42),
      ),
    );
    await shoot(tester, 'classic_completed_small_390x844_demo');
  });

  testWidgets('390×844: время сессии истекло (демо)', (
    WidgetTester tester,
  ) async {
    await pumpClassicState(
      tester,
      logicalSize: const Size(390, 844),
      current: 8,
      total: 20,
      body: SessionCompletionView(
        data: ClassicTimeUpCompletion(
          ratedCount: 7,
          totalCount: 20,
          ratingCounts: const SessionRatingCounts(
            again: 2,
            hard: 1,
            good: 3,
            easy: 1,
          ),
          elapsed: const Duration(minutes: 3),
          origin: SessionCompletionOrigin.deck,
        ),
        onPrimary: () {},
      ),
    );
    await shoot(tester, 'classic_timeup_390x844_demo');
  });

  testWidgets('390×844: конец ленты (реальный маршрут)', (
    WidgetTester tester,
  ) async {
    final List<domain.Card> cards = <domain.Card>[
      for (int i = 1; i <= 3; i++) _card('$i'),
    ];
    await pumpRoute(tester, '/decks/deck-1/feed', cards);
    final Finder pageView = find.byKey(
      const ValueKey<String>('feed-page-view'),
    );
    for (int i = 0; i < 3; i++) {
      await tester.fling(pageView, const Offset(0, -500), 1400);
      await tester.pumpAndSettle();
    }
    await shoot(tester, 'feed_end_390x844');
  });

  testWidgets('390×844: время ленты истекло (реальный маршрут)', (
    WidgetTester tester,
  ) async {
    await setView(tester, logicalSize: const Size(390, 844));
    final List<domain.Card> cards = <domain.Card>[
      for (int i = 1; i <= 3; i++) _card('$i'),
    ];
    await tester.pumpWidget(
      appWithHome(
        overrides: decksOverrides(
          deckRepository: FakeDeckRepository(
            summaries: _summaries(cards.length),
          ),
          cardRepository: FakeCardRepository(cards: cards),
          reviewRepository: FakeReviewRepository(),
          practiceRepository: FakePracticeRepository(),
          cardMediaRepository: FakeCardMediaRepository(),
        ),
        home: FeedSessionScreen(
          plan: SessionPlan(
            cards: cards,
            origin: SessionOrigin.constructor,
            timeBudget: Duration.zero,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.pump(const Duration(milliseconds: 50));
    await shoot(tester, 'feed_timeup_390x844');
  });

  testWidgets('390×844: тренировка завершена (реальный маршрут)', (
    WidgetTester tester,
  ) async {
    final List<domain.Card> cards = <domain.Card>[
      for (int i = 1; i <= 2; i++) _card('$i'),
    ];
    await pumpRoute(tester, '/decks/deck-1/practice', cards);
    for (int i = 0; i < 2; i++) {
      await tester.tap(find.byKey(const ValueKey<String>('practice-card')));
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey<String>('review-rating-good')),
      );
      await tester.pumpAndSettle();
    }
    await shoot(tester, 'practice_completed_390x844');
  });

  testWidgets('390×844: пустая классическая сессия (реальный маршрут)', (
    WidgetTester tester,
  ) async {
    await pumpRoute(tester, '/decks/deck-1/study', const <domain.Card>[]);
    await shoot(tester, 'classic_empty_390x844');
  });

  testWidgets('390×844: диалог досрочного выхода', (WidgetTester tester) async {
    await pumpRoute(tester, '/decks/deck-1/study', <domain.Card>[_card('1')]);
    await tester.tap(find.byKey(const ValueKey<String>('review-close')));
    await tester.pumpAndSettle();
    await shoot(tester, 'classic_exit_dialog_390x844');
  });
}
