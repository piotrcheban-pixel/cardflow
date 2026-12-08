// Общий harness экрана «Подбор пар» для тестов RM-14 (F-12) и TG-10/TG-11.
//
// Зачем отдельный файл: RM-14 проверяет работу тика таймера, TG-10/TG-11 —
// адаптивность на 1536×1152 и 320×720. Обоим нужен один и тот же экран с
// фейковым data-слоем, реальными шрифтами и управляемым размером окна, но
// у SM-012 (`match_session_contract_test`) и CF-17
// (`match_mode_redesign_test`) harness встроен в файл. Здесь он вынесен, чтобы
// новые проверки не копировали обвязку и не расходились с ней.
library;

import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter/services.dart' show ByteData, FontLoader;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart' hide Card;

import 'package:tezo/domain/cards/card.dart';
import 'package:tezo/domain/study/match_game.dart';
import 'package:tezo/l10n/app_localizations.dart';
import 'package:tezo/ui/study/match_screen.dart';
import 'package:tezo/ui/theme/app_theme.dart';

import 'decks_fakes.dart';
import 'pump_app.dart';
import 'review_fakes.dart';

/// Колода из [count] пар с самыми длинными русскими словами («Определение»):
/// на них `MatchGridMetrics.fitFontSize` действительно уменьшает кегль.
List<Card> matchCards({int count = 6}) {
  return <Card>[
    for (int index = 0; index < count; index++)
      makeCard(
        id: 'card-$index',
        deckId: 'deck-1',
        front: 'Понятие ${index + 1}',
        back: 'Определение ${index + 1}',
      ),
  ];
}

/// Ожидаемая игра для [cards] при seed = 0 (совпадает с экраном).
MatchGame matchGameFor(List<Card> cards) =>
    MatchGame.build(cards: cards, seed: 0);

/// Ключ элемента экрана (`match-*`).
Finder matchKey(String value) => find.byKey(ValueKey<String>(value));

/// Индексы плиток в порядке построения сетки (порядок детей `GridView`).
List<int> builtTileIndices(WidgetTester tester) {
  final List<int> indices = <int>[];
  final RegExp tileKey = RegExp(r'^match-tile-(\d+)$');
  for (final Element element in find.byWidgetPredicate((Widget widget) {
    final Key? key = widget.key;
    return key is ValueKey<String> && tileKey.hasMatch(key.value);
  }).evaluate()) {
    final ValueKey<String> key = element.widget.key! as ValueKey<String>;
    indices.add(int.parse(tileKey.firstMatch(key.value)!.group(1)!));
  }
  return indices;
}

/// Число колонок сетки из делегата.
int gridColumns(WidgetTester tester) {
  final GridView grid = tester.widget<GridView>(find.byType(GridView));
  final SliverGridDelegateWithFixedCrossAxisCount delegate =
      grid.gridDelegate as SliverGridDelegateWithFixedCrossAxisCount;
  return delegate.crossAxisCount;
}

/// Кегль текста плитки [index] (его посчитал `fitFontSize`).
double tileFontSize(WidgetTester tester, int index) {
  final Finder text = find
      .descendant(
        of: matchKey('match-tile-$index'),
        matching: find.byType(Text),
      )
      .first;
  final double? size = tester.widget<Text>(text).style?.fontSize;
  expect(size, isNotNull, reason: 'у текста плитки есть явный кегль');
  return size!;
}

/// Число `TextPainter.layout`, которое делает `fitFontSize` при результате
/// [size]: алгоритм идёт от 14 к 10.5 шагом 0.5 и на каждом шаге раскладывает
/// самое длинное слово один раз.
int fitLayoutsForSize(double size) {
  const double preferred = 14;
  const double minimum = 10.5;
  if (size <= minimum) return ((preferred - minimum) / 0.5).ceil();
  return ((preferred - size) / 0.5).round() + 1;
}

