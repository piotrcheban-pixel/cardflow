/// Тесты UICE: IntentRouter + AmbiguityConflictValidator (сценарии 1–17).
library;

import 'package:flutter_test/flutter_test.dart';

import 'package:tezo/core/document/document_structure_analyzer.dart';
import 'package:tezo/core/intent/ambiguity_conflict_validator.dart';
import 'package:tezo/core/intent/extraction_pattern.dart';
import 'package:tezo/core/intent/filter_mask.dart';
import 'package:tezo/core/intent/generation_mode.dart';
import 'package:tezo/core/intent/intent_parse_result.dart';
import 'package:tezo/core/intent/intent_router.dart';
import 'package:tezo/core/intent/user_hard_constraints.dart';

const String _threeChapters = '''
# Глава 1
Первый раздел: общие сведения о предмете и его истории.

# Глава 2
Второй раздел: основные формулы и расчёты, например F = m * a.

# Глава 3
Третий раздел: определения и классификации, фотосинтез — это процесс.
''';

const String _qaDocument = '''
# Вопросы
1. Что такое фотосинтез?
2. Сколько стадий у фотосинтеза?
3. Запиши закон сохранения энергии.

Ответы:
1. Фотосинтез — процесс преобразования энергии света в химическую энергию.
2. У фотосинтеза две стадии: световая и темновая.
3. E = mc^2.
''';

const String _tableDocument = '''
# Сравнение событий
| Событие | Дата | Значение |
|---|---|---|
| Битва при Гастингсе | 1066 | Нормандское завоевание |
| Открытие Америки | 1492 | Колумб |
| Полёт Гагарина | 1961 | Первый человек в космосе |
''';

const String _codeDocument = '''
# Код
```dart
int add(int a, int b) {
  return a + b;
}
```
''';

final DocumentStructureAnalyzer _analyzer = const DocumentStructureAnalyzer();
final IntentRouter _router = const IntentRouter();

DocumentStructureReport _doc(String text) => _analyzer.analyze(text);

IntentParseResult _route(String request) =>
    _router.route(request, _doc(_threeChapters));

ValidationResult _validate(UserHardConstraints constraints, String document) {
  return const AmbiguityConflictValidator().validate(
    constraints,
    _doc(document),
  );
}

