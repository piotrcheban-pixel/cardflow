/// Данные листа «Что я понял» (UI Ц5, S5-P4.1).
///
/// Разбор запроса — **детерминированный и офлайновый**: те же чистые правила
/// UICE, что и в продовом preflight (`IntentRouter` без LLM-классификатора,
/// `DocumentStructureAnalyzer`, `AmbiguityConflictValidator`,
/// `PairingPipeline`). Ни одного сетевого/LLM-вызова и ни одной траты: лист
/// открывается по тапу пользователя до денежной кнопки «Сгенерировать».
///
/// Подписи ограничений — только строки ARB ([AppLocalizations]): в виджетах
/// листа нет ни одного литерала пользовательского текста. Машинные имена
/// (`CardFormat.name`, `GenerationMode.name`, …) в UI не попадают.
library;

import 'package:tezo/core/document/document_structure_analyzer.dart';
import 'package:tezo/core/document/pairing_pipeline.dart';
import 'package:tezo/core/intent/ambiguity_conflict_validator.dart';
import 'package:tezo/core/intent/extraction_pattern.dart';
import 'package:tezo/core/intent/generation_mode.dart';
import 'package:tezo/core/intent/intent_parse_result.dart';
import 'package:tezo/core/intent/intent_router.dart';
import 'package:tezo/core/intent/pedagogical_style.dart';
import 'package:tezo/core/intent/user_hard_constraints.dart';
import 'package:tezo/l10n/app_localizations.dart';

/// Всё, что лист «Что я понял» показывает до запуска генерации.
///
/// Поля — ровно результат чистого разбора: явные ограничения запроса
/// ([constraints]), выбранный режим ([mode]), вердикт валидатора
/// ([validation]) и готовые пары «вопрос → ответ» ([pairs]) для дословного
/// извлечения. Ничего не вычисляется в геттерах — данные неизменяемы.
final class IntentPreview {
  /// Создаёт снимок разбора запроса.
  const IntentPreview({
    required this.constraints,
    required this.mode,
    required this.validation,
    this.pairs = const <QaBlockPair>[],
    this.notApplicable = false,
    this.requestedCards,
  });

  /// Жёсткие ограничения, которые пользователь потребовал явно.
  final UserHardConstraints constraints;

  /// Число карточек из поля «количество» формы генерации; `null` — не задано.
  ///
  /// Живёт **отдельно** от [constraints.exactCardCount]: ограничения — это
  /// разбор текста запроса, и валидатор считает именно по ним (production-
  /// preflight тоже валидирует только текст). Сливать числа нельзя — иначе
  /// лист блокировал бы запуск по числу из формы, которого валидатор не видит
  /// (S5-P4.1c, drift с production). Чип листа берёт значение отсюда.
  final int? requestedCards;

  /// Режим построения карточек.
  final GenerationMode mode;

  /// Вердикт валидатора: продолжить генерацию или остановиться до запуска.
  final ValidationResult validation;

  /// Дословные пары (только для [GenerationMode.directExtractionMatching]).
  final List<QaBlockPair> pairs;

  /// Текста документа нет — проверка области к нему неприменима.
  ///
  /// Preflight (S5-P4.1b, D-043) в этом случае делает bypass: лист не
  /// показывает баннер остановки и объясняет причину отдельной строкой, а
  /// кнопка «Сгенерировать» остаётся активной. По умолчанию `false` — иначе
  /// каждый существующий [IntentPreview] пришлось бы править ради одного
  /// сценария.
  final bool notApplicable;
}

