import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' hide Card;

import 'package:tezo/domain/cards/card.dart';
import 'package:tezo/domain/decks/deck_summary.dart';
import 'package:tezo/domain/review/daily_limits.dart';
import 'package:tezo/domain/scheduling/rating.dart';
import 'package:tezo/domain/session/session_origin.dart';
import 'package:tezo/domain/session/session_plan.dart';
import 'package:tezo/domain/settings/app_settings.dart';
import 'package:tezo/l10n/app_localizations.dart';
import 'package:tezo/ui/decks/deck_screen.dart';
import 'package:tezo/ui/review/completion/session_completion_data.dart';
import 'package:tezo/ui/review/completion/session_completion_view.dart';
import 'package:tezo/ui/review/practice_session_screen.dart';
import 'package:tezo/ui/review/review_session_screen.dart';
import 'package:tezo/ui/theme/app_tokens.dart';

import '../../helpers/decks_fakes.dart';
import '../../helpers/pump_app.dart';
import '../../helpers/review_fakes.dart';
import '../../helpers/settings_fakes.dart';

/// Красная фаза итерации 2: экран классической сессии (SPEC A6.4, A7.2) —
/// прогресс, flip-карточка, 4 кнопки с прогнозом, клавиши, undo, «Почему?»,
/// выход и завершение.
void main() {
  late FakeReviewRepository reviews;
  late FakeCardRepository cards;

  List<Override> overridesFor(
    List<Card> deckCards, {
    FakeDeckRepository? decks,
    FakeAppSettingsStore? appSettingsStore,
  }) {
    cards = FakeCardRepository(cards: deckCards);
    reviews = FakeReviewRepository();
    return decksOverrides(
      deckRepository:
          decks ??
          FakeDeckRepository(
            summaries: <DeckSummary>[
              makeSummary(
                id: 'deck-1',
                name: 'Испанский',
                totalCards: deckCards.length,
                newCards: deckCards.length,
              ),
            ],
          ),
      cardRepository: cards,
      reviewRepository: reviews,
      appSettingsStore: appSettingsStore,
    );
  }

  Future<void> pumpSession(
    WidgetTester tester, {
    required List<Override> overrides,
  }) async {
    await tester.pumpWidget(
      appWithRouter(
        overrides: overrides,
        routes: decksRoutes(),
        initialLocation: '/decks/deck-1/study',
      ),
    );
    await tester.pumpAndSettle();
  }

  List<Card> twoCards({String? sourceExcerpt}) => <Card>[
    makeCard(
      id: 'card-1',
      deckId: 'deck-1',
      front: 'Первый вопрос',
      back: 'Первый ответ',
      createdAt: DateTime.utc(2026, 11, 13, 10),
      sourceExcerpt: sourceExcerpt,
    ),
    makeCard(
      id: 'card-2',
      deckId: 'deck-1',
      front: 'Второй вопрос',
      back: 'Второй ответ',
      createdAt: DateTime.utc(2026, 11, 13, 10, 1),
    ),
  ];

  /// Раскрывает ответ текущей карточки — обязательный шаг перед оценкой
  /// (находка F1 аудита: оценка без ответа запрещена).
  Future<void> reveal(WidgetTester tester) async {
    await tester.tap(find.byKey(const ValueKey<String>('review-card')));
    await tester.pumpAndSettle();
  }

  testWidgets('каркас: прогресс, вопрос и крупное действие (G1)', (
    WidgetTester tester,
  ) async {
    await pumpSession(tester, overrides: overridesFor(twoCards()));
    final AppLocalizations l10n = l10nOf(tester);

    expect(find.byType(ReviewSessionScreen), findsOneWidget);
    expect(find.text('Первый вопрос'), findsOneWidget);
    expect(find.text('Первый ответ'), findsNothing, reason: 'ответ скрыт');
    expect(
      find.byKey(const ValueKey<String>('review-progress')),
      findsOneWidget,
    );
    // Аудит v7 (G1): состояние «вопрос» не содержит панели оценок вообще.
    for (final String label in <String>[
      l10n.ratingAgain,
      l10n.ratingHard,
      l10n.ratingGood,
      l10n.ratingEasy,
    ]) {
      expect(find.text(label), findsNothing, reason: 'нет оценок до ответа');
    }
    expect(find.byKey(const ValueKey<String>('review-reveal')), findsOneWidget);
    // Аудит v4 (V24): до раскрытия прогнозы не показываются.
    expect(find.text(l10n.reviewIntervalMinutes(1)), findsNothing);
    expect(find.text(l10n.reviewIntervalMinutes(6)), findsNothing);
    expect(find.text(l10n.reviewIntervalMinutes(10)), findsNothing);
    expect(find.text(l10n.reviewIntervalDays(16)), findsNothing);

    await tester.tap(find.byKey(const ValueKey<String>('review-card')));
    await tester.pumpAndSettle();
    expect(find.text(l10n.ratingGood), findsOneWidget);
    expect(find.text(l10n.ratingHard), findsOneWidget);
    expect(find.text(l10n.ratingAgain), findsOneWidget);
    expect(find.text(l10n.ratingEasy), findsOneWidget);
    // ADR-045: интервалы, номера клавиш и технические подписи убраны из UI;
    // значения по-прежнему считает движок (preview) и применяет FSRS.
    for (final String rating in <String>['again', 'hard', 'good', 'easy']) {
      expect(
        find.byKey(ValueKey<String>('review-interval-$rating')),
        findsNothing,
        reason: 'нет подписи интервала в кнопке',
      );
    }
    expect(find.text(l10n.reviewIntervalMinutes(1)), findsNothing);
    expect(find.text(l10n.reviewIntervalMinutes(6)), findsNothing);
    expect(find.text(l10n.reviewIntervalMinutes(10)), findsNothing);
    expect(find.text(l10n.reviewIntervalDays(16)), findsNothing);
    // G1: главное действие лицевой стороны исчезает после раскрытия.
    expect(find.byKey(const ValueKey<String>('review-reveal')), findsNothing);
  });

  testWidgets('дневной лимит новых карточек из настроек ограничивает сессию', (
    WidgetTester tester,
  ) async {
    final List<Card> deckCards = twoCards();
    final List<Override> overrides = overridesFor(
      deckCards,
      appSettingsStore: FakeAppSettingsStore(
        settings: AppSettings.defaults.copyWith(dailyNewLimit: 1),
      ),
    );
    await pumpSession(tester, overrides: overrides);
    final AppLocalizations l10n = l10nOf(tester);
    reviews.previousCard = deckCards.first;

    expect(find.text('Первый вопрос'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey<String>('review-card')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey<String>('review-rating-good')));
    await tester.pumpAndSettle();

    // SM-007: карточка, оставленная Scheduler в Learning, ждёт повтор,
    // поэтому сессия не завершается — показывается ожидание.
    expect(
      find.byKey(const ValueKey<String>('review-waiting')),
      findsOneWidget,
    );
    expect(find.text(l10n.reviewWaitingPending(1)), findsOneWidget);
    expect(find.text('Второй вопрос'), findsNothing);
    expect(reviews.cardIds, <String>['card-1']);
  });

  testWidgets('тап по карточке раскрывает ответ', (WidgetTester tester) async {
    await pumpSession(tester, overrides: overridesFor(twoCards()));

    await tester.tap(find.byKey(const ValueKey<String>('review-card')));
    await tester.pumpAndSettle();

    // D3: раскрытая карточка показывает и вопрос, и ответ — проверить, на что
    // отвечал, можно без возврата на лицевую сторону.
    expect(find.text('Первый ответ'), findsOneWidget);
    expect(find.text('Первый вопрос'), findsOneWidget);
  });

  // Находка F1 (blocker) аудита и гейт v7 G1: оценка до раскрытия ответа
  // запрещена — иначе расписание FSRS строится по ответам, которых пользователь
  // не видел. После аудита v7 кнопки не «заблокированы», а отсутствуют в дереве.
  testWidgets('оценок до раскрытия нет в дереве, после — ровно четыре (G1)', (
    WidgetTester tester,
  ) async {
    final deckCards = twoCards();
    await pumpSession(tester, overrides: overridesFor(deckCards));
    reviews.previousCard = deckCards.first;
    final AppLocalizations l10n = l10nOf(tester);

    for (final String name in <String>['again', 'hard', 'good', 'easy']) {
      expect(
        find.byKey(ValueKey<String>('review-rating-$name')),
        findsNothing,
        reason: 'до раскрытия панели оценок нет в дереве («$name»)',
      );
    }
    // Подсказка «Оценки откроются после показа ответа» удалена (G1/V7-17).
    expect(
      find.byKey(const ValueKey<String>('review-rating-hint')),
      findsNothing,
    );
    expect(find.text(l10n.reviewRevealRequiredHint), findsNothing);
    // Клавиатурные подсказки-дубли удалены (G5/V7-17).
    expect(
      find.byKey(const ValueKey<String>('review-keyboard-hints-front')),
      findsNothing,
    );
    expect(
      find.byKey(const ValueKey<String>('review-keyboard-hints')),
      findsNothing,
    );

    await reveal(tester);
    int active = 0;
    for (final String name in <String>['again', 'hard', 'good', 'easy']) {
      final FilledButton button = tester.widget<FilledButton>(
        find.byKey(ValueKey<String>('review-rating-$name')),
      );
      expect(button.onPressed, isNotNull, reason: 'после раскрытия «$name»');
      active++;
    }
    expect(active, 4, reason: 'ровно четыре оценки');
  });

  testWidgets('клавиши 1–4 до раскрытия не пишут оценку (F1)', (
    WidgetTester tester,
  ) async {
    await pumpSession(tester, overrides: overridesFor(twoCards()));

    for (final LogicalKeyboardKey key in <LogicalKeyboardKey>[
      LogicalKeyboardKey.digit1,
      LogicalKeyboardKey.digit2,
      LogicalKeyboardKey.digit3,
      LogicalKeyboardKey.digit4,
    ]) {
      await tester.sendKeyEvent(key);
      await tester.pumpAndSettle();
    }

    expect(reviews.ratings, isEmpty);
    expect(find.text('Первый вопрос'), findsOneWidget);
  });

  testWidgets('пробел раскрывает ответ, клавиши 1–4 дают оценки', (
    WidgetTester tester,
  ) async {
    final deckCards = <Card>[
      makeCard(id: 'k1', deckId: 'deck-1', front: 'К1'),
      makeCard(
        id: 'k2',
        deckId: 'deck-1',
        front: 'К2',
        createdAt: DateTime.utc(2026, 11, 13, 10, 1),
      ),
      makeCard(
        id: 'k3',
        deckId: 'deck-1',
        front: 'К3',
        createdAt: DateTime.utc(2026, 11, 13, 10, 2),
      ),
      makeCard(
        id: 'k4',
        deckId: 'deck-1',
        front: 'К4',
        createdAt: DateTime.utc(2026, 11, 13, 10, 3),
      ),
    ];
    await pumpSession(tester, overrides: overridesFor(deckCards));

    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await tester.pumpAndSettle();
    expect(find.text('Ответ'), findsOneWidget);

    for (final LogicalKeyboardKey key in <LogicalKeyboardKey>[
      LogicalKeyboardKey.digit1,
      LogicalKeyboardKey.digit2,
      LogicalKeyboardKey.digit3,
      LogicalKeyboardKey.digit4,
    ]) {
      reviews.previousCard = deckCards.first;
      // Каждая следующая карточка закрыта: сначала раскрываем ответ (F1),
      // затем ставим оценку клавишей.
      await tester.sendKeyEvent(LogicalKeyboardKey.space);
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(key);
      await tester.pumpAndSettle();
    }

    expect(reviews.ratings, <Rating>[
      Rating.again,
      Rating.hard,
      Rating.good,
      Rating.easy,
    ]);
  });

  testWidgets('кнопка «Знаю» пишет оценку и переходит к следующей', (
    WidgetTester tester,
  ) async {
    final deckCards = twoCards();
    await pumpSession(tester, overrides: overridesFor(deckCards));
    reviews.previousCard = deckCards.first;
    final AppLocalizations l10n = l10nOf(tester);
    await tester.tap(find.byKey(const ValueKey<String>('review-card')));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey<String>('review-rating-good')));
    await tester.pumpAndSettle();

    expect(reviews.ratings, <Rating>[Rating.good]);
    expect(reviews.cardIds, <String>['card-1']);
    expect(reviews.modes.single, 'classic');
    expect(find.text('Второй вопрос'), findsOneWidget);
    expect(
      find.byKey(const ValueKey<String>('review-progress')),
      findsOneWidget,
    );
    expect(l10n.reviewTitle, isNotEmpty);
  });

  testWidgets('undo откатывает последнюю оценку и возвращает карточку', (
    WidgetTester tester,
  ) async {
    final deckCards = twoCards();
    await pumpSession(tester, overrides: overridesFor(deckCards));
    reviews.previousCard = deckCards.first;
    await reveal(tester);

    await tester.tap(find.byKey(const ValueKey<String>('review-rating-good')));
    await tester.pumpAndSettle();
    expect(find.text('Второй вопрос'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey<String>('review-undo')));
    await tester.pumpAndSettle();

    expect(reviews.undone, hasLength(1));
    expect(find.text('Первый ответ'), findsOneWidget);
  });

  testWidgets('ошибка записи оценки — сообщение из ARB, карточка на месте', (
    WidgetTester tester,
  ) async {
    final deckCards = twoCards();
    await pumpSession(tester, overrides: overridesFor(deckCards));
    reviews
      ..previousCard = deckCards.first
      ..recordError = StateError('БД недоступна');
    final AppLocalizations l10n = l10nOf(tester);
    await reveal(tester);

    await tester.tap(find.byKey(const ValueKey<String>('review-rating-good')));
    await tester.pumpAndSettle();

    expect(find.text(l10n.reviewSaveError), findsOneWidget);
    expect(find.text('Первый вопрос'), findsOneWidget);
    expect(find.textContaining('БД недоступна'), findsNothing);
  });

  testWidgets('завершение сессии: итог и кнопка «Готово»', (
    WidgetTester tester,
  ) async {
    final deckCards = twoCards();
    await pumpSession(tester, overrides: overridesFor(deckCards));
    final AppLocalizations l10n = l10nOf(tester);

    reviews.previousCard = deckCards.first;
    await reveal(tester);
    await tester.tap(find.byKey(const ValueKey<String>('review-rating-easy')));
    await tester.pumpAndSettle();
    reviews.previousCard = deckCards.last;
    await reveal(tester);
    await tester.tap(find.byKey(const ValueKey<String>('review-rating-easy')));
    await tester.pumpAndSettle();

    expect(find.text(l10n.sessionCompletionTitle), findsOneWidget);
    expect(
      find.byKey(const ValueKey<String>('completion-result')),
      findsOneWidget,
    );
    expect(find.text(l10n.sessionCompletionRatedUnit(2)), findsOneWidget);
    expect(find.text(l10n.sessionCompletionToDeck), findsOneWidget);
    expect(
      find.byKey(const ValueKey<String>('review-completed-again')),
      findsNothing,
    );
  });

  testWidgets('снимок длительности завершения не пересчитывается в build', (
    WidgetTester tester,
  ) async {
    final List<Card> deckCards = twoCards();
    await pumpSession(tester, overrides: overridesFor(deckCards));
    reviews.previousCard = deckCards.first;
    await reveal(tester);
    await tester.tap(find.byKey(const ValueKey<String>('review-rating-easy')));
    await tester.pumpAndSettle();
    reviews.previousCard = deckCards.last;
    await reveal(tester);
    await tester.tap(find.byKey(const ValueKey<String>('review-rating-easy')));
    await tester.pumpAndSettle();

    final SessionCompletionView view = tester.widget<SessionCompletionView>(
      find.byType(SessionCompletionView),
    );
    final Duration snapshot = (view.data as ClassicCompletion).elapsed;
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(seconds: 1)),
    );
    tester.platformDispatcher.textScaleFactorTestValue = 1.1;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pump();
    final SessionCompletionView rebuilt = tester.widget<SessionCompletionView>(
      find.byType(SessionCompletionView),
    );

    expect((rebuilt.data as ClassicCompletion).elapsed, snapshot);
  });

  testWidgets('пустая очередь — пустое состояние с кнопкой «Назад»', (
    WidgetTester tester,
  ) async {
    await pumpSession(tester, overrides: overridesFor(const <Card>[]));
    final AppLocalizations l10n = l10nOf(tester);

    expect(find.text(l10n.reviewEmptyTitle), findsOneWidget);
    expect(find.text(l10n.reviewEmptyMessage), findsOneWidget);
    expect(find.text(l10n.reviewBack), findsOneWidget);
    expect(
      find.byKey(const ValueKey<String>('review-empty-practice')),
      findsNothing,
      reason: 'в колоде нет карточек — тренировать нечего',
    );
  });

  // Итерация 7.11 (owner-note): пустая сессия при исчерпанном дневном лимите
  // объясняет причину и предлагает тренировку вместо тупика. Итерация 7.12
  // (ADR-028): вместо тупика — ещё и «Продолжить без лимита».
  testWidgets('дневной лимит исчерпан: причина, продолжение и тренировка', (
    WidgetTester tester,
  ) async {
    final List<Card> deckCards = twoCards();
    final List<Override> overrides = decksOverrides(
      deckRepository: FakeDeckRepository(
        summaries: <DeckSummary>[
          makeSummary(
            id: 'deck-1',
            name: 'Испанский',
            totalCards: deckCards.length,
            newCards: deckCards.length,
          ),
        ],
      ),
      cardRepository: FakeCardRepository(cards: deckCards),
      reviewRepository: FakeReviewRepository(),
      appSettingsStore: FakeAppSettingsStore(
        settings: AppSettings.defaults.copyWith(dailyNewLimit: 20),
      ),
      dailyUsageRepository: FakeDailyUsageRepository(
        usage: const DailyReviewUsage(newCards: 20),
      ),
    );
    await pumpSession(tester, overrides: overrides);
    final AppLocalizations l10n = l10nOf(tester);

    expect(find.text(l10n.reviewDailyLimitTitle), findsOneWidget);
    expect(find.text(l10n.reviewDailyLimitMessage), findsOneWidget);
    final Finder practice = find.byKey(
      const ValueKey<String>('review-empty-practice'),
    );
    expect(practice, findsOneWidget);
    expect(
      find.byKey(const ValueKey<String>('review-empty-continue')),
      findsOneWidget,
    );

    // «Продолжить без лимита» перестраивает очередь без ограничений.
    await tester.tap(
      find.byKey(const ValueKey<String>('review-empty-continue')),
    );
    await tester.pumpAndSettle();
    expect(find.text('Первый вопрос'), findsOneWidget);
    expect(find.text(l10n.reviewDailyLimitTitle), findsNothing);
  });

  testWidgets('дневной лимит исчерпан: тренировка доступна из пустой сессии', (
    WidgetTester tester,
  ) async {
    final List<Card> deckCards = twoCards();
    final List<Override> overrides = decksOverrides(
      deckRepository: FakeDeckRepository(
        summaries: <DeckSummary>[
          makeSummary(
            id: 'deck-1',
            name: 'Испанский',
            totalCards: deckCards.length,
            newCards: deckCards.length,
          ),
        ],
      ),
      cardRepository: FakeCardRepository(cards: deckCards),
      reviewRepository: FakeReviewRepository(),
      appSettingsStore: FakeAppSettingsStore(
        settings: AppSettings.defaults.copyWith(dailyNewLimit: 20),
      ),
      dailyUsageRepository: FakeDailyUsageRepository(
        usage: const DailyReviewUsage(newCards: 20),
      ),
    );
    await pumpSession(tester, overrides: overrides);

    await tester.tap(
      find.byKey(const ValueKey<String>('review-empty-practice')),
    );
    await tester.pumpAndSettle();

    expect(find.byType(PracticeSessionScreen), findsOneWidget);
    expect(find.text('Первый вопрос'), findsOneWidget);
  });

  // ADR-028: карточки, созданные сегодня, доступны даже при исчерпанном лимите.
  testWidgets('сегодняшняя новая карточка не блокируется дневным лимитом', (
    WidgetTester tester,
  ) async {
    final List<Card> deckCards = <Card>[
      makeCard(
        id: 'today-1',
        deckId: 'deck-1',
        front: 'Сегодняшний вопрос',
        createdAt: DateTime.now(),
      ),
    ];
    final List<Override> overrides = decksOverrides(
      deckRepository: FakeDeckRepository(
        summaries: <DeckSummary>[
          makeSummary(
            id: 'deck-1',
            name: 'Испанский',
            totalCards: 1,
            newCards: 1,
          ),
        ],
      ),
      cardRepository: FakeCardRepository(cards: deckCards),
      reviewRepository: FakeReviewRepository(),
      appSettingsStore: FakeAppSettingsStore(
        settings: AppSettings.defaults.copyWith(dailyNewLimit: 20),
      ),
      dailyUsageRepository: FakeDailyUsageRepository(
        usage: const DailyReviewUsage(newCards: 20),
      ),
    );
    await pumpSession(tester, overrides: overrides);

    expect(find.text(l10nOf(tester).reviewDailyLimitTitle), findsNothing);
    expect(find.text('Сегодняшний вопрос'), findsOneWidget);
  });

  testWidgets('ошибка загрузки карточек — строка из ARB и «Повторить»', (
    WidgetTester tester,
  ) async {
    final overrides = overridesFor(twoCards());
    cards.cardsByDeckError = StateError('boom');
    await pumpSession(tester, overrides: overrides);
    final AppLocalizations l10n = l10nOf(tester);

    expect(find.text(l10n.reviewLoadError), findsOneWidget);
    expect(find.textContaining('boom'), findsNothing);

    cards.cardsByDeckError = null;
    // F07: повтор в состоянии ошибки — основное действие (filled), а не
    // вторичная outlined-кнопка.
    await tester.tap(find.widgetWithText(FilledButton, l10n.retry));
    await tester.pumpAndSettle();
    expect(find.text('Первый вопрос'), findsOneWidget);
  });

  testWidgets('«Почему?» скрыта без source_excerpt (аудит v4)', (
    WidgetTester tester,
  ) async {
    await pumpSession(tester, overrides: overridesFor(twoCards()));

    // Аудит v4 (ACTIONS #18): мёртвая disabled-иконка убрана — кнопки просто нет.
    expect(find.byKey(const ValueKey<String>('review-why')), findsNothing);
  });

  testWidgets('«Почему?» открывает цитату исходника', (
    WidgetTester tester,
  ) async {
    await pumpSession(
      tester,
      overrides: overridesFor(
        twoCards(sourceExcerpt: 'Париж — столица Франции.'),
      ),
    );
    final AppLocalizations l10n = l10nOf(tester);

    await tester.tap(find.byKey(const ValueKey<String>('review-why')));
    await tester.pumpAndSettle();

    expect(find.text(l10n.reviewWhySheetTitle), findsOneWidget);
    expect(find.text('Париж — столица Франции.'), findsOneWidget);
  });

  testWidgets('запуск с экрана колоды: режим «Классический» → сессия → выход', (
    WidgetTester tester,
  ) async {
    final deckCards = twoCards();
    await tester.pumpWidget(
      appWithRouter(
        overrides: overridesFor(deckCards),
        routes: decksRoutes(),
        initialLocation: '/decks/deck-1',
      ),
    );
    await tester.pumpAndSettle();
    final AppLocalizations l10n = l10nOf(tester);

    expect(find.byType(DeckScreen), findsOneWidget);
    await tester.tap(find.text(l10n.reviewStartSession));
    await tester.pumpAndSettle();
    expect(find.text(l10n.reviewSessionModeTitle), findsOneWidget);
    expect(find.text(l10n.reviewModeClassic), findsOneWidget);

    await tester.tap(find.text(l10n.reviewModeClassic));
    await tester.pumpAndSettle();
    expect(find.byType(ReviewSessionScreen), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey<String>('review-close')));
    await tester.pumpAndSettle();
    expect(find.text(l10n.reviewExitDialogTitle), findsOneWidget);
    expect(find.text(l10n.reviewExitDialogMessage), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey<String>('review-exit-confirm')));
    await tester.pumpAndSettle();
    expect(find.byType(DeckScreen), findsOneWidget);
    expect(find.byType(ReviewSessionScreen), findsNothing);
  });

  testWidgets('выход: «Продолжить» оставляет в сессии', (
    WidgetTester tester,
  ) async {
    await pumpSession(tester, overrides: overridesFor(twoCards()));
    final AppLocalizations l10n = l10nOf(tester);

    await tester.tap(find.byKey(const ValueKey<String>('review-close')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey<String>('review-exit-cancel')));
    await tester.pumpAndSettle();

    expect(find.text(l10n.reviewExitDialogTitle), findsNothing);
    expect(find.byType(ReviewSessionScreen), findsOneWidget);
  });

  group('haptics/дизайн/выход (fix-итерация ревью)', () {
    testWidgets(
      'haptics A4.4/A7.2: reveal, 4 оценки и завершение — через канал',
      (WidgetTester tester) async {
        final harness = tester.binding;
        final List<Object?> haptics = <Object?>[];
        harness.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          (MethodCall call) async {
            if (call.method == 'HapticFeedback.vibrate') {
              haptics.add(call.arguments);
            }
            return null;
          },
        );
        addTearDown(
          () => harness.defaultBinaryMessenger.setMockMethodCallHandler(
            SystemChannels.platform,
            null,
          ),
        );
        final deckCards = <Card>[
          makeCard(id: 'c1', deckId: 'deck-1', front: '1'),
          makeCard(
            id: 'c2',
            deckId: 'deck-1',
            front: '2',
            createdAt: DateTime.utc(2026, 11, 13, 10, 1),
          ),
          makeCard(
            id: 'c3',
            deckId: 'deck-1',
            front: '3',
            createdAt: DateTime.utc(2026, 11, 13, 10, 2),
          ),
          makeCard(
            id: 'c4',
            deckId: 'deck-1',
            front: '4',
            createdAt: DateTime.utc(2026, 11, 13, 10, 3),
          ),
        ];
        await pumpSession(tester, overrides: overridesFor(deckCards));
        reviews.previousCard = deckCards[0];

        await tester.tap(find.byKey(const ValueKey<String>('review-card')));
        await tester.pumpAndSettle();
        // F1: каждая следующая карточка закрыта — раскрываем её перед оценкой.
        for (int index = 0; index < 4; index++) {
          if (index > 0) {
            await tester.tap(find.byKey(const ValueKey<String>('review-card')));
            await tester.pumpAndSettle();
          }
          await tester.tap(
            find.byKey(
              ValueKey<String>(
                'review-rating-${<String>['again', 'hard', 'good', 'easy'][index]}',
              ),
            ),
          );
          await tester.pumpAndSettle();
        }
        // SM-007: после основного прохода Learning-карточки ждут шага, поэтому
        // сессия завершается действием «Завершить сессию» — оно и даёт haptic
        // завершения (mediumImpact).
        await tester.tap(
          find.byKey(const ValueKey<String>('review-finish-early')),
        );
        await tester.pumpAndSettle();

        expect(haptics, <Object?>[
          'HapticFeedbackType.selectionClick', // раскрытие 1-й карточки
          'HapticFeedbackType.heavyImpact', // Не знаю
          'HapticFeedbackType.selectionClick', // раскрытие 2-й
          'HapticFeedbackType.lightImpact', // Сложно
          'HapticFeedbackType.selectionClick', // раскрытие 3-й
          'HapticFeedbackType.lightImpact', // Знаю
          'HapticFeedbackType.selectionClick', // раскрытие 4-й
          'HapticFeedbackType.selectionClick', // Легко
          'HapticFeedbackType.mediumImpact', // завершение сессии
        ]);
      },
    );

    testWidgets('haptics выключены в настройках — платформенных вызовов нет', (
      WidgetTester tester,
    ) async {
      final harness = tester.binding;
      final List<Object?> haptics = <Object?>[];
      harness.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (MethodCall call) async {
          if (call.method == 'HapticFeedback.vibrate') {
            haptics.add(call.arguments);
          }
          return null;
        },
      );
      addTearDown(
        () => harness.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          null,
        ),
      );
      await pumpSession(
        tester,
        overrides: overridesFor(
          twoCards(),
          appSettingsStore: FakeAppSettingsStore(
            settings: AppSettings.defaults.copyWith(haptics: false),
          ),
        ),
      );
      final AppLocalizations l10n = l10nOf(tester);
      await tester.tap(find.byKey(const ValueKey<String>('review-card')));
      await tester.pumpAndSettle();
      await tester.tap(find.text(l10n.ratingGood));
      await tester.pumpAndSettle();

      expect(haptics, isEmpty);
    });

    testWidgets('цвета кнопок A7.2 и значение прогресса', (
      WidgetTester tester,
    ) async {
      final deckCards = twoCards();
      await pumpSession(tester, overrides: overridesFor(deckCards));
      final AppLocalizations l10n = l10nOf(tester);
      final BuildContext context = tester.element(
        find.byType(ReviewSessionScreen),
      );
      final ColorScheme scheme = Theme.of(context).colorScheme;

      Semantics progress() => tester.widget<Semantics>(
        find.byKey(const ValueKey<String>('review-progress')),
      );
      String progressLabel() => progress().properties.label ?? '';
      expect(progressLabel(), l10n.reviewCardCounter(1, 2));
      reviews.previousCard = deckCards.first;
      await reveal(tester);

      // Кнопки существуют только после раскрытия (G1) — цвета проверяются там.
      Color? background(String name) => tester
          .widget<FilledButton>(
            find.byKey(ValueKey<String>('review-rating-$name')),
          )
          .style
          ?.backgroundColor
          ?.resolve(<WidgetState>{});
      // Цвета ролей дизайн-системы (F11): один тон-ряд оценок — светлые
      // тонировки одной светлоты, а не четыре разные заливки. Значения
      // проверяются по токенам, чтобы палитра оставалась единственным
      // источником правды.
      expect(background('again'), AppColors.ratingAgainBackground(scheme));
      expect(background('hard'), AppColors.ratingHardBackground(scheme));
      expect(background('good'), AppColors.ratingGoodBackground(scheme));
      expect(background('easy'), AppColors.ratingEasyBackground(scheme));

      await tester.tap(
        find.byKey(const ValueKey<String>('review-rating-good')),
      );
      await tester.pumpAndSettle();
      expect(progressLabel(), l10n.reviewCardCounter(2, 2));
    });

    testWidgets('системный back открывает диалог выхода (M2)', (
      WidgetTester tester,
    ) async {
      final deckCards = twoCards();
      await tester.pumpWidget(
        appWithRouter(
          overrides: overridesFor(deckCards),
          routes: decksRoutes(),
          initialLocation: '/decks/deck-1',
        ),
      );
      await tester.pumpAndSettle();
      final AppLocalizations l10n = l10nOf(tester);
      await tester.tap(find.text(l10n.reviewStartSession));
      await tester.pumpAndSettle();
      await tester.tap(find.text(l10n.reviewModeClassic));
      await tester.pumpAndSettle();
      expect(find.byType(ReviewSessionScreen), findsOneWidget);

      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();

      expect(find.text(l10n.reviewExitDialogTitle), findsOneWidget);
      await tester.tap(
        find.byKey(const ValueKey<String>('review-exit-cancel')),
      );
      await tester.pumpAndSettle();
      expect(find.byType(ReviewSessionScreen), findsOneWidget);
    });

    testWidgets('«Почему?» скрыта при пустой цитате (L6, аудит v4)', (
      WidgetTester tester,
    ) async {
      await pumpSession(
        tester,
        overrides: overridesFor(twoCards(sourceExcerpt: '   ')),
      );
      expect(find.byKey(const ValueKey<String>('review-why')), findsNothing);
    });
  });

  group('план конструктора (SPEC A6.7, ADR-018)', () {
    // Экран использует реальный clock (DateTime.now), поэтому due задаётся
    // относительно текущего момента: карточка плана действительно просрочена.
    List<Card> planCards() => <Card>[
      makeCard(
        id: 'p1',
        deckId: 'deck-1',
        front: 'Плановый вопрос',
        state: CardState.review,
        due: DateTime.now().toUtc().subtract(const Duration(hours: 1)),
      ),
      makeCard(
        id: 'p2',
        deckId: 'deck-1',
        front: 'Второй плановый',
        createdAt: DateTime.utc(2026, 11, 14, 10, 1),
      ),
    ];

    Future<void> pumpPlan(
      WidgetTester tester, {
      required SessionPlan plan,
    }) async {
      await tester.pumpWidget(
        appWithHome(
          overrides: overridesFor(plan.cards),
          home: ReviewSessionScreen(plan: plan),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('порядок плана сохраняется', (WidgetTester tester) async {
      final List<Card> planned = planCards();
      await pumpPlan(
        tester,
        plan: SessionPlan(cards: planned, origin: SessionOrigin.constructor),
      );
      // План не ходит в репозиторий карточек: экран работает только с планом.
      cards.cardsByDeckError = StateError('репозиторий не должен вызываться');

      expect(find.byType(ReviewSessionScreen), findsOneWidget);
      expect(find.text('Плановый вопрос'), findsOneWidget);
      expect(find.text('Второй плановый'), findsNothing);
    });

    testWidgets('future-due из плана не показывается и не оценивается', (
      WidgetTester tester,
    ) async {
      final List<Card> planned = <Card>[
        makeCard(
          id: 'future',
          deckId: 'deck-1',
          front: 'Будущая плановая',
          state: CardState.review,
          due: DateTime.now().toUtc().add(const Duration(days: 2)),
        ),
        makeCard(
          id: 'p2',
          deckId: 'deck-1',
          front: 'Второй плановый',
          createdAt: DateTime.utc(2026, 11, 14, 10, 1),
        ),
      ];
      await pumpPlan(
        tester,
        plan: SessionPlan(cards: planned, origin: SessionOrigin.constructor),
      );

      expect(find.text('Будущая плановая'), findsNothing);
      expect(find.text('Второй плановый'), findsOneWidget);

      reviews.previousCard = planned.last;
      await reveal(tester);
      await tester.tap(
        find.byKey(const ValueKey<String>('review-rating-good')),
      );
      await tester.pumpAndSettle();

      expect(reviews.cardIds, <String>['p2']);
    });

    testWidgets(
      'F-07/RM-08: suspended из плана не показывается и не оценивается',
      (WidgetTester tester) async {
        final List<Card> planned = <Card>[
          makeCard(
            id: 'suspended',
            deckId: 'deck-1',
            front: 'Приостановленная плановая',
            suspended: true,
          ),
          makeCard(
            id: 'p-active',
            deckId: 'deck-1',
            front: 'Активная плановая',
            state: CardState.review,
            due: DateTime.now().toUtc().subtract(const Duration(hours: 1)),
          ),
        ];
        await pumpPlan(
          tester,
          plan: SessionPlan(cards: planned, origin: SessionOrigin.constructor),
        );

        expect(
          find.text('Приостановленная плановая'),
          findsNothing,
          reason: 'suspended не становится карточкой сессии даже из плана',
        );
        expect(find.text('Активная плановая'), findsOneWidget);

        reviews.previousCard = planned.last;
        await reveal(tester);
        await tester.tap(
          find.byKey(const ValueKey<String>('review-rating-easy')),
        );
        await tester.pumpAndSettle();

        expect(reviews.cardIds, <String>['p-active']);
      },
    );

    testWidgets(
      'F-07/RM-08: план только с suspended — сессия пуста, оценок нет',
      (WidgetTester tester) async {
        final List<Card> planned = <Card>[
          makeCard(
            id: 'suspended',
            deckId: 'deck-1',
            front: 'Приостановленная плановая',
            suspended: true,
          ),
        ];
        await pumpPlan(
          tester,
          plan: SessionPlan(cards: planned, origin: SessionOrigin.constructor),
        );

        expect(
          find.byKey(const ValueKey<String>('review-reveal')),
          findsNothing,
          reason: 'плана без доступных карточек недостаточно для сессии',
        );
        expect(reviews.ratings, isEmpty);
      },
    );

    testWidgets('план только с future-due: сессия пуста, оценок нет', (
      WidgetTester tester,
    ) async {
      final List<Card> planned = <Card>[
        makeCard(
          id: 'future',
          deckId: 'deck-1',
          front: 'Будущая плановая',
          state: CardState.review,
          due: DateTime.now().toUtc().add(const Duration(days: 2)),
        ),
      ];
      await pumpPlan(
        tester,
        plan: SessionPlan(cards: planned, origin: SessionOrigin.constructor),
      );

      expect(find.byKey(const ValueKey<String>('review-reveal')), findsNothing);
      expect(reviews.ratings, isEmpty);
    });

    testWidgets('оценка плановой сессии пишется с mode=classic', (
      WidgetTester tester,
    ) async {
      final List<Card> planned = planCards();
      await pumpPlan(
        tester,
        plan: SessionPlan(cards: planned, origin: SessionOrigin.constructor),
      );
      reviews.previousCard = planned.first;
      await reveal(tester);

      await tester.tap(
        find.byKey(const ValueKey<String>('review-rating-good')),
      );
      await tester.pumpAndSettle();

      expect(reviews.cardIds, <String>['p1']);
      expect(reviews.modes.single, 'classic');
      expect(find.text('Второй плановый'), findsOneWidget);
    });

    testWidgets('лимит минут: по истечении — итог «Время сессии истекло»', (
      WidgetTester tester,
    ) async {
      final List<Card> planned = planCards();
      await pumpPlan(
        tester,
        plan: SessionPlan(
          cards: planned,
          origin: SessionOrigin.constructor,
          timeBudget: const Duration(minutes: 1),
        ),
      );
      final AppLocalizations l10n = l10nOf(tester);
      // Маркер активной сессии — главное действие лицевой стороны (оценок до
      // раскрытия в дереве нет, G1).
      expect(
        find.byKey(const ValueKey<String>('review-reveal')),
        findsOneWidget,
      );

      await tester.pump(const Duration(minutes: 1));
      await tester.pump();

      expect(find.text(l10n.reviewTimeUpTitle), findsOneWidget);
      expect(find.text(l10n.sessionCompletionRemaining(2, 2)), findsOneWidget);
      expect(find.text(l10n.sessionCompletionPercent(0)), findsOneWidget);
      expect(find.text(l10n.sessionCompletionToConstructor), findsOneWidget);
      expect(find.byKey(const ValueKey<String>('review-reveal')), findsNothing);
      expect(reviews.ratings, isEmpty);
    });

    testWidgets('после лимита времени оценка не принимается', (
      WidgetTester tester,
    ) async {
      final List<Card> planned = planCards();
      await pumpPlan(
        tester,
        plan: SessionPlan(
          cards: planned,
          origin: SessionOrigin.constructor,
          timeBudget: const Duration(minutes: 1),
        ),
      );
      reviews.previousCard = planned.first;
      await tester.pump(const Duration(minutes: 1));
      await tester.pump();

      // Клавиша оценки после истечения времени: движок не должен получить
      // запись (кнопки уже скрыты итоговым экраном).
      await tester.sendKeyEvent(LogicalKeyboardKey.digit3);
      await tester.pumpAndSettle();

      expect(reviews.ratings, isEmpty);
    });

    testWidgets('без плана — «Сессия не найдена»', (WidgetTester tester) async {
      await tester.pumpWidget(
        appWithHome(
          overrides: overridesFor(const <Card>[]),
          home: const ReviewSessionScreen(),
        ),
      );
      await tester.pumpAndSettle();
      final AppLocalizations l10n = l10nOf(tester);

      expect(find.text(l10n.reviewPlanMissingTitle), findsOneWidget);
      expect(find.text(l10n.reviewPlanMissingMessage), findsOneWidget);
      expect(find.text(l10n.reviewBack), findsOneWidget);
    });
  });

  group('SM-007: ожидание Learning/Relearning, автопереход и Undo', () {
    late DateTime fakeNow;

    List<Card> learningCards() => <Card>[
      makeCard(
        id: 'w1',
        deckId: 'deck-1',
        front: 'Первый вопрос учения',
        back: 'Первый ответ учения',
        createdAt: DateTime.utc(2026, 11, 13, 10),
      ),
      makeCard(
        id: 'w2',
        deckId: 'deck-1',
        front: 'Второй вопрос учения',
        back: 'Второй ответ учения',
        createdAt: DateTime.utc(2026, 11, 13, 10, 1),
      ),
    ];

    Future<void> pumpLearningSession(
      WidgetTester tester,
      List<Card> deckCards, {
      SessionPlan? plan,
    }) async {
      fakeNow = DateTime.utc(2026, 12, 6, 12);
      await tester.pumpWidget(
        appWithHome(
          overrides: overridesFor(deckCards),
          home: plan == null
              ? ReviewSessionScreen(deckId: 'deck-1', clock: () => fakeNow)
              : ReviewSessionScreen(plan: plan, clock: () => fakeNow),
        ),
      );
      await tester.pumpAndSettle();
    }

    Future<void> rateGood(WidgetTester tester, Card card) async {
      reviews.previousCard = card;
      await reveal(tester);
      await tester.tap(
        find.byKey(const ValueKey<String>('review-rating-good')),
      );
      await tester.pumpAndSettle();
    }

    Future<void> reachWaiting(WidgetTester tester, List<Card> deckCards) async {
      await pumpLearningSession(tester, deckCards);
      await rateGood(tester, deckCards[0]);
      await rateGood(tester, deckCards[1]);
    }

    testWidgets('после основного прохода показывается ожидание повтора', (
      WidgetTester tester,
    ) async {
      final List<Card> deckCards = learningCards();
      await reachWaiting(tester, deckCards);
      final AppLocalizations l10n = l10nOf(tester);

      expect(
        find.byKey(const ValueKey<String>('review-waiting')),
        findsOneWidget,
      );
      expect(find.text(l10n.reviewWaitingTitle), findsOneWidget);
      expect(find.text(l10n.reviewWaitingMainProgress(2, 2)), findsOneWidget);
      expect(find.text(l10n.reviewWaitingRepeats(0)), findsOneWidget);
      expect(find.text(l10n.reviewWaitingPending(2)), findsOneWidget);
      expect(find.text(l10n.reviewWaitingMessage('10:00')), findsOneWidget);
      expect(find.text(l10n.reviewFinishEarlyAction), findsOneWidget);
      // Карточка недоступна: ни оценок, ни раскрытия.
      for (final String name in <String>['again', 'hard', 'good', 'easy']) {
        expect(
          find.byKey(ValueKey<String>('review-rating-$name')),
          findsNothing,
        );
      }
      expect(find.byKey(const ValueKey<String>('review-reveal')), findsNothing);
    });

    testWidgets('Learning-карточка не прерывает основной проход', (
      WidgetTester tester,
    ) async {
      final List<Card> deckCards = learningCards();
      await pumpLearningSession(tester, deckCards);

      await rateGood(tester, deckCards[0]);

      expect(find.text('Первый вопрос учения'), findsNothing);
      expect(find.text('Второй вопрос учения'), findsOneWidget);
      expect(
        find.byKey(const ValueKey<String>('review-waiting')),
        findsNothing,
      );
    });

    testWidgets('countdown тикает, не уходит в минус и ждёт свой due', (
      WidgetTester tester,
    ) async {
      final List<Card> deckCards = learningCards();
      await reachWaiting(tester, deckCards);
      final AppLocalizations l10n = l10nOf(tester);
      expect(find.text(l10n.reviewWaitingMessage('10:00')), findsOneWidget);

      fakeNow = fakeNow.add(const Duration(minutes: 1));
      await tester.pump(const Duration(seconds: 1));
      expect(find.text(l10n.reviewWaitingMessage('9:00')), findsOneWidget);

      // Часы ушли дальше due, но таймер перехода ещё не сработал: countdown
      // clamp-ится нулём и не показывает отрицательное значение.
      fakeNow = fakeNow.add(const Duration(minutes: 30));
      await tester.pump(const Duration(seconds: 1));
      expect(find.text(l10n.reviewWaitingMessage('0:00')), findsOneWidget);
      expect(
        find.byKey(const ValueKey<String>('review-waiting')),
        findsOneWidget,
      );

      await tester.pump(const Duration(minutes: 10));
      await tester.pumpAndSettle();
      expect(find.text('Первый вопрос учения'), findsOneWidget);
    });

    testWidgets('наступление due автоматически возвращает карточку', (
      WidgetTester tester,
    ) async {
      final List<Card> deckCards = learningCards();
      await reachWaiting(tester, deckCards);

      fakeNow = fakeNow.add(const Duration(minutes: 10));
      await tester.pump(const Duration(minutes: 10));
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey<String>('review-waiting')),
        findsNothing,
      );
      expect(find.text('Первый вопрос учения'), findsOneWidget);
      expect(
        find.text('Первый ответ учения'),
        findsNothing,
        reason: 'ответ скрыт',
      );
      expect(
        find.byKey(const ValueKey<String>('review-reveal')),
        findsOneWidget,
      );
      // Никакой автоматической оценки: записей по-прежнему две.
      expect(reviews.ratings, hasLength(2));
    });

    testWidgets('возврат из фона перепроверяет время ожидания', (
      WidgetTester tester,
    ) async {
      final List<Card> deckCards = learningCards();
      await reachWaiting(tester, deckCards);

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      fakeNow = fakeNow.add(const Duration(minutes: 12));
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();

      expect(find.text('Первый вопрос учения'), findsOneWidget);
      expect(
        find.byKey(const ValueKey<String>('review-waiting')),
        findsNothing,
      );
    });

    testWidgets('таймер и resume не выдают одну карточку дважды', (
      WidgetTester tester,
    ) async {
      final List<Card> deckCards = learningCards();
      await reachWaiting(tester, deckCards);

      fakeNow = fakeNow.add(const Duration(minutes: 10));
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
      await tester.pump(const Duration(minutes: 10));
      await tester.pumpAndSettle();

      expect(find.text('Первый вопрос учения'), findsOneWidget);
      expect(reviews.ratings, hasLength(2));
    });

    testWidgets('повторный шаг снова переводит в ожидание и считает шаги', (
      WidgetTester tester,
    ) async {
      final List<Card> deckCards = learningCards();
      await reachWaiting(tester, deckCards);
      final AppLocalizations l10n = l10nOf(tester);
      fakeNow = fakeNow.add(const Duration(minutes: 10));
      await tester.pump(const Duration(minutes: 10));
      await tester.pumpAndSettle();
      // Обе карточки стали доступны одновременно: сначала первая (по порядку
      // добавления), после её оценки — вторая.
      expect(find.text('Первый вопрос учения'), findsOneWidget);

      reviews.previousCard = deckCards.first;
      await reveal(tester);
      await tester.tap(
        find.byKey(const ValueKey<String>('review-rating-again')),
      );
      await tester.pumpAndSettle();
      expect(find.text('Второй вопрос учения'), findsOneWidget);

      reviews.previousCard = deckCards.last;
      await reveal(tester);
      await tester.tap(
        find.byKey(const ValueKey<String>('review-rating-again')),
      );
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey<String>('review-waiting')),
        findsOneWidget,
      );
      expect(find.text(l10n.reviewWaitingRepeats(2)), findsOneWidget);
      expect(find.text(l10n.reviewWaitingPending(2)), findsOneWidget);
      expect(find.text(l10n.reviewWaitingMessage('1:00')), findsOneWidget);
    });

    testWidgets('доступные жесты и клавиши в ожидании ничего не ломают', (
      WidgetTester tester,
    ) async {
      final List<Card> deckCards = learningCards();
      await reachWaiting(tester, deckCards);

      await tester.sendKeyEvent(LogicalKeyboardKey.space);
      await tester.pumpAndSettle();
      for (final LogicalKeyboardKey key in <LogicalKeyboardKey>[
        LogicalKeyboardKey.digit1,
        LogicalKeyboardKey.digit2,
        LogicalKeyboardKey.digit3,
        LogicalKeyboardKey.digit4,
      ]) {
        await tester.sendKeyEvent(key);
        await tester.pumpAndSettle();
      }

      expect(
        find.byKey(const ValueKey<String>('review-waiting')),
        findsOneWidget,
      );
      expect(reviews.ratings, hasLength(2));
    });

    testWidgets('Undo из ожидания возвращает предыдущую карточку', (
      WidgetTester tester,
    ) async {
      final List<Card> deckCards = learningCards();
      await reachWaiting(tester, deckCards);

      await tester.tap(find.byKey(const ValueKey<String>('review-undo')));
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey<String>('review-waiting')),
        findsNothing,
      );
      expect(find.text('Второй вопрос учения'), findsOneWidget);
      expect(find.text('Второй ответ учения'), findsOneWidget);
    });

    testWidgets(
      '«Завершить сессию» не меняет расписание и останавливает таймер',
      (WidgetTester tester) async {
        final List<Card> deckCards = learningCards();
        await reachWaiting(tester, deckCards);

        await tester.tap(
          find.byKey(const ValueKey<String>('review-finish-early')),
        );
        await tester.pumpAndSettle();

        expect(
          find.byKey(const ValueKey<String>('session-completion')),
          findsOneWidget,
        );
        expect(
          find.text(l10nOf(tester).sessionCompletionRatedUnit(2)),
          findsOneWidget,
        );
        expect(reviews.ratings, hasLength(2));

        fakeNow = fakeNow.add(const Duration(minutes: 30));
        await tester.pump(const Duration(minutes: 30));
        await tester.pumpAndSettle();

        expect(
          find.byKey(const ValueKey<String>('session-completion')),
          findsOneWidget,
        );
        expect(find.text('Первый вопрос учения'), findsNothing);
        expect(reviews.ratings, hasLength(2));
      },
    );

    testWidgets('завершённые повторы показывают метрику повторных шагов', (
      WidgetTester tester,
    ) async {
      final List<Card> deckCards = <Card>[
        makeCard(
          id: 'solo',
          deckId: 'deck-1',
          front: 'Одна карточка',
          back: 'Один ответ',
        ),
      ];
      await pumpLearningSession(tester, deckCards);
      final AppLocalizations l10n = l10nOf(tester);

      await rateGood(tester, deckCards.single); // Learning: шаг 1
      fakeNow = fakeNow.add(const Duration(minutes: 10));
      await tester.pump(const Duration(minutes: 10));
      await tester.pumpAndSettle();
      await rateGood(tester, deckCards.single); // -> Review

      expect(
        find.byKey(const ValueKey<String>('session-completion')),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byKey(const ValueKey<String>('session-completion')),
          matching: find.text(l10n.sessionCompletionRepeats),
        ),
        findsOneWidget,
      );
      // Разбивка оценок — только основной проход: повторный Good не удваивает
      // счётчик карточки (SM-007), он показан отдельной метрикой.
      expect(
        find.descendant(
          of: find.byKey(const ValueKey<String>('completion-legend-good')),
          matching: find.text('1'),
        ),
        findsOneWidget,
      );
    });

    testWidgets('лимит минут завершает и ожидание', (
      WidgetTester tester,
    ) async {
      final List<Card> deckCards = <Card>[
        makeCard(
          id: 'solo',
          deckId: 'deck-1',
          front: 'Карточка с лимитом',
          back: 'Ответ',
        ),
      ];
      await pumpLearningSession(
        tester,
        deckCards,
        plan: SessionPlan(
          cards: deckCards,
          origin: SessionOrigin.constructor,
          timeBudget: const Duration(minutes: 1),
        ),
      );

      await rateGood(tester, deckCards.single);
      expect(
        find.byKey(const ValueKey<String>('review-waiting')),
        findsOneWidget,
      );

      await tester.pump(const Duration(minutes: 1));
      await tester.pump();

      expect(find.text(l10nOf(tester).reviewTimeUpTitle), findsOneWidget);
      expect(
        find.byKey(const ValueKey<String>('review-waiting')),
        findsNothing,
      );
    });
  });

  // SM-013: Undo последней оценки после завершения Classic.
  //
  // Контракт: экран завершения (а не только шапка сессии) даёт отменить
  // последнюю оценку, если она действительно была; отмена удаляет именно
  // последнюю FSRS-запись, возвращает движок в active и снова показывает
  // последнюю карточку. Время-вышло и досрочное завершение в контракт не
  // входят: там сессия закончена не после последней оценки.
  group('SM-013: Undo последней оценки после завершения (Classic)', () {
    late DateTime fakeNow;

    List<Card> completionCards() => <Card>[
      makeCard(
        id: 'c1',
        deckId: 'deck-1',
        front: 'Первый вопрос завершения',
        back: 'Первый ответ завершения',
        createdAt: DateTime.utc(2026, 11, 13, 10),
      ),
      makeCard(
        id: 'c2',
        deckId: 'deck-1',
        front: 'Второй вопрос завершения',
        back: 'Второй ответ завершения',
        createdAt: DateTime.utc(2026, 11, 13, 10, 1),
      ),
    ];

    Future<void> pumpCompletionSession(
      WidgetTester tester,
      List<Card> deckCards, {
      SessionPlan? plan,
    }) async {
      fakeNow = DateTime.utc(2026, 12, 6, 12);
      await tester.pumpWidget(
        appWithHome(
          overrides: overridesFor(deckCards),
          home: plan == null
              ? ReviewSessionScreen(deckId: 'deck-1', clock: () => fakeNow)
              : ReviewSessionScreen(plan: plan, clock: () => fakeNow),
        ),
      );
      await tester.pumpAndSettle();
    }

    Future<void> rateEasy(WidgetTester tester, Card card) async {
      reviews.previousCard = card;
      await reveal(tester);
      await tester.tap(
        find.byKey(const ValueKey<String>('review-rating-easy')),
      );
      await tester.pumpAndSettle();
    }

    Future<void> completeTwo(WidgetTester tester, List<Card> deckCards) async {
      await pumpCompletionSession(tester, deckCards);
      await rateEasy(tester, deckCards[0]);
      await rateEasy(tester, deckCards[1]);
      expect(
        find.byKey(const ValueKey<String>('session-completion')),
        findsOneWidget,
      );
    }

    Finder undoAction() =>
        find.byKey(const ValueKey<String>('completion-undo'));

    testWidgets(
      'завершение: Undo доступен и возвращает последнюю карточку в сессию',
      (WidgetTester tester) async {
        final List<Card> deckCards = completionCards();
        await completeTwo(tester, deckCards);
        final AppLocalizations l10n = l10nOf(tester);

        expect(undoAction(), findsOneWidget, reason: 'в итогах нет отмены');
        expect(find.text(l10n.sessionCompletionUndo), findsOneWidget);

        await tester.tap(undoAction());
        await tester.pumpAndSettle();

        expect(
          find.byKey(const ValueKey<String>('session-completion')),
          findsNothing,
        );
        expect(find.text(l10n.sessionCompletionTitle), findsNothing);
        expect(reviews.undone, hasLength(1));
        expect(reviews.undone.single.logId, 'log-2');
        expect(reviews.undone.single.previousCard.id, 'c2');
        // Последняя карточка снова текущая и раскрыта.
        expect(find.text('Второй вопрос завершения'), findsOneWidget);
        expect(find.text('Второй ответ завершения'), findsOneWidget);
        expect(
          tester
              .widget<FilledButton>(
                find.byKey(const ValueKey<String>('review-rating-good')),
              )
              .onPressed,
          isNotNull,
          reason: 'после отмены оценки снова доступны',
        );
        expect(find.text(l10n.reviewUndoneMessage), findsOneWidget);
        final Semantics progress = tester.widget<Semantics>(
          find.byKey(const ValueKey<String>('review-progress')),
        );
        expect(progress.properties.label, l10n.reviewCardCounter(2, 2));
        expect(reviews.ratings, hasLength(2));
      },
    );

    testWidgets('повторная оценка после Undo снова завершает сессию', (
      WidgetTester tester,
    ) async {
      final List<Card> deckCards = completionCards();
      await completeTwo(tester, deckCards);
      await tester.tap(undoAction());
      await tester.pumpAndSettle();

      reviews.previousCard = deckCards.last;
      await tester.tap(
        find.byKey(const ValueKey<String>('review-rating-easy')),
      );
      await tester.pumpAndSettle();

      final AppLocalizations l10n = l10nOf(tester);
      expect(
        find.byKey(const ValueKey<String>('session-completion')),
        findsOneWidget,
      );
      // Результат соответствует новой последней оценке: две карточки основного
      // прохода, отменённая запись не дублируется.
      expect(
        tester
            .widget<Text>(
              find.byKey(const ValueKey<String>('completion-result')),
            )
            .data,
        '2',
      );
      expect(find.text(l10n.sessionCompletionRatedUnit(2)), findsOneWidget);
      expect(reviews.ratings, hasLength(3));
      expect(reviews.undone, hasLength(1));
    });

    testWidgets('клавиша ← на экране завершения отменяет последнюю оценку', (
      WidgetTester tester,
    ) async {
      final List<Card> deckCards = completionCards();
      await completeTwo(tester, deckCards);

      await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey<String>('session-completion')),
        findsNothing,
      );
      expect(find.text('Второй ответ завершения'), findsOneWidget);
      expect(reviews.undone, hasLength(1));
      expect(reviews.undone.single.logId, 'log-2');
    });

    testWidgets('во время транзакции Undo заблокирован один раз', (
      WidgetTester tester,
    ) async {
      final List<Card> deckCards = completionCards();
      await completeTwo(tester, deckCards);
      final Completer<void> gate = Completer<void>();
      reviews.undoGate = gate;

      // Два тапа до завершения транзакции: второй не должен отменить вторую
      // запись или создать гонку.
      await tester.tap(undoAction());
      await tester.pump();
      expect(
        tester.widget<OutlinedButton>(undoAction()).onPressed,
        isNull,
        reason: 'во время записи действие недоступно',
      );
      await tester.tap(undoAction());
      await tester.pump();

      gate.complete();
      await tester.pumpAndSettle();

      expect(reviews.undone, hasLength(1));
      expect(reviews.undone.single.logId, 'log-2');
      expect(
        find.byKey(const ValueKey<String>('session-completion')),
        findsNothing,
      );
    });

    testWidgets('ошибка БД при Undo оставляет завершение и состояние', (
      WidgetTester tester,
    ) async {
      final List<Card> deckCards = completionCards();
      await completeTwo(tester, deckCards);
      reviews.undoError = StateError('нет связи');

      await tester.tap(undoAction());
      await tester.pumpAndSettle();

      final AppLocalizations l10n = l10nOf(tester);
      expect(find.text(l10n.reviewUndoError), findsOneWidget);
      expect(
        find.byKey(const ValueKey<String>('session-completion')),
        findsOneWidget,
      );
      expect(reviews.undone, isEmpty);
      expect(undoAction(), findsOneWidget, reason: 'можно повторить');

      reviews.undoError = null;
      await tester.tap(undoAction());
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey<String>('session-completion')),
        findsNothing,
      );
      expect(reviews.undone, hasLength(1));
    });

    testWidgets('исчерпанный лимит минут: Undo в итогах недоступен', (
      WidgetTester tester,
    ) async {
      final List<Card> deckCards = completionCards();
      await pumpCompletionSession(
        tester,
        deckCards,
        plan: SessionPlan(
          cards: deckCards,
          origin: SessionOrigin.constructor,
          timeBudget: const Duration(minutes: 1),
        ),
      );
      await rateEasy(tester, deckCards.first);
      await tester.pump(const Duration(minutes: 1));
      await tester.pumpAndSettle();

      expect(find.text(l10nOf(tester).reviewTimeUpTitle), findsOneWidget);
      expect(
        find.byKey(const ValueKey<String>('session-completion')),
        findsOneWidget,
      );
      expect(
        undoAction(),
        findsNothing,
        reason: 'сессия закончена по времени, а не после последней оценки',
      );
    });

    testWidgets('досрочное завершение: Undo в итогах недоступен', (
      WidgetTester tester,
    ) async {
      final List<Card> deckCards = <Card>[
        makeCard(
          id: 'solo-early',
          deckId: 'deck-1',
          front: 'Одна карточка',
          back: 'Один ответ',
        ),
      ];
      await pumpCompletionSession(tester, deckCards);
      reviews.previousCard = deckCards.single;
      await reveal(tester);
      await tester.tap(
        find.byKey(const ValueKey<String>('review-rating-good')),
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey<String>('review-waiting')),
        findsOneWidget,
      );

      await tester.tap(
        find.byKey(const ValueKey<String>('review-finish-early')),
      );
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey<String>('session-completion')),
        findsOneWidget,
      );
      expect(
        undoAction(),
        findsNothing,
        reason: 'досрочное завершение — не завершение после последней оценки',
      );
    });
  });

  // RM-02: Time Budget после Undo из сводки завершения (F-02, ADR-082).
  //
  // Контракт: бюджет — абсолютный срок от старта сессии (`startedAt + limit`).
  // Undo возвращает состояние сессии, но не потраченное время: остаток
  // считается от исходного срока, а наступивший срок применяет существующий
  // Time Up. Новый полный бюджет не выдаётся.
  group('RM-02: Time Budget после Undo из сводки завершения', () {
    late DateTime fakeNow;

    List<Card> budgetCards() => <Card>[
      makeCard(
        id: 'b1',
        deckId: 'deck-1',
        front: 'Первый вопрос бюджета',
        back: 'Первый ответ бюджета',
        createdAt: DateTime.utc(2026, 11, 13, 10),
      ),
      makeCard(
        id: 'b2',
        deckId: 'deck-1',
        front: 'Второй вопрос бюджета',
        back: 'Второй ответ бюджета',
        createdAt: DateTime.utc(2026, 11, 13, 10, 1),
      ),
    ];

    Future<void> pumpBudgetSession(
      WidgetTester tester,
      List<Card> deckCards, {
      Duration? budget,
    }) async {
      fakeNow = DateTime.utc(2026, 12, 6, 12);
      await tester.pumpWidget(
        appWithHome(
          overrides: overridesFor(deckCards),
          home: ReviewSessionScreen(
            plan: SessionPlan(
              cards: deckCards,
              origin: SessionOrigin.constructor,
              timeBudget: budget,
            ),
            clock: () => fakeNow,
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    Future<void> rateCard(
      WidgetTester tester,
      Card card,
      String ratingName,
    ) async {
      reviews.previousCard = card;
      await reveal(tester);
      await tester.tap(
        find.byKey(ValueKey<String>('review-rating-$ratingName')),
      );
      await tester.pumpAndSettle();
    }

    Future<void> rateEasy(WidgetTester tester, Card card) =>
        rateCard(tester, card, 'easy');

    Future<void> rateGood(WidgetTester tester, Card card) =>
        rateCard(tester, card, 'good');

    /// Сдвигает часы экрана и fake-async вместе.
    ///
    /// `tester.pump(Duration)` двигает `Timer`, но не `DateTime`: без
    /// одновременного сдвига часов остаток бюджета считался бы по неподвижному
    /// времени и проверка «срок наступил / ещё не наступил» была бы
    /// недостоверной.
    Future<void> advance(WidgetTester tester, Duration delta) async {
      fakeNow = fakeNow.add(delta);
      await tester.pump(delta);
      await tester.pump();
    }

    Finder completion() =>
        find.byKey(const ValueKey<String>('session-completion'));

    Finder undoAction() =>
        find.byKey(const ValueKey<String>('completion-undo'));

    Future<void> completeTwoCards(
      WidgetTester tester,
      List<Card> deckCards, {
      Duration budget = const Duration(minutes: 2),
    }) async {
      await pumpBudgetSession(tester, deckCards, budget: budget);
      await rateEasy(tester, deckCards[0]);
      await rateEasy(tester, deckCards[1]);
      expect(completion(), findsOneWidget);
    }

    testWidgets('бюджет истёк при открытой сводке: Undo сразу даёт Time Up', (
      WidgetTester tester,
    ) async {
      final List<Card> deckCards = budgetCards();
      await completeTwoCards(tester, deckCards);
      final AppLocalizations l10n = l10nOf(tester);

      // Срок наступает, пока открыта сводка: сводка завершения не подменяется
      // Time Up — последнюю оценку ещё можно отменить (ADR-081).
      await advance(tester, const Duration(minutes: 2));
      expect(find.text(l10n.reviewTimeUpTitle), findsNothing);
      expect(completion(), findsOneWidget);
      expect(undoAction(), findsOneWidget);

      // Возврат из фона на открытой сводке не превращает её в Time Up и не
      // отнимает Undo: срок проверяется при отмене оценки.
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
      expect(find.text(l10n.reviewTimeUpTitle), findsNothing);
      expect(undoAction(), findsOneWidget);

      await tester.tap(undoAction());
      await tester.pumpAndSettle();

      expect(reviews.undone, hasLength(1));
      expect(reviews.ratings, hasLength(2), reason: 'время не пишет FSRS');
      expect(
        find.text(l10n.reviewTimeUpTitle),
        findsOneWidget,
        reason: 'срок бюджета наступил: активная сессия не продолжается',
      );
      expect(completion(), findsOneWidget);
      expect(undoAction(), findsNothing, reason: 'Time Up не даёт Undo');
      expect(find.byKey(const ValueKey<String>('review-reveal')), findsNothing);

      // Time Up идемпотентен: повторная клавиша отмены не отменяет вторую
      // оценку и не меняет экран.
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
      await tester.pumpAndSettle();
      expect(reviews.undone, hasLength(1));
      expect(find.text(l10n.reviewTimeUpTitle), findsOneWidget);

      // Возврат из фона после Time Up не создаёт второе завершение.
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      fakeNow = fakeNow.add(const Duration(minutes: 30));
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
      expect(find.text(l10n.reviewTimeUpTitle), findsOneWidget);
      expect(completion(), findsOneWidget);
      expect(reviews.undone, hasLength(1));
    });

    testWidgets('Undo до срока: остаток исходного бюджета, а не новый бюджет', (
      WidgetTester tester,
    ) async {
      final List<Card> deckCards = budgetCards();
      await completeTwoCards(tester, deckCards);

      await advance(tester, const Duration(minutes: 1));
      await tester.tap(undoAction());
      await tester.pumpAndSettle();
      final AppLocalizations l10n = l10nOf(tester);
      expect(find.text('Второй вопрос бюджета'), findsOneWidget);

      // Запасы по 15 секунд с каждой стороны: `pumpAndSettle` сдвигает
      // fake-async на длительность анимаций, точное равенство секунд здесь
      // недостоверно. Новый полный бюджет дал бы завершение только к 3-й
      // минуте от старта, то есть после обеих проверок.
      await advance(tester, const Duration(seconds: 45));
      expect(
        find.text(l10n.reviewTimeUpTitle),
        findsNothing,
        reason: 'остаток исходного бюджета ещё не истёк',
      );
      expect(find.text('Второй вопрос бюджета'), findsOneWidget);
      await advance(tester, const Duration(seconds: 25));
      expect(
        find.text(l10n.reviewTimeUpTitle),
        findsOneWidget,
        reason: 'срок тот же: Undo не выдаёт новый полный бюджет',
      );
    });

    testWidgets('возврат из фона после срока применяет Time Up', (
      WidgetTester tester,
    ) async {
      final List<Card> deckCards = budgetCards();
      await pumpBudgetSession(
        tester,
        deckCards,
        budget: const Duration(minutes: 1),
      );
      expect(
        find.byKey(const ValueKey<String>('review-reveal')),
        findsOneWidget,
      );

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      // В фоне таймеры не тикают: двигаем только часы экрана.
      fakeNow = fakeNow.add(const Duration(minutes: 5));
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();

      final AppLocalizations l10n = l10nOf(tester);
      expect(
        find.text(l10n.reviewTimeUpTitle),
        findsOneWidget,
        reason: 'возврат из фона пересчитывает бюджет по часам',
      );
      expect(reviews.ratings, isEmpty);
    });

    testWidgets('возврат из фона до срока: таймер вооружён на остаток', (
      WidgetTester tester,
    ) async {
      final List<Card> deckCards = budgetCards();
      await pumpBudgetSession(
        tester,
        deckCards,
        budget: const Duration(minutes: 1),
      );

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      fakeNow = fakeNow.add(const Duration(seconds: 30));
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
      final AppLocalizations l10n = l10nOf(tester);
      expect(find.text(l10n.reviewTimeUpTitle), findsNothing);

      // Остаток — 30 секунд от исходного срока: после resume таймер
      // перевооружён на него, а не на полную минуту.
      await tester.pump(const Duration(seconds: 29));
      expect(find.text(l10n.reviewTimeUpTitle), findsNothing);
      await tester.pump(const Duration(seconds: 1));
      await tester.pump();
      expect(find.text(l10n.reviewTimeUpTitle), findsOneWidget);
    });

    testWidgets('Learning-сессия: бюджет истёк на сводке — Undo даёт Time Up', (
      WidgetTester tester,
    ) async {
      final List<Card> deckCards = <Card>[
        makeCard(
          id: 'lb1',
          deckId: 'deck-1',
          front: 'Вопрос учения бюджета',
          back: 'Ответ учения бюджета',
        ),
      ];
      await pumpBudgetSession(
        tester,
        deckCards,
        budget: const Duration(minutes: 30),
      );
      await rateGood(tester, deckCards.single); // Learning: шаг 1 (+10 мин)
      expect(
        find.byKey(const ValueKey<String>('review-waiting')),
        findsOneWidget,
      );

      await advance(tester, const Duration(minutes: 10));
      expect(find.text('Вопрос учения бюджета'), findsOneWidget);
      await rateGood(tester, deckCards.single); // → Review, сессия завершена
      expect(completion(), findsOneWidget);

      await advance(tester, const Duration(minutes: 20)); // бюджет 30 минут
      expect(undoAction(), findsOneWidget);

      await tester.tap(undoAction());
      await tester.pumpAndSettle();

      final AppLocalizations l10n = l10nOf(tester);
      expect(reviews.undone, hasLength(1));
      expect(reviews.ratings, hasLength(2), reason: 'время не пишет FSRS');
      expect(
        find.text(l10n.reviewTimeUpTitle),
        findsOneWidget,
        reason: 'очередь Learning не продлевает бюджет',
      );
    });

    testWidgets('без бюджета Time Up не наступает', (
      WidgetTester tester,
    ) async {
      final List<Card> deckCards = budgetCards();
      await pumpBudgetSession(tester, deckCards);

      await advance(tester, const Duration(minutes: 180));

      expect(find.text(l10nOf(tester).reviewTimeUpTitle), findsNothing);
      expect(
        find.byKey(const ValueKey<String>('review-reveal')),
        findsOneWidget,
      );
    });

    testWidgets('нулевой бюджет истекает сразу', (WidgetTester tester) async {
      final List<Card> deckCards = budgetCards();
      await pumpBudgetSession(tester, deckCards, budget: Duration.zero);

      expect(find.text(l10nOf(tester).reviewTimeUpTitle), findsOneWidget);
      expect(reviews.ratings, isEmpty);
    });

    testWidgets('dispose отменяет таймер бюджета', (WidgetTester tester) async {
      final List<Card> deckCards = budgetCards();
      await pumpBudgetSession(
        tester,
        deckCards,
        budget: const Duration(minutes: 1),
      );

      await tester.pumpWidget(const SizedBox());
      fakeNow = fakeNow.add(const Duration(minutes: 5));
      await tester.pump(const Duration(minutes: 5));

      expect(tester.takeException(), isNull);
      expect(reviews.ratings, isEmpty);
    });
  });

  // RM-07 (F-04): экран закрывается, пока запись оценки ждёт БД. После dispose
  // экран не трогает `ref` (haptics) и не показывает ошибку сохранения; сама
  // запись остаётся в БД — её откатывает следующая сессия, как и раньше.
  group('RM-07: экран закрыт во время записи оценки', () {
    late List<Object?> haptics;

    /// Перехватывает платформенные haptics так же, как тесты A4.4/A7.2.
    void countHaptics(WidgetTester tester) {
      haptics = <Object?>[];
      final TestWidgetsFlutterBinding harness = tester.binding;
      harness.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (MethodCall call) async {
          if (call.method == 'HapticFeedback.vibrate') {
            haptics.add(call.arguments);
          }
          return null;
        },
      );
      addTearDown(
        () => harness.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          null,
        ),
      );
    }

    /// Раскрывает ответ и начинает запись, задерживая её на [recordGate].
    Future<Completer<void>> startGatedRating(WidgetTester tester) async {
      final List<Card> deckCards = twoCards();
      await pumpSession(tester, overrides: overridesFor(deckCards));
      reviews.previousCard = deckCards.first;
      await reveal(tester);
      final Completer<void> gate = Completer<void>();
      reviews.recordGate = gate;
      await tester.tap(
        find.byKey(const ValueKey<String>('review-rating-good')),
      );
      await tester.pump();
      expect(reviews.ratings, isEmpty, reason: 'запись ещё ждёт БД');
      return gate;
    }

    testWidgets('нет исключения и haptic, оценка остаётся в БД', (
      WidgetTester tester,
    ) async {
      countHaptics(tester);
      final Completer<void> gate = await startGatedRating(tester);

      // Пока идёт запись, маршрут сессии закрывается (выход пользователя).
      await tester.pumpWidget(const SizedBox());
      haptics.clear();

      gate.complete();
      await tester.pump();
      await tester.pump();

      expect(tester.takeException(), isNull);
      expect(reviews.ratings, <Rating>[
        Rating.good,
      ], reason: 'запись уже в БД и не откатывается экраном');
      expect(reviews.cardIds, <String>['card-1']);
      expect(haptics, isEmpty, reason: 'haptic не играется на disposed экране');
    });

    testWidgets('ошибка записи после закрытия экрана не всплывает', (
      WidgetTester tester,
    ) async {
      countHaptics(tester);
      final Completer<void> gate = await startGatedRating(tester);

      await tester.pumpWidget(const SizedBox());
      haptics.clear();

      gate.completeError(StateError('БД недоступна'));
      await tester.pump();
      await tester.pump();

      expect(tester.takeException(), isNull);
      expect(reviews.ratings, isEmpty);
      expect(haptics, isEmpty);
    });

    testWidgets('живой экран: haptic оценки по-прежнему играется', (
      WidgetTester tester,
    ) async {
      countHaptics(tester);
      final List<Card> deckCards = twoCards();
      await pumpSession(tester, overrides: overridesFor(deckCards));
      reviews.previousCard = deckCards.first;
      await reveal(tester);

      await tester.tap(
        find.byKey(const ValueKey<String>('review-rating-good')),
      );
      await tester.pumpAndSettle();

      expect(
        haptics,
        contains('HapticFeedbackType.lightImpact'),
        reason: 'нормальный путь: haptic «Знаю» не потерян',
      );
      expect(reviews.ratings, <Rating>[Rating.good]);
    });
  });
}
