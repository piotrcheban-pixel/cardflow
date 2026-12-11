/// Роутер пользовательского намерения (UICE, сессия 4).
///
/// Двухступенчатая классификация:
/// 1. быстрые локальные правила/regex по словарю маркеров (русский + английский)
///    — бесплатно и детерминированно;
/// 2. при уверенности ниже [kLlmFallbackConfidence] — дешёвый LLM-классификатор
///    (`temperature=0`, строгая JSON-схема) через порт [IntentClassifierPort].
///
/// Контракт метода [route] — синхронный (`IntentParseResult route(String,
/// DocumentStructureReport)`); LLM-фолбэк — отдельный [routeWithLlm], чтобы
/// детерминированные тесты и валидатор не зависели от сети.
library;

import 'package:tezo/core/document/document_structure_analyzer.dart';
import 'package:tezo/core/intent/extraction_pattern.dart';
import 'package:tezo/core/intent/generation_mode.dart';
import 'package:tezo/core/intent/intent_parse_result.dart';
import 'package:tezo/core/intent/pedagogical_style.dart';
import 'package:tezo/core/intent/user_hard_constraints.dart';

/// Порог уверенности локальных правил, ниже которого разрешён LLM-фолбэк.
const double kLlmFallbackConfidence = 0.75;

/// Запрос к LLM-классификатору намерения.
final class IntentClassificationRequest {
  /// Создаёт запрос.
  const IntentClassificationRequest({
    required this.rawRequest,
    required this.documentSummary,
    required this.ruleConfidence,
  });

  /// Исходный текст пользователя.
  final String rawRequest;

  /// Компактная сводка документа (заголовки/флаги, без полного текста).
  final String documentSummary;

  /// Уверенность локальных правил.
  final double ruleConfidence;

  /// JSON для адаптера (строгая схема на стороне провайдера).
  Map<String, Object?> toJson() => <String, Object?>{
    'request': rawRequest,
    'document': documentSummary,
    'rule_confidence': ruleConfidence,
    'schema': <String, Object?>{
      'constraints': <String, Object?>{
        'allowed_content_types': <String>[],
        'forbidden_content_types': <String>[],
        'forced_card_format': null,
        'exact_card_count': null,
        'language_policy': null,
        'pedagogical_style': null,
        'allow_meta_questions': null,
        'suppress_trivial_concepts': null,
        'scope': <String, Object?>{},
      },
      'mode': null,
      'confidence': 0.0,
    },
  };
}

/// Ответ LLM-классификатора.
final class IntentClassificationResponse {
  /// Создаёт ответ.
  const IntentClassificationResponse({
    this.constraints,
    this.mode,
    this.extractionPattern,
    this.confidence = 0,
  });

  /// Уточнённые ограничения.
  final UserHardConstraints? constraints;

  /// Уточнённый режим.
  final GenerationMode? mode;

  /// Уточнённый паттерн извлечения.
  final ExtractionPattern? extractionPattern;

  /// Уверенность классификатора.
  final double confidence;
}

/// Порт LLM-классификатора (реализация — в API-слое, с temperature=0).
abstract interface class IntentClassifierPort {
  /// Классифицирует запрос; ошибка транспорта не должна ломать пайплайн.
  Future<IntentClassificationResponse> classify(
    IntentClassificationRequest request,
  );
}

/// Роутер намерения.
class IntentRouter {
  /// Создаёт роутер.
  const IntentRouter({this.classifier, this.onAudit});

  /// LLM-классификатор для неоднозначных запросов; `null` — только правила.
  final IntentClassifierPort? classifier;

  /// Журнал аудита (confidence/правила/LLM-фолбэк).
  final void Function(String line)? onAudit;

