// REDESIGN-17 · Wave 3 · этап Test (CF-17) — RED-контракт целевого поведения.
//
// Проверяет не наличие виджетов, а поведение экрана «Тест»: вопрос прижат к
// шапке (нет пустоты 330–380 px), варианты идут одной колонкой, обратная связь
// одна (без дублей «Верно/Неверно» в строках), повторная отправка запрещена,
// переход/завершение/scoring сохранены, матрица размеров и масштабов живёт без
// переполнений, а карточка и нижний док не перекрываются.
//
// До реализации файл падает по утверждениям: используется старый
// `ReviewSessionAppBar`/`StudyProgressBar`/`StudyFooterAction`, вопрос
// вертикально центрирован, у `StudyFeedbackPanel` ещё нет ключа
// `test-feedback`, а в строках вариантов есть текстовые «Верно/Неверно».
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

List<Card> _cards({
  int count = 5,
  String frontPrefix = 'Вопрос',
  List<String>? backs,
}) {
  final List<String> answers = backs ?? _answers;
  return <Card>[
    for (int index = 0; index < count; index++)
      makeCard(
        id: 'card-$index',
        deckId: 'deck-1',
        front: '$frontPrefix $index?',
        back: answers[index],
        createdAt: DateTime.utc(2026, 12, 4),
      ),
  ];
}

List<Card> _definitionCards() => _cards(
  count: 6,
  frontPrefix: 'Понятие',
  backs: <String>[
    for (int index = 1; index <= 6; index++) 'Определение $index',
  ],
);

class _Harness {
  const _Harness({required this.reviews, required this.practice});

  final FakeReviewRepository reviews;
  final FakePracticeRepository practice;
}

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

Future<_Harness> _pumpTest(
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
      initialLocation: '/decks/deck-1/test',
    ),
  );
  await tester.pumpAndSettle();
  return _Harness(reviews: reviews, practice: practice);
}

Finder _option(int index) =>
    find.byKey(ValueKey<String>('study-option-$index'));

int _indexOfLabel(WidgetTester tester, String label) {
  for (int index = 0; index < 4; index++) {
    final Finder option = _option(index);
    if (find
        .descendant(of: option, matching: find.text(label))
        .evaluate()
        .isNotEmpty) {
      return index;
    }
  }
  fail('вариант «$label» не найден');
}

int _wrongIndex(WidgetTester tester, String correct) {
  for (int index = 0; index < 4; index++) {
    final Finder option = _option(index);
    if (find
        .descendant(of: option, matching: find.text(correct))
        .evaluate()
        .isEmpty) {
      return index;
    }
  }
  fail('неверный вариант не найден');
}

/// Правильный ответ текущей карточки (из того же `CardContentView`, что видит
/// пользователь).
String _currentAnswer(WidgetTester tester) {
  final CardContentView view = tester.widget<CardContentView>(
    find.byType(CardContentView),
  );
  return view.card.back;
}

Future<void> _choose(WidgetTester tester, int index) async {
  await tester.tap(_option(index));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 50));
  await tester.pumpAndSettle();
}

Color? _optionFill(WidgetTester tester, int index) {
  final Material material = tester.widget<Material>(
    find.descendant(of: _option(index), matching: find.byType(Material)).first,
  );
  return material.color;
}

Color? _feedbackFill(WidgetTester tester) {
  final Finder container = find.descendant(
    of: find.byKey(const ValueKey<String>('test-feedback')),
    matching: find.byType(Container),
  );
  final Container widget = tester.widget<Container>(container.first);
  final Decoration? decoration = widget.decoration;
  return decoration is BoxDecoration ? decoration.color : null;
}

ColorScheme _scheme(WidgetTester tester) =>
    Theme.of(tester.element(find.byType(Scaffold))).colorScheme;

Finder _feedback() => find.byKey(const ValueKey<String>('test-feedback'));

/// Число строк, реально занятых текстом [textFinder].
///
/// `RenderParagraph.getBoxesForSelection` публичен; линии различаются
/// координатой top (в отличие от количества боксов — по боксу на слово).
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

Finder _dock() => find.byKey(const ValueKey<String>('study-action-dock'));

Finder _scroll() => find.byKey(const ValueKey<String>('study-scene-scroll'));

