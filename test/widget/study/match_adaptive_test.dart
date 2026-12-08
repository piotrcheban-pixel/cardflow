// TG-10 / TG-11 (Match-часть RM-16): 1536×1152 и 320×720.
//
// Пробелы из `TEST_COVERAGE_REVIEW.md`:
//  * TG-10 — «1536×1152 не покрыт ни одним тестом (completion/constructor/
//    Feed/Study/Match)». Существующий `match_mode_redesign_test` проверяет
//    360/390/430/800/1280, но не 1536; других упоминаний 1536 в тестах Match нет.
//  * TG-11 — «320×720 для Study-режимов, конструктора, Match — не покрыт
//    (классика/лента/тренировка покрыты)». Match проверялся только начиная с
//    360 ширины; 320 — самый узкий поддерживаемый размер и худший случай для
//    двух колонок и плитки 138 px.
//
// Критерий batching-аудита для этих TG: нет overflow, плитки hit-testable,
// таймер отображается. Плюс — игровая механика (тап выбирает плитку) и
// завершение на этих размерах, потому что «terminal»-состояние Match идёт
// другим путём (`_buildCompletion`) и раньше на 320/1536 не проверялось.
//
// Остальные части TG-10/TG-11 (completion/constructor/Feed/Study) не
// закрываются: рамка пакета — только Match.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' hide Card;

import 'package:tezo/domain/study/match_game.dart';
import 'package:tezo/l10n/app_localizations.dart';
import 'package:tezo/ui/theme/app_tokens.dart';

import '../../helpers/adaptive_harness.dart';
import '../../helpers/fake_stopwatch.dart';
import '../../helpers/match_harness.dart';
import '../../helpers/pump_app.dart';
import '../../helpers/test_fonts.dart';

/// Прокручивает к плитке и тапает её.
Future<void> _tapTile(WidgetTester tester, int index) async {
  final Finder tile = matchKey('match-tile-$index');
  if (tile.evaluate().isEmpty) {
    await tester.scrollUntilVisible(
      tile,
      200,
      scrollable: find.byType(GridView),
    );
  } else {
    await tester.ensureVisible(tile);
  }
  await tester.pump();
  await tester.tap(tile);
  await tester.pump();
}

Color _faceColor(WidgetTester tester, int index) {
  final AnimatedContainer face = tester.widget<AnimatedContainer>(
    matchKey('match-tile-face-$index'),
  );
  final Decoration? decoration = face.decoration;
  expect(decoration, isA<BoxDecoration>());
  return (decoration! as BoxDecoration).color!;
}

/// Проходит все шесть пар и возвращает управление на экране завершения.
Future<void> _completeGame(WidgetTester tester, MatchGame game) async {
  for (var card = 0; card < 6; card++) {
    final List<MatchTile> pair = game.tiles
        .where((MatchTile tile) => tile.cardId == 'card-$card')
        .toList();
    expect(pair, hasLength(2));
    await _tapTile(tester, pair[0].index);
    await _tapTile(tester, pair[1].index);
  }
  await tester.pump();
}

