import 'package:tezo/domain/scheduling/rating.dart';
import 'package:tezo/domain/session/session_origin.dart';

/// Сценарий завершения review-сессии (REDESIGN-13).
enum SessionCompletionKind {
  /// Классика: все карточки оценены.
  classic,

  /// Классика: истёк бюджет минут.
  timedOut,

  /// Тренировка: все карточки пройдены.
  practice,

  /// Лента: достигнут конец.
  feedEnd,

  /// Лента: истёк бюджет минут.
  feedTimeUp,
}

/// Источник сессии для completion — доменный [SessionOrigin] (REDESIGN-28).
///
/// Навигация всегда остаётся `context.pop()`; origin определяет только текст
/// CTA. Историческое имя сохранено для существующих completion-вызовов и
/// инструментов рендера; канонический тип и значения — [SessionOrigin].
typedef SessionCompletionOrigin = SessionOrigin;

/// Разбивка оценок классической сессии.
///
/// Значения считаются только из локальной истории экрана; это не новый
/// источник данных и не запись в БД.
class SessionRatingCounts {
  /// Создаёт разбивку; все значения неотрицательные.
  const SessionRatingCounts({
    this.again = 0,
    this.hard = 0,
    this.good = 0,
    this.easy = 0,
  }) : assert(again >= 0),
       assert(hard >= 0),
       assert(good >= 0),
       assert(easy >= 0);

  /// Считает разбивку из истории оценок.
  factory SessionRatingCounts.fromRatings(Iterable<Rating> ratings) {
    int again = 0;
    int hard = 0;
    int good = 0;
    int easy = 0;
    for (final Rating rating in ratings) {
      if (rating == Rating.again) {
        again++;
      } else if (rating == Rating.hard) {
        hard++;
      } else if (rating == Rating.good) {
        good++;
      } else {
        easy++;
      }
    }
    return SessionRatingCounts(
      again: again,
      hard: hard,
      good: good,
      easy: easy,
    );
  }

  /// «Не знаю».
  final int again;

  /// «Затрудняюсь».
  final int hard;

  /// «Знаю».
  final int good;

  /// «Легко».
  final int easy;

  /// Все оценки.
  int get total => again + hard + good + easy;

  /// Уверенно вспомнили: Good + Easy.
  int get confident => good + easy;

  /// Сложные: Again + Hard.
  int get difficult => again + hard;

  /// Уверенность в процентах; `null` при отсутствии оценок.
  int? get confidentPercent {
    final int count = total;
    if (count == 0) return null;
    return (confident * 100 / count).round().clamp(0, 100);
  }
}

/// Неизменяемая UI-модель завершения. Наборы данных сценариев не смешиваются.
sealed class SessionCompletionData {
  /// Создаёт данные сценария.
  const SessionCompletionData({required this.origin});

  /// Источник сессии.
  final SessionOrigin origin;

  /// Тип сценария.
  SessionCompletionKind get kind;
}

/// Классика: все карточки оценены.
class ClassicCompletion extends SessionCompletionData {
  /// Создаёт итог завершённой классической сессии.
  const ClassicCompletion({
    required this.ratedCount,
    required this.totalCount,
    required this.ratingCounts,
    required this.elapsed,
    required super.origin,
    this.repeatCount = 0,
  }) : assert(ratedCount >= 0),
       assert(totalCount >= 0),
       assert(ratedCount <= totalCount),
       assert(repeatCount >= 0),
       super();

  /// Сколько карточек оценено.
  final int ratedCount;

  /// Сколько карточек было в сессии.
  final int totalCount;

  /// Разбивка по оценкам.
  final SessionRatingCounts ratingCounts;

  /// Зафиксированная длительность сессии.
  final Duration elapsed;

  /// Сколько повторов Learning/Relearning оценено в сессии (SM-007).
  ///
  /// Учитывается отдельно от основного прохода: повторные шаги не увеличивают
  /// [ratedCount] и не искажают прогресс основного набора.
  final int repeatCount;

