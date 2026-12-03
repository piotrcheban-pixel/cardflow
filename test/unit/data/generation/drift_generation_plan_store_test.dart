// Хранилище персистентного плана прогона P7.1 (ADR-068).
//
// Проверяется приёмка шага: открытие плана идемпотентно, принятые карточки и
// покрытие пишутся **одной транзакцией** (исключение при записи покрытия
// откатывает и карточки), повтор приёмки не создаёт дублей, rejections
// переживают перезапуск и попадают в `<coverage>`, `saveRound` обновляет статусы
// юнитов, `latestResumableRunId` находит только незавершённый прогон.
import 'dart:convert';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';

import 'package:cardflow/data/db/app_database.dart';
import 'package:cardflow/data/generation/drift_generation_plan_store.dart';
import 'package:cardflow/domain/cards/card.dart';
import 'package:cardflow/domain/generation/acceptance/round_progress.dart';
import 'package:cardflow/domain/generation/acceptance/round_result.dart';
import 'package:cardflow/domain/generation/card_reason_code.dart';
import 'package:cardflow/domain/generation/coverage/coverage_element.dart';
import 'package:cardflow/domain/generation/coverage/coverage_prompt.dart';
import 'package:cardflow/domain/generation/coverage/coverage_state.dart';
import 'package:cardflow/domain/generation/generated_card.dart';
import 'package:cardflow/domain/generation/generation_error.dart';
import 'package:cardflow/domain/generation/generation_job.dart';
import 'package:cardflow/domain/generation/persistence/generation_plan_snapshot.dart';
import 'package:cardflow/domain/generation/persistence/plan_card_id.dart';
import 'package:cardflow/domain/generation/persistence/plan_unit_round_update.dart';
import 'package:cardflow/domain/generation/persistence/plan_unit_status.dart';
import 'package:cardflow/domain/generation/persistence/unit_json.dart';
import 'package:cardflow/domain/generation/plan/quota_planner.dart';
import 'package:cardflow/domain/generation/plan/selected_units.dart';
import 'package:cardflow/domain/generation/plan/unit.dart';

