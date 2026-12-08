import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart' hide Card;

import 'package:tezo/domain/cards/card.dart';
import 'package:tezo/domain/decks/deck_summary.dart';
import 'package:tezo/domain/review/daily_limits.dart';
import 'package:tezo/domain/session/session_plan.dart';
import 'package:tezo/l10n/app_localizations.dart';
import 'package:tezo/ui/components/app_filter_chip.dart';
import 'package:tezo/ui/decks/deck_showcase_card.dart';
import 'package:tezo/ui/decks/decks_screen.dart';
import 'package:tezo/ui/router/app_router.dart';
import 'package:tezo/ui/shell/app_top_header.dart';
import 'package:tezo/ui/theme/app_tokens.dart';

import '../../helpers/decks_fakes.dart';
import '../../helpers/pump_app.dart';
import '../../helpers/review_fakes.dart';
import '../../helpers/test_fonts.dart';

void main() {
  setUpAll(loadTestFonts);

  List<DeckSummary> fiveDecks() => <DeckSummary>[
    makeSummary(
      id: 'deck-1',
      name: 'История России',
      totalCards: 120,
      newCards: 40,
      inProgressCards: 80,
      dueCards: 25,
    ),
    makeSummary(
      id: 'deck-2',
      name: 'Биология клетки',
      totalCards: 48,
      newCards: 12,
      inProgressCards: 36,
      dueCards: 9,
    ),
    makeSummary(
      id: 'deck-3',
      name: 'Квантовая механика и статистика',
      totalCards: 48,
      newCards: 0,
      inProgressCards: 48,
      dueCards: 3,
    ),
    makeSummary(
      id: 'deck-4',
      name: 'Английские идиомы',
      totalCards: 64,
      newCards: 0,
      inProgressCards: 64,
      dueCards: 0,
    ),
    makeSummary(
      id: 'deck-5',
      name: 'Органическая химия',
      totalCards: 20,
      newCards: 20,
      inProgressCards: 0,
      dueCards: 0,
    ),
  ];

  Future<void> pumpHome(
    WidgetTester tester, {
    required Size size,
    required List<DeckSummary> summaries,
    double textScale = 1,
    FakeCardRepository? cards,
    FakeDailyUsageRepository? usage,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      appWithAppRouter(
        overrides: decksOverrides(
          deckRepository: FakeDeckRepository(summaries: summaries),
          cardRepository: cards,
          dailyUsageRepository: usage,
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Rect rect(WidgetTester tester, String key) =>
      tester.getRect(find.byKey(ValueKey<String>(key)));

  testWidgets('360×800, 100 %: четыре KPI в одну строку, карточка ~127', (
    WidgetTester tester,
  ) async {
    await pumpHome(tester, size: const Size(360, 800), summaries: fiveDecks());
    expect(tester.takeException(), isNull);
    final Rect due = rect(tester, 'decks-kpi-due');
    final Rect total = rect(tester, 'decks-kpi-total');
    final Rect studied = rect(tester, 'decks-kpi-studied');
    final Rect decks = rect(tester, 'decks-kpi-decks');
    expect(total.top, closeTo(due.top, 1));
    expect(studied.top, closeTo(due.top, 1));
    expect(decks.top, closeTo(due.top, 1));
    expect(total.left, greaterThan(due.right));
    expect(studied.left, greaterThan(total.left));
    expect(decks.left, greaterThan(studied.left));
    expect(
      find.descendant(
        of: find.byKey(const ValueKey<String>('decks-kpi-total')),
        matching: find.text('300'),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.byKey(const ValueKey<String>('decks-kpi-due')),
        matching: find.text('37'),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.byKey(const ValueKey<String>('decks-kpi-studied')),
        matching: find.text('228'),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.byKey(const ValueKey<String>('decks-kpi-decks')),
        matching: find.text('5'),
      ),
      findsOneWidget,
    );

    final Finder card = find.byType(DeckShowcaseCard);
    final Rect cardRect = tester.getRect(card.first);
    expect(cardRect.width, closeTo(320, 0.01));
    expect(cardRect.height, inInclusiveRange(118, 155));
    expect(find.text('История России'), findsOneWidget);
    expect(
      find.descendant(
        of: card.first,
        matching: find.text(l10nOf(tester).deckCounterDue.toUpperCase()),
      ),
      findsOneWidget,
    );
    final Text name = tester.widget<Text>(find.text('История России'));
    expect(name.maxLines, isNull);
    expect(name.overflow, isNot(TextOverflow.ellipsis));
  });

  testWidgets('360×800, 150 %: due над KPI, без overflow, CTA доступен', (
    WidgetTester tester,
  ) async {
    await pumpHome(
      tester,
      size: const Size(360, 800),
      summaries: fiveDecks(),
      textScale: 1.5,
    );
    expect(tester.takeException(), isNull);
    final Rect due = rect(tester, 'decks-kpi-due');
    final Rect total = rect(tester, 'decks-kpi-total');
    final Rect studied = rect(tester, 'decks-kpi-studied');
    final Rect decks = rect(tester, 'decks-kpi-decks');
    expect(due.top, lessThan(total.top));
    expect(studied.top, closeTo(total.top, 1));
    expect(decks.top, greaterThanOrEqualTo(total.top));
    final Finder study = find.byKey(
      const ValueKey<String>('deck-study-deck-1'),
    );
    await tester.scrollUntilVisible(
      study,
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    expect(tester.getRect(study).height, greaterThanOrEqualTo(44));
    expect(tester.takeException(), isNull);
  });

  testWidgets('320×720, 150 %: без overflow, фильтры скроллятся, имя полное', (
    WidgetTester tester,
  ) async {
    await pumpHome(
      tester,
      size: const Size(320, 720),
      summaries: fiveDecks(),
      textScale: 1.5,
    );
    expect(tester.takeException(), isNull);
    final Finder strip = find.byKey(
      const ValueKey<String>('decks-filter-strip'),
    );
    expect(tester.getRect(strip).width, lessThanOrEqualTo(280 + 0.01));
    await tester.drag(strip, const Offset(-1000, 0));
    await tester.pumpAndSettle();
    expect(
      tester
          .getRect(find.byKey(const ValueKey<String>('decks-filter-due')))
          .right,
      lessThanOrEqualTo(300.01),
    );
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey<String>('deck-study-deck-1')),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    expect(find.text('История России'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('800×600, 150 %: одна колонка, без overflow', (
    WidgetTester tester,
  ) async {
    await pumpHome(
      tester,
      size: const Size(800, 600),
      summaries: fiveDecks(),
      textScale: 1.5,
    );
    expect(tester.takeException(), isNull);
    expect(tester.getRect(find.byType(DeckShowcaseCard).first).width, 688);
  });

  testWidgets('1280×800: 2 колонки по 488, пятёрка читается', (
    WidgetTester tester,
  ) async {
    await pumpHome(tester, size: const Size(1280, 800), summaries: fiveDecks());
    expect(tester.takeException(), isNull);
    final Finder cards = find.byType(DeckShowcaseCard);
    expect(cards, findsNWidgets(5));
    final List<Rect> rects = <Rect>[
      for (int i = 0; i < 5; i++) tester.getRect(cards.at(i)),
    ];
    expect(rects[0].width, closeTo(488, 0.01));
    expect(rects[1].top, closeTo(rects[0].top, 0.01));
    expect(rects[2].top, greaterThan(rects[0].bottom - 1));
  });

  testWidgets('1600×900: 3 колонки по ~426, 1920×1080: 4 колонки', (
    WidgetTester tester,
  ) async {
    await pumpHome(tester, size: const Size(1600, 900), summaries: fiveDecks());
    expect(tester.takeException(), isNull);
    Finder cards = find.byType(DeckShowcaseCard);
    List<Rect> rects = <Rect>[
      for (int i = 0; i < 5; i++) tester.getRect(cards.at(i)),
    ];
    expect(rects[0].width, closeTo(426.666, 0.02));
    expect(rects[2].top, closeTo(rects[0].top, 0.01));
    expect(rects[3].top, greaterThan(rects[0].bottom - 1));

    await pumpHome(
      tester,
      size: const Size(1920, 1080),
      summaries: fiveDecks(),
    );
    cards = find.byType(DeckShowcaseCard);
    rects = <Rect>[for (int i = 0; i < 5; i++) tester.getRect(cards.at(i))];
    expect(rects[0].width, closeTo(396, 0.01));
    expect(rects[3].top, closeTo(rects[0].top, 0.01));
    expect(rects[4].top, greaterThan(rects[3].bottom - 1));
  });

  testWidgets('1280/1600/1920 при 150 %: без overflow, пять карточек', (
    WidgetTester tester,
  ) async {
    for (final Size size in const <Size>[
      Size(1280, 800),
      Size(1600, 900),
      Size(1920, 1080),
    ]) {
      await pumpHome(
        tester,
        size: size,
        textScale: 1.5,
        summaries: fiveDecks(),
      );
      expect(tester.takeException(), isNull, reason: '$size');
      final Finder cards = find.byType(DeckShowcaseCard);
      expect(cards, findsNWidgets(5));
      for (int index = 0; index < 5; index++) {
        expect(tester.getSize(cards.at(index)).width, greaterThan(300));
      }
    }
  });

  testWidgets('одна колода на 1280 — не шире 720', (WidgetTester tester) async {
    await pumpHome(
      tester,
      size: const Size(1280, 800),
      summaries: <DeckSummary>[fiveDecks().first],
    );
    expect(tester.takeException(), isNull);
    expect(tester.getRect(find.byType(DeckShowcaseCard)).width, 720);
  });

  testWidgets('оболочка: один заголовок и одно создание в верхней панели', (
    WidgetTester tester,
  ) async {
    await pumpHome(tester, size: const Size(360, 800), summaries: fiveDecks());
    expect(tester.takeException(), isNull);
    expect(find.byType(AppTopHeader), findsOneWidget);
    expect(find.text(l10nOf(tester).decksTitle), findsOneWidget);
    expect(
      find.byKey(const ValueKey<String>('decks-new-deck')),
      findsOneWidget,
    );
    final Text title = tester.widget<Text>(
      find.text(l10nOf(tester).decksTitle),
    );
    expect(title.style?.fontSize, 22);

    await pumpHome(tester, size: const Size(1280, 800), summaries: fiveDecks());
    expect(find.byType(AppTopHeader), findsOneWidget);
    expect(find.text(l10nOf(tester).decksTitle), findsOneWidget);
    expect(
      find.byKey(const ValueKey<String>('decks-new-deck')),
      findsOneWidget,
    );
    expect(
      tester.widget<Text>(find.text(l10nOf(tester).decksTitle)).style?.fontSize,
      26,
    );
  });

  testWidgets('0 колод: на desktop видна памятка «С чего начать»', (
    WidgetTester tester,
  ) async {
    await pumpHome(
      tester,
      size: const Size(1280, 800),
      summaries: const <DeckSummary>[],
    );
    final AppLocalizations l10n = l10nOf(tester);
    expect(tester.takeException(), isNull);
    expect(find.text(l10n.decksEmptyStartTitle.toUpperCase()), findsOneWidget);
    expect(find.text(l10n.decksEmptyStartCreateTitle), findsOneWidget);
    expect(
      find.byKey(const ValueKey<String>('decks-empty-create')),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey<String>('decks-new-deck')), findsNothing);
  });

  testWidgets('0 due: блок нейтральный, не запускает пустую сессию', (
    WidgetTester tester,
  ) async {
    await pumpHome(
      tester,
      size: const Size(390, 844),
      summaries: <DeckSummary>[
        makeSummary(
          id: 'deck-1',
          name: 'История России',
          totalCards: 120,
          newCards: 40,
          dueCards: 0,
        ),
      ],
    );
    expect(tester.takeException(), isNull);
    final AppLocalizations l10n = l10nOf(tester);
    expect(find.text(l10n.deckAllReviewed), findsOneWidget);
    final InkWell button = tester.widget<InkWell>(
      find.byKey(const ValueKey<String>('decks-global-study-button')),
    );
    expect(button.onTap, isNull);
    final BuildContext context = tester.element(
      find.byKey(const ValueKey<String>('decks-kpi-due')),
    );
    final ColorScheme scheme = Theme.of(context).colorScheme;
    final Material material = tester.widget<Material>(
      find
          .descendant(
            of: find.byKey(const ValueKey<String>('decks-kpi-due')),
            matching: find.byType(Material),
          )
          .first,
    );
    expect(material.color, AppColors.deckPrimaryTint(scheme));
  });

  testWidgets('1 due: глобальная кнопка запускает план из одной карточки', (
    WidgetTester tester,
  ) async {
    final DateTime now = DateTime.now();
    final FakeCardRepository cards = FakeCardRepository(
      cards: <Card>[
        makeCard(
          id: 'c1',
          deckId: 'deck-1',
          front: 'Вопрос',
          state: CardState.review,
          due: now.subtract(const Duration(hours: 1)),
        ),
      ],
    );
    await tester.pumpWidget(
      appWithRouter(
        overrides: decksOverrides(
          deckRepository: FakeDeckRepository(
            summaries: <DeckSummary>[
              makeSummary(
                id: 'deck-1',
                name: 'История России',
                totalCards: 10,
                newCards: 0,
                dueCards: 1,
              ),
            ],
          ),
          cardRepository: cards,
        ),
        routes: <GoRoute>[
          GoRoute(
            path: '/',
            builder: (BuildContext context, GoRouterState state) =>
                const DecksScreen(),
          ),
          GoRoute(
            path: AppRoutes.sessionClassicPath,
            builder: (BuildContext context, GoRouterState state) {
              final SessionPlan? plan = state.extra as SessionPlan?;
              return Scaffold(
                body: Text('session:${plan?.cards.length ?? -1}'),
              );
            },
          ),
        ],
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(const ValueKey<String>('decks-global-study-button')),
    );
    await tester.pumpAndSettle();
    expect(find.text('session:1'), findsOneWidget);
  });

  testWidgets('дневной лимит 0: сообщение, пустая сессия не открывается', (
    WidgetTester tester,
  ) async {
    final DateTime now = DateTime.now();
    final FakeCardRepository cards = FakeCardRepository(
      cards: <Card>[
        makeCard(
          id: 'c1',
          deckId: 'deck-1',
          front: 'Вопрос',
          state: CardState.review,
          due: now.subtract(const Duration(hours: 1)),
        ),
      ],
    );
    await tester.pumpWidget(
      appWithRouter(
        overrides: decksOverrides(
          deckRepository: FakeDeckRepository(
            summaries: <DeckSummary>[
              makeSummary(
                id: 'deck-1',
                name: 'История России',
                totalCards: 10,
                newCards: 0,
                dueCards: 1,
              ),
            ],
          ),
          cardRepository: cards,
          dailyUsageRepository: FakeDailyUsageRepository(
            usage: const DailyReviewUsage(repeats: 1000),
          ),
        ),
        routes: <GoRoute>[
          GoRoute(
            path: '/',
            builder: (BuildContext context, GoRouterState state) =>
                const DecksScreen(),
          ),
          GoRoute(
            path: AppRoutes.sessionClassicPath,
            builder: (BuildContext context, GoRouterState state) =>
                const Scaffold(body: Text('session-opened')),
          ),
        ],
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(const ValueKey<String>('decks-global-study-button')),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('session-opened'), findsNothing);
    expect(find.text(l10nOf(tester).reviewDailyLimitTitle), findsOneWidget);
  });

  testWidgets('лента фильтров: колесо мыши и стрелка клавиатуры', (
    WidgetTester tester,
  ) async {
    await pumpHome(tester, size: const Size(360, 800), summaries: fiveDecks());
    final Finder strip = find.byKey(
      const ValueKey<String>('decks-filter-strip'),
    );
    final Finder scrollable = find.descendant(
      of: strip,
      matching: find.byType(Scrollable),
    );
    final ScrollableState state = tester.state<ScrollableState>(scrollable);
    expect(state.position.pixels, 0);

    final TestPointer pointer = TestPointer(1, PointerDeviceKind.mouse);
    await tester.sendEventToBinding(pointer.hover(tester.getCenter(strip)));
    await tester.sendEventToBinding(pointer.scroll(const Offset(0, 400)));
    await tester.pump();
    expect(state.position.pixels, greaterThan(0));

    // Возвращаем в начало и проверяем клавиатурный путь: фокус на ленте,
    // ←/→ прокручивают её на 120 px.
    state.position.jumpTo(0);
    final Focus focus = tester.widget<Focus>(
      find.byKey(const ValueKey<String>('decks-filter-focus')),
    );
    focus.focusNode!.requestFocus();
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pump();
    expect(state.position.pixels, greaterThan(0));
  });

  testWidgets('в фильтрах выбранный чип сохраняется после прокрутки', (
    WidgetTester tester,
  ) async {
    await pumpHome(tester, size: const Size(360, 800), summaries: fiveDecks());
    final Finder due = find.byKey(const ValueKey<String>('decks-filter-due'));
    await tester.drag(
      find.byKey(const ValueKey<String>('decks-filter-strip')),
      const Offset(-1000, 0),
    );
    await tester.pumpAndSettle();
    await tester.tap(due);
    await tester.pumpAndSettle();
    expect(tester.widget<AppFilterChip>(due).selected, isTrue);
  });
}
