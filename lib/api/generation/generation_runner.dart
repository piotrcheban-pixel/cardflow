/// Единственный production-раннер генерации — P-путь.
///
/// Здесь нет выбора «новый/прежний путь»: приложение всегда запускает
/// [GenerationPPathRunner]. Этот слой владеет жизненным циклом задания
/// (`generation_jobs`) и персистентным планом P7 (ADR-068): выдаёт `jobId`,
/// находит незавершённый прогон, возобновляет его по снимку и отменяет.
///
/// Вся генерация — в P-проводке; здесь только контракт для UI и тонкая
/// адаптация к `DriftGenerationPlanStore`.
library;

import 'package:path/path.dart' as p;
import 'package:uuid/uuid.dart';

import 'package:tezo/api/generation/generation_cancellation.dart';
import 'package:tezo/api/generation/generation_p_path.dart';
import 'package:tezo/api/generation/uice_preflight.dart';
import 'package:tezo/core/intent/ambiguity_conflict_validator.dart';
import 'package:tezo/data/generation/drift_generation_plan_store.dart';
import 'package:tezo/domain/generation/generated_card.dart';
import 'package:tezo/domain/generation/generation_error.dart';
import 'package:tezo/domain/generation/generation_job.dart';
import 'package:tezo/domain/generation/generation_run.dart';
import 'package:tezo/domain/generation/persistence/generation_plan_snapshot.dart';

/// Оркестратор генерации (контракт для UI).
abstract interface class GenerationRunner {
  /// Запускает генерацию.
  Future<GenerationRunResult> run(
    GenerationRunRequest request, {
    GenerationProgressCallback? onProgress,
    GenerationCancellation? cancellation,
  });

  /// Повторяет только упавшие фрагменты предыдущего результата.
  ///
  /// P-путь не делит прогон на фрагменты и не сообщает `failures` (цикл P4
  /// догружает карточки раундами сам), поэтому честный повтор здесь — полный
  /// прогон того же запроса. Кнопка «Повторить неудавшиеся» в предпросмотре
  /// показывается только при непустых `failures` и на P-пути не появляется.
  Future<GenerationRunResult> retryFailed(
    GenerationRunRequest request,
    GenerationRunResult previous, {
    GenerationProgressCallback? onProgress,
    GenerationCancellation? cancellation,
  });

  /// Незавершённый прогон для баннера «Продолжить» (P7.3, ADR-076).
  ///
  /// `null` — продолжать нечего. Читает только БД: документ не парсится и
  /// LLM-роутер не вызывается.
  Future<GenerationResumeInfo?> resumableRun();

  /// Продолжает сохранённый прогон [jobId].
  ///
  /// План и принятые карточки загружаются из БД; документ, парсер и роутер
  /// повторно не участвуют. [request] нужен для аккаунта/пожеланий/колоды.
  Future<GenerationRunResult> resume(
    String jobId,
    GenerationRunRequest request, {
    GenerationProgressCallback? onProgress,
    GenerationCancellation? cancellation,
  });

  /// Отменяет сохранённый прогон (кнопка «Начать заново»).
  ///
  /// Идемпотентно: завершённый/уже отменённый прогон не перезаписывается.
  Future<void> cancelRun(String jobId);
}

/// Production-раннер: P-путь без ветвлений + персистентный план P7.
class PPathGenerationRunner implements GenerationRunner {
  /// Создаёт раннер.
  ///
  /// [jobIdFactory] инжектируется в тестах; production — UUID v4.
  /// [planStore] — единый экземпляр хранилища плана: тот же, что пишет
  /// P-проводка, чтобы «Продолжить» видел прогресс незавершённого прогона.
  PPathGenerationRunner({
    required this.path,
    required this.planStore,
    this.jobIdFactory = defaultGenerationJobId,
    this.uicePreflight = const UicePreflight(),
  });

  /// UICE preflight: intent/constraints до платного вызова (сессия 4).
  final UicePreflight uicePreflight;

  /// P-проводка: план, раунды, приёмка, изображения, перемешивание.
  final GenerationPPathRunner path;

  /// Персистентный план прогона P7 (`generation_plan_*`, `generation_cards`).
  final DriftGenerationPlanStore planStore;

  /// Генератор id задания.
  final String Function() jobIdFactory;

