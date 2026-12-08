// P9: сводка результата генерации — приоритет исходов и числа для UI.
//
// Тексты живут в ARB; домен отвечает только «какой исход» и «сколько».
import 'package:flutter_test/flutter_test.dart';

import 'package:tezo/api/generation/generation_plan_builder.dart';
import 'package:tezo/domain/cards/card.dart';
import 'package:tezo/domain/generation/completion_verdict.dart';
import 'package:tezo/domain/generation/generated_card.dart';
import 'package:tezo/domain/generation/generation_error.dart';
import 'package:tezo/domain/generation/generation_job.dart';
import 'package:tezo/domain/generation/generation_ledger.dart';
import 'package:tezo/domain/generation/generation_plan.dart';
import 'package:tezo/domain/generation/generation_report.dart';
import 'package:tezo/domain/generation/generation_result_summary.dart';
import 'package:tezo/domain/generation/generation_result.dart';
import 'package:tezo/domain/generation/generation_run.dart';
import 'package:tezo/domain/generation/images/image_stage_models.dart';
import 'package:tezo/domain/generation/images/image_strategy.dart';
import 'package:tezo/domain/generation/model_capabilities.dart';
import 'package:tezo/domain/generation/replenish_stage.dart';
import 'package:tezo/domain/text/document_format.dart';
import 'package:tezo/domain/text/parsed_document.dart';

/// Результат прогона для тестов сводки.
GenerationRunResult resultOf({
  List<GeneratedCard> cards = const <GeneratedCard>[],
  int? requested,
  int? accepted,
  int failures = 0,
  int retryableFailures = 0,
  List<String> exhaustedSectionIds = const <String>[],
  List<ShortfallKind> reasons = const <ShortfallKind>[],
  GenerationPlan? plan,
  GenerationReport? report,
  int imageResolveFailures = 0,
  int skippedBatches = 0,
}) {
  return GenerationRunResult(
    jobId: 'job-summary',
    status: GenerationJobStatus.partial,
    cards: cards,
    failures: <GenerationChunkFailure>[
      for (var index = 0; index < failures; index++)
        GenerationChunkFailure(
          chunkIndex: index + 1,
          code: GenerationErrorCode.network,
          materialsText: 'фрагмент $index',
          limit: 5,
          retryable: index < retryableFailures,
        ),
    ],
    tokensUsed: 0,
    estimatedTokens: 0,
    duplicatesRemoved: 0,
    chunkCount: 1,
    cancelled: false,
    plan: plan,
    verdict: requested == null
        ? null
        : CompletionVerdict(
            outcome: (accepted ?? cards.length) >= requested
                ? CompletionOutcome.done
                : CompletionOutcome.partial,
            requested: requested,
            accepted: accepted ?? cards.length,
            reasons: reasons,
          ),
    report: report,
    exhaustedSectionIds: exhaustedSectionIds,
    imageResolveFailures: imageResolveFailures,
    skippedBatches: skippedBatches,
  );
}

/// План с настоящим `inputPlan` и заголовком раздела.
GenerationPlan planWithTitle(String title, {int requested = 50}) {
  final String text = 'Текст раздела «$title». Достаточно фактов для карточек.';
  final ParsedDocument document = ParsedDocument(
    format: DocumentFormat.txt,
    fileName: 'лекция.txt',
    text: text,
    sections: <ParsedSection>[
      ParsedSection(start: 0, end: text.length, title: title),
    ],
  );
  return const GenerationPlanBuilder().build(
    documents: <ParsedDocument>[document],
    capabilities: const ModelCapabilities(
      contextWindowTokens: 128000,
      contextSource: CapabilitySource.officialCatalog,
      maxOutputTokens: 8192,
    ),
    requestedCards: requested,
  );
}

