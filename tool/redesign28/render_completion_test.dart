// Скриншот-харнесс REDESIGN-28: реальные Flutter-рендеры completion по
// источникам запуска (глобальная очередь / колода / конструктор).
//
//   fvm flutter test tool/redesign28/render_completion_test.dart --no-pub \
//       --update-goldens --tags golden
//
// Каталог `tool/` не входит в CI; PNG пишутся в
// `Redesign/audit/final/completion_r28/flutter/`.
//
// Визуальная матрица — production `SessionCompletionView` с тем же data-классом
// и origin, что приходит из реальной сессии. Дополнительно снимается реальная
// цепочка (Home → GlobalReviewPlanner → /session/classic → completion → CTA →
// destination), чтобы подтвердить не только подпись, но и маршрут.
@Tags(<String>['golden'])
library;

import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' hide Card;

import 'package:tezo/domain/cards/card.dart';
import 'package:tezo/domain/decks/deck_summary.dart';
import 'package:tezo/domain/session/session_origin.dart';
import 'package:tezo/l10n/app_localizations.dart';
import 'package:tezo/ui/decks/deck_screen.dart';
import 'package:tezo/ui/decks/decks_screen.dart';
import 'package:tezo/ui/review/completion/session_completion_data.dart';
import 'package:tezo/ui/review/completion/session_completion_view.dart';
import 'package:tezo/ui/review/review_session_screen.dart';
import 'package:tezo/ui/router/app_router.dart';
import 'package:tezo/ui/session/session_constructor_screen.dart';

import '../../test/helpers/decks_fakes.dart';
import '../../test/helpers/pump_app.dart';
import '../../test/helpers/review_fakes.dart';

const String _shotDir = '../../Redesign/audit/final/completion_r28/flutter';
const String _assetDir = 'build/windows/x64/runner/Debug/data/flutter_assets';

String get _absShotDir =>
    '${Directory.current.path}/Redesign/audit/final/'
    'completion_r28/flutter';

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

/// Одинаковые данные завершения: различие только в источнике/CTA.
SessionCompletionData _completion(SessionOrigin origin) => ClassicCompletion(
  ratedCount: 12,
  totalCount: 12,
  ratingCounts: const SessionRatingCounts(again: 3, hard: 2, good: 5, easy: 2),
  elapsed: const Duration(minutes: 4, seconds: 12),
  origin: origin,
);

String _expectedCta(AppLocalizations l10n, SessionOrigin origin) =>
    switch (origin) {
      SessionOrigin.globalReview => l10n.sessionCompletionToDecks,
      SessionOrigin.constructor => l10n.sessionCompletionToConstructor,
      SessionOrigin.deck => l10n.sessionCompletionToDeck,
    };

