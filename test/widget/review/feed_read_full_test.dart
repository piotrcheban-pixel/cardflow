import 'dart:typed_data';

import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' hide Card;

import 'package:tezo/domain/cards/media_metadata.dart';

import 'package:tezo/ui/review/feed_card_view.dart';

import '../../helpers/decks_fakes.dart';
import '../../helpers/pump_app.dart';

/// CF-14 (REDESIGN-16, Wave 2): «Читать целиком» — только при реальном
/// переполнении, а не при длине текста больше 160 символов.
void main() {
  Widget host({
    required String front,
    required String back,
    required Size size,
    bool revealed = false,
    double textScale = 1,
  }) {
    final Widget content = appWithHome(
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
                    card: makeCard(
                      id: 'card-1',
                      deckId: 'deck-1',
                      front: front,
                      back: back,
                    ),
                    mediaBytes: const <String, Uint8List>{},
                    mediaMetadata: const <String, MediaMetadata>{},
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
    return content;
  }

  Finder readFull() =>
      find.byKey(const ValueKey<String>('feed-read-full-question'));

  final String longButFits = List<String>.filled(
    7,
    'Короткая фраза для проверки',
  ).join(' ');

  void setView(WidgetTester tester, Size size) {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
  }

  testWidgets('короткий текст: ссылки нет', (WidgetTester tester) async {
    await tester.pumpWidget(
      host(front: 'Что такое ток?', back: 'Ответ', size: const Size(420, 360)),
    );
    await tester.pumpAndSettle();
    expect(readFull(), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('длинный текст, который помещается: ссылки нет', (
    WidgetTester tester,
  ) async {
    expect(longButFits.length, greaterThan(160));
    setView(tester, const Size(1600, 1200));
    await tester.pumpWidget(
      host(front: longButFits, back: 'Ответ', size: const Size(1500, 1100)),
    );
    await tester.pumpAndSettle();
    expect(readFull(), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('текст, который не помещается: ссылка есть и открывает лист', (
    WidgetTester tester,
  ) async {
    final String longText = List<String>.filled(
      80,
      'Очень длинный вопрос, который не помещается в карточку',
    ).join(' ');
    await tester.pumpWidget(
      host(front: longText, back: 'Ответ', size: const Size(420, 360)),
    );
    await tester.pumpAndSettle();
    expect(readFull(), findsOneWidget);

    await tester.tap(readFull());
    await tester.pumpAndSettle();
    expect(find.text(l10nOf(tester).feedFullTextTitle), findsOneWidget);
  });

  testWidgets('130 % и 150 %: ссылка зависит от фактического переполнения', (
    WidgetTester tester,
  ) async {
    setView(tester, const Size(1600, 1200));
    for (final double scale in <double>[1.3, 1.5]) {
      await tester.pumpWidget(const SizedBox.shrink());
      // Текст длиннее 160 символов, но в большой карточке помещается.
      await tester.pumpWidget(
        host(
          front: longButFits,
          back: 'Ответ',
          size: const Size(1500, 1100),
          textScale: scale,
        ),
      );
      await tester.pumpAndSettle();
      expect(
        readFull(),
        findsNothing,
        reason: 'текст помещается при $scale — отдельное чтение не нужно',
      );
      expect(tester.takeException(), isNull);

      // Тот же текст в маленькой карточке действительно не помещается.
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpWidget(
        host(
          front: longButFits,
          back: 'Ответ',
          size: const Size(360, 300),
          textScale: scale,
        ),
      );
      await tester.pumpAndSettle();
      expect(
        readFull(),
        findsOneWidget,
        reason: 'текст не помещается при $scale — ссылка обязательна',
      );
    }
  });

  testWidgets('изменение размера окна пересчитывает переполнение', (
    WidgetTester tester,
  ) async {
    setView(tester, const Size(1600, 1200));
    await tester.pumpWidget(
      host(front: longButFits, back: 'Ответ', size: const Size(1500, 1100)),
    );
    await tester.pumpAndSettle();
    expect(readFull(), findsNothing);

    await tester.pumpWidget(
      host(front: longButFits, back: 'Ответ', size: const Size(360, 300)),
    );
    await tester.pumpAndSettle();
    expect(readFull(), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
