// REDESIGN-18 final integration audit — воспроизведение подтверждённых проблем.
//
//   fvm flutter test tool/audit18/repro_test.dart --no-pub --update-goldens \
//       --tags golden
//
// Каждый тест — детерминированное воспроизведение одной находки с геометрией
// (пересечение прямоугольников) и PNG. Пишет evidence/repro.tsv и
// screenshots/regressions/. Только аудит.
@Tags(<String>['golden'])
library;

import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' hide Card;

import 'package:tezo/domain/cards/card.dart' as domain;
import 'package:tezo/domain/decks/deck_summary.dart';

import '../../test/helpers/decks_fakes.dart';
import '../../test/helpers/pump_app.dart';
import '../../test/helpers/review_fakes.dart';
import 'support.dart';

String _rect(Rect value) =>
    '(${value.left.toStringAsFixed(1)},${value.top.toStringAsFixed(1)},'
    '${value.right.toStringAsFixed(1)},${value.bottom.toStringAsFixed(1)})';

bool _overlaps(Rect a, Rect b) => a.overlaps(b);

void main() {
  final AuditRecorder recorder = AuditRecorder('repro');

  setUpAll(() async {
    await loadAuditFonts();
  });

  tearDownAll(() => recorder.flush());

  List<Override> overridesFor(
    List<domain.Card> cards, {
    FakeReviewRepository? reviews,
  }) {
    return decksOverrides(
      deckRepository: FakeDeckRepository(
        summaries: <DeckSummary>[
          makeSummary(
            id: 'deck-1',
            name: 'Биология клетки',
            totalCards: cards.length,
            inProgressCards: cards.length,
            dueCards: cards.length,
          ),
        ],
      ),
      cardRepository: FakeCardRepository(cards: cards),
      reviewRepository: reviews ?? FakeReviewRepository(),
      practiceRepository: FakePracticeRepository(),
    );
  }

  Future<void> pump(
    WidgetTester tester,
    Widget app, {
    Size size = const Size(390, 844),
  }) async {
    setView(tester, AuditView(size));
    await tester.pumpWidget(app);
    await tester.pump();
    await tester.pumpAndSettle();
  }

  // --- R1: плавающее сообщение перекрывает нижний док сессии -------------
  testWidgets('R1 snackbar covers session dock', (WidgetTester tester) async {
    final List<domain.Card> cards = <domain.Card>[
      auditCardWith(
        id: '1',
        front: 'Что такое трёхфазная цепь?',
        back: kLongAnswer,
      ),
      auditCardWith(id: '2', front: 'Вопрос 2', back: 'Ответ 2'),
    ];
    final FakeReviewRepository reviews = FakeReviewRepository()
      ..previousCard = cards.first;
    await pump(
      tester,
      appWithAppRouter(
        overrides: overridesFor(cards, reviews: reviews),
        initialLocation: '/decks/deck-1',
      ),
    );
    // Сообщение того же вида, что показывает приложение после любого действия
    // (в сценарии S1 — «Карточка создана» после сохранения формы).
    final ScaffoldMessengerState messenger = tester
        .state<ScaffoldMessengerState>(find.byType(ScaffoldMessenger));
    messenger.showSnackBar(const SnackBar(content: Text('Карточка создана')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    await tester.tap(find.byKey(const ValueKey<String>('deck-start-session')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    await tester.tap(find.byKey(const ValueKey<String>('review-mode-classic')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));

    final bool snackbarVisible = find.byType(SnackBar).evaluate().isNotEmpty;
    final Rect? snackRect = snackbarVisible
        ? tester.getRect(find.byType(SnackBar).first)
        : null;
    final Rect revealRect = tester.getRect(
      find.byKey(const ValueKey<String>('review-reveal')),
    );
    final bool overlap = snackbarVisible && _overlaps(snackRect!, revealRect);

    // Тап по кнопке «Показать ответ», пока сообщение видно.
    await tester.tap(find.byKey(const ValueKey<String>('review-reveal')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    final bool revealedWhileSnackbar = find
        .byKey(const ValueKey<String>('review-rating-panel'))
        .evaluate()
        .isNotEmpty;

    ensureShotDir('regressions');
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('$shotRoot/regressions/r1_snackbar_over_dock.png'),
    );

    // После исчезновения сообщения кнопка работает.
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(const ValueKey<String>('review-reveal')),
      warnIfMissed: false,
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    final bool revealedAfterSnackbar = find
        .byKey(const ValueKey<String>('review-rating-panel'))
        .evaluate()
        .isNotEmpty;

    final String details =
        'snackbar=$snackbarVisible rect=${snackRect == null ? '-' : _rect(snackRect)} '
        'reveal=${_rect(revealRect)} overlap=$overlap '
        'revealedWhileSnackbar=$revealedWhileSnackbar '
        'revealedAfterSnackbar=$revealedAfterSnackbar';
    recorder.add(
      'R1',
      'B_classic',
      '390x844',
      1,
      overlap && !revealedWhileSnackbar && revealedAfterSnackbar
          ? 'exception'
          : 'ok',
      details,
    );
    debugPrint('R1 $details');
    expect(overlap, isTrue, reason: 'сообщение не пересекает док');
    expect(
      revealedWhileSnackbar,
      isFalse,
      reason: 'тап по «Показать ответ» дошёл при видимом сообщении',
    );
    expect(
      revealedAfterSnackbar,
      isTrue,
      reason: 'кнопка не работает и после исчезновения сообщения',
    );
  });

  // --- R2: LaTeX-формула выходит за карточку (320 × 150 %) ---------------
  testWidgets('R2 latex overflows card at 320/150', (
    WidgetTester tester,
  ) async {
    final List<domain.Card> cards = sessionWith(formulaCard());
    await pump(
      tester,
      appWithAppRouter(
        overrides: overridesFor(cards),
        initialLocation: '/decks/deck-1/study',
      ),
      size: const Size(320, 720),
    );
    tester.platformDispatcher.textScaleFactorTestValue = 1.5;
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.byKey(const ValueKey<String>('review-reveal')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));

    final List<String> errors = drainExceptions(tester);
    final bool overflow = errors.any(
      (String item) => item.contains('overflowed'),
    );
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('$shotRoot/regressions/r2_latex_overflow.png'),
    );
    final String details = 'overflow=$overflow errors=${errors.join(" | ")}';
    recorder.add(
      'R2',
      'B_classic',
      '320x720@150%',
      1.5,
      overflow ? 'overflow' : 'ok',
      details,
    );
    debugPrint('R2 $details');
    expect(overflow, isTrue, reason: 'формула снова помещается в карточку');
  });

  // --- R3: сообщение сессии не перекрывает оценки (проверка дизайна) ------
  testWidgets('R3 session notice covers rating dock', (
    WidgetTester tester,
  ) async {
    final List<domain.Card> cards = <domain.Card>[
      auditCardWith(id: '1', front: 'Вопрос 1', back: 'Ответ 1'),
      auditCardWith(id: '2', front: 'Вопрос 2', back: 'Ответ 2'),
    ];
    final FakeReviewRepository reviews = FakeReviewRepository()
      ..previousCard = cards.first
      ..recordError = StateError('boom');
    await pump(
      tester,
      appWithAppRouter(
        overrides: overridesFor(cards, reviews: reviews),
        initialLocation: '/decks/deck-1/study',
      ),
    );
    await tester.tap(find.byKey(const ValueKey<String>('review-reveal')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    await tester.tap(
      find.byKey(const ValueKey<String>('review-rating-good')),
      warnIfMissed: false,
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));

    final bool notice = find
        .byKey(const ValueKey<String>('session-notice'))
        .evaluate()
        .isNotEmpty;
    final Rect? noticeRect = notice
        ? tester.getRect(
            find.byKey(const ValueKey<String>('session-notice')).first,
          )
        : null;
    final Finder good = find.byKey(
      const ValueKey<String>('review-rating-good'),
    );
    final Rect? ratingRect = good.evaluate().isEmpty
        ? null
        : tester.getRect(good.first);
    final bool overlap =
        notice &&
        noticeRect != null &&
        ratingRect != null &&
        _overlaps(noticeRect, ratingRect);

    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('$shotRoot/regressions/r3_session_notice.png'),
    );
    final String details =
        'notice=$notice noticeRect=${noticeRect == null ? '-' : _rect(noticeRect)} '
        'ratingRect=${ratingRect == null ? '-' : _rect(ratingRect)} '
        'overlap=$overlap';
    recorder.add(
      'R3',
      'B_classic',
      '390x844',
      1,
      notice && !overlap ? 'ok' : 'exception',
      details,
    );
    debugPrint('R3 $details');
    expect(notice, isTrue, reason: 'сообщение об ошибке не показано');
    expect(
      overlap,
      isFalse,
      reason: 'сообщение сессии перекрывает панель оценок',
    );
  });

  // --- R4: CTA завершения ниже сгиба на 320 × 150 % ----------------------
  testWidgets('R4 completion CTA below fold at 320/150', (
    WidgetTester tester,
  ) async {
    final List<domain.Card> cards = <domain.Card>[
      auditCardWith(id: '1', front: 'Вопрос 1', back: 'Ответ 1'),
      auditCardWith(id: '2', front: 'Вопрос 2', back: 'Ответ 2'),
    ];
    final FakeReviewRepository reviews = FakeReviewRepository();
    setView(tester, const AuditView(Size(320, 720), scale: 1.5));
    await tester.pumpWidget(
      appWithAppRouter(
        overrides: overridesFor(cards, reviews: reviews),
        initialLocation: '/decks/deck-1/study',
      ),
    );
    await tester.pump();
    await tester.pumpAndSettle();
    for (final domain.Card card in cards) {
      reviews.previousCard = card;
      await tester.tap(find.byKey(const ValueKey<String>('review-reveal')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump(const Duration(milliseconds: 400));
      await tester.tap(
        find.byKey(const ValueKey<String>('review-rating-good')),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump(const Duration(milliseconds: 400));
    }
    final bool completion = find
        .byKey(const ValueKey<String>('session-completion'))
        .evaluate()
        .isNotEmpty;
    final Finder cta = find.byKey(const ValueKey<String>('completion-cta'));
    final Rect? ctaRect = cta.evaluate().isEmpty
        ? null
        : tester.getRect(cta.first);
    final double viewport =
        tester.view.physicalSize.height / tester.view.devicePixelRatio;
    final bool fullyVisible =
        ctaRect != null && ctaRect.bottom <= viewport + 0.5;
    final bool partiallyVisible =
        ctaRect != null && ctaRect.top < viewport && ctaRect.bottom > viewport;
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('$shotRoot/regressions/r4_completion_320_150.png'),
    );
    final String details =
        'completion=$completion viewport=$viewport '
        'cta=${ctaRect == null ? '-' : _rect(ctaRect)} '
        'fullyVisible=$fullyVisible partiallyVisible=$partiallyVisible';
    recorder.add(
      'R4',
      'B_classic',
      '320x720@150%',
      1.5,
      completion && ctaRect != null && !fullyVisible ? 'exception' : 'ok',
      details,
    );
    debugPrint('R4 $details');
    expect(completion, isTrue);
    expect(ctaRect, isNotNull);
  });
}
