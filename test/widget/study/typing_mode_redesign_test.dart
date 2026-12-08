// REDESIGN-17 · Wave 3 · этап Typing (CF-17) — RED-контракт целевого поведения.
//
// Проверяет не наличие виджетов, а поведение экрана «Ввод ответа»: вопрос прижат
// к шапке (нет пустоты 330–380 px), поле ввода идёт сразу за вопросом с подписью
// «Ваш ответ», проверка даёт одну панель с двумя подписанными строками
// («Ваш ответ» / «Правильный ответ»), после отправки поле readOnly и не активно,
// повторная отправка запрещена, механика (exact/almost/wrong, «Показать ответ»,
// «Я был прав», undo, scoring, mode) сохранена, а матрица размеров и масштабов
// живёт без переполнений; поле, вопрос и обратная связь не уходят под док.
//
// До реализации файл падает по утверждениям: используется старый
// `ReviewSessionAppBar`/`StudyProgressBar`/`StudyFooterAction`, вопрос
// вертикально центрирован, поле отключается через `enabled: false`, сравнение
// «Ваш ответ»/«Правильный ответ» отсутствует, действия стоят inline, а не в
// `StudyActionDock`.
library;

import 'dart:ui' as ui;

import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' hide Card;

import 'package:tezo/domain/cards/card.dart';
import 'package:tezo/domain/scheduling/rating.dart';
import 'package:tezo/l10n/app_localizations.dart';
import 'package:tezo/ui/cards/content/card_content_view.dart';
import 'package:tezo/ui/review/classic/classic_study_app_bar.dart';
import 'package:tezo/ui/review/review_chrome.dart';
import 'package:tezo/ui/review/study_frame/study_feedback_panel.dart';
import 'package:tezo/ui/study/study_session_chrome.dart';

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
];

List<Card> _cards({int count = 5, List<String>? backs, List<String>? fronts}) {
  final List<String> answers = backs ?? _answers;
  return <Card>[
    for (int index = 0; index < count; index++)
      makeCard(
        id: 'card-$index',
        deckId: 'deck-1',
        front: fronts?[index] ?? 'Вопрос $index?',
        back: answers[index],
        createdAt: DateTime.utc(2026, 12, 4),
      ),
  ];
}

class _Harness {
  const _Harness({required this.reviews, required this.practice});

  final FakeReviewRepository reviews;
  final FakePracticeRepository practice;
}

Finder _key(String value) => find.byKey(ValueKey<String>(value));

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

Future<_Harness> _pumpTyping(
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
      initialLocation: '/decks/deck-1/typing',
    ),
  );
  await tester.pumpAndSettle();
  return _Harness(reviews: reviews, practice: practice);
}

/// Правильный ответ текущей карточки (из того же `CardContentView`, что видит
/// пользователь).
String _currentAnswer(WidgetTester tester) {
  final CardContentView view = tester.widget<CardContentView>(
    find.byType(CardContentView),
  );
  return view.card.back;
}

TextField _field(WidgetTester tester) =>
    tester.widget<TextField>(_key('typing-input'));

EditableText _editable(WidgetTester tester) =>
    tester.widget<EditableText>(find.byType(EditableText));

Future<void> _type(WidgetTester tester, String text) async {
  await tester.enterText(_key('typing-input'), text);
  await tester.pump();
}

Future<void> _submit(WidgetTester tester) async {
  await tester.tap(_key('typing-check'));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 50));
}

Future<void> _next(WidgetTester tester) async {
  await tester.tap(_key('typing-next'));
  await tester.pump();
  await tester.pumpAndSettle();
}

Finder _dock() => _key('study-action-dock');

Finder _panel() => find.byType(StudyFeedbackPanel);

StudyFeedbackTone _tone(WidgetTester tester) =>
    tester.widget<StudyFeedbackPanel>(_panel()).tone;

Finder _viewport() => _key('study-scene-scroll');

/// Число строк, реально занятых текстом [textFinder].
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

