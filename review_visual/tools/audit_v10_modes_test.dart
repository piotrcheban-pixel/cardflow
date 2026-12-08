// Аудит v10, гейт G10: «Тренировка» на низком окне.
//
// Коммит e2cc427 менял карточку «Классики» и «Ленты»; «Тренировка» использует
// тот же ReviewCardView, поэтому проверяется на окне 844×390 физ. (562×260 лог.)
// и 844×390/533×400 лог.: переполнений нет, все четыре оценки доступны и лежат
// внутри карточки, текст читается/прокручивается.
//
// Run:
//   fvm flutter test review_visual/tools/audit_v10_modes_test.dart --no-pub
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' hide Card;

import 'package:tezo/domain/cards/card.dart';
import 'package:tezo/domain/decks/deck_summary.dart';

import '../../test/helpers/decks_fakes.dart';
import '../../test/helpers/pump_app.dart';
import '../../test/helpers/review_fakes.dart';

const String _assets = 'build/windows/x64/runner/Debug/data/flutter_assets';
const String _outDir = 'review_visual/screenshots/v10';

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

List<Override> _overrides() => decksOverrides(
  deckRepository: FakeDeckRepository(
    summaries: <DeckSummary>[
      makeSummary(id: 'deck-1', name: 'Электротехника', totalCards: 4),
    ],
  ),
  cardRepository: FakeCardRepository(
    cards: <Card>[
      for (int i = 1; i <= 4; i++)
        makeCard(
          id: 'card-$i',
          deckId: 'deck-1',
          front: kFront,
          back: kBack,
          createdAt: DateTime.utc(2026, 11, 13, 10),
        ),
    ],
  ),
  reviewRepository: FakeReviewRepository(),
  practiceRepository: FakePracticeRepository(),
);

Future<void> _pump(WidgetTester tester, String location, Size size) async {
  tester.view.devicePixelRatio = 1.0;
  tester.view.physicalSize = size;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    appWithRouter(
      overrides: _overrides(),
      routes: decksRoutes(),
      initialLocation: location,
    ),
  );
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

void _report(WidgetTester tester, String label) {
  final Finder card = find.byKey(const ValueKey<String>('practice-card'));
  final Size viewport = tester.view.physicalSize / tester.view.devicePixelRatio;
  final String cardText = card.evaluate().isEmpty
      ? 'no-card'
      : 'card=${tester.getSize(card).width.toStringAsFixed(1)}x'
            '${tester.getSize(card).height.toStringAsFixed(1)} '
            'rect=${tester.getRect(card).left.toStringAsFixed(1)},'
            '${tester.getRect(card).top.toStringAsFixed(1)}';
  final Finder good = find.byKey(const ValueKey<String>('review-rating-good'));
  String ratings = 'ratings=none';
  if (good.evaluate().isNotEmpty) {
    final Rect r = tester.getRect(good);
    final Rect c = tester.getRect(card);
    final Finder again = find.byKey(
      const ValueKey<String>('review-rating-again'),
    );
    final Finder easy = find.byKey(
      const ValueKey<String>('review-rating-easy'),
    );
    final bool row1 =
        again.evaluate().isNotEmpty &&
        tester.getRect(again).top == r.top &&
        tester.getRect(easy).top == r.top;
    final bool inside = r.bottom <= c.bottom + 0.5 && r.top >= c.top - 0.5;
    ratings =
        'rating=${r.width.toStringAsFixed(1)}x${r.height.toStringAsFixed(1)} '
        'oneRow=$row1 insideCard=$inside';
  }
  // ignore: avoid_print
  print(
    'MODES $label viewport=${viewport.width.toStringAsFixed(0)}x'
    '${viewport.height.toStringAsFixed(0)} $cardText $ratings',
  );
  final Finder reveal = find.byKey(const ValueKey<String>('practice-reveal'));
  // ignore: avoid_print
  print(
    'REVEAL $label '
    '${reveal.evaluate().isEmpty ? 'none' : tester.getSize(reveal).toString()}',
  );
  final Object? ex = tester.takeException();
  // ignore: avoid_print
  print(
    'MODES_EXC $label ${ex == null ? 'none' : ex.toString().split('\n').first}',
  );
  if (card.evaluate().isNotEmpty) {
    double maxExtent = 0;
    for (final Element e
        in find
            .descendant(of: card, matching: find.byType(Scrollable))
            .evaluate()) {
      final ScrollableState s = (e as StatefulElement).state as ScrollableState;
      maxExtent = maxExtent > s.position.maxScrollExtent
          ? maxExtent
          : s.position.maxScrollExtent;
    }
    int scrollbars = 0;
    int thumbs = 0;
    for (final Element e
        in find
            .descendant(of: card, matching: find.byType(Scrollbar))
            .evaluate()) {
      scrollbars++;
      final Scrollbar sb = e.widget as Scrollbar;
      if (sb.thumbVisibility == true) thumbs++;
    }
    // ignore: avoid_print
    print(
      'SCROLL $label maxExtent=${maxExtent.toStringAsFixed(1)} '
      'scrollbars=$scrollbars thumbVisible=$thumbs',
    );
  }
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

  const Map<String, Size> sizes = <String, Size>{
    '562x260': Size(562, 260),
    '844x390': Size(844, 390),
    '533x400': Size(533, 400),
  };

  for (final MapEntry<String, Size> e in sizes.entries) {
    testWidgets('TRAINING ${e.key}', (WidgetTester tester) async {
      await _pump(tester, '/decks/deck-1/practice', e.value);
      final Finder card = find.byKey(const ValueKey<String>('practice-card'));
      if (card.evaluate().isNotEmpty) {
        await tester.tap(card);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 320));
        await tester.pump(const Duration(milliseconds: 260));
        await tester.pump(const Duration(milliseconds: 120));
      }
      _report(tester, 'practice-${e.key}-A');
      await _shoot(tester, 'v10practice_${e.key}_A');
    }, timeout: const Timeout(Duration(seconds: 180)));
  }
}
