import 'dart:async';

import 'package:tezo/domain/cards/card.dart';
import 'package:tezo/domain/review/daily_limits.dart';
import 'package:tezo/domain/review/daily_usage_repository.dart';
import 'package:tezo/domain/review/practice_repository.dart';
import 'package:tezo/domain/review/review.dart';
import 'package:tezo/domain/review/review_repository.dart';
import 'package:tezo/domain/scheduling/scheduler.dart';

/// In-memory дневной расход лимитов для тестов без drift (ADR-019 §8).
class FakeDailyUsageRepository implements DailyUsageRepository {
  /// Создаёт фейк с расходом [usage] (по умолчанию — начало дня).
  FakeDailyUsageRepository({this.usage = DailyReviewUsage.empty});

  /// Расход дня, который вернёт [usageOnDay].
  DailyReviewUsage usage;

  /// Если задано — [usageOnDay] бросает это исключение.
  Object? error;

  /// Моменты, с которыми запрашивали расход дня.
  final List<DateTime> requestedAt = <DateTime>[];

  @override
  Future<DailyReviewUsage> usageOnDay(DateTime now) async {
    final Object? failure = error;
    if (failure != null) throw failure;
    requestedAt.add(now);
    return usage;
  }
}

/// Фейковый порт записи повторений для unit-тестов движка сессии.
///
/// In-memory журнал вызовов; токен undo строится из снимка карточки,
/// переданного в [previousCard] (тест задаёт его перед вызовом).
class FakeReviewRepository implements ReviewRepository {
  /// Снимок карточки, который вернётся в токене undo.
  Card? previousCard;

  /// Ошибка, бросаемая `recordReview`.
  Object? recordError;

  /// Если задано — `recordReview` ждёт завершения (проверка busy-состояния).
  Completer<void>? recordGate;

  /// Ошибка, бросаемая `undoReview`.
  Object? undoError;

  /// Если задано — `undoReview` ждёт завершения (проверка busy-состояния).
  Completer<void>? undoGate;

  /// Оценки в порядке вызовов.
  final List<Rating> ratings = <Rating>[];

  /// Id карточек в порядке вызовов.
  final List<String> cardIds = <String>[];

  /// Моменты повторений в порядке вызовов.
  final List<DateTime> reviewedAts = <DateTime>[];

  /// Новые состояния планировщика в порядке вызовов.
  final List<SchedulingCard> outcomes = <SchedulingCard>[];

  /// Режимы в порядке вызовов.
  final List<String> modes = <String>[];

  /// Замеры времени в порядке вызовов.
  final List<Duration?> elapsedTimes = <Duration?>[];

  /// Токены, переданные в undo.
  final List<ReviewUndo> undone = <ReviewUndo>[];

  int _logCounter = 0;

  @override
  Future<ReviewUndo> recordReview({
    required String cardId,
    required Rating rating,
    required DateTime reviewedAt,
    required SchedulingCard outcome,
    required String mode,
    Duration? elapsed,
  }) async {
    if (recordError != null) throw recordError!;
    final Completer<void>? gate = recordGate;
    if (gate != null) await gate.future;
    ratings.add(rating);
    cardIds.add(cardId);
    reviewedAts.add(reviewedAt);
    outcomes.add(outcome);
    modes.add(mode);
    elapsedTimes.add(elapsed);
    final Card? snapshot = previousCard;
    if (snapshot == null) {
      throw StateError('FakeReviewRepository.previousCard не задан');
    }
    return ReviewUndo(logId: 'log-${++_logCounter}', previousCard: snapshot);
  }

  @override
  Future<void> undoReview(ReviewUndo undo) async {
    if (undoError != null) throw undoError!;
    final Completer<void>? gate = undoGate;
    if (gate != null) await gate.future;
    undone.add(undo);
  }
}

/// Планировщик с журналом обращений: доказывает, что Scheduler не вызывается
/// в запрещённой фазе (SM-002), а не только что `due` случайно совпал.
class CountingScheduler implements Scheduler {
  /// Создаёт счётчик поверх настоящего FSRS (или другого планировщика).
  CountingScheduler({Scheduler? delegate})
    : _delegate = delegate ?? FsrsScheduler();

  final Scheduler _delegate;

  /// Id карточек, для которых запрошено применение оценки.
  final List<String> reviewedCardIds = <String>[];

  /// Сколько раз запрашивался прогноз интервалов.
  int previewCalls = 0;

  /// Сколько раз вызывался [review].
  int get reviewCalls => reviewedCardIds.length;

  @override
  Map<Rating, Duration> previewIntervals(SchedulingCard card, {DateTime? now}) {
    previewCalls++;
    return _delegate.previewIntervals(card, now: now);
  }

  @override
  ReviewOutcome review(SchedulingCard card, Rating rating, {DateTime? now}) {
    reviewedCardIds.add(card.cardId);
    return _delegate.review(card, rating, now: now);
  }
}

/// Фейковый порт тренировки (ADR-025) для widget-тестов без drift.
class FakePracticeRepository implements PracticeRepository {
  /// Ошибка, бросаемая `recordPractice`.
  Object? recordError;

  /// Если задано — `recordPractice` ждёт завершения (проверка busy-состояния).
  Completer<void>? recordGate;

  /// Ошибка, бросаемая `undoPractice`.
  Object? undoError;

  /// Если задано — `undoPractice` ждёт завершения (проверка busy-состояния).
  Completer<void>? undoGate;

  /// Оценки в порядке вызовов.
  final List<Rating> ratings = <Rating>[];

  /// Id карточек в порядке вызовов.
  final List<String> cardIds = <String>[];

  /// Моменты тренировок в порядке вызовов.
  final List<DateTime> reviewedAts = <DateTime>[];

  /// Замеры времени в порядке вызовов.
  final List<Duration?> elapsedTimes = <Duration?>[];

  /// Id удалённых записей (undo).
  final List<String> undoneLogIds = <String>[];

  /// Режимы записей в порядке вызовов (с 7.15).
  final List<String> modes = <String>[];

  /// Режимы, с которыми вызывали undo (с 7.15).
  final List<String> undoModes = <String>[];

  int _logCounter = 0;

  @override
  Future<String> recordPractice({
    required String cardId,
    required Rating rating,
    required DateTime reviewedAt,
    Duration? elapsed,
    String mode = 'practice',
  }) async {
    if (recordError != null) throw recordError!;
    final Completer<void>? gate = recordGate;
    if (gate != null) await gate.future;
    ratings.add(rating);
    cardIds.add(cardId);
    reviewedAts.add(reviewedAt);
    elapsedTimes.add(elapsed);
    modes.add(mode);
    return 'practice-log-${++_logCounter}';
  }

  @override
  Future<void> undoPractice(String logId, {String mode = 'practice'}) async {
    if (undoError != null) throw undoError!;
    final Completer<void>? gate = undoGate;
    if (gate != null) await gate.future;
    undoneLogIds.add(logId);
    undoModes.add(mode);
  }
}
