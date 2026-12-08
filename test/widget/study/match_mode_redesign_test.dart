// REDESIGN-17 · Wave 3 · этап Match (CF-17) — RED-контракт целевого поведения.
//
// Проверяется не факт существования виджетов, а поведение экрана «Подбор пар»:
// общая Study-шапка/сцена (без пустоты над содержимым), адаптивная сетка пар
// (минимум две колонки на телефоне, в том числе на 360 × 150 %), компактная
// статистика, соответствующая реальному состоянию игры, механика выбора и
// совпадения пар, прокрутка с клампом после удаления пары, отмена таймеров
// (ошибки, тика) при завершении, выходе и уничтожении экрана, завершение на
// тёплой сцене с панелью и сохранением `match-*`-ключей.
//
// До реализации файл падает по утверждениям: используется
// `ReviewSessionAppBar` вместо `ClassicStudyAppBar`, тело живёт на чужой
// геометрии с вертикальным центрированием и без `StudyScene`, сетка на
// 360 × 150 % одноколоночная, у `GridView` нет контроллера (нет клампа),
// статистика на старых плашках, панель завершения без Manrope/mint, а таймер
// ошибки не отменяется в `dispose` (остаётся pending).
library;

import 'dart:ui' as ui;

import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart' hide Card;

import 'package:tezo/domain/cards/card.dart';
import 'package:tezo/domain/study/match_game.dart';
import 'package:tezo/l10n/app_localizations.dart';
import 'package:tezo/ui/review/classic/classic_study_app_bar.dart';
import 'package:tezo/ui/review/classic/classic_study_theme.dart';
import 'package:tezo/ui/review/review_chrome.dart';
import 'package:tezo/ui/study/match_screen.dart';
import 'package:tezo/ui/study/study_session_chrome.dart';
import 'package:tezo/ui/theme/app_tokens.dart';

import '../../helpers/decks_fakes.dart';
import '../../helpers/pump_app.dart';
import '../../helpers/review_fakes.dart';
import '../../helpers/test_fonts.dart';

/// Пара карточек «Понятие N» / «Определение N» — самые длинные слова
/// («Определение») проверяют переносы на узких плитках.
List<Card> _cards({int count = 6}) {
  return <Card>[
    for (int index = 0; index < count; index++)
      makeCard(
        id: 'card-$index',
        deckId: 'deck-1',
        front: 'Понятие ${index + 1}',
        back: 'Определение ${index + 1}',
        createdAt: DateTime.utc(2026, 12, 4),
        updatedAt: DateTime.utc(2026, 12, 4),
      ),
  ];
}

/// Тестовые часы игры: `tester.pump()` двигает `Timer`, но не настенный
/// `Stopwatch`, поэтому время проверяется явным `advance`.
class _FakeStopwatch extends Stopwatch {
  Duration _elapsed = Duration.zero;
  bool _running = false;

  void advance(Duration value) {
    if (_running) _elapsed += value;
  }

  @override
  Duration get elapsed => _elapsed;

  @override
  int get elapsedMilliseconds => _elapsed.inMilliseconds;

  @override
  void start() {
    _running = true;
  }

  @override
  void stop() {
    _running = false;
  }

  @override
  void reset() {
    _elapsed = Duration.zero;
  }

  @override
  bool get isRunning => _running;
}

class _Harness {
  const _Harness({
    required this.cards,
    required this.game,
    required this.reviews,
    required this.best,
  });

  final List<Card> cards;
  final MatchGame game;
  final FakeReviewRepository reviews;
  final FakeMatchBestStore best;
}

Finder _key(String value) => find.byKey(ValueKey<String>(value));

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

Future<_Harness> _pumpMatch(
  WidgetTester tester, {
  List<Card>? deck,
  Size size = const Size(390, 844),
  double textScale = 1,
  Map<String, int>? bestByDeck,
}) async {
  final List<Card> cards = deck ?? _cards();
  final FakeReviewRepository reviews = FakeReviewRepository();
  if (cards.isNotEmpty) reviews.previousCard = cards.first;
  final FakeMatchBestStore best = FakeMatchBestStore(
    bestByDeck: bestByDeck ?? <String, int>{'deck-1': 5000},
  );
  _setView(tester, size: size, textScale: textScale);
  await tester.pumpWidget(
    appWithRouter(
      overrides: decksOverrides(
        deckRepository: FakeDeckRepository(),
        cardRepository: FakeCardRepository(cards: cards),
        reviewRepository: reviews,
        matchBestStore: best,
      ),
      routes: decksRoutes(),
      initialLocation: '/decks/deck-1/match',
    ),
  );
  await tester.pumpAndSettle();
  return _Harness(
    cards: cards,
    game: MatchGame.build(cards: cards, seed: 0),
    reviews: reviews,
    best: best,
  );
}

