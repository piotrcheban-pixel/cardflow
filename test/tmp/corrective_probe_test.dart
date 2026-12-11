import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart' show FontLoader, rootBundle;
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' hide Card;

import 'package:tezo/domain/cards/card.dart';
import 'package:tezo/domain/decks/deck_summary.dart';

import '../helpers/decks_fakes.dart';
import '../helpers/pump_app.dart';
import '../helpers/review_fakes.dart';

/// ВРЕМЕННЫЙ аудит P1/P2: рендер реальных экранов с КРАЙНИМИ значениями
/// счётчиков (4-5 цифр), реальными шрифтами и детектором обрезки.
void main() {
  final GlobalKey key = GlobalKey();
  final Directory out = Directory('orchestration/runtime/corrective');
  final List<Map<String, Object?>> report = <Map<String, Object?>>[];

  setUpAll(() async {
    final FontLoader inter = FontLoader('Inter')
      ..addFont(rootBundle.load('assets/fonts/Inter-Variable.ttf'));
    final FontLoader manrope = FontLoader('Manrope')
      ..addFont(rootBundle.load('assets/fonts/Manrope-Variable.ttf'));
    await inter.load();
    await manrope.load();
  });

  List<Card> cards(int count) => <Card>[
    for (var index = 0; index < count; index++)
      makeCard(
        id: 'card-$index',
        deckId: 'deck-1',
        front: 'Вопрос $index: что такое электрическое напряжение?',
        back: 'Напряжение — работа поля по переносу единичного заряда.',
        createdAt: DateTime.utc(2026, 11, 1, 10, index),
        due: DateTime.utc(2026, 11, 20, 10, index),
        state: index < 4 ? CardState.newCard : CardState.review,
      ),
  ];

  /// Крайние значения: 5-значные счётчики и много циклов.
  List<Override> overrides() => decksOverrides(
    deckRepository: FakeDeckRepository(
      summaries: <DeckSummary>[
        makeSummary(
          id: 'deck-1',
          name: 'Электротехника и электроснабжение',
          totalCards: 12345,
          newCards: 1234,
          dueCards: 9876,
        ),
        makeSummary(
          id: 'deck-2',
          name: 'Биология клетки',
          totalCards: 980,
          newCards: 12,
          dueCards: 968,
        ),
      ],
    ),
    cardRepository: FakeCardRepository(cards: cards(12)),
    reviewRepository: FakeReviewRepository(),
  );

  Future<void> shoot(
    WidgetTester tester, {
    required String name,
    required ui.Size size,
    required String route,
    required ui.Brightness brightness,
    required double scale,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = scale;
    tester.platformDispatcher.platformBrightnessTestValue = brightness;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
    await tester.pumpWidget(
      RepaintBoundary(
        key: key,
        child: appWithAppRouter(overrides: overrides(), initialLocation: route),
      ),
    );
    for (var frame = 0; frame < 20; frame++) {
      await tester.pump(const Duration(milliseconds: 40));
    }

    // Детектор: текст вне экрана или вне ближайшего клиппинг-предка.
    final List<String> offenders = <String>[];
    for (final Element element in find.byType(Text).evaluate()) {
      final RenderObject? render = element.renderObject;
      if (render is! RenderParagraph || !render.hasSize) continue;
      final String text = render.text.toPlainText().trim();
      if (text.isEmpty) continue;
      final ui.Rect rect = MatrixUtils.transformRect(
        render.getTransformTo(null),
        Offset.zero & render.size,
      );
      if (rect.left < -0.5 || rect.right > size.width + 0.5) {
        offenders.add(
          'OUT "$text" ${rect.left.toStringAsFixed(1)}..'
          '${rect.right.toStringAsFixed(1)}',
        );
        continue;
      }
      RenderObject? parent = render.parent;
      while (parent != null) {
        if (parent is RenderAbstractViewport) break;
        if (parent is RenderBox && parent.hasSize) {
          final bool clips =
              parent is RenderClipRect ||
              parent is RenderClipRRect ||
              parent is RenderClipPath;
          if (clips) {
            final ui.Rect clip = MatrixUtils.transformRect(
              parent.getTransformTo(null),
              Offset.zero & parent.size,
            );
            if (!clip.inflate(1).contains(rect.topLeft) ||
                !clip.inflate(1).contains(rect.bottomRight)) {
              offenders.add(
                'CLIP "$text" ${rect.left.toStringAsFixed(1)}..'
                '${rect.right.toStringAsFixed(1)} / '
                'clip ${clip.left.toStringAsFixed(1)}..'
                '${clip.right.toStringAsFixed(1)}',
              );
            }
            break;
          }
        }
        parent = parent.parent;
      }
    }
    if (offenders.isNotEmpty) {
      report.add(<String, Object?>{'shot': name, 'offenders': offenders});
    }

    final RenderRepaintBoundary boundary =
        key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    ByteData? data;
    await tester.runAsync(() async {
      final ui.Image image = await boundary.toImage(pixelRatio: 2);
      data = await image.toByteData(format: ui.ImageByteFormat.png);
    });
    out.createSync(recursive: true);
    File('${out.path}/$name.png')
        .writeAsBytesSync(data!.buffer.asUint8List(), flush: true);
  }

  testWidgets('extreme counters', (WidgetTester tester) async {
    for (final ui.Size size in <ui.Size>[
      const ui.Size(320, 720),
      const ui.Size(360, 800),
      const ui.Size(390, 844),
      const ui.Size(430, 932),
      const ui.Size(620, 900),
      const ui.Size(800, 900),
      const ui.Size(1024, 900),
    ]) {
      final String suffix = '${size.width.toInt()}';
      for (final double scale in <double>[1, 1.15, 1.3, 1.5]) {
        final String s = '${(scale * 100).round()}';
        await shoot(
          tester,
          name: 'decks-$suffix-x$s-light',
          size: size,
          route: '/',
          brightness: ui.Brightness.light,
          scale: scale,
        );
        await shoot(
          tester,
          name: 'decks-$suffix-x$s-dark',
          size: size,
          route: '/',
          brightness: ui.Brightness.dark,
          scale: scale,
        );
      }
      await shoot(
        tester,
        name: 'deck-$suffix',
        size: size,
        route: '/decks/deck-1',
        brightness: ui.Brightness.light,
        scale: 1,
      );
    }
    File('${out.path}/offenders.json')
        .writeAsStringSync(const JsonEncoder.withIndent(' ').convert(report));
    // ignore: avoid_print
    print('OFFENDERS_JSON ${out.path}/offenders.json');
    for (final Map<String, Object?> item in report) {
      // ignore: avoid_print
      print('SHOT ${item['shot']}:');
      for (final Object? line in item['offenders']! as List<Object?>) {
        // ignore: avoid_print
        print('  $line');
      }
    }
  });
}
