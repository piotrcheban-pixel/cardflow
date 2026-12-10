/// Порядок карточек в режимах Тест/Ввод/Верно-Неверно (итерация 7.15).
///
/// Сначала карточки, которые пора изучать (due и новые — в порядке Классики),
/// затем карточки с `due` в будущем (они проходятся как тренировка). Карточки
/// `suspended` и отложенные (`buriedUntil > now`) исключены.
library;

import 'package:tezo/domain/cards/card.dart';
import 'package:tezo/domain/review/review_queue.dart';
import 'package:tezo/domain/session/session_seed.dart';
import 'package:tezo/domain/study/study_fsrs_policy.dart';

/// Допустима ли карточка как задание Study-режима (Тест/Ввод/Верно-Неверно).
///
/// Единственный источник истины Study eligibility (RM-01): приостановленная
/// пользователем карточка (`suspended`) и отложенная (`buriedUntil > now`) не
/// становятся заданием — ровно тот набор, из которого [buildStudyQueue] строит
/// очередь. Счётчик доступности листа режимов и набор кандидатов для вариантов
/// ответа используют [studyEligibleCards], поэтому UI не обещает больше
/// карточек, чем реально начнёт режим.
///
/// FSRS-условия здесь намеренно не проверяются: `due`/`state` решает
/// [isDueForStudy], а карточка с будущим `due` остаётся допустимой как
/// тренировочная (ADR-032). Это разные свойства, и фильтр suspended их не
/// подменяет.
bool isStudyEligible(Card card, DateTime now) {
  if (card.suspended) return false;
  final DateTime? buried = card.buriedUntil;
  return buried == null || !buried.isAfter(now.toUtc());
}

/// Карточки колоды, допустимые как задания Study-режима на момент [now].
///
/// Порядок сохраняется; возвращается новый список. Общая точка входа для
/// очереди режима, счётчиков доступности и генераторов вариантов ответа
/// (RM-01), чтобы они не расходились в наборе карточек.
List<Card> studyEligibleCards(List<Card> cards, {required DateTime now}) {
  final DateTime utcNow = now.toUtc();
  return cards
      .where((Card card) => isStudyEligible(card, utcNow))
      .toList(growable: false);
}

/// Собирает очередь нового режима изучения.
///
/// [shuffleSeed] (P5, ADR-088) перемешивает итоговую очередь: каждый новый
/// запуск Теста/Ввода/Верно-Неверно показывает задания в новом порядке.
/// Перемешивание идёт после фильтрации eligibility и после разделения
/// due/future, поэтому ни одно FSRS-правило не меняется; `writesFsrs`
/// по-прежнему решается по самой карточке, а не по её позиции. `null` —
/// базовый порядок (тесты порядка и диагностические вызовы).
List<Card> buildStudyQueue(
  List<Card> cards, {
  required DateTime now,
  int? shuffleSeed,
}) {
  final DateTime utcNow = now.toUtc();
  final List<Card> eligible = studyEligibleCards(cards, now: utcNow);

  final List<Card> due = ReviewQueue.build(eligible, now: utcNow);
  final Set<String> dueIds = <String>{for (final Card card in due) card.id};
  final List<Card> future =
      eligible
          .where((Card card) => !dueIds.contains(card.id))
          .toList(growable: false)
        ..sort((Card a, Card b) {
          final DateTime? left = a.due;
          final DateTime? right = b.due;
          if (left == null && right == null) return a.id.compareTo(b.id);
          if (left == null) return 1;
          if (right == null) return -1;
          final int byDue = left.compareTo(right);
          return byDue != 0 ? byDue : a.id.compareTo(b.id);
        });

  return List<Card>.unmodifiable(
    shuffledBySeed(<Card>[...due, ...future], shuffleSeed),
  );
}

/// Карточки очереди, для которых режим вправе писать FSRS.
List<Card> fsrsCardsOf(List<Card> queue, {required DateTime now}) {
  return <Card>[
    for (final Card card in queue)
      if (isDueForStudy(card, now)) card,
  ];
}