/// Строки, реально занятые текстом плитки (по позициям каретки).
List<String> textLines(WidgetTester tester, Finder tile) {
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

/// Сколько строк занимает текст плитки.
int textLineCount(WidgetTester tester, Finder tile) {
  final RenderParagraph paragraph = tester.renderObject<RenderParagraph>(
    find.descendant(of: tile, matching: find.byType(RichText)).first,
  );
  final String text = paragraph.text.toPlainText();
  if (text.isEmpty) return 0;
  final List<ui.TextBox> boxes = paragraph.getBoxesForSelection(
    TextSelection(baseOffset: 0, extentOffset: text.length),
  );
  return boxes.map((ui.TextBox box) => box.top.roundToDouble()).toSet().length;
}

/// Результат открытия экрана: колода, ожидаемая игра и фейки.
class MatchHarness {
  const MatchHarness({
    required this.cards,
    required this.game,
    required this.reviews,
    required this.best,
    required this.cardsRepo,
  });

  /// Карточки колоды.
  final List<Card> cards;

  /// Игра, которую экран построил при seed = 0.
  final MatchGame game;

  /// Фейковый репозиторий повторений (Match не должен в него писать).
  final FakeReviewRepository reviews;

  /// Хранилище рекорда.
  final FakeMatchBestStore best;

  /// Фейковый репозиторий карточек (для проверки ошибок чтения).
  final FakeCardRepository cardsRepo;
}

/// Открывает `MatchScreen` для `deck-1` на размере [size] и масштабе [textScale].
///
/// [dyslexiaFont] включает тему со шрифтом OpenDyslexic — худший случай F-12
/// (150 % + широкий шрифт): его нужно явно загрузить через [loadDyslexiaFont].
Future<MatchHarness> pumpMatchScreen(
  WidgetTester tester, {
  List<Card>? deck,
  Size size = const Size(390, 844),
  double textScale = 1,
  bool dyslexiaFont = false,
  Stopwatch? stopwatch,
  FakeMatchBestStore? best,
  FakeCardRepository? cards,
}) async {
  final List<Card> deckCards = deck ?? matchCards();
  final FakeReviewRepository reviews = FakeReviewRepository();
  if (deckCards.isNotEmpty) reviews.previousCard = deckCards.first;
  final FakeMatchBestStore bestStore =
      best ?? FakeMatchBestStore(bestByDeck: <String, int>{'deck-1': 5000});
  final FakeCardRepository cardStore =
      cards ?? FakeCardRepository(cards: deckCards);

  final double dpr = size.width >= 1000 ? 1 : 2;
  tester.view.devicePixelRatio = dpr;
  tester.view.physicalSize = size * dpr;
  tester.platformDispatcher.textScaleFactorTestValue = textScale;
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  addTearDown(tester.view.reset);

  final GlobalKey<NavigatorState> navigatorKey = GlobalKey<NavigatorState>();
  final GoRouter router = GoRouter(
    initialLocation: '/decks/deck-1/match',
    navigatorKey: navigatorKey,
    routes: <GoRoute>[
      GoRoute(
        path: '/decks/deck-1/match',
        builder: (BuildContext context, GoRouterState state) =>
            MatchScreen(deckId: 'deck-1', stopwatch: stopwatch),
      ),
    ],
  );
  await tester.pumpWidget(
    ProviderScope(
      overrides: decksOverrides(
        deckRepository: FakeDeckRepository(),
        cardRepository: cardStore,
        reviewRepository: reviews,
        matchBestStore: bestStore,
      ),
      child: MaterialApp.router(
        debugShowCheckedModeBanner: false,
        locale: const Locale('ru'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: ruLocalizationDelegates,
        theme: AppTheme.light(dyslexiaFont: dyslexiaFont),
        builder: (BuildContext context, Widget? child) =>
            appBuilderWith(context, child, navigatorKey),
        routerConfig: router,
      ),
    ),
  );
  await tester.pumpAndSettle();
  return MatchHarness(
    cards: deckCards,
    game: matchGameFor(deckCards),
    reviews: reviews,
    best: bestStore,
    cardsRepo: cardStore,
  );
}

/// Загружает OpenDyslexic из ассетов (в `flutter_test` шрифты не подгружаются).
Future<void> loadDyslexiaFont() async {
  final Uint8List bytes = File('assets/fonts/OpenDyslexic-Regular.otf')
      .readAsBytesSync();
  final FontLoader loader = FontLoader('OpenDyslexic')
    ..addFont(Future<ByteData>.value(ByteData.view(bytes.buffer)));
  await loader.load();
}