/// Экран открыт поверх главной: нужен стек, чтобы проверить выход с отменой
/// таймеров (крестик → диалог → pop).
Future<_Harness> _pumpMatchOverHome(
  WidgetTester tester, {
  List<Card>? deck,
  Size size = const Size(390, 844),
  Stopwatch? stopwatch,
}) async {
  final List<Card> cards = deck ?? _cards();
  final FakeReviewRepository reviews = FakeReviewRepository();
  if (cards.isNotEmpty) reviews.previousCard = cards.first;
  final FakeMatchBestStore best = FakeMatchBestStore(
    bestByDeck: <String, int>{'deck-1': 5000},
  );
  _setView(tester, size: size, textScale: 1);
  await tester.pumpWidget(
    appWithRouter(
      overrides: decksOverrides(
        deckRepository: FakeDeckRepository(),
        cardRepository: FakeCardRepository(cards: cards),
        reviewRepository: reviews,
        matchBestStore: best,
      ),
      routes: <GoRoute>[
        GoRoute(
          path: '/',
          builder: (BuildContext context, GoRouterState state) =>
              const Scaffold(body: Center(child: Text('home'))),
        ),
        GoRoute(
          path: '/decks/deck-1/match',
          builder: (BuildContext context, GoRouterState state) =>
              MatchScreen(deckId: 'deck-1', stopwatch: stopwatch),
        ),
      ],
      initialLocation: '/',
    ),
  );
  await tester.pumpAndSettle();
  GoRouter.of(tester.element(find.text('home'))).push('/decks/deck-1/match');
  await tester.pumpAndSettle();
  return _Harness(
    cards: cards,
    game: MatchGame.build(cards: cards, seed: 0),
    reviews: reviews,
    best: best,
  );
}

/// Индексы плиток в порядке построения сетки (порядок детей `GridView`).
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

int _columns(WidgetTester tester) {
  final GridView grid = tester.widget<GridView>(find.byType(GridView));
  final SliverGridDelegateWithFixedCrossAxisCount delegate =
      grid.gridDelegate as SliverGridDelegateWithFixedCrossAxisCount;
  return delegate.crossAxisCount;
}

({int first, int second}) _pair(_Harness harness, int cardIndex) {
  final String cardId = harness.cards[cardIndex].id;
  final List<MatchTile> tiles = harness.game.tiles
      .where((MatchTile tile) => tile.cardId == cardId)
      .toList();
  expect(tiles, hasLength(2));
  return (first: tiles[0].index, second: tiles[1].index);
}

({int first, int second}) _mismatchPair(_Harness harness) {
  final MatchTile first = harness.game.tiles.first;
  final MatchTile second = harness.game.tiles.firstWhere(
    (MatchTile tile) => tile.cardId != first.cardId,
  );
  return (first: first.index, second: second.index);
}

Future<void> _scrollToTile(WidgetTester tester, int index) async {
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
}

Future<void> _tapTile(WidgetTester tester, int index) async {
  await _scrollToTile(tester, index);
  final Finder finder = _key('match-tile-$index');
  expect(finder, findsOneWidget, reason: 'плитка $index должна быть в дереве');
  await tester.tap(finder);
  await tester.pump();
}

Future<void> _matchPair(
  WidgetTester tester,
  _Harness harness,
  int cardIndex,
) async {
  final ({int first, int second}) pair = _pair(harness, cardIndex);
  await _tapTile(tester, pair.first);
  await _tapTile(tester, pair.second);
}

