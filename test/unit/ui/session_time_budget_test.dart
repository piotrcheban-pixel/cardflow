import 'package:flutter_test/flutter_test.dart';

import 'package:tezo/ui/review/session_time_budget.dart';

/// RM-02: контракт Time Budget Classic — абсолютный срок от старта сессии
/// (ADR-082). Модель не знает об оценках/БД: она только отвечает, сколько
/// осталось и наступил ли срок, по часам экрана.
void main() {
  final DateTime start = DateTime.utc(2026, 12, 6, 12);
  const Duration twoMinutes = Duration(minutes: 2);

  SessionTimeBudget budget([Duration? limit = twoMinutes]) =>
      SessionTimeBudget(startedAt: start, limit: limit);

  group('SessionTimeBudget: срок и остаток', () {
    test(
      'срок = начало + исходная длительность; в начале сессии — полный лимит',
      () {
        final SessionTimeBudget time = budget();

        expect(time.isLimited, isTrue);
        expect(time.limit, twoMinutes);
        expect(time.deadline, start.add(twoMinutes));
        expect(time.remainingAt(start), twoMinutes);
        expect(time.isExpiredAt(start), isFalse);
        expect(time.elapsedAt(start), Duration.zero);
      },
    );

    test('исходная длительность и срок не зависят от текущего момента', () {
      final SessionTimeBudget time = budget();
      final DateTime deadline = time.deadline!;
      final List<DateTime> moments = <DateTime>[
        start,
        start.add(const Duration(seconds: 1)),
        start.add(const Duration(seconds: 30)),
        start.add(const Duration(minutes: 1)),
        start.add(const Duration(minutes: 1, seconds: 59)),
      ];

      for (final DateTime now in moments) {
        expect(time.deadline, deadline, reason: 'срок неизменен: $now');
        expect(time.limit, twoMinutes, reason: 'лимит неизменен: $now');
        expect(
          time.remainingAt(now),
          twoMinutes - now.difference(start),
          reason: 'остаток = срок − сейчас: $now',
        );
      }
    });

    test('Undo-подобный пересчёт: остаток только уменьшается, срок тот же', () {
      final SessionTimeBudget time = budget();
      final DateTime deadline = time.deadline!;

      // «Прошло 90 секунд, пользователь отменил оценку» — бюджет не выдаётся
      // заново: остаток считается от того же срока.
      final Duration remaining = time.remainingAt(
        start.add(const Duration(seconds: 90)),
      )!;
      expect(remaining, const Duration(seconds: 30));
      expect(time.deadline, deadline);
      expect(time.isExpiredAt(start.add(const Duration(seconds: 90))), isFalse);

      // «Прошло 119 секунд» — ещё не истёк, «прошло 120» — истёк.
      expect(
        time.remainingAt(start.add(const Duration(seconds: 119))),
        const Duration(seconds: 1),
      );
      expect(
        time.isExpiredAt(start.add(const Duration(seconds: 119))),
        isFalse,
      );
      expect(time.isExpiredAt(start.add(const Duration(seconds: 120))), isTrue);
    });

    test('границы: now < deadline, now == deadline, now > deadline', () {
      final DateTime deadline = start.add(twoMinutes);

      expect(budget().remainingAt(deadline), Duration.zero);
      expect(budget().isExpiredAt(deadline), isTrue, reason: 'now == deadline');
      expect(
        budget().remainingAt(deadline.add(const Duration(seconds: 1))),
        Duration.zero,
      );
      expect(
        budget().isExpiredAt(deadline.add(const Duration(hours: 3))),
        isTrue,
        reason: 'now > deadline',
      );
      expect(
        budget().isExpiredAt(deadline.subtract(const Duration(seconds: 1))),
        isFalse,
        reason: 'now < deadline',
      );
    });

    test('остаток не отрицательный после срока', () {
      final Duration? remaining = budget().remainingAt(
        start.add(const Duration(days: 1)),
      );

      expect(remaining, Duration.zero);
      expect(remaining!.isNegative, isFalse);
    });

    test('обратный перевод часов не увеличивает бюджет сверх исходного', () {
      final SessionTimeBudget time = budget();

      expect(
        time.remainingAt(start.subtract(const Duration(minutes: 1))),
        twoMinutes,
      );
      expect(
        time.remainingAt(start.subtract(const Duration(days: 1))),
        twoMinutes,
      );
      expect(
        time.elapsedAt(start.subtract(const Duration(minutes: 1))),
        Duration.zero,
        reason: 'отрицательного прошедшего времени не бывает',
      );
    });

    test('нулевой бюджет истёк уже в момент старта', () {
      final SessionTimeBudget time = budget(Duration.zero);

      expect(time.isLimited, isTrue);
      expect(time.deadline, start);
      expect(time.remainingAt(start), Duration.zero);
      expect(time.isExpiredAt(start), isTrue);
    });
  });

  group('SessionTimeBudget: сессия без лимита', () {
    test('нет срока, остатка и Time Up; прошедшее время считается', () {
      final SessionTimeBudget time = budget(null);

      expect(time.isLimited, isFalse);
      expect(time.limit, isNull);
      expect(time.deadline, isNull);
      expect(time.remainingAt(start), isNull);
      expect(time.isExpiredAt(start), isFalse);
      expect(
        time.isExpiredAt(start.add(const Duration(days: 7))),
        isFalse,
        reason: 'без бюджета сессия по времени не завершается',
      );
      expect(
        time.elapsedAt(start.add(const Duration(minutes: 5))),
        const Duration(minutes: 5),
      );
    });
  });

  group('SessionTimeBudget: часовой пояс и валидация', () {
    test('локальная запись того же мгновения даёт тот же остаток', () {
      final DateTime localNow = start
          .add(const Duration(seconds: 30))
          .toLocal();

      expect(budget().remainingAt(localNow), const Duration(seconds: 90));
      expect(
        budget().isExpiredAt(start.add(twoMinutes).toLocal()),
        isTrue,
        reason: 'сравнение мгновений, а не строк',
      );
    });

    test('отрицательный бюджет запрещён', () {
      expect(
        () => SessionTimeBudget(
          startedAt: start,
          limit: const Duration(seconds: -1),
        ),
        throwsA(isA<AssertionError>()),
      );
    });
  });
}