/// Минимальный отчёт для проверки стадии изображений и ёмкости.
GenerationReport reportOf({
  required int requested,
  required int accepted,
  ImageStageReport? imageStage,
  Map<ShortfallKind, int> shortfallReasons = const <ShortfallKind, int>{},
  int? materialCapacity,
  int unfilledSlots = 0,
}) {
  final bool complete = accepted >= requested;
  return GenerationReport(
    requested: requested,
    accepted: accepted,
    stage: complete ? GenerationStage.ready : GenerationStage.partial,
    reason: complete
        ? ReplenishStopReason.complete
        : ReplenishStopReason.exhaustedMaterial,
    reasons: const <String>[],
    unitCoverage: const <UnitCoverage>[],
    tokensByStage: const <GenerationStage, TokenUsage>{},
    promptVersions: const <String, String>{},
    duration: Duration.zero,
    passes: 1,
    requests: 1,
    imageStage: imageStage,
    shortfallReasons: shortfallReasons,
    materialCapacity: materialCapacity,
    unfilledSlots: unfilledSlots,
  );
}

void main() {
  group('GenerationResultSummary: пять исходов и fallback', () {
    test('полный успех: принято ровно столько, сколько заказано', () {
      final summary = GenerationResultSummary.fromRunResult(
        resultOf(requested: 3, accepted: 3),
      );

      expect(summary.outcome, GenerationResultOutcome.complete);
      expect(summary.accepted, 3);
      expect(summary.requested, 3);
      expect(summary.failedFragments, 0);
      expect(summary.missingImages, 0);
    });

    test('ошибки фрагментов важнее исчерпанного раздела', () {
      final summary = GenerationResultSummary.fromRunResult(
        resultOf(
          requested: 50,
          accepted: 41,
          failures: 4,
          retryableFailures: 3,
          exhaustedSectionIds: const <String>['s1'],
        ),
      );

      expect(summary.outcome, GenerationResultOutcome.failedFragments);
      expect(summary.accepted, 41);
      expect(summary.requested, 50);
      expect(summary.failedFragments, 4);
      expect(
        summary.retryableFragments,
        3,
        reason: 'повтор предлагается только для повторяемых фрагментов',
      );
    });

    test('исчерпанный раздел: заголовок берётся из plan.inputPlan', () {
      final GenerationPlan plan = planWithTitle('3.2 Материалы', requested: 50);
      final String sectionId =
          plan.inputPlan!.parts.first.sections.first.promptId;
      final summary = GenerationResultSummary.fromRunResult(
        resultOf(
          requested: 50,
          accepted: 48,
          plan: plan,
          exhaustedSectionIds: <String>[sectionId],
        ),
      );

      expect(summary.outcome, GenerationResultOutcome.exhaustedSection);
      expect(summary.exhaustedSectionTitle, '3.2 Материалы');
      expect(summary.accepted, 48);
      expect(summary.requested, 50);
    });

    test('исчерпанный раздел без плана: исход есть, заголовка нет', () {
      final summary = GenerationResultSummary.fromRunResult(
        resultOf(
          requested: 50,
          accepted: 48,
          exhaustedSectionIds: const <String>['s1'],
        ),
      );

      expect(summary.outcome, GenerationResultOutcome.exhaustedSection);
      expect(summary.exhaustedSectionTitle, isNull);
    });

    test('мало фактов: недобор без сбоев и без конкретного раздела', () {
      final summary = GenerationResultSummary.fromRunResult(
        resultOf(
          requested: 50,
          accepted: 27,
          reasons: const <ShortfallKind>[ShortfallKind.exhaustedMaterial],
        ),
      );

      expect(summary.outcome, GenerationResultOutcome.fewFacts);
      expect(summary.accepted, 27);
      expect(summary.requested, 50);
    });

    test('мало фактов: исчерпанные партии legacy — тоже сигнал материала', () {
      final summary = GenerationResultSummary.fromRunResult(
        resultOf(requested: 50, accepted: 30, skippedBatches: 2),
      );

      expect(summary.outcome, GenerationResultOutcome.fewFacts);
    });

    test('fallback: обрыв ответа не называется «мало фактов»', () {
      final summary = GenerationResultSummary.fromRunResult(
        resultOf(
          requested: 5,
          accepted: 3,
          reasons: const <ShortfallKind>[ShortfallKind.truncated],
        ),
      );

      expect(summary.outcome, GenerationResultOutcome.incomplete);
      expect(summary.accepted, 3);
      expect(summary.requested, 5);
    });

    test('картинки: v3-отчёт считает только failed, а не strategy none', () {
      final ImageStageReport imageStage = ImageStageReport(
        entries: <ImageStageEntry>[
          for (var index = 0; index < 6; index++)
            ImageStageEntry(
              index: index,
              status: ImageStageStatus.failed,
              strategy: ImageStrategy.concrete,
              reason: ImageStageReason.notFound,
              hadImageBefore: false,
            ),
          for (var index = 0; index < 3; index++)
            ImageStageEntry(
              index: 6 + index,
              status: ImageStageStatus.noImageNeeded,
              strategy: ImageStrategy.none,
              reason: ImageStageReason.strategyNone,
              hadImageBefore: false,
            ),
        ],
      );
      final summary = GenerationResultSummary.fromRunResult(
        resultOf(
          requested: 50,
          accepted: 50,
          report: reportOf(requested: 50, accepted: 50, imageStage: imageStage),
        ),
      );

      expect(summary.outcome, GenerationResultOutcome.imagesMissing);
      expect(summary.missingImages, 6);
      expect(summary.accepted, 50);
      expect(summary.requested, 50);
    });

    test('картинки legacy: сбои разрешения и imageNotFound', () {
      final summary = GenerationResultSummary.fromRunResult(
        resultOf(
          cards: <GeneratedCard>[
            const GeneratedCard(
              front: 'Вопрос',
              back: 'Ответ',
              cardType: CardType.basic,
              issues: <CardIssueCode>[CardIssueCode.imageNotFound],
            ),
          ],
          requested: 1,
          accepted: 1,
          imageResolveFailures: 2,
        ),
      );

      expect(summary.outcome, GenerationResultOutcome.imagesMissing);
      expect(
        summary.missingImages,
        3,
        reason: '2 сбоя разрешения + 1 карточка с imageNotFound',
      );
    });

    test('авто-режим без заказа: исход полный, число — из списка', () {
      final summary = GenerationResultSummary.fromRunResult(
        resultOf(
          cards: <GeneratedCard>[
            const GeneratedCard(
              front: 'Вопрос',
              back: 'Ответ',
              cardType: CardType.basic,
            ),
          ],
        ),
      );

      expect(summary.outcome, GenerationResultOutcome.complete);
      expect(summary.accepted, 1);
      expect(summary.requested, 0);
    });

    test('числа — из отчёта, даже если список карточек пуст', () {
      final summary = GenerationResultSummary.fromRunResult(
        resultOf(
          requested: 8,
          accepted: 6,
          plan: null,
          report: reportOf(
            requested: 8,
            accepted: 6,
            shortfallReasons: const <ShortfallKind, int>{
              ShortfallKind.exhaustedMaterial: 2,
            },
          ),
        ),
      );

      expect(summary.outcome, GenerationResultOutcome.fewFacts);
      expect(summary.accepted, 6);
      expect(summary.requested, 8);
    });

    test('явная roundsExhausted важнее оценки materialCapacity (GH-02)', () {
      final summary = GenerationResultSummary.fromRunResult(
        resultOf(
          requested: 50,
          accepted: 45,
          reasons: const <ShortfallKind>[ShortfallKind.roundsExhausted],
          report: reportOf(
            requested: 50,
            accepted: 45,
            shortfallReasons: const <ShortfallKind, int>{
              ShortfallKind.roundsExhausted: 5,
            },
            materialCapacity: 40,
          ),
        ),
      );

      expect(
        summary.outcome,
        GenerationResultOutcome.incomplete,
        reason: 'оценка ёмкости не выдаётся за исчерпание материала',
      );
    });

    test('truncated важнее materialCapacity', () {
      final summary = GenerationResultSummary.fromRunResult(
        resultOf(
          requested: 50,
          accepted: 45,
          reasons: const <ShortfallKind>[ShortfallKind.truncated],
          report: reportOf(
            requested: 50,
            accepted: 45,
            shortfallReasons: const <ShortfallKind, int>{
              ShortfallKind.truncated: 5,
            },
            materialCapacity: 40,
          ),
        ),
      );
      expect(summary.outcome, GenerationResultOutcome.incomplete);
    });

    test('только оценка ёмкости без причин — fewFacts', () {
      final summary = GenerationResultSummary.fromRunResult(
        resultOf(
          requested: 50,
          accepted: 45,
          report: reportOf(requested: 50, accepted: 45, materialCapacity: 40),
        ),
      );
      expect(summary.outcome, GenerationResultOutcome.fewFacts);
    });
  });
}
