// REDESIGN-21 · Wave 1.2 · AUD-18-01 — сообщение приложения не перекрывает док.
//
// Контракт: активное сообщение приложения, показанное снекбаром на предыдущем
// экране, при входе в учебную сессию переносится в in-flow `SessionNotice`
// над нижним доком. Снекбар исчезает, кнопки дока остаются кликабельными,
// длинный текст не усекается, устаревшее сообщение не показывается в
// следующей сессии.
//
// RED-фаза (до исправления): в Classic снекбар висит поверх «Показать ответ»,
// notice отсутствует; в Study-режимах снекбар тоже остаётся поверх дока.
library;

import 'package:flutter/semantics.dart' show SemanticsNode;
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' hide Card;

import 'package:tezo/domain/cards/card.dart';
import 'package:tezo/domain/decks/deck_summary.dart';
import 'package:tezo/l10n/app_localizations.dart';
import 'package:tezo/ui/components/app_message_relay.dart';
import 'package:tezo/ui/decks/deck_actions.dart';
import 'package:tezo/ui/decks/deck_screen.dart';
import 'package:tezo/ui/review/practice_session_screen.dart';
import 'package:tezo/ui/review/review_session_screen.dart';
import 'package:tezo/ui/study/match_screen.dart';
import 'package:tezo/ui/study/multiple_choice_screen.dart';
import 'package:tezo/ui/study/true_false_screen.dart';
import 'package:tezo/ui/study/typing_screen.dart';

import '../../helpers/decks_fakes.dart';
import '../../helpers/pump_app.dart';
import '../../helpers/review_fakes.dart';

const String _pending = 'Карточка создана';

/// Длинное сообщение 176 символов: проверяет отсутствие ellipsis и перенос.
const String _longMessage =
    'Не удалось сохранить оценку: запись в журнал повторений временно '
    'недоступна. Проверьте свободное место на устройстве и повторите '
    'попытку — карточка и прогресс сессии не потеряны, ответ можно '
    'отправить ещё раз.';

const List<String> _answers = <String>[
  'Митохондрия',
  'Рибосома',
  'Хлоропласт',
  'Лизосома',
  'Гольджи',
  'Ядро',
  'Вакуоль',
  'Пластида',
];

List<Card> _cards({int count = 8}) {
  return <Card>[
    for (var index = 0; index < count; index++)
      makeCard(
        id: 'card-$index',
        deckId: 'deck-1',
        front: 'Вопрос $index?',
        back: _answers[index % _answers.length],
        createdAt: DateTime.utc(2026, 12, 5),
      ),
  ];
}

List<Override> _overrides(
  List<Card> cards,
  FakeReviewRepository reviews,
  FakePracticeRepository practice,
) {
  return decksOverrides(
    deckRepository: FakeDeckRepository(
      summaries: <DeckSummary>[
        makeSummary(
          id: 'deck-1',
          name: 'Биология клетки',
          totalCards: cards.length,
          inProgressCards: cards.length,
          dueCards: cards.length,
        ),
      ],
    ),
    cardRepository: FakeCardRepository(cards: cards),
    reviewRepository: reviews,
    practiceRepository: practice,
  );
}

void _setView(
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

Future<FakeReviewRepository> _pumpDeck(
  WidgetTester tester, {
  List<Card>? cards,
  Size size = const Size(390, 844),
  double textScale = 1,
  bool recordError = false,
  bool undoError = false,
}) async {
  final List<Card> deck = cards ?? _cards();
  final FakeReviewRepository reviews = FakeReviewRepository()
    ..previousCard = deck.first;
  if (recordError) reviews.recordError = StateError('record boom');
  if (undoError) reviews.undoError = StateError('undo boom');
  _setView(tester, size: size, textScale: textScale);
  await tester.pumpWidget(
    appWithAppRouter(
      overrides: _overrides(deck, reviews, FakePracticeRepository()),
      initialLocation: '/decks/deck-1',
    ),
  );
  await tester.pumpAndSettle();
  return reviews;
}

/// Показывает сообщение ровно так, как это делает приложение.
void _showMessage(WidgetTester tester, [String message = _pending]) {
  final BuildContext context = tester.element(find.byType(DeckScreen));
  showAppMessage(context, message);
}

Future<void> _openMode(WidgetTester tester, String modeKey) async {
  await tester.tap(find.byKey(const ValueKey<String>('deck-start-session')));
  await tester.pumpAndSettle();
  final Finder tile = find.byKey(ValueKey<String>(modeKey));
  await tester.ensureVisible(tile);
  await tester.pumpAndSettle();
  await tester.tap(tile);
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 700));
  // REDESIGN-22: снекбар снимается после кадра adoption (нельзя менять
  // состояние ScaffoldMessenger во время build); даём обратной анимации
  // завершиться, чтобы «снекбара нет» проверялось на устойчивом кадре.
  await tester.pump(const Duration(milliseconds: 300));
}

