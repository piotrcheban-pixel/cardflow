/// Сообщения об ошибках генерации для UI — только строки ARB (SPEC A8.6).
///
/// Коды ошибок маппятся в русские сообщения; сырые исключения, ответы
/// провайдеров и `GenerationException.details` пользователю не показываются.
library;

import 'dart:math' as math;

import 'package:tezo/core/intent/ambiguity_conflict_validator.dart';
import 'package:tezo/domain/generation/generation_error.dart';
import 'package:tezo/domain/generation/storage_failure.dart';
import 'package:tezo/l10n/app_localizations.dart';

/// Сообщение для кода ошибки генерации.
///
/// [retryAfter] используется для кода `rateLimited` («Повтор через N секунд»).
/// [providerReason] — безопасная причина HTTP 400 от провайдера (ADR-022).
String generationErrorCodeMessage(
  AppLocalizations l10n,
  GenerationErrorCode code, {
  Duration? retryAfter,
  String? providerReason,
}) {
  return switch (code) {
    GenerationErrorCode.missingApiKey => l10n.generationErrorMissingApiKey,
    GenerationErrorCode.providerNotConfigured =>
      l10n.generationErrorProviderNotConfigured,
    GenerationErrorCode.invalidApiKey => l10n.generationErrorInvalidApiKey,
    GenerationErrorCode.insufficientBalance =>
      l10n.generationErrorInsufficientBalance,
    GenerationErrorCode.badRequest =>
      providerReason == null || providerReason.trim().isEmpty
          ? l10n.generationErrorBadRequest
          : l10n.generationErrorBadRequestReason(providerReason.trim()),
    GenerationErrorCode.contextOverflow => l10n.generationErrorContextOverflow,
    GenerationErrorCode.payloadTooLarge => l10n.generationErrorPayloadTooLarge,
    GenerationErrorCode.rateLimited =>
      retryAfter == null
          ? l10n.generationErrorRateLimitedNoDelay
          : l10n.generationErrorRateLimited(math.max(0, retryAfter.inSeconds)),
    GenerationErrorCode.serverUnavailable =>
      l10n.generationErrorServerUnavailable,
    GenerationErrorCode.timeout ||
    GenerationErrorCode.network => l10n.generationErrorNoConnection,
    GenerationErrorCode.cancelled => l10n.generationErrorCancelled,
    GenerationErrorCode.emptyResponse => l10n.generationErrorEmptyResponse,
    GenerationErrorCode.truncated ||
    GenerationErrorCode.refused ||
    GenerationErrorCode.invalidResponse =>
      l10n.generationErrorUnexpectedResponse,
    GenerationErrorCode.noMaterials => l10n.generationErrorNoMaterials,
    GenerationErrorCode.visionUnsupported =>
      l10n.generationErrorVisionUnsupported,
    GenerationErrorCode.fileWithoutTextAndVision =>
      l10n.generationErrorFileWithoutTextAndVision,
    GenerationErrorCode.pdfScanUnsupported =>
      l10n.generationErrorPdfScanUnsupported,
    GenerationErrorCode.pdfScanVisionRequired =>
      l10n.generationErrorPdfScanVisionRequired,
    GenerationErrorCode.attachmentTooLarge =>
      l10n.generationErrorAttachmentTooLarge,
    GenerationErrorCode.storageUnavailable =>
      l10n.generationErrorStorageUnavailable,
    GenerationErrorCode.wishesScopeNotFound =>
      l10n.generationErrorWishesScopeNotFound,
    GenerationErrorCode.intentAmbiguous => l10n.generationErrorIntentAmbiguous,
    GenerationErrorCode.intentOutOfDomain =>
      l10n.generationErrorIntentOutOfDomain,
    GenerationErrorCode.scanScopeUnsupported =>
      l10n.generationErrorScanScopeUnsupported,
    GenerationErrorCode.wishesAmbiguous => l10n.generationErrorWishesAmbiguous,
    GenerationErrorCode.extractionNotFound =>
      l10n.generationErrorExtractionNotFound,
  };
}

/// Строка ARB «Что я понял» для причины остановки UICE.
///
/// P4 показывает короткий русский текст причины рядом с
/// `ValidationAmbiguous.suggestedFixes`; машинное имя кода в UI не попадает.
String validationReasonMessage(
  AppLocalizations l10n,
  ValidationReasonCode code,
) {
  return switch (code) {
    ValidationReasonCode.contradictoryFormat =>
      l10n.generationIntentReasonContradictoryFormat,
    ValidationReasonCode.zeroCountFullCoverageConflict =>
      l10n.generationIntentReasonZeroCountFullCoverageConflict,
    ValidationReasonCode.negativeOrZeroCount =>
      l10n.generationIntentReasonNegativeOrZeroCount,
    ValidationReasonCode.outOfScopeRange =>
      l10n.generationIntentReasonOutOfScopeRange,
    ValidationReasonCode.outOfDomainIntent =>
      l10n.generationIntentReasonOutOfDomainIntent,
    ValidationReasonCode.selfContradictoryConstraints =>
      l10n.generationIntentReasonSelfContradictoryConstraints,
  };
}

/// Признаки сбоя локального хранилища в тексте произвольного исключения.
///
/// Маркеры живут в домене (`storage_failure.dart`): их использует и пайплайн,
/// когда оборачивает сырое исключение репозитория.
bool isGenerationStorageFailure(Object error) => isStorageFailure(error);

/// Сообщение для произвольной ошибки генерации (код или общая строка ARB).
String generationErrorMessage(AppLocalizations l10n, Object error) {
  if (error is GenerationException) {
    return generationErrorCodeMessage(
      l10n,
      error.code,
      retryAfter: error.retryAfter,
      providerReason: error.providerReason,
    );
  }
  if (isGenerationStorageFailure(error)) {
    return l10n.generationErrorStorageUnavailable;
  }
  return l10n.generationErrorGeneric;
}