/// Строит [IntentPreview] из пожеланий и сырого текста документов.
///
/// Порядок — как у UICE: структура документа → разбор намерения → проверка
/// противоречий → пары (только для дословного извлечения). Функция чистая:
/// одинаковый вход даёт одинаковый выход, сеть не используется.
///
/// [requestedCards] — число из поля «количество» формы генерации (S5-P4.1c):
/// хранится отдельным полем [IntentPreview.requestedCards] и даёт чип листа.
/// Оно **не** сливается в `constraints.exactCardCount` и не передаётся
/// валидатору: production-preflight считает конфликт по тексту запроса, а не
/// по числу из формы, — лист обязан видеть то же самое.
///
/// Пустой [documentText] (или текст из одних пробелов) — [IntentPreview.notApplicable]:
/// проверка области к отсутствующему документу не применяется (preflight-parity,
/// D-043), поэтому вердикт — [ValidationOk], а пары не строятся.
IntentPreview buildIntentPreview({
  required String requestText,
  required String documentText,
  int? requestedCards,
}) {
  final bool notApplicable = documentText.trim().isEmpty;
  final DocumentStructureReport report = const DocumentStructureAnalyzer()
      .analyze(documentText);
  final IntentParseResult parsed = const IntentRouter().route(
    requestText,
    report,
  );
  // Ограничения — ровно разбор текста запроса: requestedCards из формы в них
  // не подменяет число (drift с production, S5-P4.1c).
  final UserHardConstraints constraints = parsed.constraints;
  // Текста нет — проверять нечего: главы/раздела не существует не потому, что
  // запрос неверный, а потому что документа нет (иначе ложный outOfScopeRange
  // блокирует кнопку на prompt-only запросе).
  final ValidationResult validation = notApplicable
      ? const ValidationOk()
      : const AmbiguityConflictValidator().validate(constraints, report);
  return IntentPreview(
    constraints: constraints,
    mode: parsed.mode,
    validation: validation,
    pairs: notApplicable
        ? const <QaBlockPair>[]
        : _extractionPairs(parsed, report),
    notApplicable: notApplicable,
    requestedCards: requestedCards,
  );
}

/// Пары «вопрос → ответ» для дословного извлечения; иначе — пусто.
///
/// Пары строит детерминированный `PairingPipeline` (не LLM): ответ обязан
/// быть дословной подстрокой материала, а неуверенные пары помечаются
/// `needsHumanReview` и показываются в листе отдельным бейджем.
List<QaBlockPair> _extractionPairs(
  IntentParseResult parsed,
  DocumentStructureReport report,
) {
  if (parsed.mode != GenerationMode.directExtractionMatching) {
    return const <QaBlockPair>[];
  }
  final ExtractionPattern? pattern = parsed.extractionPattern;
  if (pattern == null) return const <QaBlockPair>[];
  return const PairingPipeline().buildPairs(report, pattern);
}

/// Короткая строка-сводка ограничений для строки-входа и подзаголовка листа.
///
/// Собирается из тех же подписей, что и чипы листа: «7 карточек · пропуск
/// (cloze) · раздел(ы): 2 · подготовка к экзамену». Число — то же, что у чипа:
/// заказ из поля «количество» ([IntentPreview.requestedCards]), иначе число из
/// текста запроса. Строка никогда не пустая: область и режим есть всегда.
String constraintSummary(IntentPreview preview, AppLocalizations l10n) {
  final UserHardConstraints constraints = preview.constraints;
  final int? cardCount = preview.requestedCards ?? constraints.exactCardCount;
  final List<String> parts = <String>[
    if (cardCount != null) l10n.generationIntentChipCount(cardCount),
    if (constraints.forcedCardFormat != null)
      intentCardFormatLabel(l10n, constraints.forcedCardFormat!),
    intentScopeSummary(l10n, constraints.scope),
    intentModeLabel(l10n, preview.mode),
  ];
  return parts.join(' · ');
}

/// Подпись формата карточки (ARB, без машинного имени).
String intentCardFormatLabel(AppLocalizations l10n, CardFormat format) {
  return switch (format) {
    CardFormat.questionAnswer => l10n.generationIntentFormatQuestionAnswer,
    CardFormat.cloze => l10n.generationIntentFormatCloze,
    CardFormat.table => l10n.generationIntentFormatTable,
    CardFormat.verbatimPairs => l10n.generationIntentFormatVerbatim,
  };
}

/// Подпись педагогического стиля; `null` — явного стиля нет (чипа тоже нет).
String? intentStyleLabel(AppLocalizations l10n, PedagogicalStyle style) {
  return switch (style) {
    PedagogicalStyle.neutral || PedagogicalStyle.childSafe => null,
    PedagogicalStyle.eli5 => l10n.generationIntentStyleEli5,
    PedagogicalStyle.examConceptual => l10n.generationIntentStyleExam,
    PedagogicalStyle.interviewPractical => l10n.generationIntentStyleInterview,
    PedagogicalStyle.labDefense => l10n.generationIntentStyleLabDefense,
  };
}

