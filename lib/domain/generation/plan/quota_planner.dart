/// P2: планировщик квот по юнитам — без скрытого предела ёмкости.
///
/// Главное правило:
/// * `capEstimate` — **только предварительная оценка** для UI («предварительно
///   ≈ M»), не ограничивает генерацию и не участвует в остановке;
/// * `capPlanning` — **только предпочтение** первой раскладки: юниты ниже своей
///   оценки получают квоту первыми; это не предел;
/// * единственная граница исчерпания — эмпирическая (P4), не здесь.
///
/// Планировщик либо даёт `QuotaPlan` с `Σtarget == N`, либо
/// `PlanInfeasible(noMaterial)`, если пригодного текста нет вовсе.
/// Промежуточного «PlanShortfall по оценке» не существует.
library;

import 'dart:math' as math;

import 'package:tezo/domain/generation/plan/unit.dart';

/// Сколько символов «полезного» текста приходится на одну карточку.
///
/// Стартовое значение задания P2 (140). Калибровка — на одном документе
/// (`docs/analysis/capacity-calibration.md`); подкручивать C под желаемый
/// результат запрещено.
const int kCapacityCharsPerCard = 140;

/// Минимум полезного текста, чтобы юнит вообще получал квоту.
///
/// Заголовок без содержания («Выводы», 6 символов) не материал: раньше он
/// получал 1 карточку, модель возвращала 0, и заказ 50 честно обрывался на 49.
const int kMinUsableCharsForQuota = 40;

/// Во сколько раз планировочная ёмкость выше оценки.
const double kPlanningCapacityFactor = 1.5;

/// Добавка к планировочной ёмкости (карточек).
const int kPlanningCapacityExtra = 2;

/// Причина невозможности плана.
enum PlanInfeasibleReason {
  /// В материале нет ни одного пригодного юнита.
  noMaterial,
}

/// Результат планирования: план или явная невозможность.
sealed class PlanResult {
  const PlanResult();
}

/// План невозможен (нет пригодного материала).
final class PlanInfeasible extends PlanResult {
  /// Создаёт отказ.
  const PlanInfeasible(this.reason);

  /// Причина.
  final PlanInfeasibleReason reason;

  @override
  String toString() => 'PlanInfeasible(${reason.name})';
}

/// Квота одного юнита.
final class GenerationQuota {
  /// Создаёт квоту.
  const GenerationQuota({
    required this.unitId,
    required this.target,
    required this.stretch,
    required this.eligible,
  }) : assert(target >= 0, 'Квота не может быть отрицательной');

  /// id юнита.
  final String unitId;

  /// Сколько карточек юниту назначено.
  final int target;

  /// true — квота выше предварительной оценки (`capEstimate`).
  final bool stretch;

  /// true — юнит участвовал в раскладке (mass > 0, есть текст, не service).
  final bool eligible;

  @override
  String toString() =>
      'GenerationQuota($unitId, target: $target, stretch: $stretch, '
      'eligible: $eligible)';
}

/// План квот.
final class QuotaPlan extends PlanResult {
  /// Создаёт план; список копируется.
  QuotaPlan({
    required List<GenerationQuota> entries,
    required this.estimatedCapacity,
    required this.stretchCount,
  }) : entries = List<GenerationQuota>.unmodifiable(entries),
       assert(estimatedCapacity >= 0),
       assert(stretchCount >= 0);

  /// Квоты всех юнитов (непригодные — с target 0).
  final List<GenerationQuota> entries;

  /// `Σ capEstimate` — только для UI, в раскладке не участвует.
  final int estimatedCapacity;

  /// Сколько карточек назначено сверх предварительной оценки.
  final int stretchCount;

  /// Сумма целей.
  int get totalTarget => entries.fold<int>(
    0,
    (int sum, GenerationQuota quota) => sum + quota.target,
  );

  /// Квота по id; `null` — юнита нет.
  GenerationQuota? forUnit(String unitId) {
    for (final GenerationQuota quota in entries) {
      if (quota.unitId == unitId) return quota;
    }
    return null;
  }

