// REDESIGN-17 · Wave 3 · этап 0 — RED-контракт Practice (CF-16).
//
// Проверяет целевой каркас: Practice использует Classic-сцену/док/шапку,
// прогресс-позицию и сохраняет поведение (оценки, undo, завершение).
// До реализации эти тесты падают: в Practice живёт SessionCard.
library;

import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' hide Card;

import 'package:tezo/domain/cards/card.dart';
import 'package:tezo/domain/decks/deck_summary.dart';
import 'package:tezo/domain/scheduling/rating.dart';
import 'package:tezo/l10n/app_localizations.dart';
import 'package:tezo/ui/review/classic/classic_control_dock.dart';
import 'package:tezo/ui/review/classic/classic_study_app_bar.dart';
import 'package:tezo/ui/review/classic/classic_study_card.dart';
import 'package:tezo/ui/review/review_chrome.dart';
import 'package:tezo/ui/review/review_toolbar.dart';
import 'package:tezo/ui/review/session_card.dart';

import '../../helpers/decks_fakes.dart';
import '../../helpers/pump_app.dart';
import '../../helpers/review_fakes.dart';

void main() {
  late FakePracticeRepository practice;

  List<Override> overridesFor(List<Card> deckCards) {
    practice = FakePracticeRepository();
    return decksOverrides(
      deckRepository: FakeDeckRepository(
        summaries: <DeckSummary>[
          makeSummary(
            id: 'deck-1',
            name: 'Биология клетки',
            totalCards: deckCards.length,
          ),
        ],
      ),
      cardRepository: FakeCardRepository(cards: deckCards),
      practiceRepository: practice,
    );
  }

  List<Card> practiceCards({int count = 2}) => <Card>[
    for (int index = 1; index <= count; index++)
      makeCard(
        id: 'card-$index',
        deckId: 'deck-1',
        front: 'Вопрос $index: что такое трёхфазная цепь?',
        back:
            'Ответ $index: совокупность трёх однофазных цепей с ЭДС, сдвинутыми '
            'по фазе на 120 градусов.',
        sourceExcerpt: 'Цитата источника для «Почему?».',
        createdAt: DateTime.utc(2026, 11, index),
      ),
  ];

  void setView(
    WidgetTester tester, {
    Size size = const Size(390, 844),
    double textScale = 1,
  }) {
    tester.view.physicalSize = size * 2;
    tester.view.devicePixelRatio = 2;
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  }

  Future<void> pumpPractice(
    WidgetTester tester, {
    List<Card>? cards,
    Size size = const Size(390, 844),
    double textScale = 1,
  }) async {
    setView(tester, size: size, textScale: textScale);
    await tester.pumpWidget(
      appWithRouter(
        overrides: overridesFor(cards ?? practiceCards()),
        routes: decksRoutes(),
        initialLocation: '/decks/deck-1/practice',
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> reveal(WidgetTester tester) async {
    await tester.tap(find.byKey(const ValueKey<String>('practice-card')));
    await tester.pumpAndSettle();
  }

  testWidgets('CF-16: Practice использует Classic-сцену, док и шапку', (
    WidgetTester tester,
  ) async {
    await pumpPractice(tester);

    expect(find.byType(ClassicStudyCard), findsOneWidget);
    expect(find.byType(ClassicControlDock), findsOneWidget);
    expect(find.byType(ClassicStudyAppBar), findsOneWidget);
    expect(find.byType(SessionCard), findsNothing);
    expect(find.byType(ReviewToolbar), findsNothing);
    expect(find.byType(ReviewSessionAppBar), findsNothing);
  });

  testWidgets('CF-16: сцена 500 px и ширина карточки Classic на 390', (
    WidgetTester tester,
  ) async {
    await pumpPractice(tester);
    expect(find.byType(ClassicStudyCard), findsOneWidget);
    final Size card = tester.getSize(find.byType(ClassicStudyCard));
    expect(card.height, closeTo(500, 1), reason: 'текстовая сцена Classic');
    expect(card.width, closeTo(350, 1), reason: '390 − 40 поля страницы');
  });

  testWidgets('CF-16: шапка показывает позицию, сегменты и «i»', (
    WidgetTester tester,
  ) async {
    await pumpPractice(tester);

    expect(find.byKey(const ValueKey<String>('review-title')), findsOneWidget);
    expect(
      find.byKey(const ValueKey<String>('review-counter')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey<String>('review-progress-segments')),
      findsOneWidget,
      reason: 'прогресс — сегменты позиции, как в Classic',
    );
    expect(find.byKey(const ValueKey<String>('review-info')), findsOneWidget);
    expect(find.text('1 / 2'), findsOneWidget);
  });

  testWidgets('CF-16: прогресс — позиция (1 / 2 → 2 / 2), а не «оценено»', (
    WidgetTester tester,
  ) async {
    await pumpPractice(tester);
    expect(find.text('1 / 2'), findsOneWidget);
    expect(find.textContaining('Пройдено'), findsNothing);

    await reveal(tester);
    await tester.tap(find.byKey(const ValueKey<String>('review-rating-good')));
    await tester.pumpAndSettle();

    expect(find.text('2 / 2'), findsOneWidget);
    expect(find.text('Пройдено 0 из 2'), findsNothing);
  });

  testWidgets('CF-16: оценки живут в Classic-доке, а не в карточке', (
    WidgetTester tester,
  ) async {
    await pumpPractice(tester);
    await reveal(tester);

    expect(
      find.descendant(
        of: find.byType(ClassicControlDock),
        matching: find.byKey(const ValueKey<String>('review-rating-good')),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.byType(ClassicStudyCard),
        matching: find.byType(ReviewToolbar),
      ),
      findsNothing,
    );
    expect(practice.ratings, isEmpty, reason: 'до нажатия оценок нет');
  });

  testWidgets('CF-16: 360 / 150 % — сцена, док и четыре оценки доступны', (
    WidgetTester tester,
  ) async {
    await pumpPractice(tester, size: const Size(360, 800), textScale: 1.5);
    expect(tester.takeException(), isNull, reason: 'overflow на 150 %');

    await reveal(tester);
    expect(tester.takeException(), isNull);

    for (final String rating in <String>['again', 'hard', 'good', 'easy']) {
      final Finder button = find.byKey(
        ValueKey<String>('review-rating-$rating'),
      );
      expect(button, findsOneWidget, reason: 'оценка $rating доступна');
      final Rect rect = tester.getRect(button);
      expect(rect.left, greaterThanOrEqualTo(-0.5));
      expect(rect.right, lessThanOrEqualTo(360.5));
      expect(rect.bottom, lessThanOrEqualTo(800.5));
    }
    expect(find.byKey(const ValueKey<String>('practice-reveal')), findsNothing);
    expect(find.byType(ClassicStudyCard), findsOneWidget);
  });

  testWidgets('CF-16: «i» открывает пояснение режима (без FSRS)', (
    WidgetTester tester,
  ) async {
    await pumpPractice(tester);
    final AppLocalizations l10n = l10nOf(tester);
    await tester.tap(find.byKey(const ValueKey<String>('review-info')));
    await tester.pumpAndSettle();

    expect(find.text(l10n.practiceSubtitle), findsOneWidget);
    expect(find.text(l10n.appInfoClose), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey<String>('app-info-close')));
    await tester.pumpAndSettle();
    expect(find.text(l10n.practiceSubtitle), findsNothing);
  });

  testWidgets('CF-16: оценка/undo сохраняют поведение Practice', (
    WidgetTester tester,
  ) async {
    await pumpPractice(tester);
    await reveal(tester);
    await tester.tap(find.byKey(const ValueKey<String>('review-rating-hard')));
    await tester.pumpAndSettle();

    expect(practice.ratings, <Rating>[Rating.hard]);
    expect(practice.modes, <String>['practice']);
    expect(find.text('2 / 2'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey<String>('review-undo')));
    await tester.pumpAndSettle();
    expect(practice.undoneLogIds, <String>['practice-log-1']);
    expect(find.text('1 / 2'), findsOneWidget);
    expect(
      find.byKey(const ValueKey<String>('review-rating-good')),
      findsOneWidget,
      reason: 'после undo карточка снова раскрыта и док доступен',
    );
  });
}
