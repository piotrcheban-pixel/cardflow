import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' hide Card;

import 'package:tezo/domain/cards/card.dart';
import 'package:tezo/domain/cards/media_metadata.dart';
import 'package:tezo/domain/decks/deck_summary.dart';
import 'package:tezo/domain/generation/card_image_kind.dart';
import 'package:tezo/domain/scheduling/rating.dart';
import 'package:tezo/l10n/app_localizations.dart';
import 'package:tezo/ui/cards/content/card_image_view.dart';
import 'package:tezo/ui/review/classic/classic_study_theme.dart';
import 'package:tezo/ui/review/review_session_screen.dart';

import '../../helpers/decks_fakes.dart';
import '../../helpers/pump_app.dart';
import '../../helpers/review_fakes.dart';

/// REDESIGN-08, B+ / Focused Balance: контракт нового классического экрана.
void main() {
  final Uint8List png = base64Decode(
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk'
    '+A8AAQUBAScY42YAAAAASUVORK5CYII=',
  );
  const MediaMetadata metadata = MediaMetadata(
    provider: 'file',
    kind: GeneratedCardImageKind.photo,
  );

  Card card({
    String id = 'card-1',
    String front = 'Почему митохондрии называют энергетическими станциями?',
    String back = 'Они синтезируют АТФ в реакциях клеточного дыхания.',
    List<String> questionMedia = const <String>[],
    List<String> answerMedia = const <String>[],
  }) {
    return makeCard(
      id: id,
      deckId: 'deck-1',
      front: front,
      back: back,
      questionMediaIds: questionMedia,
      answerMediaIds: answerMedia,
      createdAt: DateTime.utc(2026, 11, 12, 10),
    );
  }

  Future<void> pumpSession(
    WidgetTester tester, {
    required List<Card> cards,
    Size size = const Size(390, 844),
    double textScale = 1,
    Map<String, Uint8List> media = const <String, Uint8List>{},
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpWidget(
      appWithAppRouter(
        overrides: decksOverrides(
          deckRepository: FakeDeckRepository(
            summaries: <DeckSummary>[
              makeSummary(
                id: 'deck-1',
                name: 'Биология клетки',
                totalCards: cards.length,
                newCards: cards.length,
              ),
            ],
          ),
          cardRepository: FakeCardRepository(cards: cards),
          reviewRepository: FakeReviewRepository(),
          cardMediaRepository: FakeCardMediaRepository(
            bytesById: media,
            metadataById: <String, MediaMetadata>{
              for (final String id in media.keys) id: metadata,
            },
          ),
        ),
        initialLocation: '/decks/deck-1/study',
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> reveal(WidgetTester tester) async {
    await tester.tap(find.byKey(const ValueKey<String>('review-card')));
    await tester.pumpAndSettle();
  }

  testWidgets('B+: карточка 500, док 168, оценки появляются после переворота', (
    WidgetTester tester,
  ) async {
    await pumpSession(tester, cards: <Card>[card()]);

    final Rect cardRect = tester.getRect(
      find.byKey(const ValueKey<String>('review-card')),
    );
    final Rect dockRect = tester.getRect(
      find.byKey(const ValueKey<String>('review-dock')),
    );
    expect(cardRect.height, ClassicStudyTheme.textCardHeight);
    // P3-02 (REDESIGN-30): высота дока адаптивная — базовая 168, плюс строка,
    // если подсказка «Насколько легко вспомнилось?» не помещается в одну
    // строку при текущем кегле. Поэтому контракт — значение темы, а не
    // константа; нижняя граница по-прежнему 168.
    final double expectedDock = ClassicStudyTheme.dockHeightFor(
      tester.element(find.byKey(const ValueKey<String>('review-dock'))),
    );
    expect(dockRect.height, expectedDock);
    expect(
      expectedDock,
      greaterThanOrEqualTo(ClassicStudyTheme.dockHeight),
      reason: 'док не должен стать ниже базовой высоты',
    );
    expect(dockRect.top, greaterThanOrEqualTo(cardRect.bottom));
    expect(
      find.byKey(const ValueKey<String>('review-rating-panel')),
      findsNothing,
    );

    await tester.tap(find.byKey(const ValueKey<String>('review-card')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    expect(
      find.byKey(const ValueKey<String>('review-rating-panel')),
      findsNothing,
      reason: 'док не должен показывать оценки во время переворота',
    );
    await tester.pump(const Duration(milliseconds: 200));
    expect(
      find.byKey(const ValueKey<String>('review-rating-panel')),
      findsOneWidget,
    );
    expect(
      tester.getRect(find.byKey(const ValueKey<String>('review-card'))).height,
      cardRect.height,
      reason: 'размер сцены не меняется при перевороте',
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('B+: прогресс — сегменты до 12 и непрерывная полоса после', (
    WidgetTester tester,
  ) async {
    await pumpSession(tester, cards: <Card>[card()]);
    expect(
      find.byKey(const ValueKey<String>('review-progress-segments')),
      findsOneWidget,
    );
    expect(find.byType(LinearProgressIndicator), findsNothing);

    final List<Card> many = <Card>[
      for (int index = 0; index < 13; index++) card(id: 'card-$index'),
    ];
    await tester.pumpWidget(const SizedBox.shrink());
    await pumpSession(tester, cards: many);
    expect(
      find.byKey(const ValueKey<String>('review-progress-segments')),
      findsNothing,
    );
    expect(find.byType(LinearProgressIndicator), findsOneWidget);
  });

  testWidgets('B+: 150 % на 360 и 430 без переполнений, все оценки доступны', (
    WidgetTester tester,
  ) async {
    for (final Size size in const <Size>[Size(360, 800), Size(430, 932)]) {
      await tester.pumpWidget(const SizedBox.shrink());
      await pumpSession(
        tester,
        cards: <Card>[card()],
        size: size,
        textScale: 1.5,
      );
      await reveal(tester);
      expect(tester.takeException(), isNull, reason: '$size: overflow');
      for (final Rating rating in Rating.values) {
        final Finder button = find.byKey(
          ValueKey<String>('review-rating-${rating.name}'),
        );
        expect(button, findsOneWidget);
        final Rect rect = tester.getRect(button);
        expect(
          rect.bottom,
          lessThanOrEqualTo(size.height + 0.5),
          reason: '$size: ${rating.name} ниже экрана',
        );
        expect(rect.height, greaterThanOrEqualTo(44));
      }
      expect(
        find.byKey(const ValueKey<String>('review-rating-panel')),
        findsOneWidget,
      );
    }
  });

  testWidgets('B+: вопрос с изображением показывает миниатюру на обороте', (
    WidgetTester tester,
  ) async {
    final Card imageCard = card(
      questionMedia: const <String>['media-q'],
      answerMedia: const <String>['media-a'],
    );
    await pumpSession(
      tester,
      cards: <Card>[imageCard],
      media: <String, Uint8List>{'media-q': png, 'media-a': png},
    );
    expect(
      find.byKey(const ValueKey<String>('card-image-media-q')),
      findsOneWidget,
    );
    await reveal(tester);
    expect(
      find.byKey(const ValueKey<String>('classic-question-thumb-media-q')),
      findsOneWidget,
      reason: 'изображение вопроса остаётся контекстом на обороте',
    );
    expect(
      find.byKey(const ValueKey<String>('card-image-media-a')),
      findsOneWidget,
      reason: 'изображение ответа не подменяется миниатюрой',
    );
  });

  testWidgets('B+: одинаковое изображение на обеих сторонах не дублируется', (
    WidgetTester tester,
  ) async {
    final Card shared = card(
      questionMedia: const <String>['media-1'],
      answerMedia: const <String>['media-1'],
    );
    await pumpSession(
      tester,
      cards: <Card>[shared],
      media: <String, Uint8List>{'media-1': png},
    );
    await reveal(tester);
    expect(
      find.byKey(const ValueKey<String>('classic-question-thumb-media-1')),
      findsNothing,
    );
  });

  testWidgets('B+: миниатюра вопроса видна и без изображения ответа', (
    WidgetTester tester,
  ) async {
    final Card imageCard = card(questionMedia: const <String>['media-q']);
    await pumpSession(
      tester,
      cards: <Card>[imageCard],
      media: <String, Uint8List>{'media-q': png},
    );
    await reveal(tester);
    expect(
      find.byKey(const ValueKey<String>('classic-question-thumb-media-q')),
      findsOneWidget,
    );
  });

  testWidgets('B+: несколько изображений — сетка и открытие', (
    WidgetTester tester,
  ) async {
    final Card imageCard = card(
      questionMedia: const <String>['q1', 'q2', 'q3'],
    );
    await pumpSession(
      tester,
      cards: <Card>[imageCard],
      media: <String, Uint8List>{'q1': png, 'q2': png, 'q3': png},
    );
    expect(find.byType(CardImageView), findsNWidgets(3));
    expect(tester.takeException(), isNull);
  });

  testWidgets('B+: очень длинный вопрос на 360/150 прокручивается', (
    WidgetTester tester,
  ) async {
    final String longFront = List<String>.filled(
      12,
      'Длинный вопрос карточки для проверки прокрутки при увеличенном '
      'системном шрифте.',
    ).join(' ');
    await pumpSession(
      tester,
      cards: <Card>[card(front: longFront)],
      size: const Size(360, 800),
      textScale: 1.5,
    );
    expect(tester.takeException(), isNull);
    final Scrollbar scrollbar = tester.widget<Scrollbar>(
      find
          .descendant(
            of: find.byKey(const ValueKey<String>('review-card')),
            matching: find.byType(Scrollbar),
          )
          .first,
    );
    expect(scrollbar.thumbVisibility, isTrue);
    expect(
      tester.getSize(find.byKey(const ValueKey<String>('review-card'))).height,
      lessThanOrEqualTo(800),
    );
  });

  testWidgets('B+: системный кегль 130 % не ломает док', (
    WidgetTester tester,
  ) async {
    await pumpSession(
      tester,
      cards: <Card>[card()],
      size: const Size(390, 844),
      textScale: 1.3,
    );
    await reveal(tester);
    expect(tester.takeException(), isNull);
    expect(
      find.byKey(const ValueKey<String>('review-rating-panel')),
      findsOneWidget,
    );
    for (final Rating rating in Rating.values) {
      expect(
        find.byKey(ValueKey<String>('review-rating-${rating.name}')),
        findsOneWidget,
      );
    }
  });

  testWidgets('B+: тап по изображению вопроса раскрывает ответ', (
    WidgetTester tester,
  ) async {
    final Card imageCard = card(questionMedia: const <String>['media-q']);
    await pumpSession(
      tester,
      cards: <Card>[imageCard],
      media: <String, Uint8List>{'media-q': png},
    );
    await tester.tap(find.byKey(const ValueKey<String>('card-image-media-q')));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey<String>('review-rating-panel')),
      findsOneWidget,
      reason: 'тап по картинке не должен открывать зум вместо ответа',
    );
  });

  testWidgets('B+: полноэкранный просмотр вопроса доступен отдельной кнопкой', (
    WidgetTester tester,
  ) async {
    final Card imageCard = card(questionMedia: const <String>['media-q']);
    await pumpSession(
      tester,
      cards: <Card>[imageCard],
      media: <String, Uint8List>{'media-q': png},
    );
    await tester.tap(
      find.byKey(const ValueKey<String>('classic-question-image-open')),
    );
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey<String>('card-image-fullscreen')),
      findsOneWidget,
    );
  });

  testWidgets('B+: прокрутка включается только при переполнении', (
    WidgetTester tester,
  ) async {
    await pumpSession(tester, cards: <Card>[card(back: 'Короткий ответ')]);
    await reveal(tester);
    Scrollbar shortScrollbar() => tester.widget<Scrollbar>(
      find
          .descendant(
            of: find.byKey(const ValueKey<String>('review-card')),
            matching: find.byType(Scrollbar),
          )
          .first,
    );
    expect(shortScrollbar().thumbVisibility, isFalse);

    final String longBack = List<String>.filled(
      12,
      'Длинный ответ с несколькими предложениями для проверки прокрутки '
      'внутри карточки и отсутствия перекрытия нижним доком.',
    ).join(' ');
    await tester.pumpWidget(const SizedBox.shrink());
    await pumpSession(tester, cards: <Card>[card(back: longBack)]);
    await reveal(tester);
    expect(
      tester
          .widget<Scrollbar>(
            find
                .descendant(
                  of: find.byKey(const ValueKey<String>('review-card')),
                  matching: find.byType(Scrollbar),
                )
                .first,
          )
          .thumbVisibility,
      isTrue,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('B+: тень остаётся во время переворота', (
    WidgetTester tester,
  ) async {
    await pumpSession(tester, cards: <Card>[card()]);
    final Finder cardFinder = find.byKey(const ValueKey<String>('review-card'));
    List<BoxShadow> shadows() => <BoxShadow>[
      for (final DecoratedBox box in tester.widgetList<DecoratedBox>(
        find.descendant(of: cardFinder, matching: find.byType(DecoratedBox)),
      ))
        if (box.decoration is BoxDecoration)
          ...?((box.decoration as BoxDecoration).boxShadow),
    ];
    expect(shadows(), isNotEmpty);
    await tester.tap(cardFinder);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 80));
    expect(shadows(), isNotEmpty, reason: 'тень не исчезает на середине');
    await tester.pumpAndSettle();
    expect(shadows(), isNotEmpty);
  });

  testWidgets('B+: header показывает колоду и позицию', (
    WidgetTester tester,
  ) async {
    await pumpSession(tester, cards: <Card>[card()]);
    expect(find.text('Биология клетки'), findsOneWidget);
    expect(find.text('1 / 1'), findsOneWidget);
    final AppLocalizations l10n = AppLocalizations.of(
      tester.element(find.byType(ReviewSessionScreen)),
    );
    expect(
      tester
          .widget<Semantics>(
            find.byKey(const ValueKey<String>('review-progress')),
          )
          .properties
          .label,
      l10n.reviewCardCounter(1, 1),
    );
  });
}
