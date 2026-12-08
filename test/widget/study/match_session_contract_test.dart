// SM-012 · Контракт экрана «Подбор пар» после аудита (ADR-033).
//
// RED-контракт подтверждённой находки и защита уже работающих игровых правил:
// - приостановленная карточка не появляется на игровом поле и не открывает игру;
// - одинаковый текст плиток не засчитывает чужую пару (идентичность — cardId);
// - результат сохраняется один раз и не переписывается при rebuild;
// - таймер идёт от первого тапа, не пересоздаётся при rebuild, переживает
//   возврат из фона (время считается `Stopwatch`, а не числом тиков);
// - «Ещё раз» создаёт независимую игру без выбранных/ошибочных плиток.
// - (RM-10) ошибка повторного чтения колоды при «Ещё раз» обрабатывается
//   сообщением и повтором, а не необработанной async-ошибкой.
library;

import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart' hide Card;

import 'package:tezo/domain/cards/card.dart';
import 'package:tezo/domain/study/match_game.dart';
import 'package:tezo/l10n/app_localizations.dart';
import 'package:tezo/ui/review/review_chrome.dart';
import 'package:tezo/ui/study/match_screen.dart';
import 'package:tezo/ui/theme/app_tokens.dart';

import '../../helpers/decks_fakes.dart';
import '../../helpers/fake_stopwatch.dart';
import '../../helpers/pump_app.dart';
import '../../helpers/review_fakes.dart';

class _Harness {
  const _Harness({
    required this.game,
    required this.reviews,
    required this.best,
    required this.cards,
  });

  final MatchGame game;
  final FakeReviewRepository reviews;
  final FakeMatchBestStore best;
  final FakeCardRepository cards;
}

/// Хранилище рекорда с задержкой записи: позволяет завершить игру, начать
/// новую и только потом отпустить устаревший async-callback прошлой игры.
class _GatedBestStore extends FakeMatchBestStore {
  _GatedBestStore() : super(bestByDeck: <String, int>{'deck-1': 5000});

  final Completer<void> gate = Completer<void>();

  @override
  Future<void> saveIfBetter(String deckId, int milliseconds) async {
    await gate.future;
    await super.saveIfBetter(deckId, milliseconds);
  }
}

Finder _key(String value) => find.byKey(ValueKey<String>(value));

Future<_Harness> _pumpMatch(
  WidgetTester tester, {
  required List<Card> deck,
  Size size = const Size(800, 600),
  Stopwatch? stopwatch,
  FakeMatchBestStore? best,
  FakeCardRepository? cards,
}) async {
  final FakeReviewRepository reviews = FakeReviewRepository();
  if (deck.isNotEmpty) reviews.previousCard = deck.first;
  final FakeMatchBestStore bestStore =
      best ?? FakeMatchBestStore(bestByDeck: <String, int>{'deck-1': 5000});
  final FakeCardRepository cardStore = cards ?? FakeCardRepository(cards: deck);
  final double dpr = size.width >= 1000 ? 1 : 2;
  tester.view.physicalSize = size * dpr;
  tester.view.devicePixelRatio = dpr;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    appWithRouter(
      overrides: decksOverrides(
        deckRepository: FakeDeckRepository(),
        cardRepository: cardStore,
        reviewRepository: reviews,
        matchBestStore: bestStore,
      ),
      routes: <GoRoute>[
        GoRoute(
          path: '/decks/deck-1/match',
          builder: (BuildContext context, GoRouterState state) =>
              MatchScreen(deckId: 'deck-1', stopwatch: stopwatch),
        ),
      ],
      initialLocation: '/decks/deck-1/match',
    ),
  );
  await tester.pumpAndSettle();
  return _Harness(
    game: MatchGame.build(cards: deck, seed: 0),
    reviews: reviews,
    best: bestStore,
    cards: cardStore,
  );
}

