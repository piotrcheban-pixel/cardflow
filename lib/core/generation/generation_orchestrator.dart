/// Оркестратор UICE (UICE, сессия 4).
///
/// Сводит поток:
/// `IntentRouter → валидатор (STOP без LLM при неоднозначности) →
/// DocumentStructureAnalyzer → (directExtraction → PairingPipeline без LLM) →
/// PromptRulePrecedenceBuilder → генерация (база) → critic →
/// CoverageRepairController + FilterMask → точечный repair с reasoning →
/// финальный critic`.
///
/// Порты генерации/критика инжектируются: ядро не знает про сеть, DeepSeek и
/// Flutter. Это позволяет тестам с мок-портами проверять `llmCalls == 0` на
/// остановках и реальному адаптеру — использовать существующий P-путь.
library;

import 'dart:math' as math;

import 'package:tezo/core/document/document_structure_analyzer.dart';
import 'package:tezo/core/document/pairing_pipeline.dart';
import 'package:tezo/core/generation/coverage_repair_controller.dart';
import 'package:tezo/core/generation/prompt_rule_precedence_builder.dart';
import 'package:tezo/core/intent/ambiguity_conflict_validator.dart';
import 'package:tezo/core/intent/extraction_pattern.dart';
import 'package:tezo/core/intent/filter_mask.dart';
import 'package:tezo/core/intent/generation_mode.dart';
import 'package:tezo/core/intent/intent_parse_result.dart';
import 'package:tezo/core/intent/intent_router.dart';
import 'package:tezo/core/intent/user_hard_constraints.dart';

/// Заглушка базового шаблона, если адаптер не передал production-промпт.
///
/// В проде сюда приходит `systemPromptGenRuV13`; в тестах — короткая строка.
const String kDefaultBasePromptTemplate =
    '[TEZO production template gen-ru-v13 — передаётся адаптером]';

/// Карточка UICE-пайплайна (до преобразования в `GeneratedCard`).
final class UiceCard {
  /// Создаёт карточку.
  const UiceCard({
    required this.front,
    required this.back,
    this.type = ConceptType.definition,
    this.sourceExcerpt = '',
    this.conceptIds = const <String>{},
    this.needsHumanReview = false,
    this.segmentIndex,
  });

  /// Вопрос / лицевая сторона (для cloze — цитата с `{{…}}`).
  final String front;

  /// Ответ / обратная сторона.
  final String back;

  /// Тип концепта (для приоритизации точного числа).
  final ConceptType type;

  /// Дословная цитата материала (provenance).
  final String sourceExcerpt;

  /// Какие концепты Gold-плана покрывает карточка.
  final Set<String> conceptIds;

  /// Нужна ручная проверка (низкоуверенная пара; в LLM не отправляется).
  final bool needsHumanReview;

  /// Номер сегмента, если карточка привязана к сегменту.
  final int? segmentIndex;

  /// Широкий ли концепт.
  bool get isBroad => type.isBroad;

  /// Копия с заменой полей.
  UiceCard copyWith({
    String? front,
    String? back,
    ConceptType? type,
    String? sourceExcerpt,
    Set<String>? conceptIds,
    bool? needsHumanReview,
    int? segmentIndex,
  }) {
    return UiceCard(
      front: front ?? this.front,
      back: back ?? this.back,
      type: type ?? this.type,
      sourceExcerpt: sourceExcerpt ?? this.sourceExcerpt,
      conceptIds: conceptIds ?? this.conceptIds,
      needsHumanReview: needsHumanReview ?? this.needsHumanReview,
      segmentIndex: segmentIndex ?? this.segmentIndex,
    );
  }

  /// JSON для аудита/тестов.
  Map<String, Object?> toJson() => <String, Object?>{
    'front': front,
    'back': back,
    'type': type.name,
    'excerpt': sourceExcerpt,
    'concept_ids': conceptIds.toList(),
    'needs_human_review': needsHumanReview,
  };

  @override
  String toString() => 'UiceCard("$front" → "$back")';
}

