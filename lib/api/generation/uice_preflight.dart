/// UICE preflight для production-пути (сессия 4).
///
/// Стоит между UI и P-путём:
/// * неоднозначный/противоречивый запрос → [GenerationErrorCode.intentAmbiguous]
///   без единого платного вызова;
/// * запрос не про карточки → [GenerationErrorCode.intentOutOfDomain];
/// * дословное извлечение/таблица/код → детерминированные карточки без LLM;
/// * обычный запрос с явными ограничениями → `<rules>`-блок и [FilterMask] в
///   P-путь; без явных маркеров запрос идёт байт-в-байт как раньше.
library;

import 'package:tezo/core/document/document_structure_analyzer.dart';
import 'package:tezo/core/generation/generation_orchestrator.dart';
import 'package:tezo/core/generation/prompt_rule_precedence_builder.dart';
import 'package:tezo/core/intent/ambiguity_conflict_validator.dart';
import 'package:tezo/core/intent/filter_mask.dart';
import 'package:tezo/core/intent/intent_parse_result.dart';
import 'package:tezo/core/intent/intent_router.dart';
import 'package:tezo/domain/cards/card.dart';
import 'package:tezo/domain/generation/generated_card.dart';
import 'package:tezo/domain/generation/generation_run.dart';

/// Решение preflight.
final class UicePreflightDecision {
  /// Создаёт решение.
  const UicePreflightDecision({
    this.parsed,
    this.rejected,
    this.directCards,
    this.rulesBlock,
    this.filterMask = FilterMask.empty,
    this.audit = const <String>[],
    this.bypass = false,
    this.directEmpty = false,
  });

  /// Запрос без явных маркеров: P-путь получает исходный запрос.
  const UicePreflightDecision.bypass({this.audit = const <String>[]})
    : parsed = null,
      rejected = null,
      directCards = null,
      rulesBlock = null,
      filterMask = FilterMask.empty,
      bypass = true,
      directEmpty = false;

  /// Разобранное намерение (для аудита).
  final IntentParseResult? parsed;

  /// Остановка до LLM.
  final ValidationAmbiguous? rejected;

  /// Детерминированные карточки (direct extraction).
  final List<GeneratedCard>? directCards;

  /// Блок `<rules>` для обычной генерации.
  final String? rulesBlock;

  /// Маска Gold-плана.
  final FilterMask filterMask;

  /// Журнал решений.
  final List<String> audit;

  /// UICE не применялся (нет текста/пожеланий/явных маркеров).
  final bool bypass;

  /// Direct extraction не нашёл ни одной пары.
  final bool directEmpty;
}

/// Выполняет разбор intent до P-пути.
class UicePreflight {
  /// Создаёт preflight.
  const UicePreflight({
    this.router = const IntentRouter(),
    this.validator = const AmbiguityConflictValidator(),
    this.analyzer = const DocumentStructureAnalyzer(),
    this.promptBuilder = const PromptRulePrecedenceBuilder(),
  });

  /// Роутер (локальные правила; LLM-классификатор не включён — экономия).
  final IntentRouter router;

  /// Валидатор ограничений.
  final AmbiguityConflictValidator validator;

  /// Анализатор структуры документа.
  final DocumentStructureAnalyzer analyzer;

  /// Построитель `<rules>`.
  final PromptRulePrecedenceBuilder promptBuilder;

  /// Оценивает запрос.
  Future<UicePreflightDecision> evaluate(GenerationRunRequest request) async {
    final String wishes = request.wishes?.trim() ?? '';
    final String rawText = <String>[
      for (final document in request.documents)
        if (document.text.trim().isNotEmpty) document.text,
    ].join('\n\n');
    if (wishes.isEmpty || rawText.isEmpty) {
      return const UicePreflightDecision.bypass();
    }
    final DocumentStructureReport document = analyzer.analyze(rawText);
    final IntentParseResult routed = await router.routeWithLlm(
      wishes,
      document,
    );
    // Консервативно: без явных маркеров (confidence 0.55) UICE не меняет
    // baseline-байты промпта и не трогает ремонт.
    if (routed.confidence < 0.75) {
      return const UicePreflightDecision.bypass(
        audit: <String>['uice.bypass: no explicit markers'],
      );
    }
    final ValidationResult validation = validator.validate(
      routed.constraints,
      document,
    );
    final IntentParseResult parsed = routed.copyWith(validation: validation);
    if (validation is ValidationAmbiguous) {
      return UicePreflightDecision(
        parsed: parsed,
        rejected: validation,
        audit: parsed.auditTrail,
      );
    }
    if (!parsed.isGenerationRequest) {
      return UicePreflightDecision(
        parsed: parsed,
        rejected: const ValidationAmbiguous(
          reasonCode: ValidationReasonCode.outOfDomainIntent,
          userMessage: 'Запрос не про создание карточек.',
        ),
        audit: parsed.auditTrail,
      );
    }
    if (parsed.isDirectExtraction) {
      final GenerationOrchestrator orchestrator = GenerationOrchestrator(
        generationPort: const _UnusedGenerationPort(),
        criticPort: const _UnusedCriticPort(),
      );
      final UiceOutcome outcome = await orchestrator.run(
        UiceRequest(
          rawText: rawText,
          userRequest: wishes,
          requestedCards:
              request.requestedCards ??
              (parsed.constraints.exactCardCount ?? 20),
          basePromptTemplate: '',
        ),
      );
      if (outcome is UiceRejected) {
        return UicePreflightDecision(
          parsed: parsed,
          rejected: outcome.validation,
          audit: outcome.audit,
        );
      }
      final UiceCompleted completed = outcome as UiceCompleted;
      final List<GeneratedCard> cards = <GeneratedCard>[
        for (final UiceCard card in completed.cards)
          GeneratedCard(
            front: card.front,
            back: card.back,
            cardType: card.front.contains('{{')
                ? CardType.cloze
                : CardType.basic,
            sourceExcerpt: card.sourceExcerpt.isEmpty
                ? null
                : card.sourceExcerpt,
            sourceFile: request.documents.isEmpty
                ? null
                : request.documents.first.fileName,
          ),
      ];
      return UicePreflightDecision(
        parsed: parsed,
        directCards: cards,
        audit: <String>[
          ...parsed.auditTrail,
          'uice.direct: cards=${cards.length} llm_calls=0',
        ],
        directEmpty: cards.isEmpty,
        filterMask: parsed.filterMask,
      );
    }
    final String rules = promptBuilder.build(
      parsed.constraints,
      parsed.mode,
      '',
      includeBaseTemplate: false,
    );
    return UicePreflightDecision(
      parsed: parsed,
      rulesBlock: rules,
      filterMask: parsed.filterMask,
      audit: parsed.auditTrail,
    );
  }
}

final class _UnusedGenerationPort implements GenerationPort {
  const _UnusedGenerationPort();

  @override
  Future<GenerationBatch> generate(GenerationInvocation invocation) {
    throw StateError('UICE preflight не должен генерировать карточки');
  }
}

final class _UnusedCriticPort implements CriticPort {
  const _UnusedCriticPort();

  @override
  Future<CriticBatch> review(List<UiceCard> cards, {required bool finalPass}) {
    throw StateError('UICE preflight не должен вызывать критика');
  }
}