void main() {
  setUpAll(() async {
    Directory(_absShotDir).createSync(recursive: true);
    await _loadFonts();
  });

  Future<void> shoot(WidgetTester tester, String name) async {
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('$_shotDir/$name.png'),
    );
  }

  Future<void> setView(
    WidgetTester tester,
    Size size,
    double scale, {
    double dpr = 2,
  }) async {
    tester.view.physicalSize = size * dpr;
    tester.view.devicePixelRatio = dpr;
    tester.platformDispatcher.textScaleFactorTestValue = scale;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    addTearDown(tester.view.reset);
  }

  // --- Матрица completion: 3 источника × телефон/desktop × 100/150 % -------
  testWidgets('completion: origin × 390×844/1280×800 × 100/150 %', (
    WidgetTester tester,
  ) async {
    const List<(Size, double, String)> variants = <(Size, double, String)>[
      (Size(390, 844), 1, 'phone_100'),
      (Size(390, 844), 1.5, 'phone_150'),
      (Size(1280, 800), 1, 'desktop_100'),
      (Size(1280, 800), 1.5, 'desktop_150'),
    ];
    for (final SessionOrigin origin in SessionOrigin.values) {
      for (final (Size size, double scale, String suffix) in variants) {
        await setView(tester, size, scale);
        await tester.pumpWidget(
          appWithHome(
            overrides: const <Override>[],
            home: Scaffold(
              body: SafeArea(
                child: SessionCompletionView(
                  data: _completion(origin),
                  onPrimary: () {},
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final AppLocalizations l10n = AppLocalizations.of(
          tester.element(find.byType(Scaffold).first),
        );
        expect(tester.takeException(), isNull);
        expect(find.text(_expectedCta(l10n, origin)), findsOneWidget);
        await shoot(
          tester,
          'completion_${origin.name}_${size.width.toInt()}x'
          '${size.height.toInt()}_$suffix',
        );
      }
    }
  });

  // --- Реальная цепочка: источник → completion → CTA → destination ---------
  final DateTime now = DateTime.now();
  late FakeReviewRepository reviews;

  List<Card> dueCards() => <Card>[
    makeCard(
      id: 'global-1',
      deckId: 'deck-1',
      front: 'Первый глобальный вопрос',
      back: 'Первый ответ',
      state: CardState.review,
      due: now.subtract(const Duration(hours: 2)),
      createdAt: now.subtract(const Duration(days: 10)),
    ),
    makeCard(
      id: 'global-2',
      deckId: 'deck-2',
      front: 'Второй глобальный вопрос',
      back: 'Второй ответ',
      state: CardState.review,
      due: now.subtract(const Duration(hours: 1)),
      createdAt: now.subtract(const Duration(days: 9)),
    ),
  ];

  List<Card> deckCards() => <Card>[
    makeCard(
      id: 'deck-1-a',
      deckId: 'deck-1',
      front: 'Вопрос колоды А',
      back: 'Ответ А',
      createdAt: DateTime.utc(2026, 11, 20, 10),
    ),
    makeCard(
      id: 'deck-1-b',
      deckId: 'deck-1',
      front: 'Вопрос колоды Б',
      back: 'Ответ Б',
      createdAt: DateTime.utc(2026, 11, 20, 10, 1),
    ),
  ];

  List<DeckSummary> summaries() => <DeckSummary>[
    makeSummary(
      id: 'deck-1',
      name: 'История',
      totalCards: 1,
      inProgressCards: 1,
      dueCards: 1,
    ),
    makeSummary(
      id: 'deck-2',
      name: 'Биология',
      totalCards: 1,
      inProgressCards: 1,
      dueCards: 1,
    ),
  ];

  Future<void> pumpApp(
    WidgetTester tester, {
    required List<Card> sourceCards,
    required List<DeckSummary> decks,
    String initialLocation = AppRoutes.decksPath,
    Size size = const Size(390, 844),
  }) async {
    await setView(tester, size, 1);
    reviews = FakeReviewRepository();
    await tester.pumpWidget(
      appWithAppRouter(
        overrides: decksOverrides(
          deckRepository: FakeDeckRepository(summaries: decks),
          cardRepository: FakeCardRepository(cards: sourceCards),
          reviewRepository: reviews,
        ),
        initialLocation: initialLocation,
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> rateAll(WidgetTester tester, List<Card> planned) async {
    for (final Card card in planned) {
      reviews.previousCard = card;
      await tester.tap(find.byKey(const ValueKey<String>('review-card')));
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey<String>('review-rating-good')),
      );
      await tester.pumpAndSettle();
    }
  }

  testWidgets('цепочка globalReview → «К колодам» → библиотека колод', (
    WidgetTester tester,
  ) async {
    await pumpApp(tester, sourceCards: dueCards(), decks: summaries());
    await tester.tap(
      find.byKey(const ValueKey<String>('decks-global-study-button')),
    );
    await tester.pumpAndSettle();
    expect(find.byType(ReviewSessionScreen), findsOneWidget);
    await rateAll(tester, dueCards());

    final AppLocalizations l10n = l10nOf(tester);
    expect(find.text(l10n.sessionCompletionToDecks), findsOneWidget);
    await shoot(tester, 'chain_global_completion_390x844');

    await tester.tap(find.byKey(const ValueKey<String>('completion-cta')));
    await tester.pumpAndSettle();
    expect(find.byType(DecksScreen), findsOneWidget);
    expect(find.byType(SessionConstructorScreen), findsNothing);
    await shoot(tester, 'chain_global_after_cta_390x844');
  });

  testWidgets('цепочка deck → «К колоде» → экран колоды', (
    WidgetTester tester,
  ) async {
    await pumpApp(
      tester,
      sourceCards: deckCards(),
      decks: <DeckSummary>[
        makeSummary(
          id: 'deck-1',
          name: 'Испанский',
          totalCards: 2,
          newCards: 2,
        ),
      ],
      initialLocation: AppRoutes.deckPath('deck-1'),
      size: const Size(1280, 800),
    );
    final AppLocalizations l10n = l10nOf(tester);
    await tester.tap(find.text(l10n.reviewStartSession));
    await tester.pumpAndSettle();
    await tester.tap(find.text(l10n.reviewModeClassic));
    await tester.pumpAndSettle();
    expect(find.byType(ReviewSessionScreen), findsOneWidget);
    await rateAll(tester, deckCards());

    expect(find.text(l10n.sessionCompletionToDeck), findsOneWidget);
    await shoot(tester, 'chain_deck_completion_1280x800');

    await tester.tap(find.byKey(const ValueKey<String>('completion-cta')));
    await tester.pumpAndSettle();
    expect(find.byType(DeckScreen), findsOneWidget);
    await shoot(tester, 'chain_deck_after_cta_1280x800');
  });

  testWidgets('цепочка constructor → «К конструктору» → конструктор', (
    WidgetTester tester,
  ) async {
    await pumpApp(
      tester,
      sourceCards: deckCards(),
      decks: <DeckSummary>[
        makeSummary(
          id: 'deck-1',
          name: 'Испанский',
          totalCards: 2,
          newCards: 2,
        ),
      ],
      initialLocation: AppRoutes.constructorDeckPath('deck-1'),
      size: const Size(1280, 800),
    );
    final AppLocalizations l10n = l10nOf(tester);
    await tester.tap(find.byKey(const ValueKey<String>('constructor-start')));
    await tester.pumpAndSettle();
    expect(find.byType(ReviewSessionScreen), findsOneWidget);
    await rateAll(tester, deckCards());

    expect(find.text(l10n.sessionCompletionToConstructor), findsOneWidget);
    await shoot(tester, 'chain_constructor_completion_1280x800');

    await tester.tap(find.byKey(const ValueKey<String>('completion-cta')));
    await tester.pumpAndSettle();
    expect(find.byType(SessionConstructorScreen), findsOneWidget);
    await shoot(tester, 'chain_constructor_after_cta_1280x800');
  });
}
