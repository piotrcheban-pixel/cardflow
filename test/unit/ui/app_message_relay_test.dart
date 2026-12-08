// REDESIGN-21/22 · AUD-18-01 — контракт AppMessageRelay.
//
// Чистая логика: получение, потребление, очистка, повторный запуск,
// дубликаты, несколько сообщений, жизненный цикл, типизированное действие
// undo и привязка снекбара (изоляция чужих уведомлений).
library;

import 'package:flutter_test/flutter_test.dart';

import 'package:tezo/ui/components/app_message_relay.dart';

void main() {
  final DateTime t0 = DateTime.utc(2026, 12, 5, 12);

  setUp(AppMessageRelay.reset);
  tearDown(AppMessageRelay.reset);

  test('remember → takeActive возвращает сообщение и очищает relay', () {
    AppMessageRelay.remember('Карточка создана', now: t0);
    expect(AppMessageRelay.pendingText, 'Карточка создана');
    final AppMessage? message = AppMessageRelay.takeActive(now: t0);
    expect(message?.text, 'Карточка создана');
    expect(message?.action, isNull);
    expect(AppMessageRelay.takeActive(now: t0), isNull);
    expect(AppMessageRelay.pendingText, isNull);
  });

  test('потребление: второе сообщение не возвращается повторно', () {
    AppMessageRelay.remember('Первое', now: t0);
    expect(
      AppMessageRelay.takeActive(now: t0.add(const Duration(seconds: 1)))?.text,
      'Первое',
    );
    expect(
      AppMessageRelay.takeActive(now: t0.add(const Duration(seconds: 2))),
      isNull,
    );
  });

  test('несколько сообщений подряд: побеждает последнее', () {
    AppMessageRelay.remember('Первое', now: t0);
    AppMessageRelay.remember(
      'Второе',
      now: t0.add(const Duration(milliseconds: 100)),
    );
    AppMessageRelay.remember(
      'Третье',
      now: t0.add(const Duration(milliseconds: 200)),
    );
    expect(
      AppMessageRelay.takeActive(now: t0.add(const Duration(seconds: 1)))?.text,
      'Третье',
    );
  });

  test('просроченное сообщение не возвращается и очищается', () {
    AppMessageRelay.remember('Старое', now: t0);
    expect(
      AppMessageRelay.takeActive(now: t0.add(const Duration(seconds: 4))),
      isNull,
      reason: 'сообщение возраста «ровно duration» уже просрочено',
    );
    expect(AppMessageRelay.pendingText, isNull);
    expect(
      AppMessageRelay.takeActive(now: t0.add(const Duration(seconds: 5))),
      isNull,
    );
  });

  test('сообщение живёт весь интервал и исчезает на границе', () {
    AppMessageRelay.remember('Живое', now: t0);
    expect(
      AppMessageRelay.takeActive(
        now: t0.add(const Duration(milliseconds: 3999)),
      )?.text,
      'Живое',
    );
    AppMessageRelay.remember('Живое', now: t0);
    expect(
      AppMessageRelay.takeActive(now: t0.add(const Duration(seconds: 4))),
      isNull,
    );
  });

  test('собственная длительность сообщения (архивация — 8 с)', () {
    AppMessageRelay.remember(
      'Колода в архиве',
      duration: const Duration(seconds: 8),
      now: t0,
    );
    final AppMessage? message = AppMessageRelay.takeActive(
      now: t0.add(const Duration(seconds: 7)),
    );
    expect(message?.text, 'Колода в архиве');
    expect(message?.duration, const Duration(seconds: 8));
    expect(
      message?.expiresAt,
      t0.add(const Duration(seconds: 8)),
      reason: 'срок жизни не продлевается переходом',
    );
    AppMessageRelay.remember(
      'Колода в архиве',
      duration: const Duration(seconds: 8),
      now: t0,
    );
    expect(
      AppMessageRelay.takeActive(now: t0.add(const Duration(seconds: 8))),
      isNull,
    );
  });

  test('типизированное действие undo архивации передаётся данными', () {
    const UndoDeckArchiveAction action = UndoDeckArchiveAction('deck-1');
    AppMessageRelay.remember(
      'Колода в архиве',
      duration: const Duration(seconds: 8),
      now: t0,
      action: action,
    );
    expect(AppMessageRelay.pendingAction, same(action));
    final AppMessage? message = AppMessageRelay.takeActive(now: t0);
    expect(message?.action, same(action));
    expect(
      (message!.action! as UndoDeckArchiveAction).deckId,
      'deck-1',
      reason: 'действие содержит только данные, без BuildContext',
    );
  });

  test('forget(token) очищает только своё сообщение', () {
    final Object first = AppMessageRelay.remember('Первое', now: t0);
    final Object second = AppMessageRelay.remember('Второе', now: t0);
    AppMessageRelay.forget(first);
    expect(
      AppMessageRelay.pendingText,
      'Второе',
      reason: 'старый токен не должен забывать новое сообщение',
    );
    AppMessageRelay.forget(second);
    expect(AppMessageRelay.pendingText, isNull);
  });

  test('флаг видимости снекбара — данные, а не UI-объект', () {
    final Object token = AppMessageRelay.remember('Сообщение', now: t0);
    AppMessageRelay.markSnackBarShown(token);
    final AppMessage? message = AppMessageRelay.takeActive(now: t0);
    expect(message?.snackBarVisible, isTrue);
  });

  test('после закрытия снекбара флаг сброшен (чужой не пострадает)', () {
    final Object token = AppMessageRelay.remember('Сообщение', now: t0);
    AppMessageRelay.markSnackBarShown(token);
    AppMessageRelay.markSnackBarClosed(token);
    final AppMessage? message = AppMessageRelay.takeActive(now: t0);
    expect(message?.snackBarVisible, isFalse);
  });

  test('чужой токен не меняет флаг нового сообщения', () {
    final Object first = AppMessageRelay.remember('Первое', now: t0);
    AppMessageRelay.remember('Второе', now: t0);
    AppMessageRelay.markSnackBarShown(first);
    AppMessageRelay.markSnackBarClosed(first);
    final AppMessage? message = AppMessageRelay.takeActive(now: t0);
    expect(message?.text, 'Второе');
    expect(message?.snackBarVisible, isFalse);
  });

  test('reset очищает relay', () {
    AppMessageRelay.remember('Сообщение', now: t0);
    AppMessageRelay.reset();
    expect(AppMessageRelay.pendingText, isNull);
    expect(AppMessageRelay.pendingAction, isNull);
    expect(AppMessageRelay.takeActive(now: t0), isNull);
  });

  test('пустой текст не запоминается', () {
    AppMessageRelay.remember('', now: t0);
    AppMessageRelay.remember('   ', now: t0);
    expect(AppMessageRelay.pendingText, isNull);
    expect(AppMessageRelay.takeActive(now: t0), isNull);
  });

  test('takeActive без сообщения — null', () {
    expect(AppMessageRelay.takeActive(now: t0), isNull);
  });

  test('повторный запуск сессии: сообщение не воспроизводится', () {
    AppMessageRelay.remember('Карточка создана', now: t0);
    // Первый запуск сессии забрал сообщение.
    expect(AppMessageRelay.takeActive(now: t0)?.text, 'Карточка создана');
    // Второй запуск: сообщения нет, даже если время ещё в пределах duration.
    expect(
      AppMessageRelay.takeActive(
        now: t0.add(const Duration(milliseconds: 500)),
      ),
      isNull,
    );
  });
}