void main() {
  setUpAll(loadTestFonts);

  group('CF-17 · Typing: Study-каркас', () {
    testWidgets('использует Study-шапку и сцену, а не старый каркас', (
      WidgetTester tester,
    ) async {
      await _pumpTyping(tester);

      expect(find.byType(ClassicStudyAppBar), findsOneWidget);
      expect(find.byType(ReviewSessionAppBar), findsNothing);
      expect(find.byType(StudyProgressBar), findsNothing);
      expect(find.byType(StudyFooterAction), findsNothing);
      expect(find.byType(StudyWorkspace), findsNothing);
      expect(_key('study-scene'), findsOneWidget);
      expect(
        find.byType(StudyQuestionCard),
        findsOneWidget,
        reason: 'общая карточка вопроса Study',
      );
      expect(
        _dock(),
        findsOneWidget,
        reason: 'действия режима живут в нижнем доке Study',
      );
    });

    testWidgets('вопрос прижат к шапке — нет пустоты 330–380 px', (
      WidgetTester tester,
    ) async {
      await _pumpTyping(tester);

      final Rect header = tester.getRect(find.byType(ClassicStudyAppBar));
      final Rect question = tester.getRect(find.byType(StudyQuestionCard));
      expect(
        question.top - header.bottom,
        lessThanOrEqualTo(40),
        reason: 'верхняя привязка 12–20 px, а не вертикальное центрирование',
      );
      expect(
        question.top,
        lessThan(844 * 0.4),
        reason: 'вопрос в верхней трети 390×844',
      );
    });

    testWidgets('поле ввода идёт сразу за вопросом и подписано «Ваш ответ»', (
      WidgetTester tester,
    ) async {
      await _pumpTyping(tester);
      final AppLocalizations l10n = l10nOf(tester);

      final Rect question = tester.getRect(find.byType(StudyQuestionCard));
      final Rect field = tester.getRect(_key('typing-input'));
      expect(
        field.top - question.bottom,
        inInclusiveRange(8, 40),
        reason: '16 px между вопросом и полем, а не разрыв',
      );
      expect(
        field.width,
        closeTo(question.width, 1),
        reason: 'вопрос и поле — одна колонка',
      );
      expect(
        _field(tester).decoration?.labelText,
        l10n.typingYourAnswer,
        reason: 'поле подписано «Ваш ответ», а не только плейсхолдером',
      );
      expect(
        _field(tester).decoration?.hintText,
        l10n.typingInputLabel,
        reason: 'подсказка ввода сохранена',
      );
      expect(
        _dock().evaluate().isEmpty,
        isFalse,
        reason: 'до ответа док уже есть: «Проверить»/«Показать ответ»',
      );
      expect(
        find.descendant(of: _dock(), matching: _key('typing-check')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: _dock(), matching: _key('typing-show-answer')),
        findsOneWidget,
      );
      expect(_panel(), findsNothing, reason: 'до ответа обратной связи нет');
    });

    testWidgets('шапка показывает позицию и не возвращает FSRS-чип', (
      WidgetTester tester,
    ) async {
      await _pumpTyping(tester, size: const Size(800, 600));
      final AppLocalizations l10n = l10nOf(tester);

      expect(find.text('1 / 5'), findsOneWidget);
      expect(find.text(l10n.reviewFsrsBadge), findsNothing);
      expect(_key('review-title'), findsOneWidget);
      expect(_key('review-close'), findsOneWidget);
    });
  });

  group('CF-17 · Typing: ввод и проверка', () {
    testWidgets('верный ответ: зелёная панель «Верно» и Good', (
      WidgetTester tester,
    ) async {
      final _Harness harness = await _pumpTyping(tester);
      final AppLocalizations l10n = l10nOf(tester);

      await _type(tester, _currentAnswer(tester));
      await _submit(tester);

      expect(_panel(), findsOneWidget);
      expect(_tone(tester), StudyFeedbackTone.correct);
      expect(find.text(l10n.typingCorrect), findsOneWidget);
      expect(harness.reviews.ratings, <Rating>[Rating.good]);
      expect(harness.reviews.modes, <String>['typing']);
      expect(_key('typing-next'), findsOneWidget);
      expect(
        find.descendant(of: _dock(), matching: _key('typing-next')),
        findsOneWidget,
        reason: '«Далее» — главное действие дока',
      );
      expect(_key('typing-check'), findsNothing);
      expect(_key('typing-expected'), findsNothing, reason: 'ответ совпал');
    });

    testWidgets('неверный ответ: две подписанные строки сравнения', (
      WidgetTester tester,
    ) async {
      final _Harness harness = await _pumpTyping(tester);
      final AppLocalizations l10n = l10nOf(tester);
      final String answer = _currentAnswer(tester);

      await _type(tester, 'Блк');
      await _submit(tester);

      expect(_tone(tester), StudyFeedbackTone.wrong);
      expect(find.text(l10n.typingWrong), findsOneWidget);
      expect(harness.reviews.ratings, <Rating>[Rating.again]);

      // «Ваш ответ» и «Правильный ответ» — разные подписанные блоки, а не одна
      // строка «определневерниео» (TY-02).
      expect(_key('typing-your-answer-label'), findsOneWidget);
      expect(_key('typing-expected-label'), findsOneWidget);
      expect(_key('typing-your-answer'), findsOneWidget);
      expect(_key('typing-expected'), findsOneWidget);
      expect(
        plainTextUnder(tester, _key('typing-your-answer-label')),
        l10n.typingYourAnswer,
      );
      expect(
        plainTextUnder(tester, _key('typing-expected-label')),
        l10n.studyCorrectAnswerLabel,
      );
      expect(
        tester.getRect(_key('typing-your-answer')).bottom,
        lessThanOrEqualTo(tester.getRect(_key('typing-expected-label')).top),
        reason: 'ваш ответ выше подписи «Правильный ответ»',
      );
      expect(
        plainTextUnder(tester, _key('typing-expected')),
        contains(answer),
        reason: 'правильный ответ виден целиком',
      );
      expect(
        _key('typing-diff'),
        findsOneWidget,
        reason: 'подсветка лишнего — на строке пользователя',
      );
      expect(
        find.descendant(
          of: _key('typing-your-answer'),
          matching: _key('typing-diff'),
        ),
        findsOneWidget,
        reason: 'diff живёт внутри строки «Ваш ответ»',
      );
      expect(
        plainTextUnder(tester, _key('typing-diff')),
        'блк',
        reason: 'в diff только нормализованный ввод, без правильного ответа',
      );
    });

    testWidgets('«Почти!» — жёлтый тон, Hard и «Я был прав» в доке', (
      WidgetTester tester,
    ) async {
      final _Harness harness = await _pumpTyping(tester);

      await _type(tester, 'Митохондрий');
      await _submit(tester);

      expect(_tone(tester), StudyFeedbackTone.almost);
      expect(find.text(l10nOf(tester).typingAlmost), findsOneWidget);
      expect(harness.reviews.ratings, <Rating>[Rating.hard]);
      expect(
        find.descendant(of: _dock(), matching: _key('typing-i-was-right')),
        findsOneWidget,
      );
    });

    testWidgets(
      'после проверки поле readOnly, не в фокусе и с обычным цветом',
      (WidgetTester tester) async {
        await _pumpTyping(tester);
        expect(_field(tester).readOnly, isFalse, reason: 'до ответа — ввод');
        expect(_editable(tester).readOnly, isFalse);

        await _type(tester, 'Блк');
        await _submit(tester);

        final TextField field = _field(tester);
        expect(
          field.readOnly,
          isTrue,
          reason: 'TY-03: readOnly, не enabled:false',
        );
        expect(
          field.enabled,
          isNot(false),
          reason: 'выключенное поле красит текст в цвет подсказки',
        );
        expect(
          field.controller?.text,
          'Блк',
          reason: 'введённый текст остаётся видимым после проверки',
        );
        expect(_editable(tester).readOnly, isTrue);
        expect(
          _editable(tester).focusNode.hasFocus,
          isFalse,
          reason: 'клавиатура закрыта, курсор не мигает',
        );
        final TextStyle? style = field.style;
        expect(
          style?.color,
          isNot(Theme.of(tester.element(_key('typing-input'))).hintColor),
          reason: 'текст не выглядит как placeholder',
        );
      },
    );

    testWidgets('повторно отправить уже проверенный ответ нельзя', (
      WidgetTester tester,
    ) async {
      final _Harness harness = await _pumpTyping(tester);
      await _type(tester, 'Блк');
      await _submit(tester);
      expect(harness.reviews.ratings, hasLength(1));

      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();
      await tester.pumpAndSettle();

      expect(
        harness.reviews.ratings,
        hasLength(1),
        reason: 'повторная отправка не пишет вторую оценку',
      );
      expect(
        find.text('Вопрос 1?'),
        findsOneWidget,
        reason: 'Enter после проверки ведёт к следующему вопросу',
      );
      expect(_panel(), findsNothing);
      expect(
        find.descendant(of: _dock(), matching: _key('typing-check')),
        findsOneWidget,
      );
    });

    testWidgets('«Показать ответ» = сдался: Again и «Ответ не введён»', (
      WidgetTester tester,
    ) async {
      final _Harness harness = await _pumpTyping(tester);
      final AppLocalizations l10n = l10nOf(tester);

      await tester.tap(_key('typing-show-answer'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      expect(harness.reviews.ratings, <Rating>[Rating.again]);
      expect(_tone(tester), StudyFeedbackTone.wrong);
      expect(_key('typing-i-was-right'), findsNothing, reason: 'сдался');
      expect(_key('typing-next'), findsOneWidget);
      expect(
        plainTextUnder(tester, _key('typing-your-answer')),
        l10n.typingAnswerNotGiven,
        reason: 'сдача не выдаёт ввод за ответ',
      );
      expect(
        plainTextUnder(tester, _key('typing-expected')),
        contains(_currentAnswer(tester)),
      );
    });

    testWidgets('«Я был прав» меняет Again на Good и снимает сравнение', (
      WidgetTester tester,
    ) async {
      final _Harness harness = await _pumpTyping(tester);
      await _type(tester, 'Блк');
      await _submit(tester);

      await tester.tap(_key('typing-i-was-right'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      expect(harness.reviews.undone, hasLength(1));
      expect(harness.reviews.ratings, <Rating>[Rating.again, Rating.good]);
      expect(_tone(tester), StudyFeedbackTone.correct);
      expect(find.text(l10nOf(tester).typingCorrect), findsOneWidget);
      expect(_key('typing-i-was-right'), findsNothing);
      expect(_key('typing-expected'), findsNothing, reason: 'ответ зачтён');
    });

    testWidgets('пустой ввод и пробелы не отправляются', (
      WidgetTester tester,
    ) async {
      final _Harness harness = await _pumpTyping(tester);

      await tester.tap(_key('typing-check'));
      await tester.pump();
      await _type(tester, '    ');
      await tester.tap(_key('typing-check'));
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();

      expect(harness.reviews.ratings, isEmpty);
      expect(_panel(), findsNothing);
      expect(_key('typing-check'), findsOneWidget, reason: 'поле активно');
      expect(
        _field(tester).readOnly,
        isFalse,
        reason: 'пустая отправка не завершает ввод',
      );
    });

    testWidgets('Enter до проверки отправляет ответ', (
      WidgetTester tester,
    ) async {
      final _Harness harness = await _pumpTyping(tester);

      await _type(tester, _currentAnswer(tester));
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      expect(harness.reviews.ratings, <Rating>[Rating.good]);
      expect(_panel(), findsOneWidget);
    });

    testWidgets('фокус: автоввод до ответа, клавиатура после', (
      WidgetTester tester,
    ) async {
      await _pumpTyping(tester);
      expect(
        _editable(tester).focusNode.hasFocus,
        isTrue,
        reason: 'автофокус поля ввода',
      );

      await _type(tester, 'Блк');
      await _submit(tester);

      expect(
        _editable(tester).focusNode.hasFocus,
        isFalse,
        reason: 'после проверки поле не активно',
      );
    });
  });

  group('CF-17 · Typing: длинные ответы и специальные символы', () {
    testWidgets('длинный ответ не обрезается: поле хранит текст, сравнение '
        'переносит', (WidgetTester tester) async {
      final String longAnswer =
          'Сверхнизкотемпературная сверхпроводимость материалов';
      await _pumpTyping(
        tester,
        cards: _cards(backs: <String>[longAnswer, ..._answers.skip(1)]),
      );

      await _type(tester, longAnswer);
      expect(_field(tester).controller?.text, longAnswer);
      await _submit(tester);

      expect(_tone(tester), StudyFeedbackTone.correct);
      expect(tester.takeException(), isNull);
    });

    testWidgets('длинный неверный ввод: обе строки без ellipsis', (
      WidgetTester tester,
    ) async {
      final String longAnswer =
          'Сверхнизкотемпературная сверхпроводимость материалов';
      await _pumpTyping(
        tester,
        cards: _cards(backs: <String>[longAnswer, ..._answers.skip(1)]),
      );
      const String longInput = 'Сверхнизкотемпературная сверхпроводимость';
      await _type(tester, longInput);
      await _submit(tester);
      expect(tester.takeException(), isNull);

      final Finder userAnswer = _key('typing-your-answer');
      final Finder expected = _key('typing-expected');
      expect(userAnswer, findsOneWidget);
      expect(expected, findsOneWidget);
      expect(
        plainTextUnder(tester, userAnswer),
        longInput.toLowerCase(),
        reason: 'введённый текст виден целиком',
      );
      expect(plainTextUnder(tester, expected), contains(longAnswer));
      for (final Finder line in <Finder>[userAnswer, expected]) {
        expect(
          find.descendant(of: line, matching: find.textContaining('…')),
          findsNothing,
          reason: 'сравнение не сокращает ответ',
        );
      }
    });

    testWidgets('специальные символы не ломают проверку и показываются', (
      WidgetTester tester,
    ) async {
      const String answer = 'Код #A & §B';
      final _Harness harness = await _pumpTyping(
        tester,
        cards: _cards(backs: <String>[answer, ..._answers.skip(1)]),
      );

      await _type(tester, answer);
      await _submit(tester);

      expect(tester.takeException(), isNull);
      expect(harness.reviews.ratings, <Rating>[Rating.good]);
      expect(_tone(tester), StudyFeedbackTone.correct);
    });
  });

  group('CF-17 · Typing: переходы и завершение', () {
    testWidgets('«Далее» ведёт к следующему вопросу: поле снова активно', (
      WidgetTester tester,
    ) async {
      final _Harness harness = await _pumpTyping(
        tester,
        cards: _cards(count: 4),
      );
      await _type(tester, 'Блк');
      await _submit(tester);
      expect(harness.reviews.ratings, hasLength(1));

      await _next(tester);

      expect(find.text('Вопрос 1?'), findsOneWidget);
      expect(find.text('Вопрос 0?'), findsNothing);
      expect(_panel(), findsNothing);
      expect(
        _field(tester).readOnly,
        isFalse,
        reason: 'новый вопрос — снова ввод',
      );
      expect(
        _field(tester).controller?.text,
        isEmpty,
        reason: 'поле очищено для нового ответа',
      );
      expect(
        find.descendant(of: _dock(), matching: _key('typing-check')),
        findsOneWidget,
      );
      expect(find.text('2 / 4'), findsOneWidget);
      expect(
        harness.reviews.ratings,
        hasLength(1),
        reason: 'переход не пишет новую оценку',
      );
    });

    testWidgets('завершение: итоги без шапки, без дока и со счётом', (
      WidgetTester tester,
    ) async {
      await _pumpTyping(tester, cards: _cards(count: 3));
      for (int index = 0; index < 3; index++) {
        await _type(tester, _currentAnswer(tester));
        await _submit(tester);
        await _next(tester);
      }

      final AppLocalizations l10n = l10nOf(tester);
      expect(find.byType(StudyResultsView), findsOneWidget);
      expect(find.byType(ClassicStudyAppBar), findsNothing);
      expect(_key('study-scene'), findsNothing);
      expect(_dock(), findsNothing);
      expect(find.text(l10n.studyResultsScore(3, 3)), findsOneWidget);
      expect(_key('study-results-done'), findsOneWidget);
      expect(_key('study-repeat-mistakes'), findsNothing, reason: 'ошибок нет');
    });

    testWidgets(
      'scoring сохранён: exact → Good, almost → Hard, wrong → Again',
      (WidgetTester tester) async {
        final _Harness harness = await _pumpTyping(
          tester,
          cards: _cards(count: 3),
        );

        await _type(tester, _currentAnswer(tester));
        await _submit(tester);
        await _next(tester);

        await _type(tester, 'Рибосом');
        await _submit(tester);
        await _next(tester);

        await _type(tester, 'Блк');
        await _submit(tester);

        expect(harness.reviews.ratings, <Rating>[
          Rating.good,
          Rating.hard,
          Rating.again,
        ]);
        expect(harness.reviews.modes, <String>['typing', 'typing', 'typing']);
        expect(
          harness.practice.ratings,
          isEmpty,
          reason: 'due-карточка — FSRS',
        );
      },
    );

    testWidgets('карточка с due в будущем пишется как тренировка', (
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
      final _Harness harness = await _pumpTyping(tester, cards: deck);

      await _type(tester, _currentAnswer(tester));
      await _submit(tester);

      expect(harness.reviews.ratings, isEmpty, reason: 'FSRS не трогаем');
      expect(harness.practice.ratings, <Rating>[Rating.good]);
      expect(harness.practice.modes, <String>['typing']);
    });

    testWidgets('undo возвращает вопрос к вводу', (WidgetTester tester) async {
      await _pumpTyping(tester);
      await _type(tester, 'Блк');
      await _submit(tester);
      expect(_key('review-undo'), findsOneWidget);

      await tester.tap(_key('review-undo'));
      await tester.pump();
      await tester.pumpAndSettle();

      expect(_panel(), findsNothing);
      expect(_field(tester).readOnly, isFalse);
      expect(_field(tester).controller?.text, isEmpty);
      expect(find.text('1 / 5'), findsOneWidget);
    });

    testWidgets('пустая очередь — пустое состояние, шапки нет', (
      WidgetTester tester,
    ) async {
      await _pumpTyping(tester, cards: <Card>[]);
      final AppLocalizations l10n = l10nOf(tester);
      expect(find.text(l10n.typingEmptyTitle), findsOneWidget);
      expect(find.byType(ClassicStudyAppBar), findsNothing);
      expect(_key('typing-input'), findsNothing);
    });
  });

  group('CF-17 · Typing: адаптивность', () {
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
      testWidgets('матрица $size @ $scale: без overflow, док не перекрывает', (
        WidgetTester tester,
      ) async {
        await _pumpTyping(tester, size: size, textScale: scale);
        expect(
          tester.takeException(),
          isNull,
          reason: 'отрисовка ${size.width}×${size.height} @ $scale',
        );
        final Rect header = tester.getRect(find.byType(ClassicStudyAppBar));
        final Rect question = tester.getRect(find.byType(StudyQuestionCard));
        expect(question.top - header.bottom, lessThanOrEqualTo(40));

        await _type(tester, 'Блк');
        await _submit(tester);
        expect(tester.takeException(), isNull);

        expect(_panel(), findsOneWidget);
        expect(_dock(), findsOneWidget);
        final Rect dock = tester.getRect(_dock());
        final Rect viewport = tester.getRect(_viewport());
        expect(
          viewport.bottom,
          lessThanOrEqualTo(dock.top + 1),
          reason: 'сцена заканчивается над доком, а не под ним',
        );
        expect(dock.bottom, lessThanOrEqualTo(size.height + 0.5));
        expect(dock.top, greaterThanOrEqualTo(header.bottom));

        // Поле ввода не уходит под док и не теряет содержимое.
        await tester.ensureVisible(_key('typing-input'));
        await tester.pump();
        final Rect field = tester.getRect(_key('typing-input'));
        expect(field.top, greaterThanOrEqualTo(header.bottom - 1));
        expect(field.bottom, lessThanOrEqualTo(dock.top + 1));

        // Панель результата приводится прокруткой в видимую зону над доком.
        await tester.ensureVisible(_panel());
        await tester.pump();
        final Rect panel = tester.getRect(_panel());
        expect(panel.top, greaterThanOrEqualTo(header.bottom - 1));
        expect(
          panel.bottom,
          lessThanOrEqualTo(dock.top + 1),
          reason: 'обратная связь не уходит под док',
        );
      });
    }

    testWidgets('800×600: колонка по ширине Classic, док в ряду', (
      WidgetTester tester,
    ) async {
      await _pumpTyping(tester, size: const Size(800, 600));
      expect(
        tester.getSize(find.byType(StudyQuestionCard)).width,
        closeTo(768, 1),
        reason: '800 − 32 = колонка Classic',
      );
      expect(tester.getSize(_key('typing-input')).width, closeTo(768, 1));
      final Rect check = tester.getRect(_key('typing-check'));
      final Rect show = tester.getRect(_key('typing-show-answer'));
      expect(
        check.top,
        closeTo(show.top, 1),
        reason: '800×600: два действия в одном ряду',
      );
    });

    testWidgets('1280×800: колонка 880, поле в той же колонке', (
      WidgetTester tester,
    ) async {
      await _pumpTyping(tester, size: const Size(1280, 800));
      final double width = tester.getSize(find.byType(StudyQuestionCard)).width;
      expect(width, closeTo(880, 1), reason: 'колонка сцены Classic ≤ 880');
      expect(tester.getSize(_key('typing-input')).width, closeTo(width, 1));
    });

    testWidgets('360×150 %: подписи сравнения одной строкой, док в колонке', (
      WidgetTester tester,
    ) async {
      await _pumpTyping(tester, size: const Size(360, 800), textScale: 1.5);
      await _type(tester, 'Блк');
      await _submit(tester);
      expect(tester.takeException(), isNull);

      expect(_lineCount(tester, _key('typing-your-answer-label')), 1);
      expect(_lineCount(tester, _key('typing-expected-label')), 1);
      final Rect next = tester.getRect(_key('typing-next'));
      final Rect iWasRight = tester.getRect(_key('typing-i-was-right'));
      expect(
        next.center.dx,
        closeTo(iWasRight.center.dx, 1),
        reason: '150 %: действия дока в колонке',
      );
      expect(
        next.bottom,
        lessThanOrEqualTo(iWasRight.top + 1),
        reason: 'главное действие выше дополнительного в колонке',
      );
    });

    testWidgets('360×150 %: вопрос, поле и обратная связь не теряют текст', (
      WidgetTester tester,
    ) async {
      await _pumpTyping(tester, size: const Size(360, 800), textScale: 1.5);
      expect(
        find.text('Вопрос 0?'),
        findsOneWidget,
        reason: 'вопрос виден целиком',
      );
      await _type(tester, 'Блк');
      await _submit(tester);

      await tester.ensureVisible(_key('typing-input'));
      await tester.pump();
      final Rect field = tester.getRect(_key('typing-input'));
      final Rect dock = tester.getRect(_dock());
      expect(
        field.bottom,
        lessThanOrEqualTo(dock.top + 1),
        reason: 'поле не перекрывает док',
      );
      expect(
        _field(tester).controller?.text,
        'Блк',
        reason: 'содержимое поля не потеряно',
      );
    });

    testWidgets('клавиатура (viewInsets) не перекрывает поле и док', (
      WidgetTester tester,
    ) async {
      await _pumpTyping(tester);
      tester.view.viewInsets = const FakeViewPadding(bottom: 600);
      addTearDown(tester.view.resetViewInsets);
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      final Rect field = tester.getRect(_key('typing-input'));
      final Rect dock = tester.getRect(_dock());
      expect(
        field.bottom,
        lessThanOrEqualTo(dock.top + 1),
        reason: 'поле выше дока при открытой клавиатуре',
      );
      expect(
        dock.bottom,
        lessThanOrEqualTo(844 - 300 + 0.5),
        reason: 'док над клавиатурой, а не под ней',
      );
      expect(
        _editable(tester).focusNode.hasFocus,
        isTrue,
        reason: 'фокус остаётся в поле',
      );
    });
  });
}