/// Прячет снекбар, но оставляет сообщение в relay (сценарий длинного текста:
/// снекбар на 320×150 сам закрывает кнопку «Начать сессию»).
Future<void> _hideSnackbarKeepingRelay(WidgetTester tester) async {
  final ScaffoldMessengerState messenger = tester.state<ScaffoldMessengerState>(
    find.byType(ScaffoldMessenger),
  );
  messenger.hideCurrentSnackBar();
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
  expect(find.byType(SnackBar), findsNothing);
}

Finder _notice() => find.byKey(const ValueKey<String>('session-notice'));
Finder _reveal() => find.byKey(const ValueKey<String>('review-reveal'));
Finder _dock() => find.byKey(const ValueKey<String>('study-action-dock'));

String _rect(Rect value) =>
    '(${value.left.toStringAsFixed(1)},${value.top.toStringAsFixed(1)},'
    '${value.right.toStringAsFixed(1)},${value.bottom.toStringAsFixed(1)})';

/// Печатает геометрию кадра (RED: снекбар; GREEN: notice) и проверяет
/// главный инвариант — сообщение не пересекает нижний док.
void _expectNoticeAbove(WidgetTester tester, Rect dock) {
  final Finder notice = _notice();
  expect(notice, findsOneWidget, reason: 'сообщение сессии не показано');
  final Rect noticeRect = tester.getRect(notice);
  debugPrint(
    'AUD-18-01 geometry: notice=${_rect(noticeRect)} dock=${_rect(dock)} '
    'overlap=${noticeRect.overlaps(dock)}',
  );
  expect(
    noticeRect.overlaps(dock),
    isFalse,
    reason:
        'сообщение перекрывает интерактивную часть дока: '
        'notice=${_rect(noticeRect)} dock=${_rect(dock)}',
  );
  expect(
    noticeRect.bottom,
    lessThanOrEqualTo(dock.top + 0.5),
    reason:
        'сообщение не находится над доком: notice=${_rect(noticeRect)} '
        'dock=${_rect(dock)}',
  );
}

List<String> _drainExceptions(WidgetTester tester) {
  final List<String> messages = <String>[];
  Object? error = tester.takeException();
  while (error != null) {
    messages.add(error.toString().split('\n').first.trim());
    error = tester.takeException();
  }
  return messages;
}

