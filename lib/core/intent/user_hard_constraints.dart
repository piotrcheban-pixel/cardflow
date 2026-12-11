/// Жёсткие пользовательские ограничения запроса (UICE, сессия 4).
///
/// Это единственный источник правды о том, что пользователь **явно** потребовал
/// или запретил. Иерархия промпта (`PromptRulePrecedenceBuilder`) ставит эти
/// ограничения выше дефолтных эвристик TEZO, а [FilterMask] переносит их в
/// Gold-план и Coverage-Repair.
library;

import 'package:tezo/core/intent/extraction_pattern.dart';
import 'package:tezo/core/intent/filter_mask.dart';
import 'package:tezo/core/intent/pedagogical_style.dart';

/// Ограничение на тип содержимого карточек.
enum ContentTypeConstraint {
  numbers,
  dates,
  formulas,
  codeSnippets,
  names,
  definitionsOnly,
  metaQuestions,
  trivia,
  examples;

  /// Стабильное имя для аудита.
  String get wireName => name;

  /// Соответствующий тип концепта (для [FilterMask]).
  ConceptType get conceptType {
    switch (this) {
      case ContentTypeConstraint.numbers:
        return ConceptType.numeric;
      case ContentTypeConstraint.dates:
        return ConceptType.date;
      case ContentTypeConstraint.formulas:
        return ConceptType.formula;
      case ContentTypeConstraint.codeSnippets:
        return ConceptType.code;
      case ContentTypeConstraint.names:
        return ConceptType.name;
      case ContentTypeConstraint.definitionsOnly:
        return ConceptType.definition;
      case ContentTypeConstraint.metaQuestions:
        return ConceptType.metaQuestion;
      case ContentTypeConstraint.trivia:
        return ConceptType.trivia;
      case ContentTypeConstraint.examples:
        return ConceptType.example;
    }
  }

  /// Разбор wire-имени; неизвестное — `null`.
  static ContentTypeConstraint? fromWire(Object? value) {
    if (value is! String) return null;
    for (final ContentTypeConstraint constraint
        in ContentTypeConstraint.values) {
      if (constraint.name == value) return constraint;
    }
    return null;
  }
}

/// Принудительный формат карточки.
enum CardFormat {
  /// Вопрос — ответ.
  questionAnswer,

  /// Пропуск в цитате материала.
  cloze,

  /// Строка/ячейка таблицы.
  table,

  /// Дословная пара из документа (без перефразирования).
  verbatimPairs;

  /// Стабильное имя для аудита.
  String get wireName => name;

  /// Разбор wire-имени; неизвестное — `null`.
  static CardFormat? fromWire(Object? value) {
    if (value is! String) return null;
    for (final CardFormat format in CardFormat.values) {
      if (format.name == value || format.name.toLowerCase() == value) {
        return format;
      }
    }
    // Русские маркеры, которые роутер может передать строкой.
    final String text = value.toLowerCase();
    if (text.contains('cloze') || text.contains('клоуз')) {
      return CardFormat.cloze;
    }
    if (text.contains('таблиц')) return CardFormat.table;
    if (text.contains('дослов')) return CardFormat.verbatimPairs;
    if (text.contains('вопрос') || text == 'qa') {
      return CardFormat.questionAnswer;
    }
    return null;
  }
}

/// Языковая политика карточки.
enum LanguagePolicy {
  /// Не переводить: язык карточки — язык материала/запроса.
  keepOriginal,

  /// Перевести материал на русский (единственный локаль приложения).
  translateToRussian,

  /// Двуязычная карточка (вопрос на одном языке, ответ на другом).
  bilingual;

  /// Стабильное имя для аудита.
  String get wireName => name;

  /// Разбор wire-имени; неизвестное — [keepOriginal].
  static LanguagePolicy fromWire(Object? value) {
    if (value is! String) return LanguagePolicy.keepOriginal;
    for (final LanguagePolicy policy in LanguagePolicy.values) {
      if (policy.name == value) return policy;
    }
    return LanguagePolicy.keepOriginal;
  }
}

/// Диапазон допустимого числа карточек.
final class CountBound {
  /// Создаёт диапазон.
  const CountBound({required this.min, required this.max})
    : assert(min >= 0, 'Минимум не может быть отрицательным'),
      assert(max >= min, 'Максимум не меньше минимума');

  /// Минимум карточек.
  final int min;

  /// Максимум карточек.
  final int max;