void main() {
  group('IntentRouter · контент и режимы', () {
    test(
      '1. только формулы: allowed={formulas}, текстовые концепты вне Gold',
      () {
        final IntentParseResult result = _route(
          'Только формулы, никаких текстовых вопросов',
        );
        expect(result.mode, GenerationMode.standardQA);
        expect(result.constraints.allowedContentTypes, <ContentTypeConstraint>{
          ContentTypeConstraint.formulas,
        });
        expect(
          result.filterMask.excludedFromGoldPlan,
          contains(ConceptType.definition),
        );
        expect(
          result.filterMask.excludedFromGoldPlan,
          isNot(contains(ConceptType.formula)),
        );
      },
    );

    test('2. cloze: forcedCardFormat=cloze и режим clozeOnly', () {
      final IntentParseResult result = _route(
        'Сделай карточки в виде Cloze, а не вопрос-ответ',
      );
      expect(result.constraints.forcedCardFormat, CardFormat.cloze);
      expect(result.mode, GenerationMode.clozeOnly);
    });

    test(
      '4. защита лабораторной: allowMetaQuestions=true и стиль labDefense',
      () {
        final IntentParseResult result = _route(
          'Сделай вопросы для защиты лабораторной',
        );
        expect(result.constraints.allowMetaQuestions, isTrue);
        expect(result.constraints.pedagogicalStyle.name, 'labDefense');
        expect(result.mode, GenerationMode.examPrep);
        expect(
          result.filterMask.excludedFromGoldPlan,
          isNot(contains(ConceptType.metaQuestion)),
        );
      },
    );

    test('5. сопоставь даты и события: tableComparison по таблице', () {
      final IntentParseResult result = _router.route(
        'Сопоставь даты и события',
        _doc(_tableDocument),
      );
      expect(result.mode, GenerationMode.tableComparison);
      expect(
        result.extractionPattern?.pairingStrategy,
        PairingStrategy.tableRows,
      );
    });

    test(
      '6. только формулы без цифр + Q/A документ: directExtraction + маска',
      () {
        final IntentParseResult result = _router.route(
          'Только формулы, без цифр',
          _doc(_qaDocument),
        );
        expect(result.mode, GenerationMode.directExtractionMatching);
        expect(
          result.extractionPattern?.layout,
          ExtractionSourceLayout.questionsFirstAnswersLast,
        );
        expect(
          result.constraints.allowedContentTypes,
          contains(ContentTypeConstraint.formulas),
        );
        expect(
          result.constraints.forbiddenContentTypes,
          contains(ContentTypeConstraint.numbers),
        );
        expect(
          result.filterMask.excludedFromGoldPlan,
          contains(ConceptType.numeric),
        );
      },
    );

    test('7. eli5: стиль и режим eli5', () {
      final IntentParseResult result = _route('Объясни как 5-летнему');
      expect(result.constraints.pedagogicalStyle.name, 'eli5');
      expect(result.mode, GenerationMode.eli5);
    });

    test('8. только на английском без перевода: keepOriginal', () {
      final IntentParseResult result = _route(
        'Только на английском без перевода',
      );
      expect(result.constraints.languagePolicy, LanguagePolicy.keepOriginal);
      expect(
        result.constraints.rawDirectives,
        contains('language:keep_original'),
      );
    });

    test('12. таблица сравнений: режим tableComparison', () {
      final IntentParseResult result = _router.route(
        'Сделай таблицу сравнения',
        _doc(_tableDocument),
      );
      expect(result.mode, GenerationMode.tableComparison);
      expect(result.constraints.forcedCardFormat, CardFormat.table);
    });

    test('13. ровно 15 карточек', () {
      final IntentParseResult result = _route('Сделай ровно 15 карточек');
      expect(result.constraints.exactCardCount, 15);
    });

    test('14. «я уже всё знаю»: suppressTrivial + invertCoverage', () {
      final IntentParseResult result = _route(
        'Я уже всё знаю, нужны только сложные моменты',
      );
      expect(result.constraints.suppressTrivialConcepts, isTrue);
      expect(result.filterMask.invertCoverage, isTrue);
      expect(
        result.filterMask.excludedFromGoldPlan,
        contains(ConceptType.trivia),
      );
    });

    test('15. код дословно: codeFocused + verbatimOnly', () {
      final IntentParseResult result = _router.route(
        'Сделай карточки по синтаксису функции add дословно',
        _doc(_codeDocument),
      );
      expect(result.mode, GenerationMode.codeFocused);
      expect(result.extractionPattern?.verbatimOnly, isTrue);
      expect(result.isDirectExtraction, isTrue);
    });

    test('16. сегментный план: cloze по формулам, потом Q&A', () {
      final IntentParseResult result = _router.route(
        'Сначала Cloze по формулам, потом обычные Q&A по остальному',
        _doc(_threeChapters),
      );
      expect(result.segmentedPlan, isNotNull);
      expect(result.segmentedPlan!.assignments.length, greaterThanOrEqualTo(2));
      expect(result.segmentedPlan!.modeFor(2), GenerationMode.clozeOnly);
      expect(
        result.segmentedPlan!.assignments.map((a) => a.mode).toSet(),
        containsAll(<GenerationMode>[
          GenerationMode.clozeOnly,
          GenerationMode.standardQA,
        ]),
      );
    });
  });

  group('IntentRouter · область документа', () {
    test('3. игнорируй первые 2 раздела, только по третьему', () {
      final IntentParseResult result = _router.route(
        'Игнорируй первые 2 раздела, делай только по третьему',
        _doc(_threeChapters),
      );
      expect(result.constraints.scope.excludeSegments, <int>{1, 2});
      expect(result.constraints.scope.includeSegments, <int>{3});
    });

    test('10. глава 99: ссылка на несуществующий раздел', () {
      final IntentParseResult result = _router.route(
        'Сделай карточки по главе 99',
        _doc(_threeChapters),
      );
      expect(result.constraints.scope.headingQueries, isNotEmpty);
      final ValidationResult validation = _validate(
        result.constraints,
        _threeChapters,
      );
      expect(validation, isA<ValidationAmbiguous>());
      expect(
        (validation as ValidationAmbiguous).reasonCode,
        ValidationReasonCode.outOfScopeRange,
      );
    });

    test('существующая глава 3 проходит валидацию', () {
      final IntentParseResult result = _router.route(
        'Сделай карточки по главе 3',
        _doc(_threeChapters),
      );
      expect(
        _validate(result.constraints, _threeChapters),
        isA<ValidationOk>(),
      );
    });
  });

  group('AmbiguityConflictValidator · остановки', () {
    test('9. «карточки без слов» → CONTRADICTORY_FORMAT', () {
      final IntentParseResult result = _route('Карточки без слов');
      expect(result.constraints.wordlessRequested, isTrue);
      final ValidationResult validation = _validate(
        result.constraints,
        _threeChapters,
      );
      expect(validation, isA<ValidationAmbiguous>());
      expect(
        (validation as ValidationAmbiguous).reasonCode,
        ValidationReasonCode.contradictoryFormat,
      );
    });

    test('11. «переведи документ» → OUT_OF_DOMAIN_INTENT', () {
      final IntentParseResult result = _route('Переведи документ');
      expect(result.isGenerationRequest, isFalse);
      final ValidationResult validation = _validate(
        result.constraints,
        _threeChapters,
      );
      expect(validation, isA<ValidationAmbiguous>());
      expect(
        (validation as ValidationAmbiguous).reasonCode,
        ValidationReasonCode.outOfDomainIntent,
      );
    });

    test('17. allowed ∩ forbidden ≠ ∅ → SELF_CONTRADICTORY_CONSTRAINTS', () {
      final IntentParseResult result = _route('Только формулы и без формул');
      expect(result.constraints.contradictoryContentTypes, isNotEmpty);
      final ValidationResult validation = _validate(
        result.constraints,
        _threeChapters,
      );
      expect(validation, isA<ValidationAmbiguous>());
      expect(
        (validation as ValidationAmbiguous).reasonCode,
        ValidationReasonCode.selfContradictoryConstraints,
      );
    });

    test(
      '0 карточек + полное покрытие → ZERO_COUNT_FULL_COVERAGE_CONFLICT',
      () {
        final IntentParseResult result = _route(
          'Сделай 0 карточек, полное покрытие всего документа',
        );
        expect(result.constraints.exactCardCount, 0);
        expect(result.constraints.fullCoverageRequested, isTrue);
        final ValidationResult validation = _validate(
          result.constraints,
          _threeChapters,
        );
        expect(validation, isA<ValidationAmbiguous>());
        expect(
          (validation as ValidationAmbiguous).reasonCode,
          ValidationReasonCode.zeroCountFullCoverageConflict,
        );
      },
    );
  });

  group('IntentRouter · LLM-фолбэк', () {
    test('неуверенный запрос уточняется мок-классификатором', () async {
      final _FakeClassifier classifier = _FakeClassifier(
        const IntentClassificationResponse(
          constraints: UserHardConstraints(exactCardCount: 7),
          mode: GenerationMode.interviewPrep,
          confidence: 0.9,
        ),
      );
      final IntentRouter router = IntentRouter(classifier: classifier);
      final IntentParseResult result = await router.routeWithLlm(
        'Сделай что-то полезное',
        _doc(_threeChapters),
      );
      expect(classifier.calls, 1);
      expect(result.constraints.exactCardCount, 7);
      expect(result.mode, GenerationMode.interviewPrep);
      expect(result.confidence, 0.9);
      expect(result.auditTrail.join(' '), contains('llm.classifier'));
    });

    test('уверенный запрос не тратит LLM-вызов', () async {
      final _FakeClassifier classifier = _FakeClassifier(
        const IntentClassificationResponse(confidence: 0.9),
      );
      final IntentRouter router = IntentRouter(classifier: classifier);
      await router.routeWithLlm(
        'Сделай ровно 5 карточек',
        _doc(_threeChapters),
      );
      expect(classifier.calls, 0);
    });
  });
}

final class _FakeClassifier implements IntentClassifierPort {
  _FakeClassifier(this.response);

  final IntentClassificationResponse response;
  int calls = 0;

  @override
  Future<IntentClassificationResponse> classify(
    IntentClassificationRequest request,
  ) async {
    calls++;
    return response;
  }
}