/// Вход оркестратора.
final class UiceRequest {
  /// Создаёт запрос.
  const UiceRequest({
    required this.rawText,
    required this.userRequest,
    this.requestedCards = 20,
    this.goldPlan,
    this.basePromptTemplate = kDefaultBasePromptTemplate,
  });

  /// Полный текст документа.
  final String rawText;

  /// Текст пользовательского запроса.
  final String userRequest;

  /// Сколько карточек заказано (если не задано точное число).
  final int requestedCards;

  /// Готовый Gold-план; `null` — выводится из структуры документа.
  final List<ConceptRef>? goldPlan;

  /// Production-шаблон промпта.
  final String basePromptTemplate;
}

/// Результат работы оркестратора.
sealed class UiceOutcome {
  /// Создаёт результат.
  const UiceOutcome({
    required this.llmCalls,
    required this.audit,
    required this.parsed,
  });

  /// Сколько платных LLM-вызовов сделано.
  final int llmCalls;

  /// Журнал решений.
  final List<String> audit;

  /// Разобранное намерение (с вердиктом валидатора).
  final IntentParseResult parsed;
}

/// Пайплайн остановлен до платных вызовов.
final class UiceRejected extends UiceOutcome {
  /// Создаёт отказ.
  const UiceRejected({
    required this.validation,
    required super.llmCalls,
    required super.audit,
    required super.parsed,
  });

  /// Причина остановки.
  final ValidationAmbiguous validation;
}

/// Пайплайн завершён.
final class UiceCompleted extends UiceOutcome {
  /// Создаёт результат.
  const UiceCompleted({
    required this.cards,
    required this.needsHumanReview,
    required this.phases,
    required this.repairCalls,
    required this.shortfall,
    required super.llmCalls,
    required super.audit,
    required super.parsed,
    this.coveragePlan,
    this.filteredGoldPlan = const <ConceptRef>[],
  });

  /// Принятые карточки.
  final List<UiceCard> cards;

  /// Пары/карточки, отправленные человеку (LLM не трогал).
  final List<UiceCard> needsHumanReview;

  /// Пройденные фазы.
  final List<String> phases;

  /// Сколько точечных repair-вызовов сделано.
  final int repairCalls;

  /// Насколько недобрано до точного числа (0 — добрано).
  final int shortfall;

  /// План покрытия (для аудита), `null` — directExtraction.
  final CoverageRepairPlan? coveragePlan;

  /// Gold-план после маски.
  final List<ConceptRef> filteredGoldPlan;
}

/// Запрос одного вызова генерации в порт.
final class GenerationInvocation {
  /// Создаёт запрос.
  const GenerationInvocation({
    required this.prompt,
    required this.constraints,
    required this.mode,
    required this.maxCards,
    required this.reasoningEnabled,
    this.repairTarget,
    this.alreadyCreated = const <String>[],
    this.segmentIndex,
    this.filterMask = FilterMask.empty,
  });

  /// Полный промпт (иерархия UICE + базовый шаблон).
  final String prompt;

  /// Жёсткие ограничения.
  final UserHardConstraints constraints;

  /// Режим.
  final GenerationMode mode;

  /// Сколько карточек просить.
  final int maxCards;

  /// Включён ли reasoning для этого вызова.
  final bool reasoningEnabled;

  /// Концепт, который добирается (repair-вызов), `null` — обычная генерация.
  final ConceptRef? repairTarget;

  /// Front-ы уже принятых карточек (`<already_created>`).
  final List<String> alreadyCreated;

  /// Сегмент, по которому идёт генерация.
  final int? segmentIndex;

  /// Маска Gold-плана.
  final FilterMask filterMask;

  /// Repair-вызов?
  bool get isRepair => repairTarget != null;
}

/// Ответ порта генерации.
final class GenerationBatch {
  /// Создаёт ответ.
  const GenerationBatch({required this.cards, required this.llmCalls});

  /// Карточки.
  final List<UiceCard> cards;

  /// Сколько вызовов сделал порт.
  final int llmCalls;
}

/// Ответ порта критика.
final class CriticBatch {
  /// Создаёт ответ.
  const CriticBatch({required this.cards, required this.llmCalls});

  /// Оставленные критиком карточки.
  final List<UiceCard> cards;

