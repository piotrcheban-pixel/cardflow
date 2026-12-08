// RM-14 / F-12 · «Подбор пар»: тик таймера не должен пересобирать игровое поле.
//
// RED-контракт подтверждённого узкого места (baseline на текущем коде,
// 360×800 @150 % + OpenDyslexic, 10 тиков): каждый тик `Timer.periodic(100 мс)`
// вызывал `setState` экрана, и перестраивались все **394** элемента сцены —
// включая 10 видимых плиток, `CardText`/`InlineLatexText` и
// `MatchGridMetrics.fitFontSize` (1 вызов и 7 `TextPainter.layout` на тик).
// Кадр тика в `flutter_test` стоил ≈7,2 мс против ≈0,03 мс у пустого кадра.
//
// Здесь проверяется сама работа, а не миллисекунды: тик обязан обновлять
// только отображение времени. Кегль и геометрия плиток пересчитываются только
// на реальное изменение (тап, размер окна, `TextScaler`) — это же защищает от
// устаревшего кэша, если он когда-нибудь появится.
//
// Типы тестов:
//  * «тик не перестраивает плитки/статистику», «10 тиков — одно представление
//    сетки» и «150 % + OpenDyslexic: кегль и переносы те же после тиков» —
//    RED: на исходном коде падают по счётчику перестроений (каждый тик
//    пересоздавал сетку и вызывал `fitFontSize`);
//  * «окно и TextScaler пересчитывают геометрию» — guard инвалидации (зелёный
//    до и после): устаревшая геометрия при resize/масштабе недопустима, и
//    тест упадёт, если появится кэш без ключа по constraints/textScaler.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' hide Card;

import 'package:tezo/l10n/app_localizations.dart';

import '../../helpers/fake_stopwatch.dart';
import '../../helpers/match_harness.dart';
import '../../helpers/pump_app.dart';
import '../../helpers/test_fonts.dart';

/// Один кадр с подсчётом перестроенных элементов по типам виджетов.
///
/// `debugOnRebuildDirtyWidget` — публичный debug-хук Flutter: сообщает о каждом
/// грязном виджете, построенном в кадре. Production-код не меняется; в release
/// вызов отсутствует вместе с `assert`, поэтому измерение не влияет на продукт.
Future<Map<String, int>> _countedPump(
  WidgetTester tester,
  FakeStopwatch watch, {
  Duration step = const Duration(milliseconds: 100),
  bool advance = true,
  Future<void> Function()? action,
}) async {
  final Map<String, int> counts = <String, int>{};
  debugOnRebuildDirtyWidget = (Element element, bool builtOnce) {
    final String type = element.widget.runtimeType.toString();
    counts[type] = (counts[type] ?? 0) + 1;
  };
  try {
    if (advance) watch.advance(step);
    if (action != null) {
      await action();
    } else {
      await tester.pump(step);
    }
  } finally {
    debugOnRebuildDirtyWidget = null;
  }
  return counts;
}

int _count(Map<String, int> counts, String type) => counts[type] ?? 0;

void _merge(Map<String, int> into, Map<String, int> from) {
  for (final MapEntry<String, int> entry in from.entries) {
    into[entry.key] = (into[entry.key] ?? 0) + entry.value;
  }
}

