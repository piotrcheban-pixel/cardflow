import 'dart:async';

import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart' hide Card;

import 'package:tezo/domain/cards/card.dart';
import 'package:tezo/domain/decks/deck_summary.dart';
import 'package:tezo/domain/session/session_config.dart';
import 'package:tezo/domain/session/session_plan.dart';
import 'package:tezo/domain/session/session_preset.dart';
import 'package:tezo/l10n/app_localizations.dart';
import 'package:tezo/ui/session/session_constructor_screen.dart';

import '../../helpers/decks_fakes.dart';
import '../../helpers/pump_app.dart';
import '../../helpers/session_fakes.dart';

/// Красная фаза итерации 6: экран «Конструктор сессии» (SPEC A6.7, ADR-018) —
/// мультивыбор колод, фильтры, режим, лимит, порядок, пресеты, старт.
void main() {
  final DateTime cardsTime = DateTime.utc(2026, 11, 14, 10);

  late FakeSessionPresetRepository presets;
  late FakeLeechRepository leeches;
  late FakeCardRepository cards;
  late FakeDeckRepository decks;

  List<Card> deckOneCards() => <Card>[
    makeCard(
      id: 'c1',
      deckId: 'deck-1',
      front: 'Первая',
      tags: <String>['даты'],
      createdAt: cardsTime,
    ),
    makeCard(
      id: 'c2',
      deckId: 'deck-1',
      front: 'Вторая',
      tags: <String>['язык'],
      state: CardState.learning,
      due: DateTime.utc(2026, 11, 14, 9),
    ),
  ];

  List<Card> deckTwoCards() => <Card>[
    makeCard(
      id: 'b1',
      deckId: 'deck-2',
      front: 'Третья',
      cardType: CardType.cloze,
      tags: <String>['даты'],
      createdAt: cardsTime.add(const Duration(minutes: 1)),
    ),
  ];

  List<Override> overrides({
    List<SessionPreset> savedPresets = const <SessionPreset>[],
  }) {
    cards = FakeCardRepository(
      cards: <Card>[...deckOneCards(), ...deckTwoCards()],
    );
    decks = FakeDeckRepository(
      summaries: <DeckSummary>[
        makeSummary(
          id: 'deck-1',
          name: 'Испанский',
          totalCards: 2,
          newCards: 1,
        ),
        makeSummary(id: 'deck-2', name: 'Биология', totalCards: 1, newCards: 1),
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
    required List<Override> overrideList,
    String location = '/constructor',
  }) async {
    await tester.pumpWidget(
      appWithRouter(
        overrides: overrideList,
        routes: routes(),
        initialLocation: location,
      ),
    );
    await tester.pumpAndSettle();
  }

  bool chipSelected(WidgetTester tester, String key) =>
      tester.widget<FilterChip>(find.byKey(ValueKey<String>(key))).selected;

  Future<void> scrollTo(WidgetTester tester, Finder finder) async {
    await tester.scrollUntilVisible(
      finder,
      240,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
  }

  bool startEnabled(WidgetTester tester) =>
      tester
          .widget<FilledButton>(
            find.byKey(const ValueKey<String>('constructor-start')),
          )
          .onPressed !=
      null;

  testWidgets(
    'загрузка: колоды, предвыбор с экрана колоды, счётчик доступных',
    (WidgetTester tester) async {
      await pumpConstructor(
        tester,
        overrideList: overrides(),
        location: '/constructor?deck=deck-1',
      );
      final AppLocalizations l10n = l10nOf(tester);

      expect(find.text(l10n.constructorTitle), findsOneWidget);
      expect(find.text(l10n.constructorDecksSection), findsOneWidget);
      expect(find.text('Испанский'), findsOneWidget);
      expect(find.text('Биология'), findsOneWidget);
      expect(
        chipSelected(tester, 'constructor-deck-deck-1'),
        isTrue,
        reason: 'колода с экрана колоды предвыбрана',
      );
      expect(chipSelected(tester, 'constructor-deck-deck-2'), isFalse);
      expect(find.text(l10n.constructorAvailableCount(2)), findsOneWidget);
      expect(startEnabled(tester), isTrue);
      expect(leeches.requestedDecks.single.toSet(), <String>{
        'deck-1',
        'deck-2',
      }, reason: 'счётчики провалов запрошены для активных колод');
      await scrollTo(tester, find.text(l10n.constructorPresetsEmpty));
      expect(
        find.text(l10n.constructorPresetsEmpty),
        findsOneWidget,
        reason: 'пресетов пока нет',
      );
    },
  );

  testWidgets('тег из «Слабых тем» предвыбран через ?tag=', (
    WidgetTester tester,
  ) async {
    await pumpConstructor(
      tester,
      overrideList: overrides(),
      location: '/constructor?deck=deck-1&tag=даты',
    );
    final AppLocalizations l10n = l10nOf(tester);

    expect(chipSelected(tester, 'constructor-tag-даты'), isTrue);
    expect(chipSelected(tester, 'constructor-tag-язык'), isFalse);
    expect(find.text(l10n.constructorAvailableCount(1)), findsOneWidget);
  });

  testWidgets('старт: базовый порядок плана и переход в классику', (
    WidgetTester tester,
  ) async {
    await pumpConstructor(
      tester,
      overrideList: overrides(),
      location: '/constructor?deck=deck-1',
    );

    await tester.tap(find.byKey(const ValueKey<String>('constructor-start')));
    await tester.pumpAndSettle();

    expect(
      find.text('PLAN:c2,c1'),
      findsOneWidget,
      reason: 'сначала карточка с due, затем новая (ADR-008)',
    );
  });

  testWidgets('Classic: future-due не входит в «Доступно» и в план (SM-001)', (
    WidgetTester tester,
  ) async {
    final DateTime nowUtc = DateTime.now().toUtc();
    final List<Card> mixed = <Card>[
      makeCard(
        id: 'due',
        deckId: 'deck-1',
        front: 'Просроченная',
        state: CardState.review,
        due: nowUtc.subtract(const Duration(hours: 1)),
        createdAt: cardsTime,
      ),
      makeCard(
        id: 'future',
        deckId: 'deck-1',
        front: 'Будущая',
        state: CardState.review,
        due: nowUtc.add(const Duration(days: 2)),
        createdAt: cardsTime.add(const Duration(minutes: 1)),
      ),
    ];
    await pumpConstructor(
      tester,
      overrideList: decksOverrides(
        deckRepository: FakeDeckRepository(
          summaries: <DeckSummary>[
            makeSummary(id: 'deck-1', name: 'Испанский', totalCards: 2),
          ],
        ),
        cardRepository: FakeCardRepository(cards: mixed),
        sessionPresetRepository: FakeSessionPresetRepository(),
        leechRepository: FakeLeechRepository(),
      ),
      location: '/constructor?deck=deck-1',
    );
    final AppLocalizations l10n = l10nOf(tester);

    expect(find.text(l10n.constructorAvailableCount(1)), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey<String>('constructor-start')));
    await tester.pumpAndSettle();

    expect(find.text('PLAN:due'), findsOneWidget);
  });

  testWidgets('Classic: только future-due — старт недоступен (SM-001)', (
    WidgetTester tester,
  ) async {
    final List<Card> futureOnly = <Card>[
      makeCard(
        id: 'future',
        deckId: 'deck-1',
        front: 'Будущая',
        state: CardState.review,
        due: DateTime.now().toUtc().add(const Duration(days: 2)),
        createdAt: cardsTime,
      ),
    ];
    await pumpConstructor(
      tester,
      overrideList: decksOverrides(
        deckRepository: FakeDeckRepository(
          summaries: <DeckSummary>[
            makeSummary(id: 'deck-1', name: 'Испанский', totalCards: 1),
          ],
        ),
        cardRepository: FakeCardRepository(cards: futureOnly),
        sessionPresetRepository: FakeSessionPresetRepository(),
        leechRepository: FakeLeechRepository(),
      ),
      location: '/constructor?deck=deck-1',
    );
    final AppLocalizations l10n = l10nOf(tester);

    expect(find.text(l10n.constructorAvailableCount(0)), findsOneWidget);
    expect(startEnabled(tester), isFalse);
  });

  testWidgets('фильтр по тегу ограничивает выборку', (
    WidgetTester tester,
  ) async {
    await pumpConstructor(tester, overrideList: overrides());
    final AppLocalizations l10n = l10nOf(tester);

    await tester.tap(
      find.byKey(const ValueKey<String>('constructor-deck-deck-1')),
    );
    await tester.tap(
      find.byKey(const ValueKey<String>('constructor-deck-deck-2')),
    );
    await tester.pumpAndSettle();
    expect(find.text(l10n.constructorAvailableCount(3)), findsOneWidget);
    expect(find.text(l10n.constructorTagsEmpty), findsNothing);

    await tester.tap(
      find.byKey(const ValueKey<String>('constructor-tag-даты')),
    );
    await tester.pumpAndSettle();

    expect(find.text(l10n.constructorAvailableCount(2)), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey<String>('constructor-start')));
    await tester.pumpAndSettle();
    expect(find.text('PLAN:c1,b1'), findsOneWidget);
  });

  testWidgets('фильтр по типу карточки', (WidgetTester tester) async {
    await pumpConstructor(tester, overrideList: overrides());
    final AppLocalizations l10n = l10nOf(tester);

    await tester.tap(
      find.byKey(const ValueKey<String>('constructor-deck-deck-1')),
    );
    await tester.tap(
      find.byKey(const ValueKey<String>('constructor-deck-deck-2')),
    );
    await tester.pumpAndSettle();
    final Finder clozeChip = find.byKey(
      const ValueKey<String>('constructor-type-cloze'),
    );
    // Тип карточки идёт ниже сгиба на 800×600 — прокручиваем, как пользователь.
    await tester.ensureVisible(clozeChip);
    await tester.pumpAndSettle();
    await tester.tap(clozeChip);
    await tester.pumpAndSettle();

    expect(find.text(l10n.constructorAvailableCount(1)), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey<String>('constructor-start')));
    await tester.pumpAndSettle();
    expect(find.text('PLAN:b1'), findsOneWidget);
  });

  testWidgets('фильтр по состоянию', (WidgetTester tester) async {
    await pumpConstructor(tester, overrideList: overrides());
    final AppLocalizations l10n = l10nOf(tester);

    await tester.tap(
      find.byKey(const ValueKey<String>('constructor-deck-deck-1')),
    );
    await tester.pumpAndSettle();
    final Finder inProgress = find.byKey(
      const ValueKey<String>('constructor-state-in_progress'),
    );
    await scrollTo(tester, inProgress);
    await tester.tap(inProgress);
    await tester.pumpAndSettle();

    expect(find.text(l10n.constructorAvailableCount(1)), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey<String>('constructor-start')));
    await tester.pumpAndSettle();
    expect(find.text('PLAN:c2'), findsOneWidget);
  });

  testWidgets('фильтр «Карточки с частыми ошибками» берёт счётчики провалов', (
    WidgetTester tester,
  ) async {
    leeches = FakeLeechRepository(counts: <String, int>{'c1': 9});
    cards = FakeCardRepository(
      cards: <Card>[...deckOneCards(), ...deckTwoCards()],
    );
    decks = FakeDeckRepository(
      summaries: <DeckSummary>[
        makeSummary(id: 'deck-1', name: 'Испанский', totalCards: 2),
      ],
    );
    presets = FakeSessionPresetRepository();
    await pumpConstructor(
      tester,
      overrideList: decksOverrides(
        deckRepository: decks,
        cardRepository: cards,
        sessionPresetRepository: presets,
        leechRepository: leeches,
      ),
      location: '/constructor?deck=deck-1',
    );

    final Finder leechesChip = find.byKey(
      const ValueKey<String>('constructor-state-leeches'),
    );
    await scrollTo(tester, leechesChip);
    await tester.tap(leechesChip);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey<String>('constructor-start')));
    await tester.pumpAndSettle();

    expect(find.text('PLAN:c1'), findsOneWidget);
  });

  testWidgets('«Карточки с частыми ошибками»: название, счётчик и план', (
    WidgetTester tester,
  ) async {
    leeches = FakeLeechRepository(counts: <String, int>{'c1': 9});
    cards = FakeCardRepository(
      cards: <Card>[...deckOneCards(), ...deckTwoCards()],
    );
    decks = FakeDeckRepository(
      summaries: <DeckSummary>[
        makeSummary(id: 'deck-1', name: 'Испанский', totalCards: 2),
      ],
    );
    presets = FakeSessionPresetRepository();
    await pumpConstructor(
      tester,
      overrideList: decksOverrides(
        deckRepository: decks,
        cardRepository: cards,
        sessionPresetRepository: presets,
        leechRepository: leeches,
      ),
      location: '/constructor?deck=deck-1',
    );

    final Finder leechesChip = find.byKey(
      const ValueKey<String>('constructor-state-leeches'),
    );
    await scrollTo(tester, leechesChip);
    final AppLocalizations l10n = l10nOf(tester);
    expect(find.text('Карточки с частыми ошибками'), findsOneWidget);
    expect(
      find.text(l10n.constructorStatesSubtitle),
      findsOneWidget,
      reason: 'краткое пояснение критерия видно без открытия подсказки',
    );
    expect(find.text('Пиявки'), findsNothing);
    expect(
      find.byKey(const ValueKey<String>('app-info-constructor-states')),
      findsOneWidget,
      reason: 'пояснение критерия доступно из блока состояний',
    );

    await tester.tap(leechesChip);
    await tester.pumpAndSettle();
    expect(find.text(l10n.constructorAvailableCount(1)), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey<String>('constructor-start')));
    await tester.pumpAndSettle();
    expect(find.text('PLAN:c1'), findsOneWidget);
  });

  testWidgets('пояснение «Карточки с частыми ошибками» открывается по ?', (
    WidgetTester tester,
  ) async {
    await pumpConstructor(tester, overrideList: overrides());
    final Finder leechesChip = find.byKey(
      const ValueKey<String>('constructor-state-leeches'),
    );
    await scrollTo(tester, leechesChip);
    final Finder info = find.byKey(
      const ValueKey<String>('app-info-constructor-states'),
    );
    expect(info, findsOneWidget);
    await scrollTo(tester, info);
    await tester.tap(info);
    await tester.pumpAndSettle();

    final AppLocalizations l10n = l10nOf(tester);
    expect(find.text(l10n.constructorStateLeeches), findsWidgets);
    final String message = l10n.constructorStatesInfoMessage;
    expect(find.text(message), findsOneWidget);
    expect(message, contains('8 и более оценок «Не знаю»'));
    expect(message, contains('во всех режимах'));
    expect(message, contains('за всё время'));
    expect(message, contains('Учитываются выбранные колоды'));
    expect(message, contains('Отменённые ответы не учитываются'));
    expect(
      message,
      isNot(contains('FSRS')),
      reason: 'пояснение не должно обещать FSRS-only подсчёт',
    );
  });

  testWidgets('интерливинг чередует колоды', (WidgetTester tester) async {
    await pumpConstructor(tester, overrideList: overrides());

    await tester.tap(
      find.byKey(const ValueKey<String>('constructor-deck-deck-1')),
    );
    await tester.tap(
      find.byKey(const ValueKey<String>('constructor-deck-deck-2')),
    );
    await tester.pumpAndSettle();
    await scrollTo(
      tester,
      find.byKey(const ValueKey<String>('constructor-interleave')),
    );
    await tester.tap(
      find.byKey(const ValueKey<String>('constructor-interleave')),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey<String>('constructor-start')));
    await tester.pumpAndSettle();

    expect(find.text('PLAN:c2,b1,c1'), findsOneWidget);
  });

  testWidgets('лимит минут: бюджет попадает в план', (
    WidgetTester tester,
  ) async {
    await pumpConstructor(
      tester,
      overrideList: overrides(),
      location: '/constructor?deck=deck-1',
    );
    final AppLocalizations l10n = l10nOf(tester);

    await scrollTo(
      tester,
      find.byKey(const ValueKey<String>('constructor-limit-minutes')),
    );
    await tester.tap(
      find.byKey(const ValueKey<String>('constructor-limit-minutes')),
    );
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(const ValueKey<String>('constructor-limit-value')),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text(l10n.constructorLimitMinutesValue(5)).last);
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey<String>('constructor-start')));
    await tester.pumpAndSettle();

    expect(find.text('PLAN:c2,c1|5m'), findsOneWidget);
  });

  testWidgets('сохранение пресета: диалог, конфиг в репозиторий, снекбар', (
    WidgetTester tester,
  ) async {
    await pumpConstructor(
      tester,
      overrideList: overrides(),
      location: '/constructor?deck=deck-1',
    );
    final AppLocalizations l10n = l10nOf(tester);

    await tester.tap(
      find.byKey(const ValueKey<String>('constructor-save-preset')),
    );
    await tester.pumpAndSettle();
    expect(find.text(l10n.constructorPresetDialogTitle), findsOneWidget);

    await tester.enterText(
      find.byKey(const ValueKey<String>('constructor-preset-name')),
      'Утренняя',
    );
    await tester.tap(
      find.byKey(const ValueKey<String>('constructor-preset-submit')),
    );
    await tester.pumpAndSettle();

    expect(presets.savedNames, <String>['Утренняя']);
    final SessionConfig saved = presets.savedConfigs.single;
    expect(saved.deckIds, <String>['deck-1']);
    expect(saved.mode, SessionMode.classic);
    expect(saved.limit, const SessionLimit.cards(20));
    expect(find.text(l10n.constructorPresetSaved), findsOneWidget);
    await scrollTo(tester, find.text('Утренняя'));
    expect(find.text('Утренняя'), findsOneWidget, reason: 'пресет в списке');
  });

  testWidgets('сохранение пресета: пустое имя — ошибка без записи', (
    WidgetTester tester,
  ) async {
    await pumpConstructor(
      tester,
      overrideList: overrides(),
      location: '/constructor?deck=deck-1',
    );
    final AppLocalizations l10n = l10nOf(tester);

    await tester.tap(
      find.byKey(const ValueKey<String>('constructor-save-preset')),
    );
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(const ValueKey<String>('constructor-preset-submit')),
    );
    await tester.pumpAndSettle();

    expect(find.text(l10n.constructorPresetNameEmpty), findsOneWidget);
    expect(presets.savedNames, isEmpty);
  });

  testWidgets('пресет применяется к форме и запускает свой режим', (
    WidgetTester tester,
  ) async {
    final SessionPreset preset = SessionPreset(
      id: 'preset-7',
      name: 'Биология на 10 минут',
      config: const SessionConfig(
        deckIds: <String>['deck-2'],
        mode: SessionMode.feed,
        limit: SessionLimit.minutes(10),
      ),
      createdAt: cardsTime,
    );
    await pumpConstructor(
      tester,
      overrideList: overrides(savedPresets: <SessionPreset>[preset]),
    );
    final AppLocalizations l10n = l10nOf(tester);

    await scrollTo(
      tester,
      find.byKey(const ValueKey<String>('constructor-preset-preset-7')),
    );
    await tester.tap(
      find.byKey(const ValueKey<String>('constructor-preset-preset-7')),
    );
    await tester.pumpAndSettle();

    expect(find.text(l10n.constructorAvailableCount(1)), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey<String>('constructor-start')));
    await tester.pumpAndSettle();

    expect(
      find.text('PLAN:b1|10m'),
      findsOneWidget,
      reason: 'пресет задал колоду deck-2, режим ленты и 10 минут',
    );
  });

  testWidgets('пресет удаляется', (WidgetTester tester) async {
    final SessionPreset preset = SessionPreset(
      id: 'preset-8',
      name: 'Старый',
      config: const SessionConfig(deckIds: <String>['deck-1']),
      createdAt: cardsTime,
    );
    await pumpConstructor(
      tester,
      overrideList: overrides(savedPresets: <SessionPreset>[preset]),
    );
    final AppLocalizations l10n = l10nOf(tester);

    await scrollTo(
      tester,
      find.byKey(const ValueKey<String>('constructor-preset-delete-preset-8')),
    );
    await tester.tap(
      find.byKey(const ValueKey<String>('constructor-preset-delete-preset-8')),
    );
    await tester.pumpAndSettle();

    expect(presets.deletedIds, <String>['preset-8']);
    expect(find.text(l10n.constructorPresetDeleted), findsOneWidget);
    expect(find.text('Старый'), findsNothing);
    await scrollTo(tester, find.text(l10n.constructorPresetsEmpty));
    expect(find.text(l10n.constructorPresetsEmpty), findsOneWidget);
  });

  testWidgets('режим переключается на ленту и маршрут меняется', (
    WidgetTester tester,
  ) async {
    await pumpConstructor(
      tester,
      overrideList: overrides(),
      location: '/constructor?deck=deck-1',
    );
    final AppLocalizations l10n = l10nOf(tester);

    await scrollTo(tester, find.text(l10n.reviewModeFeed));
    await tester.tap(find.text(l10n.reviewModeFeed));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey<String>('constructor-start')));
    await tester.pumpAndSettle();

    expect(find.text('PLAN:c2,c1'), findsOneWidget);
    expect(
      find.byKey(const ValueKey<String>('constructor-start')),
      findsNothing,
    );
  });

  testWidgets('Feed: shuffle скрыт и объяснён, лимит — размер пула', (
    WidgetTester tester,
  ) async {
    await pumpConstructor(
      tester,
      overrideList: overrides(),
      location: '/constructor?deck=deck-1',
    );
    final AppLocalizations l10n = l10nOf(tester);

    await scrollTo(tester, find.text(l10n.reviewModeFeed));
    await tester.tap(find.text(l10n.reviewModeFeed));
    await tester.pumpAndSettle();

    await scrollTo(
      tester,
      find.byKey(const ValueKey<String>('constructor-limit-value')),
    );
    expect(find.text(l10n.constructorLimitSectionFeed), findsOneWidget);
    expect(
      find.text(l10n.constructorLimitPoolValue(20)),
      findsOneWidget,
      reason: 'N cards для ленты — размер пула',
    );

    await scrollTo(
      tester,
      find.byKey(const ValueKey<String>('constructor-feed-order')),
    );
    expect(
      find.byKey(const ValueKey<String>('constructor-shuffle')),
      findsNothing,
      reason: 'shuffle=false не обещает фиксированный порядок ленты',
    );
    expect(
      find.byKey(const ValueKey<String>('constructor-feed-order')),
      findsOneWidget,
    );
    expect(find.text(l10n.constructorFeedOrderHint), findsOneWidget);
    expect(
      find.byKey(const ValueKey<String>('constructor-interleave')),
      findsOneWidget,
      reason: 'interleave остаётся настройкой ленты',
    );
    expect(
      find.byKey(const ValueKey<String>('constructor-warmup')),
      findsOneWidget,
    );
  });

  testWidgets('переключение обратно на Classic возвращает shuffle', (
    WidgetTester tester,
  ) async {
    await pumpConstructor(
      tester,
      overrideList: overrides(),
      location: '/constructor?deck=deck-1',
    );
    final AppLocalizations l10n = l10nOf(tester);

    await scrollTo(tester, find.text(l10n.reviewModeFeed));
    await tester.tap(find.text(l10n.reviewModeFeed));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey<String>('constructor-shuffle')),
      findsNothing,
    );

    await scrollTo(tester, find.text(l10n.reviewModeClassic));
    await tester.tap(find.text(l10n.reviewModeClassic));
    await tester.pumpAndSettle();
    await scrollTo(
      tester,
      find.byKey(const ValueKey<String>('constructor-shuffle')),
    );
    expect(
      find.byKey(const ValueKey<String>('constructor-shuffle')),
      findsOneWidget,
    );
  });

  testWidgets('пока карточки колоды грузятся, старт недоступен', (
    WidgetTester tester,
  ) async {
    final List<Override> overrideList = overrides();
    cards.cardsByDeckGate = Completer<void>();
    await pumpConstructor(tester, overrideList: overrideList);
    final AppLocalizations l10n = l10nOf(tester);
    expect(startEnabled(tester), isFalse, reason: 'колоды не выбраны');

    await tester.tap(
      find.byKey(const ValueKey<String>('constructor-deck-deck-1')),
    );
    await tester.pump();
    await tester.pump();

    expect(
      find.text(l10n.constructorAvailableCount(0)),
      findsOneWidget,
      reason: 'карточки ещё не загружены',
    );
    expect(
      startEnabled(tester),
      isFalse,
      reason: 'нельзя начать сессию без загруженной выборки',
    );

    cards.cardsByDeckGate!.complete();
    await tester.pumpAndSettle();

    expect(startEnabled(tester), isTrue);
    expect(find.text(l10n.constructorAvailableCount(2)), findsOneWidget);
  });

  testWidgets('нет колод — пустое состояние, старт недоступен', (
    WidgetTester tester,
  ) async {
    cards = FakeCardRepository();
    decks = FakeDeckRepository();
    presets = FakeSessionPresetRepository();
    leeches = FakeLeechRepository();
    await pumpConstructor(
      tester,
      overrideList: decksOverrides(
        deckRepository: decks,
        cardRepository: cards,
        sessionPresetRepository: presets,
        leechRepository: leeches,
      ),
    );
    final AppLocalizations l10n = l10nOf(tester);

    expect(find.text(l10n.constructorEmptyDecks), findsOneWidget);
    expect(startEnabled(tester), isFalse);
  });

  testWidgets('ошибка загрузки: сообщение и повтор', (
    WidgetTester tester,
  ) async {
    final List<Override> overrideList = overrides();
    decks.failSummaries = true;
    await pumpConstructor(tester, overrideList: overrideList);
    final AppLocalizations l10n = l10nOf(tester);

    expect(find.text(l10n.constructorLoadError), findsOneWidget);

    decks.failSummaries = false;
    await tester.tap(find.text(l10n.retry));
    await tester.pumpAndSettle();

    expect(find.text('Испанский'), findsOneWidget);
  });
}