  /// Разбирает запрос локальными правилами (синхронно, без сети).
  IntentParseResult route(String userRequestText, DocumentStructureReport doc) {
    final _ParsedIntent parsed = _parse(userRequestText, doc);
    final UserHardConstraints constraints = parsed.toConstraints();
    final IntentParseResult result = IntentParseResult(
      constraints: constraints,
      mode: parsed.mode,
      extractionPattern: parsed.extractionPattern,
      filterMask: constraints.toFilterMask(),
      segmentedPlan: parsed.segmentedPlan,
      confidence: parsed.confidence,
      isGenerationRequest: !constraints.isOutOfDomain,
      auditTrail: parsed.audit,
      rawRequest: userRequestText,
    );
    onAudit?.call(
      'intent.route confidence=${parsed.confidence.toStringAsFixed(2)} '
      'mode=${parsed.mode.name} '
      'ambiguous_local=${result.constraints.isOutOfDomain || result.constraints.wordlessRequested}',
    );
    return result;
  }

  /// Разбирает запрос; при низкой уверенности правил спрашивает
  /// LLM-классификатор (temperature=0, строгая схема — обязанность адаптера).
  Future<IntentParseResult> routeWithLlm(
    String userRequestText,
    DocumentStructureReport doc,
  ) async {
    final IntentParseResult local = route(userRequestText, doc);
    if (classifier == null ||
        local.confidence >= kLlmFallbackConfidence ||
        !local.isGenerationRequest) {
      return local;
    }
    try {
      final IntentClassificationResponse response = await classifier!.classify(
        IntentClassificationRequest(
          rawRequest: userRequestText,
          documentSummary: _documentSummary(doc),
          ruleConfidence: local.confidence,
        ),
      );
      final UserHardConstraints merged = response.constraints == null
          ? local.constraints
          : local.constraints.merge(response.constraints!);
      final IntentParseResult result = local.copyWith(
        constraints: merged,
        mode: response.mode ?? local.mode,
        extractionPattern:
            response.extractionPattern ?? local.extractionPattern,
        filterMask: merged.toFilterMask(),
        confidence: response.confidence > local.confidence
            ? response.confidence
            : local.confidence,
        auditTrail: <String>[
          ...local.auditTrail,
          'llm.classifier confidence=${response.confidence.toStringAsFixed(2)}',
        ],
      );
      onAudit?.call(
        'intent.route.llm confidence=${result.confidence.toStringAsFixed(2)} '
        'mode=${result.mode.name}',
      );
      return result;
    } on Object catch (error) {
      onAudit?.call('intent.route.llm.error $error');
      return local;
    }
  }

  String _documentSummary(DocumentStructureReport doc) {
    final StringBuffer buffer = StringBuffer()
      ..write('segments=${doc.segmentCount}; ')
      ..write('layout=${doc.detectedLayout?.name ?? 'none'}; ')
      ..write('answer_key=${doc.hasAnswerKeyAtEnd}; ')
      ..write('table=${doc.hasComparisonTable}; ')
      ..write('glossary=${doc.hasGlossary}; ')
      ..write('code=${doc.hasCodeBlocks}; ')
      ..write('headings=');
    final List<String> headings = <String>[
      for (final DocumentSegment segment in doc.segments)
        if (segment.heading.isNotEmpty) segment.heading,
    ];
    buffer.write(headings.take(12).join(' | '));
    return buffer.toString();
  }