Color _faceColor(WidgetTester tester, int index) {
  final AnimatedContainer face = tester.widget<AnimatedContainer>(
    _key('match-tile-face-$index'),
  );
  final Decoration? decoration = face.decoration;
  expect(decoration, isA<BoxDecoration>());
  final Color? color = (decoration! as BoxDecoration).color;
  expect(color, isNotNull);
  return color!;
}

ColorScheme _schemeOf(WidgetTester tester, int index) =>
    Theme.of(tester.element(_key('match-tile-face-$index'))).colorScheme;

/// Строки, реально занятые текстом плитки (по позициям каретки).
List<String> _textLines(WidgetTester tester, Finder tile) {
  final RenderParagraph paragraph = tester.renderObject<RenderParagraph>(
    find.descendant(of: tile, matching: find.byType(RichText)).first,
  );
  final String text = paragraph.text.toPlainText();
  final List<String> lines = <String>[];
  final StringBuffer current = StringBuffer();
  double? lineTop;
  for (var offset = 0; offset < text.length; offset++) {
    final Offset caret = paragraph.getOffsetForCaret(
      TextPosition(offset: offset),
      Rect.zero,
    );
    if (lineTop != null && (caret.dy - lineTop).abs() > 1) {
      lines.add(current.toString());
      current.clear();
    }
    lineTop = caret.dy;
    current.write(text[offset]);
  }
  if (current.isNotEmpty) lines.add(current.toString());
  return lines;
}

/// Число строк, реально занятых текстом [textFinder].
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