  /// JSON для аудита.
  Map<String, Object?> toJson() => <String, Object?>{'min': min, 'max': max};

  /// Копия с заменой полей.
  CountBound copyWith({int? min, int? max}) =>
      CountBound(min: min ?? this.min, max: max ?? this.max);

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is CountBound && other.min == min && other.max == max;

  @override
  int get hashCode => Object.hash(min, max);

  @override
  String toString() => 'CountBound($min..$max)';
}

/// Область документа, к которой относится запрос.
///
/// Сегменты нумеруются с 1 в порядке [DocumentStructureReport.segments].
final class DocumentScope {
  /// Создаёт область.
  const DocumentScope({
    this.includeSegments = const <int>{},
    this.excludeSegments = const <int>{},
    this.headingQueries = const <String>[],
  });

  /// Только эти сегменты (пусто — все, кроме [excludeSegments]).
  final Set<int> includeSegments;

  /// Сегменты, полностью исключённые из Gold-плана и генерации.
  final Set<int> excludeSegments;

  /// Текстовые ссылки на раздел («глава 3», «работа №5»), которые обязан
  /// подтвердить анализатор документа; иначе OUT_OF_SCOPE_RANGE.
  final List<String> headingQueries;

  /// Пуста ли область (весь документ).
  bool get isEmpty =>
      includeSegments.isEmpty &&
      excludeSegments.isEmpty &&
      headingQueries.isEmpty;

  /// Разрешён ли сегмент `segmentIndex` (нумерация с 1).
  bool allowsSegment(int segmentIndex) {
    if (excludeSegments.contains(segmentIndex)) return false;
    if (includeSegments.isNotEmpty && !includeSegments.contains(segmentIndex)) {
      return false;
    }
    return true;
  }

  /// Копия с заменой полей.
  DocumentScope copyWith({
    Set<int>? includeSegments,
    Set<int>? excludeSegments,
    List<String>? headingQueries,
  }) {
    return DocumentScope(
      includeSegments: includeSegments ?? this.includeSegments,
      excludeSegments: excludeSegments ?? this.excludeSegments,
      headingQueries: headingQueries ?? this.headingQueries,
    );
  }

  /// JSON для аудита.
  Map<String, Object?> toJson() => <String, Object?>{
    'include_segments': includeSegments.toList()..sort(),
    'exclude_segments': excludeSegments.toList()..sort(),
    'heading_queries': headingQueries,
  };

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is DocumentScope &&
          other.includeSegments.length == includeSegments.length &&
          other.includeSegments.containsAll(includeSegments) &&
          other.excludeSegments.length == excludeSegments.length &&
          other.excludeSegments.containsAll(excludeSegments) &&
          other.headingQueries.length == headingQueries.length &&
          other.headingQueries.join('\u0000') == headingQueries.join('\u0000');

  @override
  int get hashCode => Object.hash(
    Object.hashAllUnordered(includeSegments),
    Object.hashAllUnordered(excludeSegments),
    Object.hashAll(headingQueries),
  );

  @override
  String toString() =>
      'DocumentScope(include: $includeSegments, exclude: $excludeSegments, '
      'headings: $headingQueries)';
}

/// Жёсткие ограничения запроса, разобранные UICE.
final class UserHardConstraints {
  /// Создаёт ограничения; пустые множества означают «явного фильтра нет».
  const UserHardConstraints({
    this.allowedContentTypes = const <ContentTypeConstraint>{},
    this.forbiddenContentTypes = const <ContentTypeConstraint>{},
    this.forcedCardFormat,
    this.scope = const DocumentScope(),
    this.exactCardCount,
    this.statedConceptCount,
    this.countBound,
    this.languagePolicy = LanguagePolicy.keepOriginal,
    this.pedagogicalStyle = PedagogicalStyle.neutral,
    this.allowMetaQuestions = false,
    this.suppressTrivialConcepts = false,
    this.extractionPattern,
    this.rawDirectives = const <String>[],
  });

  /// Ограничений нет.
  static const UserHardConstraints none = UserHardConstraints();

  /// Типы, которые пользователь разрешил (пусто — без ограничения).
  final Set<ContentTypeConstraint> allowedContentTypes;

  /// Типы, которые пользователь запретил.
  final Set<ContentTypeConstraint> forbiddenContentTypes;

  /// Принудительный формат карточки.
  final CardFormat? forcedCardFormat;

  /// Область документа.
  final DocumentScope scope;

