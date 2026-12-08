import 'package:drift/drift.dart' hide isNull;
import 'package:flutter_test/flutter_test.dart';

import 'package:tezo/data/db/app_database.dart';
import 'package:tezo/data/db/epoch.dart';
import 'package:tezo/data/review/drift_daily_usage_repository.dart';
import 'package:tezo/domain/review/daily_limits.dart';

/// Расход дневных лимитов из `review_logs` (ADR-019 §8, закрытие L45).
///
/// Реальная drift-БД в памяти: проверяется SQL вывода «новые vs повторные» по
/// истории журнала — без нового столбца и без миграции. «Новая» — запись без
/// предыдущего планирования (`actual_days IS NULL`), «повторная» — все прочие.
///
/// С SM-003 день расходуют только **реальные FSRS-события**: строка, у которой
/// есть `scheduled_days` (единственный writer — `DriftReviewRepository`).
/// Тренировочные строки любых режимов (`practice`, `test`, `typing`,
/// `true_false` — `DriftPracticeRepository`) расписание не меняли и лимит не
/// расходуют.
void main() {
  late AppDatabase db;
  late DriftDailyUsageRepository repository;
  final DateTime now = DateTime(2026, 11, 14, 12);
  late ({DateTime from, DateTime to}) day;

  setUp(() {
    db = AppDatabase.inMemory();
    repository = DriftDailyUsageRepository(db);
    day = DailyLimits.localDayUtc(now);
  });

  tearDown(() async {
    await db.close();
  });

  /// Пишет строку журнала так, как её пишет production-код.
  ///
  /// [scheduledDays] — запланированный интервал: `DriftReviewRepository`
  /// (`recordReview`) пишет его **всегда**, в том числе для новой карточки
  /// (`test/unit/data/review/review_repository_test.dart`). `null` — строка
  /// тренировки: `DriftPracticeRepository` (`recordPractice`) не пишет
  /// `scheduled_days`/`actual_days` ни в одном режиме (ADR-025).
  ///
  /// [actualDays] — `null` для ввода новой карточки, число для повторной
  /// (ровно так считает `recordReview` от `fsrs_json.lastReview`).
  Future<void> seedLog({
    required String id,
    required String cardId,
    required DateTime at,
    double? scheduledDays = 1,
    double? actualDays,
    int rating = 3,
    String mode = 'classic',
  }) {
    return db
        .into(db.reviewLogs)
        .insert(
          ReviewLogsCompanion.insert(
            id: id,
            cardId: cardId,
            rating: rating,
            reviewedAt: toEpochMs(at),
            mode: mode,
            scheduledDays: Value<double?>(scheduledDays),
            actualDays: Value<double?>(actualDays),
          ),
        );
  }

  /// Тренировочная строка нового режима: `mode` режима, но без FSRS-полей
  /// (`DriftPracticeRepository.recordPractice`, SM-003).
  Future<void> seedTraining({
    required String id,
    required String cardId,
    required String mode,
    required DateTime at,
    double? actualDays,
  }) => seedLog(
    id: id,
    cardId: cardId,
    mode: mode,
    at: at,
    scheduledDays: null,
    actualDays: actualDays,
  );

  Future<DailyReviewUsage> usageToday() => repository.usageOnDay(now);

  test('пустой журнал — нулевой расход', () async {
    expect(await usageToday(), DailyReviewUsage.empty);
  });

  test(
    'новые — записи без предыдущего планирования, остальные повторные',
    () async {
      // card-a: повторения (уже планировалась вчера и сегодня).
      await seedLog(
        id: 'l1',
        cardId: 'card-a',
        at: day.from.subtract(const Duration(hours: 3)),
        actualDays: 10,
      );
      await seedLog(
        id: 'l2',
        cardId: 'card-a',
        at: day.from.add(const Duration(hours: 1)),
        actualDays: 1,
      );
      // card-b: введена сегодня (actual_days = null), затем ещё повторение.
      await seedLog(
        id: 'l3',
        cardId: 'card-b',
        at: day.from.add(const Duration(hours: 2)),
      );
      await seedLog(
        id: 'l4',
        cardId: 'card-b',
        at: day.from.add(const Duration(hours: 4)),
        actualDays: 0.01,
      );
      // card-c: введена сегодня один раз.
      await seedLog(
        id: 'l5',
        cardId: 'card-c',
        at: day.from.add(const Duration(hours: 5)),
      );

      final DailyReviewUsage usage = await usageToday();
      expect(usage.newCards, 2, reason: 'card-b и card-c введены сегодня');
      expect(usage.repeats, 2, reason: 'card-a и второе повторение card-b');
      expect(usage.total, 4, reason: 'всего 4 оценки в журнале за день');
    },
  );

  test('карточка с чужим состоянием (импорт) — повторная, а не новая', () async {
    // Импортированные карточки приходят с `fsrs_json` и `last_review`, поэтому
    // `recordReview` пишет им actual_days; лимит новых они не расходуют.
    await seedLog(
      id: 'l1',
      cardId: 'imported-card',
      at: day.from.add(const Duration(hours: 1)),
      actualDays: 42,
    );

    final DailyReviewUsage usage = await usageToday();
    expect(usage.newCards, 0);
    expect(usage.repeats, 1);
  });

  test('вчерашние оценки не расходуют сегодняшний лимит', () async {
    await seedLog(
      id: 'l1',
      cardId: 'card-a',
      at: day.from.subtract(const Duration(hours: 1)),
    );
    await seedLog(
      id: 'l2',
      cardId: 'card-b',
      at: day.from.subtract(const Duration(days: 30)),
    );

    expect(await usageToday(), DailyReviewUsage.empty);
  });

  test('границы дня: from включён, to исключён', () async {
    await seedLog(id: 'start', cardId: 'card-a', at: day.from);
    await seedLog(id: 'end', cardId: 'card-b', at: day.to);

    final DailyReviewUsage usage = await usageToday();
    expect(
      usage.total,
      1,
      reason: 'оценка ровно в to относится к следующему дню',
    );
    expect(usage.newCards, 1);
  });

  test('колода не важна: лимиты общие на приложение', () async {
    // В журнале нет deck_id; расход дня считается по всем карточкам.
    await seedLog(
      id: 'l1',
      cardId: 'deck-1-card',
      at: day.from.add(const Duration(hours: 1)),
    );
    await seedLog(
      id: 'l2',
      cardId: 'deck-2-card',
      at: day.from.add(const Duration(hours: 2)),
    );

    final DailyReviewUsage usage = await usageToday();
    expect(usage.newCards, 2);
    expect(usage.repeats, 0);
  });

  test('удаление лога (undo) уменьшает расход дня', () async {
    await seedLog(
      id: 'l1',
      cardId: 'card-a',
      at: day.from.add(const Duration(hours: 1)),
    );
    expect((await usageToday()).newCards, 1);

    await (db.delete(db.reviewLogs)..where((t) => t.id.equals('l1'))).go();
    expect(await usageToday(), DailyReviewUsage.empty);
  });

  // Итерация 7.11, ADR-025: тренировка не расходует дневной лимит.
  test('записи mode=practice не расходуют дневной лимит', () async {
    await seedLog(
      id: 'l1',
      cardId: 'card-a',
      at: day.from.add(const Duration(hours: 1)),
    );
    await db
        .into(db.reviewLogs)
        .insert(
          ReviewLogsCompanion.insert(
            id: 'practice-1',
            cardId: 'card-b',
            rating: 4,
            reviewedAt: toEpochMs(day.from.add(const Duration(hours: 2))),
            mode: 'practice',
          ),
        );
    await db
        .into(db.reviewLogs)
        .insert(
          ReviewLogsCompanion.insert(
            id: 'practice-2',
            cardId: 'card-c',
            rating: 1,
            reviewedAt: toEpochMs(day.from.add(const Duration(hours: 3))),
            mode: 'practice',
          ),
        );

    final DailyReviewUsage usage = await usageToday();
    expect(usage.newCards, 1, reason: 'только классическая оценка');
    expect(usage.repeats, 0);
    expect(usage.total, 1);
  });

  // SM-003: тренировочные строки новых режимов идут через тот же журнал, но со
  // своим `mode` (`test`/`typing`/`true_false`) и без FSRS-полей. Расписание не
  // менялось — дневной лимит расходоваться не должен.
  group('SM-003: тренировочные строки Test/Typing/TrueFalse', () {
    test('mode=test без scheduled_days не увеличивает новые', () async {
      await seedTraining(
        id: 'test-1',
        cardId: 'card-a',
        mode: 'test',
        at: day.from.add(const Duration(hours: 1)),
      );

      final DailyReviewUsage usage = await usageToday();
      expect(
        usage.newCards,
        0,
        reason: 'тренировка в Тесте не вводит карточку в FSRS',
      );
      expect(usage.repeats, 0);
      expect(usage, DailyReviewUsage.empty);
    });

    test('mode=typing без scheduled_days не увеличивает новые', () async {
      await seedTraining(
        id: 'typing-1',
        cardId: 'card-a',
        mode: 'typing',
        at: day.from.add(const Duration(hours: 1)),
      );

      final DailyReviewUsage usage = await usageToday();
      expect(usage.newCards, 0, reason: 'Ввод ответа — тренировка');
      expect(usage.repeats, 0);
      expect(usage, DailyReviewUsage.empty);
    });

    test('mode=true_false без scheduled_days не увеличивает новые', () async {
      await seedTraining(
        id: 'true-false-1',
        cardId: 'card-a',
        mode: 'true_false',
        at: day.from.add(const Duration(hours: 1)),
      );

      final DailyReviewUsage usage = await usageToday();
      expect(usage.newCards, 0, reason: 'Верно/Неверно — тренировка');
      expect(usage.repeats, 0);
      expect(usage, DailyReviewUsage.empty);
    });

    test('количество тренировочных записей не расходует лимит', () async {
      const List<String> modes = <String>[
        'test',
        'typing',
        'true_false',
        'practice',
        'test',
        'typing',
      ];
      for (int index = 0; index < modes.length; index++) {
        await seedTraining(
          id: 'training-$index',
          cardId: 'card-$index',
          mode: modes[index],
          at: day.from.add(Duration(hours: index + 1)),
        );
      }

      expect(
        await usageToday(),
        DailyReviewUsage.empty,
        reason: 'ни одна тренировочная строка не является FSRS-событием',
      );
    });

    test('смешанная история: тренировки не меняют счётчики FSRS', () async {
      // Реальные FSRS-события дня: ввод новой карточки и повторение due.
      await seedLog(
        id: 'fsrs-new',
        cardId: 'card-new',
        at: day.from.add(const Duration(hours: 1)),
      );
      await seedLog(
        id: 'fsrs-repeat',
        cardId: 'card-due',
        at: day.from.add(const Duration(hours: 2)),
        actualDays: 3,
      );
      // Тренировки тех же суток — в разных режимах.
      await seedTraining(
        id: 'train-test',
        cardId: 'card-new',
        mode: 'test',
        at: day.from.add(const Duration(hours: 3)),
      );
      await seedTraining(
        id: 'train-typing',
        cardId: 'card-due',
        mode: 'typing',
        at: day.from.add(const Duration(hours: 4)),
      );
      await seedTraining(
        id: 'train-true-false',
        cardId: 'card-due',
        mode: 'true_false',
        at: day.from.add(const Duration(hours: 5)),
      );
      await seedTraining(
        id: 'train-practice',
        cardId: 'card-due',
        mode: 'practice',
        at: day.from.add(const Duration(hours: 6)),
      );

      final DailyReviewUsage usage = await usageToday();
      expect(usage.newCards, 1, reason: 'только fsrs-new ввела карточку');
      expect(usage.repeats, 1, reason: 'только fsrs-repeat — повторение');
      expect(usage.total, 2, reason: 'тренировки не входят в расход дня');
    });

    test('FSRS-события из разных режимов учитываются', () async {
      // Режим с поддержкой FSRS (ADR-032) может писать настоящие FSRS-записи:
      // тогда строка получает `scheduled_days` и расходует лимит.
      await seedLog(
        id: 'classic-new',
        cardId: 'card-1',
        mode: 'classic',
        at: day.from.add(const Duration(hours: 1)),
      );
      await seedLog(
        id: 'test-new',
        cardId: 'card-2',
        mode: 'test',
        at: day.from.add(const Duration(hours: 2)),
      );
      await seedLog(
        id: 'typing-repeat',
        cardId: 'card-3',
        mode: 'typing',
        at: day.from.add(const Duration(hours: 3)),
        actualDays: 2,
      );
      await seedLog(
        id: 'true-false-repeat',
        cardId: 'card-4',
        mode: 'true_false',
        at: day.from.add(const Duration(hours: 4)),
        actualDays: 5,
      );

      final DailyReviewUsage usage = await usageToday();
      expect(
        usage.newCards,
        2,
        reason: 'classic-new и test-new ввели карточки',
      );
      expect(usage.repeats, 2, reason: 'typing и true_false — повторения');
    });

    test('нулевой scheduled_days — всё ещё FSRS-событие', () async {
      // Первый шаг обучения может дать `due == reviewedAt` (интервал 0):
      // признак FSRS-записи — непустое поле, а не положительный интервал.
      await seedLog(
        id: 'fsrs-zero',
        cardId: 'card-a',
        at: day.from.add(const Duration(hours: 1)),
        scheduledDays: 0,
      );

      expect((await usageToday()).newCards, 1);
    });

    test('scheduled_days NULL при actual_days — не FSRS-событие', () async {
      // Ни один production-writer не создаёт такую строку; исторические данные
      // с неполным планированием не должны попадать в расход дня.
      await seedTraining(
        id: 'legacy',
        cardId: 'card-a',
        mode: 'test',
        at: day.from.add(const Duration(hours: 1)),
        actualDays: 7,
      );

      expect(await usageToday(), DailyReviewUsage.empty);
    });
  });
}
