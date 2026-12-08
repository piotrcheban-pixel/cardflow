/// Расход дневных лимитов A6.6 из `review_logs` (ADR-019 §8, закрытие L45).
///
/// Схема БД не менялась: и «FSRS-событие vs тренировка», и «новая vs повторная»
/// выводятся из уже записанных полей журнала.
///
/// **Учёт дня — только настоящие FSRS-события.** Признак — заполненный
/// `scheduled_days`: единственный writer таких строк `DriftReviewRepository`
/// (`recordReview`) всегда пишет запланированный интервал
/// `(outcome.due - reviewedAt)` — и для новой карточки, и для due-карточки, и
/// при переходе в Learning/Relearning. Тренировка
/// (`DriftPracticeRepository`, ADR-025) пишет `mode` своего режима
/// (`practice`/`test`/`typing`/`true_false`), но `scheduled_days` и
/// `actual_days` оставляет NULL: расписание не менялось, значит и дневной лимит
/// расходоваться не должен (SM-003). Поэтому фильтр по `mode` избыточен:
/// тренировочную строку отличает отсутствие запланированного интервала, а не
/// имя режима — режимы Study (`test`/`typing`/`true_false`) пишут и настоящие
/// FSRS-записи, когда карточку пора повторять (ADR-032).
///
/// **«Новая vs повторная»** — только для FSRS-строк: `actual_days IS NULL`
/// значит, что карточка до этой оценки ещё ни разу не планировалась
/// (`fsrs_json` без `lastReview`); всё остальное — повторная. Такой признак
/// честно работает и для карточек с чужим состоянием без истории в этом
/// журнале (импорт колоды): они уже планировались — и считаются повторными.
/// Отдельного счётчика/столбца не нужно, один запрос читает строки нужного дня.
library;

import 'package:drift/drift.dart';

import 'package:tezo/data/db/app_database.dart';
import 'package:tezo/data/db/epoch.dart';
import 'package:tezo/domain/review/daily_limits.dart';
import 'package:tezo/domain/review/daily_usage_repository.dart';

/// Дневной расход оценок поверх существующих таблиц.
class DriftDailyUsageRepository implements DailyUsageRepository {
  /// Создаёт репозиторий поверх БД [db].
  DriftDailyUsageRepository(this.db);

  /// БД приложения.
  final AppDatabase db;

  @override
  Future<DailyReviewUsage> usageOnDay(DateTime now) async {
    final ({DateTime from, DateTime to}) day = DailyLimits.localDayUtc(now);
    // Тренировочные строки любого режима (practice/test/typing/true_false) не
    // имеют `scheduled_days` и в расход дня не входят: FSRS-расписание они не
    // меняли (ADR-025, SM-003).
    final QueryRow row = await db
        .customSelect(
          'SELECT COUNT(*) AS total, '
          'COALESCE(SUM(CASE WHEN actual_days IS NULL THEN 1 ELSE 0 END), 0) '
          'AS new_cards '
          'FROM review_logs '
          'WHERE reviewed_at >= ? AND reviewed_at < ? '
          'AND scheduled_days IS NOT NULL',
          variables: <Variable<Object>>[
            Variable<int>(toEpochMs(day.from)),
            Variable<int>(toEpochMs(day.to)),
          ],
        )
        .getSingle();
    final int total = row.read<int>('total');
    final int newCards = row.read<int>('new_cards');
    return DailyReviewUsage(newCards: newCards, repeats: total - newCards);
  }

  @override
  String toString() => 'DriftDailyUsageRepository(${db.hashCode})';
}