List<int> _builtTiles(WidgetTester tester) {
  final List<int> indices = <int>[];
  final RegExp tileKey = RegExp(r'^match-tile-\d+$');
  for (final Element element in find.byWidgetPredicate((Widget widget) {
    final Key? key = widget.key;
    return key is ValueKey<String> && tileKey.hasMatch(key.value);
  }).evaluate()) {
    final ValueKey<String> key = element.widget.key! as ValueKey<String>;
    indices.add(int.parse(key.value.substring('match-tile-'.length)));
  }
  return indices;
}

Future<void> _tapTile(WidgetTester tester, int index) async {
  final Finder finder = _key('match-tile-$index');
  if (finder.evaluate().isEmpty) {
    await tester.scrollUntilVisible(
      finder,
      200,
      scrollable: find.byType(GridView),
    );
  } else {
    await tester.ensureVisible(finder);
  }
  await tester.pump();
  await tester.tap(finder);
  await tester.pump();
}

({int first, int second}) _pair(MatchGame game, String cardId) {
  final List<MatchTile> tiles = game.tiles
      .where((MatchTile tile) => tile.cardId == cardId)
      .toList();
  expect(tiles, hasLength(2));
  return (first: tiles[0].index, second: tiles[1].index);
}

Color _faceColor(WidgetTester tester, int index) {
  final AnimatedContainer face = tester.widget<AnimatedContainer>(
    _key('match-tile-face-$index'),
  );
  final Decoration? decoration = face.decoration;
  expect(decoration, isA<BoxDecoration>());
  return (decoration! as BoxDecoration).color!;
}

ColorScheme _schemeOf(WidgetTester tester, int index) =>
    Theme.of(tester.element(_key('match-tile-face-$index'))).colorScheme;

List<Card> _deck({int count = 6}) {
  return <Card>[
    for (var index = 0; index < count; index++)
      makeCard(
        id: 'card-$index',
        deckId: 'deck-1',
        front: 'Вопрос $index',
        back: 'Ответ $index',
      ),
  ];
}

/// Проходит все шесть пар — экран показывает завершение игры.
Future<void> _completeGame(WidgetTester tester, _Harness harness) async {
  for (var index = 0; index < 6; index++) {
    final ({int first, int second}) pair = _pair(harness.game, 'card-$index');
    await _tapTile(tester, pair.first);
    await _tapTile(tester, pair.second);
  }
  await tester.pump();
}

