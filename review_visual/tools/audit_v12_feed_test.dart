// Аудит v12 (снимок 8a85eb0), гейты G1/G2/G5/G7/G10: «Лента».
//
// Автор удалил невидимый SizedBox из Column(spaceEvenly) и заявил полосу
// 19,6 % / 20,9 % на живом 2K. Этот харнесс рендерит production
// FeedSessionScreen с production-темой и честным пользовательским масштабом
// текста (как lib/ui/app.dart) и печатает:
//   META/CARD/CARDVIS — геометрию карточки (для пиксельных замеров G8);
//   TXT — все тексты внутри слота карточки: rect, кегль, высота строки,
//         расчётное число строк и признак inside видимой карточки;
//   DUPS — дубли текстов внутри карточки (G5);
//   HINT — число ключей feed-rate-hint (всего / внутри видимой карточки);
//   BTN — панель оценок (нет до раскрытия, 4 после, одна строка, внутри);
//   REVEAL/EXC/SCROLL — «Показать ответ», исключения, внутренняя прокрутка.
//
// Run:
//   fvm flutter test review_visual/tools/audit_v12_feed_test.dart --no-pub
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart' hide Card;

import 'package:tezo/domain/cards/card.dart';
import 'package:tezo/domain/decks/deck_summary.dart';
import 'package:tezo/domain/settings/app_settings.dart';
import 'package:tezo/l10n/app_localizations.dart';
import 'package:tezo/ui/review/feed_session_screen.dart';
import 'package:tezo/ui/theme/app_theme.dart';
import 'package:tezo/ui/theme/app_tokens.dart';

import '../../test/helpers/decks_fakes.dart';
import '../../test/helpers/pump_app.dart'
    show decksOverrides, ruLocalizationDelegates;
import '../../test/helpers/review_fakes.dart';
import '../../test/helpers/settings_fakes.dart';

const String _assets = 'build/windows/x64/runner/Debug/data/flutter_assets';
const String _outDir = 'review_visual/screenshots/v12';

const String kFront =
    'Сколько векторных диаграмм строят по результатам измерений и вычислений?';
const String kBack =
    'Две: диаграмму токов и диаграмму напряжений. Их строят в одной системе '
    'координат, чтобы наглядно показать сдвиг фаз между током и напряжением.';

Future<void> _loadFont(String family, String path) async {
  final Uint8List bytes = File(path).readAsBytesSync();
  final ByteData data = ByteData.view(bytes.buffer);
  final FontLoader loader = FontLoader(family)
    ..addFont(Future<ByteData>.value(data));
  await loader.load();
}

List<Card> _cards() => <Card>[
  for (int i = 1; i <= 4; i++)
    makeCard(
      id: 'card-$i',
      deckId: 'deck-1',
      front: kFront,
      back: kBack,
      createdAt: DateTime.utc(2026, 11, 13, 10),
    ),
];

Widget _app({required double scale, required double textScale}) {
  final List<Override> overrides = decksOverrides(
    deckRepository: FakeDeckRepository(
      summaries: <DeckSummary>[
        makeSummary(id: 'deck-1', name: 'Электротехника', totalCards: 4),
      ],
    ),
    cardRepository: FakeCardRepository(cards: _cards()),
    reviewRepository: FakeReviewRepository(),
    practiceRepository: FakePracticeRepository(),
    appSettingsStore: FakeAppSettingsStore(
      settings: AppSettings.defaults.copyWith(textScale: textScale),
    ),
  );
  final GlobalKey<NavigatorState> navigatorKey = GlobalKey<NavigatorState>();
  final GoRouter router = GoRouter(
    initialLocation: '/decks/deck-1/feed',
    navigatorKey: navigatorKey,
    routes: <GoRoute>[
      GoRoute(
        path: '/decks/:id/feed',
        builder: (BuildContext context, GoRouterState state) =>
            FeedSessionScreen(deckId: state.pathParameters['id']!),
      ),
    ],
  );
  return ProviderScope(
    overrides: overrides,
    child: MaterialApp.router(
      debugShowCheckedModeBanner: false,
      locale: const Locale('ru'),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: ruLocalizationDelegates,
      theme: AppTheme.light(scale: scale),
      routerConfig: router,
      builder: (BuildContext context, Widget? child) {
        final MediaQueryData media = MediaQuery.of(context);
        final double probe = media.textScaler.scale(16);
        final double systemFactor = probe.isFinite && probe > 0
            ? probe / 16
            : 1;
        return MediaQuery(
          data: media.copyWith(
            textScaler: TextScaler.linear(systemFactor * textScale),
          ),
          child: child ?? const SizedBox.shrink(),
        );
      },
    ),
  );
}