  _ParsedIntent _parse(String text, DocumentStructureReport doc) {
    final _ParsedIntent intent = _ParsedIntent();
    final String normalized = _normalize(text);
    if (normalized.isEmpty) {
      intent.confidence = 1;
      intent.audit.add('empty_request -> standardQA');
      return intent;
    }
    intent.raw = normalized;

    // --- Вне домена -------------------------------------------------------
    if (_matches(normalized, <String>[
      r'^\s*переведи',
      r'переведи\s+документ',
      r'перевод\s+документа',
      r'translate\s+(?:the\s+)?document',
      r'^translate\b',
    ])) {
      intent.rawDirectives.add('intent:translate');
      intent.audit.add('ood:translate');
    } else if (_matches(normalized, <String>[
      r'сделай\s+конспект',
      r'сократи\s+документ',
      r'суммируй',
      r'перескажи\s+документ',
      r'summarize',
      r'make\s+a\s+summary',
    ])) {
      intent.rawDirectives.add('intent:summary');
      intent.audit.add('ood:summary');
    } else if (_matches(normalized, <String>[
      r'перепиши\s+документ',
      r'rewrite\s+the\s+document',
    ])) {
      intent.rawDirectives.add('intent:rewrite');
      intent.audit.add('ood:rewrite');
    }

    // --- Противоречивый формат -------------------------------------------
    if (_matches(normalized, <String>[
      r'без\s+слов',
      r'without\s+words',
      r'no\s+words',
    ])) {
      intent.rawDirectives.add('format:wordless');
      intent.audit.add('format:wordless');
    }

    // --- Язык -------------------------------------------------------------
    if (_matches(normalized, <String>[
      r'только\s+на\s+английском',
      r'без\s+перевода',
      r'не\s+переводи',
      r'only\s+english',
      r'keep\s+original',
      r'no\s+translation',
    ])) {
      intent.language = LanguagePolicy.keepOriginal;
      intent.rawDirectives.add('language:keep_original');
      intent.audit.add('language:keep_original');
    } else if (_matches(normalized, <String>[
      r'переведи\s+на\s+русск',
      r'translate\s+to\s+russian',
    ])) {
      intent.language = LanguagePolicy.translateToRussian;
      intent.audit.add('language:translate_ru');
    }

    // --- Стиль ------------------------------------------------------------
    if (_matches(normalized, <String>[
      r'как\s+(?:5|пяти)\s*-?\s*летн',
      r'\beli5\b',
      r'объясни\s+(?:как\s+)?просто',
      r'простыми\s+словами',
      r"explain\s+like\s+i'?m\s+5",
    ])) {
      intent.style = PedagogicalStyle.eli5;
      intent.mode = GenerationMode.eli5;
      intent.audit.add('style:eli5');
    }
    if (_matches(normalized, <String>[
      r'защит[аеуы]\s+лабораторн',
      r'к\s+защите\s+лабораторной',
      r'lab\s+defense',
    ])) {
      intent.style = PedagogicalStyle.labDefense;
      intent.mode = GenerationMode.examPrep;
      intent.allowMetaQuestions = true;
      intent.audit.add('style:labDefense+meta');
    }
    if (_matches(normalized, <String>[
      r'к\s+экзамену',
      r'экзаменационн',
      r'exam\s+prep',
    ])) {
      intent.style = PedagogicalStyle.examConceptual;
      intent.mode = GenerationMode.examPrep;
      intent.audit.add('style:exam');
    }
    if (_matches(normalized, <String>[
      r'к\s+собеседованию',
      r'на\s+собеседовании',
      r'interview\s+prep',
    ])) {
      intent.style = PedagogicalStyle.interviewPractical;
      intent.mode = GenerationMode.interviewPrep;
      intent.audit.add('style:interview');
    }

    // --- Сложность --------------------------------------------------------
    if (_matches(normalized, <String>[
      r'я\s+уже\s+(?:все|всё)\s+знаю',
      r'только\s+сложн',
      r'только\s+трудн',
      r'сложные\s+моменты',
      r'only\s+difficult',
      r'hard\s+parts',
      r'only\s+hard',
    ])) {
      intent.suppressTrivial = true;
      intent.audit.add('suppress_trivial');
    }

    // --- Формат -----------------------------------------------------------
    if (_matches(normalized, <String>[r'cloze', r'клоуз', r'пропуск'])) {
      intent.format = CardFormat.cloze;
      intent.mode = GenerationMode.clozeOnly;
      intent.audit.add('format:cloze');
    } else if (_matches(normalized, <String>[
      r'в\s+виде\s+таблиц',
      r'таблиц(?:ей|у|ы)',
      r'table\s+format',
    ])) {
      intent.format = CardFormat.table;
      intent.audit.add('format:table');
    } else if (_matches(normalized, <String>[
      r'дословн',
      r'verbatim',
      r'один\s*в\s*один',
      r'\b1\s*:\s*1\b',
    ])) {
      intent.format = CardFormat.verbatimPairs;
      intent.audit.add('format:verbatim');
    }

    // --- Контент ----------------------------------------------------------
    final bool formulasOnly = _matches(normalized, <String>[
      r'только\s+(?:по\s+)?формул',
      r'лишь\s+формул',
      r'only\s+formulas?',
      r'никаких\s+текстовых\s+вопросов',
      r'без\s+текстовых\s+вопросов',
    ]);
    if (formulasOnly) {
      intent.allowed.add(ContentTypeConstraint.formulas);
      intent.audit.add('content:only_formulas');
    }
    if (_matches(normalized, <String>[
      r'без\s+цифр',
      r'без\s+чисел',
      r'no\s+numbers',
      r'without\s+numbers',
    ])) {
      intent.forbidden.add(ContentTypeConstraint.numbers);
      intent.audit.add('content:no_numbers');
    }
    if (_matches(normalized, <String>[
      r'только\s+определени',
      r'definitions?\s+only',
    ])) {
      intent.allowed.add(ContentTypeConstraint.definitionsOnly);
      intent.audit.add('content:only_definitions');
    }
    if (_matches(normalized, <String>[
      r'без\s+определени',
      r'no\s+definitions?',
    ])) {
      intent.forbidden.add(ContentTypeConstraint.definitionsOnly);
      intent.audit.add('content:no_definitions');
    }
    if (_matches(normalized, <String>[r'без\s+формул', r'no\s+formulas?'])) {
      intent.forbidden.add(ContentTypeConstraint.formulas);
      intent.audit.add('content:no_formulas');
    }
    if (_matches(normalized, <String>[
      r'только\s+имена',
      r'только\s+названия',
      r'names?\s+only',
    ])) {
      intent.allowed.add(ContentTypeConstraint.names);
      intent.audit.add('content:only_names');
    }
    if (_matches(normalized, <String>[
      r'только\s+пример',
      r'examples?\s+only',
    ])) {
      intent.allowed.add(ContentTypeConstraint.examples);
      intent.audit.add('content:only_examples');
    }
    if (_matches(normalized, <String>[
      r'мета-?вопрос',
      r'о\s+самом\s+документе',
      r'про\s+сам\s+документ',
      r'meta\s+questions?',
    ])) {
      intent.allowMetaQuestions = true;
      intent.audit.add('content:meta_allowed');
    }
    if (_matches(normalized, <String>[r'служебн', r'оформлени', r'trivia'])) {
      intent.allowMetaQuestions = true;
      intent.rawDirectives.add('content:trivia_allowed');
      intent.audit.add('content:trivia_allowed');
    }

    // --- Код --------------------------------------------------------------
    final bool codeMarker = _matches(normalized, <String>[
      r'\bкод[аеу]?\b',
      r'\bcode\b',
      r'синтаксис',
      r'функци[ия]\s+\w+',
    ]);
    final bool verbatim = _matches(normalized, <String>[
      r'дословн',
      r'verbatim',
      r'один\s*в\s*один',
    ]);
    if (codeMarker && verbatim) {
      intent.mode = GenerationMode.codeFocused;
      intent.allowed.add(ContentTypeConstraint.codeSnippets);
      intent.audit.add('mode:codeFocused+verbatim');
    } else if (codeMarker &&
        _matches(normalized, <String>[r'только\s+код', r'only\s+code'])) {
      intent.mode = GenerationMode.codeFocused;
      intent.allowed.add(ContentTypeConstraint.codeSnippets);
      intent.audit.add('mode:codeFocused');
    }

    // --- Сравнение / даты / события --------------------------------------
    final bool comparisonMarker = _matches(normalized, <String>[
      r'сопоставь',
      r'сравни',
      r'сравнени',
      r'таблиц',
      r'comparison',
      r'\bvs\b',
      r'дат[аыуе]\s+и\s+событи',
      r'событи[яй]\s+и\s+дат',
    ]);
    if (comparisonMarker) {
      if (doc.detectedLayout == ExtractionSourceLayout.comparisonTable ||
          doc.hasComparisonTable) {
        intent.mode = GenerationMode.tableComparison;
        intent.audit.add('mode:tableComparison(doc_table)');
      } else if (doc.detectedLayout ==
              ExtractionSourceLayout.questionsFirstAnswersLast ||
          doc.detectedLayout == ExtractionSourceLayout.glossaryList) {
        intent.mode = GenerationMode.directExtractionMatching;
        intent.audit.add('mode:directExtraction(comparison_fallback)');
      } else {
        intent.mode = GenerationMode.tableComparison;
        intent.audit.add('mode:tableComparison(no_table_fallback)');
      }
    }

    // --- Сквозное извлечение ---------------------------------------------
    final bool explicitExtraction = _matches(normalized, <String>[
      r'извлеки',
      r'готовые\s+пары',
      r'вопрос(?:ы)?\s+и\s+ответ(?:ы)?',
      r'exact\s+pairs',
      r'extract\s+pairs',
      r'дословн',
    ]);
    final bool strictContentFilter =
        intent.allowed.isNotEmpty || intent.forbidden.isNotEmpty;
    if (intent.mode == GenerationMode.standardQA &&
        (explicitExtraction ||
            (doc.detectedLayout ==
                    ExtractionSourceLayout.questionsFirstAnswersLast &&
                strictContentFilter))) {
      intent.mode = GenerationMode.directExtractionMatching;
      intent.audit.add('mode:directExtraction');
    }

    // --- Число карточек ---------------------------------------------------
    final RegExpMatch? zeroMatch = RegExp(
      r'(?:ровно\s+)?\b(0|ноль)\s+карточ',
      caseSensitive: false,
    ).firstMatch(normalized);
    if (zeroMatch != null) {
      intent.exactCardCount = 0;
      intent.audit.add('count:0');
    } else {
      final RegExpMatch? exactMatch =
          RegExp(
            r'ровно\s+(\d{1,3})\s+карточ',
            caseSensitive: false,
          ).firstMatch(normalized) ??
          RegExp(
            r'exactly\s+(\d{1,3})\s+cards?',
            caseSensitive: false,
          ).firstMatch(normalized);
      if (exactMatch != null) {
        intent.exactCardCount = int.parse(exactMatch.group(1)!);
        intent.audit.add('count:exact=${intent.exactCardCount}');
      } else {
        final RegExpMatch? rangeMatch = RegExp(
          r'(\d{1,3})\s*[-–]\s*(\d{1,3})\s+карточ',
          caseSensitive: false,
        ).firstMatch(normalized);
        if (rangeMatch != null) {
          final int min = int.parse(rangeMatch.group(1)!);
          final int max = int.parse(rangeMatch.group(2)!);
          if (max >= min) {
            intent.countBound = CountBound(min: min, max: max);
            intent.audit.add('count:bound=$min..$max');
          }
        }
      }
    }
    if (_matches(normalized, <String>[
      r'полное\s+покрытие',
      r'полностью\s+покрыт',
      r'весь\s+документ',
      r'по\s+всему\s+документу',
      r'full\s+coverage',
    ])) {
      intent.rawDirectives.add('coverage:full');
      intent.audit.add('coverage:full');
    }

    // --- Названное число концептов («покрой все 50 концептов») -------------
    //
    // Число при маркере покрытия — не число карточек: оно нужно валидатору,
    // чтобы доказать конфликт «ровно N карточек при M названных концептах».
    // Фраза без числа («покрой все концепты») числа не даёт — остаётся null.
    final RegExpMatch? statedConceptsMatch = RegExp(
      r'(?:покрой(?:те)?|покрыть|охвати(?:те)?|cover(?:ing)?)\s+'
      r'(?:все|всё|весь|all|полностью|fully|entirely)\s+'
      r'(\d{1,3})',
      caseSensitive: false,
    ).firstMatch(normalized);
    if (statedConceptsMatch != null &&
        !_conceptCountTailIsScope(
          normalized.substring(statedConceptsMatch.end),
        )) {
      intent.statedConceptCount = int.parse(statedConceptsMatch.group(1)!);
      intent.audit.add('coverage:concepts=${intent.statedConceptCount}');
    }

    // --- Область документа ------------------------------------------------
    final RegExpMatch? ignoreFirst =
        RegExp(
          r'игнорируй\s+(?:первые\s+)?(\d{1,2})\s+раздел',
          caseSensitive: false,
        ).firstMatch(normalized) ??
        RegExp(
          r'ignore\s+(?:the\s+)?first\s+(\d{1,2})\s+sections?',
          caseSensitive: false,
        ).firstMatch(normalized);
    if (ignoreFirst != null) {
      final int count = int.parse(ignoreFirst.group(1)!);
      intent.excludeSegments.addAll(<int>[
        for (var index = 1; index <= count; index++) index,
      ]);
      intent.audit.add('scope:exclude_first=$count');
    }
    final RegExpMatch? onlyOrdinal = RegExp(
      r'только\s+по\s+(перв|втор|трет|четверт|пят|шест|седьм|восьм|девят|десят)\w*',
      caseSensitive: false,
    ).firstMatch(normalized);
    if (onlyOrdinal != null) {
      final int number = _ordinalNumber(onlyOrdinal.group(1)!);
      if (number > 0) {
        intent.includeSegments.add(number);
        intent.audit.add('scope:only=$number');
      }
    }
    final RegExpMatch? onlyNumber = RegExp(
      r'только\s+(?:по\s+)?(\d{1,2})(?:-?му)?\s+раздел',
      caseSensitive: false,
    ).firstMatch(normalized);
    if (onlyNumber != null) {
      final int number = int.parse(onlyNumber.group(1)!);
      intent.includeSegments.add(number);
      intent.audit.add('scope:only=$number');
    }
    final RegExpMatch? headingRef = RegExp(
      r'(глав[аеуы]|chapter|раздел[аеу]?|section|част[ьи]|part|лабораторн\w*\s+работ[аеуы]|работ[аеуы]|lab|unit|lesson|topic|module|тем[аеуы])\s*(?:№|no\.?|номер)?\s*(\d{1,3}(?:\.\d+){0,2})',
      caseSensitive: false,
    ).firstMatch(normalized);
    if (headingRef != null && onlyNumber == null) {
      final String kind = headingRef.group(1)!;
      final String number = headingRef.group(2)!;
      final String canonical = kind.startsWith('глав')
          ? 'глава'
          : kind.startsWith('раздел')
          ? 'раздел'
          : kind.startsWith('част')
          ? 'часть'
          : kind.startsWith('работ')
          ? 'работа'
          : kind.startsWith('тем')
          ? 'тема'
          : kind;
      final String query = '$canonical $number';
      intent.headingQueries.add(query);
      intent.audit.add('scope:heading="$query"');
    }

    // --- Сегментный план --------------------------------------------------
    final bool segmentedMarker =
        normalized.contains('сначала') &&
        (normalized.contains('потом') || normalized.contains('затем'));
    if (segmentedMarker) {
      final int split = normalized.contains('потом')
          ? normalized.indexOf('потом')
          : normalized.indexOf('затем');
      final String firstClause = normalized.substring(0, split);
      final GenerationMode firstMode =
          _matches(firstClause, <String>[r'cloze', r'клоуз', r'пропуск'])
          ? GenerationMode.clozeOnly
          : _matches(firstClause, <String>[r'код', r'code'])
          ? GenerationMode.codeFocused
          : GenerationMode.standardQA;
      final GenerationMode secondMode =
          _matches(normalized, <String>[
            r'обычн',
            r'обыкнове',
            r'standard\s+qa',
            r'вопрос-ответ',
          ])
          ? GenerationMode.standardQA
          : GenerationMode.standardQA;
      intent.segmentedPlan = _segmentedPlan(
        doc,
        firstMode: firstMode,
        secondMode: secondMode,
        formulasFirst: firstClause.contains('формул'),
      );
      intent.mode = firstMode;
      intent.audit.add('segmented_plan:${firstMode.name}->${secondMode.name}');
    }

    // --- Уверенность ------------------------------------------------------
    final bool hasAnyMarker =
        intent.allowed.isNotEmpty ||
        intent.forbidden.isNotEmpty ||
        intent.format != null ||
        intent.exactCardCount != null ||
        intent.statedConceptCount != null ||
        intent.countBound != null ||
        intent.excludeSegments.isNotEmpty ||
        intent.includeSegments.isNotEmpty ||
        intent.headingQueries.isNotEmpty ||
        intent.style != PedagogicalStyle.neutral ||
        intent.mode != GenerationMode.standardQA ||
        intent.allowMetaQuestions ||
        intent.suppressTrivial ||
        intent.rawDirectives.isNotEmpty ||
        intent.segmentedPlan != null;
    if (hasAnyMarker) {
      intent.confidence = 0.97;
    } else if (_matches(normalized, <String>[
      r'наверное',
      r'возможно',
      r'как-нибудь',
      r'что-то',
      r'примерно',
      r'maybe',
      r'something',
    ])) {
      intent.confidence = 0.5;
      intent.audit.add('confidence:ambiguous_words');
    } else {
      intent.confidence = 0.55;
      intent.audit.add('confidence:no_explicit_markers');
    }

    // --- Паттерн извлечения ----------------------------------------------
    intent.extractionPattern = _extractionPattern(doc, intent);
    return intent;
  }

