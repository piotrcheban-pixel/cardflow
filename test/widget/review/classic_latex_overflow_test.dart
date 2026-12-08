// REDESIGN-20 · Wave 1.1 · AUD-18-02 — LaTeX в Classic / Practice / Feed.
//
// Аудит REDESIGN-18 воспроизвёл дефект на экране «Классика»: 320×720, кегль
// 150 %, ответ `$T = 2\pi\sqrt{\dfrac{l}{g}}$` →
// `A RenderLine overflowed by 9.9 pixels on the right.` Формула обрезается
// правой границей карточки.
//
// Этот файл проверяет реальные экраны сессий (не изолированный `LatexText`):
// Classic, Practice и Feed используют общий `CardContentView`. Здесь же —
// жесты: локальная прокрутка широкой формулы не перелистывает карточку и не
// отнимает тап у карточки.
//
//   fvm flutter test --no-pub test/widget/review/classic_latex_overflow_test.dart
import 'dart:io' show Platform;

import 'package:flutter_math_fork/flutter_math.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' hide Card;

import 'package:tezo/domain/cards/card.dart';
import 'package:tezo/domain/decks/deck_summary.dart';
import 'package:tezo/ui/cards/content/math_formula_view.dart';
import 'package:tezo/ui/review/feed_card_view.dart';

import '../../helpers/decks_fakes.dart';
import '../../helpers/pump_app.dart';
import '../../helpers/review_fakes.dart';
import '../../helpers/test_fonts.dart';

/// Репро аудита.
const String kReproFormula = r'$T = 2\pi\sqrt{\dfrac{l}{g}}$';

/// Формула значительно шире карточки: сумма, индексы, дроби, корень.
const String kLongFormula =
    r'$S = \sum_{i=1}^{n}\dfrac{a_i+b_i}{c_i-d_i}\cdot'
    r'\sqrt{\dfrac{x_i^2+y_i^2}{z_i^2}}$';

