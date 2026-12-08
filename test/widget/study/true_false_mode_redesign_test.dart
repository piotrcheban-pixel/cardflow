// REDESIGN-17 · Wave 3 · этап True/False (CF-17) — RED-контракт.
//
// Проверяется не факт существования виджетов, а поведение режима
// «Верно/Неверно»: переход на общую Study-шапку и сцену (без прежней пустоты
// над вопросом), адаптивное расположение двух кнопок по реальной доступной
// ширине и системному масштабу, различие нейтрального/выбранного/правильного/
// неправильного состояний, одна внятная обратная связь с «Неверно» вместо
// «Ошибка», сохранение механики (свайп, undo, scoring, mode), запрет повторной
// отправки, переход к следующему вопросу и завершение со счётом.
//
// До реализации файл падает по утверждениям: используется
// `ReviewSessionAppBar`/`StudyWorkspace`/`StudyProgressBar`, кнопки всегда в
// `Row`, выбранная кнопка исчезает после ответа, плашка `trueFalseWrong`
// содержит «Ошибка», а `StudyScene`/`ClassicStudyAppBar` не используются.
library;

import 'dart:ui' as ui;

import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' hide Card;

import 'package:tezo/domain/cards/card.dart';
import 'package:tezo/domain/scheduling/rating.dart';
import 'package:tezo/domain/study/true_false_question.dart';
import 'package:tezo/l10n/app_localizations.dart';
import 'package:tezo/ui/cards/content/card_content_view.dart';
import 'package:tezo/ui/review/classic/classic_study_app_bar.dart';
import 'package:tezo/ui/review/classic/classic_study_theme.dart';
import 'package:tezo/ui/review/review_chrome.dart';
import 'package:tezo/ui/review/study_frame/study_feedback_panel.dart';
import 'package:tezo/ui/review/study_frame/study_scene.dart';
import 'package:tezo/ui/study/study_session_chrome.dart';
import 'package:tezo/ui/theme/app_tokens.dart';

import '../../helpers/decks_fakes.dart';
import '../../helpers/pump_app.dart';
import '../../helpers/review_fakes.dart';
import '../../helpers/test_fonts.dart';

const List<String> _answers = <String>[
  'Митохондрия',
  'Рибосома',
  'Хлоропласт',
  'Лизосома',
  'Гольджи',
  'Ядро',
];

List<Card> _cards({int count = 6}) {
  return <Card>[
    for (int index = 0; index < count; index++)
      makeCard(
        id: 'card-$index',
        deckId: 'deck-1',
        front: 'Вопрос $index?',
        back: _answers[index],
        createdAt: DateTime.utc(2026, 12, 4),
      ),
  ];
}

class _Harness {
  const _Harness({
    required this.cards,
    required this.questions,
    required this.reviews,
    required this.practice,
  });

  final List<Card> cards;
  final Map<String, TrueFalseQuestion> questions;
  final FakeReviewRepository reviews;
  final FakePracticeRepository practice;
}

Finder _key(String value) => find.byKey(ValueKey<String>(value));

Finder _choice(bool value) => _key(value ? 'tf-true' : 'tf-false');

Finder _face(bool value) => _key(value ? 'tf-true-face' : 'tf-false-face');

Finder _dock() => _key('study-action-dock');

Finder _panel() => _key('tf-feedback-panel');

Finder _viewport() => _key('study-scene-scroll');

void _setView(
  WidgetTester tester, {
  required Size size,
  required double textScale,
}) {
  final double dpr = size.width >= 1000 ? 1 : 2;
  tester.view.physicalSize = size * dpr;
  tester.view.devicePixelRatio = dpr;
  tester.platformDispatcher.textScaleFactorTestValue = textScale;
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  addTearDown(tester.view.reset);
}