  ExtractionPattern? _extractionPattern(
    DocumentStructureReport doc,
    _ParsedIntent intent,
  ) {
    final bool wantsExtraction =
        intent.mode == GenerationMode.directExtractionMatching ||
        intent.mode == GenerationMode.tableComparison ||
        intent.mode == GenerationMode.codeFocused ||
        (intent.format == CardFormat.verbatimPairs) ||
        intent.allowed.isNotEmpty ||
        intent.forbidden.isNotEmpty;
    if (!wantsExtraction) return null;
    if (intent.mode == GenerationMode.codeFocused) {
      return const ExtractionPattern(
        layout: ExtractionSourceLayout.inline,
        verbatimOnly: true,
        pairingStrategy: PairingStrategy.sequential,
      );
    }
    switch (doc.detectedLayout) {
      case ExtractionSourceLayout.questionsFirstAnswersLast:
        return ExtractionPattern.questionsFirstAnswersLast;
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
      case ExtractionSourceLayout.glossaryList:
        return const ExtractionPattern(
          layout: ExtractionSourceLayout.glossaryList,
          verbatimOnly: true,
          pairingStrategy: PairingStrategy.glossaryTerms,
        );
      case ExtractionSourceLayout.comparisonTable:
        return const ExtractionPattern(
          layout: ExtractionSourceLayout.comparisonTable,
          verbatimOnly: true,
          pairingStrategy: PairingStrategy.tableRows,
        );
      case null:
        return null;
    }
  }