Future<void> _pumpFeed(
  WidgetTester tester,
  double factor,
  double textScale,
  Size size,
) async {
  tester.view.devicePixelRatio = 1.0;
  tester.view.physicalSize = size;
  addTearDown(tester.view.reset);
  AppAdaptive.debugOverride = factor;
  addTearDown(() => AppAdaptive.debugOverride = null);
  await tester.pumpWidget(_app(scale: factor, textScale: textScale));
  // Пульсация Stories — повторяющаяся анимация: pumpAndSettle не завершается.
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 500));
}

Future<void> _shoot(WidgetTester tester, String name) async {
  await tester.runAsync(() async {
    final RenderView view = tester.binding.renderViews.first;
    final OffsetLayer layer = view.debugLayer! as OffsetLayer;
    final ui.Image image = await layer.toImage(view.paintBounds);
    final ByteData? data = await image.toByteData(
      format: ui.ImageByteFormat.png,
    );
    final File file = File('$_outDir/$name.png');
    file.parent.createSync(recursive: true);
    file.writeAsBytesSync(data!.buffer.asUint8List());
    // ignore: avoid_print
    print('SHOT $name ${image.width}x${image.height}');
  });
}

Finder get _cardFinder =>
    find.byKey(const ValueKey<String>('feed-card-card-1'));

