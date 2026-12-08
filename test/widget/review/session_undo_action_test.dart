// REDESIGN-22 · AUD-18-01-R1 — действие «Отменить» архивацию в SessionNotice.
//
// Контракт: сообщение «Колода в архиве» переносится из снекбара в in-flow
// SessionNotice вместе с типизированным действием. Кнопка «Отменить» вызывает
// ту же операцию восстановления (`DeckRepository.unarchiveDeck`), что и
// снекбар до REDESIGN-21; действие живёт 8 секунд, одноразовое, не переезжает
// в следующую сессию и не требует BuildContext предыдущего экрана.
//
// RED-фаза: REDESIGN-21 переносит только текст, действия в notice нет;
// восстановление доступно лишь в «Архиве».
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart' hide Card;

import 'package:tezo/domain/cards/card.dart';
import 'package:tezo/domain/decks/deck_summary.dart';
import 'package:tezo/l10n/app_localizations.dart';
import 'package:tezo/ui/components/app_message_relay.dart';
import 'package:tezo/ui/decks/decks_screen.dart';

import '../../helpers/decks_fakes.dart';
import '../../helpers/pump_app.dart';
import '../../helpers/review_fakes.dart';
import '../../helpers/session_notice_harness.dart';

Finder get _noticeAction =>
    find.byKey(const ValueKey<String>('session-notice-action'));

List<Card> _deckCards(String deckId, {int count = 2}) {
  return <Card>[
    for (var index = 0; index < count; index++)
      makeCard(
        id: '$deckId-card-$index',
        deckId: deckId,
        front: 'Вопрос $deckId $index',
        back: 'Ответ $deckId $index',
        createdAt: DateTime.utc(2026, 12, 5, 10, index),
      ),
  ];
}

typedef _Harness = ({
  FakeDeckRepository decks,
  FakeReviewRepository reviews,
  List<Card> cards,
});

Future<_Harness> _pumpDecks(
  WidgetTester tester, {
  Size size = const Size(390, 844),
  double textScale = 1,
}) async {
  final List<Card> cards = <Card>[
    ..._deckCards('deck-1', count: 1),
    ..._deckCards('deck-2', count: 2),
  ];
  final FakeDeckRepository decks = FakeDeckRepository(
    summaries: <DeckSummary>[
      makeSummary(
        id: 'deck-1',
        name: 'Биология клетки',
        totalCards: 1,
        inProgressCards: 1,
        dueCards: 1,
      ),
      makeSummary(
        id: 'deck-2',
        name: 'История',
        totalCards: 2,
        inProgressCards: 2,
        dueCards: 2,
      ),
    ],
  );
  final FakeReviewRepository reviews = FakeReviewRepository()
    ..previousCard = cards.last;
  setSessionView(tester, size: size, textScale: textScale);
  await tester.pumpWidget(
    appWithAppRouter(
      overrides: decksOverrides(
        deckRepository: decks,
        cardRepository: FakeCardRepository(cards: cards),
        reviewRepository: reviews,
        practiceRepository: FakePracticeRepository(),
      ),
      initialLocation: '/',
    ),
  );
  await tester.pumpAndSettle();
  return (decks: decks, reviews: reviews, cards: cards);
}

/// Архивирует `deck-1` свайпом — ровно пользовательский путь, который до
/// REDESIGN-21 показывал снекбар с работающим «Отменить».
Future<void> _archiveFirstDeck(WidgetTester tester) async {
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
}

/// Переходит в сессию другой колоды тем же маршрутом, что и приложение.
Future<void> _pushSession(WidgetTester tester, String location) async {
  GoRouter.of(tester.element(find.byType(DecksScreen))).push(location);
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 700));
  // Adoption происходит во время перехода маршрута; post-frame скрытие
  // снекбара и его обратная анимация завершаются следующими кадрами.
  await tester.pump(const Duration(milliseconds: 400));
}

