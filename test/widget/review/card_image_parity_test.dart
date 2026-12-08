import 'dart:typed_data';

import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:material_ui/material_ui.dart' hide Card;

import 'package:tezo/domain/cards/card.dart';
import 'package:tezo/domain/cards/media_metadata.dart';
import 'package:tezo/domain/generation/card_image_kind.dart';
import 'package:tezo/ui/cards/content/card_image_view.dart';
import 'package:tezo/ui/review/classic/classic_study_card.dart';
import 'package:tezo/ui/review/feed/feed_theme.dart';
import 'package:tezo/ui/review/feed_card_view.dart';

import '../../helpers/decks_fakes.dart';
import '../../helpers/pump_app.dart';

Finder _keyStarting(String prefix) => find.byWidgetPredicate(
  (Widget widget) =>
      widget.key is ValueKey<String> &&
      (widget.key! as ValueKey<String>).value.startsWith(prefix),
);

/// ADR-078 / P0 / ADR-084: фото в ленте сравнивается с актуальным
/// ClassicStudyCard B+, а не с legacy ReviewCardView. Для **короткого**
/// вопроса фото ленты не меньше 110 % высоты фото классики на телефоне;
/// для длинного вопроса приоритет — читаемость текста (≥ 3 строк), и это
/// проверяется отдельным инвариантом, а не сравнением с картинкой.
void main() {
  final Uint8List portrait = Uint8List.fromList(
    img.encodePng(img.Image(width: 800, height: 1200)),
  );

  const MediaMetadata metadata = MediaMetadata(
    provider: 'wikimedia',
    sourceUrl: 'https://upload.wikimedia.org/mitochondria.jpg',
    author: 'Иван Петров',
    license: 'CC BY-SA 4.0',
    kind: GeneratedCardImageKind.photo,
  );

  Card cardWithImage() => makeCard(
    id: 'card-1',
    deckId: 'deck-1',
    front: 'Какой органоид синтезирует АТФ?',
    back: 'Митохондрия',
    mediaIds: const <String>['media-1'],
  );

  Future<void> pumpFeed(
    WidgetTester tester, {
    required Size cardSize,
    String? front,
  }) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final Card card = cardWithImage();
    await tester.pumpWidget(
      appWithHome(
        overrides: const <Override>[],
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: cardSize.width,
              height: cardSize.height,
              child: FeedCardView(
                front: front ?? card.front,
                back: card.back,
                revealed: false,
                onTap: () {},
                card: card,
                mediaBytes: <String, Uint8List>{'media-1': portrait},
                mediaMetadata: const <String, MediaMetadata>{
                  'media-1': metadata,
                },
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> pumpClassic(
    WidgetTester tester, {
    required Size cardSize,
  }) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final Card card = cardWithImage();
    final ScrollController scroll = ScrollController();
    addTearDown(scroll.dispose);
    await tester.pumpWidget(
      appWithHome(
        overrides: const <Override>[],
        home: Scaffold(
          body: Center(
            child: ClassicStudyCard(
              card: card,
              width: cardSize.width,
              height: cardSize.height,
              revealed: false,
              onTap: () {},
              scrollController: scroll,
              mediaBytes: <String, Uint8List>{'media-1': portrait},
              mediaMetadata: const <String, MediaMetadata>{'media-1': metadata},
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('телефон: фото в ленте не меньше фото ClassicStudyCard B+', (
    WidgetTester tester,
  ) async {
    final double cardWidth = FeedTheme.cardWidthFor(390);
    await pumpFeed(tester, cardSize: Size(cardWidth, 772));
    expect(find.byType(CardImageView), findsOneWidget);
    final Size feed = tester.getSize(find.byType(CardImageView));

    await pumpClassic(tester, cardSize: const Size(350, 640));
    final Size classic = tester.getSize(find.byType(CardImageView));

    // Обе картинки вписаны целиком (AR файла 2:3), без обрезки.
    expect(feed.width / feed.height, closeTo(800 / 1200, 0.02));
    expect(classic.width / classic.height, closeTo(800 / 1200, 0.02));
    expect(
      feed.height,
      greaterThanOrEqualTo(classic.height * 1.1),
      reason: 'лента C+ отдаёт фото больше, чем Classic B+',
    );
    expect(
      feed.width,
      greaterThan(classic.width),
      reason: 'ширина фото в ленте шире классической',
    );
    expect(feed.height, greaterThan(160));
  });

  testWidgets('длинный вопрос: фото видно, тексту ≥ 3 строк', (
    WidgetTester tester,
  ) async {
    final String longQuestion = List<String>.filled(
      60,
      'Очень длинный вопрос про электрический ток',
    ).join(' ');
    await pumpFeed(tester, cardSize: const Size(310, 728), front: longQuestion);
    final Size image = tester.getSize(find.byType(CardImageView));
    expect(image.height, greaterThan(200), reason: 'фото не исчезает');
    final Size text = tester.getSize(
      _keyStarting('feed-media-text-block-false'),
    );
    final BuildContext context = tester.element(find.byType(FeedCardView));
    final TextStyle style = FeedTheme.imageQuestion(context);
    final double line =
        (style.fontSize ?? 22) *
        (style.height ?? 1.42) *
        MediaQuery.textScalerOf(context).scale(1);
    expect(
      text.height,
      greaterThanOrEqualTo(line * 3 - 1),
      reason: 'приоритет — читаемость вопроса, а не площадь фото',
    );
    final Rect imageRect = tester.getRect(find.byType(CardImageView));
    final Rect panelRect = tester.getRect(
      find.byKey(const ValueKey<String>('feed-media-panel')),
    );
    expect(imageRect.overlaps(panelRect), isFalse);
    expect(tester.takeException(), isNull);
  });
  testWidgets('десктоп: фото в ленте крупнее классического', (
    WidgetTester tester,
  ) async {
    final double cardWidth = FeedTheme.cardWidthFor(1280);
    await pumpFeed(tester, cardSize: Size(cardWidth, 728));
    final Size feed = tester.getSize(find.byType(CardImageView));

    await pumpClassic(tester, cardSize: const Size(880, 640));
    final Size classic = tester.getSize(find.byType(CardImageView));

    expect(feed.width, greaterThan(classic.width));
    expect(feed.height, greaterThan(classic.height));
  });

  group('CardImageBudget.side — legacy-правила не меняются', () {
    test('вертикальная раскладка: 42 % высоты, минимум 140/160', () {
      final CardImageBudget budget = CardImageBudget.side(
        availableHeight: 600,
        columnWidth: 342,
        sideBySide: false,
      );
      expect(budget.maxHeight, closeTo(252, 0.001));
      expect(budget.maxWidth, 342);

      final CardImageBudget answer = CardImageBudget.side(
        availableHeight: 600,
        columnWidth: 342,
        sideBySide: false,
        isAnswer: true,
      );
      expect(answer.maxHeight, closeTo(252, 0.001));

      final CardImageBudget short = CardImageBudget.side(
        availableHeight: 200,
        columnWidth: 300,
        sideBySide: false,
        isAnswer: true,
      );
      expect(short.maxHeight, 160, reason: 'минимум ответа');

      final CardImageBudget shortQuestion = CardImageBudget.side(
        availableHeight: 200,
        columnWidth: 300,
        sideBySide: false,
      );
      expect(shortQuestion.maxHeight, 140, reason: 'минимум вопроса');
    });

    test('рядом с текстом: ширина слота 36 % колонки, но не больше 420', () {
      final CardImageBudget budget = CardImageBudget.side(
        availableHeight: 700,
        columnWidth: 1800,
        sideBySide: true,
      );
      expect(budget.maxWidth, 420);
      expect(budget.maxHeight, 700);
    });

    test('неизвестная высота/ширина не даёт NaN и не ломает слот', () {
      final CardImageBudget budget = CardImageBudget.side(
        availableHeight: double.infinity,
        columnWidth: double.infinity,
        sideBySide: false,
      );
      expect(budget.maxHeight.isFinite, isTrue);
      expect(budget.maxWidth.isFinite, isTrue);
    });
  });
}
