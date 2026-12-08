/// Готовый план запускаемой сессии (SPEC A6.7/A7.20, ADR-018, REDESIGN-28,
/// ADR-080).
library;

import 'package:tezo/domain/cards/card.dart';
import 'package:tezo/domain/session/session_config.dart';
import 'package:tezo/domain/session/session_origin.dart';

/// Очередь запускаемой сессии, её источник и бюджет времени.
///
/// Собирается конструктором или глобальной due-очередью главной страницы
/// (REDESIGN-26/28). Передаётся экранам классики и ленты через
/// `GoRouter.extra`; движки с `prebuilt = true` не пересобирают эту очередь
/// (ADR-018).
///
/// Для [SessionMode.feed] поле [cards] — **фиксированный пул** ленты, а не
/// конечная очередь: размер пула задаёт `N cards`, а лента бесконечно
/// проходит его циклами (ADR-080). Порядок [cards] в ленте не является
/// порядком показа: каждый цикл перемешивается заново (см. [feedSeed],
/// [feedWarmupIds], [feedInterleave]).
///
/// План не гарантирует FSRS-доступность карточек: `prebuilt` — способ
/// сохранить порядок, а не доказательство того, что срок повторения наступил
/// (SM-001). Классический движок повторно проверяет `due` по своим часам перед
/// первым обращением к Scheduler, поэтому устаревший/ошибочный план не может
/// раньше срока изменить расписание.
class SessionPlan {
  /// Создаёт план.
  ///
  /// [origin] задаётся источником запуска в момент создания плана
  /// (REDESIGN-28) и не выводится на экране завершения из маршрута.
  const SessionPlan({
    required this.cards,
    required this.origin,
    this.timeBudget,
    this.mode = SessionMode.classic,
    this.feedSeed,
    this.feedWarmupIds = const <String>[],
    this.feedInterleave = false,
  });

  /// Порядок карточек, собранный конструктором.
  ///
  /// Для [SessionMode.feed] — фиксированный пул ленты (не очередь показа).
  final List<Card> cards;

  /// Источник запуска сессии.
  final SessionOrigin origin;

  /// Бюджет времени (лимит минут); `null` — без ограничения.
  final Duration? timeBudget;

  /// Режим сессии (`classic` или `feed`).
  final SessionMode mode;

  /// Seed циклов Shuffle Bag ленты; `null` — случайный на каждую сессию.
  ///
  /// Задаётся конструктором (тесты/воспроизводимость); для классики не
  /// используется.
  final int? feedSeed;

  /// Карточки разминки: открывают **только первый** цикл ленты.
  ///
  /// Все они входят в [cards] (пул); разминка не добавляет карточек сверх
  /// пула и не меняет его размер (ADR-080).
  final List<String> feedWarmupIds;

  /// Чередовать колоды в каждом цикле ленты (interleave).
  final bool feedInterleave;

  @override
  String toString() =>
      'SessionPlan(cards: ${cards.length}, mode: ${mode.wireName}, '
      'origin: ${origin.name}, budget: $timeBudget, '
      'feedSeed: $feedSeed, feedWarmup: ${feedWarmupIds.length}, '
      'feedInterleave: $feedInterleave)';
}
