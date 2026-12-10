/// Агрегированный результат разбора намерения (UICE, сессия 4).
library;

import 'package:tezo/core/intent/ambiguity_conflict_validator.dart';
import 'package:tezo/core/intent/extraction_pattern.dart';
import 'package:tezo/core/intent/filter_mask.dart';
import 'package:tezo/core/intent/generation_mode.dart';
import 'package:tezo/core/intent/user_hard_constraints.dart';

/// Всё, что UICE узнал о запросе: ограничения, режим, паттерн извлечения,
/// маска Gold-плана, сегментный план и вердикт валидатора.
final class IntentParseResult {
  /// Создаёт результат.
  const IntentParseResult({
    required this.constraints,
    required this.mode,
    required this.extractionPattern,
    required this.filterMask,
    this.segmentedPlan,
    this.validation = const ValidationOk(),
    this.confidence = 0,
    this.isGenerationRequest = true,
    this.auditTrail = const <String>[],
    this.rawRequest = '',
  });

  /// Жёсткие ограничения.
  final UserHardConstraints constraints;

  /// Режим генерации.
  final GenerationMode mode;

  /// Паттерн извлечения; `null` — обычная генерация.
  final ExtractionPattern? extractionPattern;

  /// Маска Gold-плана/Coverage-Repair.
  final FilterMask filterMask;

  /// Разные режимы на разных сегментах; `null` — один режим на документ.
  final SegmentedGenerationPlan? segmentedPlan;

  /// Вердикт валидатора (по умолчанию — ok; оркестратор заменяет после
  /// проверки).
  final ValidationResult validation;

  /// Уверенность разбора, 0…1 (пишется в аудит).
  final double confidence;

  /// Относится ли запрос к генерации карточек.
  final bool isGenerationRequest;

  /// Журнал решений роутера (правила, LLM-фолбэк, confidence).
  final List<String> auditTrail;

  /// Исходный текст запроса (для аудита).
  final String rawRequest;

  /// Остановлен ли разбор валидатором.
  bool get isAmbiguous => validation is ValidationAmbiguous;

  /// Прямое извлечение без LLM.
  bool get isDirectExtraction {
    if (!isGenerationRequest || isAmbiguous) return false;
    if (mode.isDeterministicExtraction) return true;
    if (mode == GenerationMode.directExtractionMatching &&
        (extractionPattern?.verbatimOnly ?? false)) {
      return true;
    }
    return mode == GenerationMode.codeFocused &&
        (extractionPattern?.verbatimOnly ?? false);
  }

  /// Копия с заменой полей.
  IntentParseResult copyWith({
    UserHardConstraints? constraints,
    GenerationMode? mode,
    ExtractionPattern? extractionPattern,
    FilterMask? filterMask,
    SegmentedGenerationPlan? segmentedPlan,
    ValidationResult? validation,
    double? confidence,
    bool? isGenerationRequest,
    List<String>? auditTrail,
    bool clearExtractionPattern = false,
    bool clearSegmentedPlan = false,
  }) {
    return IntentParseResult(
      constraints: constraints ?? this.constraints,
      mode: mode ?? this.mode,
      extractionPattern: clearExtractionPattern
          ? null
          : extractionPattern ?? this.extractionPattern,
      filterMask: filterMask ?? this.filterMask,
      segmentedPlan: clearSegmentedPlan
          ? null
          : segmentedPlan ?? this.segmentedPlan,
      validation: validation ?? this.validation,
      confidence: confidence ?? this.confidence,
      isGenerationRequest: isGenerationRequest ?? this.isGenerationRequest,
      auditTrail: auditTrail ?? this.auditTrail,
      rawRequest: rawRequest,
    );
  }

  /// JSON для аудита.
  Map<String, Object?> toJson() => <String, Object?>{
    'constraints': constraints.toJson(),
    'mode': mode.name,
    'extraction_pattern': extractionPattern?.toJson(),
    'filter_mask': filterMask.toJson(),
    'segmented_plan': segmentedPlan?.toJson(),
    'validation': validation is ValidationAmbiguous
        ? (validation as ValidationAmbiguous).toJson()
        : <String, Object?>{'reason': 'ok'},
    'confidence': confidence,
    'is_generation_request': isGenerationRequest,
    'audit': auditTrail,
  };

  @override
  String toString() =>
      'IntentParseResult(mode: ${mode.name}, confidence: '
      '${confidence.toStringAsFixed(2)}, ambiguous: $isAmbiguous)';
}