  @override
  String toString() =>
      'QuotaPlan(${entries.length} юнитов, цель: $totalTarget, '
      'оценка: $estimatedCapacity, stretch: $stretchCount)';
}

/// Кэш плотности по идентичности юнита (P3, ADR-093).
///
/// [UnitMetrics.density] — регекс-проход по всему тексту юнита; в одном прогоне
/// он вызывался заново на каждом `capacityEstimateFor`/`planningCapacityFor`
/// (несколько раз на юнит в `planQuotas` и ещё раз в P-пути). [Unit] иммутабелен,
/// поэтому значение зависит только от объекта: `Expando` не удерживает юнит
/// живым и не переживает пересоздание единиц.
final Expando<double> _unitDensityCache = Expando<double>('unit-density');

/// Плотность юнита с кэшем по идентичности.
double unitDensity(Unit unit) {
  final double? cached = _unitDensityCache[unit];
  if (cached != null) return cached;
  final double value = UnitMetrics.density(unit.text);
  _unitDensityCache[unit] = value;
  return value;
}

/// Предварительная оценка ёмкости юнита: `ceil(usableChars / C · d)`.
///
/// Для служебных и непригодных юнитов — 0: они не входят в ёмкость материала.
int capacityEstimateFor(Unit unit) {
  if (unit.kind == UnitKind.service ||
      unit.mass <= 0 ||
      unit.usableChars <= 0) {
    return 0;
  }
  final double d = unitDensity(unit);
  return (unit.usableChars / kCapacityCharsPerCard * d).ceil();
}

/// Планировочная ёмкость: `capEstimate · 1.5 + 2`.
///
/// Это предпочтение раскладки, а не предел: после шага 3 квоты могут быть
/// выше, если материал позволяет (stretch).
double planningCapacityFor(Unit unit) =>
    capacityEstimateFor(unit) * kPlanningCapacityFactor +
    kPlanningCapacityExtra;

/// Строит план квот на [requestedCards] карточек.
///
/// Инвариант: `QuotaPlan.totalTarget == requestedCards`, если пригодный
/// материал есть. Иначе — [PlanInfeasible] с `noMaterial`.
PlanResult planQuotas({
  required List<Unit> units,
  required int requestedCards,
}) {
  if (requestedCards < 0) {
    throw ArgumentError.value(
      requestedCards,
      'requestedCards',
      'Заказ карточек не может быть отрицательным',
    );
  }
  // Шаг 0: пригодный материал.
  List<Unit> eligible = <Unit>[
    for (final Unit unit in units)
      if (unit.mass > 0 &&
          unit.usableChars >= kMinUsableCharsForQuota &&
          unit.kind != UnitKind.service)
        unit,
  ];
  if (eligible.isEmpty) {
    // Крошечный документ: не отказываем совсем, но квоту получают только
    // реально непустые юниты.
    eligible = <Unit>[
      for (final Unit unit in units)
        if (unit.mass > 0 &&
            unit.usableChars > 0 &&
            unit.kind != UnitKind.service)
          unit,
    ];
    if (eligible.isEmpty) {
      return const PlanInfeasible(PlanInfeasibleReason.noMaterial);
    }
  }
  final int totalCapacity = eligible.fold<int>(
    0,
    (int sum, Unit unit) => sum + capacityEstimateFor(unit),
  );
  if (requestedCards == 0) {
    // Пустой план — не ошибка: заказ 0 не требует квот.
    return QuotaPlan(
      entries: const <GenerationQuota>[],
      estimatedCapacity: 0,
      stretchCount: 0,
    );
  }

  final int k = eligible.length;
  final List<int> q = List<int>.filled(k, 0);
  // Шаг 1: минимум по 1, при N < K — только топ-N по массе.
  if (requestedCards >= k) {
    q.fillRange(0, k, 1);
  } else {
    final List<int> order = _orderByMass(eligible);
    for (var i = 0; i < requestedCards; i++) {
      q[order[i]] = 1;
    }
  }
  // Шаг 2: остаток — по массе методом наибольших остатков.
  final int floorSum = q.fold<int>(0, (int sum, int value) => sum + value);
  final int remainder = requestedCards - floorSum;
  if (remainder > 0) {
    _addByMass(q, eligible, remainder);
  }
  // Шаг 3: вода наверх — предпочтение, не отсечение.
  _waterToPlanningCapacity(q, eligible);
  // Шаг 4: страховка инварианта (Σq = N): если раскладка почему-то не добрала,
  // остаток распределяется по массе и помечается stretch.
  final int afterWater = q.fold<int>(0, (int sum, int value) => sum + value);
  if (afterWater < requestedCards) {
    _addByMass(q, eligible, requestedCards - afterWater);
  }

  final Map<Unit, int> eligibleIndex = <Unit, int>{
    for (var i = 0; i < k; i++) eligible[i]: i,
  };
  final List<GenerationQuota> entries = <GenerationQuota>[];
  for (final Unit unit in units) {
    final int index = eligibleIndex[unit] ?? -1;
    final bool isEligible = index >= 0;
    final int target = isEligible ? q[index] : 0;
    final int cap = isEligible ? capacityEstimateFor(unit) : 0;
    entries.add(
      GenerationQuota(
        unitId: unit.id,
        target: target,
        stretch: target > cap,
        eligible: isEligible,
      ),
    );
  }
  return QuotaPlan(
    entries: entries,
    estimatedCapacity: totalCapacity,
    stretchCount: math.max(0, requestedCards - totalCapacity),
  );
}