void main() {
  setUpAll(loadTestFonts);

  group('CF-17 · Test: Study-каркас', () {
    testWidgets('использует Study-шапку и сцену, а не старый каркас', (
      WidgetTester tester,
    ) async {
      await _pumpTest(tester);

      expect(find.byType(ClassicStudyAppBar), findsOneWidget);
      expect(find.byType(ReviewSessionAppBar), findsNothing);
      expect(find.byType(StudyProgressBar), findsNothing);
      expect(find.byType(StudyFooterAction), findsNothing);
      expect(find.byKey(const ValueKey<String>('study-scene')), findsOneWidget);
      expect(
        find.byType(StudyQuestionCard),
        findsOneWidget,
        reason: 'общая карточка вопроса Study',
      );
      expect(_dock(), findsNothing, reason: 'до ответа действие не нужно');
    });

    testWidgets('вопрос прижат к шапке — нет пустоты 330–380 px', (
      WidgetTester tester,
    ) async {
      await _pumpTest(tester);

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
      expect(
        tester.getRect(_option(0)).top,
        greaterThanOrEqualTo(question.bottom + AppSpacing.sm - 0.5),
        reason: 'варианты следуют за вопросом',
      );
    });

    testWidgets('430 не даёт пустоты над вопросом на широком телефоне', (
      WidgetTester tester,
    ) async {
      await _pumpTest(tester, size: const Size(430, 932));
      final Rect header = tester.getRect(find.byType(ClassicStudyAppBar));
      final Rect question = tester.getRect(find.byType(StudyQuestionCard));
      expect(question.top - header.bottom, lessThanOrEqualTo(40));
    });

    testWidgets('вопрос и варианты — одна колонка; до выбора фидбека нет', (
      WidgetTester tester,
    ) async {
      await _pumpTest(tester);
      final AppLocalizations l10n = l10nOf(tester);

      final Rect question = tester.getRect(find.byType(StudyQuestionCard));
      final Rect firstOption = tester.getRect(_option(0));
      expect(question.width, closeTo(firstOption.width, 1));
      expect(question.center.dx, closeTo(firstOption.center.dx, 1));
      expect(
        find.byKey(const ValueKey<String>('test-choose-one')),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey<String>('test-feedback')), findsNothing);
      for (int index = 0; index < 4; index++) {
        expect(
          find.descendant(
            of: _option(index),
            matching: find.text(l10n.studyFeedbackCorrect),
          ),
          findsNothing,
          reason: 'до ответа в строке варианта нет вердикта',
        );
        expect(
          find.descendant(
            of: _option(index),
            matching: find.text(l10n.studyFeedbackIncorrect),
          ),
          findsNothing,
        );
      }
    });
  });

  group('CF-17 · Test: обратная связь', () {
    testWidgets('верный ответ: одна панель, без дублей в вариантах', (
      WidgetTester tester,
    ) async {
      final _Harness harness = await _pumpTest(tester);
      final AppLocalizations l10n = l10nOf(tester);
      final String answer = _currentAnswer(tester);
      await _choose(tester, _indexOfLabel(tester, answer));

      expect(_feedback(), findsOneWidget);
      expect(
        find.descendant(
          of: _feedback(),
          matching: find.text(l10n.studyFeedbackCorrect),
        ),
        findsOneWidget,
        reason: 'вердикт — в панели, одной строкой',
      );
      expect(
        _feedbackFill(tester),
        AppColors.feedbackCorrectBackground(_scheme(tester)),
      );
      expect(
        find.descendant(
          of: _feedback(),
          matching: find.byIcon(Icons.check_circle),
        ),
        findsOneWidget,
      );
      for (int index = 0; index < 4; index++) {
        expect(
          find.descendant(
            of: _option(index),
            matching: find.text(l10n.studyFeedbackCorrect),
          ),
          findsNothing,
          reason: 'подпись «Верно» в строке — дубль (ST-02)',
        );
      }
      expect(harness.reviews.ratings, <Rating>[Rating.good]);
      expect(_dock(), findsOneWidget);
      expect(
        find.descendant(
          of: _dock(),
          matching: find.byKey(const ValueKey<String>('test-next')),
        ),
        findsOneWidget,
        reason: '«Далее» — действие нижнего дока',
      );
      final Iterable<Semantics> semantics = tester.widgetList<Semantics>(
        find.descendant(of: _feedback(), matching: find.byType(Semantics)),
      );
      expect(
        semantics.any((Semantics item) => item.properties.liveRegion == true),
        isTrue,
        reason: 'панель результата объявляется скринридеру сразу',
      );
    });

    testWidgets('неверный ответ: «Неверно» и правильный ответ в панели', (
      WidgetTester tester,
    ) async {
      await _pumpTest(tester);
      final AppLocalizations l10n = l10nOf(tester);
      final String answer = _currentAnswer(tester);
      final int wrong = _wrongIndex(tester, answer);
      final int correct = _indexOfLabel(tester, answer);

      await _choose(tester, wrong);

      expect(_feedback(), findsOneWidget);
      expect(
        find.descendant(
          of: _feedback(),
          matching: find.text(l10n.studyFeedbackIncorrect),
        ),
        findsOneWidget,
      );
      expect(
        _feedbackFill(tester),
        AppColors.feedbackWrongBackground(_scheme(tester)),
      );
      expect(
        find.descendant(of: _feedback(), matching: find.byIcon(Icons.cancel)),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: _feedback(),
          matching: find.text(l10n.studyCorrectAnswerLabel),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(of: _feedback(), matching: find.text(answer)),
        findsOneWidget,
        reason: 'правильный ответ показан в панели',
      );
      expect(
        _optionFill(tester, correct),
        const Color(0xFFE8F5E9),
        reason: 'верный вариант остаётся зелёным',
      );
      expect(
        _optionFill(tester, wrong),
        const Color(0xFFFFEBEE),
        reason: 'выбранный неверный — красный',
      );
      expect(_dock(), findsOneWidget);
    });

    testWidgets('после выбора повторно отправить ответ нельзя', (
      WidgetTester tester,
    ) async {
      final _Harness harness = await _pumpTest(tester);
      final String answer = _currentAnswer(tester);
      await _choose(tester, _wrongIndex(tester, answer));
      expect(harness.reviews.ratings, hasLength(1));

      await tester.tap(_option(_indexOfLabel(tester, answer)));
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.digit1);
      await tester.pump();
      await tester.pumpAndSettle();

      expect(harness.reviews.ratings, hasLength(1), reason: 'вторая запись');
      expect(harness.reviews.modes, <String>['test']);
      expect(
        find.text('Вопрос 0?'),
        findsOneWidget,
        reason: 'экран остаётся на отвеченном вопросе до «Далее»',
      );
    });
  });

  group('CF-17 · Test: переходы и завершение', () {
    testWidgets('«Далее» ведёт к следующему вопросу, фидбек и док исчезают', (
      WidgetTester tester,
    ) async {
      final _Harness harness = await _pumpTest(tester, cards: _cards(count: 4));
      final String answer = _currentAnswer(tester);
      await _choose(tester, _indexOfLabel(tester, answer));
      expect(harness.reviews.ratings, hasLength(1));

      await tester.tap(find.byKey(const ValueKey<String>('test-next')));
      await tester.pumpAndSettle();

      expect(find.text('Вопрос 1?'), findsOneWidget);
      expect(find.text('Вопрос 0?'), findsNothing);
      expect(_feedback(), findsNothing);
      expect(_dock(), findsNothing, reason: 'до выбора действия в доке нет');
      expect(
        find.text('2 / 4'),
        findsOneWidget,
        reason: 'счётчик шапки — позиция вопроса',
      );
      expect(
        harness.reviews.ratings,
        hasLength(1),
        reason: 'переход не пишет новую оценку',
      );
    });

    testWidgets('завершение: итоги без шапки, без дока и со счётом', (
      WidgetTester tester,
    ) async {
      final _Harness harness = await _pumpTest(tester, cards: _cards(count: 4));
      for (int index = 0; index < 4; index++) {
        final String answer = _currentAnswer(tester);
        await _choose(tester, _indexOfLabel(tester, answer));
        await tester.tap(find.byKey(const ValueKey<String>('test-next')));
        await tester.pumpAndSettle();
      }

      final AppLocalizations l10n = l10nOf(tester);
      expect(find.text(l10n.testResultsTitle), findsOneWidget);
      expect(find.byType(ClassicStudyAppBar), findsNothing);
      expect(find.byKey(const ValueKey<String>('study-scene')), findsNothing);
      expect(find.byKey(const ValueKey<String>('test-next')), findsNothing);
      expect(
        find.byKey(const ValueKey<String>('study-results-done')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey<String>('study-repeat-mistakes')),
        findsNothing,
        reason: 'ошибок нет',
      );
      expect(find.text(l10n.studyResultsScore(4, 4)), findsOneWidget);
      expect(harness.reviews.ratings, everyElement(Rating.good));
      expect(harness.reviews.ratings, hasLength(4));
    });

    testWidgets('scoring сохранён: верно → Good, неверно → Again, mode=test', (
      WidgetTester tester,
    ) async {
      final _Harness harness = await _pumpTest(tester);
      final String answer = _currentAnswer(tester);
      await _choose(tester, _wrongIndex(tester, answer));

      expect(harness.reviews.ratings, <Rating>[Rating.again]);
      expect(harness.reviews.modes, <String>['test']);
      expect(harness.practice.ratings, isEmpty, reason: 'due-карточка — FSRS');
    });

    testWidgets('пустая очередь — пустое состояние, шапки нет', (
      WidgetTester tester,
    ) async {
      await _pumpTest(tester, cards: <Card>[]);
      final AppLocalizations l10n = l10nOf(tester);
      expect(find.text(l10n.testEmptyTitle), findsOneWidget);
      expect(find.byType(ClassicStudyAppBar), findsNothing);
    });
  });

  group('CF-17 · Test: адаптивность', () {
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
        await _pumpTest(tester, size: size, textScale: scale);
        expect(
          tester.takeException(),
          isNull,
          reason: 'отрисовка ${size.width}×${size.height} @ $scale',
        );
        final Rect header = tester.getRect(find.byType(ClassicStudyAppBar));
        final Rect question = tester.getRect(find.byType(StudyQuestionCard));
        expect(question.top - header.bottom, lessThanOrEqualTo(40));

        final String answer = _currentAnswer(tester);
        await _choose(tester, _wrongIndex(tester, answer));
        expect(tester.takeException(), isNull);

        expect(_feedback(), findsOneWidget);
        expect(_dock(), findsOneWidget);
        final Rect dock = tester.getRect(_dock());
        final Rect viewport = tester.getRect(_scroll());
        expect(
          viewport.bottom,
          lessThanOrEqualTo(dock.top + 1),
          reason: 'сцена заканчивается над доком, а не под ним',
        );
        expect(dock.bottom, lessThanOrEqualTo(size.height + 0.5));
        expect(dock.top, greaterThanOrEqualTo(header.bottom));

        await tester.ensureVisible(_feedback());
        await tester.pump();
        final Rect feedback = tester.getRect(_feedback());
        expect(
          feedback.top,
          greaterThanOrEqualTo(header.bottom - 1),
          reason: 'панель результата доступна прокруткой под шапкой',
        );
        expect(
          feedback.bottom,
          lessThanOrEqualTo(dock.top + 1),
          reason: 'панель результата не уходит под док',
        );
      });
    }

    testWidgets('800×600: FSRS-чип не вернулся, колонка по ширине Classic', (
      WidgetTester tester,
    ) async {
      await _pumpTest(tester, size: const Size(800, 600));
      expect(
        find.text(l10nOf(tester).reviewFsrsBadge),
        findsNothing,
        reason: 'Q3: технический чип FSRS в Study-шапке убран',
      );
      expect(
        tester.getSize(find.byType(StudyQuestionCard)).width,
        closeTo(768, 1),
        reason: '800 − 32 = колонка Classic',
      );
    });

    testWidgets('1280×800: колонка 880, варианты в той же колонке', (
      WidgetTester tester,
    ) async {
      await _pumpTest(tester, size: const Size(1280, 800));
      final double width = tester.getSize(find.byType(StudyQuestionCard)).width;
      expect(width, closeTo(880, 1), reason: 'колонка сцены Classic ≤ 880');
      expect(tester.getSize(_option(0)).width, closeTo(width, 1));
    });

    testWidgets('360×150 %: обычный вариант не рвётся на две строки', (
      WidgetTester tester,
    ) async {
      await _pumpTest(
        tester,
        cards: _definitionCards(),
        size: const Size(360, 800),
        textScale: 1.5,
      );
      final String answer = _currentAnswer(tester);
      await _choose(tester, _wrongIndex(tester, answer));
      expect(tester.takeException(), isNull);

      for (int index = 0; index < 4; index++) {
        final Finder label = find
            .descendant(
              of: _option(index),
              matching: find.textContaining('Определение'),
            )
            .first;
        final Text text = tester.widget<Text>(label);
        expect(text.maxLines, isNull, reason: 'вариант не обрезается');
        expect(text.overflow, isNull, reason: 'без ellipsis в варианте');
        expect(
          _lineCount(tester, label),
          1,
          reason: '«${text.data}» на 360×150 % в одну строку (ST-03)',
        );
      }
    });
  });
}
