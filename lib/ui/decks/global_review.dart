/// Запуск общей очереди повторения с главной (REDESIGN-26).
///
/// Не создаёт нового алгоритма: берёт существующий [ReviewQueue.build] —
/// тот же порядок due/id и те же дневные лимиты, что у классической сессии
/// колоды, — и собирает [SessionPlan] для существующего маршрута
/// `/session/classic`. Новые карточки в «учить всё» не входят: кнопка
/// показывает «карточки к повторению», а не весь запас новых.
library;

import 'package:tezo/domain/cards/card.dart';
import 'package:tezo/domain/cards/card_repository.dart';
import 'package:tezo/domain/review/daily_limits.dart';
import 'package:tezo/domain/review/review_queue.dart';
import 'package:tezo/domain/session/session_origin.dart';
import 'package:tezo/domain/session/session_plan.dart';

/// Собирает общий план повторения по активным колодам.
class GlobalReviewPlanner {
  /// Создаёт планировщик.
  const GlobalReviewPlanner({
    required this.cardRepository,
    required this.readLimits,
  });

  /// Репозиторий карточек (существующий порт).
  final CardRepository cardRepository;

  /// Чтение остатка дневных лимитов (существующий UI-расчёт).
  final Future<RemainingReviewLimits> Function() readLimits;

  /// Загружает карточки колод [deckIds] и строит общий due-план.
  ///
  /// Возвращает `null`, если колод нет, due-карточек нет или дневной лимит
  /// повторений равен нулю. Порядок карточек и семантика лимитов — целиком
  /// [ReviewQueue.build].
  Future<SessionPlan?> build({
    required Iterable<String> deckIds,
    DateTime? now,
    int? shuffleSeed,
  }) async {
    final List<String> ids = <String>{
      for (final String id in deckIds)
        if (id.isNotEmpty) id,
    }.toList(growable: false);
    if (ids.isEmpty) return null;

    final List<List<Card>> byDeck = await Future.wait<List<Card>>(
      <Future<List<Card>>>[
        for (final String id in ids) cardRepository.cardsByDeck(id),
      ],
    );
    // Только просроченные/изученные: новые карточки не входят в счётчик
    // «к повторению» и в глобальную кнопку «Учить».
    final List<Card> due = <Card>[
      for (final List<Card> cards in byDeck)
        for (final Card card in cards)
          if (card.state != CardState.newCard) card,
    ];
    if (due.isEmpty) return null;

    final RemainingReviewLimits limits = await readLimits();
    final List<Card> queue = ReviewQueue.build(
      due,
      now: now ?? DateTime.now(),
      reviewLimit: limits.reviews,
      // P5 (ADR-088): общая очередь — такая же новая сессия, поэтому порядок
      // перемешивается тем же seed-ом, что и у сессии колоды.
      shuffleSeed: shuffleSeed,
    );
    if (queue.isEmpty) return null;
    // Источник задаётся здесь, а не выводится из маршрута на completion:
    // глобальная очередь — не конструктор и не отдельная колода (REDESIGN-28).
    return SessionPlan(cards: queue, origin: SessionOrigin.globalReview);
  }
}
