// аудит v10: КОРОТКАЯ карточка (типичный случай CardFlow) на 2K/FullHD.
//
// Зачем: норма гейта G3/G8 «самая длинная сплошная пустая полоса внутри
// карточки ≤ 30 % высоты» зависит от длины текста — карточка имеет
// фиксированную минимальную высоту (AppSizes.studyCardMinHeight × фактор).
// Этот харнесс рендерит тот же production-экран ReviewSessionScreen, что и
// audit_v9_test.dart, но с однострочным вопросом и однострочным ответом, и
// печатает геометрию карточки (CARD) для пиксельного замера.
//
// Run:
//   fvm flutter test review_visual/tools/audit_v9_short_test.dart --no-pub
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
import 'package:tezo/ui/review/review_session_screen.dart';
import 'package:tezo/ui/theme/app_theme.dart';
import 'package:tezo/ui/theme/app_tokens.dart';

import '../../test/helpers/decks_fakes.dart';
import '../../test/helpers/pump_app.dart'
    show decksOverrides, ruLocalizationDelegates;
import '../../test/helpers/review_fakes.dart';
import '../../test/helpers/settings_fakes.dart';

const String _assets = 'build/windows/x64/runner/Debug/data/flutter_assets';
const String _outDir = 'review_visual/screenshots/v10';

// Реалистичная короткая карточка (одна строка вопроса, одна строка ответа).
const String kShortFront = 'Какая единица силы тока?';
const String kShortBack = 'Ампер.';

Future<void> _loadFont(String family, String path) async {
  final Uint8List bytes = File(path).readAsBytesSync();
  final ByteData data = ByteData.view(bytes.buffer);
  final FontLoader loader = FontLoader(family)
    ..addFont(Future<ByteData>.value(data));
  await loader.load();
}

Card _card() => makeCard(
  id: 'card-short',
  deckId: 'deck-1',
  front: kShortFront,
  back: kShortBack,
  createdAt: DateTime.utc(2026, 11, 13, 10),
);

Widget _app({required double scale, required double textScale}) {
  final List<Override> overrides = decksOverrides(
    deckRepository: FakeDeckRepository(
      summaries: <DeckSummary>[
        makeSummary(id: 'deck-1', name: 'Электротехника', totalCards: 12),
      ],
    ),
    cardRepository: FakeCardRepository(cards: <Card>[_card()]),
    reviewRepository: FakeReviewRepository(),
    appSettingsStore: FakeAppSettingsStore(
      settings: AppSettings.defaults.copyWith(textScale: textScale),
    ),
  );
  final GlobalKey<NavigatorState> navigatorKey = GlobalKey<NavigatorState>();
  final GoRouter router = GoRouter(
    initialLocation: '/decks/deck-1/study',
    navigatorKey: navigatorKey,
    routes: <GoRoute>[
      GoRoute(
        path: '/decks/:id/study',
        builder: (BuildContext context, GoRouterState state) =>
            ReviewSessionScreen(deckId: state.pathParameters['id']!),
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

Future<void> _pumpSession(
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
  await tester.pumpAndSettle();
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

void _geometry(WidgetTester tester, String label) {
  final Finder cardFinder = find.byKey(const ValueKey<String>('review-card'));
  final Size viewport = tester.view.physicalSize / tester.view.devicePixelRatio;
  final Rect r = tester.getRect(cardFinder);
  // ignore: avoid_print
  print(
    'META $label viewport=${viewport.width.toStringAsFixed(1)}x'
    '${viewport.height.toStringAsFixed(1)} factor='
    '${AppAdaptive.factorForContext(tester.element(cardFinder)).toStringAsFixed(2)} '
    'textScale='
    '${MediaQuery.of(tester.element(cardFinder)).textScaler.scale(1).toStringAsFixed(2)} '
    'card=${r.width.toStringAsFixed(1)}x${r.height.toStringAsFixed(1)} '
    'cardShareW=${(100 * r.width / viewport.width).toStringAsFixed(1)} '
    'cardShareH=${(100 * r.height / viewport.height).toStringAsFixed(1)}',
  );
  // ignore: avoid_print
  print(
    'CARD $label ${r.left.toStringAsFixed(1)} ${r.top.toStringAsFixed(1)} '
    '${r.width.toStringAsFixed(1)} ${r.height.toStringAsFixed(1)}',
  );
  final Finder good = find.byKey(const ValueKey<String>('review-rating-good'));
  if (good.evaluate().isNotEmpty) {
    final Rect gr = tester.getRect(good);
    // ignore: avoid_print
    print(
      'BTN $label rating=${gr.width.toStringAsFixed(1)}x'
      '${gr.height.toStringAsFixed(1)} panelInCard=${gr.bottom <= r.bottom + 0.5}',
    );
  } else {
    // ignore: avoid_print
    print('BTN $label rating=none');
  }
  final Object? ex = tester.takeException();
  // ignore: avoid_print
  print('EXC $label ${ex == null ? 'none' : ex.toString().split('\n').first}');
}

Future<void> _reveal(WidgetTester tester) async {
  await tester.tap(find.byKey(const ValueKey<String>('review-card')));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 320));
  await tester.pump(const Duration(milliseconds: 260));
  await tester.pump(const Duration(milliseconds: 120));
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
        '2k150': (const Size(1707, 940), 1.24, 0.9),
        '2k100': (const Size(2560, 1440), 1.24, 1.0),
        'fhd90': (const Size(1920, 1080), 1.0, 0.9),
        '4k100': (const Size(3840, 2160), 1.45, 1.0),
      };

  for (final MapEntry<String, (Size, double, double)> entry
      in configs.entries) {
    final (Size size, double factor, double textScale) = entry.value;

    testWidgets('SHORT Q ${entry.key}', (WidgetTester tester) async {
      await _pumpSession(tester, factor, textScale, size);
      _geometry(tester, '${entry.key}-Q');
      await _shoot(tester, 'v10short_${entry.key}_Q');
    }, timeout: const Timeout(Duration(seconds: 180)));

    testWidgets('SHORT A ${entry.key}', (WidgetTester tester) async {
      await _pumpSession(tester, factor, textScale, size);
      await _reveal(tester);
      _geometry(tester, '${entry.key}-A');
      await _shoot(tester, 'v10short_${entry.key}_A');
    }, timeout: const Timeout(Duration(seconds: 180)));
  }
}
