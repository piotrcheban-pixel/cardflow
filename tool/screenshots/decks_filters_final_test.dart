// Финальные скриншоты фильтров REDESIGN-05 (вариант A «Compact Chips»).
//
//   fvm flutter build windows --debug
//   fvm flutter test tool/screenshots/decks_filters_final_test.dart --no-pub \
//       --update-goldens
//
// PNG: `Redesign/implementation/screenshots/final-filters/`.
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
    '../../Redesign/implementation/screenshots/final-filters';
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
  int? inProgress,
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
    inProgressCards: inProgress ?? total - newCards,
    dueCards: due,
  );
}

List<DeckSummary> _fiveDecks() => <DeckSummary>[
  _summary(id: 'd1', name: 'История России', total: 120, newCards: 40, due: 25),
  _summary(
    id: 'd2',
    name: 'Органическая химия',
    total: 20,
    newCards: 20,
    due: 0,
  ),
  _summary(
    id: 'd3',
    name: 'Квантовая механика',
    total: 48,
    newCards: 28,
    due: 12,
  ),
  _summary(id: 'd4', name: 'Электротехника', total: 32, newCards: 28, due: 4),
  _summary(id: 'd5', name: 'Английские идиомы', total: 64, newCards: 0, due: 0),
];

List<DeckSummary> _reviewedDecks() => <DeckSummary>[
  _summary(id: 'r1', name: 'История России', total: 0, newCards: 0, due: 0),
  _summary(id: 'r2', name: 'Органическая химия', total: 0, newCards: 0, due: 0),
  _summary(id: 'r3', name: 'Квантовая механика', total: 0, newCards: 0, due: 0),
  _summary(id: 'r4', name: 'Электротехника', total: 0, newCards: 0, due: 0),
  _summary(id: 'r5', name: 'Английские идиомы', total: 0, newCards: 0, due: 0),
];

void main() {
  setUpAll(() async {
    Directory(_shotDir).createSync(recursive: true);
    await _loadFonts();
  });

  Future<void> pumpAt(
    WidgetTester tester, {
    required Size size,
    required List<DeckSummary> summaries,
    double textScale = 1,
  }) async {
    const double dpr = 2;
    tester.view.physicalSize = size * dpr;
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

  for (final Size size in const <Size>[
    Size(360, 800),
    Size(390, 844),
    Size(430, 932),
  ]) {
    final String tag = '${size.width.toInt()}x${size.height.toInt()}';
    testWidgets('$tag: 5 колод, ненулевые счётчики', (
      WidgetTester tester,
    ) async {
      await pumpAt(tester, size: size, summaries: _fiveDecks());
      await shoot(tester, '${tag}_5decks');
    });
    testWidgets('$tag: 5 колод, нулевые счётчики фильтров', (
      WidgetTester tester,
    ) async {
      await pumpAt(tester, size: size, summaries: _reviewedDecks());
      await shoot(tester, '${tag}_zero_counts');
    });
  }

  testWidgets('390x844: активен фильтр «Новые»', (WidgetTester tester) async {
    await pumpAt(tester, size: const Size(390, 844), summaries: _fiveDecks());
    final Finder chip = find.byKey(
      const ValueKey<String>('decks-filter-withNewCards'),
    );
    await tester.ensureVisible(chip);
    await tester.pumpAndSettle();
    await tester.tap(chip);
    await tester.pumpAndSettle();
    await shoot(tester, '390x844_active_new');
  });

  for (final Size size in const <Size>[Size(360, 800), Size(390, 844)]) {
    final String tag = '${size.width.toInt()}x${size.height.toInt()}';
    for (final double scale in <double>[1.3, 1.5]) {
      testWidgets('$tag: кегль ${(scale * 100).round()} %', (
        WidgetTester tester,
      ) async {
        await pumpAt(
          tester,
          size: size,
          summaries: _fiveDecks(),
          textScale: scale,
        );
        await shoot(tester, '${tag}_text${(scale * 100).round()}');
      });
    }
  }
}
