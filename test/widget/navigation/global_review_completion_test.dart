import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' hide Card;

import 'package:tezo/domain/cards/card.dart';
import 'package:tezo/domain/decks/deck_summary.dart';
import 'package:tezo/domain/session/session_origin.dart';
import 'package:tezo/l10n/app_localizations.dart';
import 'package:tezo/ui/decks/deck_screen.dart';
import 'package:tezo/ui/decks/decks_screen.dart';
import 'package:tezo/ui/review/completion/session_completion_view.dart';
import 'package:tezo/ui/review/review_session_screen.dart';
import 'package:tezo/ui/router/app_router.dart';
import 'package:tezo/ui/session/session_constructor_screen.dart';

import '../../helpers/decks_fakes.dart';
import '../../helpers/pump_app.dart';
import '../../helpers/review_fakes.dart';

/// REDESIGN-28: источник запуска сессии и возврат после завершения.
///
/// Тесты идут по реальным цепочкам: главная → `GlobalReviewPlanner` →
/// `/session/classic` → `ReviewSessionScreen` → completion → CTA → destination;
/// экран колоды → классика; конструктор → классика. Статистика и очередь не
/// пересчитываются здесь — проверяется только происхождение и маршрут.
void main() {
  late FakeReviewRepository reviews;
  late FakeCardRepository cards;
  final DateTime now = DateTime.now();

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

  List<DeckSummary> globalSummaries() => <DeckSummary>[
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

  Future<void> pumpApp(
    WidgetTester tester, {
    required List<Card> sourceCards,
    required List<DeckSummary> summaries,
    String initialLocation = AppRoutes.decksPath,
    Size size = const Size(390, 844),
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    cards = FakeCardRepository(cards: sourceCards);
    reviews = FakeReviewRepository();
    await tester.pumpWidget(
      appWithAppRouter(
        overrides: decksOverrides(
          deckRepository: FakeDeckRepository(summaries: summaries),
          cardRepository: cards,
          reviewRepository: reviews,
        ),
        initialLocation: initialLocation,
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> answerCard(WidgetTester tester, {required Card card}) async {
    reviews.previousCard = card;
    await tester.tap(find.byKey(const ValueKey<String>('review-card')));
    await tester.pumpAndSettle();
    // SM-007: Good на карточке без `fsrs_json` оставляет Learning и уводит
    // сессию в ожидание повтора. Для проверки маршрутов завершения нужна
    // оценка, которая сразу переводит карточку в Review, — Easy.
    await tester.tap(find.byKey(const ValueKey<String>('review-rating-easy')));
    await tester.pumpAndSettle();
  }

  Future<void> startGlobalStudy(WidgetTester tester) async {
    await tester.tap(
      find.byKey(const ValueKey<String>('decks-global-study-button')),
    );
    await tester.pumpAndSettle();
    expect(find.byType(ReviewSessionScreen), findsOneWidget);
  }

  testWidgets(
    'A. глобальная очередь: origin globalReview, CTA «К колодам» → библиотека',
    (WidgetTester tester) async {
      await pumpApp(
        tester,
        sourceCards: dueCards(),
        summaries: globalSummaries(),
      );
      await startGlobalStudy(tester);

      // Источник не теряется на реальной цепочке planner → extra → screen.
      expect(
        tester
            .widget<ReviewSessionScreen>(find.byType(ReviewSessionScreen))
            .plan
            ?.origin,
        SessionOrigin.globalReview,
      );

      final List<Card> planned = dueCards();
      await answerCard(tester, card: planned[0]);
      await answerCard(tester, card: planned[1]);

      final AppLocalizations l10n = l10nOf(tester);
      expect(find.byType(SessionCompletionView), findsOneWidget);
      expect(find.text(l10n.sessionCompletionToDecks), findsOneWidget);
      expect(find.text(l10n.sessionCompletionToConstructor), findsNothing);
      expect(find.text(l10n.sessionCompletionToDeck), findsNothing);

      await tester.tap(find.byKey(const ValueKey<String>('completion-cta')));
      await tester.pumpAndSettle();

      expect(find.byType(DecksScreen), findsOneWidget);
      expect(find.byType(ReviewSessionScreen), findsNothing);
      expect(find.byType(SessionConstructorScreen), findsNothing);
    },
  );

  testWidgets(
    'E. повторный запуск снова globalReview; отмена не открывает completion',
    (WidgetTester tester) async {
      await pumpApp(
        tester,
        sourceCards: dueCards(),
        summaries: globalSummaries(),
      );

      await startGlobalStudy(tester);
      expect(
        tester
            .widget<ReviewSessionScreen>(find.byType(ReviewSessionScreen))
            .plan
            ?.origin,
        SessionOrigin.globalReview,
      );
      // Отмена незавершённой сессии: подтверждение выхода и возврат на главную
      // без completion-экрана.
      await tester.tap(find.byKey(const ValueKey<String>('review-close')));
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey<String>('review-exit-confirm')),
      );
      await tester.pumpAndSettle();
      expect(find.byType(DecksScreen), findsOneWidget);
      expect(find.byType(SessionCompletionView), findsNothing);

      // Повторный запуск: план снова получает правильный источник.
      await startGlobalStudy(tester);
      expect(
        tester
            .widget<ReviewSessionScreen>(find.byType(ReviewSessionScreen))
            .plan
            ?.origin,
        SessionOrigin.globalReview,
      );
    },
  );

  testWidgets('B. колода: origin deck, CTA «К колоде» → экран той же колоды', (
    WidgetTester tester,
  ) async {
    await pumpApp(
      tester,
      sourceCards: deckCards(),
      summaries: <DeckSummary>[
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

    final List<Card> planned = deckCards();
    await answerCard(tester, card: planned[0]);
    await answerCard(tester, card: planned[1]);

    expect(find.byType(SessionCompletionView), findsOneWidget);
    expect(find.text(l10n.sessionCompletionToDeck), findsOneWidget);
    expect(find.text(l10n.sessionCompletionToDecks), findsNothing);

    await tester.tap(find.byKey(const ValueKey<String>('completion-cta')));
    await tester.pumpAndSettle();

    expect(find.byType(DeckScreen), findsOneWidget);
    expect(find.text('Испанский'), findsOneWidget);
    expect(find.byType(DecksScreen), findsNothing);
  });

  testWidgets(
    'C. конструктор: origin constructor, CTA «К конструктору» → конструктор',
    (WidgetTester tester) async {
      await pumpApp(
        tester,
        sourceCards: deckCards(),
        summaries: <DeckSummary>[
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
      expect(
        tester
            .widget<ReviewSessionScreen>(find.byType(ReviewSessionScreen))
            .plan
            ?.origin,
        SessionOrigin.constructor,
      );

      final List<Card> planned = deckCards();
      await answerCard(tester, card: planned[0]);
      await answerCard(tester, card: planned[1]);

      expect(find.byType(SessionCompletionView), findsOneWidget);
      expect(find.text(l10n.sessionCompletionToConstructor), findsOneWidget);
      expect(find.text(l10n.sessionCompletionToDecks), findsNothing);

      await tester.tap(find.byKey(const ValueKey<String>('completion-cta')));
      await tester.pumpAndSettle();

      expect(find.byType(SessionConstructorScreen), findsOneWidget);
      expect(find.byType(DecksScreen), findsNothing);
      expect(find.byType(ReviewSessionScreen), findsNothing);
    },
  );
}
