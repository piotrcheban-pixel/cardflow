import 'package:flutter_test/flutter_test.dart';

import 'package:tezo/api/generation/generation_plan_builder.dart';
import 'package:tezo/domain/generation/model_capabilities.dart';
import 'package:tezo/domain/generation/plan/quota_planner.dart';
import 'package:tezo/domain/generation/plan/selected_units.dart';
import 'package:tezo/domain/generation/plan/unit.dart';
import 'package:tezo/domain/generation/plan/unit_builder.dart';
import 'package:tezo/domain/text/document_format.dart';
import 'package:tezo/domain/text/parsed_document.dart';

/// P3 (ADR-093): лёгкая ветка квот P-пути возвращает **ровно те же** квоты,
/// что и полный `build`, но не строит inventory и раскладку партий.
///
/// Тест фиксирует контракт количества: оптимизация не может изменить
/// распределение заказа по юнитам, иначе это уже потеря качества.
void main() {
  ParsedDocument lecture() {
    const String text = '''
ЛАБОРАТОРНАЯ РАБОТА №1
Цель работы: изучить электрическую цепь постоянного тока.
Закон Ома связывает силу тока, напряжение и сопротивление.
Мощность равна произведению напряжения на силу тока.
Измерения выполняют амперметром и вольтметром.

ЛАБОРАТОРНАЯ РАБОТА №2
Цель работы: исследовать трёхфазную цепь.
При соединении звездой линейное напряжение больше фазного в корень из трёх.
Симметричная нагрузка даёт равные фазные токи.
''';
    return ParsedDocument(
      format: DocumentFormat.txt,
      fileName: 'лекция.txt',
      text: text,
      sections: <ParsedSection>[ParsedSection(start: 0, end: text.length)],
    );
  }

  /// Структурная подпись квот: `QuotaPlan` не переопределяет `==`.
  Map<String, Object?> signature(PlanResult result) {
    final QuotaPlan plan = result as QuotaPlan;
    return <String, Object?>{
      'entries': <String>[
        for (final GenerationQuota entry in plan.entries)
          '${entry.unitId}:${entry.target}',
      ],
      'capacity': plan.estimatedCapacity,
      'stretch': plan.stretchCount,
    };
  }

  test('квоты лёгкой ветки совпадают с полным планом для 1..200 карточек', () {
    final ParsedDocument document = lecture();
    final List<Unit> units = const UnitBuilder().build(<ParsedDocument>[
      document,
    ]);
    expect(units, isNotEmpty);
    final SelectedUnits selected = SelectedUnits(units: units);
    const GenerationPlanBuilder builder = GenerationPlanBuilder();

    for (var requested = 1; requested <= 200; requested++) {
      final full = builder.build(
        documents: <ParsedDocument>[document],
        units: selected,
        capabilities: const ModelCapabilities(),
        requestedCards: requested,
      );
      final light = builder.buildQuotas(
        units: selected,
        requestedCards: requested,
      );
      expect(
        signature(light),
        signature(full.quotas!),
        reason: 'заказ $requested: квоты не должны меняться',
      );
      expect(light, isA<QuotaPlan>());
    }
  });
}
