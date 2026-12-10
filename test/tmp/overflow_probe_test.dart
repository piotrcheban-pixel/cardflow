import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' hide Card;

import 'package:tezo/domain/decks/deck_summary.dart';

import '../helpers/decks_fakes.dart';
import '../helpers/pump_app.dart';
import '../helpers/review_fakes.dart';

void main() {
  testWidgets('overflow probe 320x150', (WidgetTester tester) async {
    final List<String> errors = <String>[];
    final FlutterExceptionHandler? previous = FlutterError.onError;
    FlutterError.onError = (FlutterErrorDetails details) {
      errors.add(details.toString());
    };
    addTearDown(() => FlutterError.onError = previous);

    tester.view.physicalSize = const Size(320, 720);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 1.5;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpWidget(
      appWithRouter(
        overrides: decksOverrides(
          deckRepository: FakeDeckRepository(
            summaries: <DeckSummary>[
              makeSummary(
                id: 'deck-1',
                name: 'Колода',
                totalCards: 123456,
                newCards: 4321,
                dueCards: 0,
              ),
            ],
          ),
          cardRepository: FakeCardRepository(),
          reviewRepository: FakeReviewRepository(),
        ),
        routes: decksRoutes(),
        initialLocation: '/',
      ),
    );
    await tester.pumpAndSettle();
    for (final String error in errors) {
      // ignore: avoid_print
      print('=== ERROR ===');
      // ignore: avoid_print
      print(error);
    }
    // ignore: avoid_print
    print('count=${errors.length}');
  });
}