  SegmentedGenerationPlan _segmentedPlan(
    DocumentStructureReport doc, {
    required GenerationMode firstMode,
    required GenerationMode secondMode,
    required bool formulasFirst,
  }) {
    final List<SegmentGenerationAssignment> assignments =
        <SegmentGenerationAssignment>[];
    if (doc.segments.isEmpty) {
      return SegmentedGenerationPlan.single(1, firstMode);
    }
    for (final DocumentSegment segment in doc.segments) {
      final bool formulaSegment =
          formulasFirst &&
          (segment.text.contains('=') ||
              segment.text.contains('формул') ||
              segment.text.contains('\\frac'));
      assignments.add(
        SegmentGenerationAssignment(
          segmentIndex: segment.index,
          mode: formulaSegment ? firstMode : secondMode,
        ),
      );
    }
    return SegmentedGenerationPlan(assignments);
  }

  /// Не про концепты ли хвост после числа («покрой все 3 раздела» — область,
  /// а не названное число концептов).
  bool _conceptCountTailIsScope(String tail) {
    return RegExp(
      r'^\s*(?:раздел|глав|част|работ|страниц|карточ|deck|section|chapter|page)',
      caseSensitive: false,
    ).hasMatch(tail);
  }

  int _ordinalNumber(String stem) {
    const Map<String, int> ordinals = <String, int>{
      'перв': 1,
      'втор': 2,
      'трет': 3,
      'четверт': 4,
      'пят': 5,
      'шест': 6,
      'седьм': 7,
      'восьм': 8,
      'девят': 9,
      'десят': 10,
    };
    return ordinals[stem] ?? 0;
  }

