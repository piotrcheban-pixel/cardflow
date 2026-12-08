// RM-14 / F-12 · измерение работы тика таймера (probe вне test/).
//
// Запуск:
//   fvm flutter test --no-pub tool/rm14/measure_match_ticker_test.dart -r expanded
//
// Что измеряется на ТЕКУЩЕЙ реализации:
//  * сколько элементов перестраивается за один кадр тика таймера, с разбивкой
//    по типам виджетов (`debugOnRebuildDirtyWidget` — публичный debug-хук
//    Flutter, production-код не меняется);
//  * сколько раз за тик пересоздаётся `GridView` внутри `LayoutBuilder` сетки
//    (1:1 с вызовом `MatchGridMetrics.fitFontSize`);
//  * фактический кегль плитки (из `Text.style.fontSize`) — из него выводится
//    точное число `TextPainter.layout` в `fitFontSize`;
//  * стоимость одного вызова `fitFontSize` (микробенчмарк, 5000 итераций);
//  * wall-clock кадра тика против «пустого» кадра (5 серий по 300 кадров,
//    медиана/среднее/разброс).
//
// Сценарий — худший по аудиту: 360 × 800 @150 % + OpenDyslexic, 6 пар
// («Понятие N» / «Определение N»).
library;

import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/rendering.dart' show debugPrintLayouts;
import 'package:flutter/services.dart' show ByteData, FontLoader;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart' hide Card;

import 'package:tezo/domain/cards/card.dart';
import 'package:tezo/l10n/app_localizations.dart';
import 'package:tezo/ui/study/match_grid.dart';
import 'package:tezo/ui/study/match_screen.dart';
import 'package:tezo/ui/theme/app_theme.dart';
import 'package:tezo/ui/theme/app_typography.dart';

import '../../test/helpers/decks_fakes.dart';
import '../../test/helpers/fake_stopwatch.dart';
import '../../test/helpers/pump_app.dart';
import '../../test/helpers/review_fakes.dart';
import '../../test/helpers/test_fonts.dart';

const Size _size = Size(360, 800);
const double _textScale = 1.5;

List<Card> _cards() => <Card>[
  for (int index = 0; index < 6; index++)
    makeCard(
      id: 'card-$index',
      deckId: 'deck-1',
      front: 'Понятие ${index + 1}',
      back: 'Определение ${index + 1}',
    ),
];

Future<void> _loadDyslexiaFont() async {
  final Uint8List bytes = File('assets/fonts/OpenDyslexic-Regular.otf')
      .readAsBytesSync();
  final FontLoader loader = FontLoader('OpenDyslexic')
    ..addFont(Future<ByteData>.value(ByteData.view(bytes.buffer)));
  await loader.load();
}

void _setView(WidgetTester tester) {
  tester.view.devicePixelRatio = 2;
  tester.view.physicalSize = _size * 2;
  tester.platformDispatcher.textScaleFactorTestValue = _textScale;
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  addTearDown(tester.view.reset);
}