  /// Ровно столько карточек; `null` — не требовать точное число.
  final int? exactCardCount;

  /// Сколько концептов пользователь назвал сам («покрой все M концептов»);
  /// `null` — число концептов не названо (конфликт «ровно N» недоказуем).
  final int? statedConceptCount;

  /// Диапазон числа карточек; `null` — диапазон не задан.
  final CountBound? countBound;

  /// Языковая политика.
  final LanguagePolicy languagePolicy;

  /// Педагогический стиль.
  final PedagogicalStyle pedagogicalStyle;

  /// Разрешать ли служебные мета-вопросы (о документе/работе/оформлении).
  ///
  /// Дефолт TEZO — запрещены (ADR-061); «вопросы для защиты лабораторной»
  /// включает их явно.
  final bool allowMetaQuestions;

  /// Только сложные моменты: тривиальные концепты исключаются из Gold-плана и
  /// не добираются.
  final bool suppressTrivialConcepts;

  /// Явный паттерн извлечения (для directExtraction/verbatim).
  final ExtractionPattern? extractionPattern;

  /// Сырые машинные маркеры роутера (`format:wordless`, `intent:translate`,
  /// `coverage:full`, …) — для валидатора и аудита.
  final List<String> rawDirectives;

  /// Есть ли явный фильтр содержимого.
  bool get hasContentFilter =>
      allowedContentTypes.isNotEmpty || forbiddenContentTypes.isNotEmpty;

  /// Запрошен ли формат «карточки без слов» (противоречие по определению).
  bool get wordlessRequested => rawDirectives.contains('format:wordless');

  /// Вне домена генерации (перевод/конспект/суммаризация).
  bool get isOutOfDomain =>
      rawDirectives.any((String directive) => directive.startsWith('intent:'));

  /// Вид вне-доменного запроса (`translate`, `summary`, …).
  String? get outOfDomainKind {
    for (final String directive in rawDirectives) {
      if (directive.startsWith('intent:')) {
        return directive.substring('intent:'.length);
      }
    }
    return null;
  }

  /// Требуется ли полное покрытие документа (для конфликта «0 карточек»).
  bool get fullCoverageRequested =>
      rawDirectives.contains('coverage:full') ||
      rawDirectives.contains('coverage:all');

  /// Пересечение allowed и forbidden (self-contradictory constraints).
  Set<ContentTypeConstraint> get contradictoryContentTypes =>
      allowedContentTypes.intersection(forbiddenContentTypes);

  /// Переводит ограничения в маску Gold-плана.
  ///
  /// - `forbiddenContentTypes` исключаются из Gold-плана;
  /// - непустой `allowedContentTypes` исключает все типы, которых в нём нет;
  /// - мета-вопросы исключены, пока [allowMetaQuestions] не включён явно;
  /// - [suppressTrivialConcepts] исключает trivia и включает инвертированный
  ///   приоритет ремонта (только широкие/сложные концепты).
  FilterMask toFilterMask() {
    final Set<ConceptType> excluded = <ConceptType>{
      for (final ContentTypeConstraint constraint in forbiddenContentTypes)
        constraint.conceptType,
    };
    if (allowedContentTypes.isNotEmpty) {
      final Set<ConceptType> allowed = <ConceptType>{
        for (final ContentTypeConstraint constraint in allowedContentTypes)
          constraint.conceptType,
      };
      for (final ConceptType type in ConceptType.values) {
        if (!allowed.contains(type)) excluded.add(type);
      }
    }
    // Мета-вопросы — дефолтный запрет TEZO, пока пользователь не разрешил.
    if (!allowMetaQuestions) excluded.add(ConceptType.metaQuestion);
    if (suppressTrivialConcepts) excluded.add(ConceptType.trivia);
    return FilterMask(
      excludedFromGoldPlan: excluded,
      invertCoverage: suppressTrivialConcepts,
    );
  }

