import 'dart:typed_data';

import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' hide Card;

import 'package:tezo/domain/cards/card.dart';
import 'package:tezo/domain/cards/media_metadata.dart';
import 'package:tezo/l10n/app_localizations.dart';
import 'package:tezo/ui/review/feed_card_view.dart';

import '../../helpers/decks_fakes.dart';
import '../../helpers/pump_app.dart';

/// GH-01 (P0): лист «Читать целиком» обязан показывать **ту сторону**,
/// с которой его открыли. Прежний лист всегда рисовал ответ под вопросом —
/// кнопка на вопросе раскрывала ответ (спойлер основной ценности ленты).
///
/// Ключевой контракт:
/// 1. Со стороны вопроса в листе нет текста ответа.
/// 2. Со стороны ответа в листе нет повторного вопроса.
/// 3. Cloze-пропуски на вопросе закрыты; на ответе — раскрыты.
/// 4. Явное переключение стороны в листе — единственный способ показать
///    другую сторону.
void main() {
  const String secretAnswer = 'СЕКРЕТНЫЙ-ОТВЕТ-ДВИЖЕНИЕ-ЗАРЯДА';
  final String longQuestion = List<String>.filled(
    40,
    'Очень длинный вопрос про электрический ток и его природу',
  ).join(' ');
  final String longAnswer = List<String>.filled(
    40,
    'СЕКРЕТНЫЙ-ОТВЕТ-ДВИЖЕНИЕ-ЗАРЯДА направленное движение частиц',
  ).join(' ');

  Widget host({
    required Card card,
    required bool revealed,
    Size size = const Size(360, 800),
    Map<String, Uint8List> media = const <String, Uint8List>{},
  }) {
    return appWithHome(
      overrides: const <Override>[],
      home: Scaffold(
        body: Center(
          child: SizedBox(
            width: size.width,
            height: size.height,
            child: FeedCardView(
              front: card.front,
              back: card.back,
              card: card,
              mediaBytes: media,
              mediaMetadata: const <String, MediaMetadata>{},
              revealed: revealed,
              onTap: () {},
            ),
          ),
        ),
      ),
    );
  }

  Future<void> openReader(WidgetTester tester, String sideKey) async {
    final Finder button = find.byKey(ValueKey<String>(sideKey));
    expect(button, findsOneWidget, reason: 'кнопка «Читать целиком» ожидается');
    await tester.tap(button);
    await tester.pumpAndSettle();
  }

  Finder readerBody() =>
      find.byKey(const ValueKey<String>('feed-reader-content'));

  testWidgets('«Читать целиком» — цель нажатия ≥ 44 px', (
    WidgetTester tester,
  ) async {
    final Card card = makeCard(
      id: 'card-1',
      deckId: 'deck-1',
      front: longQuestion,
      back: longAnswer,
    );
    await tester.pumpWidget(host(card: card, revealed: false));
    await tester.pumpAndSettle();
    final Size size = tester.getSize(
      find.byKey(const ValueKey<String>('feed-read-full-question')),
    );
    expect(size.height, greaterThanOrEqualTo(44));
    expect(tester.takeException(), isNull);
  });
  testWidgets('вопрос: лист не содержит ответа', (WidgetTester tester) async {
    final Card card = makeCard(
      id: 'card-1',
      deckId: 'deck-1',
      front: longQuestion,
      back: longAnswer,
    );
    await tester.pumpWidget(host(card: card, revealed: false));
    await tester.pumpAndSettle();

    await openReader(tester, 'feed-read-full-question');

    expect(readerBody(), findsOneWidget);
    expect(
      find.descendant(
        of: readerBody(),
        matching: find.textContaining(secretAnswer),
      ),
      findsNothing,
      reason: 'лист вопроса не должен раскрывать ответ',
    );
    expect(
      find.descendant(
        of: readerBody(),
        matching: find.textContaining('Очень длинный вопрос'),
      ),
      findsWidgets,
    );
  });

  testWidgets('ответ: лист не повторяет вопрос', (WidgetTester tester) async {
    final Card card = makeCard(
      id: 'card-1',
      deckId: 'deck-1',
      front: longQuestion,
      back: longAnswer,
    );
    await tester.pumpWidget(host(card: card, revealed: true));
    await tester.pumpAndSettle();

    await openReader(tester, 'feed-read-full-answer');

    expect(readerBody(), findsOneWidget);
    expect(
      find.descendant(
        of: readerBody(),
        matching: find.textContaining(secretAnswer),
      ),
      findsWidgets,
    );
    expect(
      find.descendant(
        of: readerBody(),
        matching: find.textContaining('Очень длинный вопрос'),
      ),
      findsNothing,
      reason: 'лист ответа показывает только ответ',
    );
  });

  testWidgets('явное переключение стороны в листе', (
    WidgetTester tester,
  ) async {
    final Card card = makeCard(
      id: 'card-1',
      deckId: 'deck-1',
      front: longQuestion,
      back: longAnswer,
    );
    await tester.pumpWidget(host(card: card, revealed: false));
    await tester.pumpAndSettle();
    await openReader(tester, 'feed-read-full-question');

    expect(
      find.descendant(
        of: readerBody(),
        matching: find.textContaining(secretAnswer),
      ),
      findsNothing,
    );

    final Finder toggle = find.byKey(
      const ValueKey<String>('feed-reader-toggle'),
    );
    expect(toggle, findsOneWidget, reason: 'переключение стороны доступно');
    await tester.tap(toggle);
    await tester.pumpAndSettle();

    expect(
      find.descendant(
        of: readerBody(),
        matching: find.textContaining(secretAnswer),
      ),
      findsWidgets,
      reason: 'после явного переключения виден ответ',
    );
    expect(
      find.descendant(
        of: readerBody(),
        matching: find.textContaining('Очень длинный вопрос'),
      ),
      findsNothing,
    );
  });

  testWidgets('cloze: пропуски вопроса закрыты, ответ не раскрыт', (
    WidgetTester tester,
  ) async {
    final Card card = makeCard(
      id: 'cloze',
      deckId: 'deck-1',
      front:
          'А {{c1::Б}} и {{c2::В}} ${List<String>.filled(30, 'длинно').join(' ')}',
      back: 'Пояснение к cloze',
      cardType: CardType.cloze,
    );
    await tester.pumpWidget(host(card: card, revealed: false));
    await tester.pumpAndSettle();
    await openReader(tester, 'feed-read-full-question');

    expect(
      find.descendant(
        of: readerBody(),
        matching: find.byKey(const ValueKey<String>('cloze-gap-1')),
      ),
      findsOneWidget,
      reason: 'на вопросе пропуск показан точкой, а не ответом',
    );
    expect(
      find.descendant(
        of: readerBody(),
        matching: find.byKey(const ValueKey<String>('cloze-answer-1')),
      ),
      findsNothing,
      reason: 'лист вопроса не раскрывает cloze-ответ',
    );
  });

  testWidgets('заголовок листа не меняется (совместимость ключей)', (
    WidgetTester tester,
  ) async {
    final Card card = makeCard(
      id: 'card-1',
      deckId: 'deck-1',
      front: longQuestion,
      back: longAnswer,
    );
    await tester.pumpWidget(host(card: card, revealed: false));
    await tester.pumpAndSettle();
    await openReader(tester, 'feed-read-full-question');
    final AppLocalizations l10n = l10nOf(tester);
    expect(find.text(l10n.feedFullTextTitle), findsOneWidget);
  });
}
