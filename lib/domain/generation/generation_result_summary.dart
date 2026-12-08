/// P9: сводка результата генерации — один из пяти исходов.
///
/// Чистое правило без Flutter: UI получает готовый исход и числа, а текст
/// берёт из ARB. Приоритет исходов: ошибки фрагментов → исчерпанный раздел →
/// мало фактов; полнота заказа и изображения — после них.
library;

import 'package:tezo/domain/generation/generated_card.dart';
import 'package:tezo/domain/generation/generation_ledger.dart';
import 'package:tezo/domain/generation/generation_report.dart';
import 'package:tezo/domain/generation/generation_run.dart';
import 'package:tezo/domain/generation/images/image_stage_models.dart';
import 'package:tezo/domain/generation/input_planner.dart';

/// Исход генерации для строки сводки.
enum GenerationResultOutcome {
  /// Заказ выполнен, изображения не терялись.
  complete,

  /// Недобор, конкретный раздел помечен исчерпанным (`exhaustedSectionIds`).
  exhaustedSection,

  /// Недобор, часть фрагментов вернула ошибку: доступен повтор только их.
  failedFragments,

  /// Недобор без сбоев: в материале меньше фактов, чем нужно.
  fewFacts,

  /// Заказ выполнен, но часть карточек осталась без изображения.
  imagesMissing,

  /// Недобор с причиной, которую нельзя честно отнести к пяти исходам
  /// (например, обрыв ответа): показывается только «N из M».
  incomplete,
}

/// Сводка результата: числа и исход, без пользовательского текста.
class GenerationResultSummary {
  /// Создаёт сводку.
  const GenerationResultSummary({
    required this.outcome,
    required this.accepted,
    required this.requested,
    required this.failedFragments,
    required this.retryableFragments,
    required this.missingImages,
    this.exhaustedSectionTitle,
  });

  /// Строит сводку по результату прогона.
  ///
  /// Приоритет исходов: ошибки фрагментов → исчерпанный раздел → мало фактов.
  /// Так actionable-причина (повтор упавших фрагментов) не прячется за
  /// «материал исчерпан», если оба сигнала есть одновременно.
  factory GenerationResultSummary.fromRunResult(GenerationRunResult result) {
    final GenerationReport? report = result.report;
    final int requested =
        report?.requested ??
        result.verdict?.requested ??
        result.plan?.requestedCards ??
        0;
    final int accepted =
        report?.accepted ?? result.verdict?.accepted ?? result.cards.length;
    final int failed = result.failures.length;
    final int retryable = result.failures
        .where((GenerationChunkFailure failure) => failure.retryable)
        .length;
    final int missing = _missingImages(result);
    final String? title = _exhaustedSectionTitle(result);

    final bool shortfall = requested > 0 && accepted < requested;
    final GenerationResultOutcome outcome;
    if (shortfall) {
      if (failed > 0) {
        outcome = GenerationResultOutcome.failedFragments;
      } else if (result.exhaustedSectionIds.isNotEmpty) {
        outcome = GenerationResultOutcome.exhaustedSection;
      } else if (_materialLimited(result, requested)) {
        outcome = GenerationResultOutcome.fewFacts;
      } else {
        // Причина не относится к пяти исходам (обрыв ответа, сбой провайдера):
        // число честное, причину не выдумываем.
        outcome = GenerationResultOutcome.incomplete;
      }
    } else if (requested == 0 && failed > 0) {
      // Заказ не задан числом: причину не сформулировать, но повтор нужен.
      outcome = GenerationResultOutcome.failedFragments;
    } else if (requested > 0 && missing > 0) {
      outcome = GenerationResultOutcome.imagesMissing;
    } else {
      outcome = GenerationResultOutcome.complete;
    }

    return GenerationResultSummary(
      outcome: outcome,
      accepted: accepted,
      requested: requested,
      failedFragments: failed,
      retryableFragments: retryable,
      missingImages: missing,
      exhaustedSectionTitle: title,
    );
  }

  /// Сколько карточек осталось без изображения из-за сбоя стадии.
  ///
  /// v3-отчёт различает `failed` и `none` (картинка не нужна): считаем только
  /// сбои. Legacy не имеет стадии — сбои разрешения плюс карточки с
  /// `imageNotFound`.
  static int _missingImages(GenerationRunResult result) {
    final ImageStageReport? stage = result.report?.imageStage;
    if (stage != null) {
      return stage.entries
          .where(
            (ImageStageEntry entry) => entry.status == ImageStageStatus.failed,
          )
          .length;
    }
    final int notFound = result.cards
        .where(
          (GeneratedCard card) =>
              card.issues.contains(CardIssueCode.imageNotFound),
        )
        .length;
    return result.imageResolveFailures + notFound;
  }

  /// true — недобор объясняется материалом, а не сбоем.
  static bool _materialLimited(GenerationRunResult result, int requested) {
    if (result.skippedBatches > 0) return true;
    final List<ShortfallKind> reasons =
        result.verdict?.reasons ?? const <ShortfallKind>[];
    if (reasons.contains(ShortfallKind.exhaustedMaterial)) return true;
    final GenerationReport? report = result.report;
    if (report == null) return false;
    if (report.shortfallReasons.containsKey(ShortfallKind.exhaustedMaterial)) {
      return true;
    }
    // GH-02: явная машинная причина (rounds_exhausted, truncated,
    // validation_rejects, provider_error, duplicates) важнее оценки ёмкости.
    // `materialCapacity` — предварительная оценка UI, а не доказательство
    // исчерпания материала; выдавать её за «в материале мало фактов» нельзя.
    final bool explicitNonMaterial =
        reasons.any(
          (ShortfallKind kind) =>
              kind != ShortfallKind.exhaustedMaterial &&
              kind != ShortfallKind.cancelled,
        ) ||
        report.shortfallReasons.keys.any(
          (ShortfallKind kind) => kind != ShortfallKind.exhaustedMaterial,
        );
    if (explicitNonMaterial) return false;
    final int? capacity = report.materialCapacity;
    return capacity != null && capacity > 0 && capacity < requested;
  }

  /// Заголовок исчерпанного раздела из плана (`inputPlan` legacy-пути).
  static String? _exhaustedSectionTitle(GenerationRunResult result) {
    final List<String> ids = result.exhaustedSectionIds;
    if (ids.isEmpty) return null;
    final InputPlan? input = result.plan?.inputPlan;
    if (input == null) return null;
    for (final InputPart part in input.parts) {
      for (final InputSection section in part.sections) {
        final bool matches =
            ids.contains(section.promptId) || ids.contains(section.id);
        if (!matches) continue;
        final String title = section.title.trim();
        if (title.isNotEmpty) return title;
      }
    }
    return null;
  }

  /// Исход для выбора строки ARB.
  final GenerationResultOutcome outcome;

  /// Принято карточек (из отчёта/вердикта, иначе — длина списка).
  final int accepted;

  /// Запрошено карточек (0 — заказ не задан числом).
  final int requested;

  /// Сколько фрагментов вернуло ошибку.
  final int failedFragments;

  /// Из них можно повторить (кнопка повтора доступна только тогда).
  final int retryableFragments;

  /// Сколько карточек осталось без изображения из-за сбоя стадии.
  final int missingImages;

  /// Заголовок исчерпанного раздела (`plan.inputPlan`); `null` — неизвестен.
  final String? exhaustedSectionTitle;
}