/// Подпись типа содержимого (ARB, без машинного имени).
String intentContentTypeLabel(
  AppLocalizations l10n,
  ContentTypeConstraint type,
) {
  return switch (type) {
    ContentTypeConstraint.numbers => l10n.generationIntentTypeNumbers,
    ContentTypeConstraint.dates => l10n.generationIntentTypeDates,
    ContentTypeConstraint.formulas => l10n.generationIntentTypeFormulas,
    ContentTypeConstraint.codeSnippets => l10n.generationIntentTypeCodeSnippets,
    ContentTypeConstraint.names => l10n.generationIntentTypeNames,
    ContentTypeConstraint.definitionsOnly =>
      l10n.generationIntentTypeDefinitionsOnly,
    ContentTypeConstraint.metaQuestions =>
      l10n.generationIntentTypeMetaQuestions,
    ContentTypeConstraint.trivia => l10n.generationIntentTypeTrivia,
    ContentTypeConstraint.examples => l10n.generationIntentTypeExamples,
  };
}

/// Сводка типов содержимого: «только: формулы» / «без: числа».
///
/// `null` — явных ограничений по типам нет (чип не показывается).
String? intentContentLabel(
  AppLocalizations l10n,
  UserHardConstraints constraints,
) {
  final String only = _contentTypesText(l10n, constraints.allowedContentTypes);
  final String without = _contentTypesText(
    l10n,
    constraints.forbiddenContentTypes,
  );
  final List<String> parts = <String>[
    if (only.isNotEmpty) l10n.generationIntentContentOnly(only),
    if (without.isNotEmpty) l10n.generationIntentContentForbidden(without),
  ];
  return parts.isEmpty ? null : parts.join(' · ');
}

String _contentTypesText(
  AppLocalizations l10n,
  Set<ContentTypeConstraint> types,
) {
  if (types.isEmpty) return '';
  final List<ContentTypeConstraint> sorted = types.toList()
    ..sort(
      (ContentTypeConstraint a, ContentTypeConstraint b) =>
          a.index.compareTo(b.index),
    );
  return <String>[
    for (final ContentTypeConstraint type in sorted)
      intentContentTypeLabel(l10n, type),
  ].join(', ');
}

/// Значение области документа: «весь документ» или затронутые разделы.
String intentScopeSummary(AppLocalizations l10n, DocumentScope scope) {
  if (scope.isEmpty) return l10n.generationIntentScopeAll;
  final List<String> parts = <String>[
    if (scope.includeSegments.isNotEmpty)
      l10n.generationIntentScopeIncluded(_numbersText(scope.includeSegments)),
    if (scope.excludeSegments.isNotEmpty)
      l10n.generationIntentScopeExcluded(_numbersText(scope.excludeSegments)),
    // Ссылки на разделы по названию («глава 3») — доменный текст запроса:
    // показываем как есть, чтобы не терять ограничение (решение D1).
    for (final String heading in scope.headingQueries) heading,
  ];
  return parts.join(' · ');
}

String _numbersText(Set<int> numbers) {
  final List<int> sorted = numbers.toList()..sort();
  return sorted.join(', ');
}

/// Подпись режима построения карточек (ARB, без машинного имени).
String intentModeLabel(AppLocalizations l10n, GenerationMode mode) {
  return switch (mode) {
    GenerationMode.standardQA => l10n.generationIntentModeStandardQa,
    GenerationMode.clozeOnly => l10n.generationIntentModeClozeOnly,
    GenerationMode.directExtractionMatching =>
      l10n.generationIntentModeDirectExtraction,
    GenerationMode.tableComparison => l10n.generationIntentModeTableComparison,
    GenerationMode.codeFocused => l10n.generationIntentModeCodeFocused,
    GenerationMode.situationalCase => l10n.generationIntentModeSituationalCase,
    GenerationMode.examPrep => l10n.generationIntentModeExamPrep,
    GenerationMode.interviewPrep => l10n.generationIntentModeInterviewPrep,
    GenerationMode.eli5 => l10n.generationIntentModeEli5,
  };
}