void main() {
  setUpAll(loadTestFonts);

  group('TG-11 · Match 320×720', () {
    for (final double scale in <double>[1, 1.3, 1.5]) {
      testWidgets('${(scale * 100).toInt()} %: нет overflow, таймер, тап', (
        WidgetTester tester,
      ) async {
        const Size size = Size(320, 720);
        final FakeStopwatch watch = FakeStopwatch();
        final MatchHarness harness = await pumpMatchScreen(
          tester,
          stopwatch: watch,
          size: size,
          textScale: scale,
        );
        final AppLocalizations l10n = l10nOf(tester);

        expectNoFlutterError(tester, reason: '320×720 @$scale');
        expect(gridColumns(tester), 2, reason: 'две колонки на узком экране');
        expect(
          tester.getSize(find.byType(GridView)).width,
          lessThanOrEqualTo(size.width),
        );

        // Таймер отображается и показывает начало игры.
        expect(matchKey('match-timer'), findsOneWidget);
        expect(find.text(l10n.matchTimeSeconds('0,0')), findsOneWidget);

        // Плитки видны, влезают в окно и получают событие.
        final List<int> built = builtTileIndices(tester);
        expect(built.length, greaterThanOrEqualTo(4));
        final Finder first = matchKey('match-tile-${built.first}');
        expectFullyOnScreen(tester, first, size, reason: '320×720 @$scale');
        // Внешний render object плитки — `RenderTransform` анимации
        // встряхивания; он намеренно не попадает в hit-test path (Flutter),
        // поэтому «доходит ли событие» проверяем по лицу плитки.
        expectHitTestable(
          tester,
          matchKey('match-tile-face-${built.first}'),
          reason: '320×720 @$scale',
        );

        // Слово «Определение» не рвётся посередине: кегль подбирается под 138 px.
        final double fontSize = tileFontSize(tester, built.first);
        expect(fontSize, inInclusiveRange(10.5, 14));
        for (final String line in textLines(tester, first)) {
          final RegExp wholeWord = RegExp(
            r'^(?:(?:Понятие|Определение)(?: \d+)?|\d+)$',
          );
          expect(
            wholeWord.hasMatch(line.trim()),
            isTrue,
            reason: 'слово не рвётся посередине: «$line»',
          );
        }
        expect(textLineCount(tester, first), lessThanOrEqualTo(2));

        // Тап действительно доходит до плитки и запускает часы.
        await _tapTile(tester, built.first);
        expect(watch.isRunning, isTrue);
        expect(
          _faceColor(tester, built.first),
          AppColors.deckMintSurface(
            Theme.of(tester.element(first)).colorScheme,
          ),
          reason: 'плитка выбрана — событие дошло',
        );
        expectNoFlutterError(tester, reason: '320×720 @$scale после тапа');
        expect(harness.reviews.ratings, isEmpty);
      });
    }

    testWidgets('150 %: завершение игры без overflow, «Ещё раз» доступна', (
      WidgetTester tester,
    ) async {
      const Size size = Size(320, 720);
      final MatchHarness harness = await pumpMatchScreen(
        tester,
        stopwatch: FakeStopwatch(),
        size: size,
        textScale: 1.5,
      );
      final AppLocalizations l10n = l10nOf(tester);
      await _completeGame(tester, harness.game);

      expectNoFlutterError(tester, reason: '320×720 @150 % завершение');
      expect(matchKey('match-completed'), findsOneWidget);
      expect(matchKey('match-completed-time'), findsOneWidget);
      expect(
        tester.widget<Text>(matchKey('match-completed-time')).data,
        l10n.matchDurationSeconds('0,0'),
      );
      expectFullyOnScreen(
        tester,
        matchKey('match-restart'),
        size,
        reason: '320×720 @150 % «Ещё раз»',
      );
      expectHitTestable(tester, matchKey('match-restart'), reason: 'restart');
      expectHitTestable(tester, matchKey('match-done'), reason: 'done');
    });
  });

  group('TG-10 · Match 1536×1152', () {
    testWidgets('нет overflow, колонка 880, таймер, тап', (
      WidgetTester tester,
    ) async {
      const Size size = Size(1536, 1152);
      final FakeStopwatch watch = FakeStopwatch();
      final MatchHarness harness = await pumpMatchScreen(
        tester,
        stopwatch: watch,
        size: size,
      );
      final AppLocalizations l10n = l10nOf(tester);

      expectNoFlutterError(tester, reason: '1536×1152');
      expect(
        tester.getSize(find.byType(GridView)).width,
        closeTo(880, 1),
        reason: 'колонка сцены Classic ограничена 880',
      );
      expect(gridColumns(tester), inInclusiveRange(4, 6));
      expect(matchKey('match-timer'), findsOneWidget);
      expect(find.text(l10n.matchTimeSeconds('0,0')), findsOneWidget);

      final List<int> built = builtTileIndices(tester);
      expect(
        built,
        hasLength(12),
        reason: 'на большом окне видны все 12 плиток',
      );
      final Finder first = matchKey('match-tile-${built.first}');
      expectFullyOnScreen(tester, first, size, reason: '1536×1152');
      // См. комментарий про `RenderTransform` в TG-11.
      expectHitTestable(
        tester,
        matchKey('match-tile-face-${built.first}'),
        reason: '1536×1152',
      );
      final Rect tile = tester.getRect(first);
      expect(tile.height, lessThanOrEqualTo(170));
      expect(tile.width, greaterThanOrEqualTo(140));

      await _tapTile(tester, built.first);
      expect(watch.isRunning, isTrue);
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text(l10n.matchTimeSeconds('0,0')), findsOneWidget);
      expectNoFlutterError(tester, reason: '1536×1152 после тапа');
      expect(harness.reviews.ratings, isEmpty);
    });

    testWidgets('завершение игры без overflow, время и рекорд видны', (
      WidgetTester tester,
    ) async {
      const Size size = Size(1536, 1152);
      final MatchHarness harness = await pumpMatchScreen(
        tester,
        stopwatch: FakeStopwatch(),
        size: size,
      );
      final AppLocalizations l10n = l10nOf(tester);
      await _completeGame(tester, harness.game);

      expectNoFlutterError(tester, reason: '1536×1152 завершение');
      expect(matchKey('match-completed'), findsOneWidget);
      expect(
        tester.widget<Text>(matchKey('match-completed-time')).data,
        l10n.matchDurationSeconds('0,0'),
      );
      expect(
        find.text(l10n.matchBest(l10n.matchDurationSeconds('0,0'))),
        findsOneWidget,
        reason:
            'рекорд колоды виден и на широком экране (0,0 с — новый рекорд)',
      );
      expectHitTestable(tester, matchKey('match-restart'), reason: 'restart');
      expectHitTestable(tester, matchKey('match-done'), reason: 'done');
      expect(harness.best.saves, hasLength(1));
      expect(harness.reviews.ratings, isEmpty, reason: 'Match не пишет FSRS');
    });
  });
}
