// RM-15 / F-13/F-17 · профилирование долгой ленты (probe вне test/).
//
// Запуск:
//   fvm flutter test --no-pub tool/rm15/measure_feed_long_session_test.dart \
//     -r expanded
//
// Что измеряется на ТЕКУЩЕЙ реализации:
//  A. `ShuffleBag`: циклы на посещение, память на цикл/посещение (RSS-дельта на
//     большом N, чтобы шум был меньше сигнала), стоимость `cardAt` подряд и
//     генерация недостающих циклов при переходе на произвольный индекс;
//  B. `FeedSessionEngine._revealed`: память на раскрытое посещение (1M);
//  C. `loadSessionMedia`: сколько байт пула удерживается на старте, если
//     репозиторий читает байты из хранилища (копии, а не те же экземпляры);
//  D. `FeedCardView`: сколько изображений и байт `imageCache` прогревает одна
//     страница при разном размере пула + время до готовности кэша; отдельный
//     случай — пул больше лимита `imageCache` (полный размер фото);
//  E. модель «многочасовой ленты»: 2700 посещений (≈6 ч по 8 с), раскрытия,
//     память и время на весь сценарий.
//
// Это не тест пакета: файл лежит вне `test/` и не входит в полный прогон.
library;

import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:material_ui/material_ui.dart' hide Card;

import 'package:tezo/domain/cards/card.dart';
import 'package:tezo/domain/feed/shuffle_bag.dart';
import 'package:tezo/ui/review/feed/feed_card_view.dart';
import 'package:tezo/ui/review/feed_session_engine.dart';

import '../../test/helpers/decks_fakes.dart';
import '../../test/helpers/pump_app.dart';

List<Card> _pool(int size) => <Card>[
  for (int index = 0; index < size; index++)
    makeCard(
      id: 'card-$index',
      deckId: 'deck-1',
      front: 'Вопрос $index',
      back: 'Ответ $index',
    ),
];

String _mb(int bytes) => (bytes / (1024 * 1024)).toStringAsFixed(1);

// ignore: avoid_print
void _report(String line) => print('RM15 $line');

