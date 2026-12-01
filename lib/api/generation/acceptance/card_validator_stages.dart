/// Стадии приёмки P4 поверх существующих валидаторов проекта.
///
/// Новых правил здесь нет: `SchemaCardStage` использует каноническую/
/// локальную схему A8.4 ([CardResponseSchema]), `StructuralCardStage` —
/// существующий [CardValidator]. Стадии только проецируют их коды в
/// [CardVerdict]; Quality Gate и прочие содержательные правила — P5/P6.
library;

import 'package:cardflow/api/generation/card_response_schema.dart';
import 'package:cardflow/api/generation/validation/card_validator.dart'
    hide CardVerdict;
import 'package:cardflow/domain/generation/acceptance/answer_in_front_stage.dart';
import 'package:cardflow/domain/generation/acceptance/pipeline.dart';

/// Проверка по канонической схеме карточки A8.4.
final class SchemaCardStage implements CardAcceptanceStage {
  /// Создаёт стадию.
  SchemaCardStage({CardResponseSchema? schema})
    : _schema = schema ?? CardResponseSchema();

  final CardResponseSchema _schema;

  @override
  Future<CardVerdict> evaluate(AcceptanceCard card) async {
    final CardPayloadValidation validation = _schema.splitValid(
      <String, Object?>{
        'cards': <Object?>[card.payload],
      },
    );
    if (validation.rootInvalid || validation.rejectedCards > 0) {
      return const CardVerdict.rejected(CardReasonCode.missingRequiredField);
    }
    return const CardVerdict.accepted();
  }
}

/// Структурные проверки A8.4 через существующий [CardValidator].
final class StructuralCardStage implements CardAcceptanceStage {
  /// Создаёт стадию.
  const StructuralCardStage({this.validator = const CardValidator()});

  /// Валидатор проекта.
  final CardValidator validator;

  @override
  Future<CardVerdict> evaluate(AcceptanceCard card) async {
    final CardValidationReport report = validator.validate(<String, Object?>{
      'cards': <Object?>[card.payload],
    });
    if (report.rejected.isNotEmpty) {
      final CardReasonCode code = report.rejected.first.code;
      if (code == CardReasonCode.missingRequiredField ||
          code == CardReasonCode.unknownCardType ||
          code == CardReasonCode.emptyFront) {
        return CardVerdict.rejected(code);
      }
      return const CardVerdict.accepted();
    }
    if (report.candidates.isNotEmpty) {
      for (final CardReasonCode reason in report.candidates.first.reasons) {
        if (reason == CardReasonCode.frontTooLong ||
            reason == CardReasonCode.backTooLong ||
            reason == CardReasonCode.clozeMissing) {
          return CardVerdict.rejected(reason);
        }
      }
    }
    return const CardVerdict.accepted();
  }
}

/// Стандартный production-конвейер: schema → structural → answerInFront.
///
/// `answerInFront` — детерминированное правило P5; `extraStages` (например,
/// provenance с unit-контекстом) добавляются после него. `batchStages` —
/// пакетные стадии (P6, семантический критик): вызываются после per-card
/// стадий и получают только их выживших.
CardAcceptancePipeline buildStandardAcceptancePipeline({
  CardResponseSchema? schema,
  CardValidator validator = const CardValidator(),
  List<CardAcceptanceStage> extraStages = const <CardAcceptanceStage>[],
  List<CardBatchAcceptanceStage> batchStages =
      const <CardBatchAcceptanceStage>[],
}) {
  return CardAcceptancePipeline(<CardAcceptanceStage>[
    SchemaCardStage(schema: schema),
    StructuralCardStage(validator: validator),
    const AnswerInFrontStage(),
    ...extraStages,
  ], batchStages: batchStages);
}