  /// Сколько вызовов сделал критик.
  final int llmCalls;
}

/// Порт генерации (реальный адаптер использует P-путь/DeepSeek).
abstract interface class GenerationPort {
  /// Генерирует карточки по запросу.
  Future<GenerationBatch> generate(GenerationInvocation invocation);
}

/// Порт критика (не переписывает карточки, только отбраковывает).
abstract interface class CriticPort {
  /// Проверяет карточки.
  Future<CriticBatch> review(List<UiceCard> cards, {required bool finalPass});
}

/// Оркестратор UICE.
class GenerationOrchestrator {
  /// Создаёт оркестратор.
  const GenerationOrchestrator({
    required this.generationPort,
    required this.criticPort,
    this.router = const IntentRouter(),
    this.validator = const AmbiguityConflictValidator(),
    this.analyzer = const DocumentStructureAnalyzer(),
    this.pairing = const PairingPipeline(),
    this.promptBuilder = const PromptRulePrecedenceBuilder(),
    this.repairController = const CoverageRepairController(),
    this.onAudit,
    this.maxRepairCalls = 8,
  });

  /// Генерация.
  final GenerationPort generationPort;

  /// Критик.
  final CriticPort criticPort;

  /// Роутер намерения.
  final IntentRouter router;

  /// Валидатор противоречий.
  final AmbiguityConflictValidator validator;

  /// Анализатор структуры.
  final DocumentStructureAnalyzer analyzer;

  /// PairingPipeline (verbatim).
  final PairingPipeline pairing;

  /// Построитель промпта.
  final PromptRulePrecedenceBuilder promptBuilder;

  /// Контроллер Coverage-Repair.
  final CoverageRepairController repairController;

  /// Журнал аудита.
  final void Function(String line)? onAudit;

  /// Максимум repair-вызовов.
  final int maxRepairCalls;

  /// Выполняет поток.
  Future<UiceOutcome> run(UiceRequest request) async {
    final List<String> audit = <String>[];
    void log(String line) {
      audit.add(line);
      onAudit?.call(line);
    }

    final DocumentStructureReport document = analyzer.analyze(request.rawText);
    log(
      'structure segments=${document.segmentCount} '
      'layout=${document.detectedLayout?.name ?? 'none'} '
      'answers_at_end=${document.hasAnswerKeyAtEnd}',
    );

    final IntentParseResult routed = await router.routeWithLlm(
      request.userRequest,
      document,
    );
    final ValidationResult validation = validator.validate(
      routed.constraints,
      document,
    );
    final IntentParseResult parsed = routed.copyWith(validation: validation);
    log(
      'intent mode=${parsed.mode.name} confidence='
      '${parsed.confidence.toStringAsFixed(2)} validation='
      '${validation is ValidationAmbiguous ? validation.reasonCode.name : 'ok'}',
    );

    // STOP до любого платного вызова LLM.
    if (validation is ValidationAmbiguous) {
      log('stop:${validation.reasonCode.name} llm_calls=0');
      return UiceRejected(
        validation: validation,
        llmCalls: 0,
        audit: List<String>.unmodifiable(audit),
        parsed: parsed,
      );
    }
    if (!parsed.isGenerationRequest) {
      const ValidationAmbiguous outOfDomain = ValidationAmbiguous(
        reasonCode: ValidationReasonCode.outOfDomainIntent,
        userMessage: 'Запрос не про создание карточек.',
        suggestedFixes: <String>[
          'Опишите, какие карточки нужны: тема, формат и раздел документа.',
          'Перевод, конспект и переписывание — не генерация карточек.',
        ],
      );
      log('stop:outOfDomain llm_calls=0');
      return UiceRejected(
        validation: outOfDomain,
        llmCalls: 0,
        audit: List<String>.unmodifiable(audit),
        parsed: parsed.copyWith(validation: outOfDomain),
      );
    }

    if (parsed.isDirectExtraction) {
      return _runDirectExtraction(request, document, parsed, audit, log);
    }
    return _runGenerated(request, document, parsed, audit, log);
  }

