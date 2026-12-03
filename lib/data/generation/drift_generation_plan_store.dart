/// Хранилище персистентного плана прогона P7.1 (ADR-068).
///
/// Задача слоя — чтобы незавершённый прогон можно было продолжить после
/// перезапуска без повторного парсинга: план юнитов (текст, квоты, статусы),
/// покрытие (элементы + отклонённые карточки) и принятые карточки живут в БД.
/// `generation_jobs` остаётся живым совместимым представлением для UI
/// (`status`, `cards_count`, `error_code`, `tokens_used`) и обновляется
/// best-effort: сбой синхронизации представления не откатывает принятое.
///
/// Транзакционность (п.2 задания): принятые карточки юнита, обновление элементов
/// его покрытия и записи об отказах — **одна транзакция**. Состояния «карточки
/// есть, покрытие потеряно» быть не может: исключение на любом шаге откатывает
/// и карточки юнита.
///
/// Идемпотентность (п.3): ключ `(jobId, unitId, partIndex, attempt)` + стабильный
/// `planCardId` и PK `generation_cards`; повтор той же приёмки не создаёт дублей,
/// а повтор с другим содержимым той же части — [StateError], а не «тихая»
/// подмена сохранённых карточек.
library;

import 'dart:convert';

import 'package:drift/drift.dart';

import 'package:cardflow/data/db/app_database.dart';
import 'package:cardflow/data/db/epoch.dart';
import 'package:cardflow/domain/cards/content_hash.dart';
import 'package:cardflow/domain/generation/acceptance/round_progress.dart';
import 'package:cardflow/domain/generation/acceptance/round_result.dart';
import 'package:cardflow/domain/generation/card_reason_code.dart';
import 'package:cardflow/domain/generation/coverage/coverage_element.dart';
import 'package:cardflow/domain/generation/coverage/coverage_matcher.dart';
import 'package:cardflow/domain/generation/coverage/coverage_state.dart';
import 'package:cardflow/domain/generation/generated_card.dart';
import 'package:cardflow/domain/generation/generated_card_json.dart';
import 'package:cardflow/domain/generation/generation_error.dart';
import 'package:cardflow/domain/generation/generation_failure_reason.dart';
import 'package:cardflow/domain/generation/generation_job.dart';
import 'package:cardflow/domain/generation/persistence/generation_plan_snapshot.dart';
import 'package:cardflow/domain/generation/persistence/plan_card_id.dart';
import 'package:cardflow/domain/generation/persistence/plan_unit_round_update.dart';
import 'package:cardflow/domain/generation/persistence/plan_unit_status.dart';
import 'package:cardflow/domain/generation/persistence/unit_json.dart';
import 'package:cardflow/domain/generation/plan/quota_planner.dart';
import 'package:cardflow/domain/generation/plan/selected_units.dart';
import 'package:cardflow/domain/generation/plan/unit.dart';

/// Хранилище плана прогона P7 поверх drift-БД.
class DriftGenerationPlanStore {
  /// Создаёт хранилище поверх БД приложения.
  DriftGenerationPlanStore(this.database);

  /// БД приложения.
  final AppDatabase database;

  /// Регистрирует план и покрытие прогона (идемпотентно по [jobId]).
  ///
  /// Повторный вызов не сбрасывает принятое: строки плана и покрытия
  /// вставляются `insertOrIgnore`, прогресс остаётся. Юниты с нулевой квотой
  /// сразу `done` — иначе «вечно pending» делал бы прогон резюмируемым.
  Future<void> openPlan({
    required String jobId,
    required SelectedUnits units,
    required QuotaPlan quotas,
    required CoverageState coverage,
    required DateTime now,
    String? provider,
    String? model,
  }) async {
    _validateOpenPlan(
      jobId: jobId,
      units: units,
      quotas: quotas,
      coverage: coverage,
    );
    try {
      await database.transaction(() async {
        final int nowMs = toEpochMs(now.toUtc());
        await database
            .into(database.generationJobs)
            .insert(
              GenerationJobsCompanion.insert(
                id: jobId,
                status: GenerationJobStatus.running.wireName,
                createdAt: nowMs,
                provider: Value<String?>(provider),
                model: Value<String?>(model),
              ),
              mode: InsertMode.insertOrIgnore,
            );

        final Map<String, GenerationQuota> quotasById =
            <String, GenerationQuota>{
              for (final GenerationQuota quota in quotas.entries)
                quota.unitId: quota,
            };
        var unitOrder = 0;
        for (final Unit unit in units.units) {
          final int target = quotasById[unit.id]?.target ?? 0;
          await database
              .into(database.generationPlanUnits)
              .insert(
                GenerationPlanUnitsCompanion.insert(
                  jobId: jobId,
                  unitId: unit.id,
                  orderIndex: unitOrder++,
                  headingPath: encodeHeadingPathJson(unit.headingPath),
                  fileName: unit.fileName,
                  unitText: unit.text,
                  contentHash: unitTextHash(unit.text),
                  quotaTarget: target,
                  status: target == 0
                      ? PlanUnitStatus.done.wireName
                      : PlanUnitStatus.pending.wireName,
                  updatedAt: nowMs,
                ),
                mode: InsertMode.insertOrIgnore,
              );
        }

        var elementOrder = 0;
        for (final CoverageElement element in coverage.elements) {
          await database
              .into(database.generationCoverageElements)
              .insert(
                GenerationCoverageElementsCompanion.insert(
                  jobId: jobId,
                  unitId: element.unitId,
                  elementId: element.id,
                  orderIndex: elementOrder++,
                  kind: element.kind.wireName,
                  anchor: element.anchor,
                  status: element.status.name,
                  cardIdsJson: Value<String>(jsonEncode(element.cardIds)),
                  updatedAt: nowMs,
                ),
                mode: InsertMode.insertOrIgnore,
              );
        }
      });
    } on Object catch (error) {
      throw _storageError('open generation plan', error);
    }
  }