void main() {
  setUpAll(() async {
    await loadTestFonts();
    await loadMathFonts();
  });

  final DateTime now = DateTime.utc(2026, 12, 5, 12);

  Card formulaCard({String id = 'card-1', String back = kReproFormula}) {
    return Card(
      id: id,
      deckId: 'deck-1',
      front: 'Формула периода колебаний математического маятника',
      back: back,
      cardType: CardType.basic,
      state: CardState.newCard,
      createdAt: now,
      updatedAt: now,
    );
  }

  List<Card> sessionCards({String back = kReproFormula}) => <Card>[
    formulaCard(back: back),
    for (int index = 2; index <= 4; index++)
      Card(
        id: 'card-$index',
        deckId: 'deck-1',
        front: 'Контрольный вопрос $index',
        back: 'Контрольный ответ $index',
        cardType: CardType.basic,
        state: CardState.newCard,
        createdAt: now,
        updatedAt: now,
      ),
  ];

  List<String> drainErrors(WidgetTester tester) {
    final List<String> messages = <String>[];
    Object? error = tester.takeException();
    while (error != null) {
      messages.add(error.toString().split('\n').first.trim());
      error = tester.takeException();
    }
    return messages;
  }

  List<Override> overridesFor(List<Card> cards) {
    return decksOverrides(
      deckRepository: FakeDeckRepository(
        summaries: <DeckSummary>[
          makeSummary(
            id: 'deck-1',
            name: 'Биология клетки',
            totalCards: cards.length,
            newCards: cards.length,
            dueCards: cards.length,
          ),
        ],
      ),
      cardRepository: FakeCardRepository(cards: cards),
      reviewRepository: FakeReviewRepository(),
      practiceRepository: FakePracticeRepository(),
    );
  }

  /// Открывает экран сессии в [viewport] с системным кеглем [scale].
  Future<void> pumpSession(
    WidgetTester tester, {
    required String location,
    required List<Card> cards,
    required Size viewport,
    required double scale,
  }) async {
    tester.view.physicalSize = viewport * 2;
    tester.view.devicePixelRatio = 2;
    tester.platformDispatcher.textScaleFactorTestValue = scale;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

    await tester.pumpWidget(
      appWithRouter(
        overrides: overridesFor(cards),
        routes: decksRoutes(),
        initialLocation: location,
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
  }

  Future<void> reveal(
    WidgetTester tester, {
    String key = 'review-reveal',
  }) async {
    await tester.tap(find.byKey(ValueKey<String>(key)));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump(const Duration(milliseconds: 300));
  }

  Finder formulaView() => find.byType(MathFormulaView);

  Finder formulaMath() =>
      find.descendant(of: formulaView(), matching: find.byType(Math));

  double scrollExtent(WidgetTester tester) {
    return tester
        .state<ScrollableState>(
          find.descendant(of: formulaView(), matching: find.byType(Scrollable)),
        )
        .position
        .maxScrollExtent;
  }

  /// Формула целиком внутри прямоугольника карточки (обе оси).
  void expectInsideCard(WidgetTester tester, Finder card, String label) {
    final Rect formula = tester.getRect(formulaView());
    final Rect cardRect = tester.getRect(card);
    expect(
      formula.left,
      greaterThanOrEqualTo(cardRect.left - 0.5),
      reason: '$label: формула за левым краем карточки',
    );
    expect(
      formula.right,
      lessThanOrEqualTo(cardRect.right + 0.5),
      reason: '$label: формула за правым краем карточки',
    );
    expect(
      formula.top,
      greaterThanOrEqualTo(cardRect.top - 0.5),
      reason: '$label: формула выше карточки',
    );
    expect(
      formula.bottom,
      lessThanOrEqualTo(cardRect.bottom + 0.5),
      reason: '$label: формула ниже карточки',
    );
  }

  /// Масштаб показанной формулы по отношению к натуральной ширине.
  double shownRatio(WidgetTester tester) =>
      tester.getSize(formulaView()).width / tester.getSize(formulaMath()).width;

  group('Classic', () {
    testWidgets('320×720 × 150 %: формула ответа не выходит за карточку', (
      WidgetTester tester,
    ) async {
      await pumpSession(
        tester,
        location: '/decks/deck-1/study',
        cards: sessionCards(),
        viewport: const Size(320, 720),
        scale: 1.5,
      );
      await reveal(tester);

      expect(
        drainErrors(tester),
        isEmpty,
        reason:
            'ожидалось: 0 overflow; получено: формула обрезается карточкой '
            'на 320×720 × 150 %',
      );
      expect(find.byType(Math), findsOneWidget);
      expect(
        find.byKey(const ValueKey<String>('review-rating-panel')),
        findsOneWidget,
        reason: 'ответ раскрыт, оценки доступны',
      );
      expect(
        find.textContaining(r'$', findRichText: true),
        findsNothing,
        reason: 'сырой LaTeX в карточке не остаётся',
      );
      expectInsideCard(
        tester,
        find.byKey(const ValueKey<String>('review-card')),
        'Classic 320×150',
      );
      // Репро шире колонки лишь на несколько процентов — уменьшение без
      // прокрутки, в пределах 10 %.
      expect(scrollExtent(tester), 0);
      expect(shownRatio(tester), greaterThanOrEqualTo(kMathFormulaMinScale));
    }, skip: Platform.isLinux || Platform.isMacOS);

    testWidgets('матрица Classic: ни одного RenderLine overflow', (
      WidgetTester tester,
    ) async {
      const List<Size> viewports = <Size>[
        Size(320, 720),
        Size(360, 800),
        Size(390, 844),
        Size(430, 932),
        Size(800, 600),
        Size(1280, 800),
      ];
      const List<double> scales = <double>[1, 1.3, 1.5];
      for (final Size viewport in viewports) {
        for (final double scale in scales) {
          final String label =
              '${viewport.width.round()}×'
              '${viewport.height.round()} · ${(scale * 100).round()} %';
          await pumpSession(
            tester,
            location: '/decks/deck-1/study',
            cards: sessionCards(),
            viewport: viewport,
            scale: scale,
          );
          await reveal(tester);
          expect(
            drainErrors(tester),
            isEmpty,
            reason: 'overflow в Classic на $label',
          );
          expect(
            find.byType(Math),
            findsOneWidget,
            reason: 'формула ответа на $label',
          );
          expectInsideCard(
            tester,
            find.byKey(const ValueKey<String>('review-card')),
            'Classic $label',
          );
          // Формула либо fitting (масштаб 1), либо вписана не сильнее 10 %;
          // прокрутка на репро не включается.
          if (scrollExtent(tester) == 0) {
            expect(
              shownRatio(tester),
              greaterThanOrEqualTo(kMathFormulaMinScale),
              reason: 'Classic $label: уменьшение больше 10 %',
            );
          }
        }
      }
    });

    testWidgets('длинная формула: локальная прокрутка, карточка не листается', (
      WidgetTester tester,
    ) async {
      await pumpSession(
        tester,
        location: '/decks/deck-1/study',
        cards: sessionCards(back: kLongFormula),
        viewport: const Size(320, 720),
        scale: 1.5,
      );
      await reveal(tester);

      expect(
        drainErrors(tester),
        isEmpty,
        reason: 'длинная формула обрезается в Classic',
      );
      final double extent = scrollExtent(tester);
      expect(
        extent,
        greaterThan(0),
        reason: 'длинная формула должна прокручиваться локально',
      );
      expect(
        tester.getSize(formulaView()).height,
        closeTo(tester.getSize(formulaMath()).height, 0.5),
        reason: 'масштаб не уменьшается: высота формулы прежняя',
      );
      final ScrollPosition position = tester
          .state<ScrollableState>(
            find.descendant(
              of: formulaView(),
              matching: find.byType(Scrollable),
            ),
          )
          .position;
      expect(position.pixels, 0);

      // Горизонтальный жест по формуле прокручивает её и не уводит сессию
      // на другую карточку/экран.
      await tester.drag(formulaView(), const Offset(-400, 0));
      await tester.pumpAndSettle();
      expect(
        position.pixels,
        greaterThan(0),
        reason: 'жест по формуле не дошёл до локальной прокрутки',
      );
      expect(
        find.byType(Math),
        findsOneWidget,
        reason: 'карточка не сменилась',
      );
      expect(
        find.byKey(const ValueKey<String>('review-rating-panel')),
        findsOneWidget,
        reason: 'ответ остался раскрытым: жеста перелистывания нет',
      );
      expect(
        find.byKey(const ValueKey<String>('session-completion')),
        findsNothing,
      );
    });
  });

  group('Practice', () {
    testWidgets('320×720 × 150 %: формула тренировки не обрезается', (
      WidgetTester tester,
    ) async {
      await pumpSession(
        tester,
        location: '/decks/deck-1/practice',
        cards: sessionCards(),
        viewport: const Size(320, 720),
        scale: 1.5,
      );
      await reveal(tester, key: 'practice-reveal');

      expect(
        drainErrors(tester),
        isEmpty,
        reason: 'формула обрезается на экране тренировки',
      );
      expect(find.byType(Math), findsOneWidget);
      expectInsideCard(
        tester,
        find.byKey(const ValueKey<String>('practice-card')),
        'Practice 320×150',
      );
      expect(
        find.byKey(const ValueKey<String>('review-rating-panel')),
        findsOneWidget,
      );
    });
  });

  group('Feed', () {
    testWidgets('320×720 × 150 %: формула ответа не выходит за карточку', (
      WidgetTester tester,
    ) async {
      await pumpSession(
        tester,
        location: '/decks/deck-1/feed',
        cards: sessionCards(),
        viewport: const Size(320, 720),
        scale: 1.5,
      );

      // Цикл ленты случаен (Shuffle Bag, ADR-080): прокручиваем до карточки с
      // формулой, затем открываем ответ.
      final Finder pageView = find.byKey(
        const ValueKey<String>('feed-page-view'),
      );
      for (int attempt = 0; attempt < 8; attempt++) {
        final FeedCardView visible = tester.widget<FeedCardView>(
          find.byType(FeedCardView).first,
        );
        if (visible.card?.id == 'card-1') break;
        await tester.fling(pageView, const Offset(0, -420), 1400);
        await tester.pumpAndSettle();
      }
      await tester.tap(find.byKey(const ValueKey<String>('feed-card')).first);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));
      await tester.pumpAndSettle();

      expect(
        drainErrors(tester),
        isEmpty,
        reason: 'формула обрезается в «Ленте»',
      );
      expect(find.byType(Math), findsOneWidget);
      expectInsideCard(
        tester,
        find.byKey(const ValueKey<String>('feed-card')).first,
        'Feed 320×150',
      );
    });
  });
}
