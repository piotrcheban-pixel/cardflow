// REDESIGN-18 final integration audit — инварианты и функциональная целостность.
//
//   $env:AUDIT18='invariants'; fvm flutter test tool/audit18/invariants_test.dart \
//       --no-pub --update-goldens --tags golden
//
// Проверяет: FSRS/review_logs не меняются в Ленте, В тренировке; двойное
// нажатие не пишет две оценки; состояние не теряется при отмене выхода;
// CTA завершения соответствует источнику запуска; отсутствие скачков в Ленте.
@Tags(<String>['golden'])
library;

import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' hide Card;

import 'package:tezo/domain/cards/card.dart' as domain;
import 'package:tezo/domain/decks/deck_summary.dart';
import 'package:tezo/domain/review/practice_repository.dart';
import 'package:tezo/domain/review/review_repository.dart';
import 'package:tezo/domain/review/review.dart';
import 'package:tezo/domain/scheduling/rating.dart';
import 'package:tezo/domain/scheduling/scheduling_card.dart';
import 'package:tezo/domain/session/session_origin.dart';
import 'package:tezo/domain/session/session_plan.dart';
import 'package:tezo/l10n/app_localizations.dart';
import 'package:tezo/ui/review/review_session_screen.dart';

import '../../test/helpers/decks_fakes.dart';
import '../../test/helpers/pump_app.dart';
import '../../test/helpers/review_fakes.dart';
import 'support.dart';

/// Журналирующий фейк FSRS-записи: падает, если Лента/Тренировка её тронут.
class _SpyReviewRepository implements ReviewRepository {
  final FakeReviewRepository _inner = FakeReviewRepository();
  int recordCalls = 0;
  int undoCalls = 0;

  @override
  Future<ReviewUndo> recordReview({
    required String cardId,
    required Rating rating,
    required DateTime reviewedAt,
    required SchedulingCard outcome,
    required String mode,
    Duration? elapsed,
  }) {
    recordCalls++;
    return _inner.recordReview(
      cardId: cardId,
      rating: rating,
      reviewedAt: reviewedAt,
      outcome: outcome,
      mode: mode,
      elapsed: elapsed,
    );
  }

  @override
  Future<void> undoReview(ReviewUndo undo) async {
    undoCalls++;
    await _inner.undoReview(undo);
  }
}

