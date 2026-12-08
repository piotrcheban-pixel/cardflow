import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' hide Card;

import 'package:tezo/domain/cards/card.dart';
import 'package:tezo/ui/review/feed_card_view.dart';

import '../../helpers/decks_fakes.dart';
import '../../helpers/pump_app.dart';

/// ADR-078 / Q5: обе стороны построены заранее, flip 320 мс, тень постоянна,
/// изображение ответа не «доезжает» после середины.
void main() {
  final Uint8List png = base64Decode(
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==',
  );

  setUp(() {
    final TestWidgetsFlutterBinding binding =
        TestWidgetsFlutterBinding.ensureInitialized();
    binding.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: false);
  });

  tearDown(() {
    TestWidgetsFlutterBinding.ensureInitialized().platformDispatcher
        .clearAccessibilityFeaturesTestValue();
  });

  Card card({
    String front = 'Что такое ток?',
    String back = 'Движение заряда',
    List<String> questionMedia = const <String>[],
    List<String> answerMedia = const <String>[],
  }) {
    return makeCard(
      id: 'card-1',
      deckId: 'deck-1',
      front: front,
      back: back,
      questionMediaIds: questionMedia,
      answerMediaIds: answerMedia,
    );
  }

  Widget host({
    required Card value,
    required bool revealed,
    VoidCallback? onTap,
    Map<String, Uint8List> media = const <String, Uint8List>{},
    double width = 354,
    double height = 700,
    bool disableAnimations = false,
  }) {
    return appWithHome(
      overrides: const <Override>[],
      home: MediaQuery(
        data: MediaQueryData(
          size: Size(width, height),
          disableAnimations: disableAnimations,
        ),
        child: Scaffold(
          body: Center(
            child: SizedBox(
              width: width,
              height: height,
              child: FeedCardView(
                key: const ValueKey<String>('feed-card-test'),
                front: value.front,
                back: value.back,
                card: value,
                mediaBytes: media,
                revealed: revealed,
                onTap: onTap ?? () {},
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget togglingHost({
    required Card value,
    Map<String, Uint8List> media = const <String, Uint8List>{},
    double width = 354,
    double height = 700,
    bool disableAnimations = false,
  }) {
    return appWithHome(
      overrides: const <Override>[],
      home: _FlipHost(
        card: value,
        media: media,
        width: width,
        height: height,
        disableAnimations: disableAnimations,
      ),
    );
  }

  double faceOpacity(WidgetTester tester, String face) {
    final Finder finder = find.descendant(
      of: find.byKey(ValueKey<String>('feed-flip-$face')),
      matching: find.byType(FadeTransition),
    );
    return tester.widget<FadeTransition>(finder.first).opacity.value;
  }

  testWidgets('переворот 320 мс: вопрос → ответ → вопрос', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(togglingHost(value: card()));
    await tester.pumpAndSettle();

    expect(faceOpacity(tester, 'front'), 1);
    expect(faceOpacity(tester, 'back'), 0);

    await tester.tap(find.text('Что такое ток?'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 80));
    // Лицо вопроса ещё видно, зеркальный оборот не просвечивает.
    expect(faceOpacity(tester, 'front'), 1);
    expect(faceOpacity(tester, 'back'), 0);
    expect(
      find.byKey(const ValueKey<String>('feed-face-question')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey<String>('feed-face-answer')),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);

    await tester.pump(const Duration(milliseconds: 80));
    expect(faceOpacity(tester, 'front'), greaterThan(0));
    expect(faceOpacity(tester, 'back'), greaterThan(0));

    await tester.pump(const Duration(milliseconds: 200));
    await tester.pumpAndSettle();
    expect(faceOpacity(tester, 'front'), 0);
    expect(faceOpacity(tester, 'back'), 1);
    expect(
      find.byKey(const ValueKey<String>('feed-card-back')),
      findsOneWidget,
    );

    await tester.tap(find.text('Движение заряда'));
    await tester.pumpAndSettle();
    expect(faceOpacity(tester, 'front'), 1);
    expect(faceOpacity(tester, 'back'), 0);
  });

  testWidgets('изображение ответа построено заранее и не появляется позже', (
    WidgetTester tester,
  ) async {
    final Card value = card(
      front: 'Вопрос с картинкой',
      back: 'Ответ с картинкой',
      questionMedia: const <String>['q1'],
      answerMedia: const <String>['a1'],
    );
    await tester.pumpWidget(
      togglingHost(
        value: value,
        media: <String, Uint8List>{'q1': png, 'a1': png},
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey<String>('card-image-q1')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('card-image-a1')), findsOneWidget);
    expect(faceOpacity(tester, 'front'), 1);
    expect(faceOpacity(tester, 'back'), 0);

    await tester.tap(find.text('Вопрос с картинкой'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 160));
    expect(find.byKey(const ValueKey<String>('card-image-a1')), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pumpAndSettle();
    expect(faceOpacity(tester, 'back'), 1);
  });

  testWidgets('тень остаётся на внешней оболочке до и во время переворота', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(togglingHost(value: card()));
    await tester.pumpAndSettle();

    List<BoxShadow>? shadows() {
      for (final DecoratedBox box in tester.widgetList<DecoratedBox>(
        find.descendant(
          of: find.byType(FeedCardView),
          matching: find.byType(DecoratedBox),
        ),
      )) {
        final Decoration decoration = box.decoration;
        if (decoration is BoxDecoration && decoration.boxShadow != null) {
          return decoration.boxShadow;
        }
      }
      return null;
    }

    expect(shadows(), isNotNull);
    await tester.tap(find.text('Что такое ток?'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 120));
    expect(shadows(), isNotNull, reason: 'тень не исчезает в середине');
    await tester.pumpAndSettle();
    expect(shadows(), isNotNull);
  });

  testWidgets('длинный текст: «Читать целиком» открывает лист', (
    WidgetTester tester,
  ) async {
    final String longBack = List<String>.filled(
      80,
      'Очень длинный ответ, который не помещается в карточку',
    ).join(' ');
    final Card value = card(front: 'Вопрос', back: longBack);
    await tester.pumpWidget(
      host(value: value, revealed: true, width: 354, height: 520),
    );
    await tester.pumpAndSettle();
    final Finder readFull = find.byKey(
      const ValueKey<String>('feed-read-full-answer'),
    );
    expect(readFull, findsOneWidget);
    await tester.tap(readFull);
    await tester.pumpAndSettle();
    expect(find.text(l10nOf(tester).feedFullTextTitle), findsOneWidget);
  });

  testWidgets('reduced motion: переворот мгновенный', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      togglingHost(value: card(), disableAnimations: true),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Что такое ток?'));
    await tester.pump();
    expect(faceOpacity(tester, 'back'), 1);
    expect(faceOpacity(tester, 'front'), 0);
  });

  testWidgets('внешняя геометрия не меняется во время переворота', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(togglingHost(value: card()));
    await tester.pumpAndSettle();
    final Size before = tester.getSize(find.byType(FeedCardView));
    await tester.tap(find.text('Что такое ток?'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 160));
    final Size mid = tester.getSize(find.byType(FeedCardView));
    await tester.pumpAndSettle();
    final Size after = tester.getSize(find.byType(FeedCardView));
    expect(mid, before);
    expect(after, before);
  });
}

class _FlipHost extends StatefulWidget {
  const _FlipHost({
    required this.card,
    required this.media,
    required this.width,
    required this.height,
    required this.disableAnimations,
  });

  final Card card;
  final Map<String, Uint8List> media;
  final double width;
  final double height;
  final bool disableAnimations;

  @override
  State<_FlipHost> createState() => _FlipHostState();
}

class _FlipHostState extends State<_FlipHost> {
  bool _revealed = false;

  @override
  Widget build(BuildContext context) {
    return MediaQuery(
      data: MediaQueryData(
        size: Size(widget.width, widget.height),
        disableAnimations: widget.disableAnimations,
      ),
      child: Scaffold(
        body: Center(
          child: SizedBox(
            width: widget.width,
            height: widget.height,
            child: FeedCardView(
              key: const ValueKey<String>('feed-card-test'),
              front: widget.card.front,
              back: widget.card.back,
              card: widget.card,
              mediaBytes: widget.media,
              revealed: _revealed,
              onTap: () => setState(() => _revealed = !_revealed),
            ),
          ),
        ),
      ),
    );
  }
}