  @override
  Future<GenerationRunResult> run(
    GenerationRunRequest request, {
    GenerationProgressCallback? onProgress,
    GenerationCancellation? cancellation,
  }) async {
    // S6-P5.3: идентификатор выдаётся один раз и идёт и в аудит UICE, и в
    // задание/path.run. Иначе `intent_audit.jsonl` писал fallback `adhoc`, и
    // решение preflight нельзя было связать с прогоном.
    final String runId = jobIdFactory();
    final UicePreflightDecision decision = await uicePreflight.evaluate(
      request,
      runId: runId,
    );
    final ValidationResult? rejected = decision.rejected;
    if (rejected is ValidationAmbiguous) {
      throw GenerationException(
        rejected.reasonCode == ValidationReasonCode.outOfDomainIntent
            ? GenerationErrorCode.intentOutOfDomain
            : GenerationErrorCode.intentAmbiguous,
        details: rejected.userMessage,
      );
    }
    final List<GeneratedCard>? direct = decision.directCards;
    if (direct != null) {
      if (decision.directEmpty) {
        throw const GenerationException(GenerationErrorCode.extractionNotFound);
      }
      final GenerationRunResult result = GenerationRunResult(
        jobId: runId,
        status: GenerationJobStatus.done,
        cards: List<GeneratedCard>.unmodifiable(direct),
        failures: const <GenerationChunkFailure>[],
        tokensUsed: 0,
        estimatedTokens: 0,
        duplicatesRemoved: 0,
        chunkCount: 1,
        cancelled: false,
        requestedCardsOverride: request.requestedCards,
        achievableCardsOverride: direct.length,
      );
      onProgress?.call(
        GenerationProgress(
          phase: GenerationProgressPhase.receiving,
          cards: List<GeneratedCard>.unmodifiable(direct),
          requestedCards: request.requestedCards,
        ),
      );
      return result;
    }
    return path.run(
      request.copyWith(
        filterMask: decision.filterMask,
        rulesBlock: decision.rulesBlock,
        priorParsedIntent: decision.parsed,
      ),
      runId: runId,
      onProgress: onProgress,
      cancellation: cancellation,
    );
  }

  @override
  Future<GenerationRunResult> retryFailed(
    GenerationRunRequest request,
    GenerationRunResult previous, {
    GenerationProgressCallback? onProgress,
    GenerationCancellation? cancellation,
  }) {
    return run(request, onProgress: onProgress, cancellation: cancellation);
  }

  @override
  Future<GenerationResumeInfo?> resumableRun() async {
    final String? jobId = await planStore.latestResumableRunId();
    if (jobId == null) return null;
    final GenerationPlanSnapshot? snapshot = await planStore.loadSnapshot(
      jobId,
    );
    if (snapshot == null || !snapshot.isResumable) return null;
    return GenerationResumeInfo(
      jobId: jobId,
      acceptedCards: snapshot.acceptedCount,
      plannedCards: snapshot.plannedCards,
      suggestedDeckName: suggestedDeckNameForSnapshot(snapshot),
    );
  }

  @override
  Future<GenerationRunResult> resume(
    String jobId,
    GenerationRunRequest request, {
    GenerationProgressCallback? onProgress,
    GenerationCancellation? cancellation,
  }) {
    return path.resume(
      request,
      runId: jobId,
      onProgress: onProgress,
      cancellation: cancellation,
    );
  }

  @override
  Future<void> cancelRun(String jobId) async {
    try {
      await planStore.markCancelled(jobId: jobId);
    } on ArgumentError {
      // Задание уже завершено или неизвестно: отмена не перезаписывает итог.
      // Для UI это успех — «Начать заново» больше нечего возобновлять.
    }
  }
}

/// id задания `generation_jobs` по умолчанию.
String defaultGenerationJobId() => const Uuid().v4();

/// Подсказка имени колоды из файла (для resume-баннера/запроса).
String? suggestedDeckNameForSnapshot(GenerationPlanSnapshot snapshot) {
  for (final PlanUnitState unit in snapshot.units) {
    final String fileName = unit.fileName.trim();
    if (fileName.isEmpty) continue;
    final String base = p.basenameWithoutExtension(fileName).trim();
    if (base.isNotEmpty) return base;
  }
  return null;
}
