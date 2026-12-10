// B1/B2/B3 (ORCH3): скриншоты «до/после» для отчёта. Только приёмка:
// харнесс не входит в CI (`--exclude-tags golden`).
//
//   fvm flutter test test/widget/review/orch3_visual_shots_test.dart --no-pub \
//       --update-goldens
//
// PNG: `test/widget/review/screenshots/`.
//
// «До» для B1 — не production-код (он уже исправлен), а точная копия прежней
// строки заголовка: `SizedBox(height: 44)` + индекс со стилем `62 / 62`.
// «После» — реальный `FeedIndexBadge` из lib/ui.
@Tags(<String>['golden'])
library;

import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tezo/l10n/app_localizations.dart';

import 'package:tezo/ui/components/app_aura.dart';
import 'package:tezo/ui/decks/deck_cover_art.dart';
import 'package:tezo/ui/decks/deck_showcase_card.dart';
import 'package:tezo/ui/review/feed/feed_index_badge.dart';
import 'package:tezo/ui/review/feed/feed_theme.dart';
import 'package:tezo/ui/theme/app_theme.dart';
import 'package:tezo/ui/theme/app_tokens.dart';
import 'package:tezo/ui/theme/app_typography.dart';

import '../../helpers/decks_fakes.dart';
import '../../helpers/pump_app.dart';

const String _shotDir = 'screenshots';
const String _assetDir = 'build/windows/x64/runner/Debug/data/flutter_assets';

Future<void> _loadFonts() async {
  Future<void> load(String family, String path) async {
    final File file = File(path);
    if (!file.existsSync()) return;
    final Uint8List bytes = file.readAsBytesSync();
    final FontLoader loader = FontLoader(family)
      ..addFont(Future<ByteData>.value(ByteData.view(bytes.buffer)));
    await loader.load();
  }

  await load('Inter', 'assets/fonts/Inter-Variable.ttf');
  await load('Manrope', 'assets/fonts/Manrope-Variable.ttf');
  final File icons = File('$_assetDir/fonts/MaterialIcons-Regular.otf');
  if (icons.existsSync()) {
    await load('MaterialIcons', icons.path);
  } else {
    // Только для скриншот-стенда: иконки Material из кэша FVM.
    final String? flutterRoot = Platform.environment['FLUTTER_ROOT'];
    final List<String> candidates = <String>[
      if (flutterRoot != null)
        '$flutterRoot/bin/cache/artifacts/material_fonts/'
            'materialicons-regular.otf',
      'C:/Users/piotr/fvm/versions/3.47.9/bin/cache/artifacts/material_fonts/'
          'materialicons-regular.otf',
    ];
    for (final String path in candidates) {
      if (File(path).existsSync()) {
        await load('MaterialIcons', path);
        break;
      }
    }
  }
  await load('OpenDyslexic', 'assets/fonts/OpenDyslexic-Regular.otf');
}

Widget _host(Widget child, {required Brightness brightness}) {
  return MaterialApp(
    debugShowCheckedModeBanner: false,
    locale: const Locale('ru'),
    supportedLocales: AppLocalizations.supportedLocales,
    localizationsDelegates: ruLocalizationDelegates,
    theme: brightness == Brightness.dark ? AppTheme.dark() : AppTheme.light(),
    home: Scaffold(
      backgroundColor: brightness == Brightness.dark
          ? const Color(0xFF0A0D13)
          : const Color(0xFFFFFFFF),
      body: Center(child: child),
    ),
  );
}

