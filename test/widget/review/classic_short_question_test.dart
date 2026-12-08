import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' hide Card;

import 'package:tezo/domain/cards/card.dart';
import 'package:tezo/domain/cards/media_metadata.dart';
import 'package:tezo/domain/decks/deck_summary.dart';
import 'package:tezo/domain/generation/card_image_kind.dart';
import 'package:tezo/ui/cards/content/card_content_view.dart';
import 'package:tezo/ui/cards/content/cloze_text.dart';
import 'package:tezo/ui/cards/content/latex_text.dart';
import 'package:tezo/ui/review/classic/classic_study_card.dart';
import 'package:tezo/ui/review/classic/classic_study_theme.dart';

import '../../helpers/decks_fakes.dart';
import '../../helpers/pump_app.dart';
import '../../helpers/review_fakes.dart';

/// CF-22 · REDESIGN-17 · Wave 3: вертикальное позиционирование короткого
/// содержимого «Классики».
///
/// Контракт: короткий текст вопроса/ответа начинается сразу под надзаголовком
/// стороны (верхняя привязка), длинное содержимое продолжает прокручиваться от
/// верхнего края; карточка с изображением и «Тренировка» сохраняют оптическое
/// центрирование. Сцена 500/640, нижний док и механика переворота не меняются.
///
/// До CF-22 короткий текст центрировался: зазор сверху 182 px при 390×844
/// (`evidence/cf22/before/`), из-за чего вопрос «тонул» в пустой карточке.
void main() {
  /// Верхняя граница «прижато к верху»: зазор до содержимого в области
  /// прокрутки. 32 px — утверждённый верхний отступ (24–32 в плане), 40 —
  /// допуск на округление шрифтов.
  const double kMaxTopGap = 40;

  /// Нижняя граница: содержимое не должно прилипать к самому краю (отступ
  /// обязан остаться «нормальным внутренним отступом»).
  const double kMinTopGap = 16;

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
    String front = 'Что такое митохондрия?',
    String back =
        'Органелла, в которой происходит клеточное дыхание и синтез АТФ.',
    CardType cardType = CardType.basic,
    List<String> questionMedia = const <String>[],
  }) {
    return makeCard(
      id: id,
      deckId: 'deck-1',
      front: front,
      back: back,
      cardType: cardType,
      questionMediaIds: questionMedia,
      createdAt: DateTime.utc(2026, 11, 12, 10),
    );
  }

  final String longFront = <String>[
    'Почему при симметричной нагрузке трёхфазной цепи ток в нейтральном '
        'проводе равен нулю? Объясните, как связаны фазные напряжения и токи, '
        'что происходит при несимметричной нагрузке и почему предохранитель в '
        'нейтральном проводе не устанавливают.',
    'Опишите векторную диаграмму и укажите, какие величины остаются неизменными '
        'при изменении режима.',
  ].join('\n\n');

  final String longBack = <String>[
    'При симметричной нагрузке фазные токи равны по действующему значению и '
        'сдвинуты друг относительно друга на 120 градусов. Векторная сумма трёх '
        'таких токов равна нулю, поэтому в нейтральном проводе ток отсутствует.',
    'Это позволяет выполнять нейтральный провод без изоляции в сетях с '
        'глухозаземлённой нейтралью и снижает потери. При несимметричной '
        'нагрузке равенство нарушается: появляется ток несимметрии, который '
        'протекает по нейтральному проводу.',
    'Поэтому предохранитель в нейтральном проводе не устанавливают — его '
        'перегорание привело бы к опасному смещению нейтрали и перенапряжению на '
        'менее загруженных фазах.',
  ].join('\n\n');

  Future<void> pumpSession(
    WidgetTester tester, {
    required List<Card> cards,
    Size size = const Size(390, 844),
    double textScale = 1,
    bool practice = false,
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
        initialLocation: practice
            ? '/decks/deck-1/practice'
            : '/decks/deck-1/study',
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> reveal(WidgetTester tester, {bool practice = false}) async {
    await tester.tap(
      find.byKey(ValueKey<String>(practice ? 'practice-card' : 'review-card')),
    );
    await tester.pump();
    await tester.pump(kClassicStudyFlipDuration);
    await tester.pumpAndSettle();
  }

  /// Геометрия сцены: область прокрутки, фактическое содержимое и прокрутка.
  _Geometry measure(WidgetTester tester) {
    final Finder cardFinder = find.byKey(const ValueKey<String>('review-card'));
    final Finder bodyFinder = find.descendant(
      of: cardFinder,
      matching: find.byType(ClassicScrollBody),
    );
    final Finder contents = find.descendant(
      of: bodyFinder,
      matching: find.byType(CardContentView),
    );
    final Rect body = tester.getRect(bodyFinder);
    final Rect first = tester.getRect(contents.first);
    final Rect last = tester.getRect(contents.last);
    final ClassicScrollBody widget = tester.widget<ClassicScrollBody>(
      bodyFinder,
    );
    final bool hasClients = widget.controller.hasClients;
    final Scrollbar scrollbar = tester.widget<Scrollbar>(
      find.descendant(of: cardFinder, matching: find.byType(Scrollbar)).first,
    );
    return _Geometry(
      card: tester.getRect(cardFinder),
      body: body,
      contentTop: first.top,
      contentBottom: last.bottom,
      maxScroll: hasClients ? widget.controller.position.maxScrollExtent : 0,
      scrollbarVisible: scrollbar.thumbVisibility ?? false,
    );
  }

  String describe(_Geometry g) =>
      'зазор сверху=${g.topGap.toStringAsFixed(1)}, '
      'снизу=${g.bottomGap.toStringAsFixed(1)}, '
      'содержимое=${g.contentHeight.toStringAsFixed(1)}, '
      'область=${g.body.height.toStringAsFixed(1)}, '
      'centered=${g.centeredTopGap.toStringAsFixed(1)}, '
      'maxScroll=${g.maxScroll.toStringAsFixed(1)}';

  void expectTopAnchored(_Geometry g, String scenario) {
    expect(
      g.topGap,
      inInclusiveRange(kMinTopGap, kMaxTopGap),
      reason:
          '$scenario: короткое содержимое должно начинаться под верхним краем '
          'области прокрутки. ${describe(g)}',
    );
    expect(
      g.maxScroll,
      lessThanOrEqualTo(0.5),
      reason:
          '$scenario: верхняя привязка не должна создавать прокрутку. '
          '${describe(g)}',
    );
  }

  void expectCentered(_Geometry g, String scenario) {
    if (g.contentHeight >= g.body.height) {
      // Переполнение: центрировать нечего — содержимое прижато к верхнему
      // краю и прокручивается (прежнее поведение Center при переполнении).
      expect(
        g.topGap,
        closeTo(0, 0.5),
        reason: '$scenario: переполнение начинается сверху. ${describe(g)}',
      );
      return;
    }
    expect(
      g.topGap,
      closeTo(g.centeredTopGap, 1.5),
      reason:
          '$scenario: оптика центрирования должна сохраниться. ${describe(g)}',
    );
    expect(
      g.maxScroll,
      lessThanOrEqualTo(0.5),
      reason: '$scenario: прокрутки быть не должно. ${describe(g)}',
    );
  }

  testWidgets('короткий текстовый вопрос прижат к верху (390×844)', (
    WidgetTester tester,
  ) async {
    await pumpSession(tester, cards: <Card>[card()]);
    final _Geometry g = measure(tester);
    debugPrint('CF22 short question 390×844: ${describe(g)}');
    expect(g.card.height, ClassicStudyTheme.textCardHeight);
    expect(
      find.text('Что такое митохондрия?'),
      findsOneWidget,
      reason: 'вопрос виден целиком',
    );
    expectTopAnchored(g, 'короткий вопрос 390×844');
    expect(tester.takeException(), isNull);
  });

  testWidgets('короткий вопрос с изображением сохраняет центрирование', (
    WidgetTester tester,
  ) async {
    final Card imageCard = card(questionMedia: const <String>['media-q']);
    await pumpSession(
      tester,
      cards: <Card>[imageCard],
      media: <String, Uint8List>{'media-q': png},
    );
    final _Geometry question = measure(tester);
    debugPrint('CF22 image question 390×844: ${describe(question)}');
    expect(
      find.byKey(const ValueKey<String>('card-image-media-q')),
      findsOneWidget,
    );
    expect(
      question.card.height,
      greaterThan(ClassicStudyTheme.textCardHeight),
      reason: 'сцена с изображением остаётся выше текстовой (640-политика)',
    );
    expect(
      question.contentHeight,
      greaterThan(ClassicStudyTheme.textCardHeight * 0.5),
    );
    expectCentered(question, 'вопрос с изображением');

    await reveal(tester);
    final _Geometry answer = measure(tester);
    debugPrint('CF22 image answer 390×844: ${describe(answer)}');
    expect(
      find.byKey(const ValueKey<String>('classic-question-thumb-media-q')),
      findsOneWidget,
    );
    expectCentered(answer, 'ответ карточки с изображением');
    expect(tester.takeException(), isNull);
  });

  testWidgets('длинный вопрос прокручивается от верхнего края (390×844)', (
    WidgetTester tester,
  ) async {
    await pumpSession(
      tester,
      cards: <Card>[card(front: longFront, back: longBack)],
    );
    final _Geometry g = measure(tester);
    debugPrint('CF22 long question 390×844: ${describe(g)}');
    expect(
      g.maxScroll,
      greaterThan(100),
      reason: 'длинный вопрос должен прокручиваться: ${describe(g)}',
    );
    expect(
      g.topGap,
      closeTo(0, 0.5),
      reason:
          'переполненное содержимое остаётся у верхнего края: ${describe(g)}',
    );
    expect(g.scrollbarVisible, isTrue, reason: 'подсказка прокрутки видна');
    expect(tester.takeException(), isNull);
  });

  testWidgets('длинный ответ прокручивается от верхнего края', (
    WidgetTester tester,
  ) async {
    await pumpSession(
      tester,
      cards: <Card>[card(front: longFront, back: longBack)],
    );
    await reveal(tester);
    final _Geometry g = measure(tester);
    debugPrint('CF22 long answer 390×844: ${describe(g)}');
    expect(g.maxScroll, greaterThan(100));
    expect(g.topGap, closeTo(0, 0.5));
    expect(tester.takeException(), isNull);
  });

  testWidgets('вопрос с LaTeX прижат к верху и формула отрисована', (
    WidgetTester tester,
  ) async {
    await pumpSession(
      tester,
      cards: <Card>[
        card(
          front: r'Чему равна энергия покоя частицы? $E_0 = mc^2$',
          back: r'$E_0 = mc^2$, где $m$ — масса покоя.',
        ),
      ],
    );
    final _Geometry g = measure(tester);
    debugPrint('CF22 latex question 390×844: ${describe(g)}');
    expect(find.byType(LatexText), findsOneWidget);
    expectTopAnchored(g, 'вопрос с LaTeX');
    expect(tester.takeException(), isNull);
  });

  testWidgets('вопрос с cloze прижат к верху', (WidgetTester tester) async {
    await pumpSession(
      tester,
      cards: <Card>[
        card(
          front: 'Столица России — {{Москва}}.',
          back: 'Город федерального значения.',
          cardType: CardType.cloze,
        ),
      ],
    );
    final _Geometry g = measure(tester);
    debugPrint('CF22 cloze question 390×844: ${describe(g)}');
    expect(find.byType(ClozeText), findsOneWidget);
    expectTopAnchored(g, 'вопрос с cloze');
    expect(tester.takeException(), isNull);
  });

  testWidgets('короткий ответ на обороте прижат к верху (390×844)', (
    WidgetTester tester,
  ) async {
    await pumpSession(tester, cards: <Card>[card()]);
    await reveal(tester);
    final _Geometry g = measure(tester);
    debugPrint('CF22 short answer 390×844: ${describe(g)}');
    expect(find.textContaining('Органелла'), findsOneWidget);
    expectTopAnchored(g, 'короткий ответ');
    expect(tester.takeException(), isNull);
  });

  testWidgets('переворот не меняет сцену и док, ответ приходит к верху', (
    WidgetTester tester,
  ) async {
    await pumpSession(tester, cards: <Card>[card()]);
    final Rect cardBefore = tester.getRect(
      find.byKey(const ValueKey<String>('review-card')),
    );
    final Rect dockBefore = tester.getRect(
      find.byKey(const ValueKey<String>('review-dock')),
    );
    await reveal(tester);
    final Rect cardAfter = tester.getRect(
      find.byKey(const ValueKey<String>('review-card')),
    );
    final Rect dockAfter = tester.getRect(
      find.byKey(const ValueKey<String>('review-dock')),
    );
    expect(cardAfter, cardBefore, reason: 'размер и позиция сцены не меняются');
    expect(dockAfter, dockBefore, reason: 'нижний док не двигается');
    final _Geometry g = measure(tester);
    debugPrint('CF22 after flip 390×844: ${describe(g)}');
    expectTopAnchored(g, 'ответ после переворота');
    expect(tester.takeException(), isNull);
  });

  testWidgets('масштабы 100/130/150 на 360×800: вопрос прижат к верху', (
    WidgetTester tester,
  ) async {
    for (final double scale in <double>[1, 1.3, 1.5]) {
      await tester.pumpWidget(const SizedBox.shrink());
      await pumpSession(
        tester,
        cards: <Card>[card()],
        size: const Size(360, 800),
        textScale: scale,
      );
      final _Geometry g = measure(tester);
      debugPrint('CF22 360×800 @${(scale * 100).round()}%: ${describe(g)}');
      expectTopAnchored(g, '360×800 @${(scale * 100).round()}%');
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets('ширины 360/390/430 и десктоп 800×600, 1280×800', (
    WidgetTester tester,
  ) async {
    const List<Size> sizes = <Size>[
      Size(360, 800),
      Size(390, 844),
      Size(430, 932),
      Size(800, 600),
      Size(1280, 800),
    ];
    for (final Size size in sizes) {
      await tester.pumpWidget(const SizedBox.shrink());
      await pumpSession(tester, cards: <Card>[card()], size: size);
      final _Geometry g = measure(tester);
      debugPrint('CF22 $size: ${describe(g)}');
      expectTopAnchored(g, '$size');
      expect(
        g.card.bottom,
        lessThanOrEqualTo(size.height + 0.5),
        reason: '$size: карточка не выходит за экран',
      );
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets('Practice сохраняет центрирование короткого вопроса', (
    WidgetTester tester,
  ) async {
    await pumpSession(tester, cards: <Card>[card()], practice: true);
    final _Geometry g = measure(tester);
    debugPrint('CF22 practice 390×844: ${describe(g)}');
    expect(find.byKey(const ValueKey<String>('practice-card')), findsOneWidget);
    expectCentered(g, 'Practice 390×844');
    expect(
      g.topGap,
      greaterThan(80),
      reason: 'CF-22 не меняет «Тренировку»: ${describe(g)}',
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('Practice 360×800 @150%: центрирование и ответ не сдвинуты', (
    WidgetTester tester,
  ) async {
    await pumpSession(
      tester,
      cards: <Card>[card()],
      size: const Size(360, 800),
      textScale: 1.5,
      practice: true,
    );
    final _Geometry question = measure(tester);
    debugPrint('CF22 practice 360×800@150: ${describe(question)}');
    expectCentered(question, 'Practice 360×800 @150%');

    await reveal(tester, practice: true);
    final _Geometry answer = measure(tester);
    debugPrint('CF22 practice answer 360×800@150: ${describe(answer)}');
    expectCentered(answer, 'Practice ответ 360×800 @150%');
    expect(tester.takeException(), isNull);
  });
}

/// Геометрия сцены «Классики» в момент замера.
class _Geometry {
  const _Geometry({
    required this.card,
    required this.body,
    required this.contentTop,
    required this.contentBottom,
    required this.maxScroll,
    required this.scrollbarVisible,
  });

  /// Прямоугольник сцены (карточки).
  final Rect card;

  /// Прямоугольник области прокрутки (между надзаголовком и низом карточки).
  final Rect body;

  /// Верх фактического содержимого.
  final double contentTop;

  /// Низ фактического содержимого.
  final double contentBottom;

  /// Максимальная прокрутка; 0 — содержимое помещается.
  final double maxScroll;

  /// Виден ли скроллбар-подсказка.
  final bool scrollbarVisible;

  /// Зазор между верхом области прокрутки и содержимым.
  double get topGap => contentTop - body.top;

  /// Зазор между содержимым и низом области прокрутки.
  double get bottomGap => body.bottom - contentBottom;

  /// Фактическая высота содержимого.
  double get contentHeight => contentBottom - contentTop;

  /// Какой зазор дало бы оптическое центрирование.
  double get centeredTopGap => (body.height - contentHeight) / 2;
}