  /// Сохраняет принятые карточки части вместе с покрытием и отказами.
  ///
  /// Одна транзакция: карточки + обновление покрытия + rejections + счётчики
  /// юнита. После коммита — best-effort синхронизация `generation_jobs`.
  Future<void> saveAccepted({
    required String jobId,
    required String unitId,
    required int partIndex,
    required int attempt,
    required List<GeneratedCard> cards,
    List<CoverageElement> coverageUpdates = const <CoverageElement>[],
    List<CoverageRejection> rejections = const <CoverageRejection>[],
    required DateTime now,
  }) async {
    _validateAcceptance(
      jobId: jobId,
      unitId: unitId,
      partIndex: partIndex,
      attempt: attempt,
      rejections: rejections,
    );
    final Map<String, GenerationPlanUnitRow> planUnits =
        await _requirePlanUnits(jobId);
    if (!planUnits.containsKey(unitId)) {
      throw ArgumentError.value(
        unitId,
        'unitId',
        'Юнита нет в плане прогона $jobId',
      );
    }
    final Set<String> elementKeys = await _elementsOfJob(jobId);
    final List<_PendingCard> pending = <_PendingCard>[
      for (var index = 0; index < cards.length; index++)
        _PendingCard(
          index: index,
          cardId: planCardId(
            jobId: jobId,
            unitId: unitId,
            partIndex: partIndex,
            attempt: attempt,
            cardIndex: index,
          ),
          card: cards[index],
          contentHash: contentHashOf(
            front: cards[index].front,
            back: cards[index].back,
          ),
        ),
    ];
    await _ensureSameReply(
      jobId: jobId,
      unitId: unitId,
      partIndex: partIndex,
      attempt: attempt,
      pending: pending,
    );

    try {
      await database.transaction(() async {
        final int nowMs = toEpochMs(now.toUtc());
        for (final _PendingCard card in pending) {
          await database
              .into(database.generationCards)
              .insert(
                GenerationCardsCompanion.insert(
                  jobId: jobId,
                  unitId: unitId,
                  partIndex: partIndex,
                  attempt: attempt,
                  cardIndex: card.index,
                  cardId: card.cardId,
                  contentHash: card.contentHash,
                  cardJson: jsonEncode(encodeGeneratedCardJson(card.card)),
                  createdAt: nowMs,
                ),
                mode: InsertMode.insertOrIgnore,
              );
        }

        // Покрытие ссылается только на существующие карточки прогона: иначе
        // после resume «элемент закрыт карточкой, которой нет» — тихое
        // расхождение, которое нельзя восстановить.
        final Set<String> knownCardIds = await _cardIdsOfJob(jobId);
        for (final CoverageElement update in coverageUpdates) {
          final String key = _elementKey(update.unitId, update.id);
          if (!elementKeys.contains(key)) {
            throw ArgumentError.value(
              update.id,
              'coverageUpdates',
              'Элемента покрытия нет в плане прогона',
            );
          }
          for (final String cardId in update.cardIds) {
            if (!knownCardIds.contains(cardId)) {
              throw ArgumentError.value(
                cardId,
                'coverageUpdates',
                'Покрытие ссылается на карточку, которой нет в прогоне',
              );
            }
          }
          await _mergeCoverageElement(
            jobId: jobId,
            element: update,
            nowMs: nowMs,
          );
        }

        for (final CoverageRejection rejection in rejections) {
          await _insertRejection(
            jobId: jobId,
            rejection: rejection,
            nowMs: nowMs,
          );
        }

        final int quotaDone =
            (await (database.select(database.generationCards)..where(
                      (table) =>
                          table.jobId.equals(jobId) &
                          table.unitId.equals(unitId),
                    ))
                    .get())
                .length;
        final GenerationPlanUnitRow row = planUnits[unitId]!;
        final int nextAttempt = attempt > row.attempt ? attempt : row.attempt;
        await (database.update(database.generationPlanUnits)..where(
              (table) =>
                  table.jobId.equals(jobId) & table.unitId.equals(unitId),
            ))
            .write(
              GenerationPlanUnitsCompanion(
                quotaDone: Value<int>(quotaDone),
                status: Value<String>(
                  _statusAfterAcceptance(
                    row: row,
                    quotaDone: quotaDone,
                    attempt: nextAttempt,
                  ).wireName,
                ),
                attempt: Value<int>(nextAttempt),
                updatedAt: Value<int>(nowMs),
              ),
            );
      });
    } on ArgumentError {
      rethrow;
    } on StateError {
      rethrow;
    } on FormatException {
      rethrow;
    } on Object catch (error) {
      throw _storageError('save accepted cards', error);
    }
    await _syncJobBestEffort(jobId, cardsCount: await _acceptedCount(jobId));
  }