void main() {
  late AppDatabase db;
  late DriftGenerationPlanStore store;

  const String jobId = 'job-p7-1';
  final DateTime fixedNow = DateTime.utc(2026, 12, 1, 9);

  setUp(() {
    db = AppDatabase.inMemory();
    store = DriftGenerationPlanStore(db);
  });

  tearDown(() async {
    await db.close();
  });

  Unit testUnit({
    required String id,
    required String text,
    List<String> headingPath = const <String>['Лабораторная работа № 5'],
    UnitKind kind = UnitKind.theory,
  }) => Unit(
    id: id,
    fileId: 'методичка.pdf',
    fileName: 'методичка.pdf',
    headingPath: headingPath,
    pageFrom: 3,
    pageTo: 4,
    charStart: 0,
    charEnd: text.length,
    tokenEstimate: 40,
    mass: 1.2,
    kind: kind,
    text: text,
  );

  SelectedUnits planUnits() => SelectedUnits(
    units: <Unit>[
      testUnit(
        id: 'unit:a',
        text: 'Вопросы к работе 5. Что такое момент силы и как его найти?',
        headingPath: const <String>['Лабораторная работа № 5', 'Вопросы'],
        kind: UnitKind.questions,
      ),
      testUnit(
        id: 'unit:b',
        text: 'Момент силы — это произведение силы на плечо.',
        headingPath: const <String>['Лабораторная работа № 5', 'Теория'],
      ),
      testUnit(
        id: 'unit:c',
        text: 'Титульный лист методички.',
        headingPath: const <String>['Титул'],
        kind: UnitKind.service,
      ),
    ],
  );

  QuotaPlan planQuotas() => QuotaPlan(
    entries: const <GenerationQuota>[
      GenerationQuota(
        unitId: 'unit:a',
        target: 6,
        stretch: false,
        eligible: true,
      ),
      GenerationQuota(
        unitId: 'unit:b',
        target: 4,
        stretch: false,
        eligible: true,
      ),
      GenerationQuota(
        unitId: 'unit:c',
        target: 0,
        stretch: false,
        eligible: false,
      ),
    ],
    estimatedCapacity: 8,
    stretchCount: 2,
  );

  CoverageState planCoverage() =>
      CoverageState.fromElements(const <CoverageElement>[
        CoverageElement(
          id: 'cov:unit:a#0',
          unitId: 'unit:a',
          kind: TargetKind.definition,
          anchor: 'Что такое момент силы и как его найти',
        ),
        CoverageElement(
          id: 'cov:unit:b#0',
          unitId: 'unit:b',
          kind: TargetKind.definition,
          anchor: 'Момент силы — это произведение силы на плечо',
        ),
      ]);

  GeneratedCard card(String front, {String back = 'Ответ из материала'}) =>
      GeneratedCard(
        front: front,
        back: back,
        cardType: CardType.basic,
        unitId: 'unit:a',
        quoteRef: 'цитата',
      );

  Future<void> openDefaultPlan({String id = jobId, DateTime? now}) =>
      store.openPlan(
        jobId: id,
        units: planUnits(),
        quotas: planQuotas(),
        coverage: planCoverage(),
        now: now ?? fixedNow,
        provider: 'deepseek',
        model: 'deepseek-flash',
      );

  /// Элементы покрытия после принятия карточки — ровно то, что store обязан
  /// сохранить в той же транзакции.
  List<CoverageElement> coverageAfter({
    required CoverageState before,
    required GeneratedCard accepted,
    required String cardId,
  }) => before
      .acceptCard(cardId: cardId, front: accepted.front, back: accepted.back)
      .elements;

  Future<GenerationPlanUnitRow?> planUnitRow(String unitId) =>
      (db.select(db.generationPlanUnits)..where(
            (table) => table.jobId.equals(jobId) & table.unitId.equals(unitId),
          ))
          .getSingleOrNull();

  Future<List<GenerationCardRow>> cardRows() =>
      db.select(db.generationCards).get();

  Future<List<GenerationCoverageRejectionRow>> rejectionRows() =>
      db.select(db.generationCoverageRejections).get();

  Future<void> failCoverageUpdate() => db.customStatement(
    'CREATE TRIGGER p7_fail_coverage BEFORE UPDATE ON '
    'generation_coverage_elements BEGIN SELECT RAISE(ABORT, \'boom\'); END;',
  );

  Future<void> dropCoverageTrigger() =>
      db.customStatement('DROP TRIGGER IF EXISTS p7_fail_coverage');

  Future<void> failRejectionInsert() => db.customStatement(
    'CREATE TRIGGER p7_fail_rejection BEFORE INSERT ON '
    'generation_coverage_rejections BEGIN SELECT RAISE(ABORT, \'boom\'); END;',
  );

  Future<void> dropRejectionTrigger() =>
      db.customStatement('DROP TRIGGER IF EXISTS p7_fail_rejection');

  GenerationRoundResult roundResult({
    int accepted = 0,
    int planned = 10,
    Map<String, int> acceptedByUnit = const <String, int>{},
    Map<String, int> remainingQuota = const <String, int>{},
    List<String> exhaustedUnits = const <String>[],
    RoundStopReason stop = RoundStopReason.maxRounds,
  }) => GenerationRoundResult(
    planned: planned,
    accepted: accepted,
    requestedTotal: accepted,
    generatorCalls: 1,
    httpCalls: 1,
    yHat: accepted == 0 ? 1 : 1,
    rounds: 1,
    remaining: planned - accepted,
    rejectedByReason: const <CardReasonCode, int>{},
    shortfall: planned - accepted,
    exhaustedUnits: exhaustedUnits,
    stretchUnits: const <String>[],
    stopReason: stop,
    roundYields: const <RoundYield>[],
    needsFixCards: 0,
    expandedRetryUnits: 0,
    expandedRetryCards: 0,
    redistributionRequests: 0,
    redistributedCards: 0,
    remainingQuotaByUnit: remainingQuota,
    acceptedByUnit: acceptedByUnit,
  );

  group('openPlan', () {
    test('пишет план, покрытие и живое задание generation_jobs', () async {
      await openDefaultPlan();

      final GenerationPlanUnitRow? unitA = await planUnitRow('unit:a');
      expect(unitA, isNotNull);
      expect(unitA!.orderIndex, 0);
      expect(
        unitA.headingPath,
        encodeHeadingPathJson(const <String>[
          'Лабораторная работа № 5',
          'Вопросы',
        ]),
      );
      expect(unitA.fileName, 'методичка.pdf');
      expect(unitA.unitText, contains('момент силы'));
      expect(unitA.contentHash, unitTextHash(unitA.unitText));
      expect(unitA.quotaTarget, 6);
      expect(unitA.quotaDone, 0);
      expect(unitA.status, PlanUnitStatus.pending.wireName);
      expect(unitA.attempt, 0);

      final GenerationPlanUnitRow? unitC = await planUnitRow('unit:c');
      expect(unitC!.quotaTarget, 0);
      expect(
        unitC.status,
        PlanUnitStatus.done.wireName,
        reason: 'нулевая квота — сразу закрыта, иначе «вечно pending»',
      );

      final GenerationJobRow job = await (db.select(
        db.generationJobs,
      )..where((table) => table.id.equals(jobId))).getSingle();
      expect(job.status, GenerationJobStatus.running.wireName);
      expect(job.provider, 'deepseek');
      expect(job.model, 'deepseek-flash');
      expect(job.createdAt, fixedNow.millisecondsSinceEpoch);

      final List<GenerationCoverageElementRow> elements = await db
          .select(db.generationCoverageElements)
          .get();
      expect(elements, hasLength(2));
      expect(elements.first.elementId, 'cov:unit:a#0');
      expect(elements.first.status, CoverageStatus.uncovered.name);
      expect(elements.first.cardIdsJson, '[]');
      expect(
        await db.select(db.generationRuns).get(),
        isEmpty,
        reason: 'P7-прогон не создаёт строку v3-журнала (изоляция путей)',
      );
    });

    test('повторный openPlan не сбрасывает принятое', () async {
      await openDefaultPlan();
      final GeneratedCard first = card('Что такое момент силы?');
      final String cardId = planCardId(
        jobId: jobId,
        unitId: 'unit:a',
        partIndex: 0,
        attempt: 1,
        cardIndex: 0,
      );
      await store.saveAccepted(
        jobId: jobId,
        unitId: 'unit:a',
        partIndex: 0,
        attempt: 1,
        cards: <GeneratedCard>[first],
        coverageUpdates: coverageAfter(
          before: planCoverage(),
          accepted: first,
          cardId: cardId,
        ),
        now: fixedNow,
      );

      await openDefaultPlan(now: fixedNow.add(const Duration(minutes: 1)));

      final GenerationPlanUnitRow? unitA = await planUnitRow('unit:a');
      expect(unitA!.quotaDone, 1);
      expect(unitA.status, PlanUnitStatus.inProgress.wireName);
      expect(await cardRows(), hasLength(1));
      final GenerationPlanSnapshot? snapshot = await store.loadSnapshot(jobId);
      expect(snapshot!.acceptedCount, 1);
      expect(snapshot.coverage.elements.first.cardIds, <String>[cardId]);
    });

    test('валидирует вход до записи (пустой jobId, квоты без юнита)', () async {
      await expectLater(
        store.openPlan(
          jobId: '',
          units: planUnits(),
          quotas: planQuotas(),
          coverage: planCoverage(),
          now: fixedNow,
        ),
        throwsArgumentError,
      );
      await expectLater(
        store.openPlan(
          jobId: jobId,
          units: planUnits(),
          quotas: QuotaPlan(
            entries: const <GenerationQuota>[
              GenerationQuota(
                unitId: 'unit:unknown',
                target: 1,
                stretch: false,
                eligible: true,
              ),
            ],
            estimatedCapacity: 1,
            stretchCount: 0,
          ),
          coverage: planCoverage(),
          now: fixedNow,
        ),
        throwsArgumentError,
      );
      expect(await db.select(db.generationPlanUnits).get(), isEmpty);
    });
  });

  group('loadSnapshot', () {
    test('возвращает план, покрытие, карточки и остаток', () async {
      await openDefaultPlan();
      final GeneratedCard first = card('Что такое момент силы?');
      final GeneratedCard second = card('Как найти плечо силы?');
      final String cardId1 = planCardId(
        jobId: jobId,
        unitId: 'unit:a',
        partIndex: 0,
        attempt: 1,
        cardIndex: 0,
      );
      final CoverageState acceptedCoverage = planCoverage().acceptCard(
        cardId: cardId1,
        front: first.front,
        back: first.back,
      );
      await store.saveAccepted(
        jobId: jobId,
        unitId: 'unit:a',
        partIndex: 0,
        attempt: 1,
        cards: <GeneratedCard>[first, second],
        coverageUpdates: acceptedCoverage.elements,
        now: fixedNow,
      );

      final GenerationPlanSnapshot? snapshot = await store.loadSnapshot(jobId);
      expect(snapshot, isNotNull);
      expect(snapshot!.jobId, jobId);
      expect(snapshot.status, GenerationJobStatus.running);
      expect(snapshot.plannedCards, 10);
      expect(snapshot.acceptedCount, 2);
      expect(snapshot.remaining, 8);
      expect(snapshot.units, hasLength(3));
      expect(snapshot.units.map((PlanUnitState unit) => unit.unitId), <String>[
        'unit:a',
        'unit:b',
        'unit:c',
      ]);

      final PlanUnitState unitA = snapshot.unitById('unit:a')!;
      expect(unitA.quotaTarget, 6);
      expect(unitA.quotaDone, 2);
      expect(unitA.status, PlanUnitStatus.inProgress);
      expect(unitA.headingPath, <String>['Лабораторная работа № 5', 'Вопросы']);
      expect(unitA.text, contains('момент силы'));
      expect(unitA.contentHash, unitTextHash(unitA.text));

      expect(snapshot.acceptedForUnit('unit:a'), hasLength(2));
      final PlanAcceptedCard accepted = snapshot.acceptedCards.first;
      expect(accepted.cardId, cardId1);
      expect(accepted.partIndex, 0);
      expect(accepted.attempt, 1);
      expect(accepted.cardIndex, 0);
      expect(accepted.card.front, first.front);
      expect(accepted.card.back, first.back);

      expect(snapshot.coverage.elements, hasLength(2));
      final CoverageElement covered = snapshot.coverage.elements.first;
      expect(covered.id, 'cov:unit:a#0');
      expect(covered.cardIds, <String>[cardId1]);
    });

    test(
      'null для неизвестного прогона; битый card_json — FormatException',
      () async {
        expect(await store.loadSnapshot('нет-такого'), isNull);

        await openDefaultPlan();
        await store.saveAccepted(
          jobId: jobId,
          unitId: 'unit:a',
          partIndex: 0,
          attempt: 1,
          cards: <GeneratedCard>[card('Вопрос')],
          coverageUpdates: const <CoverageElement>[],
          now: fixedNow,
        );
        await db.customStatement(
          "UPDATE generation_cards SET card_json = '{' WHERE job_id = '$jobId'",
        );
        await expectLater(store.loadSnapshot(jobId), throwsFormatException);
      },
    );

    test(
      'накопленные термы покрытия восстанавливаются по принятым карточкам',
      () async {
        // Юнит с четырьмя термами в якоре: первая карточка даёт 2/4 (partial),
        // вторая должна замкнуть покрытие. Если store восстановит покрытие без
        // накопленных термов, вторая карточка даст 2/4 и останется partial.
        final Unit unit = testUnit(
          id: 'unit:alpha',
          text: 'альфа бета гамма дельта',
        );
        final CoverageState coverage = CoverageState.fromElements(
          const <CoverageElement>[
            CoverageElement(
              id: 'cov:unit:alpha#0',
              unitId: 'unit:alpha',
              kind: TargetKind.definition,
              anchor: 'альфа бета гамма дельта',
            ),
          ],
        );
        await store.openPlan(
          jobId: jobId,
          units: SelectedUnits(units: <Unit>[unit]),
          quotas: QuotaPlan(
            entries: const <GenerationQuota>[
              GenerationQuota(
                unitId: 'unit:alpha',
                target: 5,
                stretch: false,
                eligible: true,
              ),
            ],
            estimatedCapacity: 5,
            stretchCount: 0,
          ),
          coverage: coverage,
          now: fixedNow,
        );

        final GeneratedCard first = card('альфа бета?', back: 'ответ');
        final String cardId = planCardId(
          jobId: jobId,
          unitId: 'unit:alpha',
          partIndex: 0,
          attempt: 1,
          cardIndex: 0,
        );
        await store.saveAccepted(
          jobId: jobId,
          unitId: 'unit:alpha',
          partIndex: 0,
          attempt: 1,
          cards: <GeneratedCard>[first],
          coverageUpdates: coverage
              .acceptCard(cardId: cardId, front: first.front, back: first.back)
              .elements,
          now: fixedNow,
        );

        final GenerationPlanSnapshot snapshot = (await store.loadSnapshot(
          jobId,
        ))!;
        expect(
          snapshot.coverage.elements.single.status,
          CoverageStatus.partial,
        );

        final CoverageState continued = snapshot.coverage.acceptCard(
          cardId: 'card-later',
          front: 'гамма дельта?',
          back: 'ответ',
        );
        expect(continued.elements.single.status, CoverageStatus.covered);
      },
    );
  });

  group('saveAccepted: идемпотентность', () {
    test('повтор с теми же ключами не создаёт дублей', () async {
      await openDefaultPlan();
      final GeneratedCard first = card('Что такое момент силы?');
      final String cardId = planCardId(
        jobId: jobId,
        unitId: 'unit:a',
        partIndex: 0,
        attempt: 1,
        cardIndex: 0,
      );
      final List<CoverageElement> updates = coverageAfter(
        before: planCoverage(),
        accepted: first,
        cardId: cardId,
      );

      for (var repeat = 0; repeat < 2; repeat++) {
        await store.saveAccepted(
          jobId: jobId,
          unitId: 'unit:a',
          partIndex: 0,
          attempt: 1,
          cards: <GeneratedCard>[first],
          coverageUpdates: updates,
          now: fixedNow,
        );
      }

      expect(await cardRows(), hasLength(1));
      final GenerationPlanUnitRow unitA = (await planUnitRow('unit:a'))!;
      expect(unitA.quotaDone, 1);
      final GenerationCoverageElementRow elementA = await (db.select(
        db.generationCoverageElements,
      )..where((table) => table.elementId.equals('cov:unit:a#0'))).getSingle();
      final List<Object?> cardIds =
          jsonDecode(elementA.cardIdsJson) as List<Object?>;
      expect(cardIds, <Object?>[cardId]);
    });

    test(
      'повтор с другим содержимым той же части — StateError, без записи',
      () async {
        await openDefaultPlan();
        final GeneratedCard first = card('Первый вопрос');
        final String cardId = planCardId(
          jobId: jobId,
          unitId: 'unit:a',
          partIndex: 0,
          attempt: 1,
          cardIndex: 0,
        );
        await store.saveAccepted(
          jobId: jobId,
          unitId: 'unit:a',
          partIndex: 0,
          attempt: 1,
          cards: <GeneratedCard>[first],
          coverageUpdates: coverageAfter(
            before: planCoverage(),
            accepted: first,
            cardId: cardId,
          ),
          now: fixedNow,
        );

        await expectLater(
          store.saveAccepted(
            jobId: jobId,
            unitId: 'unit:a',
            partIndex: 0,
            attempt: 1,
            cards: <GeneratedCard>[card('Совсем другой вопрос')],
            coverageUpdates: const <CoverageElement>[],
            now: fixedNow,
          ),
          throwsA(isA<StateError>()),
        );
        final List<GenerationCardRow> rows = await cardRows();
        expect(rows, hasLength(1));
        expect(rows.single.cardId, cardId);
        expect(rows.single.cardJson, contains('Первый вопрос'));
      },
    );

    test('приёмка следующей части с attempt=2 дописывает карточки', () async {
      await openDefaultPlan();
      final GeneratedCard first = card('Вопрос части 0');
      final GeneratedCard second = card('Вопрос части 1');
      for (var index = 0; index < 2; index++) {
        final GeneratedCard current = index == 0 ? first : second;
        await store.saveAccepted(
          jobId: jobId,
          unitId: 'unit:a',
          partIndex: index,
          attempt: index == 0 ? 1 : 2,
          cards: <GeneratedCard>[current],
          coverageUpdates: const <CoverageElement>[],
          now: fixedNow,
        );
      }
      final GenerationPlanUnitRow unitA = (await planUnitRow('unit:a'))!;
      expect(unitA.quotaDone, 2);
      expect(
        unitA.attempt,
        2,
        reason: 'attempt юнита — максимум по попыткам частей',
      );
    });
  });

  group('saveAccepted: атомарность', () {
    test('исключение при записи покрытия откатывает и карточки', () async {
      await openDefaultPlan();
      final GeneratedCard first = card('Что такое момент силы?');
      final String cardId = planCardId(
        jobId: jobId,
        unitId: 'unit:a',
        partIndex: 0,
        attempt: 1,
        cardIndex: 0,
      );
      final List<CoverageElement> updates = coverageAfter(
        before: planCoverage(),
        accepted: first,
        cardId: cardId,
      );
      await failCoverageUpdate();
      addTearDown(dropCoverageTrigger);

      await expectLater(
        store.saveAccepted(
          jobId: jobId,
          unitId: 'unit:a',
          partIndex: 0,
          attempt: 1,
          cards: <GeneratedCard>[first],
          coverageUpdates: updates,
          now: fixedNow,
        ),
        throwsA(isA<GenerationException>()),
      );

      expect(
        await cardRows(),
        isEmpty,
        reason: 'карточки юнита записаны в той же транзакции — откат общий',
      );
      final GenerationPlanUnitRow unitA = (await planUnitRow('unit:a'))!;
      expect(unitA.quotaDone, 0);
      expect(unitA.status, PlanUnitStatus.pending.wireName);

      // После снятия триггера приёмка проходит и пишет всё вместе.
      await dropCoverageTrigger();
      await store.saveAccepted(
        jobId: jobId,
        unitId: 'unit:a',
        partIndex: 0,
        attempt: 1,
        cards: <GeneratedCard>[first],
        coverageUpdates: updates,
        now: fixedNow,
      );
      expect(await cardRows(), hasLength(1));
      expect((await planUnitRow('unit:a'))!.quotaDone, 1);
    });

    test(
      'исключение при записи rejections откатывает карточки и покрытие',
      () async {
        await openDefaultPlan();
        final GeneratedCard first = card('Что такое момент силы?');
        final String cardId = planCardId(
          jobId: jobId,
          unitId: 'unit:a',
          partIndex: 0,
          attempt: 1,
          cardIndex: 0,
        );
        await failRejectionInsert();
        addTearDown(dropRejectionTrigger);

        await expectLater(
          store.saveAccepted(
            jobId: jobId,
            unitId: 'unit:a',
            partIndex: 0,
            attempt: 1,
            cards: <GeneratedCard>[first],
            coverageUpdates: coverageAfter(
              before: planCoverage(),
              accepted: first,
              cardId: cardId,
            ),
            rejections: const <CoverageRejection>[
              CoverageRejection(
                unitId: 'unit:a',
                frontHash: 'abcd1234',
                reason: CardReasonCode.answerInFront,
              ),
            ],
            now: fixedNow,
          ),
          throwsA(isA<GenerationException>()),
        );
        expect(await cardRows(), isEmpty);
        expect(await rejectionRows(), isEmpty);
        expect((await planUnitRow('unit:a'))!.quotaDone, 0);
      },
    );
  });

  group('rejections', () {
    test(
      'saveRejections идемпотентен и восстанавливается в loadSnapshot',
      () async {
        await openDefaultPlan();
        const CoverageRejection rejection = CoverageRejection(
          unitId: 'unit:a',
          frontHash: 'abcd1234',
          reason: CardReasonCode.answerInFront,
        );
        for (var repeat = 0; repeat < 2; repeat++) {
          await store.saveRejections(
            jobId: jobId,
            rejections: const <CoverageRejection>[rejection],
            now: fixedNow,
          );
        }

        final List<GenerationCoverageRejectionRow> rows = await rejectionRows();
        expect(rows, hasLength(1));
        expect(rows.single.unitId, 'unit:a');
        expect(rows.single.elementId, '', reason: 'отказ на уровне юнита');
        expect(rows.single.contentHash, 'abcd1234');
        expect(rows.single.reason, CardReasonCode.answerInFront.wireName);

        final GenerationPlanSnapshot snapshot = (await store.loadSnapshot(
          jobId,
        ))!;
        expect(snapshot.coverage.rejections, <CoverageRejection>[rejection]);

        // Смысл хранения: после resume `<coverage>` юнита печатает
        // «hash — reason», и модель не переспрашивает уже отклонённое.
        final String coverageBlock = buildPromptContextBlocks(
          coverage: snapshot.coverage,
          unitId: 'unit:a',
        ).coverage;
        expect(coverageBlock, contains('abcd1234'));
        expect(coverageBlock, contains(CardReasonCode.answerInFront.wireName));
      },
    );

    test('rejections из saveAccepted пишутся той же транзакцией', () async {
      await openDefaultPlan();
      final GeneratedCard first = card('Что такое момент силы?');
      final String cardId = planCardId(
        jobId: jobId,
        unitId: 'unit:a',
        partIndex: 0,
        attempt: 1,
        cardIndex: 0,
      );
      await store.saveAccepted(
        jobId: jobId,
        unitId: 'unit:a',
        partIndex: 0,
        attempt: 1,
        cards: <GeneratedCard>[first],
        coverageUpdates: coverageAfter(
          before: planCoverage(),
          accepted: first,
          cardId: cardId,
        ),
        rejections: const <CoverageRejection>[
          CoverageRejection(
            unitId: 'unit:a',
            frontHash: 'deadbeef',
            reason: CardReasonCode.notAtomic,
          ),
        ],
        now: fixedNow,
      );
      expect(await rejectionRows(), hasLength(1));
      final GenerationPlanSnapshot snapshot = (await store.loadSnapshot(
        jobId,
      ))!;
      expect(snapshot.coverage.rejections.single.frontHash, 'deadbeef');
    });

    test('чужой юнит/пустой хеш — ArgumentError до записи', () async {
      await openDefaultPlan();
      await expectLater(
        store.saveRejections(
          jobId: jobId,
          rejections: const <CoverageRejection>[
            CoverageRejection(
              unitId: 'unit:unknown',
              frontHash: 'abcd1234',
              reason: CardReasonCode.notAtomic,
            ),
          ],
          now: fixedNow,
        ),
        throwsArgumentError,
      );
      await expectLater(
        store.saveRejections(
          jobId: jobId,
          rejections: const <CoverageRejection>[
            CoverageRejection(
              unitId: 'unit:a',
              frontHash: '',
              reason: CardReasonCode.notAtomic,
            ),
          ],
          now: fixedNow,
        ),
        throwsArgumentError,
      );
      expect(await rejectionRows(), isEmpty);
    });
  });

  group('saveRound', () {
    test('обновляет квоты, статусы, attempt/streak и задание', () async {
      await openDefaultPlan();
      await store.saveRound(
        jobId: jobId,
        result: roundResult(
          accepted: 4,
          acceptedByUnit: const <String, int>{
            'unit:a': 3,
            'unit:b': 1,
            'unit:c': 0,
          },
          remainingQuota: const <String, int>{
            'unit:a': 3,
            'unit:b': 3,
            'unit:c': 0,
          },
          exhaustedUnits: const <String>['unit:b'],
        ),
        updates: const <PlanUnitRoundUpdate>[
          PlanUnitRoundUpdate(
            unitId: 'unit:a',
            attempt: 2,
            fewFactsStreak: 0,
            topUpAttempts: 1,
          ),
          PlanUnitRoundUpdate(
            unitId: 'unit:b',
            attempt: 1,
            fewFactsStreak: 2,
            topUpAttempts: 1,
            status: PlanUnitStatus.exhausted,
            lastReason: 'fewFacts',
          ),
        ],
        now: fixedNow,
      );

      final GenerationPlanUnitRow unitA = (await planUnitRow('unit:a'))!;
      expect(unitA.quotaDone, 3);
      expect(unitA.status, PlanUnitStatus.inProgress.wireName);
      expect(unitA.attempt, 2);
      expect(unitA.topUpAttempts, 1);
      final GenerationPlanUnitRow unitB = (await planUnitRow('unit:b'))!;
      expect(unitB.quotaDone, 1);
      expect(unitB.status, PlanUnitStatus.exhausted.wireName);
      expect(unitB.fewFactsStreak, 2);
      expect(unitB.lastReason, 'fewFacts');
      expect(
        (await planUnitRow('unit:c'))!.status,
        PlanUnitStatus.done.wireName,
      );

      final GenerationJobRow job = await (db.select(
        db.generationJobs,
      )..where((table) => table.id.equals(jobId))).getSingle();
      expect(job.status, GenerationJobStatus.partial.wireName);
      expect(job.cardsCount, 4);
    });

    test('закрытый прогон → done; errorCode → error + error_code', () async {
      await openDefaultPlan();
      await store.saveRound(
        jobId: jobId,
        result: roundResult(
          accepted: 10,
          acceptedByUnit: const <String, int>{
            'unit:a': 6,
            'unit:b': 4,
            'unit:c': 0,
          },
          remainingQuota: const <String, int>{
            'unit:a': 0,
            'unit:b': 0,
            'unit:c': 0,
          },
          stop: RoundStopReason.done,
        ),
        now: fixedNow,
      );
      GenerationJobRow job = await (db.select(
        db.generationJobs,
      )..where((table) => table.id.equals(jobId))).getSingle();
      expect(job.status, GenerationJobStatus.done.wireName);
      expect(
        (await planUnitRow('unit:a'))!.status,
        PlanUnitStatus.done.wireName,
      );

      await openDefaultPlan(id: 'job-p7-error');
      await store.saveRound(
        jobId: 'job-p7-error',
        result: roundResult(
          accepted: 2,
          acceptedByUnit: const <String, int>{
            'unit:a': 2,
            'unit:b': 0,
            'unit:c': 0,
          },
          remainingQuota: const <String, int>{
            'unit:a': 4,
            'unit:b': 4,
            'unit:c': 0,
          },
        ),
        errorCode: 'badRequest',
        now: fixedNow,
      );
      job = await (db.select(
        db.generationJobs,
      )..where((table) => table.id.equals('job-p7-error'))).getSingle();
      expect(job.status, GenerationJobStatus.error.wireName);
      expect(job.errorCode, 'badRequest');
    });

    test('терминальный статус не понижается следующим раундом', () async {
      await openDefaultPlan();
      await store.saveRound(
        jobId: jobId,
        result: roundResult(
          accepted: 1,
          acceptedByUnit: const <String, int>{
            'unit:a': 0,
            'unit:b': 1,
            'unit:c': 0,
          },
          remainingQuota: const <String, int>{
            'unit:a': 6,
            'unit:b': 3,
            'unit:c': 0,
          },
          exhaustedUnits: const <String>['unit:b'],
        ),
        updates: const <PlanUnitRoundUpdate>[
          PlanUnitRoundUpdate(
            unitId: 'unit:b',
            status: PlanUnitStatus.exhausted,
          ),
        ],
        now: fixedNow,
      );
      await store.saveRound(
        jobId: jobId,
        result: roundResult(
          accepted: 1,
          acceptedByUnit: const <String, int>{
            'unit:a': 0,
            'unit:b': 1,
            'unit:c': 0,
          },
          remainingQuota: const <String, int>{
            'unit:a': 6,
            'unit:b': 3,
            'unit:c': 0,
          },
        ),
        now: fixedNow.add(const Duration(minutes: 1)),
      );
      expect(
        (await planUnitRow('unit:b'))!.status,
        PlanUnitStatus.exhausted.wireName,
        reason: 'exhausted/failed не «воскресают» раундом без исчерпания',
      );
    });

    test('неизвестный юнит в updates — ArgumentError', () async {
      await openDefaultPlan();
      await expectLater(
        store.saveRound(
          jobId: jobId,
          result: roundResult(),
          updates: const <PlanUnitRoundUpdate>[
            PlanUnitRoundUpdate(unitId: 'unit:unknown', attempt: 1),
          ],
          now: fixedNow,
        ),
        throwsArgumentError,
      );
    });
  });

  group('чекпойнт и закрытие прогона P7.3', () {
    test(
      'saveRoundCheckpoint пишет статусы, но оставляет job running',
      () async {
        await openDefaultPlan();
        await store.saveRoundCheckpoint(
          jobId: jobId,
          checkpoint: RoundCheckpoint(
            planned: 10,
            accepted: 4,
            round: 1,
            acceptedByUnit: const <String, int>{
              'unit:a': 3,
              'unit:b': 1,
              'unit:c': 0,
            },
            remainingQuotaByUnit: const <String, int>{
              'unit:a': 3,
              'unit:b': 3,
              'unit:c': 0,
            },
            exhaustedUnits: const <String>[],
            updates: const <PlanUnitRoundUpdate>[
              PlanUnitRoundUpdate(
                unitId: 'unit:a',
                attempt: 2,
                fewFactsStreak: 0,
                topUpAttempts: 1,
              ),
            ],
          ),
          now: fixedNow,
        );

        final GenerationPlanUnitRow unitA = (await planUnitRow('unit:a'))!;
        expect(unitA.quotaDone, 3);
        expect(unitA.status, PlanUnitStatus.inProgress.wireName);
        expect(unitA.attempt, 2);
        expect(unitA.topUpAttempts, 1);

        final GenerationJobRow job = await (db.select(
          db.generationJobs,
        )..where((table) => table.id.equals(jobId))).getSingle();
        expect(
          job.status,
          GenerationJobStatus.running.wireName,
          reason: 'промежуточный чекпойнт не превращает прогон в partial',
        );
        expect(await store.latestResumableRunId(), jobId);
      },
    );

    test('saveRound(finalRound: false) не закрывает задание', () async {
      await openDefaultPlan();
      await store.saveRound(
        jobId: jobId,
        result: roundResult(
          accepted: 4,
          acceptedByUnit: const <String, int>{
            'unit:a': 3,
            'unit:b': 1,
            'unit:c': 0,
          },
          remainingQuota: const <String, int>{
            'unit:a': 3,
            'unit:b': 3,
            'unit:c': 0,
          },
        ),
        now: fixedNow,
        finalRound: false,
      );

      final GenerationJobRow job = await (db.select(
        db.generationJobs,
      )..where((table) => table.id.equals(jobId))).getSingle();
      expect(job.status, GenerationJobStatus.running.wireName);
      expect((await planUnitRow('unit:a'))!.quotaDone, 3);
    });

    test('markFinished закрывает running как partial, идемпотентно', () async {
      await openDefaultPlan();
      await store.saveAccepted(
        jobId: jobId,
        unitId: 'unit:a',
        partIndex: 0,
        attempt: 1,
        cards: <GeneratedCard>[card('Вопрос 1'), card('Вопрос два')],
        now: fixedNow,
      );

      await store.markFinished(jobId: jobId);
      GenerationJobRow job = await (db.select(
        db.generationJobs,
      )..where((table) => table.id.equals(jobId))).getSingle();
      expect(job.status, GenerationJobStatus.partial.wireName);
      expect(job.cardsCount, 2);
      expect(
        await store.latestResumableRunId(),
        isNull,
        reason: 'завершённый прогон не висит в «Продолжить»',
      );

      await store.markFinished(jobId: jobId);
      job = await (db.select(
        db.generationJobs,
      )..where((table) => table.id.equals(jobId))).getSingle();
      expect(job.status, GenerationJobStatus.partial.wireName);
    });

    test('markFinished закрывает полный план как done', () async {
      await openDefaultPlan();
      await store.saveAccepted(
        jobId: jobId,
        unitId: 'unit:a',
        partIndex: 0,
        attempt: 1,
        cards: <GeneratedCard>[
          for (var index = 0; index < 6; index++) card('Вопрос A$index'),
        ],
        now: fixedNow,
      );
      await store.saveAccepted(
        jobId: jobId,
        unitId: 'unit:b',
        partIndex: 0,
        attempt: 1,
        cards: <GeneratedCard>[
          for (var index = 0; index < 4; index++) card('Вопрос B$index'),
        ],
        now: fixedNow,
      );

      await store.markFinished(jobId: jobId);
      final GenerationJobRow job = await (db.select(
        db.generationJobs,
      )..where((table) => table.id.equals(jobId))).getSingle();
      expect(job.status, GenerationJobStatus.done.wireName);
      expect(job.cardsCount, 10);

      await expectLater(
        store.markFinished(jobId: 'no-such-job'),
        throwsArgumentError,
      );
    });
  });

  group('latestResumableRunId', () {
    test(
      'находит running с незакрытыми юнитами, не находит done/cancelled',
      () async {
        expect(await store.latestResumableRunId(), isNull);

        await openDefaultPlan();
        expect(await store.latestResumableRunId(), jobId);

        await store.saveRound(
          jobId: jobId,
          result: roundResult(
            accepted: 10,
            acceptedByUnit: const <String, int>{
              'unit:a': 6,
              'unit:b': 4,
              'unit:c': 0,
            },
            remainingQuota: const <String, int>{
              'unit:a': 0,
              'unit:b': 0,
              'unit:c': 0,
            },
            stop: RoundStopReason.done,
          ),
          now: fixedNow,
        );
        expect(await store.latestResumableRunId(), isNull);

        await openDefaultPlan(id: 'job-cancelled');
        await (db.update(
          db.generationJobs,
        )..where((table) => table.id.equals('job-cancelled'))).write(
          GenerationJobsCompanion(status: const Value<String>('cancelled')),
        );
        expect(await store.latestResumableRunId(), isNull);
      },
    );

    test('выбирает самый свежий незавершённый прогон', () async {
      await openDefaultPlan();
      await openDefaultPlan(
        id: 'job-newer',
        now: fixedNow.add(const Duration(minutes: 5)),
      );
      // Старший по updated_at план-юнитов — job-newer.
      expect(await store.latestResumableRunId(), 'job-newer');
    });
  });

  test('PlanUnitStatus.fromWire: неизвестный статус — FormatException', () {
    expect(() => PlanUnitStatus.fromWire('weird'), throwsFormatException);
  });
}
