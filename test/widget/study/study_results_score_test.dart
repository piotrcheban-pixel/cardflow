// CF-01 (REDESIGN-15): счёт итогов Study-режимов.
//
// Контракт строки: `studyResultsScore(correct, total)` → «Верно: 2 из 8».
// До фикса сгенерированный метод принимал `(total, correct)`, а экран передавал
// `(correct, total)`, поэтому итог показывал «Верно: 8 из 2».
library;

import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' hide Card;

import 'package:tezo/domain/cards/card.dart';
import 'package:tezo/domain/study/match_game.dart';
import 'package:tezo/domain/study/true_false_question.dart';
import 'package:tezo/l10n/app_localizations.dart';
import 'package:tezo/ui/study/match_screen.dart';
import 'package:tezo/ui/study/study_session_chrome.dart';

import '../../helpers/decks_fakes.dart';
import '../../helpers/pump_app.dart';
import '../../helpers/review_fakes.dart';

void main() {
  final DateTime now = DateTime.utc(2026, 12, 4, 12);

  Card card(int index, {String? front, String? back}) {
    return makeCard(
      id: 'card-$index',
      deckId: 'deck-1',
      front: front ?? 'Понятие $index',
      back: back ?? 'Определение $index',
      createdAt: now,
      updatedAt: now,
    );
  }

  List<Card> deck(int count) => <Card>[
    for (int index = 1; index <= count; index++) card(index),
  ];

  Future<void> pumpRoute(
    WidgetTester tester, {
    required String location,
    required List<Card> cards,
  }) async {
    final FakeReviewRepository reviews = FakeReviewRepository()
      ..previousCard = cards.first;
    await tester.pumpWidget(
      appWithRouter(
        overrides: decksOverrides(
          deckRepository: FakeDeckRepository(),
          cardRepository: FakeCardRepository(cards: cards),
          reviewRepository: reviews,
        ),
        routes: decksRoutes(),
        initialLocation: location,
      ),
    );
    await tester.pumpAndSettle();
  }

  /// Индекс варианта ответа на экране «Теста»: [correct] — выбрать верный.
  int optionIndex(
    WidgetTester tester, {
    required bool correct,
    required String answer,
  }) {
    for (int index = 0; index < 6; index++) {
      final Finder tile = find.byKey(
        ValueKey<String>('study-option-tap-$index'),
      );
      if (tile.evaluate().isEmpty) continue;
      final bool matches = find
          .descendant(of: tile, matching: find.text(answer))
          .evaluate()
          .isNotEmpty;
      if (matches == correct) return index;
    }
    fail('вариант с correct=$correct не найден');
  }

  group('CF-01: локализация и экран итогов', () {
    testWidgets('studyResultsScore(correct, total) — 2/8, 0/8, 8/8, 1/1', (
      WidgetTester tester,
    ) async {
      await tester.pumpWidget(
        appWithHome(
          overrides: const <Override>[],
          home: const Scaffold(body: SizedBox.shrink()),
        ),
      );
      await tester.pumpAndSettle();
      final AppLocalizations l10n = l10nOf(tester);
      expect(l10n.studyResultsScore(2, 8), 'Верно: 2 из 8');
      expect(l10n.studyResultsScore(0, 8), 'Верно: 0 из 8');
      expect(l10n.studyResultsScore(8, 8), 'Верно: 8 из 8');
      expect(l10n.studyResultsScore(1, 1), 'Верно: 1 из 1');
    });

    testWidgets('итоги: 2 из 8 и точность 25 % согласованы', (
      WidgetTester tester,
    ) async {
      await tester.pumpWidget(
        appWithHome(
          overrides: const <Override>[],
          home: Scaffold(
            body: StudyResultsView(
              accuracy: 25,
              correct: 2,
              total: 8,
              mistakes: const <Card>[],
              onRepeatMistakes: null,
              onDone: () {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Верно: 2 из 8'), findsOneWidget);
      expect(find.text('Верно: 8 из 2'), findsNothing);
      expect(find.text('Точность: 25%'), findsOneWidget);
    });

    testWidgets('итоги: 0 из 8, 8 из 8 и 1 из 1', (WidgetTester tester) async {
      for (final (int correct, int total, String expected)
          in <(int, int, String)>[
            (0, 8, 'Верно: 0 из 8'),
            (8, 8, 'Верно: 8 из 8'),
            (1, 1, 'Верно: 1 из 1'),
          ]) {
        await tester.pumpWidget(
          appWithHome(
            overrides: const <Override>[],
            home: Scaffold(
              body: StudyResultsView(
                accuracy: total == 0 ? 0 : (correct * 100 / total).round(),
                correct: correct,
                total: total,
                mistakes: const <Card>[],
                onRepeatMistakes: null,
                onDone: () {},
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text(expected), findsOneWidget);
      }
    });
  });

  group('CF-01: все четыре режима', () {
    testWidgets('Тест: 2 верных из 8 — «Верно: 2 из 8»', (
      WidgetTester tester,
    ) async {
      final List<Card> cards = deck(8);
      await pumpRoute(tester, location: '/decks/deck-1/test', cards: cards);
      for (int index = 0; index < cards.length; index++) {
        final bool correct = index < 2;
        final int option = optionIndex(
          tester,
          correct: correct,
          answer: cards[index].back,
        );
        await tester.tap(
          find.byKey(ValueKey<String>('study-option-tap-$option')),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));
        await tester.tap(find.byKey(const ValueKey<String>('test-next')));
        await tester.pump();
      }
      expect(find.byType(StudyResultsView), findsOneWidget);
      expect(find.text('Верно: 2 из 8'), findsOneWidget);
      expect(find.text('Верно: 8 из 2'), findsNothing);
      expect(find.text('Точность: 25%'), findsOneWidget);
    });

    testWidgets('Ввод: 1 верный из 5 — «Верно: 1 из 5»', (
      WidgetTester tester,
    ) async {
      final List<Card> cards = deck(5);
      await pumpRoute(tester, location: '/decks/deck-1/typing', cards: cards);
      for (int index = 0; index < cards.length; index++) {
        final bool correct = index == 0;
        await tester.enterText(
          find.byKey(const ValueKey<String>('typing-input')),
          correct ? cards[index].back : 'неверный вариант',
        );
        await tester.tap(find.byKey(const ValueKey<String>('typing-check')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));
        await tester.tap(find.byKey(const ValueKey<String>('typing-next')));
        await tester.pump();
      }
      expect(find.byType(StudyResultsView), findsOneWidget);
      expect(find.text('Верно: 1 из 5'), findsOneWidget);
      expect(find.text('Верно: 5 из 1'), findsNothing);
      expect(find.text('Точность: 20%'), findsOneWidget);
    });

    testWidgets('Верно/Неверно: 1 верный из 5 — «Верно: 1 из 5»', (
      WidgetTester tester,
    ) async {
      final List<Card> cards = deck(5);
      // Экран строит вопросы тем же seed-ом (`deckId.hashCode`), поэтому
      // правильность утверждения вычисляется детерминированно и здесь.
      final Map<String, TrueFalseQuestion> questions =
          <String, TrueFalseQuestion>{
            for (final TrueFalseQuestion question in buildTrueFalseQuestions(
              cards: cards,
              seed: 'deck-1'.hashCode,
            ))
              question.card.id: question,
          };
      await pumpRoute(
        tester,
        location: '/decks/deck-1/true-false',
        cards: cards,
      );
      for (int index = 0; index < cards.length; index++) {
        final TrueFalseQuestion question = questions[cards[index].id]!;
        final bool answerCorrect = index == 0;
        final bool tapTrue = answerCorrect == question.isTrue;
        await tester.tap(
          find.byKey(ValueKey<String>(tapTrue ? 'tf-true' : 'tf-false')),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));
        await tester.tap(find.byKey(const ValueKey<String>('tf-next')));
        await tester.pump();
      }
      expect(find.byType(StudyResultsView), findsOneWidget);
      expect(find.text('Верно: 1 из 5'), findsOneWidget);
      expect(find.text('Верно: 5 из 1'), findsNothing);
      expect(find.text('Точность: 20%'), findsOneWidget);
    });

    testWidgets('Пары: итог режима не использует строку счёта', (
      WidgetTester tester,
    ) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final List<Card> cards = deck(6);
      await pumpRoute(tester, location: '/decks/deck-1/match', cards: cards);
      expect(find.byType(MatchScreen), findsOneWidget);

      final MatchGame game = MatchGame.build(cards: cards, seed: 0);
      for (int pair = 0; pair < cards.length; pair++) {
        final List<int> tiles = <int>[
          for (final MatchTile tile in game.tiles)
            if (tile.cardId == cards[pair].id) tile.index,
        ];
        expect(tiles, hasLength(2));
        await tester.tap(
          find.byKey(ValueKey<String>('match-tile-${tiles[0]}')),
        );
        await tester.pump();
        await tester.tap(
          find.byKey(ValueKey<String>('match-tile-${tiles[1]}')),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 20));
      }
      expect(
        find.byKey(const ValueKey<String>('match-completed')),
        findsOneWidget,
      );
      expect(find.textContaining('Верно:'), findsNothing);
      expect(find.textContaining('Точность:'), findsNothing);
    });
  });
}
