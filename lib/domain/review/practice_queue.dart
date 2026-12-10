import '../cards/card.dart';
import '../session/session_seed.dart';

/// Очередь режима «Тренировка» (ADR-025, итерация 7.11).
///
/// Тренировка не спрашивает FSRS: в очередь входят **все** карточки колоды,
/// кроме приостановленных пользователем (`suspended`) — включая новые, а также
/// карточки с `due` в будущем. Базовый порядок детерминированный (как список
/// колоды): `createdAt` ASC, тай-брек `id` ASC.
///
/// [shuffleSeed] (P5, ADR-088) перемешивает итоговую очередь: каждый новый
/// запуск тренировки показывает карточки в новом порядке. Перемешивание идёт
/// после фильтра `suspended`, поэтому правила доступа не меняются. `null` —
/// базовый порядок (тесты порядка и диагностические вызовы).
abstract final class PracticeQueue {
  /// Собирает очередь тренировки из снимка карточек колоды.
  static List<Card> build(List<Card> cards, {int? shuffleSeed}) {
    final List<Card> eligible =
        <Card>[
          for (final Card card in cards)
            if (!card.suspended) card,
        ]..sort((Card a, Card b) {
          final int byCreated = a.createdAt.compareTo(b.createdAt);
          return byCreated != 0 ? byCreated : a.id.compareTo(b.id);
        });
    return List<Card>.unmodifiable(shuffledBySeed(eligible, shuffleSeed));
  }
}