Future<void> _pumpMatch(WidgetTester tester, FakeStopwatch watch) async {
  final FakeReviewRepository reviews = FakeReviewRepository();
  final List<Card> cards = _cards();
  reviews.previousCard = cards.first;
  final GlobalKey<NavigatorState> nav = GlobalKey<NavigatorState>();
  final GoRouter router = GoRouter(
    initialLocation: '/decks/deck-1/match',
    navigatorKey: nav,
    routes: <GoRoute>[
      GoRoute(
        path: '/decks/deck-1/match',
        builder: (BuildContext context, GoRouterState state) =>
            MatchScreen(deckId: 'deck-1', stopwatch: watch),
      ),
    ],
  );
  await tester.pumpWidget(
    ProviderScope(
      overrides: decksOverrides(
        deckRepository: FakeDeckRepository(),
        cardRepository: FakeCardRepository(cards: cards),
        reviewRepository: reviews,
        matchBestStore: FakeMatchBestStore(
          bestByDeck: <String, int>{'deck-1': 5000},
        ),
      ),
      child: MaterialApp.router(
        locale: const Locale('ru'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: ruLocalizationDelegates,
        // Худший случай аудита: 150 % + OpenDyslexic.
        theme: AppTheme.light(dyslexiaFont: true),
        builder: (BuildContext context, Widget? child) =>
            appBuilderWith(context, child, nav),
        routerConfig: router,
      ),
    ),
  );
  await tester.pumpAndSettle();
}

/// Один кадр с подсчётом перестроенных элементов по типам виджетов.
Future<Map<String, int>> _countedPump(
  WidgetTester tester,
  FakeStopwatch watch,
  Duration step, {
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

/// Один кадр с подсчётом разложенных render-объектов (`debugPrintLayouts`).
///
/// Нужен, чтобы объяснить остаточную стоимость кадра после RM-14: виджетов
/// перестраивается мало, но раскладка помеченного поддерева может доходить до
/// всей сцены (включая сетку).
Future<Map<String, int>> _countedLayoutPump(
  WidgetTester tester,
  FakeStopwatch watch, {
  Duration step = const Duration(milliseconds: 100),
}) async {
  final Map<String, int> counts = <String, int>{};
  final void Function(String? message, {int? wrapWidth}) original = debugPrint;
  final RegExp layoutLine = RegExp(r'^Laying out .*?\) (\w+)');
  debugPrint = (String? message, {int? wrapWidth}) {
    final RegExpMatch? match = message == null
        ? null
        : layoutLine.firstMatch(message);
    if (match != null) {
      final String type = match.group(1)!;
      counts[type] = (counts[type] ?? 0) + 1;
      return;
    }
    original(message, wrapWidth: wrapWidth);
  };
  debugPrintLayouts = true;
  try {
    watch.advance(step);
    await tester.pump(step);
  } finally {
    debugPrintLayouts = false;
    debugPrint = original;
  }
  return counts;
}

Map<String, int> _merge(Map<String, int> into, Map<String, int> from) {
  for (final MapEntry<String, int> entry in from.entries) {
    into[entry.key] = (into[entry.key] ?? 0) + entry.value;
  }
  return into;
}

int _sum(Map<String, int> counts) =>
    counts.values.fold(0, (int sum, int value) => sum + value);

String _top(Map<String, int> counts, {int limit = 12}) {
  final List<MapEntry<String, int>> sorted = counts.entries.toList()
    ..sort(
      (MapEntry<String, int> a, MapEntry<String, int> b) =>
          b.value.compareTo(a.value),
    );
  return sorted
      .take(limit)
      .map((MapEntry<String, int> e) => '${e.key}=${e.value}')
      .join(', ');
}

double _tileFontSize(WidgetTester tester) {
  final Finder text = find
      .descendant(
        of: find.byKey(const ValueKey<String>('match-tile-0')),
        matching: find.byType(Text),
      )
      .first;
  final double? size = tester.widget<Text>(text).style?.fontSize;
  return size ?? -1;
}

/// Число `TextPainter.layout`, которое делает `fitFontSize` при результате
/// [size] (алгоритм: 14 → 10.5 шагом 0.5; на каждом шаге один layout).
int _layoutsForSize(double size) {
  const double preferred = 14;
  const double minimum = 10.5;
  if (size <= minimum) return ((preferred - minimum) / 0.5).ceil();
  return ((preferred - size) / 0.5).round() + 1;
}

({double mean, double median, double min, double max}) _stats(
  List<double> values,
) {
  final List<double> sorted = <double>[...values]..sort();
  final double mean =
      values.fold<double>(0, (double sum, double value) => sum + value) /
      values.length;
  final double median = sorted[sorted.length ~/ 2];
  return (mean: mean, median: median, min: sorted.first, max: sorted.last);
}

void main() {
  setUpAll(() async {
    await loadTestFonts();
    await _loadDyslexiaFont();
  });

  testWidgets('RM-14: работа одного тика таймера', (WidgetTester tester) async {
    final FakeStopwatch watch = FakeStopwatch();
    _setView(tester);
    await _pumpMatch(tester, watch);

    final double fontSize = _tileFontSize(tester);
    final int layouts = _layoutsForSize(fontSize);

    // Стартовый кадр (загрузка уже завершена) — контроль: экран не менялся.
    final Map<String, int> idle = await _countedPump(
      tester,
      watch,
      Duration.zero,
      advance: false,
    );

    // Первый тап запускает часы; кадр тапа считаем целиком (tap + pump).
    final Map<String, int> tapFrame = await _countedPump(
      tester,
      watch,
      Duration.zero,
      advance: false,
      action: () async {
        await tester.tap(
          find.byKey(ValueKey<String>('match-tile-${_firstTile(tester)}')),
        );
        await tester.pump();
      },
    );

    final Map<String, int> tickTotal = <String, int>{};
    const int ticks = 10;
    for (int index = 0; index < ticks; index++) {
      _merge(
        tickTotal,
        await _countedPump(tester, watch, const Duration(milliseconds: 100)),
      );
    }
    final Map<String, int> perTick = <String, int>{
      for (final MapEntry<String, int> entry in tickTotal.entries)
        entry.key: entry.value ~/ ticks,
    };

    // Отдельный тик: какие render-объекты перекладываются. Объясняет остаток
    // стоимости кадра после того, как сама перестройка игрового поля убрана.
    final Map<String, int> layoutsPerTick = await _countedLayoutPump(
      tester,
      watch,
    );

    // Wall-clock: кадр тика и «пустой» кадр (без тика — часы уже идут, но
    // время не двигается; для честного контроля — пауза тика невозможна,
    // поэтому контроль — кадры без продвижения часов не дают тика вовсе).
    final List<double> idleFrames = <double>[];
    final List<double> tickFrames = <double>[];
    for (int run = 0; run < 5; run++) {
      const int frames = 300;
      final Stopwatch sw = Stopwatch()..start();
      for (int index = 0; index < frames; index++) {
        await tester.pump(Duration.zero);
      }
      sw.stop();
      idleFrames.add(sw.elapsedMicroseconds / frames);

      final Stopwatch sw2 = Stopwatch()..start();
      for (int index = 0; index < frames; index++) {
        watch.advance(const Duration(milliseconds: 100));
        await tester.pump(const Duration(milliseconds: 100));
      }
      sw2.stop();
      tickFrames.add(sw2.elapsedMicroseconds / frames);
    }
    final ({double mean, double median, double min, double max}) idleStats =
        _stats(idleFrames);
    final ({double mean, double median, double min, double max}) tickStats =
        _stats(tickFrames);

    // Стоимость одного вызова fitFontSize (чистая функция, худший случай).
    final TextStyle style = AppTypography.deckButtonMd(
      tester.element(find.byKey(const ValueKey<String>('match-stats'))),
    );
    final TextScaler scaler = const TextScaler.linear(_textScale);
    final List<double> fitMicros = <double>[];
    final Iterable<String> texts = <String>[
      'Понятие 1',
      'Определение 1',
      'Понятие 2',
      'Определение 2',
    ];
    for (int index = 0; index < 5000; index++) {
      final Stopwatch sw = Stopwatch()..start();
      MatchGridMetrics.fitFontSize(
        texts: texts,
        style: style,
        maxWidth: 130,
        textScaler: scaler,
      );
      sw.stop();
      fitMicros.add(sw.elapsedMicroseconds.toDouble());
    }
    final ({double mean, double median, double min, double max}) fitStats =
        _stats(fitMicros);

    // ignore: avoid_print
    print('=== RM-14 MEASURE (360x800 @150% OpenDyslexic, 12 плиток) ===');
    // ignore: avoid_print
    print(
      'tile font size: $fontSize  → TextPainter.layout per fitFontSize: '
      '$layouts',
    );
    // ignore: avoid_print
    print('idle frame rebuilt elements: ${_sum(idle)}  [${_top(idle)}]');
    // ignore: avoid_print
    print(
      'tap frame rebuilt elements:  ${_sum(tapFrame)}  '
      '[${_top(tapFrame)}]',
    );
    // ignore: avoid_print
    print(
      'tick frame rebuilt elements (avg of $ticks): ${_sum(perTick)}  '
      '[${_top(perTick)}]',
    );
    const List<String> interesting = <String>[
      'GridView',
      'LayoutBuilder',
      '_ShakeTile',
      'AnimatedContainer',
      'CardText',
      'InlineLatexText',
      '_MatchStats',
      '_MatchStat',
      'Text',
    ];
    // ignore: avoid_print
    print(
      'per tick, key types: '
      '${interesting.map((String k) => '$k=${perTick[k] ?? 0}').join(', ')}',
    );
    // ignore: avoid_print
    print(
      'per tap, key types:  '
      '${interesting.map((String k) => '$k=${tapFrame[k] ?? 0}').join(', ')}',
    );
    // ignore: avoid_print
    print(
      'fitFontSize calls per tick (GridView rebuilds): '
      '${perTick['GridView'] ?? 0}',
    );
    // ignore: avoid_print
    print(
      'TextPainter.layout per tick: '
      '${(perTick['GridView'] ?? 0) * layouts}',
    );
    // ignore: avoid_print
    print(
      'layouts per tick: ${_sum(layoutsPerTick)}  '
      '[${_top(layoutsPerTick)}]',
    );
    // ignore: avoid_print
    print(
      'pump wall-clock, us/frame: idle mean=${idleStats.mean.toStringAsFixed(1)} '
      'median=${idleStats.median.toStringAsFixed(1)} '
      '[${idleStats.min.toStringAsFixed(1)}..${idleStats.max.toStringAsFixed(1)}]',
    );
    // ignore: avoid_print
    print(
      'pump wall-clock, us/frame: tick mean=${tickStats.mean.toStringAsFixed(1)} '
      'median=${tickStats.median.toStringAsFixed(1)} '
      '[${tickStats.min.toStringAsFixed(1)}..${tickStats.max.toStringAsFixed(1)}]',
    );
    // ignore: avoid_print
    print(
      'pump delta (tick - idle), us/frame: '
      '${(tickStats.mean - idleStats.mean).toStringAsFixed(1)}',
    );
    // ignore: avoid_print
    print(
      'fitFontSize single call, us: mean=${fitStats.mean.toStringAsFixed(2)} '
      'median=${fitStats.median.toStringAsFixed(2)} '
      '[${fitStats.min.toStringAsFixed(1)}..${fitStats.max.toStringAsFixed(0)}]',
    );

    // Никаких утверждений о производительности: probe только печатает числа.
    expect(find.byKey(const ValueKey<String>('match-grid')), findsOneWidget);
  });
}

int _firstTile(WidgetTester tester) {
  final RegExp tileKey = RegExp(r'^match-tile-(\d+)$');
  for (final Element element in find.byWidgetPredicate((Widget widget) {
    final Key? key = widget.key;
    return key is ValueKey<String> && tileKey.hasMatch(key.value);
  }).evaluate()) {
    final ValueKey<String> key = element.widget.key! as ValueKey<String>;
    return int.parse(tileKey.firstMatch(key.value)!.group(1)!);
  }
  return 0;
}
