// RM-15 / F-13 · прогрев изображений одной карточки ленты.
//
// `FeedCardView` получает карту медиа **всего пула** (экран ленты читает её
// один раз на сессию), но прогревать кэш изображений должен только для своей
// карточки: полноэкранный просмотр доступен только у видимой карточки, а
// `Image.memory(cacheWidth: …)` строит `ResizeImage` с другим ключом кэша, то
// есть полный прогрев чужих изображений не ускоряет показ карточки, зато
// декодирует весь пул в полном размере. Для фото это переполняет `imageCache`
// (100 МБ по умолчанию): пул 100 фото по 1200×900 (≈8 МБ каждый) не влезает,
// кэш вытесняет изображения и декодирует их заново на каждом посещении.
library;

import 'dart:typed_data';

import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:material_ui/material_ui.dart' hide Card;

import 'package:tezo/domain/cards/card.dart';
import 'package:tezo/ui/review/feed_card_view.dart';

import '../../helpers/decks_fakes.dart';
import '../../helpers/pump_app.dart';

Uint8List _png(int width, int height) =>
    Uint8List.fromList(img.encodePng(img.Image(width: width, height: height)));

void main() {
  late ImageCache cache;

  setUp(() {
    cache = PaintingBinding.instance.imageCache;
    cache.clear();
    cache.clearLiveImages();
  });

  /// Собирает одну карточку ленты и ждёт, пока `imageCache` успокоится.
  ///
  /// [waitLive] — ждать ли появления хотя бы одного живого изображения (у
  /// карточки без своих изображений ждать нечего).
  Future<void> pumpCard(
    WidgetTester tester, {
    required Card card,
    required Map<String, Uint8List> media,
    bool waitLive = true,
  }) async {
    await tester.pumpWidget(
      appWithHome(
        overrides: const <Override>[],
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 560,
              height: 640,
              child: FeedCardView(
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
      final Stopwatch wait = Stopwatch()..start();
      while ((cache.pendingImageCount > 0 ||
              (waitLive && cache.liveImageCount < 1)) &&
          wait.elapsedMilliseconds < 5000) {
        await Future<void>.delayed(const Duration(milliseconds: 5));
      }
    });
    await tester.pump();
  }

  group('RM-15/F-13: прогрев изображений ограничен своей карточкой', () {
    testWidgets('одно изображение карточки при пуле из 8 → 2 записи кэша', (
      WidgetTester tester,
    ) async {
      final Uint8List png = _png(400, 300);
      final Map<String, Uint8List> media = <String, Uint8List>{
        'own': png,
        for (int index = 0; index < 7; index++)
          'foreign-$index': Uint8List.fromList(png),
      };
      final Card card = makeCard(
        id: 'card-0',
        deckId: 'deck-1',
        front: 'Вопрос',
        questionMediaIds: const <String>['own'],
      );

      await pumpCard(tester, card: card, media: media);

      expect(
        cache.currentSize,
        2,
        reason:
            'в кэше только изображение своей карточки в полном размере '
            '(полноэкранный просмотр) и его уменьшенный вариант для слота; '
            'чужие 7 изображений пула декодироваться не должны',
      );
    });

    testWidgets('ответ карточки прогрет так же, как вопрос', (
      WidgetTester tester,
    ) async {
      final Uint8List png = _png(400, 300);
      final Map<String, Uint8List> media = <String, Uint8List>{
        'q1': png,
        'a1': Uint8List.fromList(png),
        for (int index = 0; index < 5; index++)
          'foreign-$index': Uint8List.fromList(png),
      };
      final Card card = makeCard(
        id: 'card-0',
        deckId: 'deck-1',
        front: 'Вопрос',
        questionMediaIds: const <String>['q1'],
        answerMediaIds: const <String>['a1'],
      );

      await pumpCard(tester, card: card, media: media);

      expect(
        cache.currentSize,
        4,
        reason:
            'обе стороны карточки: по 2 записи (полный размер + слот), '
            'чужие 5 изображений пула — нет',
      );
    });

    testWidgets('чужие изображения пула не декодируются вовсе', (
      WidgetTester tester,
    ) async {
      // Байты чужих изображений заведомо не PNG: если виджет попытается их
      // декодировать, `precacheImage` сообщит ошибку и тест упадёт.
      final Map<String, Uint8List> media = <String, Uint8List>{
        'own': _png(64, 48),
        for (int index = 0; index < 3; index++)
          'foreign-$index': Uint8List.fromList(<int>[1, 2, 3, 4, 5]),
      };
      final Card card = makeCard(
        id: 'card-0',
        deckId: 'deck-1',
        front: 'Вопрос',
        questionMediaIds: const <String>['own'],
      );

      await pumpCard(tester, card: card, media: media);

      expect(tester.takeException(), isNull);
      expect(cache.currentSize, 2);
    });

    testWidgets(
      'без карточки прогрев идёт по переданной карте (совместимость)',
      (WidgetTester tester) async {
        final Uint8List png = _png(64, 48);
        final Map<String, Uint8List> media = <String, Uint8List>{
          for (int index = 0; index < 3; index++)
            'm-$index': Uint8List.fromList(png),
        };

        await tester.pumpWidget(
          appWithHome(
            overrides: const <Override>[],
            home: Scaffold(
              body: Center(
                child: SizedBox(
                  width: 560,
                  height: 640,
                  child: FeedCardView(
                    front: 'Вопрос',
                    back: 'Ответ',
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
          final Stopwatch wait = Stopwatch()..start();
          while (cache.pendingImageCount > 0 &&
              wait.elapsedMilliseconds < 5000) {
            await Future<void>.delayed(const Duration(milliseconds: 5));
          }
        });
        await tester.pump();

        // Доменной карточки нет → границы карты неизвестны, прогревается вся
        // переданная карта: вызывающий, который держит карту одной карточки,
        // получает прежнее поведение.
        expect(cache.currentSize, 3);
      },
    );

    testWidgets('карточка без изображений не прогревает чужое', (
      WidgetTester tester,
    ) async {
      final Uint8List png = _png(64, 48);
      final Map<String, Uint8List> media = <String, Uint8List>{
        for (int index = 0; index < 3; index++)
          'foreign-$index': Uint8List.fromList(png),
      };
      final Card card = makeCard(
        id: 'card-0',
        deckId: 'deck-1',
        front: 'Текстовая карточка',
      );

      await pumpCard(tester, card: card, media: media, waitLive: false);

      expect(
        cache.currentSize,
        0,
        reason: 'у карточки нет своих изображений — прогревать нечего',
      );
    });
  });
}
