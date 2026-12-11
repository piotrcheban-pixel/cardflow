import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' hide Card;

import 'package:tezo/ui/review/feed_card_view.dart';

import '../../helpers/pump_app.dart';

void main() {
  // RED-фаза (TEZO: длинный вопрос в ленте).
  //
  // Требование: длинный вопрос читается целиком внутри карточки — область
  // текста прокручивается, полоса прокрутки видна только при реальном
  // переполнении, прокрутка не ломает свайп ленты.
  //
  // На исходном коде проверки падают на уровне утверждений: `FeedTextBlock`
  // строится с `NeverScrollableScrollPhysics`, полосы прокрутки нет, а
  // смещение текста остаётся нулевым.

  String longQuestion() => List<String>.filled(
    24,
    'Объясните, почему при последовательном соединении проводников сила тока '
    'одинакова на всех участках цепи.',
  ).join(' ');

  Widget singleCard({
    required String front,
    String back = 'Ответ',
    required Size size,
    double textScale = 1,
    bool revealed = false,
  }) {
    return appWithHome(
      overrides: const <Override>[],
      home: Builder(
        builder: (BuildContext context) {
          return MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: TextScaler.linear(textScale)),
            child: Scaffold(
              body: Center(
                child: SizedBox(
                  width: size.width,
                  height: size.height,
                  child: FeedCardView(
                    front: front,
                    back: back,
                    revealed: revealed,
                    onTap: () {},
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Finder card() => find.byKey(const ValueKey<String>('feed-card'));

  /// Смещение прокрутки области текста.
  double textOffset(WidgetTester tester) {
    final Finder scrollable = find.descendant(
      of: card(),
      matching: find.byType(Scrollable),
    );
    if (scrollable.evaluate().isEmpty) return 0;
    final ScrollableState state = tester.state<ScrollableState>(
      scrollable.first,
    );
    return state.position.pixels;
  }

  testWidgets('длинный вопрос: текст прокручивается внутри карточки', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      singleCard(front: longQuestion(), size: const Size(390, 760)),
    );
    await tester.pumpAndSettle();

    expect(
      tester.takeException(),
      isNull,
      reason: 'длинный вопрос не должен давать overflow',
    );

    // Тащим текст вверх — вопрос обязан прокрутиться, а не остаться на месте.
    await tester.dragFrom(tester.getCenter(card()), const Offset(0, -180));
    await tester.pumpAndSettle();

    expect(
      textOffset(tester),
      greaterThan(0),
      reason: 'длинный вопрос должен прокручиваться в пределах карточки',
    );
  });

  testWidgets('длинный вопрос: полоса прокрутки видна', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      singleCard(front: longQuestion(), size: const Size(390, 760)),
    );
    await tester.pumpAndSettle();

    final Finder scrollbar = find.descendant(
      of: card(),
      matching: find.byType(Scrollbar),
    );
    expect(
      scrollbar,
      findsWidgets,
      reason: 'пользователь должен видеть, что текст продолжается',
    );
    expect(
      tester.widget<Scrollbar>(scrollbar.first).thumbVisibility ?? false,
      isTrue,
      reason: 'при переполнении полоса прокрутки постоянная',
    );
  });

  testWidgets('короткий вопрос: ни полосы прокрутки, ни пустой области', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      singleCard(front: 'Что такое ток?', size: const Size(390, 760)),
    );
    await tester.pumpAndSettle();

    final Finder scrollbar = find.descendant(
      of: card(),
      matching: find.byType(Scrollbar),
    );
    for (final Scrollbar widget in tester.widgetList<Scrollbar>(scrollbar)) {
      expect(
        widget.thumbVisibility,
        isFalse,
        reason: 'короткий вопрос не получает полосу прокрутки',
      );
    }
    // Ключ градиента строится как `<prefix>-fade-bottom`, где префикс — сторона
    // (`feed-question`/`feed-answer`, см. `FeedTextBlock.decorationKeyPrefix`).
    expect(
      find.byKey(const ValueKey<String>('feed-question-fade-bottom')),
      findsNothing,
      reason: 'нет обрезки — нет градиента',
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('длинный вопрос: градиент обрезки у нижнего края есть', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      singleCard(front: longQuestion(), size: const Size(390, 760)),
    );
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey<String>('feed-question-fade-bottom')),
      findsOneWidget,
      reason: 'текст продолжается — у края мягкий градиент',
    );
  });

  testWidgets('свайп по тексту не переключает карточку, а прокручивает его', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final PageController controller = PageController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      appWithHome(
        overrides: const <Override>[],
        home: Scaffold(
          body: PageView.builder(
            controller: controller,
            scrollDirection: Axis.vertical,
            itemCount: 2,
            itemBuilder: (BuildContext context, int index) {
              return FeedCardView(
                key: ValueKey<String>('page-$index'),
                front: index == 0 ? longQuestion() : 'Вторая карточка',
                back: 'Ответ $index',
                revealed: false,
                onTap: () {},
                position: index + 1,
                total: 2,
              );
            },
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.dragFrom(
      tester.getCenter(find.byKey(const ValueKey<String>('page-0'))),
      const Offset(0, -140),
    );
    await tester.pumpAndSettle();

    expect(
      controller.page?.round(),
      0,
      reason: 'прокрутка текста не должна листать ленту',
    );
    // Смещение доказывает, что жест действительно ушёл тексту, а не просто
    // «не сработал» на коротком жесте (иначе тест был бы тавтологией).
    expect(textOffset(tester), greaterThan(0));
  });

  testWidgets('нет overflow: размеры экрана × масштаб текста', (
    WidgetTester tester,
  ) async {
    addTearDown(tester.view.reset);
    for (final double width in <double>[320, 360, 390, 430]) {
      for (final double scale in <double>[1, 1.25, 1.5, 2]) {
        tester.view.physicalSize = Size(width, 844);
        tester.view.devicePixelRatio = 1;
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpWidget(
          singleCard(
            front: longQuestion(),
            size: Size(width, 720),
            textScale: scale,
          ),
        );
        await tester.pumpAndSettle();
        expect(
          tester.takeException(),
          isNull,
          reason: 'overflow при ширине $width и масштабе $scale',
        );
      }
    }
  });

  testWidgets('«Читать целиком» остаётся в границах карточки при 200 %', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(320, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      singleCard(
        front: longQuestion(),
        size: const Size(320, 720),
        textScale: 2,
      ),
    );
    await tester.pumpAndSettle();
    final Finder readFull = find.byKey(
      const ValueKey<String>('feed-read-full-question'),
    );
    expect(readFull, findsOneWidget);
    final Rect cardRect = tester.getRect(card());
    final Rect button = tester.getRect(readFull);
    expect(cardRect.contains(button.topLeft), isTrue);
    expect(cardRect.contains(button.bottomRight - const Offset(1, 1)), isTrue);
    expect(tester.takeException(), isNull);
  });

  // --- Передача жеста и сброс прокрутки (новый контракт ленты) ------------

  Widget pagedHost({
    required PageController controller,
    required List<String> fronts,
  }) {
    return appWithHome(
      overrides: const <Override>[],
      home: Scaffold(
        body: PageView.builder(
          controller: controller,
          scrollDirection: Axis.vertical,
          itemCount: fronts.length,
          itemBuilder: (BuildContext context, int index) {
            return FeedCardView(
              key: ValueKey<String>('page-$index'),
              front: fronts[index],
              back: 'Ответ $index',
              revealed: false,
              onTap: () {},
              position: index + 1,
              total: fronts.length,
              onNavigate: (int delta) {
                final int target = (controller.page ?? 0).round() + delta;
                if (target < 0 || target >= fronts.length) return;
                controller.animateToPage(
                  target,
                  duration: const Duration(milliseconds: 180),
                  curve: Curves.easeOut,
                );
              },
            );
          },
        ),
      ),
    );
  }

  testWidgets('жест у нижнего края текста листает ленту вперёд', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final PageController controller = PageController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      pagedHost(
        controller: controller,
        fronts: <String>[longQuestion(), 'Вторая карточка'],
      ),
    );
    await tester.pumpAndSettle();

    // Докручиваем текст до конца (программно — без длинных серий жестов).
    final ScrollableState longState = tester.state<ScrollableState>(
      find.descendant(of: card(), matching: find.byType(Scrollable)).first,
    );
    longState.position.jumpTo(longState.position.maxScrollExtent);
    await tester.pumpAndSettle();
    expect(controller.page?.round(), 0, reason: 'сначала текст, не лента');

    // Продолжаем жест за край — лента листается.
    await tester.dragFrom(tester.getCenter(card()), const Offset(0, -200));
    await tester.pumpAndSettle();
    expect(
      controller.page?.round(),
      1,
      reason: 'докрученный до края жест должен листать ленту',
    );
  });

  testWidgets('новая карточка открывается с нулевой прокруткой текста', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final PageController controller = PageController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      pagedHost(
        controller: controller,
        fronts: <String>[longQuestion(), longQuestion()],
      ),
    );
    await tester.pumpAndSettle();
    await tester.dragFrom(tester.getCenter(card()), const Offset(0, -160));
    await tester.pumpAndSettle();
    expect(textOffset(tester), greaterThan(0));

    // Переход на вторую карточку (кнопкой страницы, без прокрутки текста).
    controller.jumpToPage(1);
    await tester.pumpAndSettle();

    final Finder secondScroll = find.descendant(
      of: find.byKey(const ValueKey<String>('page-1')),
      matching: find.byType(Scrollable),
    );
    final ScrollableState state = tester.state<ScrollableState>(
      secondScroll.first,
    );
    expect(
      state.position.pixels,
      0,
      reason: 'новая карточка не наследует прокрутку предыдущей',
    );
  });

  testWidgets('переворот карточки не переносит прокрутку вопроса на ответ', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final String long = longQuestion();
    Widget host({required bool revealed}) => appWithHome(
      overrides: const <Override>[],
      home: Scaffold(
        body: Center(
          child: SizedBox(
            width: 390,
            height: 760,
            child: FeedCardView(
              front: long,
              back: long,
              revealed: revealed,
              onTap: () {},
            ),
          ),
        ),
      ),
    );

    await tester.pumpWidget(host(revealed: false));
    await tester.pumpAndSettle();
    await tester.dragFrom(
      tester.getCenter(find.byKey(const ValueKey<String>('feed-card'))),
      const Offset(0, -160),
    );
    await tester.pumpAndSettle();
    expect(textOffset(tester), greaterThan(0));

    await tester.pumpWidget(host(revealed: true));
    await tester.pumpAndSettle();

    final Finder answerScroll = find.descendant(
      of: find.byKey(const ValueKey<String>('feed-answer-scroll')),
      matching: find.byType(Scrollable),
    );
    final ScrollableState state = tester.state<ScrollableState>(
      answerScroll.first,
    );
    expect(
      state.position.pixels,
      0,
      reason: 'позиция вопроса не переносится на ответ',
    );
  });

  testWidgets('короткий текст: свайп по карточке листает ленту', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final PageController controller = PageController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      pagedHost(
        controller: controller,
        fronts: <String>['Короткий вопрос', 'Вторая карточка'],
      ),
    );
    await tester.pumpAndSettle();

    await tester.flingFrom(
      tester.getCenter(card()),
      const Offset(0, -320),
      1200,
    );
    await tester.pumpAndSettle();

    expect(
      controller.page?.round(),
      1,
      reason: 'короткий вопрос не перехватывает жест ленты',
    );
  });
}