  /// Записывает отклонённые карточки (обратная связь `<coverage>`).
  ///
  /// Идемпотентно по `(jobId, unitId, elementId, contentHash)`: повтор того же
  /// отказа не создаёт второй строки. Отказ хранится на уровне юнита
  /// (`element_id = ''`): домен P4 отклоняет карточку юнита, не элемента.
  Future<void> saveRejections({
    required String jobId,
    required List<CoverageRejection> rejections,
    required DateTime now,
  }) async {
    if (jobId.isEmpty) {
      throw ArgumentError.value(jobId, 'jobId', 'Пустой id прогона');
    }
    for (final CoverageRejection rejection in rejections) {
      if (rejection.unitId.isEmpty) {
        throw ArgumentError.value(
          rejection.unitId,
          'rejections',
          'Пустой юнит отказа',
        );
      }
      if (rejection.frontHash.isEmpty) {
        throw ArgumentError.value(
          rejection.frontHash,
          'rejections',
          'Пустой хеш отклонённой карточки',
        );
      }
    }
    final Map<String, GenerationPlanUnitRow> planUnits =
        await _requirePlanUnits(jobId);
    for (final CoverageRejection rejection in rejections) {
      if (!planUnits.containsKey(rejection.unitId)) {
        throw ArgumentError.value(
          rejection.unitId,
          'rejections',
          'Юнита нет в плане прогона $jobId',
        );
      }
    }
    if (rejections.isEmpty) return;
    try {
      await database.transaction(() async {
        final int nowMs = toEpochMs(now.toUtc());
        for (final CoverageRejection rejection in rejections) {
          await _insertRejection(
            jobId: jobId,
            rejection: rejection,
            nowMs: nowMs,
          );
        }
      });
    } on ArgumentError {
      rethrow;
    } on Object catch (error) {
      throw _storageError('save coverage rejections', error);
    }
  }

  /// Сохраняет итог раунда: квоты/статусы юнитов и задание для UI.
  ///
  /// `GenerationRoundResult` не несёт fewFacts-серию и глубину попыток —
  /// явные абсолютные значения приходят в [updates] (P7.2). Статусы
  /// `exhausted`/`failed` не понижаются следующим раундом.
  ///
  /// [finalRound] = `false` — промежуточный чекпойнт (`saveRoundCheckpoint`):
  /// статусы юнитов пишутся, но `generation_jobs.status` **не** переводится в
  /// `partial`: иначе незавершённый прогон переставал бы быть резюмируемым
  /// (`latestResumableRunId` ищет `running`). Завершение — отдельный вызов.
  Future<void> saveRound({
    required String jobId,
    required GenerationRoundResult result,
    required DateTime now,
    List<PlanUnitRoundUpdate> updates = const <PlanUnitRoundUpdate>[],
    String? errorCode,
    int? tokensUsed,
    bool finalRound = true,
  }) async {
    if (jobId.isEmpty) {
      throw ArgumentError.value(jobId, 'jobId', 'Пустой id прогона');
    }
    await _writeRoundState(
      jobId: jobId,
      acceptedByUnit: result.acceptedByUnit,
      remainingQuotaByUnit: result.remainingQuotaByUnit,
      exhaustedUnits: result.exhaustedUnits,
      updates: updates,
      now: now,
    );
    if (!finalRound) return;

    final String? jobStatus = errorCode != null
        ? GenerationJobStatus.error.wireName
        : result.remaining == 0
        ? GenerationJobStatus.done.wireName
        : result.accepted > 0
        ? GenerationJobStatus.partial.wireName
        : null;
    await _syncJobBestEffort(
      jobId,
      status: jobStatus,
      cardsCount: result.accepted,
      tokensUsed: tokensUsed,
      errorCode: errorCode,
      clearErrorCode: errorCode == null && result.accepted > 0,
    );
  }

  /// Промежуточный чекпойнт раунда (P7.3, ADR-076).
  ///
  /// Пишет абсолютные статусы юнитов после волны, не трогая статус задания:
  /// прогон остаётся `running`, пока не завершён или не отменён. Идемпотентен
  /// (значения абсолютные, статусы `exhausted/failed` не понижаются).
  Future<void> saveRoundCheckpoint({
    required String jobId,
    required RoundCheckpoint checkpoint,
    required DateTime now,
  }) async {
    if (jobId.isEmpty) {
      throw ArgumentError.value(jobId, 'jobId', 'Пустой id прогона');
    }
    await _writeRoundState(
      jobId: jobId,
      acceptedByUnit: checkpoint.acceptedByUnit,
      remainingQuotaByUnit: checkpoint.remainingQuotaByUnit,
      exhaustedUnits: checkpoint.exhaustedUnits,
      updates: checkpoint.updates,
      now: now,
    );
  }

  /// Закрывает незавершённый прогон (P7.3, ADR-076).
  ///
  /// Идемпотентно: `running` → `done` (план закрыт) или `partial` (остаток),
  /// терминальные статусы (`done/partial/error/cancelled`) не перезаписываются.
  /// Нужен, чтобы завершённый прогон не висел в «Продолжить»: `saveRound`
  /// пишет статус задания best-effort, а отмена/сбой метрик не должны
  /// оставлять `running` после показа предпросмотра.
  Future<void> markFinished({required String jobId}) async {
    if (jobId.isEmpty) {
      throw ArgumentError.value(jobId, 'jobId', 'Пустой id прогона');
    }
    try {
      await database.transaction(() async {
        final GenerationJobRow? job = await (database.select(
          database.generationJobs,
        )..where((table) => table.id.equals(jobId))).getSingleOrNull();
        if (job == null) {
          throw ArgumentError.value(
            jobId,
            'jobId',
            'Задания нет в generation_jobs',
          );
        }
        if (job.status != GenerationJobStatus.running.wireName) return;
        final List<GenerationPlanUnitRow> units = await (database.select(
          database.generationPlanUnits,
        )..where((table) => table.jobId.equals(jobId))).get();
        if (units.isEmpty) {
          throw ArgumentError.value(
            jobId,
            'jobId',
            'План прогона не открыт (openPlan не вызывался)',
          );
        }
        final int planned = units.fold<int>(
          0,
          (int sum, GenerationPlanUnitRow row) => sum + row.quotaTarget,
        );
        final int accepted = await _acceptedCount(jobId);
        await (database.update(
          database.generationJobs,
        )..where((table) => table.id.equals(jobId))).write(
          GenerationJobsCompanion(
            status: Value<String>(
              accepted >= planned
                  ? GenerationJobStatus.done.wireName
                  : GenerationJobStatus.partial.wireName,
            ),
            cardsCount: Value<int?>(accepted),
            errorCode: const Value<String?>(null),
          ),
        );
      });
    } on ArgumentError {
      rethrow;
    } on Object catch (error) {
      throw _storageError('finish generation plan', error);
    }
  }

