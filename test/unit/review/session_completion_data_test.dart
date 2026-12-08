import 'package:flutter_test/flutter_test.dart';

import 'package:tezo/domain/scheduling/rating.dart';
import 'package:tezo/ui/review/completion/session_completion_data.dart';

void main() {
  group('SessionRatingCounts', () {
    test('считает разбивку и производные значения', () {
      final SessionRatingCounts counts = SessionRatingCounts.fromRatings(
        <Rating>[
          Rating.again,
          Rating.again,
          Rating.again,
          Rating.hard,
          Rating.hard,
          Rating.good,
          Rating.good,
          Rating.good,
          Rating.good,
          Rating.good,
          Rating.easy,
          Rating.easy,
        ],
      );

      expect(counts.again, 3);
      expect(counts.hard, 2);
      expect(counts.good, 5);
      expect(counts.easy, 2);
      expect(counts.total, 12);
      expect(counts.confident, 7);
      expect(counts.difficult, 5);
      expect(counts.confidentPercent, 58);
    });

    test('без оценок процент отсутствует', () {
      expect(const SessionRatingCounts().confidentPercent, isNull);
    });
  });

  group('ClassicTimeUpCompletion', () {
    test('считает remaining и planProgressPercent', () {
      const ClassicTimeUpCompletion data = ClassicTimeUpCompletion(
        ratedCount: 7,
        totalCount: 20,
        ratingCounts: SessionRatingCounts(again: 2, hard: 1, good: 3, easy: 1),
        elapsed: Duration(minutes: 3),
        origin: SessionCompletionOrigin.constructor,
      );

      expect(data.remainingCount, 13);
      expect(data.planProgressPercent, 35);
    });

    test('0% и 100% допустимы', () {
      const ClassicTimeUpCompletion zero = ClassicTimeUpCompletion(
        ratedCount: 0,
        totalCount: 4,
        ratingCounts: SessionRatingCounts(),
        elapsed: Duration.zero,
        origin: SessionCompletionOrigin.deck,
      );
      const ClassicTimeUpCompletion full = ClassicTimeUpCompletion(
        ratedCount: 4,
        totalCount: 4,
        ratingCounts: SessionRatingCounts(good: 4),
        elapsed: Duration.zero,
        origin: SessionCompletionOrigin.deck,
      );

      expect(zero.planProgressPercent, 0);
      expect(zero.remainingCount, 4);
      expect(full.planProgressPercent, 100);
      expect(full.remainingCount, 0);
    });

    test('totalCount = 0 не вычисляет процент', () {
      const ClassicTimeUpCompletion data = ClassicTimeUpCompletion(
        ratedCount: 0,
        totalCount: 0,
        ratingCounts: SessionRatingCounts(),
        elapsed: Duration.zero,
        origin: SessionCompletionOrigin.deck,
      );

      expect(data.planProgressPercent, isNull);
    });
  });

  test('FeedTimeUpCompletion хранит позицию, а не просмотры', () {
    const FeedTimeUpCompletion data = FeedTimeUpCompletion(
      currentPosition: 3,
      totalCount: 9,
      origin: SessionCompletionOrigin.deck,
    );

    expect(data.currentPosition, 3);
    expect(data.totalCount, 9);
    expect(data.kind, SessionCompletionKind.feedTimeUp);
  });

  test('форматирует длительность для метрики', () {
    expect(formatSessionDuration(Duration.zero), '0:00');
    expect(formatSessionDuration(const Duration(seconds: 42)), '0:42');
    expect(
      formatSessionDuration(const Duration(minutes: 4, seconds: 12)),
      '4:12',
    );
    expect(
      formatSessionDuration(const Duration(hours: 1, seconds: 3)),
      '1:00:03',
    );
  });
}