void main() {
  final AuditRecorder recorder = AuditRecorder('invariants');

  setUpAll(() async {
    await loadAuditFonts();
  });

  tearDownAll(() => recorder.flush());

  List<Override> overridesFor({
    required FakeDeckRepository decks,
    required FakeCardRepository cards,
    ReviewRepository? reviews,
    PracticeRepository? practice,
  }) {
    return decksOverrides(
      deckRepository: decks,
      cardRepository: cards,
      reviewRepository: reviews ?? FakeReviewRepository(),
      practiceRepository: practice ?? FakePracticeRepository(),
      dailyUsageRepository: FakeDailyUsageRepository(),
      cardMediaRepository: FakeCardMediaRepository(
        bytesById: <String, Uint8List>{},
        metadataById: auditMediaMetadata,
      ),
    );
  }

  Future<void> pump(
    WidgetTester tester,
    Widget app, {
    Size size = const Size(390, 844),
    double scale = 1,
  }) async {
    setView(tester, AuditView(size, scale: scale));
    await tester.pumpWidget(app);
    await tester.pump();
    try {
      await tester.pumpAndSettle(
        const Duration(milliseconds: 20),
        EnginePhase.sendSemanticsUpdate,
        const Duration(seconds: 4),
      );
    } on Object {
      await tester.pump(const Duration(milliseconds: 600));
    }
  }

  // --- I1: Лента не пишет review_logs и не меняет FSRS --------------------
  testWidgets('I1 feed does not touch FSRS/review_logs', (
    WidgetTester tester,
  ) async {
    final List<domain.Card> cards = <domain.Card>[
      auditCardWith(id: '1', front: 'Вопрос 1', back: 'Ответ 1'),
      auditCardWith(id: '2', front: 'Вопрос 2', back: 'Ответ 2'),
      auditCardWith(id: '3', front: 'Вопрос 3', back: 'Ответ 3'),
    ];
    final String? fsrsBefore = cards.first.fsrsJson;
    final DateTime? dueBefore = cards.first.due;
    final _SpyReviewRepository reviews = _SpyReviewRepository();
    final FakeCardRepository cardRepo = FakeCardRepository(cards: cards);
    await pump(
      tester,
      appWithAppRouter(
        overrides: overridesFor(
          decks: FakeDeckRepository(
            summaries: <DeckSummary>[
              makeSummary(
                id: 'deck-1',
                name: 'Лента',
                totalCards: 3,
                inProgressCards: 3,
                dueCards: 3,
              ),
            ],
          ),
          cards: cardRepo,
          reviews: reviews,
        ),
        initialLocation: '/decks/deck-1/feed',
      ),
    );

    final Finder pageView = find.byKey(
      const ValueKey<String>('feed-page-view'),
    );
    final Rect closeBefore = tester.getRect(
      find.byKey(const ValueKey<String>('review-close')),
    );
    final double counterLeftBefore = tester
        .getRect(find.byKey(const ValueKey<String>('feed-progress-counter')))
        .left;

    double? closeTopAfterSwipe;
    for (int index = 0; index < cards.length; index++) {
      await tester.tapAt(
        tester.getCenter(find.byKey(const ValueKey<String>('feed-page-view'))),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.fling(pageView, const Offset(0, -420), 1400);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      if (index == 0) {
        closeTopAfterSwipe = tester
            .getRect(find.byKey(const ValueKey<String>('review-close')))
            .top;
      }
    }
    await tester.pump(const Duration(milliseconds: 400));

    final List<domain.Card> after = await cardRepo.cardsByDeck('deck-1');
    recorder.add(
      'I1',
      'C_feed',
      '390x844',
      1,
      reviews.recordCalls == 0 ? 'ok' : 'exception',
      'recordReview calls=${reviews.recordCalls}',
    );
    expect(reviews.recordCalls, 0, reason: 'Лента записала review_logs');
    expect(reviews.undoCalls, 0);
    expect(after.first.fsrsJson, fsrsBefore, reason: 'FSRS изменён Лентой');
    expect(after.first.due, dueBefore, reason: 'due изменён Лентой');
    expect(
      closeBefore.top,
      closeTopAfterSwipe,
      reason: 'Скачок шапки при листании Ленты',
    );
    expect(counterLeftBefore, isNonNegative);
    expect(
      find.byKey(const ValueKey<String>('feed-skeleton')).evaluate(),
      isEmpty,
      reason: 'Скелет-заглушка видна после перелистывания',
    );
    expect(find.byKey(const ValueKey<String>('session-completion')), findsOne);
  });

  // --- I2: двойное нажатие оценки не пишет две записи ---------------------
  testWidgets('I2 double rating writes one log', (WidgetTester tester) async {
    final List<domain.Card> cards = <domain.Card>[
      auditCardWith(id: '1', front: 'Вопрос 1', back: 'Ответ 1'),
      auditCardWith(id: '2', front: 'Вопрос 2', back: 'Ответ 2'),
    ];
    final FakeReviewRepository reviews = FakeReviewRepository()
      ..previousCard = cards.first;
    final Completer<void> gate = Completer<void>();
    reviews.recordGate = gate;
    await pump(
      tester,
      appWithAppRouter(
        overrides: overridesFor(
          decks: FakeDeckRepository(
            summaries: <DeckSummary>[
              makeSummary(
                id: 'deck-1',
                name: 'Классика',
                totalCards: 2,
                inProgressCards: 2,
                dueCards: 2,
              ),
            ],
          ),
          cards: FakeCardRepository(cards: cards),
          reviews: reviews,
        ),
        initialLocation: '/decks/deck-1/study',
      ),
    );
    await tester.tap(find.byKey(const ValueKey<String>('review-reveal')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    await tester.tap(find.byKey(const ValueKey<String>('review-rating-good')));
    await tester.pump();
    final Finder good = find.byKey(
      const ValueKey<String>('review-rating-good'),
    );
    if (good.evaluate().isNotEmpty) {
      await tester.tap(good.first, warnIfMissed: false);
    }
    await tester.pump();
    gate.complete();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    recorder.add(
      'I2',
      'B_classic',
      '390x844',
      1,
      reviews.ratings.length == 1 ? 'ok' : 'exception',
      'ratings=${reviews.ratings.length}',
    );
    expect(
      reviews.ratings.length,
      1,
      reason: 'двойное нажатие записало ${reviews.ratings.length} оценок',
    );
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('$shotRoot/invariants/i2_double_rating.png'),
    );
  });

  // --- I3: Practice не трогает FSRS --------------------------------------
  testWidgets('I3 practice does not touch FSRS', (WidgetTester tester) async {
    final List<domain.Card> cards = <domain.Card>[
      auditCardWith(id: '1', front: 'Вопрос 1', back: 'Ответ 1'),
      auditCardWith(id: '2', front: 'Вопрос 2', back: 'Ответ 2'),
    ];
    final String? fsrsBefore = cards.first.fsrsJson;
    final _SpyReviewRepository reviews = _SpyReviewRepository();
    final FakePracticeRepository practice = FakePracticeRepository();
    await pump(
      tester,
      appWithAppRouter(
        overrides: overridesFor(
          decks: FakeDeckRepository(summaries: oneSummary()),
          cards: FakeCardRepository(cards: cards),
          reviews: reviews,
          practice: practice,
        ),
        initialLocation: '/decks/deck-1/practice',
      ),
    );
    for (int index = 0; index < cards.length; index++) {
      await tester.tap(find.byKey(const ValueKey<String>('practice-card')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.tap(
        find.byKey(const ValueKey<String>('review-rating-good')),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
    }
    recorder.add(
      'I3',
      'D_practice',
      '390x844',
      1,
      reviews.recordCalls == 0 && practice.ratings.length == 2
          ? 'ok'
          : 'exception',
      'fsrs=${reviews.recordCalls} practice=${practice.ratings.length}',
    );
    expect(reviews.recordCalls, 0, reason: 'Practice записала FSRS');
    expect(practice.ratings.length, 2);
    expect(practice.modes.every((String mode) => mode == 'practice'), isTrue);
    expect(cards.first.fsrsJson, fsrsBefore);
  });

  // --- I4: отмена выхода не теряет состояние -----------------------------
  testWidgets('I4 cancel exit keeps state', (WidgetTester tester) async {
    final List<domain.Card> cards = sessionWith(textCard());
    await pump(
      tester,
      appWithAppRouter(
        overrides: overridesFor(
          decks: FakeDeckRepository(
            summaries: <DeckSummary>[
              makeSummary(
                id: 'deck-1',
                name: 'Классика',
                totalCards: cards.length,
                inProgressCards: cards.length,
                dueCards: cards.length,
              ),
            ],
          ),
          cards: FakeCardRepository(cards: cards),
          reviews: FakeReviewRepository()..previousCard = cards.first,
        ),
        initialLocation: '/decks/deck-1/study',
      ),
    );
    await tester.tap(find.byKey(const ValueKey<String>('review-reveal')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    await tester.tap(find.byKey(const ValueKey<String>('review-close')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    final bool dialog = find
        .byKey(const ValueKey<String>('review-exit-confirm'))
        .evaluate()
        .isNotEmpty;
    await tester.tap(find.byKey(const ValueKey<String>('review-exit-cancel')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    final bool kept = find
        .byKey(const ValueKey<String>('review-rating-good'))
        .evaluate()
        .isNotEmpty;
    recorder.add(
      'I4',
      'B_classic',
      '390x844',
      1,
      dialog && kept ? 'ok' : 'exception',
      'dialog=$dialog ratingKept=$kept',
    );
    expect(dialog, isTrue);
    expect(kept, isTrue, reason: 'после отмены выхода ответ снова скрыт');
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('$shotRoot/invariants/i4_after_cancel.png'),
    );
  });

  // --- I5: CTA завершения соответствует источнику запуска -----------------
  testWidgets('I5 completion CTA matches origin', (WidgetTester tester) async {
    final List<domain.Card> cards = <domain.Card>[
      auditCardWith(id: '1', front: 'Вопрос 1', back: 'Ответ 1'),
      auditCardWith(id: '2', front: 'Вопрос 2', back: 'Ответ 2'),
    ];
    final FakeReviewRepository reviews = FakeReviewRepository();
    final List<Override> overrides = overridesFor(
      decks: FakeDeckRepository(summaries: oneSummary()),
      cards: FakeCardRepository(cards: cards),
      reviews: reviews,
    );
    setView(tester, const AuditView(Size(390, 844)));
    await tester.pumpWidget(
      appWithHome(
        overrides: overrides,
        home: ReviewSessionScreen(
          plan: SessionPlan(cards: cards, origin: SessionOrigin.constructor),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    for (final domain.Card card in cards) {
      reviews.previousCard = card;
      await tester.tap(find.byKey(const ValueKey<String>('review-card')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.tap(
        find.byKey(const ValueKey<String>('review-rating-good')),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
    }
    final AppLocalizations l10n = AppLocalizations.of(
      tester.element(find.byType(Scaffold).first),
    );
    final bool constructorCta = find
        .text(l10n.sessionCompletionToConstructor)
        .evaluate()
        .isNotEmpty;
    final bool deckCta = find
        .text(l10n.sessionCompletionToDeck)
        .evaluate()
        .isNotEmpty;
    recorder.add(
      'I5',
      'H_completion',
      '390x844',
      1,
      constructorCta && !deckCta ? 'ok' : 'exception',
      'constructor=$constructorCta deck=$deckCta',
    );
    expect(
      constructorCta,
      isTrue,
      reason: 'CTA запуска из конструктора должен быть «К конструктору»',
    );
    expect(deckCta, isFalse);
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('$shotRoot/invariants/i5_constructor_cta.png'),
    );
  });

  // --- I6: пустое состояние и отсутствие кнопки «Оценить» ----------------
  testWidgets('I6 classic empty state', (WidgetTester tester) async {
    await pump(
      tester,
      appWithAppRouter(
        overrides: overridesFor(
          decks: FakeDeckRepository(summaries: oneSummary()),
          cards: FakeCardRepository(),
        ),
        initialLocation: '/decks/deck-1/study',
      ),
    );
    final bool empty = find
        .byKey(const ValueKey<String>('review-empty-back'))
        .evaluate()
        .isNotEmpty;
    final bool noRating = find
        .byKey(const ValueKey<String>('review-rating-panel'))
        .evaluate()
        .isEmpty;
    recorder.add(
      'I6',
      'B_classic',
      '390x844',
      1,
      empty && noRating ? 'ok' : 'exception',
      'empty=$empty noRating=$noRating',
    );
    expect(empty, isTrue);
  });

  // --- I7: Feed: back из сессии возвращает на колоду ----------------------
  testWidgets('I7 feed back returns to deck', (WidgetTester tester) async {
    final List<domain.Card> cards = sessionWith(textCard(), total: 3);
    await pump(
      tester,
      appWithAppRouter(
        overrides: overridesFor(
          decks: FakeDeckRepository(
            summaries: <DeckSummary>[
              makeSummary(
                id: 'deck-1',
                name: 'Лента',
                totalCards: 3,
                inProgressCards: 3,
                dueCards: 3,
              ),
            ],
          ),
          cards: FakeCardRepository(cards: cards),
        ),
        initialLocation: '/decks/deck-1',
      ),
    );
    await tester.tap(find.byKey(const ValueKey<String>('deck-start-session')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey<String>('review-mode-feed')));
    await tester.pumpAndSettle();
    final bool feedOpen = find
        .byKey(const ValueKey<String>('feed-page-view'))
        .evaluate()
        .isNotEmpty;
    await tester.tap(find.byKey(const ValueKey<String>('review-close')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    final bool exitDialog = find
        .byKey(const ValueKey<String>('review-exit-confirm'))
        .evaluate()
        .isNotEmpty;
    if (exitDialog) {
      await tester.tap(
        find.byKey(const ValueKey<String>('review-exit-confirm')),
      );
      await tester.pumpAndSettle();
    }
    final bool backOnDeck = find
        .byKey(const ValueKey<String>('deck-start-session'))
        .evaluate()
        .isNotEmpty;
    recorder.add(
      'I7',
      'C_feed',
      '390x844',
      1,
      feedOpen && exitDialog && backOnDeck ? 'ok' : 'exception',
      'feed=$feedOpen dialog=$exitDialog back=$backOnDeck',
    );
    expect(backOnDeck, isTrue, reason: 'выход из Ленты не вернул на колоду');
  });

  // --- I8: Feed end не показывает оценки FSRS ----------------------------
  testWidgets('I8 feed end shows no ratings', (WidgetTester tester) async {
    final List<domain.Card> cards = <domain.Card>[
      auditCardWith(id: '1', front: 'Вопрос 1', back: 'Ответ 1'),
    ];
    await pump(
      tester,
      appWithAppRouter(
        overrides: overridesFor(
          decks: FakeDeckRepository(summaries: oneSummary()),
          cards: FakeCardRepository(cards: cards),
        ),
        initialLocation: '/decks/deck-1/feed',
      ),
    );
    await tester.fling(
      find.byKey(const ValueKey<String>('feed-page-view')),
      const Offset(0, -420),
      1400,
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    final bool completion = find
        .byKey(const ValueKey<String>('session-completion'))
        .evaluate()
        .isNotEmpty;
    final bool ratingStrip = find
        .byKey(const ValueKey<String>('completion-rating-strip'))
        .evaluate()
        .isNotEmpty;
    recorder.add(
      'I8',
      'H_completion',
      '390x844',
      1,
      completion && !ratingStrip ? 'ok' : 'exception',
      'completion=$completion ratingStrip=$ratingStrip',
    );
    expect(completion, isTrue);
    expect(
      ratingStrip,
      isFalse,
      reason: 'в конце Ленты показана разбивка оценок FSRS',
    );
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('$shotRoot/invariants/i8_feed_end.png'),
    );
  });

  // --- I9: time-up Classic не принимает оценки после истечения ----------
  testWidgets('I9 classic time up blocks rating', (WidgetTester tester) async {
    final List<domain.Card> cards = sessionWith(textCard(), total: 2);
    final FakeReviewRepository reviews = FakeReviewRepository()
      ..previousCard = cards.first;
    setView(tester, const AuditView(Size(390, 844)));
    await tester.pumpWidget(
      appWithHome(
        overrides: overridesFor(
          decks: FakeDeckRepository(summaries: oneSummary()),
          cards: FakeCardRepository(cards: cards),
          reviews: reviews,
        ),
        home: ReviewSessionScreen(
          plan: SessionPlan(
            cards: cards,
            origin: SessionOrigin.constructor,
            timeBudget: const Duration(milliseconds: 1),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 5));
    await tester.pump();
    final bool timeUp = find
        .byKey(const ValueKey<String>('completion-result'))
        .evaluate()
        .isNotEmpty;
    final bool rating = find
        .byKey(const ValueKey<String>('review-rating-good'))
        .evaluate()
        .isNotEmpty;
    recorder.add(
      'I9',
      'B_classic',
      '390x844',
      1,
      timeUp && !rating && reviews.ratings.isEmpty ? 'ok' : 'exception',
      'timeUp=$timeUp rating=$rating',
    );
    expect(timeUp, isTrue);
    expect(rating, isFalse);
    expect(reviews.ratings, isEmpty);
  });

  // --- I10: double tap «Начать» не создаёт две сессии --------------------
  testWidgets('I10 double tap deck start', (WidgetTester tester) async {
    final List<domain.Card> cards = sessionWith(textCard(), total: 2);
    await pump(
      tester,
      appWithAppRouter(
        overrides: overridesFor(
          decks: FakeDeckRepository(
            summaries: <DeckSummary>[
              makeSummary(
                id: 'deck-1',
                name: 'Классика',
                totalCards: 2,
                inProgressCards: 2,
                dueCards: 2,
              ),
            ],
          ),
          cards: FakeCardRepository(cards: cards),
        ),
        initialLocation: '/decks/deck-1',
      ),
    );
    final Finder start = find.byKey(
      const ValueKey<String>('deck-start-session'),
    );
    await tester.tap(start);
    await tester.pumpAndSettle();
    final int sheets = find
        .byKey(const ValueKey<String>('deck-modes-list'))
        .evaluate()
        .length;
    // Двойной выбор режима: второй тап приходит до завершения перехода.
    final Finder classic = find.byKey(
      const ValueKey<String>('review-mode-classic'),
    );
    await tester.tap(classic);
    await tester.pump();
    if (classic.evaluate().isNotEmpty) {
      await tester.tap(classic.first, warnIfMissed: false);
    }
    await tester.pumpAndSettle();
    final int sessions = find.byType(ReviewSessionScreen).evaluate().length;
    recorder.add(
      'I10',
      'A_deck',
      '390x844',
      1,
      sheets == 1 && sessions == 1 ? 'ok' : 'exception',
      'sheet=$sheets sessions=$sessions',
    );
    expect(sheets, 1, reason: 'лист режимов не один');
    expect(sessions, 1, reason: 'двойное нажатие открыло две сессии');
  });
}