  /// Общая запись статусов юнитов раунда/чекпойнта.
  Future<void> _writeRoundState({
    required String jobId,
    required Map<String, int> acceptedByUnit,
    required Map<String, int> remainingQuotaByUnit,
    required List<String> exhaustedUnits,
    required List<PlanUnitRoundUpdate> updates,
    required DateTime now,
  }) async {
    final Map<String, GenerationPlanUnitRow> planUnits =
        await _requirePlanUnits(jobId);
    for (final String unitId in <String>[
      ...acceptedByUnit.keys,
      ...remainingQuotaByUnit.keys,
      ...exhaustedUnits,
      for (final PlanUnitRoundUpdate update in updates) update.unitId,
    ]) {
      if (!planUnits.containsKey(unitId)) {
        throw ArgumentError.value(
          unitId,
          'result',
          'Юнита нет в плане прогона $jobId',
        );
      }
    }
    final Map<String, PlanUnitRoundUpdate> updatesByUnit =
        <String, PlanUnitRoundUpdate>{
          for (final PlanUnitRoundUpdate update in updates)
            update.unitId: update,
        };
    final Set<String> exhausted = exhaustedUnits.toSet();

    try {
      await database.transaction(() async {
        final int nowMs = toEpochMs(now.toUtc());
        for (final GenerationPlanUnitRow row in planUnits.values) {
          final int? accepted = acceptedByUnit[row.unitId];
          final PlanUnitRoundUpdate? update = updatesByUnit[row.unitId];
          if (accepted == null && update == null) continue;
          if (accepted != null &&
              (accepted < 0 || accepted > row.quotaTarget)) {
            throw ArgumentError.value(
              accepted,
              'result.acceptedByUnit',
              'Принято больше квоты юнита ${row.unitId} '
                  '(target ${row.quotaTarget})',
            );
          }
          final int quotaDone = accepted ?? row.quotaDone;
          final int attempt = _max(row.attempt, update?.attempt ?? 0);
          final PlanUnitStatus status =
              update?.status ??
              _statusAfterRound(
                row: row,
                quotaDone: quotaDone,
                exhausted: exhausted.contains(row.unitId),
                attempt: attempt,
              );
          await (database.update(database.generationPlanUnits)..where(
                (table) =>
                    table.jobId.equals(jobId) & table.unitId.equals(row.unitId),
              ))
              .write(
                GenerationPlanUnitsCompanion(
                  quotaDone: Value<int>(quotaDone),
                  status: Value<String>(status.wireName),
                  attempt: Value<int>(attempt),
                  fewFactsStreak: update?.fewFactsStreak == null
                      ? const Value<int>.absent()
                      : Value<int>(update!.fewFactsStreak!),
                  topUpAttempts: update?.topUpAttempts == null
                      ? const Value<int>.absent()
                      : Value<int>(update!.topUpAttempts!),
                  lastReason: update == null
                      ? const Value<String?>.absent()
                      : update.clearLastReason
                      ? const Value<String?>(null)
                      : Value<String?>(update.lastReason ?? row.lastReason),
                  updatedAt: Value<int>(nowMs),
                ),
              );
        }
      });
    } on ArgumentError {
      rethrow;
    } on Object catch (error) {
      throw _storageError('save generation round', error);
    }
  }

  /// Фиксирует отмену прогона пользователем (P7.2, ADR-068 §7).
  ///
  /// Надёжная запись, не best-effort: `status = cancelled` и `cards_count`
  /// (сколько карточек уже принято) — одной транзакцией. Частичный результат
  /// остаётся в `generation_cards`: «черновик» предпросмотра читается как
  /// `loadSnapshot(jobId).acceptedCards` при открытии экрана — отдельного поля
  /// или таблицы `draft` нет (вопрос 5).
  ///
  /// Идемпотентно. Завершённое задание (`done/partial/error`) не
  /// перезаписывается, неизвестный job — [ArgumentError]: отмена не маскирует
  /// итог прогона.
  Future<void> markCancelled({required String jobId}) async {
    if (jobId.isEmpty) {
      throw ArgumentError.value(jobId, 'jobId', 'Пустой id прогона');
    }
    try {
      await database.transaction(() async {
        final GenerationJobRow? job = await (database.select(
          database.generationJobs,
        )..where((table) => table.id.equals(jobId))).getSingleOrNull();
        if (job == null) {
          throw ArgumentError.value(
            jobId,
            'jobId',
            'Задания нет в generation_jobs',
          );
        }
        if (job.status == GenerationJobStatus.cancelled.wireName) return;
        if (job.status != GenerationJobStatus.running.wireName) {
          throw ArgumentError.value(
            job.status,
            'jobId',
            'Задание уже завершено — отмена не перезаписывает итог',
          );
        }
        final int cards = await _acceptedCount(jobId);
        await (database.update(
          database.generationJobs,
        )..where((table) => table.id.equals(jobId))).write(
          GenerationJobsCompanion(
            status: Value<String>(GenerationJobStatus.cancelled.wireName),
            cardsCount: Value<int?>(cards),
          ),
        );
      });
    } on ArgumentError {
      rethrow;
    } on Object catch (error) {
      throw _storageError('cancel generation plan', error);
    }
  }

