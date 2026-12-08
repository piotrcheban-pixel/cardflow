import 'dart:typed_data';

import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:material_ui/material_ui.dart' hide Card;

import 'package:tezo/domain/cards/card.dart';
import 'package:tezo/domain/cards/media_metadata.dart';
import 'package:tezo/domain/generation/card_image_kind.dart';
import 'package:tezo/ui/cards/content/card_image_view.dart';
import 'package:tezo/ui/review/feed/feed_theme.dart';
import 'package:tezo/ui/review/feed_card_view.dart';

import '../../helpers/decks_fakes.dart';
import '../../helpers/pump_app.dart';

/// P0 ADR-078: медиа-слот 52–74 % высоты, contain, несколько изображений,
/// вертикальная/горизонтальная ориентация, ошибка и повтор.
void main() {
  final Uint8List portrait = Uint8List.fromList(
    img.encodePng(img.Image(width: 800, height: 1200)),
  );
  final Uint8List landscape = Uint8List.fromList(
    img.encodePng(img.Image(width: 1200, height: 800)),
  );

  const MediaMetadata metadata = MediaMetadata(
    provider: 'file',
    kind: GeneratedCardImageKind.photo,
  );

  Future<void> pumpCard(
    WidgetTester tester, {
    required Size window,
    required Card card,
    required Map<String, Uint8List> media,
  }) async {
    tester.view.physicalSize = window;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final double cardWidth = FeedTheme.cardWidthFor(window.width);
    final double cardHeight = window.height - FeedTheme.headerHeight - 16;
    final Map<String, MediaMetadata> meta = <String, MediaMetadata>{
      for (final String id in media.keys) id: metadata,
    };
    await tester.pumpWidget(
      appWithHome(
        overrides: const <Override>[],
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: cardWidth,
              height: cardHeight,
              child: FeedCardView(
                front: card.front,
                back: card.back,
                revealed: false,
                onTap: () {},
                card: card,
                mediaBytes: media,
                mediaMetadata: meta,
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('вертикальное фото занимает 52–74 % высоты карточки', (
    WidgetTester tester,
  ) async {
    for (final Size window in <Size>[
      const Size(360, 800),
      const Size(390, 844),
      const Size(430, 932),
    ]) {
      final Card card = makeCard(
        id: 'card-1',
        deckId: 'deck-1',
        front: 'Вопрос',
        back: 'Ответ',
        questionMediaIds: const <String>['q1'],
      );
      await pumpCard(
        tester,
        window: window,
        card: card,
        media: <String, Uint8List>{'q1': portrait},
      );
      final Size image = tester.getSize(find.byType(CardImageView));
      final double cardHeight = window.height - FeedTheme.headerHeight - 16;
      final double cardWidth = FeedTheme.cardWidthFor(window.width);
      expect(image.height / cardHeight, greaterThanOrEqualTo(0.5));
      expect(image.height / cardHeight, lessThanOrEqualTo(0.75));
      expect(image.width, lessThanOrEqualTo(cardWidth + 1));
      expect(image.width / image.height, closeTo(800 / 1200, 0.02));
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets('горизонтальное фото не обрезается', (WidgetTester tester) async {
    final Card card = makeCard(
      id: 'card-1',
      deckId: 'deck-1',
      front: 'Вопрос',
      back: 'Ответ',
      questionMediaIds: const <String>['q1'],
    );
    await pumpCard(
      tester,
      window: const Size(390, 844),
      card: card,
      media: <String, Uint8List>{'q1': landscape},
    );
    final Size image = tester.getSize(find.byType(CardImageView));
    expect(image.width / image.height, closeTo(1200 / 800, 0.02));
    expect(image.width, lessThanOrEqualTo(FeedTheme.cardWidthFor(390) + 1));
  });

  testWidgets('несколько изображений: сетка 2 × 2', (
    WidgetTester tester,
  ) async {
    final Card card = makeCard(
      id: 'card-1',
      deckId: 'deck-1',
      front: 'Вопрос',
      back: 'Ответ',
      questionMediaIds: const <String>['q1', 'q2', 'q3', 'q4'],
    );
    await pumpCard(
      tester,
      window: const Size(390, 844),
      card: card,
      media: <String, Uint8List>{
        'q1': portrait,
        'q2': portrait,
        'q3': portrait,
        'q4': portrait,
      },
    );
    expect(find.byType(CardImageView), findsNWidgets(4));
    expect(tester.takeException(), isNull);
  });

  testWidgets('ошибка изображения: карточка остаётся, есть повтор', (
    WidgetTester tester,
  ) async {
    final Card card = makeCard(
      id: 'card-1',
      deckId: 'deck-1',
      front: 'Вопрос',
      back: 'Ответ',
      questionMediaIds: const <String>['q1'],
    );
    await pumpCard(
      tester,
      window: const Size(390, 844),
      card: card,
      media: <String, Uint8List>{},
    );
    expect(find.byKey(kCardImageErrorKey), findsOneWidget);
    expect(find.byKey(kCardImageRetryKey), findsOneWidget);
    expect(find.text('Вопрос'), findsOneWidget);
  });
}