void main() {
  group('SM-012 · приостановленные карточки', () {
    testWidgets('suspended не появляется на игровом поле', (
      WidgetTester tester,
    ) async {
      final List<Card> deck = <Card>[
        for (var index = 0; index < 7; index++)
          makeCard(
            id: 'card-$index',
            deckId: 'deck-1',
            front: 'Вопрос $index',
            back: 'Ответ $index',
            suspended: index == 0,
          ),
      ];
      final _Harness harness = await _pumpMatch(tester, deck: deck);

      expect(harness.game.tiles, hasLength(12));
      expect(
        harness.game.tiles.map((MatchTile tile) => tile.cardId).toSet(),
        <String>{for (var index = 1; index < 7; index++) 'card-$index'},
      );
      expect(find.text('Вопрос 0'), findsNothing);
      expect(find.text('Ответ 0'), findsNothing);
      expect(_builtTiles(tester), hasLength(12));
    });

    testWidgets('пять доступных из шести — пустое состояние', (
      WidgetTester tester,
    ) async {
      final List<Card> deck = <Card>[
        for (var index = 0; index < 6; index++)
          makeCard(
            id: 'card-$index',
            deckId: 'deck-1',
            front: 'Вопрос $index',
            back: 'Ответ $index',
            suspended: index == 2,
          ),
      ];
      final _Harness harness = await _pumpMatch(tester, deck: deck);
      final AppLocalizations l10n = l10nOf(tester);

      expect(harness.game.isPlayable, isFalse);
      expect(find.byType(ReviewEmptyView), findsOneWidget);
      expect(find.text(l10n.matchEmptyTitle), findsOneWidget);
      expect(find.byType(GridView), findsNothing);
    });

    testWidgets('пустая колода — пустое состояние, а не падение', (
      WidgetTester tester,
    ) async {
      await _pumpMatch(tester, deck: const <Card>[]);
      final AppLocalizations l10n = l10nOf(tester);

      expect(find.byType(ReviewEmptyView), findsOneWidget);
      expect(find.text(l10n.matchEmptyTitle), findsOneWidget);
    });
  });

  group('SM-012 · идентичность пары на экране', () {
    testWidgets('одинаковый текст ответа не засчитывает чужую пару', (
      WidgetTester tester,
    ) async {
      final List<Card> deck = <Card>[
        makeCard(
          id: 'card-0',
          deckId: 'deck-1',
          front: 'Вопрос 0',
          back: 'Общий ответ',
        ),
        makeCard(
          id: 'card-1',
          deckId: 'deck-1',
          front: 'Вопрос 1',
          back: 'Общий ответ',
        ),
        ..._deck().skip(2),
      ];
      final _Harness harness = await _pumpMatch(tester, deck: deck);
      final AppLocalizations l10n = l10nOf(tester);
      final MatchTile question = harness.game.tiles.singleWhere(
        (MatchTile tile) => tile.cardId == 'card-0' && tile.isFront,
      );
      final MatchTile foreignAnswer = harness.game.tiles.singleWhere(
        (MatchTile tile) => tile.cardId == 'card-1' && !tile.isFront,
      );
      final MatchTile ownAnswer = harness.game.tiles.singleWhere(
        (MatchTile tile) => tile.cardId == 'card-0' && !tile.isFront,
      );

      await _tapTile(tester, question.index);
      await _tapTile(tester, foreignAnswer.index);
      expect(find.text(l10n.matchProgress(0, 6)), findsOneWidget);
      expect(find.text(l10n.matchMoves(1)), findsOneWidget);
      expect(_builtTiles(tester), hasLength(12));

      await tester.pump(const Duration(milliseconds: 600));
      await _tapTile(tester, question.index);
      await _tapTile(tester, ownAnswer.index);
      expect(find.text(l10n.matchProgress(1, 6)), findsOneWidget);
      expect(_key('match-tile-${question.index}'), findsNothing);
      expect(_key('match-tile-${ownAnswer.index}'), findsNothing);
      expect(_key('match-tile-${foreignAnswer.index}'), findsOneWidget);
    });
  });

  group('SM-012 · завершение и рекорд', () {
    testWidgets('результат сохраняется один раз; rebuild не пишет снова', (
      WidgetTester tester,
    ) async {
      final FakeStopwatch watch = FakeStopwatch();
      final _Harness harness = await _pumpMatch(
        tester,
        deck: _deck(),
        stopwatch: watch,
      );
      final AppLocalizations l10n = l10nOf(tester);
      final ({int first, int second}) pair = _pair(harness.game, 'card-0');

      await _tapTile(tester, pair.first);
      watch.advance(const Duration(milliseconds: 1500));
      await tester.pump(const Duration(milliseconds: 100));
      await _tapTile(tester, pair.second);
      for (var index = 1; index < 6; index++) {
        final ({int first, int second}) next = _pair(
          harness.game,
          'card-$index',
        );
        await _tapTile(tester, next.first);
        await _tapTile(tester, next.second);
      }
      await tester.pump();

      expect(_key('match-completed'), findsOneWidget);
      expect(harness.best.saves, hasLength(1));
      expect(harness.best.saves.single.deckId, 'deck-1');
      expect(harness.best.saves.single.milliseconds, 1500);
      expect(
        tester.widget<Text>(_key('match-completed-time')).data,
        l10n.matchDurationSeconds('1,5'),
      );
      expect(harness.reviews.ratings, isEmpty, reason: 'Match не пишет FSRS');

      // Rebuild (изменение размера окна) не должен сохранять результат снова.
      tester.view.physicalSize = const Size(640, 480) * 2;
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(harness.best.saves, hasLength(1));
      expect(
        tester.widget<Text>(_key('match-completed-time')).data,
        l10n.matchDurationSeconds('1,5'),
      );
    });

    testWidgets('«Ещё раз» создаёт независимую игру без старого состояния', (
      WidgetTester tester,
    ) async {
      final FakeStopwatch watch = FakeStopwatch();
      final _Harness harness = await _pumpMatch(
        tester,
        deck: _deck(),
        stopwatch: watch,
      );
      final AppLocalizations l10n = l10nOf(tester);

      await _tapTile(tester, _pair(harness.game, 'card-0').first);
      watch.advance(const Duration(seconds: 2));
      await tester.pump(const Duration(milliseconds: 100));
      await _tapTile(tester, _pair(harness.game, 'card-0').second);
      for (var index = 1; index < 6; index++) {
        final ({int first, int second}) pair = _pair(
          harness.game,
          'card-$index',
        );
        await _tapTile(tester, pair.first);
        await _tapTile(tester, pair.second);
      }
      await tester.pump();
      expect(_key('match-completed'), findsOneWidget);

      await tester.tap(_key('match-restart'));
      await tester.pumpAndSettle();

      expect(find.text(l10n.matchProgress(0, 6)), findsOneWidget);
      expect(find.text(l10n.matchMoves(0)), findsOneWidget);
      expect(find.text(l10n.matchTimeSeconds('0,0')), findsOneWidget);
      expect(_builtTiles(tester), hasLength(12));
      expect(watch.elapsedMilliseconds, 0);

      // Новая игра начинается с чистого выбора: первый тап снова запускает часы.
      await _tapTile(tester, 0);
      expect(watch.isRunning, isTrue);
      expect(find.text(l10n.matchMoves(0)), findsOneWidget);
    });
  });

  group('SM-012 · таймер', () {
    testWidgets('rebuild не пересоздаёт часы и не сбрасывает время', (
      WidgetTester tester,
    ) async {
      final FakeStopwatch watch = FakeStopwatch();
      final _Harness harness = await _pumpMatch(
        tester,
        deck: _deck(),
        stopwatch: watch,
      );
      final AppLocalizations l10n = l10nOf(tester);

      await _tapTile(tester, harness.game.tiles.first.index);
      watch.advance(const Duration(seconds: 2));
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text(l10n.matchTimeSeconds('2,0')), findsOneWidget);

      tester.view.physicalSize = const Size(390, 844) * 2;
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(
        find.text(l10n.matchTimeSeconds('2,0')),
        findsOneWidget,
        reason: 'rebuild не перезапускает секундомер',
      );
      expect(watch.isRunning, isTrue);
    });

    testWidgets('возврат из фона пересчитывает реальное время, а не тики', (
      WidgetTester tester,
    ) async {
      final FakeStopwatch watch = FakeStopwatch();
      final _Harness harness = await _pumpMatch(
        tester,
        deck: _deck(),
        stopwatch: watch,
      );
      final AppLocalizations l10n = l10nOf(tester);

      await _tapTile(tester, harness.game.tiles.first.index);
      // Пока приложение в фоне, тики не приходят, но реальное время идёт.
      watch.advance(const Duration(seconds: 30));
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.text(l10n.matchTimeSeconds('30,0')), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 100));
      expect(
        find.text(l10n.matchTimeSeconds('30,0')),
        findsOneWidget,
        reason: 'два тика подряд не удваивают время',
      );
    });

    testWidgets('тики без реального времени не накручивают секундомер', (
      WidgetTester tester,
    ) async {
      final FakeStopwatch watch = FakeStopwatch();
      final _Harness harness = await _pumpMatch(
        tester,
        deck: _deck(),
        stopwatch: watch,
      );
      final AppLocalizations l10n = l10nOf(tester);

      await _tapTile(tester, harness.game.tiles.first.index);
      await tester.pump(const Duration(seconds: 2));

      expect(find.text(l10n.matchTimeSeconds('0,0')), findsOneWidget);
    });
  });

  group('SM-012 · защита от гонок событий', () {
    testWidgets('во время показа ошибки третий тап игнорируется', (
      WidgetTester tester,
    ) async {
      final _Harness harness = await _pumpMatch(tester, deck: _deck());
      final AppLocalizations l10n = l10nOf(tester);
      final MatchTile first = harness.game.tiles.first;
      final MatchTile second = harness.game.tiles.firstWhere(
        (MatchTile tile) => tile.cardId != first.cardId,
      );
      final MatchTile third = harness.game.tiles.firstWhere(
        (MatchTile tile) =>
            tile.index != first.index && tile.index != second.index,
      );
      final Color mint = AppColors.deckMintSurface(
        _schemeOf(tester, third.index),
      );

      await _tapTile(tester, first.index);
      await _tapTile(tester, second.index);
      expect(find.text(l10n.matchMoves(1)), findsOneWidget);

      // Пока показывается ошибка, новые тапы не открывают следующий выбор.
      await _tapTile(tester, third.index);
      expect(find.text(l10n.matchMoves(1)), findsOneWidget);
      expect(_faceColor(tester, third.index), isNot(mint));

      await tester.pump(const Duration(milliseconds: 600));
      expect(
        _faceColor(tester, third.index),
        isNot(mint),
        reason: 'тап во время ошибки не был применён задним числом',
      );

      await _tapTile(tester, third.index);
      expect(_faceColor(tester, third.index), mint);
    });

    testWidgets('callback прошлой игры не меняет счёт и время новой', (
      WidgetTester tester,
    ) async {
      final _GatedBestStore gated = _GatedBestStore();
      final FakeStopwatch watch = FakeStopwatch();
      final _Harness harness = await _pumpMatch(
        tester,
        deck: _deck(),
        stopwatch: watch,
        best: gated,
      );
      final AppLocalizations l10n = l10nOf(tester);

      await _tapTile(tester, _pair(harness.game, 'card-0').first);
      watch.advance(const Duration(milliseconds: 1500));
      await tester.pump(const Duration(milliseconds: 100));
      await _tapTile(tester, _pair(harness.game, 'card-0').second);
      for (var index = 1; index < 6; index++) {
        final ({int first, int second}) pair = _pair(
          harness.game,
          'card-$index',
        );
        await _tapTile(tester, pair.first);
        await _tapTile(tester, pair.second);
      }
      await tester.pump();
      expect(_key('match-completed'), findsOneWidget);
      expect(gated.saves, isEmpty, reason: 'запись рекорда ещё не завершена');

      await tester.tap(_key('match-restart'));
      await tester.pumpAndSettle();
      expect(find.text(l10n.matchProgress(0, 6)), findsOneWidget);
      expect(find.text(l10n.matchMoves(0)), findsOneWidget);
      expect(find.text(l10n.matchTimeSeconds('0,0')), findsOneWidget);

      // Поздний ответ хранилища прошлой игры не должен «оживить» её итог.
      gated.gate.complete();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(gated.saves, hasLength(1));
      expect(gated.bestByDeck['deck-1'], 1500);
      expect(find.text(l10n.matchProgress(0, 6)), findsOneWidget);
      expect(find.text(l10n.matchMoves(0)), findsOneWidget);
      expect(find.text(l10n.matchTimeSeconds('0,0')), findsOneWidget);
      expect(
        find.text(l10n.matchBest(l10n.matchDurationSeconds('1,5'))),
        findsOneWidget,
        reason: 'рекорд общий для колоды, но текущая игра остаётся новой',
      );
    });
  });

  // RM-10 / F-05: `unawaited(_reloadGame())` при «Ещё раз» не ловил ошибку
  // `cardsByDeck` — пользователь получал необработанную async-ошибку, а экран
  // оставался в состоянии «Мало карточек для пар». Контракт: ошибка чтения
  // обрабатывается тем же сообщением, что и первичная загрузка, и повтор
  // запускает новую игру; игровая механика и рекорд не меняются.
  group('RM-10 · ошибка повторного чтения колоды при «Ещё раз»', () {
    testWidgets(
      'ошибка обработана: сообщение вместо необработанного исключения',
      (WidgetTester tester) async {
        final FakeCardRepository cards = FakeCardRepository(cards: _deck());
        final _Harness harness = await _pumpMatch(
          tester,
          deck: _deck(),
          cards: cards,
        );
        final AppLocalizations l10n = l10nOf(tester);

        await _completeGame(tester, harness);
        expect(_key('match-completed'), findsOneWidget);

        cards.cardsByDeckError = StateError('boom: колода недоступна');
        await tester.tap(_key('match-restart'));
        await tester.pumpAndSettle();

        expect(
          tester.takeException(),
          isNull,
          reason: 'ошибка повторного чтения не должна всплывать необработанной',
        );
        expect(find.byType(ReviewLoadErrorView), findsOneWidget);
        expect(find.text(l10n.reviewLoadError), findsOneWidget);
        expect(find.byType(GridView), findsNothing);
        expect(_key('match-completed'), findsNothing);
      },
    );

    testWidgets(
      'повтор после сбоя запускает новую игру, рекорд не дублируется',
      (WidgetTester tester) async {
        final FakeCardRepository cards = FakeCardRepository(cards: _deck());
        final _Harness harness = await _pumpMatch(
          tester,
          deck: _deck(),
          cards: cards,
        );
        final AppLocalizations l10n = l10nOf(tester);

        await _completeGame(tester, harness);
        expect(harness.best.saves, hasLength(1));

        cards.cardsByDeckError = StateError('boom: колода недоступна');
        await tester.tap(_key('match-restart'));
        await tester.pumpAndSettle();
        expect(find.byType(ReviewLoadErrorView), findsOneWidget);

        cards.cardsByDeckError = null;
        await tester.tap(find.text(l10n.retry));
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        expect(find.byType(ReviewLoadErrorView), findsNothing);
        expect(find.byType(GridView), findsOneWidget);
        expect(find.text(l10n.matchProgress(0, 6)), findsOneWidget);
        expect(find.text(l10n.matchMoves(0)), findsOneWidget);
        expect(find.text(l10n.matchTimeSeconds('0,0')), findsOneWidget);
        expect(_builtTiles(tester), hasLength(12));
        expect(
          harness.best.saves,
          hasLength(1),
          reason: 'сбой чтения не пишет рекорд повторно',
        );
        expect(harness.reviews.ratings, isEmpty, reason: 'Match не пишет FSRS');
      },
    );

    testWidgets(
      'пока ошибка сохраняется, повтор не падает и остаётся на экране',
      (WidgetTester tester) async {
        final FakeCardRepository cards = FakeCardRepository(cards: _deck());
        final _Harness harness = await _pumpMatch(
          tester,
          deck: _deck(),
          cards: cards,
        );
        final AppLocalizations l10n = l10nOf(tester);

        await _completeGame(tester, harness);
        cards.cardsByDeckError = StateError('boom: колода недоступна');
        await tester.tap(_key('match-restart'));
        await tester.pumpAndSettle();

        for (var attempt = 0; attempt < 2; attempt++) {
          await tester.tap(find.text(l10n.retry));
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          expect(find.byType(ReviewLoadErrorView), findsOneWidget);
          expect(find.text(l10n.reviewLoadError), findsOneWidget);
        }

        cards.cardsByDeckError = null;
        await tester.tap(find.text(l10n.retry));
        await tester.pumpAndSettle();
        expect(find.byType(GridView), findsOneWidget);
        expect(_builtTiles(tester), hasLength(12));
      },
    );
  });
}