  /// Снимок сохранённого плана; `null` — такого прогона нет.
  ///
  /// Повреждённая строка (неизвестный статус/вид, битый JSON карточки,
  /// покрытие ссылается на отсутствующую карточку) — [FormatException]:
  /// восстановление не «домысливает» состояние.
  Future<GenerationPlanSnapshot?> loadSnapshot(String jobId) async {
    try {
      final GenerationJobRow? job = await (database.select(
        database.generationJobs,
      )..where((table) => table.id.equals(jobId))).getSingleOrNull();
      if (job == null) return null;

      final List<GenerationPlanUnitRow> unitRows =
          await (database.select(database.generationPlanUnits)
                ..where((table) => table.jobId.equals(jobId))
                ..orderBy(<OrderingTerm Function($GenerationPlanUnitsTable)>[
                  ($GenerationPlanUnitsTable table) =>
                      OrderingTerm.asc(table.orderIndex),
                ]))
              .get();
      final Map<String, int> unitOrder = <String, int>{
        for (final GenerationPlanUnitRow row in unitRows)
          row.unitId: row.orderIndex,
      };
      final List<PlanUnitState> units = <PlanUnitState>[
        for (final GenerationPlanUnitRow row in unitRows)
          PlanUnitState(
            unitId: row.unitId,
            orderIndex: row.orderIndex,
            headingPath: decodeHeadingPathJson(row.headingPath),
            fileName: row.fileName,
            text: row.unitText,
            contentHash: row.contentHash,
            quotaTarget: row.quotaTarget,
            quotaDone: row.quotaDone,
            status: PlanUnitStatus.fromWire(row.status),
            attempt: row.attempt,
            fewFactsStreak: row.fewFactsStreak,
            topUpAttempts: row.topUpAttempts,
            lastReason: row.lastReason,
            updatedAt: fromEpochMs(row.updatedAt),
          ),
      ];

      final List<GenerationCardRow> cardRows = await (database.select(
        database.generationCards,
      )..where((table) => table.jobId.equals(jobId))).get();
      cardRows.sort((GenerationCardRow a, GenerationCardRow b) {
        final int byUnit = _unitRank(
          unitOrder,
          a.unitId,
        ).compareTo(_unitRank(unitOrder, b.unitId));
        if (byUnit != 0) return byUnit;
        final int byPart = a.partIndex.compareTo(b.partIndex);
        if (byPart != 0) return byPart;
        final int byAttempt = a.attempt.compareTo(b.attempt);
        if (byAttempt != 0) return byAttempt;
        return a.cardIndex.compareTo(b.cardIndex);
      });
      final List<PlanAcceptedCard> acceptedCards = <PlanAcceptedCard>[];
      final Map<String, GeneratedCard> cardsById = <String, GeneratedCard>{};
      for (final GenerationCardRow row in cardRows) {
        final GeneratedCard card = _decodeCard(row.cardJson);
        cardsById[row.cardId] = card;
        acceptedCards.add(
          PlanAcceptedCard(
            unitId: row.unitId,
            partIndex: row.partIndex,
            attempt: row.attempt,
            cardIndex: row.cardIndex,
            cardId: row.cardId,
            contentHash: row.contentHash,
            card: card,
            createdAt: fromEpochMs(row.createdAt),
          ),
        );
      }

      final List<GenerationCoverageElementRow> elementRows =
          await (database.select(
            database.generationCoverageElements,
          )..where((table) => table.jobId.equals(jobId))).get();
      elementRows.sort((
        GenerationCoverageElementRow a,
        GenerationCoverageElementRow b,
      ) {
        final int byUnit = _unitRank(
          unitOrder,
          a.unitId,
        ).compareTo(_unitRank(unitOrder, b.unitId));
        if (byUnit != 0) return byUnit;
        return a.orderIndex.compareTo(b.orderIndex);
      });
      final List<CoverageElement> elements = <CoverageElement>[
        for (final GenerationCoverageElementRow row in elementRows)
          CoverageElement(
            id: row.elementId,
            unitId: row.unitId,
            kind: _targetKind(row.kind),
            anchor: row.anchor,
            status: _coverageStatus(row.status),
            cardIds: _cardIds(row.cardIdsJson),
          ),
      ];
      // Термы, накопленные принятыми карточками, восстанавливаются по карточкам:
      // иначе следующая карточка после resume считалась бы по пустой базе и
      // элемент остался бы `partial` там, где до перезапуска закрылся бы.
      final Map<String, Set<String>> matchedTerms = <String, Set<String>>{
        for (final CoverageElement element in elements)
          element.id: <String>{
            for (final String cardId in element.cardIds)
              ..._termsOf(cardsById, element: element, cardId: cardId),
          },
      };

      final List<GenerationCoverageRejectionRow> rejectionRows =
          await (database.select(database.generationCoverageRejections)
                ..where((table) => table.jobId.equals(jobId))
                ..orderBy(
                  <OrderingTerm Function($GenerationCoverageRejectionsTable)>[
                    ($GenerationCoverageRejectionsTable table) =>
                        OrderingTerm.asc(table.createdAt),
                    ($GenerationCoverageRejectionsTable table) =>
                        OrderingTerm.asc(table.unitId),
                    ($GenerationCoverageRejectionsTable table) =>
                        OrderingTerm.asc(table.contentHash),
                  ],
                ))
              .get();
      final List<CoverageRejection> rejections = <CoverageRejection>[
        for (final GenerationCoverageRejectionRow row in rejectionRows)
          CoverageRejection(
            unitId: row.unitId,
            frontHash: row.contentHash,
            reason: _reasonCode(row.reason),
          ),
      ];

      return GenerationPlanSnapshot(
        jobId: job.id,
        status: GenerationJobStatus.fromWire(job.status),
        units: units,
        coverage: CoverageState.restored(
          elements: elements,
          matchedTerms: matchedTerms,
          rejections: rejections,
        ),
        acceptedCards: acceptedCards,
        createdAt: fromEpochMs(job.createdAt),
      );
    } on FormatException {
      rethrow;
    } on Object catch (error) {
      throw _storageError('load generation plan', error);
    }
  }