void main() {
  group('A. ShuffleBag: циклы и память', () {
    test('циклы на посещение и стоимость подряд (пул 20)', () {
      const int poolSize = 20;
      final ShuffleBag bag = ShuffleBag(pool: _pool(poolSize), seed: 7);
      const int visits = 100000;
      int checksum = 0;
      final Stopwatch watch = Stopwatch()..start();
      for (int visit = 0; visit < visits; visit++) {
        checksum += bag.cardAt(visit).id.length;
      }
      watch.stop();
      _report(
        'A1 pool=$poolSize visits=$visits cycles=${bag.generatedCycles} '
        'cyclesPerVisit=${(bag.generatedCycles / visits).toStringAsFixed(4)} '
        'timePerVisitUs=${(watch.elapsedMicroseconds / visits).toStringAsFixed(2)} '
        'rssNow=${_mb(ProcessInfo.currentRss)}MB checksum=$checksum',
      );
    });

    test('память на цикл: RSS-дельта на 100k циклов (пул 8)', () {
      const int poolSize = 8;
      final ShuffleBag warm = ShuffleBag(pool: _pool(poolSize), seed: 3);
      warm.cardAt(0);
      final int before = ProcessInfo.currentRss;
      final ShuffleBag bag = ShuffleBag(pool: _pool(poolSize), seed: 3);
      const int cycles = 100000;
      int visited = 0;
      for (int index = 0; index < cycles; index++) {
        bag.cardAt(index * poolSize).id;
        visited++;
      }
      final int after = ProcessInfo.currentRss;
      final int delta = after - before;
      _report(
        'A2 pool=$poolSize cycles=${bag.generatedCycles} visited=$visited '
        'rssDelta=${_mb(delta)}MB '
        'bytesPerCycle=${(delta / bag.generatedCycles).toStringAsFixed(1)} '
        'bytesPerVisit=${(delta / (bag.generatedCycles * poolSize)).toStringAsFixed(1)}',
      );
    });

    test('переход на произвольный индекс: генерация недостающих циклов', () {
      final ShuffleBag bag = ShuffleBag(pool: _pool(20), seed: 11);
      final Stopwatch watch = Stopwatch()..start();
      bag.cardAt(20 * 50000);
      watch.stop();
      _report(
        'A3 jumpToVisit=${20 * 50000} cycles=${bag.generatedCycles} '
        'elapsedUs=${watch.elapsedMicroseconds}',
      );
    });
  });

  group('B. FeedSessionEngine: раскрытые посещения', () {
    test('память на раскрытое посещение (1M)', () {
      final FeedSessionEngine engine = FeedSessionEngine(
        cards: _pool(20),
        seed: 5,
      )..start();
      const int reveals = 1000000;
      final int before = ProcessInfo.currentRss;
      for (int index = 0; index < reveals; index++) {
        engine.toggleRevealAt(index);
      }
      final int after = ProcessInfo.currentRss;
      final int delta = after - before;
      _report(
        'B1 reveals=$reveals rssDelta=${_mb(delta)}MB '
        'bytesPerReveal=${(delta / reveals).toStringAsFixed(1)} '
        'state=$engine',
      );
    });

    test('стоимость перехода по 100k посещениям', () {
      final FeedSessionEngine engine = FeedSessionEngine(
        cards: _pool(20),
        seed: 5,
      )..start();
      const int visits = 100000;
      final Stopwatch watch = Stopwatch()..start();
      for (int index = 0; index < visits; index++) {
        engine.visit(index);
      }
      watch.stop();
      _report(
        'B2 visits=$visits elapsedUs=${watch.elapsedMicroseconds} '
        'perVisitUs=${(watch.elapsedMicroseconds / visits).toStringAsFixed(2)} '
        'indexBeforeDispose=${engine.state.index}',
      );
    });
  });

  group('C. loadSessionMedia: байты пула на старте', () {
    test('удержание байт пула, если хранилище отдаёт копии', () {
      const int poolSize = 300;
      const int imageBytes = 120 * 1024;
      final List<Card> cards = <Card>[
        for (int index = 0; index < poolSize; index++)
          makeCard(
            id: 'card-$index',
            deckId: 'deck-1',
            front: 'Вопрос $index',
            questionMediaIds: <String>['media-$index'],
          ),
      ];
      final int before = ProcessInfo.currentRss;
      final Stopwatch watch = Stopwatch()..start();
      final Set<String> ids = <String>{
        for (final Card card in cards) ...card.mediaIds,
      };
      final Map<String, Uint8List> read = <String, Uint8List>{
        for (final String id in ids) id: Uint8List(imageBytes),
      };
      watch.stop();
      final int after = ProcessInfo.currentRss;
      _report(
        'C1 pool=$poolSize mediaIds=${read.length} '
        'payload=${(poolSize * imageBytes / (1024 * 1024)).toStringAsFixed(1)}MB '
        'rssDelta=${_mb(after - before)}MB '
        'readElapsedUs=${watch.elapsedMicroseconds}',
      );
      expect(read.length, poolSize);
    });
  });

  group('D. FeedCardView: прогрев изображений', () {
    Future<void> build({
      required WidgetTester tester,
      required int foreign,
      required int width,
      required int height,
    }) async {
      final Uint8List png = Uint8List.fromList(
        img.encodePng(img.Image(width: width, height: height)),
      );
      final Map<String, Uint8List> media = <String, Uint8List>{
        'own': png,
        for (int index = 0; index < foreign; index++)
          'foreign-$index': Uint8List.fromList(png),
      };
      final Card card = makeCard(
        id: 'card-0',
        deckId: 'deck-1',
        front: 'Вопрос',
        questionMediaIds: const <String>['own'],
      );
      final ImageCache cache = PaintingBinding.instance.imageCache;
      cache.clear();
      cache.clearLiveImages();
      final Stopwatch watch = Stopwatch()..start();
      await tester.pumpWidget(
        appWithHome(
          overrides: const <Override>[],
          home: Scaffold(
            body: Center(
              child: SizedBox(
                width: 560,
                height: 640,
                child: FeedCardView(
                  key: ValueKey<String>('feed-$foreign-$width'),
                  front: card.front,
                  back: card.back,
                  card: card,
                  mediaBytes: media,
                  revealed: false,
                  position: 1,
                  total: 1,
                  onTap: () {},
                ),
              ),
            ),
          ),
        ),
      );
      await tester.runAsync(() async {
        bool settled() =>
            cache.pendingImageCount == 0 && cache.liveImageCount >= 1;
        final Stopwatch wait = Stopwatch()..start();
        while (!settled() && wait.elapsedMilliseconds < 10000) {
          await Future<void>.delayed(const Duration(milliseconds: 5));
        }
      });
      watch.stop();
      await tester.pump();
      expect(tester.takeException(), isNull);
      _report(
        'D mediaEntries=${media.length} image=${width}x$height '
        'cacheSize=${cache.currentSize} '
        'cacheBytes=${_mb(cache.currentSizeBytes)}MB '
        'cap=${_mb(cache.maximumSizeBytes)}MB '
        'elapsedUs=${watch.elapsedMicroseconds}',
      );
    }

    testWidgets('маленькие изображения: пул 1 / 21 / 81', (
      WidgetTester tester,
    ) async {
      for (final int foreign in <int>[0, 20, 80]) {
        await build(tester: tester, foreign: foreign, width: 400, height: 300);
      }
    });

    testWidgets('фото 1200x900: пул больше лимита imageCache', (
      WidgetTester tester,
    ) async {
      await build(tester: tester, foreign: 0, width: 1200, height: 900);
      await build(tester: tester, foreign: 30, width: 1200, height: 900);
    });
  });

  group('E. Модель многочасовой ленты', () {
    test('2700 посещений (≈6 ч по 8 с): память и работа', () {
      const int visits = 2700;
      final FeedSessionEngine engine = FeedSessionEngine(
        cards: _pool(20),
        seed: 21,
      )..start();
      final int before = ProcessInfo.currentRss;
      final Stopwatch watch = Stopwatch()..start();
      int revealed = 0;
      for (int index = 0; index < visits; index++) {
        engine.visit(index);
        // Каждое четвёртое посещение пользователь раскрывает ответ.
        if (index % 4 == 0) {
          engine.toggleRevealAt(index);
          revealed++;
        }
      }
      watch.stop();
      final int after = ProcessInfo.currentRss;
      _report(
        'E1 visits=$visits revealed=$revealed '
        'cycles=${engine.visitAt(visits)!.cycleNumber} '
        'rssDelta=${_mb(after - before)}MB '
        'elapsedUs=${watch.elapsedMicroseconds} state=$engine',
      );
      expect(engine.visitAt(visits - 1)!.card.id, isNotEmpty);
    });
  });
}
