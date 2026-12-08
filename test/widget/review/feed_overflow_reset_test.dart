import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:tezo/ui/review/feed/feed_card_view.dart';

import '../../helpers/pump_app.dart';

/// GH-01/m-6: «Читать целиком» должно пересчитываться на каждой карточке —
/// и при длинном→длинном тексте, и при длинном→коротком. Приложение не
/// перемонтируется, поэтому состояние виджета действительно переиспользуется.
void main() {
  testWidgets('переполнение пересчитывается при смене текста карточки', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final String longText = List<String>.filled(
      40,
      'Очень длинный вопрос, который точно не помещается в карточку.',
    ).join(' ');
    final ValueNotifier<String> front = ValueNotifier<String>(longText);
    addTearDown(front.dispose);

    await tester.pumpWidget(
      appWithHome(
        overrides: const <Override>[],
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 360,
              height: 420,
              child: ValueListenableBuilder<String>(
                valueListenable: front,
                builder: (BuildContext context, String value, Widget? child) {
                  return FeedCardView(
                    front: value,
                    back: 'Ответ',
                    revealed: false,
                    onTap: () {},
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey<String>('feed-read-full-question')),
      findsOneWidget,
      reason: 'длинный текст обязан предложить «Читать целиком»',
    );

    // Длинный → другой длинный: состояние переиспользуется, кнопка обязана
    // остаться (регресс m-6: раньше она пропадала).
    front.value = '$longText Продолжение вопроса.';
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey<String>('feed-read-full-question')),
      findsOneWidget,
      reason: 'новая длинная карточка тоже переполнена',
    );

    // Длинный → короткий: кнопка исчезает.
    front.value = 'Короткий вопрос?';
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey<String>('feed-read-full-question')),
      findsNothing,
      reason: 'на коротком тексте действие не должно остаться',
    );
  });
}