Future<_Harness> _pumpTrueFalse(
  WidgetTester tester, {
  List<Card>? cards,
  Size size = const Size(390, 844),
  double textScale = 1,
}) async {
  final List<Card> deck = cards ?? _cards();
  final FakeReviewRepository reviews = FakeReviewRepository();
  if (deck.isNotEmpty) reviews.previousCard = deck.first;
  final FakePracticeRepository practice = FakePracticeRepository();
  _setView(tester, size: size, textScale: textScale);
  await tester.pumpWidget(
    appWithRouter(
      overrides: decksOverrides(
        deckRepository: FakeDeckRepository(),
        cardRepository: FakeCardRepository(cards: deck),
        reviewRepository: reviews,
        practiceRepository: practice,
      ),
      routes: decksRoutes(),
      initialLocation: '/decks/deck-1/true-false',
    ),
  );
  await tester.pumpAndSettle();
  final Map<String, TrueFalseQuestion> questions = <String, TrueFalseQuestion>{
    for (final TrueFalseQuestion question in buildTrueFalseQuestions(
      cards: deck,
      seed: 'deck-1'.hashCode,
    ))
      question.card.id: question,
  };
  return _Harness(
    cards: deck,
    questions: questions,
    reviews: reviews,
    practice: practice,
  );
}

Card _currentCard(WidgetTester tester) =>
    tester.widget<CardContentView>(find.byType(CardContentView)).card;

TrueFalseQuestion _currentQuestion(WidgetTester tester, _Harness harness) =>
    harness.questions[_currentCard(tester).id]!;

bool _answeredChoice(
  WidgetTester tester,
  _Harness harness, {
  required bool correct,
}) {
  final TrueFalseQuestion question = _currentQuestion(tester, harness);
  return correct ? question.isTrue : !question.isTrue;
}

Future<void> _answer(
  WidgetTester tester,
  _Harness harness, {
  required bool correct,
}) async {
  final Finder button = _choice(
    _answeredChoice(tester, harness, correct: correct),
  );
  await tester.ensureVisible(button);
  await tester.pump();
  await tester.tap(button);
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 50));
  await tester.pumpAndSettle();
}

Future<void> _next(WidgetTester tester) async {
  await tester.tap(_key('tf-next'));
  await tester.pumpAndSettle();
}

int _lineCount(WidgetTester tester, Finder textFinder) {
  final RenderParagraph paragraph = tester.renderObject<RenderParagraph>(
    find.descendant(of: textFinder, matching: find.byType(RichText)).first,
  );
  final String text = paragraph.text.toPlainText();
  if (text.isEmpty) return 0;
  final List<ui.TextBox> boxes = paragraph.getBoxesForSelection(
    TextSelection(baseOffset: 0, extentOffset: text.length),
  );
  return boxes.map((ui.TextBox box) => box.top.roundToDouble()).toSet().length;
}

Color? _faceColor(WidgetTester tester, bool value) {
  final Material material = tester.widget<Material>(_face(value));
  return material.color;
}

BorderSide _faceBorder(WidgetTester tester, bool value) {
  final Material material = tester.widget<Material>(_face(value));
  final ShapeBorder shape = material.shape!;
  expect(shape, isA<RoundedRectangleBorder>());
  final RoundedRectangleBorder border = shape as RoundedRectangleBorder;
  return border.side;
}

bool _selected(WidgetTester tester, bool value) =>
    tester.getSemantics(_choice(value)).flagsCollection.isSelected ==
    ui.Tristate.isTrue;

bool _isRow(WidgetTester tester) {
  final Rect trueRect = tester.getRect(_choice(true));
  final Rect falseRect = tester.getRect(_choice(false));
  return (trueRect.top - falseRect.top).abs() < 1;
}

