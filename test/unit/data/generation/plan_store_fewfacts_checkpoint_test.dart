import 'package:flutter_test/flutter_test.dart';

import 'package:tezo/data/db/app_database.dart';
import 'package:tezo/data/generation/drift_generation_plan_store.dart';
import 'package:tezo/domain/cards/card.dart';
import 'package:tezo/domain/generation/acceptance/round_progress.dart';
import 'package:tezo/domain/generation/coverage/coverage_state.dart';
import 'package:tezo/domain/generation/generated_card.dart';
import 'package:tezo/domain/generation/persistence/generation_plan_snapshot.dart';
import 'package:tezo/domain/generation/persistence/plan_unit_status.dart';
import 'package:tezo/domain/generation/plan/quota_planner.dart';
import 'package:tezo/domain/generation/plan/selected_units.dart';
import 'package:tezo/domain/generation/plan/unit.dart';

/// GH-02/P7: исчерпание «сухого» юнита больше не переносит квоту, поэтому
/// `quotaDone <= quotaTarget` держится на чекпойнте, а снимок остаётся
/// возобновляемым. Это прямая проверка закрытия B1 из независимого ревью.
void main() {
  late AppDatabase db;
  late DriftGenerationPlanStore store;

  const String jobId = 'job-fewfacts-p7';
  final DateTime now = DateTime.utc(2026, 12, 7, 9);

  setUp(() {
    db = AppDatabase.inMemory();
    store = DriftGenerationPlanStore(db);
  });

  tearDown(() async {
    await db.close();
  });

  Unit unit(String id, String text) => Unit(
    id: id,
    fileId: 'методичка.pdf',
    fileName: 'методичка.pdf',
    headingPath: <String>['Работа 5', id],
    pageFrom: 3,
    pageTo: 4,
    charStart: 0,
    charEnd: text.length,
    tokenEstimate: 20,
    mass: 1,
    kind: UnitKind.theory,
    text: text,
  );

  GeneratedCard card(String id, {required String front}) =>
      GeneratedCard(front: front, back: 'Ответ $id', cardType: CardType.basic);

  Future<void> openPlan() => store.openPlan(
    jobId: jobId,
    units: SelectedUnits(
      units: <Unit>[
        unit('unit:a', 'Сухой раздел без фактов.'),
        unit('unit:b', 'Раздел с материалом про момент силы.'),
      ],
    ),
    quotas: QuotaPlan(
      entries: const <GenerationQuota>[
        GenerationQuota(
          unitId: 'unit:a',
          target: 20,
          stretch: false,
          eligible: true,
        ),
        GenerationQuota(
          unitId: 'unit:b',
          target: 30,
          stretch: false,
          eligible: true,
        ),
      ],
      estimatedCapacity: 50,
      stretchCount: 0,
    ),
    coverage: CoverageState.empty(),
    now: now,
  );

  test(
    'fewFacts: остаток A не переносится, чекпойнт и снимок валидны',
    () async {
      await openPlan();
      // B закрыл свою квоту; A — «сухой» (fewFacts), приняты только 5 карточек.
      await store.saveAccepted(
        jobId: jobId,
        unitId: 'unit:b',
        partIndex: 0,
        attempt: 1,
        cards: <GeneratedCard>[
          for (var index = 0; index < 30; index++)
            card('b-$index', front: 'Вопрос B $index'),
        ],
        now: now,
      );
      await store.saveAccepted(
        jobId: jobId,
        unitId: 'unit:a',
        partIndex: 0,
        attempt: 1,
        cards: <GeneratedCard>[
          for (var index = 0; index < 5; index++)
            card('a-$index', front: 'Вопрос A $index'),
        ],
        now: now,
      );
      await store.saveRoundCheckpoint(
        jobId: jobId,
        checkpoint: RoundCheckpoint(
          planned: 50,
          accepted: 35,
          round: 1,
          acceptedByUnit: const <String, int>{'unit:a': 5, 'unit:b': 30},
          remainingQuotaByUnit: const <String, int>{'unit:a': 15, 'unit:b': 0},
          exhaustedUnits: const <String>['unit:a'],
        ),
        now: now,
      );

      final GenerationPlanSnapshot snapshot = (await store.loadSnapshot(
        jobId,
      ))!;
      expect(snapshot.units.map((PlanUnitState u) => u.quotaTarget), <int>[
        20,
        30,
      ]);
      expect(snapshot.units.map((PlanUnitState u) => u.quotaDone), <int>[
        5,
        30,
      ]);
      expect(
        snapshot.units.every((PlanUnitState u) => u.quotaDone <= u.quotaTarget),
        isTrue,
        reason: 'P7 запрещает accepted > quotaTarget',
      );
      expect(snapshot.units[0].status, PlanUnitStatus.exhausted);
      expect(snapshot.units[1].status, PlanUnitStatus.done);
      expect(snapshot.acceptedCount, 35);
    },
  );
}
