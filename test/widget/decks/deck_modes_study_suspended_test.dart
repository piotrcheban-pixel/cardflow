// RM-01 · Лист режимов и Study-сессии: счётчик доступности совпадает с
// фактической очередью, а suspended-карточки не становятся ни вопросами, ни
// вариантами ответа.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' hide Card;

import 'package:tezo/domain/cards/card.dart';
import 'package:tezo/domain/decks/deck_summary.dart';
import 'package:tezo/l10n/app_localizations.dart';
import 'package:tezo/ui/study/multiple_choice_screen.dart';
import 'package:tezo/ui/study/true_false_screen.dart';
import 'package:tezo/ui/study/typing_screen.dart';

import '../../helpers/decks_fakes.dart';
import '../../helpers/pump_app.dart';
import '../../helpers/review_fakes.dart';

/// Смешанная колода: 5 активных карточек с короткими ответами и 2 suspended.
///
/// Ответы активных — «Органоид», «Рибосома», «Хлоропласт», «Лизосома»,
/// «Митохондрия»; suspended — «Гольджи» и «Ядро». «Гольджи» ближе всех к
/// ответу первой карточки по длине, поэтому на текущей реализации попадает в
/// варианты ответа (RED RM-01).
List<Card> _mixedDeck() {
  return <Card>[
    makeCard(
      id: 'card-0',
      deckId: 'deck-1',
      front: 'Вопрос 0',
      back: 'Органоид',
    ),
    makeCard(
      id: 'card-1',
      deckId: 'deck-1',
      front: 'Вопрос 1',
      back: 'Рибосома',
    ),
    makeCard(
      id: 'card-2',
      deckId: 'deck-1',
      front: 'Вопрос 2',
      back: 'Хлоропласт',
    ),
    makeCard(
      id: 'card-3',
      deckId: 'deck-1',
      front: 'Вопрос 3',
      back: 'Лизосома',
    ),
    makeCard(
      id: 'card-4',
      deckId: 'deck-1',
      front: 'Вопрос 4',
      back: 'Митохондрия',
    ),
    makeCard(
      id: 'suspended-0',
      deckId: 'deck-1',
      front: 'Скрытый вопрос 0',
      back: 'Гольджи',
      suspended: true,
    ),
    makeCard(
      id: 'suspended-1',
      deckId: 'deck-1',
      front: 'Скрытый вопрос 1',
      back: 'Ядро',
      suspended: true,
    ),
  ];
}

Future<void> _openModesSheet(
  WidgetTester tester, {
  required List<Card> cards,
}) async {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    appWithAppRouter(
      overrides: decksOverrides(
        deckRepository: FakeDeckRepository(
          summaries: <DeckSummary>[
            makeSummary(
              id: 'deck-1',
              name: 'Биология клетки',
              totalCards: cards.length,
              dueCards: cards.length,
              newCards: cards.length,
            ),
          ],
        ),
        cardRepository: FakeCardRepository(cards: cards),
      ),
      initialLocation: '/decks/deck-1',
    ),
  );
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(const ValueKey<String>('deck-start-session')));
  await tester.pumpAndSettle();
}

