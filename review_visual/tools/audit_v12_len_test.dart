// Аудит v12 (G8, «медианный» вопрос владельца): зависимость сплошной пустой
// полосы лицевой стороны «Ленты» от длины реального вопроса.
//
// В БД владельца (read-only, review_visual/raw_v12/real_cards.txt): 361 basic,
// median 73 знака, p25 54, p75 87, без формул 221. Здесь берутся ЧЕТЫРЕ
// реальные карточки этих длин (47 / 73 / 99 / 142) и меряется production-экран
// FeedSessionScreen в геометрии живого 2K (1706,7×940 лог. @1,24, текст 90 %).
// Основная проверка гейта — карточка медианной длины (73 знака, без формул).
//
// Run:
//   fvm flutter test review_visual/tools/audit_v12_len_test.dart --no-pub
import 'dart:io';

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

/// Реальные вопросы/ответы владельца (см. review_visual/raw_v12/real_cards.txt).
const Map<int, (String, String)> _texts = <int, (String, String)>{
  47: (
    'Что было принято на Стоглавом соборе 1551 года?',
    '«Стоглав» — сборник правил, регулирующий церковные обряды и '
        'дисциплину духовенства.',
  ),
  73: (
    'В чём заключается специфика теплотехнического расчёта современных зданий?',
    'В переходе от простого расчёта «по элементам» к комплексному расчёту '
        'энергоэффективности всего здания.',
  ),
  99: (
    'Против кого Россия вела борьбу на западном направлении внешней политики '
        'в первой половине XVI века?',
    'Против Великого княжества Литовского и Польши — за западнорусские земли.',
  ),
  142: (
    'Какая характеристика минерала оценивается визуально по его внешнему виду '
        'и описывается словами «металлический», «стеклянный», '
        '«перламутровый»?',
    'Блеск.',
  ),
};

Future<void> _loadFont(String family, String path) async {
  final Uint8List bytes = File(path).readAsBytesSync();
  final ByteData data = ByteData.view(bytes.buffer);
  final FontLoader loader = FontLoader(family)
    ..addFont(Future<ByteData>.value(data));
  await loader.load();
}

List<Card> _cards(String front, String back) => <Card>[
  for (int i = 1; i <= 3; i++)
    makeCard(
      id: 'card-$i',
      deckId: 'deck-1',
      front: front,
      back: back,
      createdAt: DateTime.utc(2026, 11, 13, 10),
    ),
];

Widget _app({
  required double scale,
  required double textScale,
  required String front,
  required String back,
}) {
  final List<Override> overrides = decksOverrides(
    deckRepository: FakeDeckRepository(
      summaries: <DeckSummary>[
        makeSummary(id: 'deck-1', name: 'Электротехника', totalCards: 3),
      ],
    ),
    cardRepository: FakeCardRepository(cards: _cards(front, back)),
    reviewRepository: FakeReviewRepository(),
    practiceRepository: FakePracticeRepository(),
    appSettingsStore: FakeAppSettingsStore(
      settings: AppSettings.defaults.copyWith(textScale: textScale),
    ),
  );
  final GoRouter router = GoRouter(
    initialLocation: '/decks/deck-1/feed',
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

  // Геометрия живого 2K: 2560×1410 физ. при DPI 150 % = 1706,7×940 лог.
  const Size size = Size(1706.7, 940);
  const double factor = 1.24;
  const double textScale = 0.9;

  for (final MapEntry<int, (String, String)> t in _texts.entries) {
    final (String front, String back) = t.value;
    testWidgets('LEN ${t.key} 2k150', (WidgetTester tester) async {
      tester.view.devicePixelRatio = 1.0;
      tester.view.physicalSize = size;
      addTearDown(tester.view.reset);
      AppAdaptive.debugOverride = factor;
      addTearDown(() => AppAdaptive.debugOverride = null);
      await tester.pumpWidget(
        _app(scale: factor, textScale: textScale, front: front, back: back),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      final Finder card = find.byKey(
        const ValueKey<String>('feed-card-card-1'),
      );
      final Finder vis = find.byKey(
        const ValueKey<String>('feed-swipe-transform'),
      );
      final Rect r = tester.getRect(card);
      final Rect vr = vis.evaluate().isEmpty ? r : tester.getRect(vis);
      // ignore: avoid_print
      print(
        'META len=${t.key} cfg=2k150 viewport='
        '${size.width.toStringAsFixed(0)}x${size.height.toStringAsFixed(0)} '
        'card=${vr.width.toStringAsFixed(1)}x${vr.height.toStringAsFixed(1)} '
        'shareW=${(100 * vr.width / size.width).toStringAsFixed(1)}',
      );
      for (final Element e
          in find
              .descendant(of: card, matching: find.byType(RichText))
              .evaluate()) {
        final RichText rt = e.widget as RichText;
        final String plain = rt.text.toPlainText();
        final RenderBox box = e.renderObject! as RenderBox;
        final Offset o = box.localToGlobal(Offset.zero);
        final TextStyle? ts = rt.text.style;
        final double fs = ts?.fontSize ?? 0;
        final double lh = fs * (ts?.height ?? 1);
        final int lines = lh > 0 ? (box.size.height / lh).round() : 0;
        // ignore: avoid_print
        print(
          'TXT len=${t.key} cfg=2k150 '
          '"${plain.length > 44 ? '${plain.substring(0, 44)}…' : plain}" '
          'y=${o.dy.toStringAsFixed(1)} h=${box.size.height.toStringAsFixed(1)} '
          'w=${box.size.width.toStringAsFixed(1)} '
          'font=${fs.toStringAsFixed(2)} lines=$lines '
          'len=${plain.length}',
        );
      }
      final Object? ex = tester.takeException();
      // ignore: avoid_print
      print(
        'EXC len=${t.key} cfg=2k150 '
        '${ex == null ? 'none' : ex.toString().split('\n').first}',
      );
      await _shoot(tester, 'v12len_${t.key}_2k150_Q');
    }, timeout: const Timeout(Duration(seconds: 120)));
  }
}
