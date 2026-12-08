/// Реле активного сообщения приложения между экранами (REDESIGN-21/22,
/// AUD-18-01).
///
/// Снекбар живёт в корневом `ScaffoldMessenger` и переезжает через маршрут:
/// сообщение, показанное на экране колоды, висело поверх нижнего дока сессии
/// и полностью перекрывало «Показать ответ»/«Проверить» (аудит REDESIGN-18).
/// Relay запоминает последнее показанное сообщение вместе с типизированным
/// действием, а сессия забирает его один раз и показывает in-flow
/// `SessionNotice` над доком.
///
/// Это не глобальное хранилище истории: одно сообщение, без таймеров, без
/// ссылок на `BuildContext`/виджеты предыдущего маршрута. Жизненный цикл
/// проверяет `takeActive`: просроченное сообщение не возвращается и очищается;
/// повторный запуск сессии не показывает уже потреблённое сообщение.
///
/// Действие undo архивации передаётся **данными** ([UndoDeckArchiveAction] с
/// идентификатором колоды), а не callback-ом: сессия выполняет восстановление
/// через актуальный `DeckRepository`, даже если экран колод уже уничтожен.
library;

import 'package:flutter/foundation.dart';

/// Типизированное действие, доступное из сообщения приложения.
sealed class AppMessageAction {
  const AppMessageAction();
}

/// Вернуть архивную колоду [deckId] в список колод.
///
/// Семантика совпадает с действием «Отменить» снекбара архивации до
/// REDESIGN-21: `DeckRepository.unarchiveDeck(deckId)`.
final class UndoDeckArchiveAction extends AppMessageAction {
  /// Создаёт действие восстановления колоды [deckId].
  const UndoDeckArchiveAction(this.deckId);

  /// Идентификатор архивной колоды.
  final String deckId;
}

/// Одно активное сообщение приложения.
///
/// Только данные: relay не хранит виджеты, `BuildContext`, контроллеры или
/// callback-и предыдущего маршрута. Видимость снекбара передаётся флагом
/// [snackBarVisible]; после автоскрытия он сбрасывается, поэтому сессия не
/// снимает посторонний снекбар, если сообщение уже закрылось само.
@immutable
class AppMessage {
  /// Создаёт сообщение.
  const AppMessage({
    required this.text,
    required this.shownAt,
    required this.duration,
    this.action,
    this.snackBarVisible = false,
  });

  /// Текст сообщения (из ARB).
  final String text;

  /// Момент показа (шов для детерминированных тестов).
  final DateTime shownAt;

  /// Полное время жизни сообщения.
  final Duration duration;

  /// Действие, если сообщение его поддерживает.
  final AppMessageAction? action;

  /// Был ли снекбар сообщения ещё виден в момент adoption.
  final bool snackBarVisible;

  /// Момент, когда сообщение перестаёт быть актуальным.
  DateTime get expiresAt => shownAt.add(duration);
}

/// Последнее сообщение приложения, показанное снекбаром.
abstract final class AppMessageRelay {
  static String? _text;
  static DateTime? _shownAt;
  static Duration _duration = Duration.zero;
  static AppMessageAction? _action;
  static bool _snackBarVisible = false;
  static Object? _token;

  /// Стандартное время жизни сообщения (совпадает со снекбаром темы).
  static const Duration defaultDuration = Duration(seconds: 4);

  /// Запоминает сообщение, которое сейчас показывается снекбаром.
  ///
  /// Вызывается из точек показа сообщений приложения ([showAppMessage],
  /// уведомления старта, архивация). Новое сообщение заменяет предыдущее:
  /// при быстрой серии сообщений сессия покажет последнее.
  ///
  /// Возвращает токен сообщения: по нему можно отметить снекбар показанным
  /// ([markSnackBarShown]) или забыть сообщение ([forget]) после выполнения
  /// действия.
  ///
  /// [now] — шов для детерминированных тестов; в production не передаётся.
  static Object remember(
    String text, {
    Duration duration = defaultDuration,
    DateTime? now,
    AppMessageAction? action,
  }) {
    final Object token = Object();
    final String message = text.trim();
    if (message.isEmpty) return token;
    _text = message;
    _duration = duration;
    _shownAt = now ?? DateTime.now();
    _action = action;
    _snackBarVisible = false;
    _token = token;
    return token;
  }

  /// Отмечает, что снекбар сообщения [token] реально показан.
  ///
  /// Игнорируется, если сообщение уже заменено/потреблено: чужой снекбар не
  /// должен ассоциироваться с новым сообщением.
  static void markSnackBarShown(Object token) {
    if (!identical(token, _token)) return;
    _snackBarVisible = true;
  }

  /// Отмечает, что снекбар сообщения [token] закрылся (автоскрытие/свайп).
  static void markSnackBarClosed(Object token) {
    if (!identical(token, _token)) return;
    _snackBarVisible = false;
  }

  /// Забывает сообщение [token] (например, действие уже выполнено).
  static void forget(Object token) {
    if (!identical(token, _token)) return;
    _clear();
  }

  /// Возвращает сообщение, если оно ещё живо; **всегда** очищает relay.
  ///
  /// Очистка обязательна и для просроченного сообщения: иначе старое
  /// сообщение «вынырнуло» бы при следующем запуске сессии. Сообщение
  /// потребляется один раз — два экрана не покажут его одновременно.
  static AppMessage? takeActive({DateTime? now}) {
    final String? text = _text;
    final DateTime? shownAt = _shownAt;
    final Duration duration = _duration;
    final AppMessageAction? action = _action;
    final bool snackBarVisible = _snackBarVisible;
    _clear();
    if (text == null || shownAt == null) return null;
    final DateTime at = now ?? DateTime.now();
    if (!at.isBefore(shownAt.add(duration))) return null;
    return AppMessage(
      text: text,
      shownAt: shownAt,
      duration: duration,
      action: action,
      snackBarVisible: snackBarVisible,
    );
  }

  /// Есть ли непотреблённое сообщение (без очистки).
  ///
  /// Только для тестов и диагностики: production-код сообщения забирает
  /// исключительно через [takeActive].
  @visibleForTesting
  static String? get pendingText => _text;

  /// Действие непотреблённого сообщения (только для тестов).
  @visibleForTesting
  static AppMessageAction? get pendingAction => _action;

  /// Сбрасывает relay (изоляция тестов; в production не вызывается).
  @visibleForTesting
  static void reset() => _clear();

  static void _clear() {
    _text = null;
    _shownAt = null;
    _duration = Duration.zero;
    _action = null;
    _snackBarVisible = false;
    _token = null;
  }
}