  UiceCompleted _runDirectExtraction(
    UiceRequest request,
    DocumentStructureReport document,
    IntentParseResult parsed,
    List<String> audit,
    void Function(String line) log,
  ) {
    final ExtractionPattern pattern =
        parsed.extractionPattern ?? _fallbackExtractionPattern(document);
    log(
      'pairing layout=${pattern.layout.name} strategy=${pattern.pairingStrategy.name}',
    );
    final List<UiceCard> review = <UiceCard>[];
    final List<UiceCard> cards = <UiceCard>[];
    if (parsed.mode == GenerationMode.codeFocused) {
      cards.addAll(_extractCodeCards(document));
    } else {
      final List<QaBlockPair> pairs = pairing.buildPairs(document, pattern);
      for (final QaBlockPair pair in pairs) {
        final ConceptType type = _typeOfText(pair.answerRaw);
        if (parsed.filterMask.excludedFromGoldPlan.contains(type)) continue;
        final int offset = document.rawText.indexOf(pair.answerRaw.trim());
        if (offset >= 0) {
          final DocumentSegment? segment = _segmentAt(document, offset);
          if (segment != null &&
              !parsed.constraints.scope.allowsSegment(segment.index)) {
            continue;
          }
        }
        final UiceCard card = UiceCard(
          front: pair.questionRaw,
          back: pair.answerRaw,
          type: type,
          sourceExcerpt: pair.anchor,
          needsHumanReview: pair.needsHumanReview,
        );
        if (pair.needsHumanReview) {
          review.add(card);
        } else {
          cards.add(card);
        }
      }
    }
    final int limit = _targetCount(request, parsed);
    final List<UiceCard> accepted = cards.length > limit
        ? List<UiceCard>.unmodifiable(cards.take(limit))
        : List<UiceCard>.unmodifiable(cards);
    final int shortfall = parsed.constraints.exactCardCount == null
        ? 0
        : (parsed.constraints.exactCardCount! - accepted.length).clamp(
            0,
            1 << 30,
          );
    log(
      'pairing.done pairs=${cards.length + review.length} '
      'accepted=${accepted.length} review=${review.length} llm_calls=0',
    );
    return UiceCompleted(
      cards: accepted,
      needsHumanReview: List<UiceCard>.unmodifiable(review),
      phases: List<String>.unmodifiable(<String>[
        'intent',
        'structure',
        'pairing',
      ]),
      repairCalls: 0,
      shortfall: shortfall,
      llmCalls: 0,
      audit: List<String>.unmodifiable(audit),
      parsed: parsed,
      filteredGoldPlan: const <ConceptRef>[],
    );
  }

