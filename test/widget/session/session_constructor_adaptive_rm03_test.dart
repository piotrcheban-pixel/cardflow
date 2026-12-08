// RM-03 · Часть C: адаптивность нижней панели «Конструктора сессии» (F-14).
//
// Финальный аудит отметил гипотезу F-14: нижняя панель — `Row` из двух кнопок
// («Сохранить пресет» + «Начать сессию»), и при 320×720 @130–150 % вероятен
// горизонтальный overflow. Здесь гипотеза проверяется на реальных Inter/Manrope
// и фактической геометрии: переполнение кадра, положение кнопок в окне,
// hit-test до кнопки, достижимость последнего параметра прокруткой,
// SafeArea/клавиатура и сохранение SessionConfig.

import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart' hide Card;

import 'package:tezo/domain/cards/card.dart';
import 'package:tezo/domain/decks/deck_summary.dart';
import 'package:tezo/domain/session/session_plan.dart';
import 'package:tezo/domain/session/session_preset.dart';
import 'package:tezo/l10n/app_localizations.dart';
import 'package:tezo/ui/session/session_constructor_screen.dart';

import '../../helpers/adaptive_harness.dart';
import '../../helpers/decks_fakes.dart';
import '../../helpers/pump_app.dart';
import '../../helpers/session_fakes.dart';
import '../../helpers/test_fonts.dart';