  /// Копия с заменой полей.
  UserHardConstraints copyWith({
    Set<ContentTypeConstraint>? allowedContentTypes,
    Set<ContentTypeConstraint>? forbiddenContentTypes,
    CardFormat? forcedCardFormat,
    DocumentScope? scope,
    int? exactCardCount,
    int? statedConceptCount,
    CountBound? countBound,
    LanguagePolicy? languagePolicy,
    PedagogicalStyle? pedagogicalStyle,
    bool? allowMetaQuestions,
    bool? suppressTrivialConcepts,
    ExtractionPattern? extractionPattern,
    List<String>? rawDirectives,
    bool clearExactCardCount = false,
    bool clearStatedConceptCount = false,
    bool clearCountBound = false,
    bool clearForcedCardFormat = false,
  }) {
    return UserHardConstraints(
      allowedContentTypes: allowedContentTypes ?? this.allowedContentTypes,
      forbiddenContentTypes:
          forbiddenContentTypes ?? this.forbiddenContentTypes,
      forcedCardFormat: clearForcedCardFormat
          ? null
          : forcedCardFormat ?? this.forcedCardFormat,
      scope: scope ?? this.scope,
      exactCardCount: clearExactCardCount
          ? null
          : exactCardCount ?? this.exactCardCount,
      statedConceptCount: clearStatedConceptCount
          ? null
          : statedConceptCount ?? this.statedConceptCount,
      countBound: clearCountBound ? null : countBound ?? this.countBound,
      languagePolicy: languagePolicy ?? this.languagePolicy,
      pedagogicalStyle: pedagogicalStyle ?? this.pedagogicalStyle,
      allowMetaQuestions: allowMetaQuestions ?? this.allowMetaQuestions,
      suppressTrivialConcepts:
          suppressTrivialConcepts ?? this.suppressTrivialConcepts,
      extractionPattern: extractionPattern ?? this.extractionPattern,
      rawDirectives: rawDirectives ?? this.rawDirectives,
    );
  }

  /// Объединяет ограничения (правое перекрывает скалярные поля, множества
  /// складываются). Нужно для сегментных планов и LLM-уточнений.
  UserHardConstraints merge(UserHardConstraints other) {
    return UserHardConstraints(
      allowedContentTypes: <ContentTypeConstraint>{
        ...allowedContentTypes,
        ...other.allowedContentTypes,
      },
      forbiddenContentTypes: <ContentTypeConstraint>{
        ...forbiddenContentTypes,
        ...other.forbiddenContentTypes,
      },
      forcedCardFormat: other.forcedCardFormat ?? forcedCardFormat,
      scope: DocumentScope(
        includeSegments: <int>{
          ...scope.includeSegments,
          ...other.scope.includeSegments,
        },
        excludeSegments: <int>{
          ...scope.excludeSegments,
          ...other.scope.excludeSegments,
        },
        headingQueries: <String>[
          ...scope.headingQueries,
          ...other.scope.headingQueries,
        ],
      ),
      exactCardCount: other.exactCardCount ?? exactCardCount,
      statedConceptCount: other.statedConceptCount ?? statedConceptCount,
      countBound: other.countBound ?? countBound,
      languagePolicy: other.languagePolicy,
      pedagogicalStyle: other.pedagogicalStyle,
      allowMetaQuestions: allowMetaQuestions || other.allowMetaQuestions,
      suppressTrivialConcepts:
          suppressTrivialConcepts || other.suppressTrivialConcepts,
      extractionPattern: other.extractionPattern ?? extractionPattern,
      rawDirectives: <String>{
        ...rawDirectives,
        ...other.rawDirectives,
      }.toList(),
    );
  }

  /// JSON для аудита.
  Map<String, Object?> toJson() => <String, Object?>{
    'allowed_content_types': <String>[
      for (final ContentTypeConstraint constraint in allowedContentTypes)
        constraint.name,
    ],
    'forbidden_content_types': <String>[
      for (final ContentTypeConstraint constraint in forbiddenContentTypes)
        constraint.name,
    ],
    'forced_card_format': forcedCardFormat?.name,
    'scope': scope.toJson(),
    'exact_card_count': exactCardCount,
    'stated_concept_count': statedConceptCount,
    'count_bound': countBound?.toJson(),
    'language_policy': languagePolicy.name,
    'pedagogical_style': pedagogicalStyle.name,
    'allow_meta_questions': allowMetaQuestions,
    'suppress_trivial_concepts': suppressTrivialConcepts,
    'extraction_pattern': extractionPattern?.toJson(),
    'raw_directives': rawDirectives,
  };

  @override
  String toString() =>
      'UserHardConstraints(allowed: $allowedContentTypes, '
      'forbidden: $forbiddenContentTypes, format: ${forcedCardFormat?.name}, '
      'scope: $scope, exact: $exactCardCount, '
      'stated_concepts: $statedConceptCount, '
      'style: ${pedagogicalStyle.name})';
}
