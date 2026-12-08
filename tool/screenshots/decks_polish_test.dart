// Скриншоты REDESIGN-04.1 (финальная визуальная полировка главной).
//
//   fvm flutter build windows --debug
//   fvm flutter test tool/screenshots/decks_polish_test.dart --no-pub \
//       --update-goldens
//
// PNG пишутся в `Redesign/implementation/screenshots/final-polish/` и
// сравниваются с утверждённым макетом (390 × 844) и матрицей 360/430.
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

const String _shotDir =
    '../../Redesign/implementation/screenshots/final-polish';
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
  required int due,
}) {
  final DateTime now = DateTime.now();
  return DeckSummary(
    deck: Deck(
      id: id,
      name: name,
      settings: const <String, Object?>{},
      createdAt: now,
      updatedAt: now,
    ),
    totalCards: total,
    newCards: newCards,
    inProgressCards: total - newCards,
    dueCards: due,
  );
}

List<DeckSummary> _oneDeck() => <DeckSummary>[
  _summary(
    id: 'deck-1',
    name: 'Электротехника',
    total: 32,
    newCards: 28,
    due: 4,
  ),
];

List<DeckSummary> _fiveDecks() => <DeckSummary>[
  _summary(
    id: 'deck-1',
    name: 'История России',
    total: 120,
    newCards: 40,
    due: 25,
  ),
  _summary(
    id: 'deck-2',
    name: 'Органическая химия',
    total: 20,
    newCards: 20,
    due: 0,
  ),
  _summary(
    id: 'deck-3',
    name: 'Квантовая механика',
    total: 48,
    newCards: 28,
    due: 12,
  ),
  _summary(
    id: 'deck-4',
    name: 'Электротехника',
    total: 32,
    newCards: 28,
    due: 4,
  ),
  _summary(
    id: 'deck-5',
    name: 'Английские идиомы',
    total: 64,
    newCards: 0,
    due: 0,
  ),
];

void main() {
  setUpAll(() async {
    Directory(_shotDir).createSync(recursive: true);
    await _loadFonts();
  });

  Future<void> pumpDecks(
    WidgetTester tester, {
    required Size logicalSize,
    required List<DeckSummary> summaries,
    double textScale = 1,
  }) async {
    const double dpr = 2;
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

  for (final Size size in const <Size>[Size(360, 800), Size(430, 932)]) {
    final String tag = '${size.width.toInt()}x${size.height.toInt()}';
    testWidgets('$tag: одна колода', (WidgetTester tester) async {
      await pumpDecks(tester, logicalSize: size, summaries: _oneDeck());
      await shoot(tester, '${tag}_1deck');
    });
    testWidgets('$tag: пять колод', (WidgetTester tester) async {
      await pumpDecks(tester, logicalSize: size, summaries: _fiveDecks());
      await shoot(tester, '${tag}_5decks');
    });
    testWidgets('$tag: пустое состояние', (WidgetTester tester) async {
      await pumpDecks(
        tester,
        logicalSize: size,
        summaries: const <DeckSummary>[],
      );
      await shoot(tester, '${tag}_empty');
    });
  }

  testWidgets('390x844: одна колода', (WidgetTester tester) async {
    await pumpDecks(
      tester,
      logicalSize: const Size(390, 844),
      summaries: _oneDeck(),
    );
    await shoot(tester, '390x844_1deck');
  });

  testWidgets('390x844: пять колод', (WidgetTester tester) async {
    await pumpDecks(
      tester,
      logicalSize: const Size(390, 844),
      summaries: _fiveDecks(),
    );
    await shoot(tester, '390x844_5decks');
  });

  testWidgets('390x844: пять колод, полный контент', (
    WidgetTester tester,
  ) async {
    await pumpDecks(
      tester,
      logicalSize: const Size(390, 1666),
      summaries: _fiveDecks(),
    );
    await shoot(tester, '390x844_5decks_full');
  });

  testWidgets('390x844: пустое состояние', (WidgetTester tester) async {
    await pumpDecks(
      tester,
      logicalSize: const Size(390, 844),
      summaries: const <DeckSummary>[],
    );
    await shoot(tester, '390x844_empty');
  });

  for (final Size size in const <Size>[Size(360, 800), Size(390, 844)]) {
    final String tag = '${size.width.toInt()}x${size.height.toInt()}';
    for (final double scale in <double>[1.3, 1.5]) {
      final String scaleTag = '${(scale * 100).round()}';
      testWidgets('$tag: кегль $scaleTag %', (WidgetTester tester) async {
        await pumpDecks(
          tester,
          logicalSize: size,
          summaries: _oneDeck(),
          textScale: scale,
        );
        await shoot(tester, '${tag}_text$scaleTag');
      });
    }
  }
}
