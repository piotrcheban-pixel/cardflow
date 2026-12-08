// REDESIGN-22 · AUD-18-01-R5 — получение сообщения не очищает чужие SnackBar.
//
// Контракт: adoption одного сообщения снимает только снекбар этого сообщения;
// очередь посторонних SnackBar не очищается, а при отсутствии сообщения сессия
// вообще не трогает ScaffoldMessenger. Обычные уведомления вне сессии остаются
// прежними.
//
// RED-фаза: SessionNoticeMixin безусловно вызывает clearSnackBars() и
// removeCurrentSnackBar(), поэтому посторонние сообщения (включая очередь)
// уничтожаются при любом входе в сессию.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart' hide Card;

import 'package:tezo/domain/cards/card.dart';
import 'package:tezo/ui/decks/deck_actions.dart' show showAppMessage;
import 'package:tezo/ui/decks/decks_screen.dart';

import '../../helpers/pump_app.dart';
import '../../helpers/session_notice_harness.dart';

Finder get _notice => find.byKey(const ValueKey<String>('session-notice'));

/// Показывает «посторонний» SnackBar напрямую через корневой messenger.
void _showForeignSnackBar(
  WidgetTester tester,
  String text, {
  Duration duration = const Duration(seconds: 30),
}) {
  final ScaffoldMessengerState messenger = tester.state<ScaffoldMessengerState>(
    find.byType(ScaffoldMessenger),
  );
  messenger.showSnackBar(SnackBar(content: Text(text), duration: duration));
}

Future<List<Card>> _pumpDeckApp(WidgetTester tester) async {
  final List<Card> cards = noticeCards(count: 2);
  setSessionView(tester, size: const Size(390, 844), textScale: 1);
  await tester.pumpWidget(
    appWithAppRouter(
      overrides: noticeOverrides(cards: cards),
      initialLocation: '/',
    ),
  );
  await tester.pumpAndSettle();
  expect(find.byType(DecksScreen), findsOneWidget);
  return cards;
}

Future<void> _pushClassic(WidgetTester tester) async {
  GoRouter.of(tester.element(find.byType(DecksScreen)))
      .push('/decks/deck-1/study');
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 700));
  await tester.pump(const Duration(milliseconds: 400));
}

void main() {
  setUp(resetSessionRelay);
  tearDown(resetSessionRelay);

  group('R5: изоляция SnackBar', () {
    testWidgets('без сообщения relay вход в сессию не трогает чужой SnackBar', (
      WidgetTester tester,
    ) async {
      await _pumpDeckApp(tester);
      _showForeignSnackBar(tester, 'Постороннее уведомление');
      await tester.pump();
      expect(find.text('Постороннее уведомление'), findsOneWidget);

      await _pushClassic(tester);

      expect(
        find.byType(SnackBar),
        findsOneWidget,
        reason: 'вход в сессию уничтожил посторонний SnackBar',
      );
      expect(find.text('Постороннее уведомление'), findsOneWidget);
      expect(_notice, findsNothing);
    });

    testWidgets('очередь двух чужих SnackBar не очищается', (
      WidgetTester tester,
    ) async {
      await _pumpDeckApp(tester);
      _showForeignSnackBar(
        tester,
        'Первый чужой',
        duration: const Duration(seconds: 2),
      );
      await tester.pump();
      _showForeignSnackBar(tester, 'Второй чужой');
      await tester.pump();
      expect(find.text('Первый чужой'), findsOneWidget);

      await _pushClassic(tester);

      expect(find.text('Первый чужой'), findsOneWidget);
      await tester.pump(const Duration(seconds: 2));
      await tester.pump(const Duration(milliseconds: 400));
      expect(
        find.text('Второй чужой'),
        findsOneWidget,
        reason: 'очередь SnackBar очищена при входе в сессию',
      );
    });

    testWidgets(
      'adoption снимает только сообщение relay, очередь сохраняется',
      (WidgetTester tester) async {
        await _pumpDeckApp(tester);
        final BuildContext deckContext = tester.element(
          find.byType(DecksScreen),
        );
        showAppMessage(deckContext, 'Карточка создана');
        await tester.pump();
        expect(find.text('Карточка создана'), findsOneWidget);
        _showForeignSnackBar(tester, 'Чужое в очереди');
        await tester.pump();

        await _pushClassic(tester);

        expect(_notice, findsOneWidget);
        expect(find.text('Карточка создана'), findsOneWidget);
        // Сообщение relay снято снекбаром; чужое после этого должно показаться.
        await tester.pump(const Duration(milliseconds: 600));
        expect(
          find.byType(SnackBar),
          findsOneWidget,
          reason: 'чужой SnackBar уничтожен вместе с adoption',
        );
        expect(find.text('Чужое в очереди'), findsOneWidget);
      },
    );

    testWidgets('сообщение с undo не стирает чужое уведомление', (
      WidgetTester tester,
    ) async {
      await _pumpDeckApp(tester);
      await tester.scrollUntilVisible(
        find.byKey(const ValueKey<String>('deck-card-deck-1')),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      await tester.drag(
        find.byKey(const ValueKey<String>('deck-card-deck-1')),
        const Offset(-600, 0),
      );
      await tester.pumpAndSettle();
      expect(find.text('Колода в архиве'), findsOneWidget);
      _showForeignSnackBar(tester, 'Чужое уведомление');
      await tester.pump();

      await _pushClassic(tester);
      expect(_notice, findsOneWidget);
      expect(find.text('Колода в архиве'), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 600));
      expect(find.text('Чужое уведомление'), findsOneWidget);
    });
  });
}
