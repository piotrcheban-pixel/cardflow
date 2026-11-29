/// Единая точка построения плана запуска (7.18.1 §2.5, §0.11).
///
/// Предпросмотр на экране генерации и production-конвейер используют **один**
/// и тот же объект [GenerationPlan] и один и тот же сборщик сообщения: функция
/// ниже выбирает prompt-only или материаловый путь по тому же правилу, что
/// `GenerationPipeline`, и не имеет собственного оценщика.
///
/// Здесь же применяется **строгое ограничение материала пожеланиями**
/// (`<wishes>` → [WishesScope], итерация «Строгая фильтрация»): если пожелания
/// говорят «только работа №5», модель получает только её разделы. Ограничение
/// детерминированное и не зависит от того, послушалась ли модель текста
/// пожеланий.
library;

import 'package:cardflow/api/generation/generation_diagnostics.dart';
import 'package:cardflow/api/generation/generation_plan_builder.dart';
import 'package:cardflow/domain/generation/generation_card_limit.dart';
import 'package:cardflow/domain/generation/generation_error.dart';
import 'package:cardflow/domain/generation/generation_failure_reason.dart';
import 'package:cardflow/domain/generation/generation_plan.dart';
import 'package:cardflow/domain/generation/generation_request_budget.dart';
import 'package:cardflow/domain/generation/generation_run.dart';
import 'package:cardflow/domain/generation/model_capabilities.dart';
import 'package:cardflow/domain/generation/prompt_only_request.dart';
import 'package:cardflow/domain/generation/wishes_scope.dart';

/// Есть ли у запуска материалы (файлы, вложения, изображения документов).
bool runHasMaterials(GenerationRunRequest request) =>
    request.documents.isNotEmpty ||
    request.images.isNotEmpty ||
    request.documentImages.isNotEmpty;

/// Тема prompt-only (непустые пожелания) или `null`.
String? runTopic(String? wishes) {
  final String text = wishes?.trim() ?? '';
  return text.isEmpty ? null : text;
}

/// Материал запуска после строгого ограничения `<wishes>`.
///
/// Одна функция на предпросмотр, конвейер и путь v3: ограничение нельзя
/// применить в одном месте и забыть в другом — тогда числа и содержимое
/// запроса разойдутся.
ScopedDocuments scopeDocumentsForRun(GenerationRunRequest request) =>
    restrictDocumentsToWishesScope(
      request.documents,
      parseWishesScope(request.wishes),
    );

/// Строит план запуска; `null` — ни материалов, ни темы (вызывающий покажет
/// `noMaterials`).
///
/// [nativeCount] передаётся, когда провайдер умеет считать вход
/// (`count_tokens`): тот же builder пересобирает план с числом провайдера и
/// оценённой добавкой, второй оценки не появляется.
///
/// [diagnostics] — debug-диагностика: ограничение пожеланий пишется в неё
/// (release — no-op), чтобы «модель не увидела раздел» было отличимо от
/// «пожелание не разобрано».
GenerationPlan? buildRunPlan({
  required GenerationPlanBuilder builder,
  required GenerationRunRequest request,
  required ModelCapabilities capabilities,
  NativeInputCount? nativeCount,
  String? inputTokenSource,
  GenerationDiagnostics? diagnostics,
}) {
  final bool hasMaterials = runHasMaterials(request);
  final String? topic = runTopic(request.wishes);
  final int? requested =
      request.requestedCards ?? requestedCardCount(request.wishes);
  final ScopedDocuments scoped = hasMaterials
      ? scopeDocumentsForRun(request)
      : ScopedDocuments(
          documents: request.documents,
          scope: parseWishesScope(request.wishes),
          matched: false,
          sectionsKept: 0,
          sectionsTotal: 0,
        );
  if (scoped.scope.isActive) {
    diagnostics?.wishesScope(
      outcome: scoped.applied
          ? scoped.diagnosticsLabel()
          : 'ограничение «${scoped.scope.phrase ?? ''}» не найдено в материале '
                '(${scoped.sectionsTotal} разделов)',
    );
  }
  // Скан/картинки без текстового слоя: границы раздела по тексту не найти.
  // Отдельная ошибка с двумя выходами (снять ограничение или загрузить PDF с
  // текстом) вместо общего «раздел не найден» (итерация «Скептический прогон»).
  if (hasMaterials &&
      scoped.scope.isActive &&
      request.documents.isEmpty &&
      (request.images.isNotEmpty || request.documentImages.isNotEmpty)) {
    throw GenerationException(
      GenerationErrorCode.scanScopeUnsupported,
      details:
          'wishes scope on scan without text layer: '
          '${scoped.scope.phrase ?? ''}',
      failureReason: GenerationFailureReason.scanScopeUnsupported,
    );
  }
  if (hasMaterials && scoped.scope.isActive && !scoped.matched) {
    // Строгость без подмены темы: если пожелание назвало раздел, а материала
    // по нему нет, план не строится «по всему документу» — пользователь
    // получает явную ошибку и может уточнить пожелание. Иначе «только работа
    // №5» снова дала бы карточки по всем работам.
    throw GenerationException(
      GenerationErrorCode.wishesScopeNotFound,
      details: 'wishes scope not found: ${scoped.scope.phrase ?? ''}',
      failureReason: GenerationFailureReason.scopeNotFound,
    );
  }
  if (!hasMaterials) {
    if (topic == null) return null;
    return builder.buildPromptOnly(
      request: PromptOnlyRequest(prompt: topic, requestedCards: requested),
      capabilities: capabilities,
      nativeCount: nativeCount,
      inputTokenSource: inputTokenSource,
    );
  }
  return builder.build(
    documents: scoped.documents,
    capabilities: capabilities,
    attachments: request.images,
    documentImages: request.documentImages,
    wishes: request.wishes,
    requestedCards: requested,
    nativeCount: nativeCount,
    inputTokenSource: inputTokenSource,
  );
}
