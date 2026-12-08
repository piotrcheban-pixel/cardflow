// Общий harness для refinement AUD-18-01 (REDESIGN-22): сообщение сессии,
// геометрия карточки/дока, пустые состояния Classic/Practice/Feed.
//
// Не production-код: только widget-тесты. Relay статичен, поэтому каждый тест
// обязан начинать с `AppMessageRelay.reset()` (см. `resetSessionRelay`).
library;

import 'dart:ui' show Rect, Size;

import 'package:flutter/foundation.dart' show ValueKey;
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';

import 'package:tezo/domain/cards/card.dart';
import 'package:tezo/domain/decks/deck_summary.dart';
import 'package:tezo/ui/components/app_message_relay.dart';
import 'package:tezo/ui/review/feed_session_screen.dart';
import 'package:tezo/ui/review/practice_session_screen.dart';
import 'package:tezo/ui/review/review_session_screen.dart';

import 'decks_fakes.dart';
import 'pump_app.dart';
import 'review_fakes.dart';

/// Короткое сообщение приложения (как «Карточка создана»).
const String kShortSessionMessage = 'Карточка создана';

/// Длинное сообщение 176 символов: проверяет перенос/прокрутку и высоту.
const String kLongSessionMessage =
    'Не удалось сохранить оценку: запись в журнал повторений временно '
    'недоступна. Проверьте свободное место на устройстве и повторите '
    'попытку — карточка и прогресс сессии не потеряны, ответ можно '
    'отправить ещё раз.';

/// Режим сессии, для которого проверяется сообщение.
enum SessionMode { classic, practice, feed }

/// Маршрут конкретного режима для колоды `deck-1`.
String sessionRoute(SessionMode mode) {
  return switch (mode) {
    SessionMode.classic => '/decks/deck-1/study',
    SessionMode.practice => '/decks/deck-1/practice',
    SessionMode.feed => '/decks/deck-1/feed',
  };
}

/// Карточки с разными ответами; `dueInPast = false` — карточки ещё не наступили
/// (пустая очередь Classic при непустой колоде).
List<Card> noticeCards({int count = 4, bool dueInPast = true}) {
  final DateTime now = DateTime.now().toUtc();
  return <Card>[
    for (var index = 0; index < count; index++)
      makeCard(
        id: 'card-$index',
        deckId: 'deck-1',
        front: 'Вопрос $index: что это за структура?',
        back: 'Ответ $index',
        state: dueInPast ? CardState.newCard : CardState.review,
        due: dueInPast ? null : now.add(const Duration(days: 30)),
        createdAt: DateTime.utc(2026, 12, 5, 10, index),
      ),
  ];
}

/// Колода `deck-1` с [cards] и (необязательно) второй колодой `deck-2`.
List<DeckSummary> noticeDecks(
  List<Card> cards, {
  bool withSecondDeck = false,
  Set<String> archivedDeckIds = const <String>{},
}) {
  return <DeckSummary>[
    makeSummary(
      id: 'deck-1',
      name: 'Биология клетки',
      totalCards: cards.length,
      inProgressCards: cards.length,
      dueCards: cards.length,
      archivedAt: archivedDeckIds.contains('deck-1')
          ? DateTime.utc(2026, 12, 5)
          : null,
    ),
    if (withSecondDeck)
      makeSummary(
        id: 'deck-2',
        name: 'История',
        totalCards: cards.isEmpty ? 1 : cards.length,
        inProgressCards: cards.isEmpty ? 1 : cards.length,
        dueCards: cards.isEmpty ? 1 : cards.length,
      ),
  ];
}

