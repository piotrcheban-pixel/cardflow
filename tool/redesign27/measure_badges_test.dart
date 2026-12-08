// Измерительный харнесс REDESIGN-27: фактические размеры круглых счётчиков.
//
//   fvm flutter test tool/redesign27/measure_badges_test.dart --no-pub
//
// Печатает таблицы: диаметр по значениям 0/1/5/9/10/37/99/100 и масштабам
// 100/130/150 %, а также геометрию production-ленты на 320/360/390/430/1280.
@Tags(<String>['golden'])
library;

import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' hide Card;

import 'package:tezo/domain/decks/deck.dart';
import 'package:tezo/domain/decks/deck_summary.dart';
import 'package:tezo/ui/components/app_filter_chip.dart';

import '../../test/helpers/decks_fakes.dart';
import '../../test/helpers/pump_app.dart';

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
}

DeckSummary _summary(
  String id,
  String name,
  int total,
  int newCards,
  int inProgress,
  int due,
) => DeckSummary(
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

List<DeckSummary> _fiveDecks() => <DeckSummary>[
  _summary('d1', 'История России', 120, 40, 80, 25),
  _summary('d2', 'Биология клетки', 48, 12, 36, 9),
  _summary('d3', 'Квантовая механика и статистика', 48, 0, 48, 3),
  _summary('d4', 'Английские идиомы', 64, 0, 64, 0),
  _summary('d5', 'Органическая химия', 20, 20, 0, 0),
];

void main() {
  setUpAll(_loadFonts);

  testWidgets('диаметры по значениям и масштабам', (WidgetTester tester) async {
    const List<int> values = <int>[0, 1, 5, 9, 10, 37, 99, 100];
    for (final double scale in <double>[1, 1.3, 1.5]) {
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      int selected = 0;
      await tester.pumpWidget(
        appWithHome(
          overrides: const <Override>[],
          home: Scaffold(
            body: Center(
              child: StatefulBuilder(
                builder: (BuildContext context, StateSetter setState) => Wrap(
                  spacing: 4,
                  runSpacing: 8,
                  children: <Widget>[
                    for (int index = 0; index < values.length; index++)
                      AppFilterChip(
                        key: ValueKey<String>('chip-$index'),
                        label: 'F$index',
                        count: values[index],
                        selected: selected == index,
                        onPressed: () => setState(() => selected = index),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final StringBuffer row = StringBuffer('SCALE ${(scale * 100).round()}%:');
      for (int index = 0; index < values.length; index++) {
        final Finder badge = find.descendant(
          of: find.byKey(ValueKey<String>('chip-$index')),
          matching: find.byKey(AppFilterChip.countBadgeKey),
        );
        final Rect badgeRect = tester.getRect(badge);
        final Rect chipRect = tester.getRect(
          find.descendant(
            of: find.byKey(ValueKey<String>('chip-$index')),
            matching: find.byType(AnimatedContainer),
          ),
        );
        row.write(
          ' ${values[index]}→${badgeRect.width.toStringAsFixed(1)}×'
          '${badgeRect.height.toStringAsFixed(1)}'
          '(chip ${chipRect.height.toStringAsFixed(1)})',
        );
      }
      // ignore: avoid_print
      print(row);
    }
  });

  testWidgets('production-лента по вьюпортам', (WidgetTester tester) async {
    for (final Size size in const <Size>[
      Size(320, 720),
      Size(360, 800),
      Size(390, 844),
      Size(430, 932),
      Size(1280, 800),
    ]) {
      for (final double scale in <double>[1, 1.3, 1.5]) {
        final double dpr = size.width >= 800 ? 1 : 2;
        tester.view.physicalSize = size * dpr;
        tester.view.devicePixelRatio = dpr;
        tester.platformDispatcher.textScaleFactorTestValue = scale;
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
        final StringBuffer line = StringBuffer(
          'VIEW ${size.width.toInt()}x${size.height.toInt()}'
          '@${(scale * 100).round()}%:',
        );
        for (final String name in <String>[
          'all',
          'withNewCards',
          'inProgress',
          'due',
        ]) {
          final Finder chip = find.byKey(
            ValueKey<String>('decks-filter-$name'),
          );
          final Rect badgeRect = tester.getRect(
            find.descendant(
              of: chip,
              matching: find.byKey(AppFilterChip.countBadgeKey),
            ),
          );
          final Rect chipRect = tester.getRect(
            find.descendant(of: chip, matching: find.byType(AnimatedContainer)),
          );
          line.write(
            ' $name ${badgeRect.width.toStringAsFixed(1)}×'
            '${badgeRect.height.toStringAsFixed(1)}/chip'
            '${chipRect.height.toStringAsFixed(1)}',
          );
        }
        final Finder strip = find.byKey(
          const ValueKey<String>('decks-filter-strip'),
        );
        final ScrollableState scrollable = tester.state<ScrollableState>(
          find.descendant(of: strip, matching: find.byType(Scrollable)),
        );
        final Rect allChip = tester.getRect(
          find.byKey(const ValueKey<String>('decks-filter-all')),
        );
        final Rect dueChip = tester.getRect(
          find.byKey(const ValueKey<String>('decks-filter-due')),
        );
        line.write(
          ' | row=${dueChip.top.round() == allChip.top.round() ? 1 : 2}'
          ' scroll=${scrollable.position.maxScrollExtent.toStringAsFixed(0)}',
        );
        // ignore: avoid_print
        print(line);
      }
    }
  });
}