void main() {
  // Relay статичен (одно активное сообщение приложения), поэтому каждый тест
  // стартует с пустого состояния — как новый запуск приложения.
  setUp(AppMessageRelay.reset);
  tearDown(AppMessageRelay.reset);

  group('Classic: сообщение из предыдущего экрана', () {
    testWidgets('390×844: снекбара нет, notice над доком, ответ раскрывается', (
      WidgetTester tester,
    ) async {
      await _pumpDeck(tester);
      _showMessage(tester);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(
        find.byType(SnackBar),
        findsOneWidget,
        reason: 'подготовка: снекбар должен быть виден до перехода',
      );

      await _openMode(tester, 'review-mode-classic');

      final Rect revealRect = tester.getRect(_reveal());
      final bool snackbarVisible = find.byType(SnackBar).evaluate().isNotEmpty;
      final Rect? snackRect = snackbarVisible
          ? tester.getRect(find.byType(SnackBar).first)
          : null;
      debugPrint(
        'AUD-18-01 RED/GREEN: snackbar=$snackbarVisible '
        'snackRect=${snackRect == null ? '-' : _rect(snackRect)} '
        'reveal=${_rect(revealRect)} '
        'overlap=${snackRect != null && snackRect.overlaps(revealRect)}',
      );
      expect(find.byType(SnackBar), findsNothing, reason: 'снекбар над доком');
      expect(_notice(), findsOneWidget);
      expect(find.text(_pending), findsOneWidget);
      _expectNoticeAbove(tester, revealRect);

      // Главное действие должно нажиматься при видимом сообщении.
      await tester.tap(_reveal());
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(
        find.byKey(const ValueKey<String>('review-rating-panel')),
        findsOneWidget,
        reason: 'тап по «Показать ответ» не дошёл при видимом сообщении',
      );
      expect(find.byType(SnackBar), findsNothing);
    });

    testWidgets('матрица viewport: сообщение над доком, снекбара нет', (
      WidgetTester tester,
    ) async {
      const List<({Size size, double scale})> views =
          <({Size size, double scale})>[
            (size: Size(390, 844), scale: 1),
            (size: Size(320, 720), scale: 1.5),
            (size: Size(360, 800), scale: 1.3),
            (size: Size(430, 932), scale: 1.5),
            (size: Size(800, 600), scale: 1),
            (size: Size(1280, 800), scale: 1),
          ];
      for (final ({Size size, double scale}) view in views) {
        await _pumpDeck(tester, size: view.size, textScale: view.scale);
        _showMessage(tester);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));
        // На 320×150 снекбар закрывает саму кнопку «Начать сессию»; прячем
        // его, не теряя сообщение из relay (оно должно доехать до сессии).
        await _hideSnackbarKeepingRelay(tester);
        await _openMode(tester, 'review-mode-classic');
        final String label =
            '${view.size.width.toInt()}×${view.size.height.toInt()}'
            '@${(view.scale * 100).round()}%';
        expect(
          find.byType(SnackBar),
          findsNothing,
          reason: 'снекбар виден на $label',
        );
        expect(
          _notice(),
          findsOneWidget,
          reason: 'notice отсутствует на $label',
        );
        _expectNoticeAbove(tester, tester.getRect(_reveal()));
        expect(_drainExceptions(tester), isEmpty, reason: 'overflow на $label');

        // Сессию закрываем, чтобы следующий viewport стартовал с чистого листа.
        await tester.tap(find.byKey(const ValueKey<String>('review-close')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        await tester.tap(
          find.byKey(const ValueKey<String>('review-exit-confirm')),
        );
        await tester.pumpAndSettle();
        expect(find.byType(DeckScreen), findsOneWidget);
      }
    });

    testWidgets('320×720@150: длинный текст не усечён и не перекрывает CTA', (
      WidgetTester tester,
    ) async {
      await _pumpDeck(tester, size: const Size(320, 720), textScale: 1.5);
      _showMessage(tester, _longMessage);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      // На 320×150 длинный снекбар сам закрывает кнопку «Начать сессию»:
      // прячем его, сообщение остаётся в relay и обязано доехать до сессии.
      await _hideSnackbarKeepingRelay(tester);
      await _openMode(tester, 'review-mode-classic');

      expect(find.byType(SnackBar), findsNothing);
      expect(_notice(), findsOneWidget);
      final Finder text = find.descendant(
        of: _notice(),
        matching: find.text(_longMessage),
      );
      expect(text, findsOneWidget, reason: 'длинный текст усечён');
      final Text widget = tester.widget<Text>(text);
      expect(widget.maxLines, isNull, reason: 'текст ограничен по строкам');
      expect(widget.overflow, isNull, reason: 'текст обрезается ellipsis');
      // Ограничение высоты не должно выталкивать начало сообщения за экран.
      expect(tester.getRect(_notice()).top, greaterThanOrEqualTo(0));
      // Полный текст доступен прокруткой внутри notice (не ellipsis).
      final ScrollableState scroll = tester.state<ScrollableState>(
        find.descendant(of: _notice(), matching: find.byType(Scrollable)),
      );
      expect(scroll.position.maxScrollExtent, greaterThan(0));
      _expectNoticeAbove(tester, tester.getRect(_reveal()));
      expect(_drainExceptions(tester), isEmpty);
    });

    testWidgets('два сообщения подряд: показывается последнее', (
      WidgetTester tester,
    ) async {
      await _pumpDeck(tester);
      _showMessage(tester, 'Первое сообщение');
      await tester.pump();
      _showMessage(tester, 'Второе сообщение');
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await _openMode(tester, 'review-mode-classic');

      expect(find.byType(SnackBar), findsNothing);
      expect(find.text('Второе сообщение'), findsOneWidget);
      expect(find.text('Первое сообщение'), findsNothing);
      expect(_notice(), findsOneWidget);
      _expectNoticeAbove(tester, tester.getRect(_reveal()));
    });

    testWidgets('повторная сессия не показывает устаревшее сообщение', (
      WidgetTester tester,
    ) async {
      await _pumpDeck(tester);
      _showMessage(tester);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await _openMode(tester, 'review-mode-classic');
      expect(_notice(), findsOneWidget);

      // Закрываем сессию без ответов — сообщение уже потреблено.
      await tester.tap(find.byKey(const ValueKey<String>('review-close')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.tap(
        find.byKey(const ValueKey<String>('review-exit-confirm')),
      );
      await tester.pumpAndSettle();
      expect(find.byType(DeckScreen), findsOneWidget);

      await _openMode(tester, 'review-mode-classic');
      expect(find.byType(SnackBar), findsNothing);
      expect(_notice(), findsNothing, reason: 'показано устаревшее сообщение');
      expect(find.text(_pending), findsNothing);
    });

    testWidgets('desktop 1280×800: сообщение ограничено колонкой карточки', (
      WidgetTester tester,
    ) async {
      await _pumpDeck(tester, size: const Size(1280, 800));
      _showMessage(tester);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await _openMode(tester, 'review-mode-classic');

      expect(find.byType(SnackBar), findsNothing);
      final Rect noticeRect = tester.getRect(_notice());
      final Rect cardRect = tester.getRect(
        find.byKey(const ValueKey<String>('review-card')),
      );
      debugPrint(
        'AUD-18-01 desktop: notice=${_rect(noticeRect)} card=${_rect(cardRect)}',
      );
      expect(
        noticeRect.width,
        lessThanOrEqualTo(cardRect.width + 0.5),
        reason: 'сообщение растянуто шире колонки карточки',
      );
      _expectNoticeAbove(tester, tester.getRect(_reveal()));
    });

    testWidgets('resize 390×844 → 320×720@150: сообщение остаётся над доком', (
      WidgetTester tester,
    ) async {
      await _pumpDeck(tester);
      _showMessage(tester);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await _openMode(tester, 'review-mode-classic');
      _expectNoticeAbove(tester, tester.getRect(_reveal()));

      tester.view.physicalSize = const Size(320, 720) * 2;
      tester.view.devicePixelRatio = 2;
      tester.platformDispatcher.textScaleFactorTestValue = 1.5;
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.byType(SnackBar), findsNothing);
      expect(_notice(), findsOneWidget);
      _expectNoticeAbove(tester, tester.getRect(_reveal()));
      expect(_drainExceptions(tester), isEmpty);

      tester.view.physicalSize = const Size(390, 844) * 2;
      tester.view.devicePixelRatio = 2;
      tester.platformDispatcher.textScaleFactorTestValue = 1;
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(_notice(), findsOneWidget);
      _expectNoticeAbove(tester, tester.getRect(_reveal()));
      expect(_drainExceptions(tester), isEmpty);
    });

    testWidgets('Semantics: сообщение — live region', (
      WidgetTester tester,
    ) async {
      await _pumpDeck(tester);
      _showMessage(tester);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await _openMode(tester, 'review-mode-classic');
      final SemanticsNode node = tester.getSemantics(_notice());
      expect(node.flagsCollection.isLiveRegion, isTrue);
    });
  });

  group('Study-режимы: сообщение приложения', () {
    testWidgets('Тест: notice над доком, «Далее» нажимается', (
      WidgetTester tester,
    ) async {
      await _pumpDeck(tester);
      _showMessage(tester);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await _openMode(tester, 'review-mode-test');
      expect(find.byType(MultipleChoiceScreen), findsOneWidget);
      expect(find.byType(SnackBar), findsNothing);
      expect(_notice(), findsOneWidget);
      expect(find.text(_pending), findsOneWidget);

      await tester.tap(find.text(_answers.first));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(_dock(), findsOneWidget);
      if (_notice().evaluate().isNotEmpty) {
        _expectNoticeAbove(tester, tester.getRect(_dock()));
      }
      await tester.tap(find.byKey(const ValueKey<String>('test-next')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(
        find.byKey(const ValueKey<String>('test-next')),
        findsNothing,
        reason: 'кнопка «Далее» не сработала при видимом сообщении',
      );
    });

    testWidgets('Ввод ответа: notice над доком, «Показать ответ» нажимается', (
      WidgetTester tester,
    ) async {
      await _pumpDeck(tester);
      _showMessage(tester);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await _openMode(tester, 'review-mode-typing');
      expect(find.byType(TypingScreen), findsOneWidget);
      expect(find.byType(SnackBar), findsNothing);
      expect(_notice(), findsOneWidget);
      _expectNoticeAbove(tester, tester.getRect(_dock()));

      await tester.tap(
        find.byKey(const ValueKey<String>('typing-show-answer')),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(
        find.byKey(const ValueKey<String>('typing-feedback-panel')),
        findsOneWidget,
        reason: '«Показать ответ» не сработала при видимом сообщении',
      );
    });

    testWidgets('сообщение скрывается крестиком, док не смещается', (
      WidgetTester tester,
    ) async {
      await _pumpDeck(tester);
      _showMessage(tester);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await _openMode(tester, 'review-mode-typing');
      expect(_notice(), findsOneWidget);
      final Rect dockBefore = tester.getRect(_dock());

      await tester.tap(
        find.byKey(const ValueKey<String>('session-notice-dismiss')),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      expect(_notice(), findsNothing);
      expect(find.text(_pending), findsNothing);
      final Rect dockAfter = tester.getRect(_dock());
      expect(dockAfter, dockBefore, reason: 'док сдвинулся после скрытия');
    });

    testWidgets('сообщение исчезает само через 4 секунды', (
      WidgetTester tester,
    ) async {
      await _pumpDeck(tester);
      _showMessage(tester);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await _openMode(tester, 'review-mode-typing');
      expect(_notice(), findsOneWidget);
      final Rect dockBefore = tester.getRect(_dock());

      await tester.pump(const Duration(seconds: 4));
      await tester.pump(const Duration(milliseconds: 200));

      expect(_notice(), findsNothing);
      expect(tester.getRect(_dock()), dockBefore);
    });

    testWidgets('Верно/Неверно: notice над доком, «Далее» нажимается', (
      WidgetTester tester,
    ) async {
      await _pumpDeck(tester);
      _showMessage(tester);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await _openMode(tester, 'review-mode-true-false');
      expect(find.byType(TrueFalseScreen), findsOneWidget);
      expect(find.byType(SnackBar), findsNothing);
      expect(_notice(), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey<String>('tf-true')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(_dock(), findsOneWidget);
      if (_notice().evaluate().isNotEmpty) {
        _expectNoticeAbove(tester, tester.getRect(_dock()));
      }
      await tester.tap(find.byKey(const ValueKey<String>('tf-next')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(
        find.byKey(const ValueKey<String>('tf-next')),
        findsNothing,
        reason: 'кнопка «Далее» не сработала при видимом сообщении',
      );
    });

    testWidgets('Подбор пар: notice в сцене, сетка не перекрыта', (
      WidgetTester tester,
    ) async {
      await _pumpDeck(tester);
      _showMessage(tester);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await _openMode(tester, 'review-mode-match');
      expect(find.byType(MatchScreen), findsOneWidget);
      expect(find.byType(SnackBar), findsNothing);
      expect(_notice(), findsOneWidget);
      final Rect noticeRect = tester.getRect(_notice());
      final Rect gridRect = tester.getRect(
        find.byKey(const ValueKey<String>('match-grid')),
      );
      debugPrint(
        'AUD-18-01 match: notice=${_rect(noticeRect)} grid=${_rect(gridRect)}',
      );
      expect(noticeRect.overlaps(gridRect), isFalse);
      expect(noticeRect.top, greaterThanOrEqualTo(gridRect.bottom - 0.5));
    });

    testWidgets('Ввод ответа: ошибка сохранения — notice, а не снекбар', (
      WidgetTester tester,
    ) async {
      await _pumpDeck(tester, recordError: true);
      await _openMode(tester, 'review-mode-typing');
      expect(_notice(), findsNothing);

      await tester.enterText(
        find.byKey(const ValueKey<String>('typing-input')),
        _answers.first,
      );
      await tester.tap(find.byKey(const ValueKey<String>('typing-check')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.byType(SnackBar), findsNothing);
      expect(_notice(), findsOneWidget);
      final AppLocalizations l10n = l10nOf(tester);
      expect(find.text(l10n.reviewSaveError), findsOneWidget);
      _expectNoticeAbove(tester, tester.getRect(_dock()));
      // Состояние ответа сброшено — можно отправить снова.
      expect(
        find.byKey(const ValueKey<String>('typing-check')),
        findsOneWidget,
      );
    });

    testWidgets('Тест: ошибка сохранения — notice, а не снекбар', (
      WidgetTester tester,
    ) async {
      await _pumpDeck(tester, recordError: true);
      await _openMode(tester, 'review-mode-test');
      await tester.tap(find.text(_answers.first));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.byType(SnackBar), findsNothing);
      expect(_notice(), findsOneWidget);
      expect(find.text(l10nOf(tester).reviewSaveError), findsOneWidget);
      // После ошибки ответ сброшен и дока «Далее» нет — сообщение внизу
      // сцены, варианты выше него.
      final Rect noticeRect = tester.getRect(_notice());
      final Rect optionRect = tester.getRect(
        find.byKey(const ValueKey<String>('study-option-0')),
      );
      expect(noticeRect.overlaps(optionRect), isFalse);
      expect(noticeRect.top, greaterThanOrEqualTo(optionRect.bottom - 0.5));
    });

    testWidgets('Верно/Неверно: ошибка сохранения — notice, а не снекбар', (
      WidgetTester tester,
    ) async {
      await _pumpDeck(tester, recordError: true);
      await _openMode(tester, 'review-mode-true-false');
      await tester.tap(find.byKey(const ValueKey<String>('tf-true')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.byType(SnackBar), findsNothing);
      expect(_notice(), findsOneWidget);
      expect(find.text(l10nOf(tester).reviewSaveError), findsOneWidget);
      // После ошибки ответ сброшен и дока «Далее» нет — сообщение внизу
      // сцены, кнопки «Верно/Неверно» выше него.
      final Rect noticeRect = tester.getRect(_notice());
      final Rect choiceRect = tester.getRect(
        find.byKey(const ValueKey<String>('tf-true')),
      );
      expect(noticeRect.overlaps(choiceRect), isFalse);
      expect(noticeRect.top, greaterThanOrEqualTo(choiceRect.bottom - 0.5));
    });

    testWidgets('отмена оценки в Вводе ответа — notice, а не снекбар', (
      WidgetTester tester,
    ) async {
      await _pumpDeck(tester, undoError: true);
      await _openMode(tester, 'review-mode-typing');
      await tester.enterText(
        find.byKey(const ValueKey<String>('typing-input')),
        _answers.first,
      );
      await tester.tap(find.byKey(const ValueKey<String>('typing-check')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      // Ответ записан; откат падает по фейковой ошибке.
      await tester.tap(find.byKey(const ValueKey<String>('review-undo')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.byType(SnackBar), findsNothing);
      expect(_notice(), findsOneWidget);
      expect(find.text(l10nOf(tester).reviewUndoError), findsOneWidget);
    });
  });

  group('Ввод ответа и клавиатура', () {
    testWidgets('открытие/закрытие клавиатуры не скрывает док и сообщение', (
      WidgetTester tester,
    ) async {
      const double keyboard = 336;
      await _pumpDeck(tester);
      _showMessage(tester);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await _openMode(tester, 'review-mode-typing');
      expect(_notice(), findsOneWidget);

      final Rect dockClosed = tester.getRect(_dock());
      final Rect inputClosed = tester.getRect(
        find.byKey(const ValueKey<String>('typing-input')),
      );
      debugPrint(
        'AUD-18-01 typing closed keyboard: dock=${_rect(dockClosed)} '
        'input=${_rect(inputClosed)}',
      );

      // Клавиатура открыта. View-инсеты задаются в физических пикселях:
      // DPR тестового телефона = 2 (см. `_pumpDeck`).
      tester.view.viewInsets = const FakeViewPadding(bottom: keyboard * 2);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      final Rect dockOpen = tester.getRect(_dock());
      final Rect noticeOpen = tester.getRect(_notice());
      final Rect inputOpen = tester.getRect(
        find.byKey(const ValueKey<String>('typing-input')),
      );
      debugPrint(
        'AUD-18-01 typing open keyboard: dock=${_rect(dockOpen)} '
        'notice=${_rect(noticeOpen)} input=${_rect(inputOpen)}',
      );
      expect(
        dockOpen.bottom,
        lessThanOrEqualTo(844 - keyboard + 1),
        reason: 'док ушёл под клавиатуру',
      );
      expect(
        noticeOpen.bottom,
        lessThanOrEqualTo(dockOpen.top + 0.5),
        reason: 'сообщение перекрывает док при открытой клавиатуре',
      );
      expect(
        inputOpen.bottom,
        lessThanOrEqualTo(noticeOpen.top + 0.5),
        reason: 'поле ввода перекрыто сообщением/доком',
      );
      expect(
        find.byKey(const ValueKey<String>('typing-check')),
        findsOneWidget,
      );

      // Клавиатура закрыта.
      tester.view.resetViewInsets();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      final Rect dockAgain = tester.getRect(_dock());
      final Rect noticeAgain = tester.getRect(_notice());
      debugPrint(
        'AUD-18-01 typing keyboard closed again: dock=${_rect(dockAgain)} '
        'notice=${_rect(noticeAgain)}',
      );
      expect(dockAgain.bottom, greaterThan(844 - keyboard));
      expect(
        noticeAgain.bottom,
        lessThanOrEqualTo(dockAgain.top + 0.5),
        reason: 'после закрытия клавиатуры сообщение перекрывает док',
      );

      // Повторное открытие не ломает раскладку.
      tester.view.viewInsets = const FakeViewPadding(bottom: keyboard * 2);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(
        tester.getRect(_dock()).bottom,
        lessThanOrEqualTo(844 - keyboard + 1),
      );
      expect(_notice(), findsOneWidget);
      expect(_drainExceptions(tester), isEmpty);
      tester.view.resetViewInsets();
    });

    testWidgets('320×720@150: длинное сообщение + клавиатура без overflow', (
      WidgetTester tester,
    ) async {
      const double keyboard = 336;
      await _pumpDeck(tester, size: const Size(320, 720), textScale: 1.5);
      _showMessage(tester, _longMessage);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await _hideSnackbarKeepingRelay(tester);
      await _openMode(tester, 'review-mode-typing');
      expect(_notice(), findsOneWidget);
      expect(_drainExceptions(tester), isEmpty);

      tester.view.viewInsets = const FakeViewPadding(bottom: keyboard * 2);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      final Rect noticeRect = tester.getRect(_notice());
      final Rect dockRect = tester.getRect(_dock());
      debugPrint(
        'AUD-18-01 typing long+keyboard 320×150: '
        'notice=${_rect(noticeRect)} dock=${_rect(dockRect)}',
      );
      expect(
        _drainExceptions(tester),
        isEmpty,
        reason: 'overflow при клавиатуре',
      );
      expect(noticeRect.top, greaterThanOrEqualTo(0));
      expect(noticeRect.bottom, lessThanOrEqualTo(dockRect.top + 0.5));
      expect(dockRect.bottom, lessThanOrEqualTo(720 - keyboard + 1));
      final Finder text = find.descendant(
        of: _notice(),
        matching: find.text(_longMessage),
      );
      expect(text, findsOneWidget);
      tester.view.resetViewInsets();
    });
  });

  group('Practice и регрессия существующего механизма', () {
    testWidgets('Practice: adopt сообщения, снекбар не показан', (
      WidgetTester tester,
    ) async {
      await _pumpDeck(tester);
      _showMessage(tester);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await _openMode(tester, 'review-mode-practice');
      expect(find.byType(PracticeSessionScreen), findsOneWidget);
      expect(find.byType(SnackBar), findsNothing);
      expect(_notice(), findsOneWidget);
      _expectNoticeAbove(
        tester,
        tester.getRect(find.byKey(const ValueKey<String>('practice-reveal'))),
      );
    });

    testWidgets('вне сессии снекбар работает как раньше', (
      WidgetTester tester,
    ) async {
      await _pumpDeck(tester);
      _showMessage(tester);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.byType(SnackBar), findsOneWidget);
      expect(find.text(_pending), findsOneWidget);
      expect(_notice(), findsNothing);
      expect(find.byType(ReviewSessionScreen), findsNothing);
    });
  });
}