  /// Идентификатор последнего незавершённого прогона P7; `null` — продолжать
  /// нечего.
  ///
  /// «Незавершённый» — задание `running` и есть юнит в `pending/in_progress`.
  /// Прогоны `done/partial/cancelled` и полностью закрытые планы не находятся.
  Future<String?> latestResumableRunId() async {
    try {
      final JoinedSelectStatement<HasResultSet, dynamic> query = database
          .select(database.generationPlanUnits)
          .join(<Join<HasResultSet, dynamic>>[
            innerJoin(
              database.generationJobs,
              database.generationJobs.id.equalsExp(
                database.generationPlanUnits.jobId,
              ),
            ),
          ]);
      query
        ..where(
          database.generationJobs.status.equals(
                GenerationJobStatus.running.wireName,
              ) &
              database.generationPlanUnits.status.isIn(<String>[
                PlanUnitStatus.pending.wireName,
                PlanUnitStatus.inProgress.wireName,
              ]),
        )
        ..orderBy(<OrderingTerm>[
          OrderingTerm.desc(database.generationPlanUnits.updatedAt),
        ])
        ..limit(1);
      final TypedResult? row = await query.getSingleOrNull();
      if (row == null) return null;
      return row.readTable(database.generationPlanUnits).jobId;
    } on Object catch (error) {
      throw _storageError('find resumable generation plan', error);
    }
  }

  void _validateOpenPlan({
    required String jobId,
    required SelectedUnits units,
    required QuotaPlan quotas,
    required CoverageState coverage,
  }) {
    if (jobId.isEmpty) {
      throw ArgumentError.value(jobId, 'jobId', 'Пустой id прогона');
    }
    if (units.isEmpty) {
      throw ArgumentError.value(
        units.units.length,
        'units',
        'План без юнитов открывать нечего (PlanInfeasible — не сюда)',
      );
    }
    final Set<String> unitIds = <String>{};
    for (final Unit unit in units.units) {
      if (!unitIds.add(unit.id)) {
        throw ArgumentError.value(unit.id, 'units', 'Дубль id юнита');
      }
    }
    final Set<String> quotaIds = <String>{};
    for (final GenerationQuota quota in quotas.entries) {
      if (!quotaIds.add(quota.unitId)) {
        throw ArgumentError.value(quota.unitId, 'quotas', 'Дубль id квоты');
      }
      if (!unitIds.contains(quota.unitId)) {
        throw ArgumentError.value(
          quota.unitId,
          'quotas',
          'Квота юнита, которого нет в плане',
        );
      }
    }
    final Set<String> elementIds = <String>{};
    for (final CoverageElement element in coverage.elements) {
      if (!unitIds.contains(element.unitId)) {
        throw ArgumentError.value(
          element.unitId,
          'coverage',
          'Элемент покрытия юнита, которого нет в плане',
        );
      }
      if (!elementIds.add(_elementKey(element.unitId, element.id))) {
        throw ArgumentError.value(
          element.id,
          'coverage',
          'Дубль элемента покрытия',
        );
      }
    }
  }

  void _validateAcceptance({
    required String jobId,
    required String unitId,
    required int partIndex,
    required int attempt,
    required List<CoverageRejection> rejections,
  }) {
    if (jobId.isEmpty) {
      throw ArgumentError.value(jobId, 'jobId', 'Пустой id прогона');
    }
    if (unitId.isEmpty) {
      throw ArgumentError.value(unitId, 'unitId', 'Пустой id юнита');
    }
    if (partIndex < 0) {
      throw ArgumentError.value(partIndex, 'partIndex', 'Номер части < 0');
    }
    if (attempt < 1) {
      throw ArgumentError.value(attempt, 'attempt', 'Номер попытки < 1');
    }
    for (final CoverageRejection rejection in rejections) {
      if (rejection.unitId.isEmpty) {
        throw ArgumentError.value(
          rejection.unitId,
          'rejections',
          'Пустой юнит отказа',
        );
      }
      if (rejection.frontHash.isEmpty) {
        throw ArgumentError.value(
          rejection.frontHash,
          'rejections',
          'Пустой хеш отклонённой карточки',
        );
      }
    }
  }

