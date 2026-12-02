/// Порт вызова модели, отдающий **сырые** карточки ответа (P4/P5).
///
/// `GenerationCaller` (ADR-015) возвращает только нормализованные
/// `GeneratedCard`; конвейеру приёмки нужен payload модели: проверка
/// происхождения (`source_excerpt`) и схема проверяются до нормализации,
/// иначе неподтверждённая цитата уже обнулена и «утечку охвата» не отличить от
/// «цитаты нет».
///
/// Реализация — [CardGenerationService] (production: промпт `gen-ru-v13`,
/// канон A8.4, лестница ADR-021). В тестах — фейк без сети.
library;

import 'package:dio/dio.dart';

import 'package:cardflow/domain/generation/generation_request.dart';
import 'package:cardflow/domain/generation/generation_result.dart';
import 'package:cardflow/domain/generation/shortfall_reason.dart';

/// Приёмник **сырых** карточек ответа: после поштучной проверки схемы и до
/// контентной валидации (P4, конвейер приёмки).
typedef CardPayloadSink = void Function(
  List<Map<String, Object?>> payloads,
  ShortfallReason? shortfallReason,
);

/// Вызов модели с доступом к сырым карточкам.
abstract interface class PayloadCardCaller {
  /// Версия системного промпта (`generation_jobs.prompt_version`).
  String get promptVersion;

  /// Генерирует карточки; сырые payload-ы отдаются в [payloadSink].
  Future<GenerationResult> generate(
    GenerationRequest request, {
    CancelToken? cancelToken,
    CardPayloadSink? payloadSink,
  });
}
