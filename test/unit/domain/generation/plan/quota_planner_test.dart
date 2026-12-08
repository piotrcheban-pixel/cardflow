import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';

import 'package:tezo/domain/generation/plan/quota_planner.dart';
import 'package:tezo/domain/generation/plan/unit.dart';

/// P2: планировщик квот без скрытого предела ёмкости.
void main() {
  Unit unitOf({
    required String id,
    required int chars,
    double mass = 1,
    UnitKind kind = UnitKind.theory,
    int formulas = 0,
  }) {
    final StringBuffer buffer = StringBuffer();
    for (var i = 0; i < formulas; i++) {
      buffer.write('\$x\$ ');
    }
    final int rest = math.max(1, chars - buffer.length);
    buffer.write('а' * rest);
    final String text = buffer.toString();
    return Unit(
      id: id,
      fileId: 'doc.txt',
      fileName: 'doc.txt',
      headingPath: <String>[id],
      pageFrom: null,
      pageTo: null,
      charStart: 0,
      charEnd: text.length,
      tokenEstimate: text.length ~/ 3,
      mass: mass,
      kind: kind,
      text: text,
    );
  }

  QuotaPlan planOf(PlanResult result) {
    expect(result, isA<QuotaPlan>(), reason: 'план обязан быть выполним');
    return result as QuotaPlan;
  }

  test('N=50, K=1, capEstimate=18: 50 одному, stretch=32, оценка=18', () {
    final QuotaPlan plan = planOf(
      planQuotas(
        units: <Unit>[unitOf(id: 'one', chars: 4000, mass: 10)],
        requestedCards: 50,
      ),
    );
    expect(plan.entries.single.target, 50);
    expect(plan.entries.single.stretch, isTrue);
    expect(plan.stretchCount, 32);
    expect(plan.estimatedCapacity, 18);
    expect(plan.totalTarget, 50);
  });

  test('N=1, K=7: ровно одна карточка у топ-юнита, остальным 0', () {
    final List<Unit> units = <Unit>[
      for (var i = 1; i <= 7; i++)
        unitOf(id: 'u$i', chars: 1000, mass: (8 - i).toDouble()),
    ];
    final QuotaPlan plan = planOf(planQuotas(units: units, requestedCards: 1));
    expect(plan.totalTarget, 1);
    expect(plan.forUnit('u1')!.target, 1);
    for (var i = 2; i <= 7; i++) {
      expect(plan.forUnit('u$i')!.target, 0);
    }
  });

  test('N=7, K=7: каждому ровно 1, stretch = 0', () {
    final List<Unit> units = <Unit>[
      for (var i = 1; i <= 7; i++) unitOf(id: 'u$i', chars: 1000),
    ];
    final QuotaPlan plan = planOf(planQuotas(units: units, requestedCards: 7));
    expect(plan.entries.every((GenerationQuota q) => q.target == 1), isTrue);
    expect(plan.stretchCount, 0);
    expect(plan.totalTarget, 7);
  });

  test('заголовок без содержания (< 40 символов) не получает квоту', () {
    final QuotaPlan plan = planOf(
      planQuotas(
        units: <Unit>[
          unitOf(id: 'heading', chars: 6),
          unitOf(id: 'body', chars: 4000),
        ],
        requestedCards: 5,
      ),
    );
    expect(plan.forUnit('heading')!.target, 0);
    expect(plan.forUnit('body')!.target, 5);
    expect(plan.totalTarget, 5);
  });

  test('N=50, K=3, ΣcapEstimate=40: Σq=50, stretch=10, отказа нет', () {
    final List<Unit> units = <Unit>[
      unitOf(id: 'a', chars: 3100),
      unitOf(id: 'b', chars: 2900),
      unitOf(id: 'c', chars: 2900),
    ];
    final QuotaPlan plan = planOf(planQuotas(units: units, requestedCards: 50));
    expect(plan.estimatedCapacity, 40);
    expect(plan.totalTarget, 50);
    expect(plan.stretchCount, 10);
    expect(plan.entries.map((GenerationQuota q) => q.target).toList(), <int>[
      17,
      17,
      16,
    ]);
  });

  test('N=0 — пустой план, не ошибка', () {
    final PlanResult result = planQuotas(
      units: <Unit>[unitOf(id: 'a', chars: 1000)],
      requestedCards: 0,
    );
    expect(result, isA<QuotaPlan>());
    final QuotaPlan plan = result as QuotaPlan;
    expect(plan.entries, isEmpty);
    expect(plan.totalTarget, 0);
  });

  test('пустой eligible → PlanInfeasible(noMaterial)', () {
    final PlanResult result = planQuotas(
      units: <Unit>[
        unitOf(id: 'service', chars: 1000, kind: UnitKind.service, mass: 5),
        unitOf(id: 'zero', chars: 1000, mass: 0),
      ],
      requestedCards: 10,
    );
    expect(result, isA<PlanInfeasible>());
    expect((result as PlanInfeasible).reason, PlanInfeasibleReason.noMaterial);
  });

  test('service не получает квоту ни при каком N', () {
    for (final int n in <int>[1, 5, 50, 500]) {
      final QuotaPlan plan = planOf(
        planQuotas(
          units: <Unit>[
            unitOf(id: 'content', chars: 2000),
            unitOf(id: 'service', chars: 5000, kind: UnitKind.service, mass: 9),
          ],
          requestedCards: n,
        ),
      );
      expect(plan.forUnit('service')!.target, 0, reason: 'N=$n');
      expect(plan.forUnit('service')!.eligible, isFalse, reason: 'N=$n');
      expect(plan.forUnit('content')!.target, n, reason: 'N=$n');
    }
  });

  test(
    '5 формул на 500 символов дают capEstimate больше, чем без маркеров',
    () {
      final Unit marked = unitOf(id: 'marked', chars: 500, formulas: 5);
      final Unit plain = unitOf(id: 'plain', chars: 500);
      expect(
        capacityEstimateFor(marked),
        greaterThan(capacityEstimateFor(plain)),
      );
      expect(capacityEstimateFor(marked), 8);
      expect(capacityEstimateFor(plain), 3);
    },
  );

  test('property: 500 случайных входов — Σq == N или PlanInfeasible', () {
    final math.Random random = math.Random(42);
    for (var iteration = 0; iteration < 500; iteration++) {
      final int count = 1 + random.nextInt(10);
      final List<Unit> units = <Unit>[
        for (var i = 0; i < count; i++)
          unitOf(
            id: 'u$i',
            chars: 1 + random.nextInt(3000),
            mass: random.nextInt(6).toDouble(),
            kind: UnitKind.values[random.nextInt(UnitKind.values.length)],
            formulas: random.nextInt(4),
          ),
      ];
      final int n = random.nextInt(101);
      final PlanResult result = planQuotas(units: units, requestedCards: n);
      if (result is PlanInfeasible) {
        expect(
          units.any(
            (Unit unit) =>
                unit.mass > 0 &&
                unit.usableChars > 0 &&
                unit.kind != UnitKind.service,
          ),
          isFalse,
          reason: 'отказ допустим только без пригодного материала',
        );
        continue;
      }
      final QuotaPlan plan = result as QuotaPlan;
      expect(plan.totalTarget, n, reason: 'инвариант Σq == N');
      final Map<String, Unit> byId = <String, Unit>{
        for (final Unit unit in units) unit.id: unit,
      };
      for (final GenerationQuota quota in plan.entries) {
        final Unit unit = byId[quota.unitId]!;
        if (unit.mass <= 0 || unit.kind == UnitKind.service) {
          expect(quota.target, 0, reason: 'непригодный юнит не получает квоту');
        }
      }
    }
  });

  test('property: ни один юнит с mass=0 не имеет target > 0', () {
    final math.Random random = math.Random(7);
    for (var iteration = 0; iteration < 200; iteration++) {
      final int count = 1 + random.nextInt(6);
      final List<Unit> units = <Unit>[
        for (var i = 0; i < count; i++)
          unitOf(
            id: 'z$i',
            chars: 1 + random.nextInt(2000),
            mass: i == 0 ? 0 : 1 + random.nextDouble(),
            kind: UnitKind.theory,
          ),
      ];
      final PlanResult result = planQuotas(
        units: units,
        requestedCards: random.nextInt(50) + 1,
      );
      if (result is PlanInfeasible) continue;
      for (final GenerationQuota quota in (result as QuotaPlan).entries) {
        if (quota.unitId == 'z0') {
          expect(quota.target, 0);
          expect(quota.eligible, isFalse);
        }
      }
    }
  });
}