  /// Строки плана прогона по `unitId`; пусто — план не открыт ([ArgumentError]).
  Future<Map<String, GenerationPlanUnitRow>> _requirePlanUnits(
    String jobId,
  ) async {
    final List<GenerationPlanUnitRow> rows = await (database.select(
      database.generationPlanUnits,
    )..where((table) => table.jobId.equals(jobId))).get();
    if (rows.isEmpty) {
      throw ArgumentError.value(
        jobId,
        'jobId',
        'План прогона не открыт (openPlan не вызывался)',
      );
    }
    return <String, GenerationPlanUnitRow>{
      for (final GenerationPlanUnitRow row in rows) row.unitId: row,
    };
  }

  /// Ключи (`unitId\u0000elementId`) элементов покрытия прогона.
  Future<Set<String>> _elementsOfJob(String jobId) async {
    final List<GenerationCoverageElementRow> rows = await (database.select(
      database.generationCoverageElements,
    )..where((table) => table.jobId.equals(jobId))).get();
    return <String>{
      for (final GenerationCoverageElementRow row in rows)
        _elementKey(row.unitId, row.elementId),
    };
  }

  /// Повтор части с тем же ключом, но другим ответом — [StateError].
  ///
  /// PK не даёт создать дубль, но «тихо оставить первый ответ и записать
  /// покрытие второго» — расхождение, которое нельзя восстановить; лучше
  /// явная ошибка.
  Future<void> _ensureSameReply({
    required String jobId,
    required String unitId,
    required int partIndex,
    required int attempt,
    required List<_PendingCard> pending,
  }) async {
    if (pending.isEmpty) return;
    final List<GenerationCardRow> existing =
        await (database.select(database.generationCards)..where(
              (table) =>
                  table.jobId.equals(jobId) &
                  table.unitId.equals(unitId) &
                  table.partIndex.equals(partIndex) &
                  table.attempt.equals(attempt),
            ))
            .get();
    if (existing.isEmpty) return;
    existing.sort(
      (GenerationCardRow a, GenerationCardRow b) =>
          a.cardIndex.compareTo(b.cardIndex),
    );
    if (existing.length != pending.length) {
      throw StateError(
        'Повтор части ($jobId, $unitId, $partIndex, $attempt) с другим '
        'числом карточек: сохранено ${existing.length}, '
        'пришло ${pending.length}',
      );
    }
    for (var index = 0; index < pending.length; index++) {
      if (existing[index].contentHash != pending[index].contentHash) {
        throw StateError(
          'Повтор части ($jobId, $unitId, $partIndex, $attempt) с другим '
          'содержимым карточки #$index',
        );
      }
    }
  }

  /// Сливает обновление элемента с сохранённым (идемпотентно, без понижения).
  Future<void> _mergeCoverageElement({
    required String jobId,
    required CoverageElement element,
    required int nowMs,
  }) async {
    final GenerationCoverageElementRow row =
        await (database.select(database.generationCoverageElements)..where(
              (table) =>
                  table.jobId.equals(jobId) &
                  table.unitId.equals(element.unitId) &
                  table.elementId.equals(element.id),
            ))
            .getSingle();
    final List<String> existingCardIds = _cardIds(row.cardIdsJson);
    final List<String> merged = <String>[
      ...existingCardIds,
      ...element.cardIds.where(
        (String cardId) => !existingCardIds.contains(cardId),
      ),
    ];
    final CoverageStatus mergedStatus =
        _coverageRank(element.status) >=
            _coverageRank(_coverageStatus(row.status))
        ? element.status
        : _coverageStatus(row.status);
    await (database.update(database.generationCoverageElements)..where(
          (table) =>
              table.jobId.equals(jobId) &
              table.unitId.equals(element.unitId) &
              table.elementId.equals(element.id),
        ))
        .write(
          GenerationCoverageElementsCompanion(
            status: Value<String>(mergedStatus.name),
            cardIdsJson: Value<String>(jsonEncode(merged)),
            updatedAt: Value<int>(nowMs),
          ),
        );
  }

  Future<void> _insertRejection({
    required String jobId,
    required CoverageRejection rejection,
    required int nowMs,
  }) {
    return database
        .into(database.generationCoverageRejections)
        .insert(
          GenerationCoverageRejectionsCompanion.insert(
            jobId: jobId,
            unitId: rejection.unitId,
            // Домен P4 отклоняет карточку на уровне юнита — атрибуции к
            // элементу нет; пустая строка означает «отказ юнита», а не
            // выдуманный элемент.
            elementId: '',
            contentHash: rejection.frontHash,
            reason: rejection.reason.wireName,
            createdAt: nowMs,
          ),
          mode: InsertMode.insertOrIgnore,
        );
  }

  PlanUnitStatus _statusAfterAcceptance({
    required GenerationPlanUnitRow row,
    required int quotaDone,
    required int attempt,
  }) {
    final PlanUnitStatus current = PlanUnitStatus.fromWire(row.status);
    if (current.isTerminal) return current;
    if (row.quotaTarget == 0 || quotaDone >= row.quotaTarget) {
      return PlanUnitStatus.done;
    }
    if (quotaDone > 0 || attempt > 0 || current == PlanUnitStatus.inProgress) {
      return PlanUnitStatus.inProgress;
    }
    return PlanUnitStatus.pending;
  }