  Future<UiceCompleted> _runGenerated(
    UiceRequest request,
    DocumentStructureReport document,
    IntentParseResult parsed,
    List<String> audit,
    void Function(String line) log,
  ) async {
    final List<ConceptRef> goldPlan =
        request.goldPlan ?? _deriveGoldPlan(document, parsed);
    // Область запроса исключает сегменты из Gold-плана полностью — до маски и
    // до генерации, а не только из вывода.
    final List<ConceptRef> scopedGold = <ConceptRef>[
      for (final ConceptRef concept in goldPlan)
        if (concept.segmentIndex == null ||
            parsed.constraints.scope.allowsSegment(concept.segmentIndex!))
          concept,
    ];
    final List<ConceptRef> filteredGold = parsed.filterMask.apply(scopedGold);
    log(
      'gold plan=${goldPlan.length} scoped=${scopedGold.length} '
      'filtered=${filteredGold.length} '
      'scope_skipped=${goldPlan.length - scopedGold.length} '
      'mask_skipped=${scopedGold.length - filteredGold.length}',
    );
    final int target = _targetCount(request, parsed);
    final String prompt = promptBuilder.build(
      parsed.constraints,
      parsed.mode,
      request.basePromptTemplate,
    );
    final List<String> phases = <String>['intent', 'structure', 'prompt'];

    final _BaseOutcome base = await _generateBase(
      request: request,
      parsed: parsed,
      target: target,
      prompt: prompt,
      log: log,
    );
    var llmCalls = base.llmCalls;
    log('generation.base cards=${base.cards.length} calls=${base.llmCalls}');
    phases.add('generation');

    final CriticBatch critic = await criticPort.review(
      base.cards,
      finalPass: false,
    );
    llmCalls += critic.llmCalls;
    final List<UiceCard> cards = _dedupeCards(critic.cards);
    log('critic.base kept=${cards.length} calls=${critic.llmCalls}');
    phases.add('critic');

    final Set<String> covered = <String>{
      for (final UiceCard card in cards) ...card.conceptIds,
    };
    CoverageRepairPlan plan = repairController.computeDeficit(
      goldPlan: scopedGold,
      coveredConceptIds: covered,
      mask: parsed.filterMask,
      exactCardCount: parsed.constraints.exactCardCount,
      acceptedCount: cards.length,
    );
    log(
      'coverage_repair deficits=${plan.deficits.length} '
      'targets=${plan.targets.length} mask_skipped=${plan.skippedByMask}',
    );

    var repairCalls = 0;
    if (plan.canRepair) {
      phases.add('coverage_repair');
      for (final CoverageDeficit deficit in plan.targets) {
        if (parsed.constraints.exactCardCount != null &&
            cards.length >= parsed.constraints.exactCardCount!) {
          break;
        }
        if (repairCalls >= maxRepairCalls) break;
        final GenerationBatch repair = await generationPort.generate(
          GenerationInvocation(
            prompt: prompt,
            constraints: parsed.constraints,
            mode: parsed.mode,
            maxCards: 1,
            reasoningEnabled: true,
            repairTarget: deficit.concept,
            alreadyCreated: <String>[
              for (final UiceCard card in cards) card.front,
            ],
            filterMask: parsed.filterMask,
          ),
        );
        llmCalls += repair.llmCalls;
        repairCalls++;
        final List<UiceCard> acceptedForTarget = <UiceCard>[];
        for (final UiceCard card in repair.cards) {
          if (_isDuplicate(card, cards) ||
              _isDuplicate(card, acceptedForTarget)) {
            continue;
          }
          // Verbatim/provenance guard: цитата обязана быть в документе.
          if (card.sourceExcerpt.isNotEmpty &&
              !document.rawText.contains(card.sourceExcerpt.trim())) {
            log('coverage_repair.drop_unanchored ${deficit.concept.id}');
            continue;
          }
          acceptedForTarget.add(card);
        }
        if (acceptedForTarget.isEmpty) {
          log(
            'coverage_repair.empty ${deficit.concept.id} calls=${repair.llmCalls}',
          );
          continue;
        }
        final CriticBatch repairCritic = await criticPort.review(
          acceptedForTarget,
          finalPass: true,
        );
        llmCalls += repairCritic.llmCalls;
        for (final UiceCard card in repairCritic.cards) {
          if (!_isDuplicate(card, cards)) {
            cards.add(
              card.copyWith(
                conceptIds: <String>{...card.conceptIds, deficit.concept.id},
              ),
            );
          }
        }
        log(
          'coverage_repair ${deficit.concept.id} '
          'kept=${repairCritic.cards.length} calls=${repair.llmCalls}',
        );
      }
    }

    final CriticBatch finalCritic = await criticPort.review(
      cards,
      finalPass: true,
    );
    llmCalls += finalCritic.llmCalls;
    List<UiceCard> finalCards = List<UiceCard>.of(finalCritic.cards);
    finalCards = _enforceCount(finalCards, parsed);
    phases.add('final_critic');

    final Set<String> finalCovered = <String>{
      for (final UiceCard card in finalCards) ...card.conceptIds,
    };
    plan = repairController.computeDeficit(
      goldPlan: scopedGold,
      coveredConceptIds: finalCovered,
      mask: parsed.filterMask,
      exactCardCount: parsed.constraints.exactCardCount,
      acceptedCount: finalCards.length,
    );
    final int exact = parsed.constraints.exactCardCount ?? 0;
    final int shortfall = parsed.constraints.exactCardCount == null
        ? 0
        : (exact - finalCards.length).clamp(0, 1 << 30);
    log(
      'done cards=${finalCards.length} llm_calls=$llmCalls '
      'repair_calls=$repairCalls shortfall=$shortfall',
    );
    return UiceCompleted(
      cards: List<UiceCard>.unmodifiable(finalCards),
      needsHumanReview: const <UiceCard>[],
      phases: List<String>.unmodifiable(phases),
      repairCalls: repairCalls,
      shortfall: shortfall,
      llmCalls: llmCalls,
      audit: List<String>.unmodifiable(audit),
      parsed: parsed,
      coveragePlan: plan,
      filteredGoldPlan: List<ConceptRef>.unmodifiable(filteredGold),
    );
  }

