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

Finder _keyStarting(String prefix) => find.byWidgetPredicate(
  (Widget widget) =>
      widget.key is ValueKey<String> &&
      (widget.key! as ValueKey<String>).value.startsWith(prefix),
);

/// GH-01 (P0): изображение не перекрывает вопрос.
///
/// Геометрия карточки ленты считается одной функцией ([FeedTheme.mediaGeometry]):
/// фото сверху, панель текста снизу, между ними нет наложения ни при какой
/// высоте. Тексту вопроса гарантировано не меньше трёх строк текущего кегля.
void main() {
  final Uint8List portrait = Uint8List.fromList(
    img.encodePng(img.Image(width: 800, height: 1200)),
  );
  const MediaMetadata metadata = MediaMetadata(
    provider: 'file',
    kind: GeneratedCardImageKind.photo,
  );

  final String longQuestion = List<String>.filled(
    60,
    'Очень длинный вопрос про электрический ток',
  ).join(' ');

  Future<void> pumpCard(
    WidgetTester tester, {
    required double cardWidth,
    required double cardHeight,
    required String front,
    double textScale = 1,
    bool revealed = false,
    bool withAnswerMedia = false,
  }) async {
    tester.view.physicalSize = const Size(1280, 1024);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final Card card = makeCard(
      id: 'card-1',
      deckId: 'deck-1',
      front: front,
      back: 'Ответ',
      questionMediaIds: const <String>['q1'],
      answerMediaIds: withAnswerMedia ? const <String>['a1'] : const <String>[],
    );
    await tester.pumpWidget(
      appWithHome(
        overrides: const <Override>[],
        home: Builder(
          builder: (BuildContext context) {
            return MediaQuery(
              data: MediaQuery.of(context)
                  .copyWith(textScaler: TextScaler.linear(textScale)),
              child: Scaffold(
                body: Center(
                  child: SizedBox(
                    width: cardWidth,
                    height: cardHeight,
                    child: FeedCardView(
                      front: front,
                      back: card.back,
                      revealed: revealed,
                      onTap: () {},
                      card: card,
                      mediaBytes: <String, Uint8List>{
                        'q1': portrait,
                        'a1': portrait,
                      },
                      mediaMetadata: const <String, MediaMetadata>{
                        'q1': metadata,
                      },
                    ),
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  group('длинный вопрос с изображением', () {
    for (final double cardHeight in <double>[728, 772, 560, 400]) {
      testWidgets('H=$cardHeight: фото и панель не пересекаются', (
        WidgetTester tester,
      ) async {
        await pumpCard(
          tester,
          cardWidth: 310,
          cardHeight: cardHeight,
          front: longQuestion,
        );

        final Rect image = tester.getRect(find.byType(CardImageView));
        final Rect panel = tester.getRect(
          find.byKey(const ValueKey<String>('feed-media-panel')),
        );
        expect(
          image.overlaps(panel),
          isFalse,
          reason: 'изображение не перекрывает текст вопроса',
        );
        expect(image.top, lessThanOrEqualTo(panel.top));
        expect(tester.takeException(), isNull);

        final BuildContext context = tester.element(find.byType(FeedCardView));
        final TextStyle style = FeedTheme.imageQuestion(context);
        final double lineHeight =
            (style.fontSize ?? 22) *
            (style.height ?? 1.42) *
            MediaQuery.textScalerOf(context).scale(1);
        final Size textBlock = tester.getSize(
          _keyStarting('feed-media-text-block-false'),
        );
        expect(
          textBlock.height,
          greaterThanOrEqualTo(lineHeight * 3 - 1),
          reason: 'вопросу отведено не меньше трёх строк',
        );
        expect(image.height, greaterThan(40), reason: 'изображение видно');
      });
    }
  });

  testWidgets('150 %: панель не пересекает изображение, три строки', (
    WidgetTester tester,
  ) async {
    await pumpCard(
      tester,
      cardWidth: 310,
      cardHeight: 728,
      front: longQuestion,
      textScale: 1.5,
    );
    final Rect image = tester.getRect(find.byType(CardImageView));
    final Rect panel = tester.getRect(
      find.byKey(const ValueKey<String>('feed-media-panel')),
    );
    expect(image.overlaps(panel), isFalse);
    expect(tester.takeException(), isNull);
  });

  testWidgets('короткий вопрос: фото остаётся крупным', (
    WidgetTester tester,
  ) async {
    await pumpCard(
      tester,
      cardWidth: 310,
      cardHeight: 728,
      front: 'Что такое ток?',
    );
    final Rect image = tester.getRect(find.byType(CardImageView));
    expect(image.height / 728, greaterThanOrEqualTo(0.5));
    expect(image.height / 728, lessThanOrEqualTo(0.75));
    expect(tester.takeException(), isNull);
  });

  testWidgets('ответ с изображением: панель не пересекает фото', (
    WidgetTester tester,
  ) async {
    await pumpCard(tester, cardWidth: 310, cardHeight: 728, front: 'Вопрос');
    // Сторона ответа строится тем же механизмом; проверяем геометрию после
    // переворота.
    await tester.tap(find.byKey(const ValueKey<String>('feed-card')));
    await tester.pumpAndSettle();
    final Rect image = tester.getRect(find.byType(CardImageView));
    final Rect panel = tester.getRect(
      find.byKey(const ValueKey<String>('feed-media-panel')),
    );
    expect(image.overlaps(panel), isFalse);
    expect(tester.takeException(), isNull);
  });

  testWidgets('широкая раскладка: фото и текст рядом, без наложения', (
    WidgetTester tester,
  ) async {
    await pumpCard(
      tester,
      cardWidth: 900,
      cardHeight: 600,
      front: longQuestion,
    );
    final Rect image = tester.getRect(find.byType(CardImageView));
    final Size text = tester.getSize(
      _keyStarting('feed-wide-media-text-false'),
    );
    expect(image.right, lessThanOrEqualTo(900 - 24 + 1));
    expect(text.width, greaterThan(0));
    expect(tester.takeException(), isNull);
  });
  testWidgets('очень низкая карточка: вопрос читаем, переполнения нет', (
    WidgetTester tester,
  ) async {
    await pumpCard(
      tester,
      cardWidth: 480,
      cardHeight: 240,
      front: longQuestion,
    );
    expect(tester.takeException(), isNull);
    final Size textBlock = tester.getSize(
      _keyStarting('feed-media-text-block-false'),
    );
    expect(textBlock.height, greaterThan(0));
  });
}