void _report(WidgetTester tester, String label) {
  final Size viewport = tester.view.physicalSize / tester.view.devicePixelRatio;
  final Finder card = _cardFinder;
  if (card.evaluate().isEmpty) {
    // ignore: avoid_print
    print('META $label no-card viewport=${viewport.width}x${viewport.height}');
    final Object? ex = tester.takeException();
    // ignore: avoid_print
    print(
      'EXC $label ${ex == null ? 'none' : ex.toString().split('\n').first}',
    );
    return;
  }
  final Rect r = tester.getRect(card);
  // ignore: avoid_print
  print(
    'META $label viewport=${viewport.width.toStringAsFixed(1)}x'
    '${viewport.height.toStringAsFixed(1)} factor='
    '${AppAdaptive.factorForContext(tester.element(card)).toStringAsFixed(2)} '
    'textScale='
    '${MediaQuery.of(tester.element(card)).textScaler.scale(1).toStringAsFixed(2)} '
    'card=${r.width.toStringAsFixed(1)}x${r.height.toStringAsFixed(1)} '
    'shareW=${(100 * r.width / viewport.width).toStringAsFixed(1)} '
    'shareH=${(100 * r.height / viewport.height).toStringAsFixed(1)}',
  );
  // ignore: avoid_print
  print(
    'CARD $label ${r.left.toStringAsFixed(1)} ${r.top.toStringAsFixed(1)} '
    '${r.width.toStringAsFixed(1)} ${r.height.toStringAsFixed(1)}',
  );
  // Ключ выше — на FeedCardView (слот PageView). Видимая карточка — это
  // SizedBox внутри Transform.translate('feed-swipe-transform'); её и меряем.
  final Finder vis = find.byKey(const ValueKey<String>('feed-swipe-transform'));
  Rect vr = r;
  if (vis.evaluate().isNotEmpty) {
    vr = tester.getRect(vis);
    // ignore: avoid_print
    print(
      'CARDVIS $label ${vr.left.toStringAsFixed(1)} ${vr.top.toStringAsFixed(1)} '
      '${vr.width.toStringAsFixed(1)} ${vr.height.toStringAsFixed(1)}',
    );
  } else {
    // ignore: avoid_print
    print('CARDVIS $label none');
  }
  // Тексты внутри карточки: подписи стороны (G11) и их дубли (G5).
  final Map<String, int> counts = <String, int>{};
  for (final Element e
      in find
          .descendant(of: card, matching: find.byType(RichText))
          .evaluate()) {
    final RichText rt = e.widget as RichText;
    final String plain = rt.text.toPlainText().replaceAll('\n', r'\n');
    counts[plain] = (counts[plain] ?? 0) + 1;
    final RenderBox box = e.renderObject! as RenderBox;
    final Offset o = box.localToGlobal(Offset.zero);
    final TextStyle? ts = rt.text.style;
    final double fs = ts?.fontSize ?? 0;
    final double lh = fs * (ts?.height ?? 1);
    final int lines = lh > 0 ? (box.size.height / lh).round() : 0;
    // ignore: avoid_print
    print(
      'TXT $label "$plain" rect=${o.dx.toStringAsFixed(1)},'
      '${o.dy.toStringAsFixed(1)},${box.size.width.toStringAsFixed(1)},'
      '${box.size.height.toStringAsFixed(1)} font=${fs.toStringAsFixed(2)} '
      'lineH=${lh.toStringAsFixed(2)} lines=$lines inside='
      '${o.dy >= vr.top - 0.5 && o.dy + box.size.height <= vr.bottom + 0.5}',
    );
  }
  final List<String> dups = <String>[
    for (final MapEntry<String, int> e in counts.entries)
      if (e.value > 1) '"${e.key}"×${e.value}',
  ];
  // ignore: avoid_print
  print('DUPS $label ${dups.isEmpty ? 'none' : dups.join(' ')}');
  // Подпись стороны: сколько раз РОВНО «ВОПРОС» на лицевой стороне.
  // ignore: avoid_print
  print('QLABEL $label count=${counts['ВОПРОС'] ?? 0}');
  // Подсказка о свайпах: ключ feed-rate-hint — всего и внутри видимой карточки.
  final Finder hint = find.byKey(const ValueKey<String>('feed-rate-hint'));
  final int hintGlobal = hint.evaluate().length;
  int hintInside = 0;
  String hintRect = 'none';
  if (hint.evaluate().isNotEmpty) {
    final Rect hr = tester.getRect(hint.first);
    hintRect =
        '${hr.left.toStringAsFixed(1)},${hr.top.toStringAsFixed(1)},'
        '${hr.width.toStringAsFixed(1)},${hr.height.toStringAsFixed(1)}';
    if (hr.top >= vr.top - 0.5 && hr.bottom <= vr.bottom + 0.5) hintInside = 1;
  }
  // ignore: avoid_print
  print(
    'HINT $label global=$hintGlobal insideCard=$hintInside rect=$hintRect '
    'cardBottom=${vr.bottom.toStringAsFixed(1)}',
  );
  // «Показать ответ» — до раскрытия есть, после — нет.
  final Finder reveal = find.byKey(const ValueKey<String>('review-reveal'));
  // ignore: avoid_print
  print('REVEAL $label present=${reveal.evaluate().isNotEmpty}');
  // Панель оценок: есть ли, внутри ли карточки, один ли ряд, сколько активных.
  final Finder good = find.byKey(const ValueKey<String>('review-rating-good'));
  int ratings = 0;
  for (final String key in <String>['again', 'hard', 'good', 'easy']) {
    if (find
        .byKey(ValueKey<String>('review-rating-$key'))
        .evaluate()
        .isNotEmpty) {
      ratings++;
    }
  }
  if (good.evaluate().isNotEmpty) {
    final Rect g = tester.getRect(good);
    final Finder again = find.byKey(
      const ValueKey<String>('review-rating-again'),
    );
    final Finder easy = find.byKey(
      const ValueKey<String>('review-rating-easy'),
    );
    final bool oneRow =
        again.evaluate().isNotEmpty &&
        tester.getRect(again).top == g.top &&
        tester.getRect(easy).top == g.top;
    // ignore: avoid_print
    print(
      'BTN $label ratings=$ratings '
      'rating=${g.width.toStringAsFixed(1)}x'
      '${g.height.toStringAsFixed(1)} oneRow=$oneRow '
      'insideCard=${g.bottom <= vr.bottom + 0.5} '
      'inViewport=${g.bottom <= viewport.height + 0.5} '
      'cardBottom=${vr.bottom.toStringAsFixed(1)}',
    );
  } else {
    // ignore: avoid_print
    print('BTN $label ratings=$ratings rating=none');
  }
  // Внутренняя прокрутка карточки: длинный текст доступен?
  double maxExtent = 0;
  for (final Element e
      in find
          .descendant(of: card, matching: find.byType(Scrollable))
          .evaluate()) {
    final ScrollableState s = (e as StatefulElement).state as ScrollableState;
    maxExtent = math.max(maxExtent, s.position.maxScrollExtent);
  }
  // ignore: avoid_print
  print('SCROLL $label maxExtent=${maxExtent.toStringAsFixed(1)}');
  // G5: недоступные кнопки (onPressed == null) на всём экране «Ленты».
  final List<String> disabled = <String>[];
  for (final Element e in find.byType(IconButton).evaluate()) {
    final IconButton b = e.widget as IconButton;
    if (b.onPressed == null) {
      final Key? k = b.key;
      disabled.add('IconButton(${k is ValueKey<String> ? k.value : '?'})');
    }
  }
  for (final Element e in find.byType(FilledButton).evaluate()) {
    final FilledButton b = e.widget as FilledButton;
    if (b.onPressed == null) {
      final Key? k = b.key;
      disabled.add('FilledButton(${k is ValueKey<String> ? k.value : '?'})');
    }
  }
  for (final Element e in find.byType(TextButton).evaluate()) {
    final TextButton b = e.widget as TextButton;
    if (b.onPressed == null) disabled.add('TextButton');
  }
  // ignore: avoid_print
  print('DIS $label count=${disabled.length} ${disabled.join(' ')}');
  final Object? ex = tester.takeException();
  // ignore: avoid_print
  print('EXC $label ${ex == null ? 'none' : ex.toString().split('\n').first}');
}

