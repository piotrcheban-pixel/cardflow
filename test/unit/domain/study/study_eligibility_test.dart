// RM-01 · Study eligibility: приостановленная карточка не становится заданием
// Тест/Ввод/Верно-Неверно, а FSRS-политика (due/new/future-due) не меняется.
//
// Часть сценариев контракта (очередь уже исключает suspended) проходит на
// текущей реализации — это зафиксировано в отчёте RM-01 как «контракт уже
// соблюдался»; ниже они остаются регрессионными.
library;

import 'package:flutter_test/flutter_test.dart';

import 'package:tezo/domain/cards/card.dart';
import 'package:tezo/domain/study/study_fsrs_policy.dart';
import 'package:tezo/domain/study/study_queue.dart';

/// Очередь и политика FSRS новых режимов (7.15).
void main() {
  final DateTime now = DateTime.utc(2026, 12, 6, 12);

  Card card(
    String id, {
    CardState state = CardState.newCard,
    DateTime? due,
    bool suspended = false,
    DateTime? buriedUntil,
    String? fsrsJson,
  }) {
    return Card(
      id: id,
      deckId: 'deck-1',
      front: 'Вопрос $id',
      back: 'Ответ $id',
      cardType: CardType.basic,
      state: state,
      due: due,
      suspended: suspended,
      buriedUntil: buriedUntil,
      fsrsJson: fsrsJson,
      createdAt: DateTime.utc(2026, 11, 1),
      updatedAt: DateTime.utc(2026, 11, 1),
    );
  }

  group('Study eligibility · целевые карточки (RM-01)', () {
    test('1. обычная карточка доступна для Study', () {
      final Card active = card('active');

      expect(buildStudyQueue(<Card>[active], now: now), <Card>[active]);
    });

    test('2. suspended-карточка не доступна для Study', () {
      final Card suspended = card('suspended', suspended: true);

      expect(
        buildStudyQueue(<Card>[suspended], now: now),
        isEmpty,
        reason: 'приостановленная карточка не становится заданием',
      );
    });

    test('3. смешанный список содержит только допустимые карточки', () {
      final Card due = card(
        'due',
        state: CardState.review,
        due: now.subtract(const Duration(hours: 1)),
      );
      final Card fresh = card('new');
      final Card future = card(
        'future',
        state: CardState.review,
        due: now.add(const Duration(days: 2)),
      );

      final List<Card> queue = buildStudyQueue(<Card>[
        due,
        card('suspended-new', suspended: true),
        fresh,
        card(
          'suspended-due',
          state: CardState.review,
          due: now.subtract(const Duration(hours: 1)),
          suspended: true,
        ),
        future,
        card('buried', buriedUntil: now.add(const Duration(hours: 1))),
      ], now: now);

      expect(queue.map((Card item) => item.id), <String>[
        'due',
        'new',
        'future',
      ]);
    });

    test('4. пустой список обрабатывается корректно', () {
      expect(buildStudyQueue(const <Card>[], now: now), isEmpty);
    });

    test('5. все карточки suspended — доступных нет', () {
      final List<Card> cards = <Card>[
        for (var index = 0; index < 5; index++)
          card('suspended-$index', suspended: true),
      ];

      expect(buildStudyQueue(cards, now: now), isEmpty);
    });

    test('6. due и new определяются по прежней FSRS-политике', () {
      final Card due = card(
        'due',
        state: CardState.review,
        due: now.subtract(const Duration(minutes: 1)),
      );
      final Card dueNow = card('due-now', state: CardState.review, due: now);
      final Card fresh = card('new');

      final List<Card> queue = buildStudyQueue(<Card>[
        fresh,
        due,
        dueNow,
      ], now: now);
      final Set<String> ids = <String>{for (final Card item in queue) item.id};

      expect(ids, <String>{'new', 'due', 'due-now'});
      expect(isDueForStudy(due, now), isTrue);
      expect(isDueForStudy(dueNow, now), isTrue, reason: 'due == now доступен');
      expect(isDueForStudy(fresh, now), isTrue);
      expect(
        shouldWriteFsrs(due, now, modeSupportsFsrs: true),
        isTrue,
        reason: 'FSRS-eligibility не менялась',
      );
      expect(
        shouldWriteFsrs(fresh, now, modeSupportsFsrs: true),
        isTrue,
        reason: 'первая оценка новой карточки создаёт расписание',
      );
    });

    test('7. future-due не становится FSRS-доступным из-за фильтра', () {
      final Card future = card(
        'future',
        state: CardState.review,
        due: now.add(const Duration(days: 1)),
      );

      final List<Card> queue = buildStudyQueue(<Card>[future], now: now);

      expect(queue.map((Card item) => item.id), <String>[
        'future',
      ], reason: 'future-due остаётся тренировочной карточкой в очереди');
      expect(
        isDueForStudy(future, now),
        isFalse,
        reason: 'semantic FSRS не подменяется фильтром suspended',
      );
      expect(shouldWriteFsrs(future, now, modeSupportsFsrs: true), isFalse);
    });

    test('8. suspended не меняет FSRS-состояние и due', () {
      final DateTime due = now.subtract(const Duration(days: 3));
      final Card suspended = card(
        'suspended',
        state: CardState.review,
        due: due,
        suspended: true,
        fsrsJson: '{"stability":10}',
      );

      final List<Card> queue = buildStudyQueue(<Card>[suspended], now: now);

      expect(queue, isEmpty);
      expect(suspended.state, CardState.review);
      expect(suspended.due, due);
      expect(suspended.fsrsJson, '{"stability":10}');
      expect(suspended.suspended, isTrue);
      expect(
        isDueForStudy(suspended, now),
        isTrue,
        reason: 'due карточки не зависит от suspended: его решает очередь',
      );
    });
  });

  group('Study eligibility · boundary (RM-01)', () {
    test('buried с прошедшей границей снова доступен', () {
      final Card cardBuried = card(
        'unburied',
        buriedUntil: now.subtract(const Duration(minutes: 1)),
      );

      expect(buildStudyQueue(<Card>[cardBuried], now: now), <Card>[cardBuried]);
    });

    test('buried ровно на now доступен (граница — isAfter)', () {
      final Card cardBuried = card('boundary', buriedUntil: now);

      expect(buildStudyQueue(<Card>[cardBuried], now: now), <Card>[cardBuried]);
    });
  });

  group('Study eligibility · общий предикат (RM-01)', () {
    test('предикат различает suspended и FSRS-условия', () {
      final Card active = card('active');
      final Card suspended = card('suspended', suspended: true);
      final Card buried = card(
        'buried',
        buriedUntil: now.add(const Duration(hours: 1)),
      );
      final Card fresh = card('fresh');

      expect(isStudyEligible(active, now), isTrue);
      expect(isStudyEligible(suspended, now), isFalse);
      expect(isStudyEligible(buried, now), isFalse);
      expect(
        isStudyEligible(fresh, now),
        isTrue,
        reason: 'новая карточка допустима без FSRS-проверок',
      );
    });

    test(
      'studyEligibleCards сохраняет порядок и отбрасывает только скрытые',
      () {
        final List<Card> mixed = <Card>[
          card('c'),
          card('s', suspended: true),
          card('a'),
          card('b', buriedUntil: now.add(const Duration(hours: 2))),
          card('n'),
        ];

        expect(
          studyEligibleCards(mixed, now: now).map((Card item) => item.id),
          <String>['c', 'a', 'n'],
        );
        expect(studyEligibleCards(const <Card>[], now: now), isEmpty);
        expect(
          studyEligibleCards(<Card>[
            card('s1', suspended: true),
            card('s2', suspended: true),
          ], now: now),
          isEmpty,
        );
      },
    );

    test('предикат не меняет ни одно поле карточки', () {
      final Card suspended = card(
        'suspended',
        state: CardState.review,
        due: now.subtract(const Duration(days: 1)),
        suspended: true,
        fsrsJson: '{"stability":7}',
      );

      studyEligibleCards(<Card>[suspended], now: now);

      expect(suspended.state, CardState.review);
      expect(suspended.due, now.subtract(const Duration(days: 1)));
      expect(suspended.fsrsJson, '{"stability":7}');
      expect(suspended.suspended, isTrue);
    });
  });
}