  String _normalize(String value) => value
      .replaceAll('ё', 'е')
      .replaceAll('Ё', 'Е')
      .toLowerCase()
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();

  bool _matches(String text, List<String> patterns) {
    for (final String pattern in patterns) {
      if (RegExp(
        pattern,
        caseSensitive: false,
        multiLine: true,
      ).hasMatch(text)) {
        return true;
      }
    }
    return false;
  }
}

/// Мутируемое состояние разбора (наружу не выходит).
final class _ParsedIntent {
  String raw = '';
  final Set<ContentTypeConstraint> allowed = <ContentTypeConstraint>{};
  final Set<ContentTypeConstraint> forbidden = <ContentTypeConstraint>{};
  CardFormat? format;
  final Set<int> includeSegments = <int>{};
  final Set<int> excludeSegments = <int>{};
  final List<String> headingQueries = <String>[];
  int? exactCardCount;
  int? statedConceptCount;
  CountBound? countBound;
  LanguagePolicy language = LanguagePolicy.keepOriginal;
  PedagogicalStyle style = PedagogicalStyle.neutral;
  bool allowMetaQuestions = false;
  bool suppressTrivial = false;
  GenerationMode mode = GenerationMode.standardQA;
  ExtractionPattern? extractionPattern;
  SegmentedGenerationPlan? segmentedPlan;
  double confidence = 0.55;
  final List<String> rawDirectives = <String>[];
  final List<String> audit = <String>[];

  UserHardConstraints toConstraints() => UserHardConstraints(
    allowedContentTypes: Set<ContentTypeConstraint>.unmodifiable(allowed),
    forbiddenContentTypes: Set<ContentTypeConstraint>.unmodifiable(forbidden),
    forcedCardFormat: format,
    scope: DocumentScope(
      includeSegments: Set<int>.unmodifiable(includeSegments),
      excludeSegments: Set<int>.unmodifiable(excludeSegments),
      headingQueries: List<String>.unmodifiable(headingQueries),
    ),
    exactCardCount: exactCardCount,
    statedConceptCount: statedConceptCount,
    countBound: countBound,
    languagePolicy: language,
    pedagogicalStyle: style,
    allowMetaQuestions: allowMetaQuestions,
    suppressTrivialConcepts: suppressTrivial,
    extractionPattern: extractionPattern,
    rawDirectives: List<String>.unmodifiable(rawDirectives),
  );
}