  Future<_BaseOutcome> _generateBase({
    required UiceRequest request,
    required IntentParseResult parsed,
    required int target,
    required String prompt,
    required void Function(String line) log,
  }) async {
    final SegmentedGenerationPlan? plan = parsed.segmentedPlan;
    if (plan == null || plan.isEmpty) {
      final GenerationBatch batch = await generationPort.generate(
        GenerationInvocation(
          prompt: prompt,
          constraints: parsed.constraints,
          mode: parsed.mode,
          maxCards: target,
          reasoningEnabled: false,
          filterMask: parsed.filterMask,
        ),
      );
      return _BaseOutcome(cards: batch.cards, llmCalls: batch.llmCalls);
    }
    final List<UiceCard> cards = <UiceCard>[];
    var calls = 0;
    var remaining = math.max(1, target);
    final int count = plan.assignments.length;
    for (var index = 0; index < count; index++) {
      final SegmentGenerationAssignment assignment = plan.assignments[index];
      final int slotsLeft = count - index;
      final int allocation = index == count - 1
          ? math.max(1, remaining)
          : math.max(1, remaining ~/ slotsLeft);
      remaining = math.max(0, remaining - allocation);
      final UserHardConstraints scoped = parsed.constraints.copyWith(
        scope: DocumentScope(includeSegments: <int>{assignment.segmentIndex}),
      );
      final String segmentPrompt = promptBuilder.build(
        scoped,
        assignment.mode,
        request.basePromptTemplate,
      );
      final GenerationBatch batch = await generationPort.generate(
        GenerationInvocation(
          prompt: segmentPrompt,
          constraints: scoped,
          mode: assignment.mode,
          maxCards: allocation,
          reasoningEnabled: false,
          segmentIndex: assignment.segmentIndex,
          filterMask: parsed.filterMask,
        ),
      );
      cards.addAll(batch.cards);
      calls += batch.llmCalls;
      log(
        'generation.segment ${assignment.segmentIndex} '
        'mode=${assignment.mode.name} cards=${batch.cards.length} '
        'calls=${batch.llmCalls}',
      );
    }
    return _BaseOutcome(cards: cards, llmCalls: calls);
  }

  List<UiceCard> _extractCodeCards(DocumentStructureReport document) {
    final List<String> lines = document.rawText.split('\n');
    final List<String> blocks = <String>[];
    final List<String> buffer = <String>[];
    var inFence = false;
    for (final String line in lines) {
      if (line.trimLeft().startsWith('```')) {
        if (inFence) {
          blocks.add(buffer.join('\n'));
          buffer.clear();
        }
        inFence = !inFence;
        continue;
      }
      if (inFence) buffer.add(line);
    }
    if (blocks.isEmpty) {
      final List<String> indented = <String>[];
      for (final String line in lines) {
        final bool code = line.startsWith('    ') || line.startsWith('\t');
        if (code) {
          indented.add(line.substring(line.startsWith('\t') ? 1 : 4));
        } else if (indented.isNotEmpty) {
          blocks.add(indented.join('\n'));
          indented.clear();
        }
      }
      if (indented.isNotEmpty) blocks.add(indented.join('\n'));
    }
    final List<UiceCard> cards = <UiceCard>[];
    for (final String block in blocks) {
      final List<String> blockLines = block
          .split('\n')
          .where((String line) => line.trim().isNotEmpty)
          .toList();
      if (blockLines.length < 2) continue;
      final String signature = blockLines.first.trim();
      cards.add(
        UiceCard(
          front: signature,
          back: block,
          type: ConceptType.code,
          sourceExcerpt: block,
        ),
      );
      if (cards.length >= 20) break;
    }
    return cards;
  }