/// Полный набор фейков data-слоя для сессии.
List<Override> noticeOverrides({
  required List<Card> cards,
  FakeDeckRepository? deckRepository,
  FakeReviewRepository? reviewRepository,
  FakePracticeRepository? practiceRepository,
  List<DeckSummary>? decks,
}) {
  final FakeReviewRepository reviews =
      reviewRepository ?? FakeReviewRepository();
  if (reviews.previousCard == null && cards.isNotEmpty) {
    reviews.previousCard = cards.first;
  }
  return decksOverrides(
    deckRepository:
        deckRepository ??
        FakeDeckRepository(summaries: decks ?? noticeDecks(cards)),
    cardRepository: FakeCardRepository(cards: cards),
    reviewRepository: reviews,
    practiceRepository: practiceRepository ?? FakePracticeRepository(),
  );
}

/// Задаёт логический viewport и системный масштаб текста.
void setSessionView(
  WidgetTester tester, {
  required Size size,
  required double textScale,
}) {
  final double dpr = size.width >= 1000 ? 1 : 2;
  tester.view.physicalSize = size * dpr;
  tester.view.devicePixelRatio = dpr;
  tester.platformDispatcher.textScaleFactorTestValue = textScale;
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  addTearDown(tester.view.reset);
}

/// Открывает сессию напрямую по маршруту; [message] кладётся в relay до старта.
Future<void> pumpSession(
  WidgetTester tester, {
  required SessionMode mode,
  List<Card>? cards,
  Size size = const Size(390, 844),
  double textScale = 1,
  String? message,
  List<Override>? overrides,
  bool settle = true,
}) async {
  final List<Card> deck = cards ?? noticeCards();
  setSessionView(tester, size: size, textScale: textScale);
  if (message != null) AppMessageRelay.remember(message);
  await tester.pumpWidget(
    appWithRouter(
      overrides: overrides ?? noticeOverrides(cards: deck),
      routes: decksRoutes(),
      initialLocation: sessionRoute(mode),
    ),
  );
  if (settle) {
    await tester.pumpAndSettle();
  } else {
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 700));
  }
}

/// Экран сессии, который должен быть смонтирован для [mode].
Type sessionScreenType(SessionMode mode) {
  return switch (mode) {
    SessionMode.classic => ReviewSessionScreen,
    SessionMode.practice => PracticeSessionScreen,
    SessionMode.feed => FeedSessionScreen,
  };
}

/// Прямоугольник уведомления сессии.
Rect noticeRect(WidgetTester tester) {
  return tester.getRect(find.byKey(const ValueKey<String>('session-notice')));
}

/// Ключ сообщения внутри notice.
Finder noticeMessage(String message) {
  return find.descendant(
    of: find.byKey(const ValueKey<String>('session-notice')),
    matching: find.text(message),
  );
}

/// Печатает и проверяет главный инвариант R2: уведомление в собственном слоте.
///
/// [content] — прямоугольник содержимого карточки; [interactive] — нижний док
/// (Classic/Practice) или интерактивная рейка/секция (Feed). Для Feed
/// [interactiveTop] = false: док отсутствует, поэтому проверяется только
/// отсутствие пересечения.
void expectNoticeOutside({
  required Rect notice,
  required Rect content,
  required Rect? interactive,
  required bool interactiveTop,
  required String label,
}) {
  expect(
    notice.overlaps(content),
    isFalse,
    reason:
        '$label: сообщение пересекает карточку notice=$notice content=$content',
  );
  if (interactive != null) {
    expect(
      notice.overlaps(interactive),
      isFalse,
      reason:
          '$label: сообщение пересекает интерактивную область '
          'notice=$notice interactive=$interactive',
    );
    if (interactiveTop) {
      expect(
        notice.bottom,
        lessThanOrEqualTo(interactive.top + 0.5),
        reason:
            '$label: сообщение не над доком notice=$notice '
            'interactive=$interactive',
      );
    }
  }
  expect(
    content.bottom,
    lessThanOrEqualTo(notice.top + 0.5),
    reason:
        '$label: карточка не заканчивается выше сообщения '
        'content=$content notice=$notice',
  );
}

/// Сбрасывает статический relay перед тестом и после него.
void resetSessionRelay() {
  AppMessageRelay.reset();
}
