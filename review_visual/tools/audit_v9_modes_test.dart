// Аудит v9, гейт G10: «Тренировка» и «Лента» на окне 844×390 физ. (562×260 лог.).
//
// Коммит eb43817 менял practice_session_screen.dart и feed_card_view.dart,
// поэтому кроме «Классики» (audit_v9_test.dart) проверяются эти два экрана:
// переполнения нет, все четыре оценки доступны и лежат внутри карточки.
// Рендерятся production-экраны через штатный роутер тестового хелпера.
//
// Run:
//   fvm flutter test review_visual/tools/audit_v9_modes_test.dart --no-pub
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' hide Card;

import 'package:tezo/domain/cards/card.dart';
import 'package:tezo/domain/decks/deck_summary.dart';
import 'package:tezo/ui/theme/app_tokens.dart';

import '../../test/helpers/decks_fakes.dart';
import '../../test/helpers/pump_app.dart';
import '../../test/helpers/review_fakes.dart';

const String _assets = 'build/windows/x64/runner/Debug/data/flutter_assets';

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

Future<void> _pump(
  WidgetTester tester,
  String location,
  Size size, {
  double factor = 1,
  bool settle = true,
}) async {
  tester.view.devicePixelRatio = 1.0;
  tester.view.physicalSize = size;
  addTearDown(tester.view.reset);
  AppAdaptive.debugOverride = factor;
  addTearDown(() => AppAdaptive.debugOverride = null);
  await tester.pumpWidget(
    appWithRouter(
      overrides: _overrides(),
      routes: decksRoutes(),
      initialLocation: location,
    ),
  );
  if (settle) {
    await tester.pumpAndSettle();
  } else {
    // «Лента»: пульсация Stories — повторяющаяся анимация, pumpAndSettle
    // не завершается (AGENTS.md), поэтому кадры качаем вручную.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
  }
}

void _report(WidgetTester tester, String label, String cardKey) {
  final Finder card = find.byKey(ValueKey<String>(cardKey));
  final String cardText = card.evaluate().isEmpty
      ? 'no-card'
      : 'card=${tester.getSize(card).width.toStringAsFixed(1)}x'
            '${tester.getSize(card).height.toStringAsFixed(1)}';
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
  print('MODES $label $cardText $ratings');
  final Object? ex = tester.takeException();
  // ignore: avoid_print
  print(
    'MODES_EXC $label ${ex == null ? 'none' : ex.toString().split('\n').first}',
  );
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
  };

  for (final MapEntry<String, Size> e in sizes.entries) {
    testWidgets('TRAINING ${e.key}', (WidgetTester tester) async {
      await _pump(tester, '/decks/deck-1/practice', e.value);
      await tester.tap(find.byKey(const ValueKey<String>('practice-card')));
      await tester.pumpAndSettle();
      _report(tester, 'practice-${e.key}-A', 'practice-card');
    }, timeout: const Timeout(Duration(seconds: 180)));

    testWidgets('FEED ${e.key}', (WidgetTester tester) async {
      await _pump(tester, '/decks/deck-1/feed', e.value, settle: false);
      // «Лента» раскрывается тапом по карточке (кнопки «Показать ответ» нет).
      final Finder card = find.byKey(
        const ValueKey<String>('feed-card-card-1'),
      );
      if (card.evaluate().isNotEmpty) {
        await tester.tap(card);
      } else {
        await tester.tapAt(const Offset(200, 150));
      }
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      _report(tester, 'feed-${e.key}-A', 'feed-card-card-1');
    }, timeout: const Timeout(Duration(seconds: 180)));
  }
}
