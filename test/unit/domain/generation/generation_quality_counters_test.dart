import 'package:flutter_test/flutter_test.dart';

import 'package:cardflow/domain/generation/generation_job.dart';
import 'package:cardflow/domain/generation/generation_report.dart';
import 'package:cardflow/domain/generation/generation_result.dart';
import 'package:cardflow/domain/generation/generation_run.dart';
import 'package:cardflow/domain/generation/replenish_stage.dart';

/// P5, п. 7 и 4д: счётчики качества в результате и отчёте прогона.
void main() {
  group('GenerationRunResult: счётчики P5', () {
    const GenerationRunResult defaults = GenerationRunResult(
      jobId: 'job',
      status: GenerationJobStatus.done,
      cards: <Never>[],
      failures: <Never>[],
      tokensUsed: 0,
      estimatedTokens: 0,
      duplicatesRemoved: 0,
      chunkCount: 0,
      cancelled: false,
    );

    test('по умолчанию нули — старые результаты не меняются', () {
      expect(defaults.answerInFrontDropped, 0);
      expect(defaults.duplicatesDropped, 0);
      expect(defaults.excerptNotInUnitDropped, 0);
      expect(defaults.crossUnitLeak, 0);
    });

    test('значения сохраняются раздельно', () {
      const GenerationRunResult result = GenerationRunResult(
        jobId: 'job',
        status: GenerationJobStatus.done,
        cards: <Never>[],
        failures: <Never>[],
        tokensUsed: 0,
        estimatedTokens: 0,
        duplicatesRemoved: 7,
        chunkCount: 0,
        cancelled: false,
        answerInFrontDropped: 2,
        duplicatesDropped: 3,
        excerptNotInUnitDropped: 4,
        crossUnitLeak: 5,
      );
      expect(result.answerInFrontDropped, 2);
      expect(result.duplicatesDropped, 3);
      expect(result.excerptNotInUnitDropped, 4);
      expect(result.crossUnitLeak, 5);
      expect(
        result.duplicatesRemoved,
        7,
        reason: 'точные дубли и almost-дубли — разные счётчики',
      );
    });
  });

  group('GenerationReport: crossUnitLeak', () {
    GenerationReport report({int crossUnitLeak = 0}) => GenerationReport(
      requested: 10,
      accepted: 10,
      stage: GenerationStage.ready,
      reason: ReplenishStopReason.complete,
      reasons: const <String>[],
      unitCoverage: const <UnitCoverage>[],
      tokensByStage: const <GenerationStage, TokenUsage>{},
      promptVersions: const <String, String>{},
      duration: Duration.zero,
      passes: 1,
      requests: 0,
      crossUnitLeak: crossUnitLeak,
    );

    test('по умолчанию 0', () {
      expect(report().crossUnitLeak, 0);
    });

    test('значение сохраняется', () {
      expect(report(crossUnitLeak: 5).crossUnitLeak, 5);
    });
  });
}
