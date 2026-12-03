/// Единственный production-раннер генерации — P-путь.
///
/// Здесь нет выбора «новый/прежний путь»: приложение всегда запускает
/// [GenerationPPathRunner]. Этот слой владеет только жизненным циклом задания
/// (`generation_jobs`): выдаёт `jobId`, передаёт отмену и повторяет прогон по
/// запросу предпросмотра. Вся генерация — в P-проводке.
library;

import 'package:uuid/uuid.dart';

import 'package:cardflow/api/generation/generation_cancellation.dart';
import 'package:cardflow/api/generation/generation_p_path.dart';
import 'package:cardflow/domain/generation/generation_run.dart';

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
}

/// Production-раннер: P-путь без ветвлений.
class PPathGenerationRunner implements GenerationRunner {
  /// Создаёт раннер.
  ///
  /// [jobIdFactory] инжектируется в тестах; production — UUID v4.
  PPathGenerationRunner({
    required this.path,
    this.jobIdFactory = defaultGenerationJobId,
  });

  /// P-проводка: план, раунды, приёмка, изображения, перемешивание.
  final GenerationPPathRunner path;

  /// Генератор id задания.
  final String Function() jobIdFactory;

  @override
  Future<GenerationRunResult> run(
    GenerationRunRequest request, {
    GenerationProgressCallback? onProgress,
    GenerationCancellation? cancellation,
  }) {
    return path.run(
      request,
      runId: jobIdFactory(),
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
}

/// id задания `generation_jobs` по умолчанию.
String defaultGenerationJobId() => const Uuid().v4();
