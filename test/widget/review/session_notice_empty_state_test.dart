// REDESIGN-22 · AUD-18-01-R3 — сообщение не теряется в пустой сессии.
//
// Контракт: SessionNoticeMixin не потребляет сообщение «в никуда». Если сессия
// пустая (0 карточек), сообщение показывается в пустом состоянии Classic,
// Practice и Feed; после возврата и повторного запуска оно не воспроизводится.
//
// RED-фаза: миксин вызывает takeActive() в didChangeDependencies, но
// ReviewCompletionEmptyView не рисует notice — сообщение исчезает.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart' hide Card;

import 'package:tezo/domain/cards/card.dart';
import 'package:tezo/l10n/app_localizations.dart';
import 'package:tezo/ui/components/app_message_relay.dart';
import 'package:tezo/ui/decks/decks_screen.dart';

import '../../helpers/pump_app.dart';
import '../../helpers/session_notice_harness.dart';

Finder get _notice => find.byKey(const ValueKey<String>('session-notice'));
Finder get _emptyBack =>
    find.byKey(const ValueKey<String>('review-empty-back'));

void main() {
  setUp(resetSessionRelay);
  tearDown(resetSessionRelay);

  group('R3: пустая сессия', () {
    testWidgets('Classic (0 карточек в очереди): notice виден и закрывается', (
      WidgetTester tester,
    ) async {
      // Колода непустая, но очередь пуста: будущие due и ни одной новой.
      final List<Card> cards = noticeCards(count: 2, dueInPast: false);
      await pumpSession(
        tester,
        mode: SessionMode.classic,
        cards: cards,
        message: kShortSessionMessage,
      );

      expect(find.byType(SnackBar), findsNothing);
      expect(_emptyBack, findsOneWidget, reason: 'пустое состояние не открыто');
      expect(
        _notice,
        findsOneWidget,
        reason: 'сообщение потеряно в пустой сессии',
      );
      expect(find.text(kShortSessionMessage), findsOneWidget);

      final Rect notice = tester.getRect(_notice);
      final Rect back = tester.getRect(_emptyBack);
      debugPrint(
        'AUD-18-01-R3 classic empty: notice=$notice back=$back '
        'overlap=${notice.overlaps(back)}',
      );
      expect(notice.overlaps(back), isFalse);

      await tester.tap(
        find.byKey(const ValueKey<String>('session-notice-dismiss')),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      expect(_notice, findsNothing);
      expect(find.text(kShortSessionMessage), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('Practice (пустая колода): notice виден', (
      WidgetTester tester,
    ) async {
      await pumpSession(
        tester,
        mode: SessionMode.practice,
        cards: const <Card>[],
        message: kShortSessionMessage,
      );
      expect(find.byType(SnackBar), findsNothing);
      expect(_emptyBack, findsOneWidget);
      expect(_notice, findsOneWidget, reason: 'сообщение потеряно в Practice');
      expect(find.text(kShortSessionMessage), findsOneWidget);
      final Rect notice = tester.getRect(_notice);
      final Rect back = tester.getRect(_emptyBack);
      expect(notice.overlaps(back), isFalse);
      expect(tester.takeException(), isNull);
    });

    testWidgets('Feed (пустая колода): notice виден', (
      WidgetTester tester,
    ) async {
      await pumpSession(
        tester,
        mode: SessionMode.feed,
        cards: const <Card>[],
        message: kShortSessionMessage,
      );
      expect(find.byType(SnackBar), findsNothing);
      expect(_emptyBack, findsOneWidget);
      expect(_notice, findsOneWidget, reason: 'сообщение потеряно в Feed');
      expect(find.text(kShortSessionMessage), findsOneWidget);
      final Rect notice = tester.getRect(_notice);
      final Rect back = tester.getRect(_emptyBack);
      expect(notice.overlaps(back), isFalse);
      expect(tester.takeException(), isNull);
    });

    testWidgets('320×720@150: пустые состояния без перекрытия и overflow', (
      WidgetTester tester,
    ) async {
      const List<SessionMode> modes = <SessionMode>[
        SessionMode.classic,
        SessionMode.practice,
        SessionMode.feed,
      ];
      for (final SessionMode mode in modes) {
        final List<Card> cards = mode == SessionMode.classic
            ? noticeCards(count: 1, dueInPast: false)
            : const <Card>[];
        await pumpSession(
          tester,
          mode: mode,
          cards: cards,
          size: const Size(320, 720),
          textScale: 1.5,
          message: kShortSessionMessage,
        );
        expect(_emptyBack, findsOneWidget, reason: '$mode');
        expect(_notice, findsOneWidget, reason: '$mode');
        final Rect notice = tester.getRect(_notice);
        final Rect back = tester.getRect(_emptyBack);
        expect(notice.overlaps(back), isFalse, reason: '$mode');
        expect(tester.takeException(), isNull, reason: '$mode');
        AppMessageRelay.reset();
      }
    });

    testWidgets('Classic с карточками: сообщение доставляется как раньше', (
      WidgetTester tester,
    ) async {
      await pumpSession(
        tester,
        mode: SessionMode.classic,
        message: kShortSessionMessage,
      );
      expect(find.byKey(const ValueKey<String>('review-card')), findsOneWidget);
      expect(_notice, findsOneWidget);
      expect(find.text(kShortSessionMessage), findsOneWidget);
    });

    testWidgets('возврат из пустой сессии и повторный запуск: без повтора', (
      WidgetTester tester,
    ) async {
      final List<Card> cards = noticeCards(count: 1, dueInPast: false);
      setSessionView(tester, size: const Size(390, 844), textScale: 1);
      await tester.pumpWidget(
        appWithAppRouter(
          overrides: noticeOverrides(cards: cards, decks: noticeDecks(cards)),
          initialLocation: '/',
        ),
      );
      await tester.pumpAndSettle();
      final AppLocalizations l10n = l10nOf(tester);
      expect(find.byType(DecksScreen), findsOneWidget);

      AppMessageRelay.remember(l10n.deckArchivedMessage);
      final BuildContext context = tester.element(find.byType(DecksScreen));
      GoRouter.of(context).push('/decks/deck-1/study');
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 700));

      expect(_emptyBack, findsOneWidget);
      expect(_notice, findsOneWidget);
      final Rect first = tester.getRect(_notice);
      expect(first.height, greaterThan(0));

      // Возврат.
      await tester.tap(_emptyBack);
      await tester.pumpAndSettle();
      expect(find.byType(DecksScreen), findsOneWidget);

      // Повторный запуск: сообщение уже потреблено и показано быть не должно.
      GoRouter.of(tester.element(find.byType(DecksScreen)))
          .push('/decks/deck-1/study');
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 700));
      expect(_emptyBack, findsOneWidget);
      expect(_notice, findsNothing, reason: 'устаревшее сообщение повторено');
      expect(find.text(l10n.deckArchivedMessage), findsNothing);
    });
  });
}
