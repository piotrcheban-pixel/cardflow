import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_math_fork/flutter_math.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' hide Card;

import 'package:tezo/domain/cards/card.dart';
import 'package:tezo/domain/cards/media_metadata.dart';
import 'package:tezo/domain/generation/card_image_kind.dart';
import 'package:tezo/l10n/app_localizations.dart';
import 'package:tezo/ui/review/feed_card_view.dart';

import '../../helpers/decks_fakes.dart';
import '../../helpers/pump_app.dart';

/// Карточка ленты C+ (ADR-078): вопрос/ответ, медиа-слот, tap/zoom, лист.
void main() {
  final Uint8List png = base64Decode(
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==',
  );

  Widget host({
    required String front,
    required String back,
    required bool revealed,
    VoidCallback? onTap,
    Card? card,
    Map<String, Uint8List> media = const <String, Uint8List>{},
    bool showSwipeHint = false,
    Size size = const Size(560, 640),
  }) {
    return appWithHome(
      overrides: const <Override>[],
      home: Scaffold(
        body: Center(
          child: SizedBox(
            width: size.width,
            height: size.height,
            child: FeedCardView(
              front: front,
              back: back,
              card:
                  card ??
                  makeCard(
                    id: 'card-1',
                    deckId: 'deck-1',
                    front: front,
                    back: back,
                  ),
              mediaBytes: media,
              mediaMetadata: media.isEmpty
                  ? const <String, MediaMetadata>{}
                  : const <String, MediaMetadata>{
                      'q1': MediaMetadata(
                        provider: 'file',
                        kind: GeneratedCardImageKind.diagram,
                      ),
                    },
              revealed: revealed,
              showSwipeHint: showSwipeHint,
              onTap: onTap ?? () {},
            ),
          ),
        ),
      ),
    );
  }

  double faceOpacity(WidgetTester tester, String face) {
    final Finder finder = find.descendant(
      of: find.byKey(ValueKey<String>('feed-flip-$face')),
      matching: find.byType(FadeTransition),
    );
    return tester.widget<FadeTransition>(finder).opacity.value;
  }

  testWidgets('вопрос: белая сторона, метка, подсказка и круглая кнопка', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      host(front: 'Что такое ток?', back: 'Движение заряда', revealed: false),
    );
    await tester.pumpAndSettle();
    final AppLocalizations l10n = l10nOf(tester);

    expect(find.text('Что такое ток?'), findsOneWidget);
    expect(
      find.byKey(const ValueKey<String>('feed-card-reveal')),
      findsOneWidget,
    );
    expect(find.text(l10n.feedQuestionHint), findsOneWidget);
    expect(faceOpacity(tester, 'front'), 1);
    expect(faceOpacity(tester, 'back'), 0);
    for (final String rating in <String>['again', 'hard', 'good', 'easy']) {
      expect(
        find.byKey(ValueKey<String>('review-rating-$rating')),
        findsNothing,
      );
    }
  });

  testWidgets('ответ: мятная сторона, только ответ, назад к вопросу', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      host(front: 'Что такое ток?', back: 'Движение заряда', revealed: true),
    );
    await tester.pumpAndSettle();
    final AppLocalizations l10n = l10nOf(tester);

    expect(find.text('Движение заряда'), findsOneWidget);
    expect(faceOpacity(tester, 'front'), 0);
    expect(faceOpacity(tester, 'back'), 1);
    expect(
      find.byKey(const ValueKey<String>('feed-card-back')),
      findsOneWidget,
    );
    expect(find.text(l10n.feedAnswerNavHint), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('feed-nav-hint')), findsOneWidget);
  });

  testWidgets('тап по тексту и по карточке вызывает onTap', (
    WidgetTester tester,
  ) async {
    int taps = 0;
    await tester.pumpWidget(
      host(
        front: 'Вопрос',
        back: 'Ответ',
        revealed: false,
        onTap: () => taps++,
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Вопрос'));
    await tester.pumpAndSettle();
    expect(taps, 1);

    await tester.tap(find.byKey(const ValueKey<String>('feed-card')));
    await tester.pumpAndSettle();
    expect(taps, 2);
  });

  testWidgets('изображение: тап раскрывает, отдельная кнопка зума не листает', (
    WidgetTester tester,
  ) async {
    int taps = 0;
    final Card card = makeCard(
      id: 'card-1',
      deckId: 'deck-1',
      front: 'Схема',
      back: 'Ответ',
      questionMediaIds: const <String>['q1'],
    );
    await tester.pumpWidget(
      host(
        front: card.front,
        back: card.back,
        card: card,
        media: <String, Uint8List>{'q1': png},
        revealed: false,
        onTap: () => taps++,
      ),
    );
    await tester.pumpAndSettle();

    final Finder image = find.byKey(const ValueKey<String>('card-image-q1'));
    expect(image, findsOneWidget);
    await tester.tap(image);
    await tester.pumpAndSettle();
    expect(taps, 1, reason: 'тап по изображению раскрывает ответ');

    final Finder expand = find.byKey(
      const ValueKey<String>('feed-image-expand-question'),
    );
    expect(expand, findsOneWidget);
    expect(
      tester.getSize(expand).width,
      greaterThanOrEqualTo(44),
      reason: 'цель кнопки зума ≥ 44',
    );
    expect(tester.getSize(expand).height, greaterThanOrEqualTo(44));

    await tester.tap(expand);
    await tester.pumpAndSettle();
    expect(taps, 1, reason: 'зум не должен переворачивать карточку');
    expect(
      find.byKey(const ValueKey<String>('card-image-fullscreen-close')),
      findsOneWidget,
    );
    await tester.tap(
      find.byKey(const ValueKey<String>('card-image-fullscreen-close')),
    );
    await tester.pumpAndSettle();
  });

  testWidgets('подсказка свайпа показывается только при showSwipeHint', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      host(
        front: 'Вопрос',
        back: 'Ответ',
        revealed: false,
        showSwipeHint: true,
      ),
    );
    await tester.pumpAndSettle();
    final AppLocalizations l10n = l10nOf(tester);
    expect(find.textContaining(l10n.feedFirstSwipeHint), findsOneWidget);
  });

  testWidgets('длинный текст: прокрутка внутри карточки и лист «целиком»', (
    WidgetTester tester,
  ) async {
    final String longFront = List<String>.filled(
      60,
      'Очень длинный вопрос',
    ).join(' ');
    await tester.pumpWidget(
      host(
        front: longFront,
        back: 'Ответ',
        revealed: false,
        size: const Size(420, 360),
      ),
    );
    await tester.pumpAndSettle();
    final AppLocalizations l10n = l10nOf(tester);

    final Finder readFull = find.byKey(
      const ValueKey<String>('feed-read-full-question'),
    );
    expect(readFull, findsOneWidget);
    expect(find.text(l10n.feedReadFullText), findsOneWidget);

    final Iterable<SingleChildScrollView> scrolls = tester
        .widgetList<SingleChildScrollView>(
          find.descendant(
            of: find.byType(FeedCardView),
            matching: find.byType(SingleChildScrollView),
          ),
        );
    expect(scrolls, isNotEmpty);
    // Контракт ленты изменился (итерация «Длинные вопросы в ленте»): длинный
    // вопрос читается на месте — область текста прокручивается, а полоса
    // прокрутки показывает, что текст продолжается. Отдельный лист остаётся
    // дополнительной возможностью, а не единственным способом прочитать текст.
    expect(
      scrolls.any(
        (SingleChildScrollView scroll) =>
            scroll.physics is! NeverScrollableScrollPhysics,
      ),
      isTrue,
      reason: 'длинный текст должен прокручиваться внутри карточки',
    );
    // `Scrollbar` присутствует всегда (даже при коротком тексте) — значимо
    // именно то, что при переполнении ползунок постоянный и виден.
    final Iterable<Scrollbar> bars = tester.widgetList<Scrollbar>(
      find.descendant(
        of: find.byType(FeedCardView),
        matching: find.byType(Scrollbar),
      ),
    );
    expect(
      bars.any((Scrollbar bar) => bar.thumbVisibility ?? false),
      isTrue,
      reason: 'полоса прокрутки показывает, что вопрос продолжается',
    );

    await tester.tap(readFull);
    await tester.pumpAndSettle();
    expect(find.text(l10n.feedFullTextTitle), findsOneWidget);
  });

  testWidgets(
    'cloze-пропуск раскрывается тапом, карточка не переворачивается',
    (WidgetTester tester) async {
      final Card value = makeCard(
        id: 'cloze',
        deckId: 'deck-1',
        front: 'А {{c1::Б}} и {{c2::В}}',
        back: '',
        cardType: CardType.cloze,
      );
      await tester.pumpWidget(
        host(
          front: value.front,
          back: value.back,
          card: value,
          revealed: false,
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey<String>('cloze-gap-1')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey<String>('cloze-gap-1')));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey<String>('cloze-answer-1')),
        findsOneWidget,
      );
    },
  );

  group('типы контента (ADR-080 §9)', () {
    testWidgets('Basic Reversed: вопрос и ответ отображаются', (
      WidgetTester tester,
    ) async {
      final Card value = makeCard(
        id: 'reversed',
        deckId: 'deck-1',
        front: 'Столица Франции',
        back: 'Париж',
        cardType: CardType.basicReversed,
      );
      await tester.pumpWidget(
        host(
          front: value.front,
          back: value.back,
          card: value,
          revealed: false,
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Столица Франции'), findsOneWidget);
      expect(faceOpacity(tester, 'back'), 0);

      await tester.pumpWidget(
        host(front: value.front, back: value.back, card: value, revealed: true),
      );
      await tester.pumpAndSettle();
      expect(find.text('Париж'), findsOneWidget);
      expect(faceOpacity(tester, 'back'), 1);
    });

    testWidgets('LaTeX: формула рендерится без сырых разделителей', (
      WidgetTester tester,
    ) async {
      final Card value = makeCard(
        id: 'latex',
        deckId: 'deck-1',
        front: r'Чему равно $x^2$?',
        back: r'$x^2 = 4$',
      );
      await tester.pumpWidget(
        host(front: value.front, back: value.back, card: value, revealed: true),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      final String text = plainTextUnder(tester, find.byType(FeedCardView));
      expect(text, isNot(contains(r'$')));
      expect(
        find.byType(Math),
        findsWidgets,
        reason: 'формула отрисована нативно',
      );
    });

    testWidgets('Image Occlusion: изображение и маски на месте', (
      WidgetTester tester,
    ) async {
      const String raw =
          '{"version":1,"masks":['
          '{"id":"m1","shape":"rectangle","x":0,"y":0,"width":1,"height":1}]}';
      final Card value = makeCard(
        id: 'occlusion',
        deckId: 'deck-1',
        front: 'Схема',
        back: '',
        occlusionJson: raw,
        questionMediaIds: const <String>['q1'],
      );
      await tester.pumpWidget(
        host(
          front: value.front,
          back: value.back,
          card: value,
          revealed: false,
          media: <String, Uint8List>{'q1': png},
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.byType(Image), findsWidgets);
      expect(
        find.byKey(const ValueKey<String>('occlusion-cover-m1')),
        findsOneWidget,
      );
    });

    testWidgets('пустая сторона ответа не ломает карточку', (
      WidgetTester tester,
    ) async {
      final Card value = makeCard(
        id: 'empty-back',
        deckId: 'deck-1',
        front: 'Только вопрос',
        back: '',
      );
      await tester.pumpWidget(
        host(front: value.front, back: value.back, card: value, revealed: true),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(faceOpacity(tester, 'back'), 1);
    });
  });
}
