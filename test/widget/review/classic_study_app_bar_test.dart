// CF-02 (REDESIGN-15): шапка «Классики» при 130/150 %.
//
// Причина дефекта: `titleSpacing: 0` в `AppBar` — у заголовка нет гарантированного
// зазора до экшенов, и `NavigationToolbar` прижимает его вплотную к счётчику.
// Тест требует: заголовок и счётчик разделены, оба читаемы, действия доступны.
library;

import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' hide Card;

import 'package:tezo/domain/cards/card.dart' as domain;
import 'package:tezo/domain/decks/deck_summary.dart';
import 'package:tezo/l10n/app_localizations.dart';
import 'package:tezo/ui/review/classic/classic_study_app_bar.dart';
import 'package:tezo/ui/theme/app_tokens.dart';

import '../../helpers/decks_fakes.dart';
import '../../helpers/pump_app.dart';
import '../../helpers/review_fakes.dart';

void main() {
  const String shortTitle = 'Биология клетки';
  const String longTitle = 'Квантовая механика и статистическая физика';

  void setView(WidgetTester tester, Size size, double textScale) {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  }

  Future<void> pumpBar(
    WidgetTester tester, {
    required Size size,
    required double textScale,
    required String title,
    int current = 3,
    int total = 9,
    bool undo = true,
    bool why = true,
    bool showProgress = true,
  }) async {
    setView(tester, size, textScale);
    await tester.pumpWidget(
      appWithHome(
        overrides: const <Override>[],
        home: Scaffold(
          appBar: ClassicStudyAppBar(
            title: title,
            current: current,
            total: total,
            onClose: () {},
            undoEnabled: undo,
            onUndo: () {},
            whyExcerpt: why ? 'Цитата источника' : null,
            showProgress: showProgress,
          ),
          body: const SizedBox.expand(),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Finder titleFinder() => find.byKey(const ValueKey<String>('review-title'));
  Finder counterFinder() =>
      find.byKey(const ValueKey<String>('review-counter'));

  /// Зазор между заголовком и счётчиком (должен быть ≥ 8 px).
  double titleCounterGap(WidgetTester tester) {
    final Rect title = tester.getRect(titleFinder());
    final Rect counter = tester.getRect(counterFinder());
    return counter.left - title.right;
  }

  group('CF-02: заголовок и счётчик разделены', () {
    for (final (String label, Size size, double scale)
        in <(String, Size, double)>[
          ('360×800 100 %', const Size(360, 800), 1),
          ('360×800 130 %', const Size(360, 800), 1.3),
          ('360×800 150 %', const Size(360, 800), 1.5),
          ('390×844 150 %', const Size(390, 844), 1.5),
          ('1280×800 100 %', const Size(1280, 800), 1),
        ]) {
      testWidgets('$label: зазор ≥ 8 px, без переполнения', (
        WidgetTester tester,
      ) async {
        await pumpBar(tester, size: size, textScale: scale, title: shortTitle);
        expect(find.text(shortTitle), findsOneWidget);
        expect(counterFinder(), findsOneWidget);
        expect(tester.takeException(), isNull, reason: '$label: overflow');
        expect(
          titleCounterGap(tester),
          greaterThanOrEqualTo(7.5),
          reason: '$label: заголовок наезжает на счётчик',
        );
        final Rect close = tester.getRect(
          find.byKey(const ValueKey<String>('review-close')),
        );
        final Rect title = tester.getRect(titleFinder());
        expect(
          title.left - close.right,
          greaterThanOrEqualTo(7.5),
          reason: '$label: заголовок наезжает на крестик',
        );
        expect(
          tester
              .getRect(find.byKey(const ValueKey<String>('review-undo')))
              .right,
          lessThanOrEqualTo(size.width + 0.5),
        );
        expect(
          tester
              .getRect(find.byKey(const ValueKey<String>('review-why')))
              .right,
          lessThanOrEqualTo(size.width + 0.5),
        );
      });
    }

    testWidgets('360×800 150 %: системный кегль не уменьшен и не зажат', (
      WidgetTester tester,
    ) async {
      await pumpBar(
        tester,
        size: const Size(360, 800),
        textScale: 1,
        title: shortTitle,
      );
      final double baseHeight = tester.getRect(titleFinder()).height;
      await tester.pumpWidget(const SizedBox.shrink());
      await pumpBar(
        tester,
        size: const Size(360, 800),
        textScale: 1.5,
        title: shortTitle,
      );
      final double scaledHeight = tester.getRect(titleFinder()).height;
      // Системная шкала платформы нелинейна (150 % → ≈1,34 по метрикам
      // текста), поэтому проверяем рост, а не линейный коэффициент 1,5:
      // важно, что фикс не уменьшил и не зажал кегль.
      expect(
        scaledHeight / baseHeight,
        greaterThan(1.25),
        reason: 'заголовок должен расти вместе с системным кеглем',
      );
    });

    testWidgets('длинное имя: эллипсис в своей зоне + полное имя в Tooltip', (
      WidgetTester tester,
    ) async {
      await pumpBar(
        tester,
        size: const Size(360, 800),
        textScale: 1.5,
        title: longTitle,
      );
      expect(tester.takeException(), isNull);
      expect(
        titleCounterGap(tester),
        greaterThanOrEqualTo(7.5),
        reason: 'длинное имя не должно доходить до счётчика',
      );
      final Rect title = tester.getRect(titleFinder());
      expect(title.left, greaterThanOrEqualTo(56));
      expect(title.right, lessThanOrEqualTo(360 - 95));
      final Tooltip tooltip = tester.widget<Tooltip>(
        find.ancestor(of: titleFinder(), matching: find.byType(Tooltip)).first,
      );
      expect(
        tooltip.message,
        longTitle,
        reason: 'полное имя доступно, даже когда заголовок сокращён',
      );
      final RenderParagraph paragraph = tester.renderObject<RenderParagraph>(
        find.descendant(of: titleFinder(), matching: find.byType(RichText)),
      );
      expect(paragraph.didExceedMaxLines, isTrue);
    });

    testWidgets('длинный номер сессии (99 / 123) при 150 %', (
      WidgetTester tester,
    ) async {
      await pumpBar(
        tester,
        size: const Size(360, 800),
        textScale: 1.5,
        title: shortTitle,
        current: 99,
        total: 123,
      );
      expect(tester.takeException(), isNull);
      expect(titleCounterGap(tester), greaterThanOrEqualTo(7.5));
      final Rect counter = tester.getRect(counterFinder());
      expect(counter.right, lessThanOrEqualTo(360 - 48 + 0.5));
      final AppLocalizations l10n = l10nOf(tester);
      expect(find.text(l10n.reviewCardCounterShort(99, 123)), findsOneWidget);
    });

    testWidgets('без прогресса высота шапки — только toolbar 56', (
      WidgetTester tester,
    ) async {
      await pumpBar(
        tester,
        size: const Size(360, 800),
        textScale: 1.5,
        title: shortTitle,
        showProgress: false,
      );
      expect(tester.getSize(find.byType(AppBar)).height, AppSizes.headerHeight);
    });

    testWidgets('высота шапки не изменилась: 56 + 18', (
      WidgetTester tester,
    ) async {
      await pumpBar(
        tester,
        size: const Size(360, 800),
        textScale: 1.5,
        title: shortTitle,
      );
      expect(
        tester.getSize(find.byType(AppBar)).height,
        AppSizes.headerHeight + 18,
        reason: 'позиция карточки не должна смещаться из-за фикса',
      );
    });
  });

  group('CF-02: реальный экран «Классики»', () {
    testWidgets('360×800 150 %, длинное имя колоды — без наложения', (
      WidgetTester tester,
    ) async {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1;
      tester.platformDispatcher.textScaleFactorTestValue = 1.5;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final domain.Card first = makeCard(
        id: '1',
        deckId: 'deck-1',
        front: 'Вопрос',
        back: 'Ответ',
        sourceExcerpt: 'Источник',
        createdAt: DateTime.utc(2026, 12, 4),
      );
      await tester.pumpWidget(
        appWithAppRouter(
          overrides: decksOverrides(
            deckRepository: FakeDeckRepository(
              summaries: <DeckSummary>[
                makeSummary(
                  id: 'deck-1',
                  name: longTitle,
                  totalCards: 9,
                  inProgressCards: 9,
                  dueCards: 9,
                ),
              ],
            ),
            cardRepository: FakeCardRepository(
              cards: <domain.Card>[
                first,
                for (int index = 2; index <= 9; index++)
                  makeCard(
                    id: '$index',
                    deckId: 'deck-1',
                    front: 'Вопрос $index',
                    back: 'Ответ $index',
                  ),
              ],
            ),
            reviewRepository: FakeReviewRepository()..previousCard = first,
          ),
          initialLocation: '/decks/deck-1/study',
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(titleFinder(), findsOneWidget);
      expect(counterFinder(), findsOneWidget);
      expect(
        titleCounterGap(tester),
        greaterThanOrEqualTo(7.5),
        reason: 'в реальной сессии счётчик не должен слипаться с именем',
      );
      expect(
        tester.getSize(find.byType(AppBar)).height,
        AppSizes.headerHeight + 18,
      );
    });
  });
}