/// Индексы юнитов по убыванию массы; при равенстве — по порядку входа.
List<int> _orderByMass(List<Unit> units) {
  final List<int> order = List<int>.generate(units.length, (int i) => i);
  order.sort((int a, int b) {
    final int byMass = units[b].mass.compareTo(units[a].mass);
    return byMass != 0 ? byMass : a.compareTo(b);
  });
  return order;
}

/// Раздаёт [amount] по массе методом наибольших остатков.
void _addByMass(List<int> q, List<Unit> units, int amount) {
  if (amount <= 0) return;
  final double totalMass = units.fold<double>(
    0,
    (double sum, Unit unit) => sum + unit.mass,
  );
  if (totalMass <= 0) {
    q[0] += amount;
    return;
  }
  final List<double> fractions = List<double>.filled(units.length, 0);
  var assigned = 0;
  for (var i = 0; i < units.length; i++) {
    final double exact = amount * units[i].mass / totalMass;
    final int base = exact.floor();
    q[i] += base;
    fractions[i] = exact - base;
    assigned += base;
  }
  var left = amount - assigned;
  if (left <= 0) return;
  final List<int> order = List<int>.generate(units.length, (int i) => i);
  order.sort((int a, int b) {
    final int byFraction = fractions[b].compareTo(fractions[a]);
    if (byFraction != 0) return byFraction;
    final int byMass = units[b].mass.compareTo(units[a].mass);
    return byMass != 0 ? byMass : a.compareTo(b);
  });
  var cursor = 0;
  while (left > 0) {
    q[order[cursor % order.length]]++;
    left--;
    cursor++;
  }
}

/// Шаг 3: юнит выше `capPlanning` отдаёт излишек юнитам ниже их `capPlanning`.
///
/// Это предпочтение: если получателей нет, излишек остаётся у юнита (иначе
/// пришлось бы выдумывать материал). Перемещение не меняет сумму.
void _waterToPlanningCapacity(List<int> q, List<Unit> units) {
  final List<int> order = _orderByMass(units);
  for (var pass = 0; pass <= units.length; pass++) {
    var moved = false;
    for (final int donor in order) {
      final int donorLimit = planningCapacityFor(units[donor]).ceil();
      if (q[donor] <= donorLimit) continue;
      var surplus = q[donor] - donorLimit;
      for (final int recipient in order) {
        if (recipient == donor) continue;
        final int room =
            planningCapacityFor(units[recipient]).ceil() - q[recipient];
        if (room <= 0) continue;
        final int give = math.min(surplus, room);
        if (give <= 0) continue;
        q[donor] -= give;
        q[recipient] += give;
        surplus -= give;
        moved = true;
        if (surplus <= 0) break;
      }
    }
    if (!moved) break;
  }
}
