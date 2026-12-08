// REDESIGN-22 · AUD-18-01-R2 — сообщение не перекрывает карточку и док.
//
// Контракт: в Classic/Practice/Feed сообщение приложения показывается в
// собственном in-flow слоте. Прямоугольник сообщения не пересекается с
// содержимым карточки и интерактивной областью дока/рейки, карточка остаётся
// читаемой, длинный текст не усечён, при закрытии сообщения пустое место не
// остаётся.
//
// RED-фаза: Classic/Practice рисуют notice Positioned-слоем над доком поверх
// карточки, Feed — Positioned поверх нижней части сцены.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' hide Card;

import 'package:tezo/ui/components/app_message_relay.dart';
import 'package:tezo/ui/review/feed/feed_cycle_progress.dart';

import '../../helpers/session_notice_harness.dart';

String _rect(Rect value) =>
    '(${value.left.toStringAsFixed(1)},${value.top.toStringAsFixed(1)},'
    '${value.right.toStringAsFixed(1)},${value.bottom.toStringAsFixed(1)})';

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
  setUp(resetSessionRelay);
  tearDown(resetSessionRelay);

  const List<({Size size, double scale})> views = <({Size size, double scale})>[
    (size: Size(320, 720), scale: 1.5),
    (size: Size(360, 800), scale: 1.3),
    (size: Size(390, 844), scale: 1),
    (size: Size(390, 844), scale: 1.5),
    (size: Size(430, 932), scale: 1.5),
    (size: Size(800, 600), scale: 1),
    (size: Size(1280, 800), scale: 1),
  ];

  group('Classic: сообщение в собственном слоте', () {
    testWidgets('матрица: notice не пересекает карточку и док', (
      WidgetTester tester,
    ) async {
      for (final ({Size size, double scale}) view in views) {
        final String label =
            'classic ${view.size.width.toInt()}×${view.size.height.toInt()}'
            '@${(view.scale * 100).round()}%';
        await pumpSession(
          tester,
          mode: SessionMode.classic,
          size: view.size,
          textScale: view.scale,
          message: kLongSessionMessage,
        );
        expect(
          find.byType(SnackBar),
          findsNothing,
          reason: '$label: снекбар не должен переезжать в сессию',
        );
        expect(
          find.byKey(const ValueKey<String>('session-notice')),
          findsOneWidget,
          reason: '$label: notice отсутствует',
        );
        final Rect notice = tester.getRect(
          find.byKey(const ValueKey<String>('session-notice')),
        );
        final Rect card = tester.getRect(
          find.byKey(const ValueKey<String>('review-card')),
        );
        final Rect dock = tester.getRect(
          find.byKey(const ValueKey<String>('review-reveal')),
        );
        debugPrint(
          'AUD-18-01-R2 $label: card=${_rect(card)} '
          'notice=${_rect(notice)} dock=${_rect(dock)} '
          'cardOverlap=${notice.overlaps(card)} '
          'dockOverlap=${notice.overlaps(dock)}',
        );
        expectNoticeOutside(
          notice: notice,
          content: card,
          interactive: dock,
          interactiveTop: true,
          label: label,
        );
        expect(
          find.text(kLongSessionMessage),
          findsOneWidget,
          reason: '$label: длинный текст усечён',
        );
        final Text text = tester.widget<Text>(find.text(kLongSessionMessage));
        expect(text.maxLines, isNull, reason: '$label: maxLines ограничен');
        expect(text.overflow, isNull, reason: '$label: ellipsis');
        expect(_drainExceptions(tester), isEmpty, reason: '$label: overflow');
        AppMessageRelay.reset();
      }
    });

    testWidgets('открытая карточка: notice не пересекает ответ и оценки', (
      WidgetTester tester,
    ) async {
      await pumpSession(
        tester,
        mode: SessionMode.classic,
        message: kLongSessionMessage,
      );
      await tester.tap(find.byKey(const ValueKey<String>('review-reveal')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      final Rect notice = tester.getRect(
        find.byKey(const ValueKey<String>('session-notice')),
      );
      final Rect card = tester.getRect(
        find.byKey(const ValueKey<String>('review-card')),
      );
      final Rect ratings = tester.getRect(
        find.byKey(const ValueKey<String>('review-rating-panel')),
      );
      expectNoticeOutside(
        notice: notice,
        content: card,
        interactive: ratings,
        interactiveTop: true,
        label: 'classic revealed',
      );
      expect(_drainExceptions(tester), isEmpty);
      // Ответ раскрыт: карточка показывает обратную сторону.
      expect(find.text('Ответ 0'), findsOneWidget);
    });

    testWidgets('закрытие крестиком не оставляет пустого слота', (
      WidgetTester tester,
    ) async {
      await pumpSession(
        tester,
        mode: SessionMode.classic,
        message: kShortSessionMessage,
      );
      final Rect cardWithNotice = tester.getRect(
        find.byKey(const ValueKey<String>('review-card')),
      );
      await tester.tap(
        find.byKey(const ValueKey<String>('session-notice-dismiss')),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      expect(
        find.byKey(const ValueKey<String>('session-notice')),
        findsNothing,
      );
      final Rect cardWithoutNotice = tester.getRect(
        find.byKey(const ValueKey<String>('review-card')),
      );
      debugPrint(
        'AUD-18-01-R2 classic dismiss: with=${_rect(cardWithNotice)} '
        'without=${_rect(cardWithoutNotice)}',
      );
      expect(
        cardWithoutNotice.height,
        greaterThan(cardWithNotice.height + 1),
        reason: 'после закрытия сообщения карточка не вернула высоту',
      );
      final Rect dock = tester.getRect(
        find.byKey(const ValueKey<String>('review-reveal')),
      );
      final Rect scene = tester.getRect(
        find.byKey(const ValueKey<String>('classic-study-scene')),
      );
      // Слот сообщения исчез: карточка + зазор + док занимают сцену без
      // заметной пустой полосы на месте notice.
      expect(cardWithoutNotice.bottom, lessThanOrEqualTo(dock.top + 0.5));
      expect(
        dock.bottom,
        lessThanOrEqualTo(scene.bottom),
        reason: 'док вышел за нижнюю границу сцены',
      );
      expect(
        scene.bottom - dock.bottom,
        lessThanOrEqualTo(24),
        reason: 'док не прижат к нижней границе сцены после закрытия',
      );
      expect(_drainExceptions(tester), isEmpty);
    });

    testWidgets('автоскрытие: notice исчезает, док не смещается', (
      WidgetTester tester,
    ) async {
      await pumpSession(
        tester,
        mode: SessionMode.classic,
        message: kShortSessionMessage,
      );
      final Rect dock = tester.getRect(
        find.byKey(const ValueKey<String>('review-reveal')),
      );
      await tester.pump(const Duration(seconds: 5));
      await tester.pump(const Duration(milliseconds: 200));
      expect(
        find.byKey(const ValueKey<String>('session-notice')),
        findsNothing,
      );
      expect(
        tester.getRect(find.byKey(const ValueKey<String>('review-reveal'))),
        dock,
      );
      expect(_drainExceptions(tester), isEmpty);
    });

    testWidgets('переход к следующей карточке сохраняет слот', (
      WidgetTester tester,
    ) async {
      await pumpSession(
        tester,
        mode: SessionMode.classic,
        message: kLongSessionMessage,
      );
      await tester.tap(find.byKey(const ValueKey<String>('review-reveal')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.tap(
        find.byKey(const ValueKey<String>('review-rating-good')),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      expect(find.text('Вопрос 1: что это за структура?'), findsOneWidget);
      final Rect notice = tester.getRect(
        find.byKey(const ValueKey<String>('session-notice')),
      );
      final Rect card = tester.getRect(
        find.byKey(const ValueKey<String>('review-card')),
      );
      final Rect reveal = tester.getRect(
        find.byKey(const ValueKey<String>('review-reveal')),
      );
      expectNoticeOutside(
        notice: notice,
        content: card,
        interactive: reveal,
        interactiveTop: true,
        label: 'classic next card',
      );
      expect(_drainExceptions(tester), isEmpty);
    });
  });

  group('Practice: сообщение в собственном слоте', () {
    testWidgets('матрица: notice не пересекает карточку и док', (
      WidgetTester tester,
    ) async {
      for (final ({Size size, double scale}) view in views) {
        final String label =
            'practice ${view.size.width.toInt()}×${view.size.height.toInt()}'
            '@${(view.scale * 100).round()}%';
        await pumpSession(
          tester,
          mode: SessionMode.practice,
          size: view.size,
          textScale: view.scale,
          message: kLongSessionMessage,
        );
        expect(find.byType(SnackBar), findsNothing, reason: label);
        final Rect notice = tester.getRect(
          find.byKey(const ValueKey<String>('session-notice')),
        );
        final Rect card = tester.getRect(
          find.byKey(const ValueKey<String>('review-card')),
        );
        final Rect dock = tester.getRect(
          find.byKey(const ValueKey<String>('practice-reveal')),
        );
        debugPrint(
          'AUD-18-01-R2 $label: card=${_rect(card)} '
          'notice=${_rect(notice)} dock=${_rect(dock)}',
        );
        expectNoticeOutside(
          notice: notice,
          content: card,
          interactive: dock,
          interactiveTop: true,
          label: label,
        );
        expect(_drainExceptions(tester), isEmpty, reason: '$label: overflow');
        AppMessageRelay.reset();
      }
    });

    testWidgets('открытая карточка: notice не пересекает ответ', (
      WidgetTester tester,
    ) async {
      await pumpSession(
        tester,
        mode: SessionMode.practice,
        message: kLongSessionMessage,
      );
      await tester.tap(find.byKey(const ValueKey<String>('practice-reveal')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      final Rect notice = tester.getRect(
        find.byKey(const ValueKey<String>('session-notice')),
      );
      final Rect card = tester.getRect(
        find.byKey(const ValueKey<String>('review-card')),
      );
      final Rect ratings = tester.getRect(
        find.byKey(const ValueKey<String>('review-rating-panel')),
      );
      expectNoticeOutside(
        notice: notice,
        content: card,
        interactive: ratings,
        interactiveTop: true,
        label: 'practice revealed',
      );
      expect(_drainExceptions(tester), isEmpty);
    });
  });

  group('Feed: сообщение в собственном слоте', () {
    testWidgets('матрица: notice не пересекает карточку и рейку', (
      WidgetTester tester,
    ) async {
      for (final ({Size size, double scale}) view in views) {
        final String label =
            'feed ${view.size.width.toInt()}×${view.size.height.toInt()}'
            '@${(view.scale * 100).round()}%';
        await pumpSession(
          tester,
          mode: SessionMode.feed,
          size: view.size,
          textScale: view.scale,
          message: kLongSessionMessage,
        );
        expect(find.byType(SnackBar), findsNothing, reason: label);
        final Rect notice = tester.getRect(
          find.byKey(const ValueKey<String>('session-notice')),
        );
        final Rect card = tester.getRect(
          find.byKey(const ValueKey<String>('feed-card')),
        );
        final Finder rail = find.byType(FeedCycleProgress);
        final Rect? interactive = rail.evaluate().isEmpty
            ? null
            : tester.getRect(rail.first);
        debugPrint(
          'AUD-18-01-R2 $label: card=${_rect(card)} '
          'notice=${_rect(notice)} rail=${interactive == null ? '-' : _rect(interactive)}',
        );
        expectNoticeOutside(
          notice: notice,
          content: card,
          interactive: interactive,
          interactiveTop: false,
          label: label,
        );
        expect(
          find.text(kLongSessionMessage),
          findsOneWidget,
          reason: '$label: длинный текст усечён',
        );
        expect(_drainExceptions(tester), isEmpty, reason: '$label: overflow');
        AppMessageRelay.reset();
      }
    });

    testWidgets('открытая карточка: notice не пересекает ответ', (
      WidgetTester tester,
    ) async {
      await pumpSession(
        tester,
        mode: SessionMode.feed,
        message: kLongSessionMessage,
      );
      await tester.tap(find.byKey(const ValueKey<String>('feed-card')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      final Rect notice = tester.getRect(
        find.byKey(const ValueKey<String>('session-notice')),
      );
      final Rect card = tester.getRect(
        find.byKey(const ValueKey<String>('feed-card')),
      );
      expectNoticeOutside(
        notice: notice,
        content: card,
        interactive: null,
        interactiveTop: false,
        label: 'feed revealed',
      );
      expect(_drainExceptions(tester), isEmpty);
    });

    testWidgets('свайп к следующей карточке сохраняет слот', (
      WidgetTester tester,
    ) async {
      await pumpSession(
        tester,
        mode: SessionMode.feed,
        message: kLongSessionMessage,
      );
      await tester.drag(
        find.byKey(const ValueKey<String>('feed-page-view')),
        const Offset(0, -700),
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey<String>('session-notice')),
        findsOneWidget,
      );
      final Rect notice = tester.getRect(
        find.byKey(const ValueKey<String>('session-notice')),
      );
      final Rect card = tester.getRect(
        find.byKey(const ValueKey<String>('feed-card')),
      );
      expectNoticeOutside(
        notice: notice,
        content: card,
        interactive: null,
        interactiveTop: false,
        label: 'feed next card',
      );
      expect(_drainExceptions(tester), isEmpty);
    });
  });
}
