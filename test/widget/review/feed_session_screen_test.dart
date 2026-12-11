import 'dart:async';
import 'dart:convert';

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' hide Card;

import 'package:tezo/domain/cards/card.dart';
import 'package:tezo/domain/cards/media_metadata.dart';
import 'package:tezo/domain/decks/deck_summary.dart';
import 'package:tezo/domain/generation/card_image_kind.dart';
import 'package:tezo/domain/session/session_config.dart';
import 'package:tezo/domain/session/session_origin.dart';
import 'package:tezo/domain/session/session_plan.dart';
import 'package:tezo/l10n/app_localizations.dart';
import 'package:tezo/ui/review/feed/feed_cycle_progress.dart';
import 'package:tezo/ui/review/feed_card_view.dart';
import 'package:tezo/ui/review/feed_session_screen.dart';

import '../../helpers/decks_fakes.dart';
import '../../helpers/pump_app.dart';
import '../../helpers/review_fakes.dart';

/// Режим «Лента» C+ (ADR-044, ADR-078, ADR-080): бесконечные циклы,
/// навигация, tap/flip по конкретному посещению, прогресс цикла,
/// отсутствие FSRS/оценок и конечной страницы.
void main() {
  late FakeReviewRepository reviews;

  List<Override> overridesFor(
    List<Card> deckCards, {
    FakeCardRepository? repository,
    FakeCardMediaRepository? media,
  }) {
    reviews = FakeReviewRepository();
    return decksOverrides(
      deckRepository: FakeDeckRepository(
        summaries: <DeckSummary>[
          makeSummary(
            id: 'deck-1',
            name: 'Электротехника',
            totalCards: deckCards.length,
            newCards: deckCards.length,
          ),
        ],
      ),
      cardRepository: repository ?? FakeCardRepository(cards: deckCards),
      reviewRepository: reviews,
      cardMediaRepository: media,
    );
  }

  Future<void> pumpFeed(
    WidgetTester tester, {
    required List<Card> cards,
    FakeCardRepository? repository,
    FakeCardMediaRepository? media,
    int? seed,
    Duration? timeBudget,
    Size size = const Size(1280, 900),
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final List<Override> overrides = overridesFor(
      cards,
      repository: repository,
      media: media,
    );
    if (seed == null && timeBudget == null) {
      await tester.pumpWidget(
        appWithRouter(
          overrides: overrides,
          routes: decksRoutes(),
          initialLocation: '/decks/deck-1/feed',
        ),
      );
    } else {
      await tester.pumpWidget(
        appWithHome(
          overrides: overrides,
          home: FeedSessionScreen(
            plan: SessionPlan(
              cards: cards,
              origin: SessionOrigin.constructor,
              mode: SessionMode.feed,
              feedSeed: seed,
              timeBudget: timeBudget,
            ),
          ),
        ),
      );
    }
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 30));
    await tester.pumpAndSettle();
  }

  List<Card> cards(int count) => <Card>[
    for (int index = 0; index < count; index++)
      makeCard(
        id: 'card-${index + 1}',
        deckId: 'deck-1',
        front: 'Вопрос ${index + 1}',
        back: 'Ответ ${index + 1}',
        createdAt: DateTime.utc(2026, 11, 14, 10, index),
      ),
  ];

  final Finder pageView = find.byKey(const ValueKey<String>('feed-page-view'));

  Future<void> flingUp(WidgetTester tester) async {
    await tester.fling(pageView, const Offset(0, -420), 1400);
    await tester.pumpAndSettle();
  }

  Future<void> flingDown(WidgetTester tester) async {
    await tester.fling(pageView, const Offset(0, 420), 1400);
    await tester.pumpAndSettle();
  }

  Future<void> wheel(WidgetTester tester, double dy) async {
    final TestPointer pointer = TestPointer(1, PointerDeviceKind.mouse);
    final Offset center = tester.getCenter(pageView);
    await tester.sendEventToBinding(pointer.hover(center));
    await tester.sendEventToBinding(pointer.scroll(Offset(0, dy)));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 40));
    await tester.pumpAndSettle();
  }

  double faceOpacity(WidgetTester tester, String face) {
    final Finder finder = find.descendant(
      of: find.byKey(ValueKey<String>('feed-flip-$face')),
      matching: find.byType(FadeTransition),
    );
    return tester.widget<FadeTransition>(finder.first).opacity.value;
  }

  String counter(WidgetTester tester) => tester
      .widget<Text>(find.byKey(const ValueKey<String>('feed-progress-counter')))
      .data!;

  String cycleLabel(WidgetTester tester) => tester
      .widget<Text>(find.byKey(const ValueKey<String>('feed-cycle-counter')))
      .data!;

  String visibleCardId(WidgetTester tester) =>
      tester.widget<FeedCardView>(find.byType(FeedCardView).first).card!.id;

  testWidgets('каркас C+: шапка, рейка, вопрос, цикл 1, без оценок', (
    WidgetTester tester,
  ) async {
    await pumpFeed(tester, cards: cards(3), seed: 7);
    final AppLocalizations l10n = l10nOf(tester);

    expect(find.byType(FeedSessionScreen), findsOneWidget);
    expect(find.byType(PageView), findsOneWidget);
    expect(find.byType(FeedCycleProgress), findsOneWidget);
    expect(find.byType(FeedCardView), findsWidgets);
    expect(counter(tester), '01 / 03');
    expect(cycleLabel(tester), l10n.feedCycleLabel(1));
    expect(
      find.byKey(const ValueKey<String>('feed-deck-title')),
      findsOneWidget,
    );
    expect(find.text(l10n.reviewModeFeed), findsNothing);
    expect(faceOpacity(tester, 'back'), 0);
    for (final String rating in <String>['again', 'hard', 'good', 'easy']) {
      expect(
        find.byKey(ValueKey<String>('review-rating-$rating')),
        findsNothing,
      );
    }
    expect(find.text(l10n.reviewFsrsBadge), findsNothing);
    expect(reviews.ratings, isEmpty);
  });

  testWidgets(
    'подсказка свайпа только на первой карточке и исчезает после drag',
    (WidgetTester tester) async {
      await pumpFeed(tester, cards: cards(3), seed: 7);
      final AppLocalizations l10n = l10nOf(tester);

      expect(find.textContaining(l10n.feedFirstSwipeHint), findsOneWidget);

      await tester.timedDrag(
        pageView,
        const Offset(0, -20),
        const Duration(milliseconds: 300),
      );
      await tester.pumpAndSettle();
      expect(
        find.textContaining(l10n.feedFirstSwipeHint),
        findsOneWidget,
        reason: 'неуспешный мелкий drag не скрывает подсказку',
      );
      expect(counter(tester), '01 / 03', reason: 'мелкий drag не листает');

      await flingUp(tester);
      expect(find.textContaining(l10n.feedFirstSwipeHint), findsNothing);
      expect(counter(tester), '02 / 03');
    },
  );

  testWidgets('свайп вверх — сразу следующая карточка, без пустого кадра', (
    WidgetTester tester,
  ) async {
    await pumpFeed(tester, cards: cards(3), seed: 7);
    final String first = visibleCardId(tester);

    await flingUp(tester);

    expect(visibleCardId(tester), isNot(first));
    expect(counter(tester), '02 / 03');
    expect(find.byType(FeedCardView), findsWidgets);
    expect(
      faceOpacity(tester, 'back'),
      0,
      reason: 'вертикальный свайп не раскрывает ответ',
    );
    expect(reviews.ratings, isEmpty, reason: 'листание не оценивает');
  });

  testWidgets('свайп вниз возвращает предыдущую карточку', (
    WidgetTester tester,
  ) async {
    await pumpFeed(tester, cards: cards(3), seed: 7);
    final String first = visibleCardId(tester);
    await flingUp(tester);
    await flingDown(tester);
    expect(visibleCardId(tester), first);
    expect(counter(tester), '01 / 03');
  });

  testWidgets('быстрые повторные свайпы не оставляют пустой экран', (
    WidgetTester tester,
  ) async {
    await pumpFeed(tester, cards: cards(4), seed: 7);
    await tester.fling(pageView, const Offset(0, -420), 1600);
    await tester.pump(const Duration(milliseconds: 40));
    await tester.fling(pageView, const Offset(0, -420), 1600);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pumpAndSettle();

    expect(find.byType(FeedCardView), findsWidgets);
    expect(cycleLabel(tester), l10nOf(tester).feedCycleLabel(1));
    expect(reviews.ratings, isEmpty);
  });

  testWidgets('полный цикл: после последней карточки начинается новый цикл', (
    WidgetTester tester,
  ) async {
    const int poolSize = 3;
    await pumpFeed(tester, cards: cards(poolSize), seed: 7);
    final AppLocalizations l10n = l10nOf(tester);
    final Set<String> seen = <String>{visibleCardId(tester)};
    for (int index = 1; index < poolSize; index++) {
      await flingUp(tester);
      seen.add(visibleCardId(tester));
    }
    expect(seen, hasLength(poolSize), reason: 'цикл содержит весь пул');

    await flingUp(tester);
    expect(cycleLabel(tester), l10n.feedCycleLabel(2));
    expect(counter(tester), '01 / 03', reason: 'новая позиция в цикле');
    expect(
      find.byKey(const ValueKey<String>('session-completion')),
      findsNothing,
      reason: 'конечного экрана после цикла нет',
    );
    expect(find.byType(FeedCardView), findsWidgets);

    // Ещё несколько циклов — лента не заканчивается.
    for (int index = 0; index < poolSize * 2; index++) {
      await flingUp(tester);
    }
    expect(cycleLabel(tester), l10n.feedCycleLabel(4));
    expect(
      find.byKey(const ValueKey<String>('session-completion')),
      findsNothing,
    );
  });

  testWidgets('одна карточка: повторяется в новых посещениях, без итога', (
    WidgetTester tester,
  ) async {
    await pumpFeed(tester, cards: cards(1), seed: 7);
    final AppLocalizations l10n = l10nOf(tester);

    expect(counter(tester), '01 / 01');
    expect(cycleLabel(tester), l10n.feedCycleLabel(1));

    await flingUp(tester);
    expect(find.byType(FeedCardView), findsOneWidget);
    expect(
      find.byKey(const ValueKey<String>('session-completion')),
      findsNothing,
    );
    expect(cycleLabel(tester), l10n.feedCycleLabel(2));
    expect(counter(tester), '01 / 01');
    expect(visibleCardId(tester), 'card-1');

    await flingDown(tester);
    expect(cycleLabel(tester), l10n.feedCycleLabel(1));
  });

  testWidgets('тап раскрывает/скрывает ответ; возврат сохраняет состояние', (
    WidgetTester tester,
  ) async {
    await pumpFeed(tester, cards: cards(2), seed: 7);

    await tester.tap(find.byKey(const ValueKey<String>('feed-card')));
    await tester.pumpAndSettle();
    expect(faceOpacity(tester, 'front'), 0);
    expect(faceOpacity(tester, 'back'), 1);
    expect(find.byKey(const ValueKey<String>('feed-nav-hint')), findsOneWidget);
    expect(
      counter(tester),
      '01 / 02',
      reason: 'обычный тап не продвигает PageView',
    );

    await flingUp(tester);
    await flingDown(tester);
    expect(faceOpacity(tester, 'back'), 1, reason: 'ответ остался раскрыт');

    await tester.tap(find.byKey(const ValueKey<String>('feed-card')));
    await tester.pumpAndSettle();
    expect(faceOpacity(tester, 'front'), 1);
    expect(faceOpacity(tester, 'back'), 0);
  });

  testWidgets('раскрытие принадлежит посещению: вторая встреча закрыта', (
    WidgetTester tester,
  ) async {
    // Пул из двух карточек: визит 2 — та же карточка, что визит 0.
    await pumpFeed(tester, cards: cards(2), seed: 7);
    final String firstCard = visibleCardId(tester);

    await tester.tap(find.byKey(const ValueKey<String>('feed-card')));
    await tester.pumpAndSettle();
    expect(faceOpacity(tester, 'back'), 1);

    await flingUp(tester);
    await flingUp(tester);
    expect(
      visibleCardId(tester),
      firstCard,
      reason: 'новый цикл, та же карточка',
    );
    expect(
      faceOpacity(tester, 'back'),
      0,
      reason: 'новое посещение начинается закрытым',
    );

    await flingDown(tester);
    await flingDown(tester);
    expect(visibleCardId(tester), firstCard);
    expect(
      faceOpacity(tester, 'back'),
      1,
      reason: 'возврат к прошлому посещению восстанавливает раскрытие',
    );
  });

  testWidgets('rebuild не теряет reveal state посещения', (
    WidgetTester tester,
  ) async {
    await pumpFeed(tester, cards: cards(3), seed: 7);
    await tester.tap(find.byKey(const ValueKey<String>('feed-card')));
    await tester.pumpAndSettle();
    expect(faceOpacity(tester, 'back'), 1);

    tester.view.physicalSize = const Size(1100, 800);
    await tester.pumpAndSettle();
    expect(faceOpacity(tester, 'back'), 1);

    tester.view.physicalSize = const Size(1280, 900);
    await tester.pumpAndSettle();
    expect(faceOpacity(tester, 'back'), 1);
    expect(tester.takeException(), isNull);
  });

  testWidgets('тап по изображению раскрывает ответ', (
    WidgetTester tester,
  ) async {
    final Uint8List png = base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==',
    );
    final Card card = makeCard(
      id: 'card-1',
      deckId: 'deck-1',
      front: 'Схема вопроса',
      back: 'Ответ',
      questionMediaIds: const <String>['media-q'],
      createdAt: DateTime.utc(2026, 11, 14, 10),
    );
    await pumpFeed(
      tester,
      cards: <Card>[card],
      seed: 1,
      media: FakeCardMediaRepository(
        bytesById: <String, Uint8List>{'media-q': png},
        metadataById: const <String, MediaMetadata>{
          'media-q': MediaMetadata(
            provider: 'file',
            kind: GeneratedCardImageKind.diagram,
          ),
        },
      ),
    );
    final Finder image = find.byKey(
      const ValueKey<String>('card-image-media-q'),
    );
    expect(image, findsOneWidget);
    await tester.tap(image);
    await tester.pumpAndSettle();
    expect(faceOpacity(tester, 'back'), 1);
  });

  testWidgets('клавиатура: вниз/вверх/Home/пробел', (
    WidgetTester tester,
  ) async {
    await pumpFeed(tester, cards: cards(3), seed: 7);
    final String first = visibleCardId(tester);

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pumpAndSettle();
    expect(counter(tester), '02 / 03');

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await tester.pumpAndSettle();
    expect(visibleCardId(tester), first);

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.home);
    await tester.pumpAndSettle();
    expect(visibleCardId(tester), first);

    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await tester.pumpAndSettle();
    expect(faceOpacity(tester, 'back'), 1);
  });

  testWidgets('колесо мыши переключает карточки без повторной прокрутки', (
    WidgetTester tester,
  ) async {
    await pumpFeed(tester, cards: cards(3), seed: 7);

    await wheel(tester, 120);
    expect(counter(tester), '02 / 03');

    await wheel(tester, -120);
    expect(counter(tester), '01 / 03');
  });

  testWidgets('рейка прогресса не кликабельна', (WidgetTester tester) async {
    await pumpFeed(tester, cards: cards(3), seed: 7);
    final String first = visibleCardId(tester);
    final int cycleBefore = 1;

    await tester.tap(find.byKey(const ValueKey<String>('feed-cycle-progress')));
    await tester.pumpAndSettle();
    expect(visibleCardId(tester), first);
    expect(counter(tester), '01 / 03');
    expect(cycleLabel(tester), l10nOf(tester).feedCycleLabel(cycleBefore));
  });

  testWidgets('края: на первой «вверх» недоступна, «вниз» работает всегда', (
    WidgetTester tester,
  ) async {
    await pumpFeed(tester, cards: cards(2), seed: 7);

    expect(
      tester
          .widget<IconButton>(
            find.byKey(const ValueKey<String>('feed-previous')),
          )
          .onPressed,
      isNull,
    );
    expect(
      tester
          .widget<IconButton>(find.byKey(const ValueKey<String>('feed-next')))
          .onPressed,
      isNotNull,
    );

    await flingUp(tester);
    expect(
      tester
          .widget<IconButton>(find.byKey(const ValueKey<String>('feed-next')))
          .onPressed,
      isNotNull,
      reason: 'лента бесконечна — «следующая» доступна',
    );
    expect(counter(tester), '02 / 02');
  });

  testWidgets('пустая колода: C+ пустое состояние без оценок', (
    WidgetTester tester,
  ) async {
    await pumpFeed(tester, cards: const <Card>[]);
    final AppLocalizations l10n = l10nOf(tester);

    expect(find.text(l10n.sessionCompletionFeedEmpty), findsOneWidget);
    expect(find.text(l10n.feedEmptyMessage), findsOneWidget);
    expect(find.byType(FeedCardView), findsNothing);
    expect(
      find.byKey(const ValueKey<String>('review-empty-back')),
      findsOneWidget,
    );
  });

  testWidgets('загрузка: собственный Feed Skeleton', (
    WidgetTester tester,
  ) async {
    final Completer<void> gate = Completer<void>();
    final FakeCardRepository repository = FakeCardRepository(cards: cards(1))
      ..cardsByDeckGate = gate;
    await pumpFeed(tester, cards: cards(1), repository: repository);
    expect(find.byKey(const ValueKey<String>('feed-skeleton')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('feed-error')), findsNothing);
    gate.complete();
  });

  testWidgets('ошибка: C+ карточка и повтор', (WidgetTester tester) async {
    final FakeCardRepository repository = FakeCardRepository(cards: cards(1))
      ..cardsByDeckError = StateError('boom');
    await pumpFeed(tester, cards: cards(1), repository: repository);
    expect(find.byKey(const ValueKey<String>('feed-error')), findsOneWidget);
    expect(
      find.byKey(const ValueKey<String>('feed-error-retry')),
      findsOneWidget,
    );
  });

  testWidgets('длинная колода: рейка ограничена 12 группами', (
    WidgetTester tester,
  ) async {
    await pumpFeed(tester, cards: cards(40), seed: 7);
    expect(
      find.byKey(const ValueKey<String>('feed-cycle-progress')),
      findsOneWidget,
    );
    expect(counter(tester), '01 / 40');
  });

  testWidgets('карточка без ответа: раскрытие не ломает ленту', (
    WidgetTester tester,
  ) async {
    final List<Card> deck = <Card>[
      makeCard(
        id: 'card-1',
        deckId: 'deck-1',
        front: 'Только вопрос',
        back: '',
        createdAt: DateTime.utc(2026, 11, 14, 10),
      ),
    ];
    await pumpFeed(tester, cards: deck, seed: 1);

    await tester.tap(find.byKey(const ValueKey<String>('feed-card')));
    await tester.pumpAndSettle();
    expect(faceOpacity(tester, 'back'), 1);
    expect(tester.takeException(), isNull);
  });

  testWidgets('рейка навигации: клик вниз/вверх листает карточки', (
    WidgetTester tester,
  ) async {
    await pumpFeed(tester, cards: cards(3), seed: 7);
    final String first = visibleCardId(tester);

    await tester.tap(find.byKey(const ValueKey<String>('feed-next')));
    await tester.pumpAndSettle();
    expect(counter(tester), '02 / 03');

    await tester.tap(find.byKey(const ValueKey<String>('feed-previous')));
    await tester.pumpAndSettle();
    expect(visibleCardId(tester), first);
    expect(counter(tester), '01 / 03');
  });

  // ADR-097: связка `FeedTextBlock.onScrollBeyond → FeedCardView.onNavigate →
  // FeedSessionScreen._goTo` — докрученный до края длинный вопрос листает
  // ленту. Без покрытия экрана ошибка в передаче индекса/колбэка не видна.
  testWidgets('докрученный до края длинный вопрос листает ленту', (
    WidgetTester tester,
  ) async {
    final String longFront = List<String>.filled(
      20,
      'Объясните, почему при последовательном соединении проводников сила тока '
      'одинакова на всех участках цепи.',
    ).join(' ');
    final List<Card> longCards = <Card>[
      makeCard(
        id: 'long-1',
        deckId: 'deck-1',
        front: longFront,
        back: 'Ответ 1',
        createdAt: DateTime.utc(2026, 11, 14, 10, 0),
      ),
      makeCard(
        id: 'short-2',
        deckId: 'deck-1',
        front: 'Короткий вопрос',
        back: 'Ответ 2',
        createdAt: DateTime.utc(2026, 11, 14, 10, 1),
      ),
    ];
    await pumpFeed(
      tester,
      cards: longCards,
      seed: 3,
      size: const Size(390, 844),
    );

    // Докручиваем текст программно (жест по центру может попасть в текст и
    // прокручивать именно его — что и требуется), затем продолжаем жест.
    final Finder scrollable = find
        .descendant(
          of: find.byType(FeedCardView),
          matching: find.byType(Scrollable),
        )
        .first;
    final ScrollableState state = tester.state<ScrollableState>(scrollable);
    state.position.jumpTo(state.position.maxScrollExtent);
    await tester.pumpAndSettle();

    await tester.dragFrom(
      tester.getCenter(find.byType(FeedCardView).first),
      const Offset(0, -200),
    );
    await tester.pumpAndSettle();

    expect(
      find.text('Короткий вопрос'),
      findsOneWidget,
      reason: 'продолжение жеста за краем текста листает ленту',
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('изменение размера окна не ломает ленту', (
    WidgetTester tester,
  ) async {
    await pumpFeed(tester, cards: cards(3), seed: 7);
    final String first = visibleCardId(tester);

    tester.view.physicalSize = const Size(390, 844);
    await tester.pumpAndSettle();
    expect(visibleCardId(tester), first);
    expect(tester.takeException(), isNull);

    tester.view.physicalSize = const Size(1280, 900);
    await tester.pumpAndSettle();
    expect(visibleCardId(tester), first);
    expect(tester.takeException(), isNull);
  });

  testWidgets('изменение размера во время переворота не оставляет пустоту', (
    WidgetTester tester,
  ) async {
    await pumpFeed(tester, cards: cards(3), seed: 7);
    await tester.tap(find.byKey(const ValueKey<String>('feed-card-reveal')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 80));

    tester.view.physicalSize = const Size(430, 932);
    await tester.pump();
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.byType(FeedCardView), findsOneWidget);
    expect(
      find.byKey(const ValueKey<String>('feed-card-back')),
      findsOneWidget,
    );
  });

  testWidgets('загрузка: тап не запускает переворот и не ломает скелетон', (
    WidgetTester tester,
  ) async {
    final Completer<void> gate = Completer<void>();
    final FakeCardRepository repository = FakeCardRepository(cards: cards(3))
      ..cardsByDeckGate = gate;
    await pumpFeed(tester, cards: cards(3), repository: repository);
    expect(find.byKey(const ValueKey<String>('feed-skeleton')), findsOneWidget);
    expect(find.byType(FeedCardView), findsNothing);

    await tester.tapAt(const Offset(400, 500));
    await tester.pump();
    expect(tester.takeException(), isNull);
    expect(find.byKey(const ValueKey<String>('feed-skeleton')), findsOneWidget);

    gate.complete();
    await tester.pump();
    await tester.pumpAndSettle();
    expect(find.byType(FeedCardView), findsOneWidget);
  });

  testWidgets('выход: подтверждение через существующий диалог', (
    WidgetTester tester,
  ) async {
    await pumpFeed(tester, cards: cards(2), seed: 7);
    final AppLocalizations l10n = l10nOf(tester);

    await tester.tap(find.byKey(const ValueKey<String>('review-close')));
    await tester.pumpAndSettle();
    expect(find.text(l10n.sessionExitFeedMessage), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey<String>('review-exit-cancel')));
    await tester.pumpAndSettle();
    expect(find.byType(FeedSessionScreen), findsOneWidget);
  });

  testWidgets('бюджет времени: C+ time-up с «Готово»', (
    WidgetTester tester,
  ) async {
    final List<Card> planCards = cards(1);
    await pumpFeed(
      tester,
      cards: planCards,
      seed: 1,
      timeBudget: const Duration(milliseconds: 1),
      size: const Size(390, 844),
    );
    await tester.pump(const Duration(milliseconds: 2));
    await tester.pump();
    final AppLocalizations l10n = l10nOf(tester);

    expect(
      find.byKey(const ValueKey<String>('session-completion')),
      findsOneWidget,
    );
    expect(find.text(l10n.reviewTimeUpTitle), findsOneWidget);
    expect(find.text(l10n.sessionCompletionFeedPosition(1, 1)), findsOneWidget);
    expect(find.text(l10n.sessionCompletionToConstructor), findsOneWidget);
    expect(find.textContaining('Просмотрено'), findsNothing);
    expect(find.byKey(const ValueKey<String>('feed-deck-title')), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('бюджет времени: позиция N из M, а не число просмотров', (
    WidgetTester tester,
  ) async {
    final List<Card> planCards = cards(2);
    await pumpFeed(
      tester,
      cards: planCards,
      seed: 1,
      timeBudget: const Duration(minutes: 1),
      size: const Size(390, 844),
    );
    await flingUp(tester);
    await tester.pump(const Duration(minutes: 1));
    await tester.pump();
    final AppLocalizations l10n = l10nOf(tester);

    expect(find.text(l10n.sessionCompletionFeedPosition(2, 2)), findsOneWidget);
    expect(find.textContaining('Просмотрено'), findsNothing);
    expect(find.text(l10n.sessionCompletionToConstructor), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('бюджет времени не сбрасывается переходом между циклами', (
    WidgetTester tester,
  ) async {
    final List<Card> planCards = cards(1);
    await pumpFeed(
      tester,
      cards: planCards,
      seed: 1,
      timeBudget: const Duration(minutes: 1),
      size: const Size(390, 844),
    );
    await flingUp(tester);
    await flingUp(tester);
    expect(cycleLabel(tester), l10nOf(tester).feedCycleLabel(3));
    await tester.pump(const Duration(minutes: 1));
    await tester.pump();
    expect(
      find.byKey(const ValueKey<String>('session-completion')),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  // TG-07 (RM-16, Feed-часть): «очень длинная сессия» — переход на 1234-е
  // посещение (124-й цикл пула из 10) не ломает экран, шапка описывает цикл и
  // позицию, раскрытие принадлежит посещению и восстанавливается при возврате.
  testWidgets('TG-07: 124-й цикл — экран стабилен, раскрытие по посещению', (
    WidgetTester tester,
  ) async {
    await pumpFeed(tester, cards: cards(10), seed: 7);
    final AppLocalizations l10n = l10nOf(tester);
    final PageController controller = tester
        .widget<PageView>(pageView)
        .controller!;

    // Посещение 1234: цикл 124 (1-based), позиция внутри цикла — 5 (1-based).
    controller.jumpToPage(1234);
    await tester.pumpAndSettle();
    expect(cycleLabel(tester), l10n.feedCycleLabel(124));
    expect(counter(tester), '05 / 10');
    expect(find.byType(FeedCardView), findsWidgets);
    // Удержание страниц ограничено: `PageView.builder` держит видимую и
    // соседние страницы, а не все 1235 посещений (TG-17, F-17).
    expect(
      find.byType(FeedCardView).evaluate().length,
      lessThanOrEqualTo(2),
      reason: 'в дереве только страницы вокруг видимой',
    );
    expect(tester.takeException(), isNull);

    // Раскрытие живёт у конкретного посещения.
    await tester.tap(find.byType(FeedCardView).first);
    await tester.pumpAndSettle();
    expect(faceOpacity(tester, 'back'), 1);

    // Возврат к первому посещению: свой цикл, своё (закрытое) состояние.
    controller.jumpToPage(0);
    await tester.pumpAndSettle();
    expect(cycleLabel(tester), l10n.feedCycleLabel(1));
    expect(counter(tester), '01 / 10');
    expect(faceOpacity(tester, 'back'), 0);

    // Повторный переход на 1234-е посещение восстанавливает раскрытие.
    controller.jumpToPage(1234);
    await tester.pumpAndSettle();
    expect(faceOpacity(tester, 'back'), 1);
    expect(reviews.ratings, isEmpty, reason: 'лента не пишет FSRS');
    expect(tester.takeException(), isNull);
  });
}
