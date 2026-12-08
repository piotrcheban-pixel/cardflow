// Скриншот-харнесс REDESIGN-26: реальные Flutter-рендеры главной.
//
//   fvm flutter test tool/redesign26/render_home_test.dart --no-pub --update-goldens
//
// Каталог `tool/` не входит в CI; PNG пишутся в
// `Redesign/audit/final/home/flutter/`.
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

const String _shotDir = '../../Redesign/audit/final/home/flutter';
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

List<DeckSummary> _oneDeck() => <DeckSummary>[_fiveDecks().first];

void main() {
  setUpAll(() async {
    Directory(_shotDir).createSync(recursive: true);
    await _loadFonts();
  });

  Future<void> pumpHome(
    WidgetTester tester, {
    required Size logicalSize,
    required List<DeckSummary> summaries,
    double textScale = 1,
    double dpr = 2,
  }) async {
    tester.view.physicalSize = logicalSize * dpr;
    tester.view.devicePixelRatio = dpr;
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      appWithAppRouter(
        overrides: decksOverrides(
          deckRepository: FakeDeckRepository(summaries: summaries),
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

  testWidgets('360×800 · 5 колод', (WidgetTester tester) async {
    await pumpHome(
      tester,
      logicalSize: const Size(360, 800),
      summaries: _fiveDecks(),
    );
    expect(tester.takeException(), isNull);
    await shoot(tester, 'home_360x800_5decks');
  });

  testWidgets('1280×800 · 5 колод', (WidgetTester tester) async {
    await pumpHome(
      tester,
      logicalSize: const Size(1280, 800),
      summaries: _fiveDecks(),
      dpr: 1,
    );
    expect(tester.takeException(), isNull);
    await shoot(tester, 'home_1280x800_5decks');
  });

  testWidgets('1600×900 · 5 колод', (WidgetTester tester) async {
    await pumpHome(
      tester,
      logicalSize: const Size(1600, 900),
      summaries: _fiveDecks(),
      dpr: 1,
    );
    expect(tester.takeException(), isNull);
    await shoot(tester, 'home_1600x900_5decks');
  });

  testWidgets('1920×1080 · 5 колод', (WidgetTester tester) async {
    await pumpHome(
      tester,
      logicalSize: const Size(1920, 1080),
      summaries: _fiveDecks(),
      dpr: 1,
    );
    expect(tester.takeException(), isNull);
    await shoot(tester, 'home_1920x1080_5decks');
  });

  testWidgets('360×800 · 0 колод', (WidgetTester tester) async {
    await pumpHome(
      tester,
      logicalSize: const Size(360, 800),
      summaries: const <DeckSummary>[],
    );
    expect(tester.takeException(), isNull);
    await shoot(tester, 'home_360x800_empty');
  });

  testWidgets('1280×800 · 0 колод', (WidgetTester tester) async {
    await pumpHome(
      tester,
      logicalSize: const Size(1280, 800),
      summaries: const <DeckSummary>[],
      dpr: 1,
    );
    expect(tester.takeException(), isNull);
    await shoot(tester, 'home_1280x800_empty');
  });

  testWidgets('360×800 · 1 колода', (WidgetTester tester) async {
    await pumpHome(
      tester,
      logicalSize: const Size(360, 800),
      summaries: _oneDeck(),
    );
    expect(tester.takeException(), isNull);
    await shoot(tester, 'home_360x800_1deck');
  });

  testWidgets('1280×800 · 1 колода', (WidgetTester tester) async {
    await pumpHome(
      tester,
      logicalSize: const Size(1280, 800),
      summaries: _oneDeck(),
      dpr: 1,
    );
    expect(tester.takeException(), isNull);
    await shoot(tester, 'home_1280x800_1deck');
  });

  testWidgets('320×720 · 5 колод · 150 %', (WidgetTester tester) async {
    await pumpHome(
      tester,
      logicalSize: const Size(320, 720),
      summaries: _fiveDecks(),
      textScale: 1.5,
    );
    expect(tester.takeException(), isNull);
    await shoot(tester, 'home_320x720_5decks_text150');
  });

  testWidgets('360×800 · 5 колод · 150 %', (WidgetTester tester) async {
    await pumpHome(
      tester,
      logicalSize: const Size(360, 800),
      summaries: _fiveDecks(),
      textScale: 1.5,
    );
    expect(tester.takeException(), isNull);
    await shoot(tester, 'home_360x800_5decks_text150');
  });

  testWidgets('800×600 · 5 колод · 150 %', (WidgetTester tester) async {
    await pumpHome(
      tester,
      logicalSize: const Size(800, 600),
      summaries: _fiveDecks(),
      textScale: 1.5,
      dpr: 1,
    );
    expect(tester.takeException(), isNull);
    await shoot(tester, 'home_800x600_5decks_text150');
  });
}
