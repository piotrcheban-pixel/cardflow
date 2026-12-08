import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' hide Card;

import 'package:tezo/domain/cards/card.dart' as domain;
import 'package:tezo/domain/decks/deck_summary.dart';
import 'package:tezo/l10n/app_localizations.dart';
import 'package:tezo/ui/review/classic/classic_study_theme.dart';

import '../../helpers/decks_fakes.dart';
import '../../helpers/pump_app.dart';
import '../../helpers/review_fakes.dart';
import '../../helpers/test_fonts.dart';

/// P3-02 / AUD-18-06 (REDESIGN-30): подсказка нижнего дока «Насколько легко
/// вспомнилось?».
///
/// Дефект — обрезка текста по правому краю: `maxLines: 1` + `softWrap: false` +
/// `TextOverflow.clip` резали строку вместо переноса. Проверяется реальная
/// геометрия: каждый отрисованный фрагмент подсказки обязан лежать внутри её
/// области, подсказка не пересекается с кнопками оценок, док не растёт больше
/// чем на строку и не «дёргается» при перевороте.
void main() {
  setUpAll(loadTestFonts);

  domain.Card card() => makeCard(
    id: '1',
    deckId: 'deck-1',
    front: 'Что такое трёхфазная цепь?',
    back: 'Совокупность трёх однофазных цепей.',
    state: domain.CardState.review,
    due: DateTime.utc(2025, 1, 1),
    createdAt: DateTime.utc(2025, 1, 1),
  );

  List<Override> overrides() => decksOverrides(
    deckRepository: FakeDeckRepository(
      summaries: <DeckSummary>[makeSummary(id: 'deck-1', name: 'Физика')],
    ),
    cardRepository: FakeCardRepository(cards: <domain.Card>[card()]),
    reviewRepository: FakeReviewRepository()..previousCard = card(),
  );

  Future<void> pumpSession(
    WidgetTester tester, {
    required Size size,
    required double textScale,
  }) async {
    tester.view.physicalSize = size * 2;
    tester.view.devicePixelRatio = 2;
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpWidget(
      appWithAppRouter(
        overrides: overrides(),
        initialLocation: '/decks/deck-1/study',
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> reveal(WidgetTester tester) async {
    await tester.tap(find.byKey(const ValueKey<String>('review-card')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();
  }

  /// Высота одной строки текста подсказки в её реальном стиле и масштабе.
  double promptLineHeight(WidgetTester tester, Finder prompt) {
    final RenderParagraph paragraph = tester.renderObject<RenderParagraph>(
      prompt,
    );
    final TextSpan span = paragraph.text as TextSpan;
    final TextPainter painter = TextPainter(
      text: TextSpan(text: 'Насколько', style: span.style),
      textDirection: TextDirection.ltr,
      textScaler: MediaQuery.textScalerOf(tester.element(prompt)),
      maxLines: 1,
    )..layout();
    final double height = painter.height;
    painter.dispose();
    return height;
  }

  const List<(Size, double)> matrix = <(Size, double)>[
    (Size(320, 720), 1),
    (Size(320, 720), 1.3),
    (Size(320, 720), 1.5),
    (Size(360, 800), 1),
    (Size(360, 800), 1.3),
    (Size(360, 800), 1.5),
    (Size(390, 844), 1),
    (Size(390, 844), 1.3),
    (Size(390, 844), 1.5),
    (Size(430, 932), 1.5),
    (Size(800, 600), 1),
    (Size(1280, 800), 1.5),
  ];

  testWidgets('подсказка дока читается целиком на всей матрице', (
    WidgetTester tester,
  ) async {
    for (final (Size size, double scale) in matrix) {
      final String where =
          '${size.width.toInt()}×${size.height.toInt()}@${(scale * 100).round()} %';
      await pumpSession(tester, size: size, textScale: scale);
      await reveal(tester);
      final AppLocalizations l10n = l10nOf(tester);
      final Finder prompt = find.text(l10n.reviewRatePrompt);
      expect(prompt, findsOneWidget, reason: '$where: подсказки нет');

      final Rect promptRect = tester.getRect(prompt);
      final RenderParagraph paragraph = tester.renderObject<RenderParagraph>(
        prompt,
      );
      final TextSpan span = paragraph.text as TextSpan;
      final String text = span.text ?? '';
      final List<TextBox> boxes = paragraph.getBoxesForSelection(
        TextSelection(baseOffset: 0, extentOffset: text.length),
      );
      expect(boxes, isNotEmpty, reason: '$where: подсказка не отрисована');
      for (final TextBox box in boxes) {
        // Фрагменты, выходящие за ширину области, и есть обрезка: у
        // `softWrap: false` строка раскладывается шире контейнера.
        expect(
          box.right,
          lessThanOrEqualTo(promptRect.width + 0.5),
          reason:
              '$where: текст подсказки обрезан справа '
              '(${box.right.toStringAsFixed(1)} > '
              '${promptRect.width.toStringAsFixed(1)})',
        );
      }

      // Подсказка не перекрывает кнопки оценок.
      final Rect firstRating = tester.getRect(
        find.byKey(const ValueKey<String>('review-rating-again')),
      );
      expect(
        promptRect.bottom,
        lessThanOrEqualTo(firstRating.top + 0.5),
        reason: '$where: подсказка перекрывает кнопки оценок',
      );

      // Док не растёт больше чем на одну строку подсказки.
      final double dockHeight = tester
          .getSize(find.byKey(const ValueKey<String>('review-dock')))
          .height;
      expect(
        dockHeight,
        lessThanOrEqualTo(
          ClassicStudyTheme.dockHeight + promptLineHeight(tester, prompt) + 0.5,
        ),
        reason: '$where: док вырос больше чем на строку подсказки',
      );
      expect(
        tester.takeException(),
        isNull,
        reason: '$where: переполнение раскладки дока',
      );
    }
  });

  testWidgets('переворот не двигает сцену: высота дока постоянна', (
    WidgetTester tester,
  ) async {
    await pumpSession(tester, size: const Size(320, 720), textScale: 1.5);
    final Rect cardBefore = tester.getRect(
      find.byKey(const ValueKey<String>('review-card')),
    );
    final Rect dockBefore = tester.getRect(
      find.byKey(const ValueKey<String>('review-dock')),
    );
    await reveal(tester);
    final Rect cardAfter = tester.getRect(
      find.byKey(const ValueKey<String>('review-card')),
    );
    final Rect dockAfter = tester.getRect(
      find.byKey(const ValueKey<String>('review-dock')),
    );
    expect(cardAfter, cardBefore, reason: 'сцена не должна меняться');
    expect(dockAfter, dockBefore, reason: 'док не должен меняться');
  });
}