void main() {
  setUpAll(loadTestFonts);

  group('CF-17 · True/False: Study-каркас', () {
    testWidgets('использует общую Study-шапку и сцену, а не старый каркас', (
      WidgetTester tester,
    ) async {
      await _pumpTrueFalse(tester);

      expect(find.byType(ClassicStudyAppBar), findsOneWidget);
      expect(find.byType(ReviewSessionAppBar), findsNothing);
      expect(find.byType(StudyScene), findsOneWidget);
      expect(find.byType(StudyProgressBar), findsNothing);
      expect(find.byType(StudyWorkspace), findsNothing);
      expect(find.byType(StudyFooterAction), findsNothing);
      expect(_key('study-scene'), findsOneWidget);

      final StudyQuestionCard card = tester.widget<StudyQuestionCard>(
        find.byType(StudyQuestionCard),
      );
      expect(
        card.studyFrame,
        isTrue,
        reason: 'вопрос использует оформление общего каркаса Study',
      );
      final Scaffold scaffold = tester.widget<Scaffold>(
        find.byType(Scaffold).first,
      );
      expect(
        scaffold.backgroundColor,
        ClassicStudyTheme.canvas(tester.element(find.byType(Scaffold).first)),
        reason: 'тёплый canvas Study',
      );
    });

    testWidgets('вопрос прижат к шапке — нет пустоты 325 px', (
      WidgetTester tester,
    ) async {
      await _pumpTrueFalse(tester);

      final Rect header = tester.getRect(find.byType(ClassicStudyAppBar));
      final Rect question = tester.getRect(find.byType(StudyQuestionCard));
      final Rect statement = tester.getRect(_key('tf-statement'));
      expect(
        question.top - header.bottom,
        lessThanOrEqualTo(40),
        reason: 'верхняя привязка 12–20 px, а не вертикальное центрирование',
      );
      expect(
        question.top,
        lessThan(844 * 0.4),
        reason: 'вопрос в верхней трети экрана 390×844',
      );
      expect(
        statement.top,
        greaterThanOrEqualTo(question.bottom),
        reason: 'утверждение идёт сразу за вопросом',
      );
      expect(
        statement.top - question.bottom,
        lessThanOrEqualTo(32),
        reason: 'между вопросом и утверждением нет провала',
      );
    });

    testWidgets('шапка: заголовок, позиция и выход; до ответа undo нет', (
      WidgetTester tester,
    ) async {
      await _pumpTrueFalse(tester);
      final AppLocalizations l10n = l10nOf(tester);

      expect(find.text(l10n.trueFalseTitle), findsOneWidget);
      expect(_key('review-title'), findsOneWidget);
      expect(_key('review-close'), findsOneWidget);
      expect(
        _key('review-counter'),
        findsOneWidget,
        reason: 'счётчик позиции живёт в шапке, как у остальных Study-режимов',
      );
      expect(find.text(l10n.reviewCardCounterShort(1, 6)), findsOneWidget);
      expect(_key('review-undo'), findsNothing);
      expect(
        find.byKey(const ValueKey<String>('review-progress')),
        findsOneWidget,
      );
    });

    testWidgets(
      'вопрос, утверждение и кнопки — одна колонка; ключи tf-* живы',
      (WidgetTester tester) async {
        await _pumpTrueFalse(tester);
        final Card card = _currentCard(tester);
        final AppLocalizations l10n = l10nOf(tester);
        final Rect question = tester.getRect(find.byType(StudyQuestionCard));
        final Rect statement = tester.getRect(_key('tf-statement'));

        expect(
          statement.width,
          closeTo(question.width - AppSpacing.md * 2, 1),
          reason: 'утверждение в колонке вопроса, внутри отступов панели',
        );
        expect(statement.center.dx, closeTo(question.center.dx, 1));
        expect(_key('tf-question-${card.id}'), findsOneWidget);
        expect(_key('tf-statement'), findsOneWidget);
        expect(_choice(true), findsOneWidget);
        expect(_choice(false), findsOneWidget);
        expect(find.text(l10n.trueFalseTrueAction), findsOneWidget);
        expect(find.text(l10n.trueFalseFalseAction), findsOneWidget);
        expect(_key('tf-next'), findsNothing);
        expect(_panel(), findsNothing);
      },
    );
  });

  group('CF-17 · True/False: выбор ответа', () {
    testWidgets('390×100 %: две кнопки в ряду, подписи целиком', (
      WidgetTester tester,
    ) async {
      await _pumpTrueFalse(tester);
      final AppLocalizations l10n = l10nOf(tester);
      final Rect trueRect = tester.getRect(_choice(true));
      final Rect falseRect = tester.getRect(_choice(false));

      expect(
        trueRect.top,
        closeTo(falseRect.top, 0.5),
        reason: 'на 390/100 кнопки стоят в один ряд',
      );
      expect(trueRect.left, lessThan(falseRect.left));
      expect(trueRect.width, closeTo(falseRect.width, 1));
      expect(_lineCount(tester, find.text(l10n.trueFalseTrueAction)), 1);
      expect(_lineCount(tester, find.text(l10n.trueFalseFalseAction)), 1);
      for (final Finder label in <Finder>[
        find.text(l10n.trueFalseTrueAction),
        find.text(l10n.trueFalseFalseAction),
      ]) {
        final Text text = tester.widget<Text>(label);
        expect(text.maxLines, 1);
        expect(text.overflow, isNot(TextOverflow.ellipsis));
      }
      expect(tester.takeException(), isNull);
    });

    testWidgets('800×600 и 1280×800: кнопки в ряду, без обрезки', (
      WidgetTester tester,
    ) async {
      for (final Size size in <Size>[
        const Size(800, 600),
        const Size(1280, 800),
      ]) {
        await _pumpTrueFalse(tester, size: size);
        expect(
          _isRow(tester),
          isTrue,
          reason: '${size.width}×${size.height}: широкому окну — ряд',
        );
        expect(tester.takeException(), isNull);
      }
    });

    testWidgets(
      '360×130 % и 360×150 %: кнопки в колонке, подписи одной строкой',
      (WidgetTester tester) async {
        for (final double scale in <double>[1.3, 1.5]) {
          await _pumpTrueFalse(
            tester,
            size: const Size(360, 800),
            textScale: scale,
          );
          final AppLocalizations l10n = l10nOf(tester);
          final Rect trueRect = tester.getRect(_choice(true));
          final Rect falseRect = tester.getRect(_choice(false));

          expect(
            _isRow(tester),
            isFalse,
            reason: '360 @ $scale: кнопки в колонке, а не тесный ряд',
          );
          expect(
            trueRect.center.dx,
            closeTo(falseRect.center.dx, 1),
            reason: 'колонка: общая вертикальная ось',
          );
          expect(
            trueRect.bottom,
            lessThanOrEqualTo(falseRect.top + 1),
            reason: 'Верно сверху, Неверно снизу',
          );
          expect(
            trueRect.width,
            closeTo(tester.getSize(find.byType(StudyQuestionCard)).width, 1),
            reason: 'колонка: кнопки на всю ширину вопроса',
          );
          expect(_lineCount(tester, find.text(l10n.trueFalseTrueAction)), 1);
          expect(_lineCount(tester, find.text(l10n.trueFalseFalseAction)), 1);
          expect(
            tester.takeException(),
            isNull,
            reason: 'подписи не рвутся и не переполняют кнопку',
          );
        }
      },
    );

    testWidgets('нейтральные кнопки различимы, но не выглядят результатом', (
      WidgetTester tester,
    ) async {
      await _pumpTrueFalse(tester);
      final Color? trueColor = _faceColor(tester, true);
      final Color? falseColor = _faceColor(tester, false);
      final BuildContext context = tester.element(_choice(true));
      final ColorScheme scheme = Theme.of(context).colorScheme;

      expect(trueColor, isNotNull);
      expect(falseColor, isNotNull);
      expect(
        trueColor,
        ClassicStudyTheme.surface(context),
        reason: 'нейтральная кнопка — обычная поверхность',
      );
      expect(falseColor, ClassicStudyTheme.surface(context));
      expect(_selected(tester, true), isFalse);
      expect(_selected(tester, false), isFalse);
      expect(_faceBorder(tester, true).width, lessThan(2));
      expect(_faceBorder(tester, false).width, lessThan(2));
      expect(
        trueColor,
        isNot(AppColors.feedbackCorrectBackground(scheme)),
        reason: 'нейтральное состояние не выдаёт себя за правильный ответ',
      );
      expect(
        falseColor,
        isNot(AppColors.feedbackWrongBackground(scheme)),
        reason: 'нейтральное состояние не выдаёт себя за ошибку',
      );
    });

    testWidgets('правильный ответ: выбранная кнопка зелёная и selected', (
      WidgetTester tester,
    ) async {
      final _Harness harness = await _pumpTrueFalse(tester);
      final bool choice = _answeredChoice(tester, harness, correct: true);
      await _answer(tester, harness, correct: true);
      final BuildContext context = tester.element(_choice(choice));
      final ColorScheme scheme = Theme.of(context).colorScheme;

      expect(
        _faceColor(tester, choice),
        AppColors.feedbackCorrectBackground(scheme),
        reason: 'выбранная верная кнопка — зелёная',
      );
      expect(
        _faceBorder(tester, choice).color,
        AppColors.feedbackCorrectForeground(scheme),
      );
      expect(
        _faceBorder(tester, choice).width,
        greaterThanOrEqualTo(2),
        reason: 'выбранное состояние выделено рамкой',
      );
      expect(_selected(tester, choice), isTrue);
      expect(_selected(tester, !choice), isFalse);
      expect(_panel(), findsOneWidget);
      expect(
        tester.widget<StudyFeedbackPanel>(_panel()).tone,
        StudyFeedbackTone.correct,
      );
    });

    testWidgets(
      'неправильный ответ: выбранная кнопка красная, верная — зелёная',
      (WidgetTester tester) async {
        final _Harness harness = await _pumpTrueFalse(tester);
        final bool chosen = _answeredChoice(tester, harness, correct: false);
        await _answer(tester, harness, correct: false);
        final BuildContext context = tester.element(_choice(chosen));
        final ColorScheme scheme = Theme.of(context).colorScheme;

        expect(
          _faceColor(tester, chosen),
          AppColors.feedbackWrongBackground(scheme),
          reason: 'выбранная неверная кнопка — красная',
        );
        expect(
          _faceColor(tester, !chosen),
          AppColors.feedbackCorrectBackground(scheme),
          reason: 'верный вариант остаётся видимым и подсвечен зелёным',
        );
        expect(_selected(tester, chosen), isTrue);
        expect(_selected(tester, !chosen), isFalse);
        expect(tester.takeException(), isNull);
      },
    );
  });

  group('CF-17 · True/False: обратная связь', () {
    testWidgets('неверный ответ: «Неверно», пояснение и liveRegion', (
      WidgetTester tester,
    ) async {
      final _Harness harness = await _pumpTrueFalse(tester);
      final AppLocalizations l10n = l10nOf(tester);
      final Card card = _currentCard(tester);
      await _answer(tester, harness, correct: false);

      expect(_panel(), findsOneWidget);
      expect(
        tester.widget<StudyFeedbackPanel>(_panel()).tone,
        StudyFeedbackTone.wrong,
      );
      expect(
        find.descendant(of: _panel(), matching: find.text(l10n.trueFalseWrong)),
        findsOneWidget,
      );
      expect(
        l10n.trueFalseWrong,
        'Неверно',
        reason: 'пользовательское слово ошибки — «Неверно», не «Ошибка»',
      );
      expect(find.text('Ошибка'), findsNothing);
      expect(find.text(l10n.trueFalseExplanation(card.back)), findsOneWidget);
      expect(_key('tf-explanation'), findsOneWidget);
      final Iterable<Semantics> semantics = tester.widgetList<Semantics>(
        find.descendant(of: _panel(), matching: find.byType(Semantics)),
      );
      expect(
        semantics.any((Semantics item) => item.properties.liveRegion == true),
        isTrue,
        reason: 'результат объявляется скринридеру сразу',
      );
      expect(_dock(), findsOneWidget);
      expect(
        find.descendant(of: _dock(), matching: _key('tf-next')),
        findsOneWidget,
        reason: '«Далее» — действие нижнего дока',
      );
    });

    testWidgets('верный ответ: «Верно», без слова «Ошибка»', (
      WidgetTester tester,
    ) async {
      final _Harness harness = await _pumpTrueFalse(tester);
      final AppLocalizations l10n = l10nOf(tester);
      await _answer(tester, harness, correct: true);

      expect(_panel(), findsOneWidget);
      expect(
        tester.widget<StudyFeedbackPanel>(_panel()).tone,
        StudyFeedbackTone.correct,
      );
      expect(find.text(l10n.trueFalseCorrect), findsOneWidget);
      expect(find.text('Ошибка'), findsNothing);
      expect(_dock(), findsOneWidget);
      expect(_key('tf-next'), findsOneWidget);
    });

    testWidgets('«Неверно» на 360×150 — одна строка и полный текст', (
      WidgetTester tester,
    ) async {
      final _Harness harness = await _pumpTrueFalse(
        tester,
        size: const Size(360, 800),
        textScale: 1.5,
      );
      final AppLocalizations l10n = l10nOf(tester);
      await _answer(tester, harness, correct: false);
      await tester.ensureVisible(_panel());
      await tester.pump();

      final Finder title = find.descendant(
        of: _panel(),
        matching: find.text(l10n.trueFalseWrong),
      );
      expect(title, findsOneWidget);
      expect(_lineCount(tester, title), 1);
      expect(tester.widget<Text>(title).overflow, isNot(TextOverflow.ellipsis));
      expect(tester.takeException(), isNull);
    });

    testWidgets('после ответа повторная отправка не пишет вторую оценку', (
      WidgetTester tester,
    ) async {
      final _Harness harness = await _pumpTrueFalse(tester);
      await _answer(tester, harness, correct: false);
      expect(harness.reviews.ratings, hasLength(1));

      // Обе кнопки остаются на экране как результат, но уже не отправляют.
      expect(_choice(true), findsOneWidget);
      expect(_choice(false), findsOneWidget);
      await tester.tap(_choice(true), warnIfMissed: false);
      await tester.pump();
      await tester.tap(_choice(false), warnIfMissed: false);
      await tester.pump();
      await tester.pumpAndSettle();

      expect(
        harness.reviews.ratings,
        hasLength(1),
        reason: 'ответ отправляется ровно один раз',
      );
    });
  });

  group('CF-17 · True/False: переходы, scoring и завершение', () {
    testWidgets('«Далее» ведёт к следующему вопросу и сбрасывает ответ', (
      WidgetTester tester,
    ) async {
      final _Harness harness = await _pumpTrueFalse(
        tester,
        cards: _cards(count: 4),
      );
      final AppLocalizations l10n = l10nOf(tester);
      await _answer(tester, harness, correct: false);
      expect(harness.reviews.ratings, hasLength(1));

      await _next(tester);

      expect(find.text('Вопрос 0?'), findsNothing);
      expect(find.text('Вопрос 1?'), findsOneWidget);
      expect(_panel(), findsNothing);
      expect(_dock(), findsNothing);
      expect(find.text(l10n.trueFalseSwipeHint), findsOneWidget);
      expect(_selected(tester, true), isFalse);
      expect(_selected(tester, false), isFalse);
      expect(find.text(l10n.reviewCardCounterShort(2, 4)), findsOneWidget);
      expect(
        harness.reviews.ratings,
        hasLength(1),
        reason: 'переход не пишет новую оценку',
      );
    });

    testWidgets('scoring сохранён: верно → Good, неверно → Again, mode', (
      WidgetTester tester,
    ) async {
      final _Harness harness = await _pumpTrueFalse(
        tester,
        cards: _cards(count: 3),
      );
      await _answer(tester, harness, correct: true);
      await _next(tester);
      await _answer(tester, harness, correct: false);

      expect(harness.reviews.ratings, <Rating>[Rating.good, Rating.again]);
      expect(harness.reviews.modes, <String>['true_false', 'true_false']);
      expect(harness.practice.ratings, isEmpty);
    });

    testWidgets('undo возвращает вопрос к нейтральным кнопкам', (
      WidgetTester tester,
    ) async {
      final _Harness harness = await _pumpTrueFalse(tester);
      await _answer(tester, harness, correct: false);
      expect(_key('review-undo'), findsOneWidget);

      await tester.tap(_key('review-undo'));
      await tester.pumpAndSettle();

      expect(_panel(), findsNothing);
      expect(_dock(), findsNothing);
      expect(_selected(tester, true), isFalse);
      expect(_selected(tester, false), isFalse);
      if (harness.reviews.ratings.isNotEmpty) {
        expect(harness.reviews.ratings, hasLength(1));
      }
    });

    testWidgets('due-карточка в будущем пишется как тренировка, не FSRS', (
      WidgetTester tester,
    ) async {
      final DateTime futureDue = DateTime.now().toUtc().add(
        const Duration(days: 30),
      );
      final List<Card> deck = <Card>[
        for (int index = 0; index < _answers.length; index++)
          makeCard(
            id: 'card-$index',
            deckId: 'deck-1',
            front: 'Вопрос $index?',
            back: _answers[index],
            state: CardState.review,
            due: futureDue,
            createdAt: DateTime.utc(2026, 12, 4),
          ),
      ];
      final _Harness harness = await _pumpTrueFalse(tester, cards: deck);
      await _answer(tester, harness, correct: true);

      expect(harness.reviews.ratings, isEmpty, reason: 'FSRS не трогаем');
      expect(harness.practice.ratings, <Rating>[Rating.good]);
      expect(harness.practice.modes, <String>['true_false']);
    });

    testWidgets('завершение: итоги без шапки и сцены, счёт и оценки', (
      WidgetTester tester,
    ) async {
      final _Harness harness = await _pumpTrueFalse(
        tester,
        cards: _cards(count: 3),
      );
      for (int index = 0; index < 3; index++) {
        await _answer(tester, harness, correct: true);
        await _next(tester);
      }

      final AppLocalizations l10n = l10nOf(tester);
      expect(find.byType(StudyResultsView), findsOneWidget);
      expect(find.byType(ClassicStudyAppBar), findsNothing);
      expect(_key('study-scene'), findsNothing);
      expect(_dock(), findsNothing);
      expect(find.text(l10n.studyResultsScore(3, 3)), findsOneWidget);
      expect(_key('study-results-done'), findsOneWidget);
      expect(_key('study-repeat-mistakes'), findsNothing);
      expect(harness.reviews.ratings, everyElement(Rating.good));
      expect(harness.reviews.ratings, hasLength(3));
      expect(find.text('Ошибка'), findsNothing);
    });

    testWidgets('пустая очередь: пустое состояние без шапки и «Ошибки»', (
      WidgetTester tester,
    ) async {
      await _pumpTrueFalse(tester, cards: <Card>[]);
      final AppLocalizations l10n = l10nOf(tester);

      expect(find.text(l10n.trueFalseEmptyTitle), findsOneWidget);
      expect(find.byType(ClassicStudyAppBar), findsNothing);
      expect(find.text('Ошибка'), findsNothing);
    });
  });

  group('CF-17 · True/False: адаптивность', () {
    const List<(Size, double)> matrix = <(Size, double)>[
      (Size(360, 800), 1),
      (Size(360, 800), 1.3),
      (Size(360, 800), 1.5),
      (Size(390, 844), 1),
      (Size(390, 844), 1.3),
      (Size(390, 844), 1.5),
      (Size(430, 932), 1),
      (Size(430, 932), 1.3),
      (Size(430, 932), 1.5),
      (Size(800, 600), 1),
      (Size(1280, 800), 1),
    ];

    for (final (Size size, double scale) in matrix) {
      testWidgets('матрица $size @ $scale: без overflow, обе кнопки доступны', (
        WidgetTester tester,
      ) async {
        final _Harness harness = await _pumpTrueFalse(
          tester,
          size: size,
          textScale: scale,
        );
        expect(
          tester.takeException(),
          isNull,
          reason: 'отрисовка ${size.width}×${size.height} @ $scale',
        );
        expect(_choice(true).hitTestable(), findsOneWidget);
        expect(_choice(false).hitTestable(), findsOneWidget);
        final Rect trueRect = tester.getRect(_choice(true));
        final Rect falseRect = tester.getRect(_choice(false));
        final Rect viewport = tester.getRect(_viewport());
        expect(
          trueRect.bottom,
          lessThanOrEqualTo(viewport.bottom + 1),
          reason: 'верхняя кнопка в видимой области сцены',
        );
        expect(
          falseRect.bottom,
          lessThanOrEqualTo(viewport.bottom + 1),
          reason: 'нижняя кнопка в видимой области сцены',
        );

        await _answer(tester, harness, correct: false);
        expect(
          tester.takeException(),
          isNull,
          reason: 'ответ ${size.width}×${size.height} @ $scale',
        );
        expect(_panel(), findsOneWidget);
        expect(_dock(), findsOneWidget);

        final Rect dock = tester.getRect(_dock());
        final Rect sceneViewport = tester.getRect(_viewport());
        expect(
          sceneViewport.bottom,
          lessThanOrEqualTo(dock.top + 1),
          reason: 'сцена заканчивается над доком, а не под ним',
        );
        expect(dock.bottom, lessThanOrEqualTo(size.height + 0.5));

        await tester.ensureVisible(_panel());
        await tester.pump();
        final Rect panel = tester.getRect(_panel());
        expect(
          panel.top,
          greaterThanOrEqualTo(
            tester.getRect(find.byType(ClassicStudyAppBar)).bottom - 1,
          ),
          reason: 'обратная связь доступна под шапкой',
        );
        expect(
          panel.bottom,
          lessThanOrEqualTo(dock.top + 1),
          reason: 'обратная связь не уходит под док',
        );
        expect(
          find.descendant(of: _panel(), matching: find.text('Неверно')),
          findsOneWidget,
        );
        expect(find.text('Ошибка'), findsNothing);
      });
    }

    testWidgets('800×600: колонка Study Classic, ряд кнопок', (
      WidgetTester tester,
    ) async {
      await _pumpTrueFalse(tester, size: const Size(800, 600));
      expect(
        tester.getSize(find.byType(StudyQuestionCard)).width,
        closeTo(768, 1),
        reason: '800 − 32 = колонка сцены Classic',
      );
      expect(_isRow(tester), isTrue);
    });

    testWidgets('1280×800: колонка 880, ряд кнопок', (
      WidgetTester tester,
    ) async {
      await _pumpTrueFalse(tester, size: const Size(1280, 800));
      expect(
        tester.getSize(find.byType(StudyQuestionCard)).width,
        closeTo(880, 1),
        reason: 'колонка сцены Classic ≤ 880',
      );
      expect(_isRow(tester), isTrue);
    });

    testWidgets(
      '360×150: обе кнопки доступны, подписи читаются, фидбек не перекрыт',
      (WidgetTester tester) async {
        final _Harness harness = await _pumpTrueFalse(
          tester,
          size: const Size(360, 800),
          textScale: 1.5,
        );
        final AppLocalizations l10n = l10nOf(tester);

        for (final (Finder button, String labelText) in <(Finder, String)>[
          (_choice(true), l10n.trueFalseTrueAction),
          (_choice(false), l10n.trueFalseFalseAction),
        ]) {
          expect(button.hitTestable(), findsOneWidget);
          final Finder label = find.descendant(
            of: button,
            matching: find.text(labelText),
          );
          expect(label, findsOneWidget);
          expect(_lineCount(tester, label), 1);
        }

        await _answer(tester, harness, correct: false);
        await tester.ensureVisible(_panel());
        await tester.pump();
        expect(_panel(), findsOneWidget);
        final Rect panel = tester.getRect(_panel());
        final Rect dock = tester.getRect(_dock());
        expect(panel.bottom, lessThanOrEqualTo(dock.top + 1));
        expect(
          find.text(l10n.trueFalseExplanation(_currentCard(tester).back)),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
      },
    );
  });
}
