import 'package:flutter_test/flutter_test.dart';

import 'package:tezo/domain/generation/generation_report.dart';
import 'package:tezo/domain/generation/generation_result.dart';
import 'package:tezo/domain/generation/generation_run.dart';
import 'package:tezo/domain/generation/replenish_stage.dart';

/// S2-DoD-4: отчёт несёт цену ¥ и cache-hit как nullable-значения, а не как
/// «ноль по умолчанию»; legacy-отчёт без расчёта цены остаётся валидным.
void main() {
  GenerationReport reportOf({
    double? costCny,
    int? promptTokens,
    int? cacheHitTokens,
    int? cacheMissTokens,
  }) {
    return GenerationReport(
      requested: 1,
      accepted: 1,
      stage: GenerationStage.ready,
      reason: ReplenishStopReason.complete,
      reasons: const <String>[],
      unitCoverage: const <UnitCoverage>[],
      tokensByStage: const <GenerationStage, TokenUsage>{
        GenerationStage.generating: TokenUsage(
          promptTokens: 100,
          completionTokens: 50,
          totalTokens: 150,
          cacheHitTokens: 40,
          cacheMissTokens: 60,
        ),
      },
      promptVersions: const <String, String>{},
      duration: const Duration(seconds: 3),
      passes: 1,
      requests: 1,
      costCny: costCny,
      promptTokens: promptTokens,
      cacheHitTokens: cacheHitTokens,
      cacheMissTokens: cacheMissTokens,
    );
  }

  group('GenerationReport: цена и cache-hit (S2-DoD-4)', () {
    test('по умолчанию цена неизвестна — это null, а не 0', () {
      final GenerationReport report = reportOf();
      expect(report.costCny, isNull);
      expect(report.promptTokens, isNull);
      expect(report.cacheHitTokens, isNull);
      expect(report.cacheMissTokens, isNull);
      expect(report.cacheHitPercent, isNull);
    });

    test('доля cache-hit считается по hit + miss', () {
      final GenerationReport report = reportOf(
        costCny: 0.0123,
        promptTokens: 1000,
        cacheHitTokens: 750,
        cacheMissTokens: 250,
      );
      expect(report.costCny, 0.0123);
      expect(report.promptTokens, 1000);
      expect(report.cacheHitPercent, 75);
    });

    test('округление доли до целого процента', () {
      expect(
        reportOf(cacheHitTokens: 2, cacheMissTokens: 3).cacheHitPercent,
        40,
      );
      expect(
        reportOf(cacheHitTokens: 1, cacheMissTokens: 2).cacheHitPercent,
        33,
      );
    });

    test('нулевой вход — доли нет (0 из 0 не процент)', () {
      final GenerationReport report = reportOf(
        cacheHitTokens: 0,
        cacheMissTokens: 0,
      );
      expect(report.cacheHitPercent, isNull);
    });

    test('известные счётчики без цены — цена остаётся null', () {
      final GenerationReport report = reportOf(
        promptTokens: 100,
        cacheHitTokens: 40,
        cacheMissTokens: 60,
      );
      expect(report.costCny, isNull);
      expect(report.cacheHitPercent, 40);
    });
  });
}