void main() {
  setUpAll(_loadFonts);

  /// Точная копия прежней строки заголовка B1: жёсткие 44 px и `62 / 62`.
  Widget legacyIndexHeader(String label) {
    return Builder(
      builder: (BuildContext context) {
        return SizedBox(
          // Прежняя высота строки заголовка (`FeedTheme.minTouchTarget`).
          height: 44,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Text(
                label,
                style: TextStyle(
                  fontFamily: AppTypography.displayFontFamily,
                  fontSize: 62,
                  height: 62 / 62,
                  fontWeight: FontWeight.w700,
                  letterSpacing: -2,
                  fontFeatures: null,
                  color: const Color(0xFFCAD0DA),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  testWidgets('B1 до/после: номер 1000 при 100 % и 150 %', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(360, 200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      _host(legacyIndexHeader('1000'), brightness: Brightness.light),
    );
    await tester.pumpAndSettle();
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('$_shotDir/b1_before_index_1000_44px.png'),
    );

    await tester.pumpWidget(
      _host(
        const SizedBox(
          width: 300,
          height: 140,
          child: Align(
            alignment: Alignment.centerRight,
            child: FeedIndexBadge(position: 1000),
          ),
        ),
        brightness: Brightness.light,
      ),
    );
    await tester.pumpAndSettle();
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('$_shotDir/b1_after_index_1000_100pct.png'),
    );

    tester.platformDispatcher.textScaleFactorTestValue = 1.5;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpWidget(
      _host(
        const SizedBox(
          width: 300,
          height: 190,
          child: Align(
            alignment: Alignment.centerRight,
            child: FeedIndexBadge(position: 1000),
          ),
        ),
        brightness: Brightness.light,
      ),
    );
    await tester.pumpAndSettle();
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('$_shotDir/b1_after_index_1000_150pct.png'),
    );
  });

  testWidgets('B3: карточка колоды с обложкой — светлая и тёмная', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(960, 440);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    for (final Brightness brightness in Brightness.values) {
      await tester.pumpWidget(
        _host(
          SizedBox(
            width: 400,
            height: 160,
            child: DeckShowcaseCard(
              summary: makeSummary(
                id: 'deck-biology',
                name: 'Биология клетки',
                totalCards: 120,
                newCards: 12,
                inProgressCards: 40,
                dueCards: 17,
              ),
              onOpen: () {},
              onStudy: () {},
              onMenu: () {},
            ),
          ),
          brightness: brightness,
        ),
      );
      await tester.pumpAndSettle();
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('$_shotDir/b3_deck_card_${brightness.name}.png'),
      );
    }
  });

  testWidgets('B3: аура в шапке ленты — светлая и тёмная', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(960, 360);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    for (final Brightness brightness in Brightness.values) {
      await tester.pumpWidget(
        MaterialApp(
          debugShowCheckedModeBanner: false,
          locale: const Locale('ru'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: ruLocalizationDelegates,
          theme: brightness == Brightness.dark
              ? AppTheme.dark()
              : AppTheme.light(),
          home: Scaffold(
            // Аура занимает всю область шапки, как на реальном экране.
            body: Stack(
              children: <Widget>[
                const Positioned.fill(child: AppHeaderAura(strength: 0.7)),
                Align(
                  alignment: Alignment.topCenter,
                  child: Padding(
                    padding: const EdgeInsets.only(top: 28),
                    child: Builder(
                      builder: (BuildContext context) => Text(
                        'ЛЕНТА',
                        style: FeedTheme.label(
                          context,
                          color: FeedTheme.muted(context),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile(
          '$_shotDir/b3_feed_header_aura_${brightness.name}.png',
        ),
      );
    }
  });

  testWidgets('B2: границы тёмной темы (панель и разделитель)', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(920, 520);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    final ColorScheme scheme = AppColors.darkScheme();
    await tester.pumpWidget(
      _host(
        Container(
          width: 380,
          height: 160,
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: AppColors.deckSurface(scheme),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: AppColors.cardBoundary(scheme), width: 1),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              const Text(
                'Граница карточки: 3,21:1 к поверхности',
                style: TextStyle(color: Color(0xFFECF0F7)),
              ),
              const SizedBox(height: 12),
              Divider(color: AppColors.deckCardDivider(scheme), height: 1),
              const SizedBox(height: 12),
              const Text(
                'Разделитель: 1,9:1 (декоративный)',
                style: TextStyle(color: Color(0xFFB3BDCD)),
              ),
            ],
          ),
        ),
        brightness: Brightness.dark,
      ),
    );
    await tester.pumpAndSettle();
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('$_shotDir/b2_dark_boundaries.png'),
    );
  });

  testWidgets('B3: обложки трёх узоров', (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1800, 400);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      _host(
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: <Widget>[
            for (final DeckCoverPattern pattern in DeckCoverPattern.values)
              Padding(
                padding: const EdgeInsets.all(8),
                child: Container(
                  width: 260,
                  height: 120,
                  clipBehavior: Clip.antiAlias,
                  decoration: BoxDecoration(
                    color: AppColors.deckSurface(AppColors.darkScheme()),
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(
                      color: AppColors.cardBoundary(AppColors.darkScheme()),
                    ),
                  ),
                  child: DeckCoverArt(
                    deckId: 'deck-${pattern.name}',
                    pattern: pattern,
                  ),
                ),
              ),
          ],
        ),
        brightness: Brightness.dark,
      ),
    );
    await tester.pumpAndSettle();
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('$_shotDir/b3_cover_patterns_dark.png'),
    );
  });
}
