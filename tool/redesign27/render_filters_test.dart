// Скриншот-харнесс REDESIGN-27: матрица реальных Flutter-рендеров главной.
//
//   $env:R27_OUT = '../../Redesign/audit/final/home/r27/before'
//   fvm flutter test tool/redesign27/render_filters_test.dart --no-pub --update-goldens
//
// Каталог `tool/` не входит в CI; PNG пишутся в каталог из R27_OUT
// (по умолчанию `Redesign/audit/final/home/r27/after`). Матрица:
// 320×720, 360×800, 390×844, 430×932, 1280×800 × 100/130/150 %.
@Tags(<String>['golden'])
library;

import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' hide Card;

import 'package:tezo/domain/decks/deck.dart';
import 'package:tezo/domain/decks/deck_summary.dart';

import '../../test/helpers/decks_fakes.dart';
import '../../test/helpers/pump_app.dart';

const String _assetDir = 'build/windows/x64/runner/Debug/data/flutter_assets';
const String _defaultShotDir = '../../Redesign/audit/final/home/r27/after';

String get _shotDir =>
    Platform.environment['R27_OUT']?.trim().isNotEmpty == true
    ? Platform.environment['R27_OUT']!.trim()
    : _defaultShotDir;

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
    await load(
      'MaterialIcons',
      'C:/Users/piotr/fvm/versions/3.47.9/bin/cache/artifacts/material_fonts/'
          'materialicons-regular.otf',
    );
  }
}

DeckSummary _summary({
  required String id,
  required String name,
  required int total,
  required int newCards,
  required int inProgress,
  required int due,
}) {
  return DeckSummary(
    deck: Deck(
      id: id,
      name: name,
      settings: const <String, Object?>{},
      createdAt: DateTime(2026, 11, 12),
      updatedAt: DateTime(2026, 11, 12),
    ),
    totalCards: total,
    newCards: newCards,
    inProgressCards: inProgress,
    dueCards: due,
  );
}

List<DeckSummary> _fiveDecks() => <DeckSummary>[
  _summary(
    id: 'deck-1',
    name: 'История России',
    total: 120,
    newCards: 40,
    inProgress: 80,
    due: 25,
  ),
  _summary(
    id: 'deck-2',
    name: 'Биология клетки',
    total: 48,
    newCards: 12,
    inProgress: 36,
    due: 9,
  ),
  _summary(
    id: 'deck-3',
    name: 'Квантовая механика и статистика',
    total: 48,
    newCards: 0,
    inProgress: 48,
    due: 3,
  ),
  _summary(
    id: 'deck-4',
    name: 'Английские идиомы',
    total: 64,
    newCards: 0,
    inProgress: 64,
    due: 0,
  ),
  _summary(
    id: 'deck-5',
    name: 'Органическая химия',
    total: 20,
    newCards: 20,
    inProgress: 0,
    due: 0,
  ),
];

void main() {
  setUpAll(() async {
    Directory(_shotDir).createSync(recursive: true);
    await _loadFonts();
  });

  Future<void> pumpHome(
    WidgetTester tester, {
    required Size logicalSize,
    double textScale = 1,
  }) async {
    final double dpr = logicalSize.width >= 800 ? 1 : 2;
    tester.view.physicalSize = logicalSize * dpr;
    tester.view.devicePixelRatio = dpr;
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      appWithAppRouter(
        overrides: decksOverrides(
          deckRepository: FakeDeckRepository(summaries: _fiveDecks()),
        ),
        initialLocation: '/',
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> shoot(WidgetTester tester, String name) async {
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('$_shotDir/$name.png'),
    );
  }

  for (final Size size in const <Size>[
    Size(320, 720),
    Size(360, 800),
    Size(390, 844),
    Size(430, 932),
    Size(1280, 800),
  ]) {
    for (final int percent in const <int>[100, 130, 150]) {
      final double scale = percent / 100;
      final String name =
          'home_${size.width.toInt()}x${size.height.toInt()}'
          '_text$percent';
      testWidgets(name, (WidgetTester tester) async {
        await pumpHome(tester, logicalSize: size, textScale: scale);
        expect(tester.takeException(), isNull);
        await shoot(tester, name);
      });
    }
  }
}