void main() {
  setUpAll(loadTestFonts);

  final DateTime cardsTime = DateTime.utc(2026, 12, 5, 10);

  /// Длинное реальное название колоды (как «Биология клетки и молекулярные
  /// механизмы фотосинтеза»): проверяет перенос в чипе и в нижней панели.
  const String longDeckName =
      'Молекулярная биология клетки и механизмы фотосинтеза';

  List<Card> cardsOf(String deckId, int count) => <Card>[
    for (int index = 0; index < count; index++)
      makeCard(
        id: '$deckId-c$index',
        deckId: deckId,
        front: 'Вопрос $index',
        back: 'Ответ $index',
        tags: index.isEven ? <String>['даты', 'термины'] : <String>['язык'],
        createdAt: cardsTime.add(Duration(minutes: index)),
      ),
  ];

  late FakeSessionPresetRepository presets;
  late FakeLeechRepository leeches;
  late FakeCardRepository cards;
  late FakeDeckRepository decks;

  List<Override> overrides({
    List<String> deckNames = const <String>['Испанский', 'Биология'],
    int cardsPerDeck = 3,
    List<SessionPreset> savedPresets = const <SessionPreset>[],
  }) {
    final List<Card> all = <Card>[
      for (int index = 0; index < deckNames.length; index++)
        ...cardsOf('deck-${index + 1}', cardsPerDeck),
    ];
    cards = FakeCardRepository(cards: all);
    decks = FakeDeckRepository(
      summaries: <DeckSummary>[
        for (int index = 0; index < deckNames.length; index++)
          makeSummary(
            id: 'deck-${index + 1}',
            name: deckNames[index],
            totalCards: cardsPerDeck,
            newCards: cardsPerDeck,
          ),
      ],
    );
    presets = FakeSessionPresetRepository(presets: savedPresets);
    leeches = FakeLeechRepository();
    return decksOverrides(
      deckRepository: decks,
      cardRepository: cards,
      sessionPresetRepository: presets,
      leechRepository: leeches,
    );
  }

  String planLabel(Object? extra) {
    if (extra is! SessionPlan) return 'NO_PLAN';
    final String ids = extra.cards.map((Card card) => card.id).join(',');
    final String budget = extra.timeBudget == null
        ? ''
        : '|${extra.timeBudget!.inMinutes}m';
    return 'PLAN:$ids$budget';
  }

  List<GoRoute> routes() => <GoRoute>[
    GoRoute(
      path: '/',
      builder: (BuildContext context, GoRouterState state) =>
          const SizedBox.shrink(),
    ),
    GoRoute(
      path: '/constructor',
      builder: (BuildContext context, GoRouterState state) =>
          SessionConstructorScreen(
            preselectedDeckId: state.uri.queryParameters['deck'],
            preselectedTag: state.uri.queryParameters['tag'],
          ),
    ),
    GoRoute(
      path: '/session/classic',
      builder: (BuildContext context, GoRouterState state) =>
          Text(planLabel(state.extra)),
    ),
    GoRoute(
      path: '/session/feed',
      builder: (BuildContext context, GoRouterState state) =>
          Text(planLabel(state.extra)),
    ),
  ];

  Future<void> pumpConstructor(
    WidgetTester tester, {
    required Size size,
    required double textScale,
    List<Override>? overrideList,
    String location = '/constructor',
    double bottomInset = 0,
    double keyboardInset = 0,
  }) async {
    setAdaptiveView(
      tester,
      size: size,
      textScale: textScale,
      bottomInset: bottomInset,
      keyboardInset: keyboardInset,
    );
    await tester.pumpWidget(
      appWithRouter(
        overrides: overrideList ?? overrides(),
        routes: routes(),
        initialLocation: location,
      ),
    );
    await tester.pumpAndSettle();
  }

  Finder start() => find.byKey(const ValueKey<String>('constructor-start'));
  Finder savePreset() =>
      find.byKey(const ValueKey<String>('constructor-save-preset'));
  Finder available() =>
      find.byKey(const ValueKey<String>('constructor-available'));

  bool startEnabled(WidgetTester tester) =>
      tester.widget<FilledButton>(start()).onPressed != null;

  /// Нижняя панель — родитель кнопки запуска (DecoratedBox вокруг SafeArea).
  Rect bottomBarRect(WidgetTester tester) {
    return tester.getRect(
      find.ancestor(of: savePreset(), matching: find.byType(DecoratedBox)).last,
    );
  }

  /// Главный инвариант: обе кнопки панели целиком в окне и получают событие.
  void expectBottomBarUsable(
    WidgetTester tester,
    Size size, {
    required String label,
  }) {
    final Rect bar = bottomBarRect(tester);
    expect(
      bar.bottom,
      lessThanOrEqualTo(size.height + 0.5),
      reason: '$label: панель выходит за низ окна bar=$bar',
    );
    expect(
      bar.top,
      greaterThanOrEqualTo(-0.5),
      reason: '$label: панель начинается выше окна bar=$bar',
    );
    expect(
      bar.width,
      lessThanOrEqualTo(size.width + 0.5),
      reason: '$label: панель шире окна bar=$bar',
    );
    expectFullyOnScreen(tester, start(), size, reason: '$label: Start');
    expectFullyOnScreen(
      tester,
      savePreset(),
      size,
      reason: '$label: «Сохранить пресет»',
    );
    expectHitTestable(tester, start(), reason: '$label: Start');
    expectHitTestable(
      tester,
      savePreset(),
      reason: '$label: «Сохранить пресет»',
    );
    // Кнопки не накладываются друг на друга.
    expect(
      rectOf(tester, start()).overlaps(rectOf(tester, savePreset())),
      isFalse,
      reason: '$label: кнопки панели перекрываются',
    );
    // Подписи кнопок не обрезаны: текст внутри кнопки.
    for (final (Finder button, String name) in <(Finder, String)>[
      (start(), 'Start'),
      (savePreset(), '«Сохранить пресет»'),
    ]) {
      final Finder text = find.descendant(
        of: button,
        matching: find.byType(Text),
      );
      expect(text, findsOneWidget, reason: '$label: подпись $name');
      expectContained(
        rectOf(tester, text),
        rectOf(tester, button),
        reason: '$label: подпись $name внутри кнопки',
      );
    }
    // Счётчик доступности виден: он часть панели и объясняет enabled Start.
    expectFullyOnScreen(tester, available(), size, reason: '$label: счётчик');
  }

  Finder bodyScrollable() => find
      .descendant(of: find.byType(ListView), matching: find.byType(Scrollable))
      .first;

  /// Прокручивает форму до [finder] (список ленивый: за фолдом виджетов нет).
  Future<void> scrollTo(WidgetTester tester, Finder finder) async {
    await tester.scrollUntilVisible(finder, 200, scrollable: bodyScrollable());
    await tester.pumpAndSettle();
  }

  Future<void> scrollBodyToEnd(WidgetTester tester) async {
    final ScrollableState state = tester.state<ScrollableState>(
      bodyScrollable(),
    );
    state.position.jumpTo(state.position.maxScrollExtent);
    await tester.pumpAndSettle();
  }

  // --- Матрица: 320×720 @100/130/150 ---------------------------------------

  testWidgets('матрица 320×720 @100/130/150: нижняя панель без overflow', (
    WidgetTester tester,
  ) async {
    for (final double scale in <double>[1, 1.3, 1.5]) {
      final String label = '320×720 @${(scale * 100).round()}%';
      await pumpConstructor(
        tester,
        size: const Size(320, 720),
        textScale: scale,
        location: '/constructor?deck=deck-1',
      );

      expectNoFlutterError(tester, reason: label);
      expectBottomBarUsable(tester, const Size(320, 720), label: label);
      expect(startEnabled(tester), isTrue, reason: label);
    }
  });

  testWidgets('матрица остальных экранов (360/390/430/800) без overflow', (
    WidgetTester tester,
  ) async {
    for (final (Size size, double scale) in <(Size, double)>[
      (const Size(360, 800), 1),
      (const Size(360, 800), 1.3),
      (const Size(360, 800), 1.5),
      (const Size(390, 844), 1),
      (const Size(390, 844), 1.5),
      (const Size(430, 932), 1),
      (const Size(430, 932), 1.5),
      (const Size(800, 600), 1),
      (const Size(800, 600), 1.5),
    ]) {
      final String label =
          '${size.width.toInt()}×${size.height.toInt()} '
          '@${(scale * 100).round()}%';
      await pumpConstructor(
        tester,
        size: size,
        textScale: scale,
        location: '/constructor?deck=deck-1',
      );
      expectNoFlutterError(tester, reason: label);
      expectBottomBarUsable(tester, size, label: label);
      expect(startEnabled(tester), isTrue, reason: label);
    }
  });

  testWidgets('1536×1152: desktop-компоновка ограничена по ширине', (
    WidgetTester tester,
  ) async {
    await pumpConstructor(
      tester,
      size: const Size(1536, 1152),
      textScale: 1,
      location: '/constructor?deck=deck-1',
    );

    expectNoFlutterError(tester, reason: '1536×1152');
    expectBottomBarUsable(tester, const Size(1536, 1152), label: 'desktop');
    // Содержимое панели живёт в общей колонке контента: не растягивается на
    // всю ширину 1536 px.
    expect(
      rectOf(tester, available()).width,
      lessThanOrEqualTo(1280.5),
      reason: 'панель ограничена колонкой контента',
    );
    expect(
      rectOf(tester, start()).width,
      lessThan(400),
      reason: 'кнопка запуска не растягивается на пол-экрана',
    );
  });

  // --- Последний параметр достижим прокруткой ------------------------------

  testWidgets('320×720 @150: последний параметр прокручивается до конца', (
    WidgetTester tester,
  ) async {
    await pumpConstructor(
      tester,
      size: const Size(320, 720),
      textScale: 1.5,
      location: '/constructor?deck=deck-1',
    );
    final AppLocalizations l10n = l10nOf(tester);

    await scrollTo(tester, find.text(l10n.constructorPresetsEmpty));
    await scrollBodyToEnd(tester);
    expectNoFlutterError(tester, reason: '320@150: конец прокрутки');

    // Последняя секция формы — «Пресеты»; она целиком над нижней панелью.
    final Rect lastSection = rectOf(
      tester,
      find.text(l10n.constructorPresetsEmpty),
    );
    final Rect bar = bottomBarRect(tester);
    expect(
      lastSection.bottom,
      lessThanOrEqualTo(bar.top + 0.5),
      reason:
          'последний параметр ($lastSection) не должен уходить под панель '
          '($bar)',
    );
    expectFullyOnScreen(
      tester,
      find.text(l10n.constructorPresetsEmpty),
      const Size(320, 720),
      reason: 'последний параметр виден после прокрутки',
    );
    expectBottomBarUsable(
      tester,
      const Size(320, 720),
      label: '320@150 после прокрутки',
    );
  });

  // --- Длинные названия и несколько колод ----------------------------------

  testWidgets('320×720 @150: длинное имя колоды и три выбранные колоды', (
    WidgetTester tester,
  ) async {
    await pumpConstructor(
      tester,
      size: const Size(320, 720),
      textScale: 1.5,
      overrideList: overrides(
        deckNames: const <String>[
          longDeckName,
          'Биология',
          'Испанский: времена и предлоги',
        ],
      ),
      location: '/constructor?deck=deck-1&tag=даты',
    );

    expectNoFlutterError(tester, reason: 'длинные имена @320×150');
    expect(find.text(longDeckName), findsOneWidget);
    await tester.tap(
      find.byKey(const ValueKey<String>('constructor-deck-deck-2')),
    );
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(const ValueKey<String>('constructor-deck-deck-3')),
    );
    await tester.pumpAndSettle();

    expectNoFlutterError(tester, reason: 'три колоды @320×150');
    expectBottomBarUsable(
      tester,
      const Size(320, 720),
      label: 'три колоды @320×150',
    );
    // Чип длинного имени не выходит за ширину экрана.
    expect(
      rectOf(tester, find.text(longDeckName)).right,
      lessThanOrEqualTo(320.5),
      reason: 'длинное имя колоды не выходит за экран',
    );
  });

  // --- Режим «Лента» и лимит по минутам ------------------------------------

  testWidgets('320×720 @150: лента (размер пула) и лимит минут', (
    WidgetTester tester,
  ) async {
    await pumpConstructor(
      tester,
      size: const Size(320, 720),
      textScale: 1.5,
      location: '/constructor?deck=deck-1',
    );

    final AppLocalizations l10n = l10nOf(tester);
    await scrollTo(tester, find.text(l10n.reviewModeFeed));
    await tester.tap(find.text(l10n.reviewModeFeed).first);
    await tester.pumpAndSettle();
    expectNoFlutterError(tester, reason: '320@150: режим ленты');
    expectBottomBarUsable(tester, const Size(320, 720), label: '320@150 лента');
    expect(startEnabled(tester), isTrue);

    // Лимит по минутам (Time Budget): бюджет попадает в план.
    await scrollTo(
      tester,
      find.byKey(const ValueKey<String>('constructor-limit-minutes')),
    );
    await tester.tap(
      find.byKey(const ValueKey<String>('constructor-limit-minutes')),
    );
    await tester.pumpAndSettle();
    expectNoFlutterError(tester, reason: '320@150: лимит минут');
    expectBottomBarUsable(
      tester,
      const Size(320, 720),
      label: '320@150 лимит минут',
    );

    // План ленты с бюджетом минут — тот же, что при 100 %.
    await tester.tap(start());
    await tester.pumpAndSettle();
    expect(find.text('PLAN:deck-1-c0,deck-1-c1,deck-1-c2|15m'), findsOneWidget);
  });

  // --- SafeArea и клавиатура ----------------------------------------------

  testWidgets('SafeArea: нижний индикатор не перекрывает Start (320×720@150)', (
    WidgetTester tester,
  ) async {
    await pumpConstructor(
      tester,
      size: const Size(320, 720),
      textScale: 1.5,
      location: '/constructor?deck=deck-1',
      bottomInset: 34,
    );

    expectNoFlutterError(tester, reason: 'SafeArea 320@150');
    expect(
      rectOf(tester, start()).bottom,
      lessThanOrEqualTo(720 - 34 + 0.5),
      reason: 'Start не под жест-индикатором',
    );
    expectBottomBarUsable(
      tester,
      const Size(320, 720),
      label: 'SafeArea 320@150',
    );
  });

  testWidgets(
    'клавиатура: Start остаётся доступен и layout восстанавливается',
    (WidgetTester tester) async {
      await pumpConstructor(
        tester,
        size: const Size(320, 720),
        textScale: 1.5,
        location: '/constructor?deck=deck-1',
      );
      final Rect before = rectOf(tester, start());

      // Клавиатура 300 px: панель не должна уехать за край окна.
      resizeAdaptiveView(
        tester,
        size: const Size(320, 720),
        textScale: 1.5,
        keyboardInset: 300,
      );
      await tester.pumpAndSettle();
      expectNoFlutterError(tester, reason: 'клавиатура открыта');
      expectBottomBarUsable(
        tester,
        const Size(320, 720),
        label: '320@150 клавиатура',
      );

      // Клавиатура закрыта — композиция возвращается.
      resizeAdaptiveView(tester, size: const Size(320, 720), textScale: 1.5);
      await tester.pumpAndSettle();
      expectNoFlutterError(tester, reason: 'клавиатура закрыта');
      expect(rectOf(tester, start()), before, reason: 'layout восстановился');
    },
  );

  // --- Disabled Start и неизменность SessionConfig -------------------------

  testWidgets('нет допустимых карточек: Start остаётся disabled', (
    WidgetTester tester,
  ) async {
    // Все карточки — будущие (due в будущем): доступных нет (SM-001).
    cards = FakeCardRepository(
      cards: <Card>[
        makeCard(
          id: 'deck-1-c0',
          deckId: 'deck-1',
          front: 'Будущая',
          state: CardState.review,
          due: DateTime.now().toUtc().add(const Duration(days: 30)),
        ),
      ],
    );
    decks = FakeDeckRepository(
      summaries: <DeckSummary>[
        makeSummary(id: 'deck-1', name: 'Испанский', totalCards: 1),
      ],
    );
    presets = FakeSessionPresetRepository();
    leeches = FakeLeechRepository();
    await pumpConstructor(
      tester,
      size: const Size(320, 720),
      textScale: 1.5,
      location: '/constructor?deck=deck-1',
      overrideList: decksOverrides(
        deckRepository: decks,
        cardRepository: cards,
        sessionPresetRepository: presets,
        leechRepository: leeches,
      ),
    );

    expectNoFlutterError(tester, reason: 'disabled Start 320@150');
    expect(startEnabled(tester), isFalse);
    expect(find.text('Доступно карточек: 0'), findsOneWidget);
    expectBottomBarUsable(
      tester,
      const Size(320, 720),
      label: 'disabled Start 320@150',
    );
  });

  testWidgets('адаптивная правка не меняет SessionPlan (320×720@150)', (
    WidgetTester tester,
  ) async {
    await pumpConstructor(
      tester,
      size: const Size(320, 720),
      textScale: 1.5,
      location: '/constructor?deck=deck-1',
    );

    await tester.tap(start());
    await tester.pumpAndSettle();

    // План собран из тех же карточек выбранной колоды, что и при 100 %.
    expect(find.text('PLAN:deck-1-c0,deck-1-c1,deck-1-c2'), findsOneWidget);
  });

  testWidgets('320×720@150: «Карточки с частыми ошибками» и подсказка', (
    WidgetTester tester,
  ) async {
    await pumpConstructor(
      tester,
      size: const Size(320, 720),
      textScale: 1.5,
      location: '/constructor?deck=deck-1',
    );

    final Finder chip = find.byKey(
      const ValueKey<String>('constructor-state-leeches'),
    );
    await scrollTo(tester, chip);
    expect(find.text('Карточки с частыми ошибками'), findsOneWidget);
    expectNoFlutterError(tester, reason: '320@150: чип частых ошибок');

    final Finder info = find.byKey(
      const ValueKey<String>('app-info-constructor-states'),
    );
    expect(info, findsOneWidget);
    await scrollTo(tester, info);
    expectHitTestable(tester, info, reason: '320@150: ? частых ошибок');
    await tester.tap(info);
    await tester.pumpAndSettle();

    expect(find.textContaining('8 и более оценок «Не знаю»'), findsOneWidget);
    expect(find.textContaining('Учитываются выбранные колоды'), findsOneWidget);
    expectNoFlutterError(tester, reason: '320@150: лист пояснения');
  });
}