void main() {
  setUpAll(loadTestFonts);

  group('CF-17 · Match: Study-каркас', () {
    testWidgets('использует общую Study-шапку и сцену', (
      WidgetTester tester,
    ) async {
      await _pumpMatch(tester);

      expect(find.byType(ClassicStudyAppBar), findsOneWidget);
      expect(
        find.byType(ReviewSessionAppBar),
        findsNothing,
        reason: 'старая шапка сессии не используется',
      );
      expect(_key('study-scene'), findsOneWidget);
      expect(find.byType(StudyProgressBar), findsNothing);
      expect(find.byType(StudyWorkspace), findsNothing);
      expect(find.byType(StudyFooterAction), findsNothing);

      final BuildContext context = tester.element(find.byType(Scaffold).first);
      expect(
        tester.widget<Scaffold>(find.byType(Scaffold).first).backgroundColor,
        ClassicStudyTheme.canvas(context),
        reason: 'тёплый canvas Study вместо холодной поверхности',
      );
    });

    testWidgets('основное содержимое начинается под шапкой — нет пустоты', (
      WidgetTester tester,
    ) async {
      await _pumpMatch(tester);

      final Rect header = tester.getRect(find.byType(ClassicStudyAppBar));
      final Rect stats = tester.getRect(_key('match-stats'));
      expect(
        stats.top - header.bottom,
        lessThanOrEqualTo(32),
        reason: 'сцена прижимает содержимое к шапке (12–20 px), не центрирует',
      );
      final List<int> built = _builtTiles(tester);
      expect(built, isNotEmpty);
      final Rect firstTile = tester.getRect(_key('match-tile-${built.first}'));
      expect(
        firstTile.top - stats.bottom,
        inInclusiveRange(0, 32),
        reason: 'сетка идёт сразу за статистикой',
      );
      expect(
        firstTile.top,
        lessThan(844 * 0.4),
        reason: 'первая плитка в верхней трети экрана',
      );
    });

    testWidgets('шапка: заголовок и выход, без счётчика и прогресса', (
      WidgetTester tester,
    ) async {
      await _pumpMatch(tester);
      final AppLocalizations l10n = l10nOf(tester);

      expect(find.text(l10n.matchTitle), findsOneWidget);
      expect(_key('review-title'), findsOneWidget);
      expect(_key('review-close'), findsOneWidget);
      expect(_key('review-counter'), findsNothing);
      expect(_key('review-undo'), findsNothing);
      expect(_key('review-why'), findsNothing);
      expect(_key('match-progress'), findsOneWidget);
    });
  });

  group('CF-17 · Match: адаптивная сетка', () {
    final List<({Size size, double scale})> phones =
        <({Size size, double scale})>[
          (size: const Size(360, 800), scale: 1),
          (size: const Size(360, 800), scale: 1.3),
          (size: const Size(360, 800), scale: 1.5),
          (size: const Size(390, 844), scale: 1),
          (size: const Size(430, 932), scale: 1),
        ];
    for (final ({Size size, double scale}) item in phones) {
      testWidgets(
        '${item.size.width.toInt()}×${item.size.height.toInt()} @ ${item.scale * 100} %: '
        'две колонки',
        (WidgetTester tester) async {
          await _pumpMatch(tester, size: item.size, textScale: item.scale);
          expect(
            _columns(tester),
            2,
            reason: 'на телефоне минимум две колонки при любом масштабе',
          );
        },
      );
    }

    testWidgets('360×150 %: две колонки не превращают плитки в узкие', (
      WidgetTester tester,
    ) async {
      await _pumpMatch(tester, size: const Size(360, 800), textScale: 1.5);
      expect(tester.takeException(), isNull);
      expect(_columns(tester), 2);

      final List<int> built = _builtTiles(tester);
      expect(built.length, greaterThanOrEqualTo(4));
      final Finder first = _key('match-tile-${built.first}');
      expect(
        MediaQuery.textScalerOf(tester.element(first)).scale(14),
        closeTo(21, 0.01),
        reason: 'пользовательский масштаб текста не уменьшается',
      );
      for (final int index in built.take(4)) {
        final Finder tile = _key('match-tile-$index');
        final Rect rect = tester.getRect(tile);
        expect(
          rect.width,
          greaterThanOrEqualTo(140),
          reason: 'плитка шире 140 px — слово «Определение» остаётся целым',
        );
        expect(rect.height, inInclusiveRange(120, 170));
        expect(
          _lineCount(tester, tile),
          lessThanOrEqualTo(2),
          reason: 'текст плитки в 1–2 строки, без посимвольного разрыва',
        );
        final RegExp wholeWord = RegExp(
          r'^(?:(?:Понятие|Определение)(?: \d+)?|\d+)$',
        );
        for (final String line in _textLines(tester, tile)) {
          expect(
            wholeWord.hasMatch(line.trim()),
            isTrue,
            reason: 'слово не рвётся посередине: «$line»',
          );
        }
        for (final Text text in tester.widgetList<Text>(
          find.descendant(of: tile, matching: find.byType(Text)),
        )) {
          expect(
            text.overflow,
            isNot(TextOverflow.ellipsis),
            reason: 'без многоточия: текст переносится',
          );
        }
      }
    });

    testWidgets('390/430: первые две плитки в одном ряду, третья ниже', (
      WidgetTester tester,
    ) async {
      for (final Size size in <Size>[
        const Size(390, 844),
        const Size(430, 932),
      ]) {
        await _pumpMatch(tester, size: size);
        final List<int> built = _builtTiles(tester);
        expect(built.length, greaterThanOrEqualTo(3));
        final Rect a = tester.getRect(_key('match-tile-${built[0]}'));
        final Rect b = tester.getRect(_key('match-tile-${built[1]}'));
        final Rect c = tester.getRect(_key('match-tile-${built[2]}'));
        expect(a.top, closeTo(b.top, 0.5));
        expect(a.left, lessThan(b.left));
        expect(c.top, greaterThan(a.top));
        expect(tester.takeException(), isNull);
      }
    });

    testWidgets('800×600: колонка Study 768, четыре колонки, плитка ≤ 170', (
      WidgetTester tester,
    ) async {
      await _pumpMatch(tester, size: const Size(800, 600));
      expect(
        tester.getSize(find.byType(GridView)).width,
        closeTo(768, 1),
        reason: '800 − 32 = колонка сцены Classic',
      );
      expect(_columns(tester), 4);
      final int index = _builtTiles(tester).first;
      final Rect tile = tester.getRect(_key('match-tile-$index'));
      expect(tile.height, lessThanOrEqualTo(170));
      expect(tile.width, greaterThanOrEqualTo(160));
      expect(tester.takeException(), isNull);
    });

    testWidgets('1280×800: колонка 880, 4–6 колонок, плитка ≤ 170', (
      WidgetTester tester,
    ) async {
      await _pumpMatch(tester, size: const Size(1280, 800));
      expect(
        tester.getSize(find.byType(GridView)).width,
        closeTo(880, 1),
        reason: 'колонка сцены Classic ≤ 880',
      );
      expect(_columns(tester), inInclusiveRange(4, 6));
      final int index = _builtTiles(tester).first;
      final Rect tile = tester.getRect(_key('match-tile-$index'));
      expect(tile.height, lessThanOrEqualTo(170));
      expect(tester.takeException(), isNull);
    });
  });

  group('CF-17 · Match: механика и статистика', () {
    testWidgets('стартовая статистика соответствует началу игры', (
      WidgetTester tester,
    ) async {
      await _pumpMatch(tester);
      final AppLocalizations l10n = l10nOf(tester);

      expect(find.text(l10n.matchProgress(0, 6)), findsOneWidget);
      expect(find.text(l10n.matchMoves(0)), findsOneWidget);
      expect(find.text(l10n.matchTimeSeconds('0,0')), findsOneWidget);
      expect(find.text(l10n.matchBest('5,0 с')), findsOneWidget);
    });

    testWidgets('первый тап выбирает плитку, но не считает ход', (
      WidgetTester tester,
    ) async {
      final _Harness harness = await _pumpMatch(tester);
      final AppLocalizations l10n = l10nOf(tester);
      final int index = harness.game.tiles.first.index;

      await _tapTile(tester, index);
      expect(
        _faceColor(tester, index),
        AppColors.deckMintSurface(_schemeOf(tester, index)),
        reason: 'выбранная плитка — mint-тинт',
      );
      expect(find.text(l10n.matchMoves(0)), findsOneWidget);
      expect(find.text(l10n.matchProgress(0, 6)), findsOneWidget);
    });

    testWidgets('второй тап по паре: совпадение, удаление и статистика', (
      WidgetTester tester,
    ) async {
      final _Harness harness = await _pumpMatch(tester);
      final AppLocalizations l10n = l10nOf(tester);
      final ({int first, int second}) pair = _pair(harness, 0);

      await _tapTile(tester, pair.first);
      await _tapTile(tester, pair.second);

      expect(_key('match-tile-${pair.first}'), findsNothing);
      expect(_key('match-tile-${pair.second}'), findsNothing);
      expect(find.text(l10n.matchProgress(1, 6)), findsOneWidget);
      expect(find.text(l10n.matchMoves(1)), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('несовпадение: плитки остаются, ход растёт, ошибка гаснет', (
      WidgetTester tester,
    ) async {
      final _Harness harness = await _pumpMatch(tester);
      final AppLocalizations l10n = l10nOf(tester);
      final ({int first, int second}) pair = _mismatchPair(harness);

      await _tapTile(tester, pair.first);
      await _tapTile(tester, pair.second);
      final ColorScheme scheme = _schemeOf(tester, pair.first);
      expect(_faceColor(tester, pair.first), scheme.errorContainer);
      expect(_faceColor(tester, pair.second), scheme.errorContainer);
      expect(find.text(l10n.matchMoves(1)), findsOneWidget);
      expect(find.text(l10n.matchProgress(0, 6)), findsOneWidget);

      await tester.pump(const Duration(milliseconds: 600));
      expect(tester.takeException(), isNull);
      expect(_key('match-tile-${pair.first}'), findsOneWidget);
      expect(_key('match-tile-${pair.second}'), findsOneWidget);
      expect(
        _faceColor(tester, pair.first),
        isNot(scheme.errorContainer),
        reason: 'после 450 мс подсветка ошибки снимается',
      );

      // После снятия ошибки плитка снова выбирается.
      await _tapTile(tester, pair.first);
      expect(
        _faceColor(tester, pair.first),
        AppColors.deckMintSurface(_schemeOf(tester, pair.first)),
      );
    });

    testWidgets('повторный тап по той же плитке снимает выбор', (
      WidgetTester tester,
    ) async {
      final _Harness harness = await _pumpMatch(tester);
      final AppLocalizations l10n = l10nOf(tester);
      final int index = harness.game.tiles.first.index;

      await _tapTile(tester, index);
      await _tapTile(tester, index);

      expect(
        _faceColor(tester, index),
        isNot(AppColors.deckMintSurface(_schemeOf(tester, index))),
        reason: 'плитка не выбрана дважды',
      );
      expect(find.text(l10n.matchMoves(0)), findsOneWidget);
      expect(find.text(l10n.matchProgress(0, 6)), findsOneWidget);
    });

    testWidgets('уже сопоставленная пара недоступна для повторного выбора', (
      WidgetTester tester,
    ) async {
      final _Harness harness = await _pumpMatch(tester);
      final AppLocalizations l10n = l10nOf(tester);
      final ({int first, int second}) pair = _pair(harness, 0);

      await _matchPair(tester, harness, 0);
      expect(_key('match-tile-${pair.first}'), findsNothing);
      expect(_key('match-tile-${pair.second}'), findsNothing);

      // Выбор другой плитки не меняет найденную пару и не возвращает её.
      final int other = harness.game.tiles
          .firstWhere(
            (MatchTile tile) =>
                tile.index != pair.first && tile.index != pair.second,
          )
          .index;
      await _tapTile(tester, other);
      expect(find.text(l10n.matchProgress(1, 6)), findsOneWidget);
      expect(find.text(l10n.matchMoves(1)), findsOneWidget);
      expect(_key('match-tile-${pair.first}'), findsNothing);
    });

    testWidgets('статистика отражает последовательные ходы', (
      WidgetTester tester,
    ) async {
      final _Harness harness = await _pumpMatch(tester);
      final AppLocalizations l10n = l10nOf(tester);

      final ({int first, int second}) mismatch = _mismatchPair(harness);
      await _tapTile(tester, mismatch.first);
      await _tapTile(tester, mismatch.second);
      expect(find.text(l10n.matchProgress(0, 6)), findsOneWidget);
      expect(find.text(l10n.matchMoves(1)), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 600));

      await _matchPair(tester, harness, 2);
      expect(find.text(l10n.matchProgress(1, 6)), findsOneWidget);
      expect(find.text(l10n.matchMoves(2)), findsOneWidget);
    });

    testWidgets('все пары: завершение, «Ещё раз» и «Готово»', (
      WidgetTester tester,
    ) async {
      final _Harness harness = await _pumpMatch(tester);
      final AppLocalizations l10n = l10nOf(tester);

      for (int index = 0; index < 6; index++) {
        await _matchPair(tester, harness, index);
      }
      await tester.pump();

      expect(
        find.byType(ClassicStudyAppBar),
        findsNothing,
        reason: 'на завершении шапка скрыта',
      );
      expect(
        find.byType(ReviewSessionAppBar),
        findsNothing,
        reason: 'старая шапка сессии не остаётся на итогах',
      );
      expect(find.byType(AppBar), findsNothing);
      expect(_key('study-scene'), findsOneWidget);
      expect(find.byType(GridView), findsNothing);
      expect(_key('match-completed'), findsOneWidget);
      expect(find.text(l10n.matchCompletedTitle), findsOneWidget);
      expect(_key('match-best-result'), findsOneWidget);
      expect(_key('match-restart'), findsOneWidget);
      expect(_key('match-done'), findsOneWidget);
      expect(_key('match-completed-time'), findsOneWidget);
      expect(harness.reviews.ratings, isEmpty, reason: 'пары не пишут FSRS');
      expect(harness.best.saves, hasLength(1));
      expect(harness.best.saves.single.deckId, 'deck-1');

      await tester.tap(_key('match-restart'));
      await tester.pumpAndSettle();

      expect(find.byType(ClassicStudyAppBar), findsOneWidget);
      expect(find.byType(GridView), findsOneWidget);
      expect(find.text(l10n.matchProgress(0, 6)), findsOneWidget);
      expect(find.text(l10n.matchMoves(0)), findsOneWidget);
      expect(find.text(l10n.matchTimeSeconds('0,0')), findsOneWidget);
      expect(_builtTiles(tester), isNotEmpty);
    });

    testWidgets('меньше 6 карточек — пустое состояние и «Назад»', (
      WidgetTester tester,
    ) async {
      await _pumpMatch(tester, deck: _cards(count: 5));
      final AppLocalizations l10n = l10nOf(tester);

      expect(find.byType(ReviewEmptyView), findsOneWidget);
      expect(find.text(l10n.matchEmptyTitle), findsOneWidget);
      expect(find.byType(GridView), findsNothing);
    });

    testWidgets('ошибка загрузки: повтор читает колоду снова', (
      WidgetTester tester,
    ) async {
      final FakeCardRepository cards = FakeCardRepository(cards: _cards())
        ..cardsByDeckError = StateError('boom');
      final FakeMatchBestStore best = FakeMatchBestStore(
        bestByDeck: <String, int>{'deck-1': 5000},
      );
      _setView(tester, size: const Size(390, 844), textScale: 1);
      await tester.pumpWidget(
        appWithRouter(
          overrides: decksOverrides(
            deckRepository: FakeDeckRepository(),
            cardRepository: cards,
            matchBestStore: best,
          ),
          routes: decksRoutes(),
          initialLocation: '/decks/deck-1/match',
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(ReviewLoadErrorView), findsOneWidget);

      cards.cardsByDeckError = null;
      await tester.tap(find.text(l10nOf(tester).retry));
      await tester.pumpAndSettle();
      expect(find.byType(GridView), findsOneWidget);
    });
  });

  group('CF-17 · Match: прокрутка и кламп', () {
    testWidgets('плитки доступны после прокрутки вниз', (
      WidgetTester tester,
    ) async {
      final _Harness harness = await _pumpMatch(
        tester,
        size: const Size(360, 800),
      );
      final GridView grid = tester.widget<GridView>(find.byType(GridView));
      expect(
        grid.controller,
        isNotNull,
        reason: 'прокруткой управляет экран — нужен кламп после удаления пары',
      );

      await tester.drag(find.byType(GridView), const Offset(0, -600));
      await tester.pump();
      expect(grid.controller!.offset, greaterThan(0));

      final int last = harness.game.tiles.last.index;
      await _scrollToTile(tester, last);
      await tester.pump();
      await tester.tap(_key('match-tile-$last'));
      await tester.pump();
      expect(
        _faceColor(tester, last),
        AppColors.deckMintSurface(_schemeOf(tester, last)),
        reason: 'последняя плитка доступна и выбирается после прокрутки',
      );
    });

    testWidgets('после найденной пары offset не превышает maxScrollExtent', (
      WidgetTester tester,
    ) async {
      final _Harness harness = await _pumpMatch(
        tester,
        size: const Size(390, 844),
      );
      final GridView grid = tester.widget<GridView>(find.byType(GridView));
      final ScrollController controller = grid.controller!;

      // Нижняя пара seed 0 — плитки 10 и 11 (ряд «Понятие 2 / Определение 2»).
      final ({int first, int second}) pair = _pair(harness, 1);
      expect(pair.first, 10);
      expect(pair.second, 11);

      await tester.drag(find.byType(GridView), const Offset(0, -2000));
      await tester.pump();
      final double maxBefore = controller.position.maxScrollExtent;
      expect(controller.offset, closeTo(maxBefore, 1));

      await tester.tap(_key('match-tile-${pair.first}'));
      await tester.pump();
      await tester.tap(_key('match-tile-${pair.second}'));
      await tester.pump();
      await tester.pump();

      final double maxAfter = controller.position.maxScrollExtent;
      expect(
        maxAfter,
        lessThan(maxBefore),
        reason: 'удалённая пара уменьшила содержимое сетки',
      );
      expect(
        controller.offset,
        lessThanOrEqualTo(maxAfter + 0.5),
        reason: 'post-frame кламп после удаления пары',
      );
      expect(controller.offset, greaterThanOrEqualTo(0));
      expect(tester.takeException(), isNull);
    });

    testWidgets('изменение высоты окна: offset клампится к новому максимуму', (
      WidgetTester tester,
    ) async {
      await _pumpMatch(tester, size: const Size(360, 800));
      final GridView grid = tester.widget<GridView>(find.byType(GridView));
      final ScrollController controller = grid.controller!;
      await tester.drag(find.byType(GridView), const Offset(0, -2000));
      await tester.pump();
      expect(controller.offset, greaterThan(0));

      tester.view.physicalSize = const Size(360, 1000) * 2;
      await tester.pump();
      await tester.pump();

      expect(
        controller.offset,
        lessThanOrEqualTo(controller.position.maxScrollExtent + 0.5),
        reason: 'после роста окна максимум прокрутки меньше',
      );
      expect(tester.takeException(), isNull);
    });
  });

  group('CF-17 · Match: таймеры', () {
    testWidgets('таймер ошибки отменяется при уничтожении экрана', (
      WidgetTester tester,
    ) async {
      final _Harness harness = await _pumpMatch(tester);
      final ({int first, int second}) pair = _mismatchPair(harness);
      await _tapTile(tester, pair.first);
      await _tapTile(tester, pair.second);
      expect(
        _faceColor(tester, pair.first),
        _schemeOf(tester, pair.first).errorContainer,
      );

      // Уничтожаем экран раньше 450 мс: незакрытый Timer — падение теста.
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    });

    testWidgets('таймер ошибки не срабатывает после уничтожения экрана', (
      WidgetTester tester,
    ) async {
      final _Harness harness = await _pumpMatch(tester);
      final ({int first, int second}) pair = _mismatchPair(harness);
      await _tapTile(tester, pair.first);
      await _tapTile(tester, pair.second);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(seconds: 1));
      expect(tester.takeException(), isNull);
    });

    testWidgets('тик отменяется при уничтожении экрана', (
      WidgetTester tester,
    ) async {
      final _Harness harness = await _pumpMatch(tester);
      await _tapTile(tester, harness.game.tiles.first.index);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      expect(tester.takeException(), isNull);
    });

    testWidgets('тик отменяется при завершении игры', (
      WidgetTester tester,
    ) async {
      final _Harness harness = await _pumpMatch(tester);
      for (int index = 0; index < 6; index++) {
        await _matchPair(tester, harness, index);
      }
      await tester.pump();
      expect(_key('match-completed'), findsOneWidget);
      // Если тик не отменён, pending periodic Timer упадёт на teardown.
    });

    testWidgets('тик отменяется при выходе из игры', (
      WidgetTester tester,
    ) async {
      final _FakeStopwatch watch = _FakeStopwatch();
      final _Harness harness = await _pumpMatchOverHome(
        tester,
        stopwatch: watch,
      );
      await _tapTile(tester, harness.game.tiles.first.index);
      expect(watch.isRunning, isTrue);

      await tester.tap(_key('review-close'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.tap(_key('review-exit-confirm'));
      await tester.pumpAndSettle();

      expect(find.byType(MatchScreen), findsNothing);
      expect(find.text('home'), findsOneWidget);
      expect(watch.isRunning, isFalse, reason: 'выход останавливает часы игры');
    });

    testWidgets('время идёт с первого тапа и замирает на завершении', (
      WidgetTester tester,
    ) async {
      final _FakeStopwatch watch = _FakeStopwatch();
      final _Harness harness = await _pumpMatchOverHome(
        tester,
        stopwatch: watch,
      );
      final AppLocalizations l10n = l10nOf(tester);
      expect(watch.isRunning, isFalse, reason: 'до первого тапа часы стоят');

      final ({int first, int second}) pair = _pair(harness, 0);
      await _tapTile(tester, pair.first);
      expect(watch.isRunning, isTrue);

      watch.advance(const Duration(milliseconds: 1200));
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text(l10n.matchTimeSeconds('1,2')), findsOneWidget);

      await _tapTile(tester, pair.second);
      for (int index = 1; index < 6; index++) {
        await _matchPair(tester, harness, index);
      }
      await tester.pump();

      expect(watch.isRunning, isFalse, reason: 'завершение останавливает часы');
      expect(tester.widget<Text>(_key('match-completed-time')).data, '1,2 с');

      watch.advance(const Duration(seconds: 5));
      await tester.pump(const Duration(milliseconds: 200));
      expect(
        tester.widget<Text>(_key('match-completed-time')).data,
        '1,2 с',
        reason: 'после завершения время не тикает',
      );
    });

    testWidgets('на завершении время не тикает', (WidgetTester tester) async {
      final _Harness harness = await _pumpMatch(tester);
      for (int index = 0; index < 6; index++) {
        await _matchPair(tester, harness, index);
      }
      await tester.pump();
      final String before = tester
          .widget<Text>(_key('match-completed-time'))
          .data!;

      await tester.pump(const Duration(seconds: 2));
      final String after = tester
          .widget<Text>(_key('match-completed-time'))
          .data!;
      expect(after, before, reason: 'Stopwatch остановлен на завершении');
    });
  });
}