  /// Доля «уверенно»; `null` без оценок.
  int? get confidencePercent => ratingCounts.confidentPercent;

  @override
  SessionCompletionKind get kind => SessionCompletionKind.classic;
}

/// Классика: истёк лимит минут.
class ClassicTimeUpCompletion extends SessionCompletionData {
  /// Создаёт итог сессии, завершённой по времени.
  const ClassicTimeUpCompletion({
    required this.ratedCount,
    required this.totalCount,
    required this.ratingCounts,
    required this.elapsed,
    required super.origin,
    this.repeatCount = 0,
  }) : assert(ratedCount >= 0),
       assert(totalCount >= 0),
       assert(ratedCount <= totalCount),
       assert(repeatCount >= 0),
       super();

  /// Сколько карточек оценено.
  final int ratedCount;

  /// Сколько карточек было в плане.
  final int totalCount;

  /// Разбивка по оценкам.
  final SessionRatingCounts ratingCounts;

  /// Зафиксированная длительность.
  final Duration elapsed;

  /// Сколько повторов Learning/Relearning оценено (SM-007).
  final int repeatCount;

  /// Осталось непройденных карточек.
  int get remainingCount => (totalCount - ratedCount).clamp(0, totalCount);

  /// Доля пройденного плана; `null`, если плана нет.
  ///
  /// Производное значение, не новый источник и не запись в БД. В Feed Time Up
  /// не используется.
  int? get planProgressPercent {
    if (totalCount <= 0) return null;
    return (ratedCount * 100 / totalCount).round().clamp(0, 100);
  }

  /// Доля «уверенно»; `null` без оценок.
  int? get confidencePercent => ratingCounts.confidentPercent;

  @override
  SessionCompletionKind get kind => SessionCompletionKind.timedOut;
}

/// Тренировка: все карточки пройдены.
class PracticeCompletion extends SessionCompletionData {
  /// Создаёт итог тренировки.
  const PracticeCompletion({
    required this.ratedCount,
    required this.totalCount,
    required super.origin,
  }) : assert(ratedCount >= 0),
       assert(totalCount >= 0),
       assert(ratedCount <= totalCount),
       super();

  /// Сколько карточек пройдено.
  final int ratedCount;

  /// Сколько карточек было в тренировке.
  final int totalCount;

  @override
  SessionCompletionKind get kind => SessionCompletionKind.practice;
}

/// Лента: достигнут конец.
class FeedEndCompletion extends SessionCompletionData {
  /// Создаёт итог конца ленты.
  const FeedEndCompletion({required this.totalCount, required super.origin})
    : assert(totalCount > 0),
      super();

  /// Сколько карточек в ленте.
  final int totalCount;

  @override
  SessionCompletionKind get kind => SessionCompletionKind.feedEnd;
}

/// Лента: истёк лимит минут.
class FeedTimeUpCompletion extends SessionCompletionData {
  /// Создаёт итог ленты, завершённой по времени.
  const FeedTimeUpCompletion({
    required this.currentPosition,
    required this.totalCount,
    required super.origin,
  }) : assert(totalCount > 0),
       assert(currentPosition >= 1),
       assert(currentPosition <= totalCount),
       super();

  /// Позиция текущей карточки, 1-based. Это не число просмотров.
  final int currentPosition;

  /// Всего карточек в ленте.
  final int totalCount;

  @override
  SessionCompletionKind get kind => SessionCompletionKind.feedTimeUp;
}

/// Форматирует длительность для метрики: `4:12`, `1:04:12`.
String formatSessionDuration(Duration duration) {
  final int totalSeconds = duration.inSeconds.clamp(0, 359999);
  final int hours = totalSeconds ~/ 3600;
  final int minutes = (totalSeconds % 3600) ~/ 60;
  final int seconds = totalSeconds % 60;
  if (hours > 0) {
    return '$hours:${minutes.toString().padLeft(2, '0')}:'
        '${seconds.toString().padLeft(2, '0')}';
  }
  return '$minutes:${seconds.toString().padLeft(2, '0')}';
}