Future<void> _pumpStudyRoute(
  WidgetTester tester, {
  required String location,
  required List<Card> cards,
}) async {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final FakeReviewRepository reviews = FakeReviewRepository();
  reviews.previousCard ??= cards.first;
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

ListTile _tile(WidgetTester tester, String key) {
  return tester.widget<ListTile>(
    find.byKey(ValueKey<String>('review-mode-$key')),
  );
}

Finder _tileFinder(String key) =>
    find.byKey(ValueKey<String>('review-mode-$key'));

/// Все варианты ответа «Теста»: буква и текст собираются в один plain-text.
List<String> _optionTexts(WidgetTester tester) {
  final List<String> texts = <String>[];
  for (var index = 0; index < 4; index++) {
    final Finder option = find.byKey(ValueKey<String>('study-option-$index'));
    if (option.evaluate().isEmpty) continue;
    texts.add(plainTextUnder(tester, option));
  }
  return texts;
}

void main() {
  group('Лист режимов · счётчики Study-режимов (RM-01)', () {
    testWidgets(
      '31–33. Test/Typing/TrueFalse считают только активные карточки',
      (WidgetTester tester) async {
        await _openModesSheet(tester, cards: _mixedDeck());
        final AppLocalizations l10n = l10nOf(tester);

        expect(_tile(tester, 'test').enabled, isTrue);
        expect(
          find.descendant(
            of: _tileFinder('test'),
            matching: find.textContaining(l10n.studyModeAvailableCount(5)),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: _tileFinder('typing'),
            matching: find.textContaining(l10n.studyModeAvailableCount(5)),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: _tileFinder('true-false'),
            matching: find.textContaining(l10n.studyModeAvailableCount(5)),
          ),
          findsOneWidget,
        );
      },
    );

    testWidgets('35. завышенный счётчик (7) не показывается', (
      WidgetTester tester,
    ) async {
      await _openModesSheet(tester, cards: _mixedDeck());
      final AppLocalizations l10n = l10nOf(tester);
      final String inflated = l10n.studyModeAvailableCount(7);

      expect(find.textContaining(inflated), findsNothing);
      for (final String key in <String>['test', 'typing', 'true-false']) {
        expect(
          find.descendant(
            of: _tileFinder(key),
            matching: find.textContaining(inflated),
          ),
          findsNothing,
          reason: 'suspended не увеличивает доступность ($key)',
        );
      }
    });

    testWidgets('34. все карточки suspended — режимы недоступны', (
      WidgetTester tester,
    ) async {
      final List<Card> cards = <Card>[
        for (var index = 0; index < 5; index++)
          makeCard(
            id: 'suspended-$index',
            deckId: 'deck-1',
            front: 'Скрытый вопрос $index',
            back: 'Ответ $index',
            suspended: true,
          ),
      ];
      await _openModesSheet(tester, cards: cards);
      final AppLocalizations l10n = l10nOf(tester);

      expect(_tile(tester, 'test').enabled, isFalse);
      expect(_tile(tester, 'typing').enabled, isFalse);
      expect(_tile(tester, 'true-false').enabled, isFalse);
      expect(
        find.descendant(
          of: _tileFinder('test'),
          matching: find.textContaining(l10n.studyModeTestNotEnough(0)),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: _tileFinder('typing'),
          matching: find.textContaining(l10n.studyModeTypingNotEnough(0)),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: _tileFinder('true-false'),
          matching: find.textContaining(l10n.studyModeTrueFalseNotEnough),
        ),
        findsOneWidget,
      );
    });
  });

  group('Study-сессии · фактическая очередь (RM-01)', () {
    testWidgets('36. «Тест»: подготовлено вопросов ровно по счётчику', (
      WidgetTester tester,
    ) async {
      await _pumpStudyRoute(
        tester,
        location: '/decks/deck-1/test',
        cards: _mixedDeck(),
      );

      expect(find.byType(MultipleChoiceScreen), findsOneWidget);
      expect(
        find.text('1 / 5'),
        findsOneWidget,
        reason: 'в сессии пять карточек, а не семь',
      );
    });

    testWidgets('38. «Тест»: suspended не попадает в варианты ответа', (
      WidgetTester tester,
    ) async {
      await _pumpStudyRoute(
        tester,
        location: '/decks/deck-1/test',
        cards: _mixedDeck(),
      );

      final List<String> options = _optionTexts(tester);
      expect(options, hasLength(4));
      expect(
        options.any((String text) => text.contains('Гольджи')),
        isFalse,
        reason: 'ответ suspended-карточки не должен быть вариантом',
      );
      expect(options.any((String text) => text.contains('Ядро')), isFalse);
      expect(options.any((String text) => text.contains('Органоид')), isTrue);
      expect(find.text('Скрытый вопрос 0'), findsNothing);
      expect(find.text('Скрытый вопрос 1'), findsNothing);
    });

    testWidgets('36. «Ввод ответа»: подготовлено ровно по счётчику', (
      WidgetTester tester,
    ) async {
      await _pumpStudyRoute(
        tester,
        location: '/decks/deck-1/typing',
        cards: _mixedDeck(),
      );

      expect(find.byType(TypingScreen), findsOneWidget);
      expect(find.text('1 / 5'), findsOneWidget);
      expect(find.text('Вопрос 0'), findsOneWidget);
      expect(find.text('Скрытый вопрос 0'), findsNothing);
    });

    testWidgets(
      '37. только suspended-альтернатива — пустая сессия True/False',
      (WidgetTester tester) async {
        final List<Card> cards = <Card>[
          makeCard(
            id: 'card-0',
            deckId: 'deck-1',
            front: 'Вопрос 0',
            back: 'Митохондрия',
          ),
          makeCard(
            id: 'suspended-0',
            deckId: 'deck-1',
            front: 'Скрытый вопрос 0',
            back: 'Рибосома',
            suspended: true,
          ),
        ];
        await _pumpStudyRoute(
          tester,
          location: '/decks/deck-1/true-false',
          cards: cards,
        );
        final AppLocalizations l10n = l10nOf(tester);

        expect(find.byType(TrueFalseScreen), findsOneWidget);
        expect(
          find.text(l10n.trueFalseEmptyTitle),
          findsOneWidget,
          reason: 'вопрос без допустимой альтернативы не запускается',
        );
      },
    );

    testWidgets(
      '34. только suspended-альтернатива — режим в листе недоступен',
      (WidgetTester tester) async {
        final List<Card> cards = <Card>[
          makeCard(
            id: 'card-0',
            deckId: 'deck-1',
            front: 'Вопрос 0',
            back: 'Митохондрия',
          ),
          makeCard(
            id: 'suspended-0',
            deckId: 'deck-1',
            front: 'Скрытый вопрос 0',
            back: 'Рибосома',
            suspended: true,
          ),
        ];
        await _openModesSheet(tester, cards: cards);
        final AppLocalizations l10n = l10nOf(tester);

        expect(
          _tile(tester, 'true-false').enabled,
          isFalse,
          reason: 'единственная альтернатива — suspended',
        );
        expect(
          find.descendant(
            of: _tileFinder('true-false'),
            matching: find.textContaining(l10n.studyModeTrueFalseNotEnough),
          ),
          findsOneWidget,
        );
      },
    );
  });
}