  DocumentSegment? _segmentAt(DocumentStructureReport document, int offset) {
    for (final DocumentSegment segment in document.segments) {
      if (offset >= segment.start && offset < segment.end) return segment;
    }
    return null;
  }

  int _targetCount(UiceRequest request, IntentParseResult parsed) {
    final int? exact = parsed.constraints.exactCardCount;
    if (exact != null && exact > 0) return exact;
    final CountBound? bound = parsed.constraints.countBound;
    if (bound != null) return bound.max;
    return request.requestedCards;
  }

  List<UiceCard> _enforceCount(List<UiceCard> cards, IntentParseResult parsed) {
    final int? exact = parsed.constraints.exactCardCount;
    final int? max = exact ?? parsed.constraints.countBound?.max;
    if (max == null || cards.length <= max) return cards;
    // Стратегия приоритизации: при избытке сохраняем широкие концепты
    // (definition/formula/relation/classification), затем — порядок документа.
    final List<UiceCard> prioritized = <UiceCard>[...cards];
    final Map<UiceCard, int> order = <UiceCard, int>{
      for (var index = 0; index < cards.length; index++) cards[index]: index,
    };
    prioritized.sort((UiceCard left, UiceCard right) {
      final int byBreadth = (right.isBroad ? 1 : 0).compareTo(
        left.isBroad ? 1 : 0,
      );
      if (byBreadth != 0) return byBreadth;
      return order[left]!.compareTo(order[right]!);
    });
    final List<UiceCard> kept = prioritized.take(max).toList();
    kept.sort(
      (UiceCard left, UiceCard right) => order[left]!.compareTo(order[right]!),
    );
    return kept;
  }

  List<UiceCard> _dedupeCards(List<UiceCard> input) {
    final List<UiceCard> result = <UiceCard>[];
    final Set<String> seen = <String>{};
    for (final UiceCard card in input) {
      final String key = _normalizeText(card.front);
      if (key.isEmpty || !seen.add(key)) continue;
      result.add(card);
    }
    return result;
  }

  bool _isDuplicate(UiceCard card, List<UiceCard> existing) {
    final String front = _normalizeText(card.front);
    if (front.isEmpty) return true;
    for (final UiceCard other in existing) {
      if (identical(card, other)) continue;
      if (_normalizeText(other.front) == front) return true;
    }
    return false;
  }

