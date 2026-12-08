// RM-14 / F-12 · profile-измерение кадров (временный harness).
//
// Запуск (Windows desktop, profile-режим — реальные FrameTiming движка):
//   fvm flutter drive --profile -d windows ^
//     --driver=test_driver/integration_test.dart ^
//     --target=integration_test/rm14_ticker_profile_test.dart
//
// Сценарий: Match 360 × 800 @150 % + OpenDyslexic, 6 пар (12 плиток).
// Снимаются FrameTiming.buildDuration/rasterDuration:
//  * «idle» — таймер не запущен, кадров нет;
//  * «ticking» — часы идут, тик каждые 100 мс (как в production).
//
// В profile-режиме `debugOnRebuildDirtyWidget` недоступен (assert-stripped),
// поэтому работа меряется длительностью фаз кадра, а не счётчиками.
library;

import 'package:flutter/scheduler.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart' hide Card;

import 'package:tezo/domain/cards/card.dart';
import 'package:tezo/l10n/app_localizations.dart';
import 'package:tezo/ui/study/match_screen.dart';
import 'package:tezo/ui/theme/app_theme.dart';

import '../test/helpers/decks_fakes.dart';
import '../test/helpers/pump_app.dart';
import '../test/helpers/review_fakes.dart';

const Size _size = Size(360, 800);

List<Card> _cards() => <Card>[
  for (int index = 0; index < 6; index++)
    makeCard(
      id: 'card-$index',
      deckId: 'deck-1',
      front: 'Понятие ${index + 1}',
      back: 'Определение ${index + 1}',
    ),
];

void _report(String label, List<FrameTiming> timings) {
  final List<double> build = <double>[
    for (final FrameTiming timing in timings)
      timing.buildDuration.inMicroseconds.toDouble(),
  ]..sort();
  final List<double> raster = <double>[
    for (final FrameTiming timing in timings)
      timing.rasterDuration.inMicroseconds.toDouble(),
  ]..sort();
  if (build.isEmpty) {
    // ignore: avoid_print
    print('RM-14 PROFILE $label: нет кадров');
    return;
  }
  double p(double q) => build[((build.length - 1) * q).round()];
  double pr(double q) => raster[((raster.length - 1) * q).round()];
  // ignore: avoid_print
  print(
    'RM-14 PROFILE $label: frames=${build.length} '
    'build_us p50=${p(0.5).toStringAsFixed(0)} p90=${p(0.9).toStringAsFixed(0)} '
    'p99=${p(0.99).toStringAsFixed(0)} max=${build.last.toStringAsFixed(0)} '
    '| raster_us p50=${pr(0.5).toStringAsFixed(0)} '
    'p99=${pr(0.99).toStringAsFixed(0)} max=${raster.last.toStringAsFixed(0)}',
  );
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('RM-14 profile: тик таймера против простоя', (
    WidgetTester tester,
  ) async {
    final FakeReviewRepository reviews = FakeReviewRepository();
    final List<Card> cards = _cards();
    reviews.previousCard = cards.first;
    final GlobalKey<NavigatorState> nav = GlobalKey<NavigatorState>();
    final GoRouter router = GoRouter(
      initialLocation: '/decks/deck-1/match',
      navigatorKey: nav,
      routes: <GoRoute>[
        GoRoute(
          path: '/decks/deck-1/match',
          builder: (BuildContext context, GoRouterState state) => MediaQuery(
            data: const MediaQueryData(
              size: _size,
              textScaler: TextScaler.linear(1.5),
              devicePixelRatio: 1,
            ),
            child: const SizedBox(
              width: 360,
              height: 800,
              child: ColoredBox(
                color: Color(0xFFF5F3EE),
                child: MatchScreen(deckId: 'deck-1'),
              ),
            ),
          ),
        ),
      ],
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: decksOverrides(
          deckRepository: FakeDeckRepository(),
          cardRepository: FakeCardRepository(cards: cards),
          reviewRepository: reviews,
          matchBestStore: FakeMatchBestStore(
            bestByDeck: <String, int>{'deck-1': 5000},
          ),
        ),
        child: MaterialApp.router(
          locale: const Locale('ru'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: ruLocalizationDelegates,
          theme: AppTheme.light(dyslexiaFont: true),
          routerConfig: router,
        ),
      ),
    );
    await tester.pumpAndSettle();

    List<FrameTiming>? sink;
    void collect(List<FrameTiming> timings) => sink?.addAll(timings);

    // --- idle: часы стоят, экран не меняется ---
    final List<FrameTiming> idle = <FrameTiming>[];
    sink = idle;
    tester.binding.addTimingsCallback(collect);
    final Stopwatch idleSw = Stopwatch()..start();
    while (idleSw.elapsed < const Duration(seconds: 3)) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    sink = null;

    // --- первый тап запускает часы; снимаем кадры идущего таймера ---
    final Finder firstTile = find.byWidgetPredicate((Widget widget) {
      final Key? key = widget.key;
      return key is ValueKey<String> &&
          key.value.startsWith('match-tile-') &&
          !key.value.startsWith('match-tile-face-');
    });
    await tester.tap(firstTile.first);
    await tester.pump();

    final List<FrameTiming> ticking = <FrameTiming>[];
    sink = ticking;
    final Stopwatch tickSw = Stopwatch()..start();
    while (tickSw.elapsed < const Duration(seconds: 4)) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    sink = null;
    tester.binding.removeTimingsCallback(collect);

    _report('idle', idle);
    _report('ticking', ticking);
    expect(ticking, isNotEmpty);
  });
}