void main() {
  setUp(resetSessionRelay);
  tearDown(resetSessionRelay);

  group('R1: undo архивации из SessionNotice', () {
    testWidgets('«Отменить» видна и восстанавливает колоду через репозиторий', (
      WidgetTester tester,
    ) async {
      final _Harness harness = await _pumpDecks(tester);
      final AppLocalizations l10n = l10nOf(tester);
      await _archiveFirstDeck(tester);
      expect(harness.decks.archivedIds, <String>['deck-1']);
      expect(find.text(l10n.deckArchivedMessage), findsOneWidget);
      expect(find.text(l10n.undo), findsOneWidget);

      await _pushSession(tester, '/decks/deck-2/study');

      expect(find.byType(SnackBar), findsNothing);
      expect(
        find.byKey(const ValueKey<String>('session-notice')),
        findsOneWidget,
      );
      expect(find.text(l10n.deckArchivedMessage), findsOneWidget);
      expect(_noticeAction, findsOneWidget, reason: 'действие потеряно');
      expect(
        find.descendant(of: _noticeAction, matching: find.text(l10n.undo)),
        findsOneWidget,
      );

      await tester.tap(_noticeAction);
      await tester.pumpAndSettle();

      expect(harness.decks.unarchivedIds, <String>[
        'deck-1',
      ], reason: 'нажатие не вызвало DeckRepository.unarchiveDeck');
      expect(find.text(l10n.archiveRestoredMessage), findsOneWidget);
      // Действие одноразовое: после успеха notice уже без кнопки.
      expect(_noticeAction, findsNothing);
      expect(find.text(l10n.deckArchivedMessage), findsNothing);
    });

    testWidgets('действие живёт 8 секунд: на 5-й секунде ещё доступно', (
      WidgetTester tester,
    ) async {
      final _Harness harness = await _pumpDecks(tester);
      final AppLocalizations l10n = l10nOf(tester);
      await _archiveFirstDeck(tester);
      await _pushSession(tester, '/decks/deck-2/study');
      expect(_noticeAction, findsOneWidget);

      await tester.pump(const Duration(seconds: 5));
      await tester.pump(const Duration(milliseconds: 100));

      expect(
        find.byKey(const ValueKey<String>('session-notice')),
        findsOneWidget,
        reason: 'сообщение архивации скрылось раньше 8 секунд',
      );
      expect(_noticeAction, findsOneWidget);
      await tester.tap(_noticeAction);
      await tester.pumpAndSettle();
      expect(harness.decks.unarchivedIds, <String>['deck-1']);
      expect(find.text(l10n.archiveRestoredMessage), findsOneWidget);
    });

    testWidgets('после истечения срока действие недоступно', (
      WidgetTester tester,
    ) async {
      await _pumpDecks(tester);
      await _archiveFirstDeck(tester);
      await _pushSession(tester, '/decks/deck-2/study');
      expect(_noticeAction, findsOneWidget);

      await tester.pump(const Duration(seconds: 8));
      await tester.pump(const Duration(milliseconds: 200));

      expect(
        find.byKey(const ValueKey<String>('session-notice')),
        findsNothing,
      );
      expect(_noticeAction, findsNothing);
    });

    testWidgets('крестик закрывает сообщение вместе с действием', (
      WidgetTester tester,
    ) async {
      final _Harness harness = await _pumpDecks(tester);
      await _archiveFirstDeck(tester);
      await _pushSession(tester, '/decks/deck-2/study');
      expect(_noticeAction, findsOneWidget);

      await tester.tap(
        find.byKey(const ValueKey<String>('session-notice-dismiss')),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      expect(
        find.byKey(const ValueKey<String>('session-notice')),
        findsNothing,
      );
      expect(_noticeAction, findsNothing);
      expect(harness.decks.unarchivedIds, isEmpty);
    });

    testWidgets('устаревшее действие не появляется в следующей сессии', (
      WidgetTester tester,
    ) async {
      final _Harness harness = await _pumpDecks(tester);
      final AppLocalizations l10n = l10nOf(tester);
      await _archiveFirstDeck(tester);
      await _pushSession(tester, '/decks/deck-2/study');
      await tester.tap(_noticeAction);
      await tester.pumpAndSettle();
      expect(harness.decks.unarchivedIds, <String>['deck-1']);

      // Выходим из сессии и открываем другую колоду (архивную — напрямую,
      // как это делает тест маршрута).
      await tester.tap(find.byKey(const ValueKey<String>('review-close')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.tap(
        find.byKey(const ValueKey<String>('review-exit-confirm')),
      );
      await tester.pumpAndSettle();
      await _pushSession(tester, '/decks/deck-1/study');

      expect(find.text(l10n.deckArchivedMessage), findsNothing);
      expect(_noticeAction, findsNothing);
      expect(harness.decks.unarchivedIds, <String>['deck-1']);
    });

    testWidgets('320×720@150: действие не ломает карточку и док', (
      WidgetTester tester,
    ) async {
      const List<({String mode, String route})> modes =
          <({String mode, String route})>[
            (mode: 'classic', route: '/decks/deck-2/study'),
            (mode: 'practice', route: '/decks/deck-2/practice'),
            (mode: 'feed', route: '/decks/deck-2/feed'),
          ];
      for (final ({String mode, String route}) entry in modes) {
        await _pumpDecks(tester, size: const Size(320, 720), textScale: 1.5);
        await _archiveFirstDeck(tester);
        await _pushSession(tester, entry.route);

        expect(
          _noticeAction,
          findsOneWidget,
          reason: '${entry.mode}: действие не поместилось',
        );
        final Rect notice = tester.getRect(
          find.byKey(const ValueKey<String>('session-notice')),
        );
        final Rect card = tester.getRect(
          find.byKey(
            ValueKey<String>(
              entry.mode == 'feed' ? 'feed-card' : 'review-card',
            ),
          ),
        );
        expect(
          notice.overlaps(card),
          isFalse,
          reason: '${entry.mode}: notice пересекает карточку',
        );
        expect(tester.takeException(), isNull, reason: entry.mode);
        AppMessageRelay.reset();
      }
    });

    testWidgets('Study-режимы 320×720@150: действие помещается без overflow', (
      WidgetTester tester,
    ) async {
      const List<String> routes = <String>[
        '/decks/deck-1/typing',
        '/decks/deck-1/test',
        '/decks/deck-1/true-false',
        '/decks/deck-1/match',
      ];
      final List<Card> cards = _deckCards('deck-1', count: 6);
      for (final String route in routes) {
        setSessionView(tester, size: const Size(320, 720), textScale: 1.5);
        AppMessageRelay.remember(
          'Колода в архиве',
          duration: const Duration(seconds: 8),
          action: const UndoDeckArchiveAction('deck-1'),
        );
        await tester.pumpWidget(
          appWithRouter(
            overrides: decksOverrides(
              deckRepository: FakeDeckRepository(
                summaries: <DeckSummary>[
                  makeSummary(
                    id: 'deck-1',
                    name: 'Биология клетки',
                    totalCards: cards.length,
                    dueCards: cards.length,
                  ),
                ],
              ),
              cardRepository: FakeCardRepository(cards: cards),
              reviewRepository: FakeReviewRepository()
                ..previousCard = cards.first,
              practiceRepository: FakePracticeRepository(),
            ),
            routes: decksRoutes(),
            initialLocation: route,
          ),
        );
        await tester.pumpAndSettle();
        expect(_noticeAction, findsOneWidget, reason: route);
        expect(tester.takeException(), isNull, reason: route);
        AppMessageRelay.reset();
      }
    });

    testWidgets('сообщение вне сессии по-прежнему показывает снекбар', (
      WidgetTester tester,
    ) async {
      await _pumpDecks(tester);
      final AppLocalizations l10n = l10nOf(tester);
      await _archiveFirstDeck(tester);
      expect(find.byType(SnackBar), findsOneWidget);
      expect(find.text(l10n.deckArchivedMessage), findsOneWidget);
      expect(find.text(l10n.undo), findsOneWidget);
      expect(
        find.byKey(const ValueKey<String>('session-notice')),
        findsNothing,
      );
    });
  });
}