  PlanUnitStatus _statusAfterRound({
    required GenerationPlanUnitRow row,
    required int quotaDone,
    required bool exhausted,
    required int attempt,
  }) {
    final PlanUnitStatus current = PlanUnitStatus.fromWire(row.status);
    if (current == PlanUnitStatus.exhausted ||
        current == PlanUnitStatus.failed) {
      return current;
    }
    if (exhausted) return PlanUnitStatus.exhausted;
    if (row.quotaTarget == 0 || quotaDone >= row.quotaTarget) {
      return PlanUnitStatus.done;
    }
    if (quotaDone > 0 || attempt > 0 || current == PlanUnitStatus.inProgress) {
      return PlanUnitStatus.inProgress;
    }
    return PlanUnitStatus.pending;
  }

  Future<Set<String>> _cardIdsOfJob(String jobId) async {
    final List<GenerationCardRow> rows = await (database.select(
      database.generationCards,
    )..where((table) => table.jobId.equals(jobId))).get();
    return <String>{for (final GenerationCardRow row in rows) row.cardId};
  }

  Future<int> _acceptedCount(String jobId) async {
    final List<GenerationCardRow> rows = await (database.select(
      database.generationCards,
    )..where((table) => table.jobId.equals(jobId))).get();
    return rows.length;
  }

  /// Best-effort синхронизация живого представления LEGACY-UI.
  ///
  /// Источник истины — таблицы плана; `generation_jobs` только отражает
  /// прогресс для старого экрана заданий. Сбой синхронизации не откатывает
  /// принятые карточки и не валит прогон (как и существующее поведение,
  /// ADR-059): значения пересчитаются следующим сохранением.
  Future<void> _syncJobBestEffort(
    String jobId, {
    String? status,
    int? cardsCount,
    int? tokensUsed,
    String? errorCode,
    bool clearErrorCode = false,
  }) async {
    try {
      await (database.update(
        database.generationJobs,
      )..where((table) => table.id.equals(jobId))).write(
        GenerationJobsCompanion(
          status: status == null
              ? const Value<String>.absent()
              : Value<String>(status),
          cardsCount: cardsCount == null
              ? const Value<int?>.absent()
              : Value<int?>(cardsCount),
          tokensUsed: tokensUsed == null
              ? const Value<int?>.absent()
              : Value<int?>(tokensUsed),
          errorCode: clearErrorCode
              ? const Value<String?>(null)
              : errorCode == null
              ? const Value<String?>.absent()
              : Value<String?>(errorCode),
        ),
      );
    } on Object {
      // Осознанно best-effort: отражение для UI не должно откатывать принятое.
    }
  }

  GeneratedCard _decodeCard(String raw) {
    final Object? decoded;
    try {
      decoded = jsonDecode(raw);
    } on FormatException {
      throw const FormatException('card_json — не JSON');
    }
    if (decoded is! Map<String, Object?>) {
      throw const FormatException('card_json — не JSON-объект');
    }
    return decodeGeneratedCardJson(decoded);
  }

  TargetKind _targetKind(String wire) {
    final TargetKind? kind = TargetKind.fromWire(wire);
    if (kind == null) {
      throw FormatException('Неизвестный вид элемента покрытия: $wire');
    }
    return kind;
  }

  CoverageStatus _coverageStatus(String raw) {
    for (final CoverageStatus status in CoverageStatus.values) {
      if (status.name == raw) return status;
    }
    throw FormatException('Неизвестный статус элемента покрытия: $raw');
  }

  CardReasonCode _reasonCode(String wire) {
    for (final CardReasonCode reason in CardReasonCode.values) {
      if (reason.wireName == wire) return reason;
    }
    throw FormatException('Неизвестная причина отказа: $wire');
  }

  List<String> _cardIds(String raw) {
    final Object? decoded;
    try {
      decoded = jsonDecode(raw);
    } on FormatException {
      throw const FormatException('card_ids_json — не JSON');
    }
    if (decoded is! List<Object?>) {
      throw const FormatException('card_ids_json — не JSON-массив');
    }
    return <String>[
      for (final Object? value in decoded)
        if (value is String && value.isNotEmpty)
          value
        else
          throw const FormatException('card_ids_json: card_id — не строка'),
    ];
  }

  Set<String> _termsOf(
    Map<String, GeneratedCard> cardsById, {
    required CoverageElement element,
    required String cardId,
  }) {
    final GeneratedCard? card = cardsById[cardId];
    if (card == null) {
      throw FormatException(
        'Покрытие элемента ${element.id} ссылается на отсутствующую '
        'карточку $cardId',
      );
    }
    return matchedCoverageTerms(
      anchor: element.anchor,
      cardText: '${card.front}\n${card.back}',
    );
  }

  static int _coverageRank(CoverageStatus status) => switch (status) {
    CoverageStatus.uncovered => 0,
    CoverageStatus.partial => 1,
    CoverageStatus.covered => 2,
  };

  static int _unitRank(Map<String, int> order, String unitId) =>
      order[unitId] ?? 1 << 30;

  static int _max(int a, int b) => a > b ? a : b;

  static String _elementKey(String unitId, String elementId) =>
      '$unitId\u0000$elementId';

  GenerationException _storageError(String action, Object error) {
    return GenerationException(
      GenerationErrorCode.storageUnavailable,
      details: '$action: ${error.runtimeType}: $error',
      failureReason: GenerationFailureReason.storage,
    );
  }
}

/// Карточка части, готовящаяся к записи (ключ + стабильный id + хеш).
final class _PendingCard {
  const _PendingCard({
    required this.index,
    required this.cardId,
    required this.card,
    required this.contentHash,
  });

  final int index;
  final String cardId;
  final GeneratedCard card;
  final String contentHash;
}