void main() {
  setUpAll(() async {
    await loadTestFonts();
    await loadDyslexiaFont();
  });

  tearDown(() => debugOnRebuildDirtyWidget = null);

  group('RM-14 · тик таймера не перестраивает игровое поле', () {
    testWidgets('тик обновляет время, но не трогает плитки и статистику', (
      WidgetTester tester,
    ) async {
      final FakeStopwatch watch = FakeStopwatch();
      final MatchHarness harness = await pumpMatchScreen(
        tester,
        stopwatch: watch,
      );
      final AppLocalizations l10n = l10nOf(tester);
      final int first = builtTileIndices(tester).first;

      await tester.tap(matchKey('match-tile-$first'));
      await tester.pump();

      final Map<String, int> perTick = <String, int>{};
      for (var tick = 0; tick < 5; tick++) {
        _merge(perTick, await _countedPump(tester, watch));
      }

      // Положительный контроль: тики дошли до экрана и время обновилось.
      expect(
        find.text(l10n.matchTimeSeconds('0,5')),
        findsOneWidget,
        reason: 'отображение времени обязано обновляться на тике',
      );
      // Работа тика: ни сетка, ни плитки, ни блок статистики не перестраиваются.
      expect(
        _count(perTick, 'GridView'),
        0,
        reason:
            'сетка пересоздавалась на каждом тике — вместе с ней вызывался '
            'fitFontSize (в худшем сценарии 150 % + OpenDyslexic это 7 '
            'TextPainter.layout на вызов)',
      );
      expect(
        _count(perTick, '_ShakeTile'),
        0,
        reason: 'плитки не зависят от времени и не должны пересобираться',
      );
      expect(
        _count(perTick, 'CardText'),
        0,
        reason: 'текст карточки на плитке не зависит от тика',
      );
      expect(
        _count(perTick, 'InlineLatexText'),
        0,
        reason: 'inline-разметка плитки не пересобирается на тике',
      );
      expect(
        _count(perTick, '_MatchStats'),
        0,
        reason:
            'блок статистики перестраивался целиком; от времени зависит только '
            'плашка таймера',
      );
      expect(harness.reviews.ratings, isEmpty, reason: 'Match не пишет FSRS');
    });

    testWidgets('10 тиков создают одно представление сетки (кегль один раз)', (
      WidgetTester tester,
    ) async {
      final FakeStopwatch watch = FakeStopwatch();
      await pumpMatchScreen(tester, stopwatch: watch);
      final int first = builtTileIndices(tester).first;
      final double fontSize = tileFontSize(tester, first);

      // Тап — реальное изменение (выбор плитки), он вправе пересобрать сетку.
      await tester.tap(matchKey('match-tile-$first'));
      await tester.pump();

      final Set<GridView> grids = <GridView>{
        tester.widget<GridView>(matchKey('match-grid')),
      };
      for (var tick = 0; tick < 10; tick++) {
        watch.advance(const Duration(milliseconds: 100));
        await tester.pump(const Duration(milliseconds: 100));
        grids.add(tester.widget<GridView>(matchKey('match-grid')));
      }

      // Экземпляр `GridView` создаётся в `LayoutBuilder` сетки ровно перед
      // `fitFontSize` — их число совпадает 1:1.
      expect(
        grids.length,
        1,
        reason:
            'за 10 тиков представление сетки создано ${grids.length} раз; '
            'это же число вызовов fitFontSize (на исходном коде — 11)',
      );
      expect(
        tileFontSize(tester, first),
        fontSize,
        reason: 'кегль плитки от тика не меняется',
      );
    });
  });

  group('RM-14 · геометрия и читаемость не зависят от тика', () {
    testWidgets('150 % + OpenDyslexic: кегль и переносы те же после тиков', (
      WidgetTester tester,
    ) async {
      final FakeStopwatch watch = FakeStopwatch();
      await pumpMatchScreen(
        tester,
        stopwatch: watch,
        size: const Size(360, 800),
        textScale: 1.5,
        dyslexiaFont: true,
      );
      final int first = builtTileIndices(tester).first;
      final Finder tile = matchKey('match-tile-$first');
      final double fontSize = tileFontSize(tester, first);
      expect(
        fontSize,
        lessThan(14),
        reason: 'OpenDyslexic 150 %: «Определение» не влезает — кегль уменьшен',
      );
      expect(fontSize, greaterThanOrEqualTo(10.5));
      expect(
        fitLayoutsForSize(fontSize),
        greaterThan(1),
        reason:
            'в этом сценарии fitFontSize делает несколько TextPainter.layout',
      );
      final Rect rectBefore = tester.getRect(tile);
      final List<String> linesBefore = textLines(tester, tile);

      await tester.tap(tile);
      await tester.pump();
      final Map<String, int> perTick = <String, int>{};
      for (var tick = 0; tick < 5; tick++) {
        _merge(perTick, await _countedPump(tester, watch));
      }

      expect(_count(perTick, 'GridView'), 0);
      expect(tester.takeException(), isNull);
      expect(
        tester.getRect(tile),
        rectBefore,
        reason: 'плитка не меняет геометрию от тика',
      );
      expect(
        textLines(tester, tile),
        linesBefore,
        reason: 'перенос текста не пересчитывается на тике',
      );
      expect(
        tileFontSize(tester, first),
        fontSize,
        reason: 'кегль плитки остаётся прежним',
      );
      expect(tile, findsOneWidget);
    });

    testWidgets('размер окна и TextScaler пересчитывают геометрию заново', (
      WidgetTester tester,
    ) async {
      final FakeStopwatch watch = FakeStopwatch();
      await pumpMatchScreen(
        tester,
        stopwatch: watch,
        size: const Size(390, 844),
        dyslexiaFont: true,
      );
      final AppLocalizations l10n = l10nOf(tester);
      final int first = builtTileIndices(tester).first;
      expect(gridColumns(tester), 2);
      expect(tileFontSize(tester, first), 14);

      // 150 %: слово «Определение» перестаёт влезать — кегль обязан уменьшиться.
      tester.platformDispatcher.textScaleFactorTestValue = 1.5;
      await tester.pump();
      final double scaled = tileFontSize(tester, first);
      expect(
        scaled,
        lessThan(14),
        reason: 'кегль пересчитывается при смене TextScaler',
      );
      expect(tester.takeException(), isNull);

      // Обратно 100 %: кегль обязан вернуться (кэш не должен «залипнуть»).
      tester.platformDispatcher.textScaleFactorTestValue = 1;
      await tester.pump();
      expect(
        tileFontSize(tester, first),
        14,
        reason: 'старое значение не переиспользуется после смены масштаба',
      );

      // Окно 800 × 600: четыре колонки и колонка Study 768.
      tester.view.physicalSize = const Size(800, 600) * 2;
      await tester.pump();
      expect(gridColumns(tester), 4);
      expect(tester.getSize(find.byType(GridView)).width, closeTo(768, 1));
      expect(tester.takeException(), isNull);
      expect(
        find.text(l10n.matchTimeSeconds('0,0')),
        findsOneWidget,
        reason: 'resize не сбрасывает и не перезапускает часы',
      );

      // Тик после resize по-прежнему обновляет только время.
      await tester.tap(
        matchKey('match-tile-${builtTileIndices(tester).first}'),
      );
      await tester.pump();
      watch.advance(const Duration(milliseconds: 100));
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text(l10n.matchTimeSeconds('0,1')), findsOneWidget);
    });
  });
}