Future<void> _reveal(WidgetTester tester) async {
  await tester.tap(_cardFinder);
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 600));
  await tester.pump(const Duration(milliseconds: 300));
}

void main() {
  setUpAll(() async {
    await _loadFont('Inter', '$_assets/assets/fonts/Inter-Variable.ttf');
    await _loadFont(
      'MaterialIcons',
      '$_assets/fonts/MaterialIcons-Regular.otf',
    );
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          SystemChannels.platform,
          (MethodCall call) async => null,
        );
  });

  tearDownAll(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, null);
  });

  final Map<String, (Size, double, double)> configs =
      <String, (Size, double, double)>{
        // Живой 2K 2560×1410 физ. при DPI 150 % = 1707×940 лог., текст 90 %.
        '2k150': (const Size(1707, 940), 1.24, 0.9),
        // Ровно 2K в логических px, текст 100 %.
        '2k100': (const Size(2560, 1440), 1.24, 1.0),
        // FullHD + честный пользовательский масштаб 90 %.
        'fhd90': (const Size(1920, 1080), 1.0, 0.9),
        // Окно G10: 844×390 физ. при 150 % = 562×260 лог.
        '562x260': (const Size(562, 260), 1.0, 0.9),
        '844x390': (const Size(844, 390), 1.0, 1.0),
      };

  for (final MapEntry<String, (Size, double, double)> entry
      in configs.entries) {
    final (Size size, double factor, double textScale) = entry.value;

    testWidgets('FEED Q ${entry.key}', (WidgetTester tester) async {
      await _pumpFeed(tester, factor, textScale, size);
      _report(tester, 'feed-${entry.key}-Q');
      await _shoot(tester, 'v12feed_${entry.key}_Q');
    }, timeout: const Timeout(Duration(seconds: 180)));

    testWidgets('FEED A ${entry.key}', (WidgetTester tester) async {
      await _pumpFeed(tester, factor, textScale, size);
      await _reveal(tester);
      _report(tester, 'feed-${entry.key}-A');
      await _shoot(tester, 'v12feed_${entry.key}_A');
    }, timeout: const Timeout(Duration(seconds: 180)));
  }
}