  String _normalizeText(String value) => value
      .toLowerCase()
      .replaceAll('ё', 'е')
      .replaceAll(RegExp(r'[^\wа-яА-Я]+'), ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();

  ExtractionPattern _fallbackExtractionPattern(
    DocumentStructureReport document,
  ) {
    switch (document.detectedLayout) {
      case ExtractionSourceLayout.comparisonTable:
        return const ExtractionPattern(
          layout: ExtractionSourceLayout.comparisonTable,
          verbatimOnly: true,
          pairingStrategy: PairingStrategy.tableRows,
        );
      case ExtractionSourceLayout.glossaryList:
        return const ExtractionPattern(
          layout: ExtractionSourceLayout.glossaryList,
          verbatimOnly: true,
          pairingStrategy: PairingStrategy.glossaryTerms,
        );
      case ExtractionSourceLayout.inline:
        return const ExtractionPattern(
          layout: ExtractionSourceLayout.inline,
          verbatimOnly: true,
          pairingStrategy: PairingStrategy.sequential,
        );
      case ExtractionSourceLayout.sideBySideColumns:
        return const ExtractionPattern(
          layout: ExtractionSourceLayout.sideBySideColumns,
          verbatimOnly: true,
          pairingStrategy: PairingStrategy.columns,
        );
      case ExtractionSourceLayout.questionsFirstAnswersLast:
      case null:
        return ExtractionPattern.questionsFirstAnswersLast;
    }
  }

  ConceptType _typeOfText(String text) {
    final String value = text.toLowerCase();
    if (value.contains('```') ||
        value.contains('();') ||
        RegExp(r'^\s*(?:function|def|class|const|var|final)\b')
            .hasMatch(value)) {
      return ConceptType.code;
    }
    if (value.contains('=') ||
        value.contains('\\frac') ||
        RegExp(r'[a-zа-я]\s*=\s*[^=]').hasMatch(value)) {
      return ConceptType.formula;
    }
    if (RegExp(r'\b(?:1[0-9]{3}|20[0-9]{2})\b').hasMatch(value) &&
        !RegExp(r'\b\d+[.,]\d+\b').hasMatch(value)) {
      return ConceptType.date;
    }
    if (RegExp(r'\b\d+(?:[.,]\d+)?\b').hasMatch(value)) {
      return ConceptType.numeric;
    }
    return ConceptType.definition;
  }

  /// Выводит Gold-план из структуры документа, уважая область запроса.
  List<ConceptRef> _deriveGoldPlan(
    DocumentStructureReport document,
    IntentParseResult parsed,
  ) {
    final List<ConceptRef> concepts = <ConceptRef>[];
    final Set<String> seen = <String>{};
    var counter = 0;
    for (final DocumentSegment segment in document.segments) {
      if (!parsed.constraints.scope.allowsSegment(segment.index)) continue;
      final List<String> sentences = segment.text
          .split(RegExp(r'(?<=[.!?])\s+|\n+'))
          .map((String sentence) => sentence.trim())
          .where((String sentence) => sentence.length >= 20)
          .take(40)
          .toList();
      for (final String sentence in sentences) {
        final ConceptType? type = _classifySentence(sentence, segment);
        if (type == null) continue;
        final String key = _normalizeText(sentence);
        if (!seen.add(key)) continue;
        counter++;
        concepts.add(
          ConceptRef(
            id: 'gold-$counter',
            text: sentence.length > 180
                ? '${sentence.substring(0, 180)}…'
                : sentence,
            type: type,
            anchor: sentence.length > 320
                ? sentence.substring(0, 320)
                : sentence,
            segmentIndex: segment.index,
          ),
        );
        if (concepts.length >= 80) break;
      }
      if (concepts.length >= 80) break;
    }
    return concepts;
  }

  ConceptType? _classifySentence(String sentence, DocumentSegment segment) {
    final String value = sentence.toLowerCase();
    if (_isCodeLine(sentence)) return ConceptType.code;
    if (value.contains('=') ||
        value.contains('\\frac') ||
        RegExp(r'[a-zа-я]\s*=\s*[^=]').hasMatch(value)) {
      return ConceptType.formula;
    }
    if (value.contains('— это') ||
        value.contains(' - это') ||
        value.contains('называется') ||
        value.contains('определяется как') ||
        value.contains('представляет собой')) {
      return ConceptType.definition;
    }
    if (value.contains('делится на') ||
        value.contains('классификац') ||
        value.contains('виды ') ||
        value.contains('типы ')) {
      return ConceptType.classification;
    }
    if (value.contains('зависит от') ||
        value.contains('влияет') ||
        value.contains('приводит к') ||
        value.contains('следствие')) {
      return ConceptType.relation;
    }
    if (value.contains('сначала') ||
        value.contains('затем') ||
        value.contains('порядок') ||
        value.contains('этап')) {
      return ConceptType.procedure;
    }
    if (RegExp(r'\b(?:1[0-9]{3}|20[0-9]{2})\b').hasMatch(value)) {
      return ConceptType.date;
    }
    if (RegExp(r'\b\d+(?:[.,]\d+)?\b').hasMatch(value)) {
      return ConceptType.numeric;
    }
    // Строка-определение глоссария: «термин — объяснение».
    if (RegExp(r'^[^—–-]{2,80}\s+[—–-]\s+\S').hasMatch(sentence)) {
      return ConceptType.definition;
    }
    return null;
  }

  bool _isCodeLine(String sentence) {
    final String trimmed = sentence.trimLeft();
    return trimmed.startsWith('    ') ||
        trimmed.startsWith('```') ||
        RegExp(r'^\s*(?:function|def|class|const|var|final)\b')
            .hasMatch(trimmed);
  }
}

/// Итог базовой генерации (одна фаза или сегментный план).
final class _BaseOutcome {
  const _BaseOutcome({required this.cards, required this.llmCalls});

  final List<UiceCard> cards;
  final int llmCalls;
}
