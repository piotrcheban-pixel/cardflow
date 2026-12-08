// TG-10 / TG-11 (Study-часть, RM-16): адаптивность экранов «Тест», «Ввод
// ответа» и «Верно/Неверно» на 320×720 и 1536×1152.
//
// Пробелы из `TEST_COVERAGE_REVIEW.md` / batching-аудита:
//  * TG-11 — 320×720 для Study-вопросов покрыт только сценарием широкой
//    формулы (`study_mode_latex_test`); общего каркаса и действий нет;
//  * TG-10 — 1536×1152 не покрыт ни одним тестом Study-экранов.
// CG-06 (`StudyScene`) ограничивает колонку 880 px, поэтому широкое окно
// проверяется не только на overflow, но и на то, что действия и варианты
// остаются в этой колонке, а не растягиваются на 1536.
//
// Проверяется наблюдаемое поведение: кадр без RenderFlex/overflow, действие
// целиком в окне и реально получает нажатие, ответ записывается через
// production-контроллер (fake-репозитории с реальным Scheduler).
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' hide Card;

import 'package:tezo/domain/cards/card.dart';
import 'package:tezo/domain/scheduling/rating.dart';
import 'package:tezo/ui/review/study_frame/study_frame_metrics.dart';

import '../../helpers/adaptive_harness.dart';
import '../../helpers/decks_fakes.dart';
import '../../helpers/pump_app.dart';
import '../../helpers/review_fakes.dart';
import '../../helpers/test_fonts.dart';

