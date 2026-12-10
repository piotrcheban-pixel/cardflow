import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' hide Card;

import 'package:tezo/domain/cards/card.dart';
import 'package:tezo/domain/decks/deck_summary.dart';
import 'package:tezo/ui/review/feed/feed_cycle_progress.dart';
import 'package:tezo/ui/review/feed_card_view.dart';
import 'package:tezo/ui/review/feed_session_screen.dart';

import '../../helpers/decks_fakes.dart';
import '../../helpers/pump_app.dart';
import '../../helpers/review_fakes.dart';

/// ADR-078: 360/390/430/1280, 100/130/150 %, safe area, декор Q3.
void main() {
  List<Card> cards() => <Card>[
    makeCard(
      id: 'card-1',
      deckId: 'deck-1',
      front: 'Что такое митохондрия?',
      back: 'Органелла, синтезирующая АТФ.',
      createdAt: DateTime.utc(2026, 11, 14, 10),
    ),
    makeCard(
      id: 'card-2',
      deckId: 'deck-1',
      front: 'Второй вопрос',
      back: 'Второй ответ',
      createdAt: DateTime.utc(2026, 11, 14, 10, 1),
    ),
  ];

  List<Override> overridesFor(List<Card> value) {
    return decksOverrides(
      deckRepository: FakeDeckRepository(
        summaries: <DeckSummary>[
          makeSummary(
            id: 'deck-1',
            name: 'Биология клетки',
            totalCards: value.length,
            newCards: value.length,
          ),
        ],
      ),
      cardRepository: FakeCardRepository(cards: value),
      reviewRepository: FakeReviewRepository(),
    );
  }

  Future<void> pump(
    WidgetTester tester, {
    required Size size,
    double scale = 1,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = scale;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpWidget(
      appWithRouter(
        overrides: overridesFor(cards()),
        routes: decksRoutes(),
        initialLocation: '/decks/deck-1/feed',
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 30));
    await tester.pumpAndSettle();
  }

  testWidgets('360/390/430/1280: каркас без переполнений', (
    WidgetTester tester,
  ) async {
    for (final Size size in <Size>[
      const Size(360, 800),
      const Size(390, 844),
      const Size(430, 932),
      const Size(1280, 800),
    ]) {
      await pump(tester, size: size);
      expect(tester.takeException(), isNull, reason: '$size');
      expect(find.byType(FeedSessionScreen), findsOneWidget);
      expect(find.byType(FeedCardView), findsWidgets);
      expect(find.byType(FeedCycleProgress), findsOneWidget);
      expect(
        find.byKey(const ValueKey<String>('feed-progress-counter')),
        findsOneWidget,
      );
    }
  });

  testWidgets('130 % и 150 %: текст не клампится, декор Q3 скрыт на 360', (
    WidgetTester tester,
  ) async {
    for (final double scale in <double>[1.3, 1.5]) {
      await pump(tester, size: const Size(360, 800), scale: scale);
      expect(tester.takeException(), isNull, reason: 'scale $scale');
      expect(
        find.byKey(const ValueKey<String>('feed-card-index')),
        findsNothing,
        reason: 'Q3: индекс скрыт на 360 при $scale',
      );
      expect(
        find.byKey(const ValueKey<String>('feed-watermark')),
        findsNothing,
        reason: 'Q3: водяной «?» скрыт на 360 при $scale',
      );
      expect(find.byType(FeedCycleProgress), findsOneWidget);
    }
  });

  testWidgets('safe area: карточка не выходит за доступную область', (
    WidgetTester tester,
  ) async {
    tester.view.padding = const FakeViewPadding(top: 44, bottom: 34);
    addTearDown(tester.view.resetPadding);
    await pump(tester, size: const Size(390, 844));
    expect(tester.takeException(), isNull);
    final Size card = tester.getSize(
      find.byKey(const ValueKey<String>('feed-card')).first,
    );
    expect(card.width, greaterThan(0));
    expect(card.height, greaterThan(0));
    expect(card.height, lessThanOrEqualTo(844 - 44 - 34));
  });

  testWidgets('150 % на 360: длинный вопрос не перекрывает подсказку', (
    WidgetTester tester,
  ) async {
    await pump(tester, size: const Size(360, 800), scale: 1.5);
    await tester.tap(find.byKey(const ValueKey<String>('feed-card-reveal')));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(
      find.byKey(const ValueKey<String>('feed-card-back')),
      findsOneWidget,
    );
  });

  // TG-11 (Feed-часть, RM-16): 320×720 — самый узкий поддерживаемый размер.
  // До RM-16 матрица начиналась с 360; на 320 карточка живёт рядом с рейкой в
  // правом поле (260 px), поэтому проверяется фактическая ширина и hit-test.
  testWidgets('320×720: карточка в поле рейки, раскрытие и счётчик', (
    WidgetTester tester,
  ) async {
    const Size size = Size(320, 720);
    await pump(tester, size: size);

    expect(tester.takeException(), isNull, reason: '320×720');
    expect(find.byType(FeedSessionScreen), findsOneWidget);
    expect(find.byType(FeedCardView), findsWidgets);
    expect(find.byType(FeedCycleProgress), findsOneWidget);
    expect(
      find.byKey(const ValueKey<String>('feed-progress-counter')),
      findsOneWidget,
    );

    final Rect card = tester.getRect(
      find.byKey(const ValueKey<String>('feed-card')).first,
    );
    // FeedTheme: 320 − 2 × 12 = 296, карточка строго по центру.
    expect(card.width, closeTo(296, 1), reason: 'карточка по центру');
    expect(
      card.center.dx,
      closeTo(size.width / 2, 0.5),
      reason: 'карточка отцентрирована по горизонтали',
    );
    expect(card.left, greaterThanOrEqualTo(-0.5));
    expect(card.right, lessThanOrEqualTo(size.width + 0.5));
    expect(card.bottom, lessThanOrEqualTo(size.height + 0.5));

    await tester.tap(find.byKey(const ValueKey<String>('feed-card-reveal')));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull, reason: '320×720 после раскрытия');
    expect(
      find.byKey(const ValueKey<String>('feed-card-back')),
      findsOneWidget,
    );
  });

  // TG-10 (Feed-часть, RM-16): 1536×1152 — широкое окно. Карточка не
  // растягивается на всю ширину: FeedTheme ограничивает её 920 px.
  testWidgets('1536×1152: карточка ограничена 920, рейка и раскрытие', (
    WidgetTester tester,
  ) async {
    const Size size = Size(1536, 1152);
    await pump(tester, size: size);

    expect(tester.takeException(), isNull, reason: '1536×1152');
    expect(find.byType(FeedSessionScreen), findsOneWidget);
    expect(find.byType(FeedCardView), findsWidgets);
    expect(find.byType(FeedCycleProgress), findsOneWidget);

    final Rect card = tester.getRect(
      find.byKey(const ValueKey<String>('feed-card')).first,
    );
    expect(card.width, closeTo(920, 1), reason: 'ширина карточки ленты');
    expect(card.right, lessThanOrEqualTo(size.width + 0.5));

    await tester.tap(find.byKey(const ValueKey<String>('feed-card-reveal')));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull, reason: '1536×1152 после раскрытия');
    expect(
      find.byKey(const ValueKey<String>('feed-card-back')),
      findsOneWidget,
    );
  });

  // Владелец: «Цикл X Y/Z» должны быть видны полностью без обрезки.
  // Проверяем четыре поддерживаемые ширины и три масштаба текста: текст
  // счётчиков не обрезается многоточием (`TextOverflow.ellipsis` запрещён),
  // не усекается по строкам и не даёт overflow.
  testWidgets('шапка: «Цикл X» и «Y / Z» не обрезаются на 320/360/390/430', (
    WidgetTester tester,
  ) async {
    for (final Size size in <Size>[
      const Size(320, 720),
      const Size(360, 800),
      const Size(390, 844),
      const Size(430, 932),
    ]) {
      for (final double scale in <double>[1, 1.3, 1.5]) {
        final String where = '$size @ $scale';
        await pump(tester, size: size, scale: scale);
        expect(tester.takeException(), isNull, reason: where);

        final Finder cycle = find.byKey(
          const ValueKey<String>('feed-cycle-counter'),
        );
        final Finder progress = find.byKey(
          const ValueKey<String>('feed-progress-counter'),
        );
        expect(cycle, findsOneWidget, reason: where);
        expect(progress, findsOneWidget, reason: where);

        // Многоточие в шапке недопустимо для обоих счётчиков.
        for (final Finder finder in <Finder>[cycle, progress]) {
          final Text text = tester.widget<Text>(finder);
          expect(
            text.overflow,
            isNot(TextOverflow.ellipsis),
            reason: '$where: счётчик не должен обрезаться',
          );
          expect(
            text.maxLines,
            1,
            reason: '$where: счётчик остаётся одной строкой',
          );
          expect(
            text.softWrap,
            isFalse,
            reason: '$where: счётчик не переносится по словам',
          );
        }

        // Содержимое полное: «Цикл 1» и «01 / 02» присутствуют в дереве.
        expect(
          find.text('Цикл 1'),
          findsOneWidget,
          reason: '$where: номер цикла виден целиком',
        );
        expect(
          find.text('01 / 02'),
          findsOneWidget,
          reason: '$where: позиция в цикле видна целиком',
        );

        // Текст не усечён по строкам: рендер-параграф не сообщает об обрезке.
        for (final Finder finder in <Finder>[cycle, progress]) {
          final RenderParagraph paragraph = tester
              .renderObject<RenderParagraph>(finder);
          expect(
            paragraph.didExceedMaxLines,
            isFalse,
            reason: '$where: текст счётчика усечён',
          );
        }

        // Блок счётчиков прижат к правому краю шапки: он последний и не
        // растягивается на остаток строки (иначе между ним и краем остаётся
        // пустое место, а название колоды обрезается зря).
        final Rect cycleRect = tester.getRect(cycle);
        expect(
          cycleRect.right,
          closeTo(size.width - 12, 1.5),
          reason: '$where: счётчик прижат к правому краю',
        );
      }
    }
  });
}
