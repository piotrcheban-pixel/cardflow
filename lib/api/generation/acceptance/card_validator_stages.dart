/// Стадии приёмки P4 поверх существующих валидаторов проекта.
///
/// Новых правил здесь нет: `SchemaCardStage` использует каноническую/
/// локальную схему A8.4 ([CardResponseSchema]), `StructuralCardStage` —
/// существующий [CardValidator]. Стадии только проецируют их коды в
/// [CardVerdict]; Quality Gate и прочие содержательные правила — P5/P6.
library;

import 'package:tezo/api/generation/acceptance/trivia_stage.dart';
import 'package:tezo/api/generation/card_response_schema.dart';
import 'package:tezo/api/generation/validation/card_validator.dart'
    hide CardVerdict;
import 'package:tezo/domain/generation/acceptance/answer_in_front_stage.dart';
import 'package:tezo/domain/generation/acceptance/pipeline.dart';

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

/// Необязательные выключатели стадий приёмки (R-INJ, W1.3).
///
/// Дефолт — все стадии включены: состав конвейера прода не меняется. Стенд
/// абляции (A3.1) выключает `trivia`/`near_dup`, чтобы измерить их вклад.
final class AcceptanceStageFilter {
  /// Создаёт фильтр.
  const AcceptanceStageFilter({
    this.triviaEnabled = true,
    this.nearDuplicateEnabled = true,
  });

  /// `TriviaCardStage` (служебные вопросы о документе).
  final bool triviaEnabled;

  /// `NearDuplicateCardStage` (почти-дубли; создаётся в P-проводке).
  final bool nearDuplicateEnabled;
}

/// Стандартный production-конвейер: schema → structural → answerInFront →
/// trivia.
///
/// `trivia` — детерминированный запрет служебных вопросов (номер работы,
/// страница, преподаватель, защита, оформление): P1, ADR-089. Стоит в
/// конвейере, а не только в критике, поэтому работает и для малых заказов, и
/// когда модель ответила `ok`. `extraStages` (например, provenance с
/// unit-контекстом) добавляются после него. `batchStages` — пакетные стадии
/// (почти-дубли и семантический критик): вызываются после per-card стадий и
/// получают только их выживших.
///
/// [filter] — необязательный выключатель стадий (R-INJ, W1.3); дефолт
/// сохраняет текущий список байт-в-байт.
CardAcceptancePipeline buildStandardAcceptancePipeline({
  CardResponseSchema? schema,
  CardValidator validator = const CardValidator(),
  List<CardAcceptanceStage> extraStages = const <CardAcceptanceStage>[],
  List<CardBatchAcceptanceStage> batchStages =
      const <CardBatchAcceptanceStage>[],
  AcceptanceStageFilter filter = const AcceptanceStageFilter(),
}) {
  return CardAcceptancePipeline(<CardAcceptanceStage>[
    SchemaCardStage(schema: schema),
    StructuralCardStage(validator: validator),
    const AnswerInFrontStage(),
    if (filter.triviaEnabled) const TriviaCardStage(),
    ...extraStages,
  ], batchStages: batchStages);
}