void main() {
  setUpAll(loadTestFonts);

  final DateTime now = DateTime.utc(2026, 11, 16, 12);
  final List<String> answers = <String>[
    'Митохондрия',
    'Рибосома',
    'Хлоропласт',
    'Лизосома',
    'Гольджи',
  ];

  List<Card> deck() => <Card>[
    for (var index = 0; index < answers.length; index++)
      makeCard(
        id: 'card-$index',
        deckId: 'deck-1',
        front: 'Вопрос $index?',
        back: answers[index],
        state: CardState.newCard,
        createdAt: now.add(Duration(seconds: index)),
        updatedAt: now.add(Duration(seconds: index)),
      ),
  ];

  /// Монтирует режим на заданном окне; `previousCard` нужен fake-репозиторию,
  /// потому что первая оценка новой карточки идёт в FSRS.
  Future<FakeReviewRepository> pumpMode(
    WidgetTester tester, {
    required String location,
    required Size size,
    required double textScale,
  }) async {
    setAdaptiveView(tester, size: size, textScale: textScale);
    final FakeReviewRepository reviews = FakeReviewRepository()
      ..previousCard = deck().first;
    await tester.pumpWidget(
      appWithRouter(
        overrides: decksOverrides(
          deckRepository: FakeDeckRepository(),
          cardRepository: FakeCardRepository(cards: deck()),
          reviewRepository: reviews,
          practiceRepository: FakePracticeRepository(),
        ),
        routes: decksRoutes(),
        initialLocation: location,
      ),
    );
    await tester.pumpAndSettle();
    return reviews;
  }

  Future<void> revealAndTap(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder);
    await tester.pump();
    await tester.tap(finder);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    await tester.pumpAndSettle();
  }

  Finder action(String key) => find.byKey(ValueKey<String>(key));

  group('TG-11 · 320×720 @100/130 %', () {
    for (final double scale in <double>[1, 1.3]) {
      testWidgets('Тест: варианты и «Далее» без overflow (${scale * 100} %)', (
        WidgetTester tester,
      ) async {
        const Size size = Size(320, 720);
        final FakeReviewRepository reviews = await pumpMode(
          tester,
          location: '/decks/deck-1/test',
          size: size,
          textScale: scale,
        );
        expectNoFlutterError(tester, reason: 'Тест 320 @$scale');
        expect(find.text('Вопрос 0?'), findsOneWidget);

        await revealAndTap(tester, find.text(answers.first));
        expectNoFlutterError(tester, reason: 'Тест 320 @$scale после ответа');
        expect(reviews.ratings, <Rating>[Rating.good]);
        expect(action('test-next'), findsOneWidget);
        expectFullyOnScreen(
          tester,
          action('test-next'),
          size,
          reason: 'Тест 320 @$scale: «Далее»',
        );
        expectHitTestable(
          tester,
          action('test-next'),
          reason: 'Тест 320 @$scale: «Далее»',
        );
        expect(
          tester.getSize(action('study-option-0')).width,
          lessThanOrEqualTo(size.width + 0.5),
          reason: 'вариант не выходит за окно',
        );
      });

      testWidgets('Ввод: поле и «Проверить» без overflow (${scale * 100} %)', (
        WidgetTester tester,
      ) async {
        const Size size = Size(320, 720);
        final FakeReviewRepository reviews = await pumpMode(
          tester,
          location: '/decks/deck-1/typing',
          size: size,
          textScale: scale,
        );
        expectNoFlutterError(tester, reason: 'Ввод 320 @$scale');
        expect(action('typing-input'), findsOneWidget);
        expectFullyOnScreen(
          tester,
          action('typing-input'),
          size,
          reason: 'Ввод 320 @$scale: поле',
        );

        await tester.enterText(action('typing-input'), answers.first);
        await revealAndTap(tester, action('typing-check'));

        expectNoFlutterError(tester, reason: 'Ввод 320 @$scale после проверки');
        expect(reviews.ratings, <Rating>[Rating.good]);
        expect(action('typing-next'), findsOneWidget);
        expectFullyOnScreen(
          tester,
          action('typing-next'),
          size,
          reason: 'Ввод 320 @$scale: «Далее»',
        );
        expectHitTestable(
          tester,
          action('typing-next'),
          reason: 'Ввод 320 @$scale: «Далее»',
        );
      });

      testWidgets(
        'Верно/Неверно: ответ и «Далее» без overflow (${scale * 100} %)',
        (WidgetTester tester) async {
          const Size size = Size(320, 720);
          final FakeReviewRepository reviews = await pumpMode(
            tester,
            location: '/decks/deck-1/true-false',
            size: size,
            textScale: scale,
          );
          expectNoFlutterError(tester, reason: 'Верно/Неверно 320 @$scale');
          expect(action('tf-true'), findsOneWidget);

          await revealAndTap(tester, action('tf-true'));
          expectNoFlutterError(
            tester,
            reason: 'Верно/Неверно 320 @$scale после ответа',
          );
          expect(reviews.ratings, hasLength(1));
          expect(action('tf-next'), findsOneWidget);
          expectFullyOnScreen(
            tester,
            action('tf-next'),
            size,
            reason: 'Верно/Неверно 320 @$scale: «Далее»',
          );
          expectHitTestable(
            tester,
            action('tf-next'),
            reason: 'Верно/Неверно 320 @$scale: «Далее»',
          );
        },
      );
    }
  });

  group('TG-10 · 1536×1152', () {
    const Size size = Size(1536, 1152);
    const double column = StudyFrameMetrics.maxContentWidth;

    testWidgets('Тест: колонка 880, вариант и действие в ней', (
      WidgetTester tester,
    ) async {
      final FakeReviewRepository reviews = await pumpMode(
        tester,
        location: '/decks/deck-1/test',
        size: size,
        textScale: 1,
      );
      expectNoFlutterError(tester, reason: 'Тест 1536');
      expect(
        tester.getSize(action('study-option-0')).width,
        closeTo(column, 0.5),
        reason: 'варианты остаются в колонке 880, а не растягиваются на 1536',
      );

      await revealAndTap(tester, find.text(answers.first));
      expectNoFlutterError(tester, reason: 'Тест 1536 после ответа');
      expect(reviews.ratings, <Rating>[Rating.good]);
      expect(
        tester.getSize(action('test-next')).width,
        closeTo(column, 0.5),
        reason: 'док ограничен колонкой 880',
      );
      expectHitTestable(tester, action('test-next'), reason: 'Тест 1536');
    });

    testWidgets('Ввод: колонка 880 и проверка ответа', (
      WidgetTester tester,
    ) async {
      final FakeReviewRepository reviews = await pumpMode(
        tester,
        location: '/decks/deck-1/typing',
        size: size,
        textScale: 1,
      );
      expectNoFlutterError(tester, reason: 'Ввод 1536');
      expect(
        tester.getSize(action('typing-input')).width,
        lessThanOrEqualTo(column + 0.5),
        reason: 'поле ввода не шире колонки 880',
      );

      await tester.enterText(action('typing-input'), answers.first);
      await revealAndTap(tester, action('typing-check'));
      expectNoFlutterError(tester, reason: 'Ввод 1536 после проверки');
      expect(reviews.ratings, <Rating>[Rating.good]);
      expect(
        tester.getSize(action('typing-next')).width,
        closeTo(column, 0.5),
        reason: 'действия в доке ограничены колонкой 880',
      );
      expectHitTestable(tester, action('typing-next'), reason: 'Ввод 1536');
    });

    testWidgets('Верно/Неверно: утверждение и действие в колонке 880', (
      WidgetTester tester,
    ) async {
      final FakeReviewRepository reviews = await pumpMode(
        tester,
        location: '/decks/deck-1/true-false',
        size: size,
        textScale: 1,
      );
      expectNoFlutterError(tester, reason: 'Верно/Неверно 1536');
      expect(
        tester.getSize(action('tf-statement')).width,
        lessThanOrEqualTo(column + 0.5),
        reason: 'утверждение не шире колонки 880',
      );

      await revealAndTap(tester, action('tf-true'));
      expectNoFlutterError(tester, reason: 'Верно/Неверно 1536 после ответа');
      expect(reviews.ratings, hasLength(1));
      expect(
        tester.getSize(action('tf-next')).width,
        closeTo(column, 0.5),
        reason: 'действия в доке ограничены колонкой 880',
      );
      expectHitTestable(
        tester,
        action('tf-next'),
        reason: 'Верно/Неверно 1536',
      );
    });
  });
}
