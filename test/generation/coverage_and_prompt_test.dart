/// Тесты CoverageRepairController и PromptRulePrecedenceBuilder.
library;

import 'package:flutter_test/flutter_test.dart';

import 'package:tezo/core/generation/coverage_repair_controller.dart';
import 'package:tezo/core/generation/prompt_rule_precedence_builder.dart';
import 'package:tezo/core/intent/extraction_pattern.dart';
import 'package:tezo/core/intent/filter_mask.dart';
import 'package:tezo/core/intent/generation_mode.dart';
import 'package:tezo/core/intent/pedagogical_style.dart';
import 'package:tezo/core/intent/user_hard_constraints.dart';

import 'uice_fakes.dart';

/// Индекс строки-заголовка секции; `-1` — секции нет.
///
/// Нельзя искать подстроку: в шапке промпта перечислены имена всех секций,
/// поэтому `indexOf('[PEDAGOGICAL STYLE]')` находил бы шапку, а не секцию.
int _sectionIndex(String prompt, String title) =>
    prompt.split('\n').indexWhere((String line) => line.trim() == title);

/// Индекс первой строки, содержащей [marker]; `-1` — нет.
int _lineIndexOf(String prompt, String marker) =>
    prompt.split('\n').indexWhere((String line) => line.contains(marker));

List<ConceptRef> _gold() => const <ConceptRef>[
  ConceptRef(
    id: 'g-def',
    text: 'Фотосинтез — это процесс',
    type: ConceptType.definition,
    anchor: 'Фотосинтез — это процесс',
  ),
  ConceptRef(
    id: 'g-num',
    text: 'Две стадии',
    type: ConceptType.numeric,
    anchor: 'Две стадии',
  ),
  ConceptRef(
    id: 'g-formula',
    text: 'E = mc^2',
    type: ConceptType.formula,
    anchor: 'E = mc^2',
  ),
];

void main() {
  group('CoverageRepairController', () {
    test(
      'маска применяется ДО diff: запрещённые типы не попадают в дефицит',
      () {
        const CoverageRepairController controller = CoverageRepairController();
        final CoverageRepairPlan plan = controller.computeDeficit(
          goldPlan: _gold(),
          coveredConceptIds: const <String>{},
          mask: noNumbersMask,
        );
        expect(plan.originalGoldCount, 3);
        expect(plan.filteredGoldCount, 2);
        expect(plan.skippedByMask, 1);
        expect(
          plan.deficits.map((d) => d.concept.type),
          isNot(contains(ConceptType.numeric)),
        );
        expect(plan.deficits.length, 2);
      },
    );

    test('покрытие запрещённого концепта не отменяет маску', () {
      const CoverageRepairController controller = CoverageRepairController();
      final CoverageRepairPlan plan = controller.computeDeficit(
        goldPlan: _gold(),
        coveredConceptIds: const <String>{'g-num'},
        mask: noNumbersMask,
      );
      expect(plan.filteredGoldCount, 2);
      expect(plan.deficits.map((d) => d.concept.id), <String>[
        'g-def',
        'g-formula',
      ]);
    });

    test('excludedFromRepair оставляет концепт в Gold, но не ремонтирует', () {
      const CoverageRepairController controller = CoverageRepairController();
      final CoverageRepairPlan plan = controller.computeDeficit(
        goldPlan: _gold(),
        coveredConceptIds: const <String>{},
        mask: const FilterMask(
          excludedFromRepair: <ConceptType>{ConceptType.formula},
        ),
      );
      expect(plan.filteredGoldCount, 3);
      expect(plan.deficits.length, 3);
      expect(
        plan.targets.map((d) => d.concept.type),
        isNot(contains(ConceptType.formula)),
      );
    });

    test('invertCoverage добирает только широкие концепты', () {
      const CoverageRepairController controller = CoverageRepairController();
      final CoverageRepairPlan plan = controller.computeDeficit(
        goldPlan: _gold(),
        coveredConceptIds: const <String>{},
        mask: const FilterMask(invertCoverage: true),
      );
      expect(plan.deficits.every((d) => d.concept.isBroad), isTrue);
      expect(plan.deficits.map((d) => d.concept.id), contains('g-def'));
      expect(plan.deficits.map((d) => d.concept.id), isNot(contains('g-num')));
    });

    test('exact count ограничивает число ремонтов дефицитом', () {
      const CoverageRepairController controller = CoverageRepairController();
      final CoverageRepairPlan plan = controller.computeDeficit(
        goldPlan: _gold(),
        coveredConceptIds: const <String>{},
        exactCardCount: 5,
        acceptedCount: 3,
      );
      expect(plan.targets.length, 2);
      expect(plan.overflow, isFalse);
    });

    test('exact count: избыток — overflow без ремонта', () {
      const CoverageRepairController controller = CoverageRepairController();
      final CoverageRepairPlan plan = controller.computeDeficit(
        goldPlan: _gold(),
        coveredConceptIds: const <String>{},
        exactCardCount: 5,
        acceptedCount: 6,
      );
      expect(plan.overflow, isTrue);
      expect(plan.targets, isEmpty);
    });

    test('приоритет: широкие концепты впереди узких', () {
      const CoverageRepairController controller = CoverageRepairController();
      final CoverageRepairPlan plan = controller.computeDeficit(
        goldPlan: _gold(),
        coveredConceptIds: const <String>{},
      );
      expect(plan.deficits.first.concept.id, 'g-def');
      expect(plan.deficits.last.concept.id, 'g-num');
      expect(
        plan.deficits.first.priority,
        greaterThan(plan.deficits.last.priority),
      );
    });

    test('maxTargets ограничивает бюджет ремонта', () {
      const CoverageRepairController controller = CoverageRepairController(
        maxTargets: 1,
      );
      final CoverageRepairPlan plan = controller.computeDeficit(
        goldPlan: _gold(),
        coveredConceptIds: const <String>{},
      );
      expect(plan.deficits.length, 3);
      expect(plan.targets.length, 1);
    });
  });

  group('PromptRulePrecedenceBuilder', () {
    const PromptRulePrecedenceBuilder builder = PromptRulePrecedenceBuilder();
    const String base = 'BASE_V13_TEMPLATE';

    test('порядок секций: hard → extraction → style → base', () {
      final String prompt = builder.build(
        const UserHardConstraints(
          allowedContentTypes: <ContentTypeConstraint>{
            ContentTypeConstraint.formulas,
          },
          extractionPattern: ExtractionPattern(
            layout: ExtractionSourceLayout.questionsFirstAnswersLast,
            verbatimOnly: true,
            pairingStrategy: PairingStrategy.byNumber,
          ),
          pedagogicalStyle: PedagogicalStyle.examConceptual,
        ),
        GenerationMode.directExtractionMatching,
        base,
      );
      final int hard = _sectionIndex(prompt, '[HARD CONSTRAINT]');
      final int extraction = _sectionIndex(prompt, '[EXTRACTION RULES]');
      final int style = _sectionIndex(prompt, '[PEDAGOGICAL STYLE]');
      final int baseIndex = _sectionIndex(prompt, '[BASE TEMPLATE]');
      expect(hard, greaterThanOrEqualTo(0));
      expect(extraction, greaterThan(hard));
      expect(style, greaterThan(extraction));
      expect(baseIndex, greaterThan(style));
      expect(_lineIndexOf(prompt, base), greaterThan(baseIndex));
    });

    test('запрет чисел явно отменяет числовые эвристики TEZO', () {
      final String prompt = builder.build(
        const UserHardConstraints(
          forbiddenContentTypes: <ContentTypeConstraint>{
            ContentTypeConstraint.numbers,
          },
        ),
        GenerationMode.standardQA,
        base,
      );
      expect(prompt, contains('UICE OVERRIDE'));
      expect(prompt, contains('числовые факты'));
      expect(prompt, contains('ЗАПРЕЩЕНО'));
    });

    test('cloze формат и verbatim-правила', () {
      final String prompt = builder.build(
        const UserHardConstraints(
          forcedCardFormat: CardFormat.cloze,
          extractionPattern: ExtractionPattern(
            layout: ExtractionSourceLayout.inline,
            verbatimOnly: true,
            pairingStrategy: PairingStrategy.sequential,
          ),
        ),
        GenerationMode.clozeOnly,
        base,
      );
      expect(prompt, contains('cloze'));
      expect(prompt, contains('VERBATIM'));
      expect(prompt, contains('дословной подстрокой'));
    });

    test('область документа и мета-вопросы', () {
      final String prompt = builder.build(
        const UserHardConstraints(
          scope: DocumentScope(
            includeSegments: <int>{3},
            excludeSegments: <int>{1, 2},
          ),
          allowMetaQuestions: true,
        ),
        GenerationMode.examPrep,
        base,
      );
      expect(prompt, contains('ОБЛАСТЬ ДОКУМЕНТА'));
      expect(prompt, contains('сегменты: 3'));
      expect(prompt, contains('МЕТА-ВОПРОСЫ РАЗРЕШЕНЫ'));
    });

    test('стиль eli5 и язык', () {
      final String prompt = builder.build(
        const UserHardConstraints(
          pedagogicalStyle: PedagogicalStyle.eli5,
          languagePolicy: LanguagePolicy.keepOriginal,
        ),
        GenerationMode.eli5,
        base,
      );
      expect(prompt, contains('как пятилетнему'));
      expect(prompt, contains('пиши на языке материала'));
    });

    test('eli5 добавляет ПРАВИЛО ЖАРГОНА с термином списка', () {
      final String prompt = builder.build(
        const UserHardConstraints(pedagogicalStyle: PedagogicalStyle.eli5),
        GenerationMode.eli5,
        base,
      );
      const List<String> terms = <String>[
        'энтальпия',
        'катализ',
        'квазистатический',
        'хлорофилл',
        'фотосистема',
        'хемосмиоз',
        'энтропия',
        'молярный',
      ];
      expect(prompt, contains('ПРАВИЛО ЖАРГОНА'));
      expect(terms.any((String term) => prompt.contains(term)), isTrue);
    });

    test('не-eli5 не добавляет ПРАВИЛО ЖАРГОНА', () {
      final String prompt = builder.build(
        const UserHardConstraints(
          pedagogicalStyle: PedagogicalStyle.examConceptual,
        ),
        GenerationMode.standardQA,
        base,
      );
      expect(prompt, isNot(contains('ПРАВИЛО ЖАРГОНА')));
    });

    test('allowed={formulas} требует чистый back и объясняет фильтр', () {
      final String prompt = builder.build(
        const UserHardConstraints(
          allowedContentTypes: <ContentTypeConstraint>{
            ContentTypeConstraint.formulas,
          },
        ),
        GenerationMode.standardQA,
        base,
      );
      expect(prompt, contains('ФОРМУЛЫ'));
      expect(
        prompt,
        contains('back карточки с формулой — ТОЛЬКО математическое выражение'),
      );
      expect(prompt, contains('автоматическим фильтром'));
      expect(prompt, contains('фильтр отклонит'));
    });

    test('комбинация: определения и OR-наборы в правиле ФОРМУЛЫ', () {
      String ruleOf(UserHardConstraints constraints) => builder
          .build(constraints, GenerationMode.standardQA, base)
          .split('\n')
          .firstWhere((String line) => line.startsWith('- ФОРМУЛЫ:'));
      final String withDefinitions = ruleOf(
        const UserHardConstraints(
          allowedContentTypes: <ContentTypeConstraint>{
            ContentTypeConstraint.formulas,
            ContentTypeConstraint.definitionsOnly,
          },
        ),
      );
      expect(withDefinitions, contains('определение'));
      expect(withDefinitions, contains('единицы измерения'));
      // определения в forbidden — в правиле их нет;
      final String definitionsForbidden = ruleOf(
        const UserHardConstraints(
          allowedContentTypes: <ContentTypeConstraint>{
            ContentTypeConstraint.formulas,
            ContentTypeConstraint.definitionsOnly,
          },
          forbiddenContentTypes: <ContentTypeConstraint>{
            ContentTypeConstraint.definitionsOnly,
          },
        ),
      );
      expect(definitionsForbidden, isNot(contains('определени')));
      // OR-набор с числами и датами: они не объявляются запрещёнными.
      final String orSet = ruleOf(
        const UserHardConstraints(
          allowedContentTypes: <ContentTypeConstraint>{
            ContentTypeConstraint.formulas,
            ContentTypeConstraint.numbers,
            ContentTypeConstraint.dates,
          },
        ),
      );
      expect(orSet, isNot(contains('числа')));
      expect(orSet, isNot(contains('даты')));
      expect(orSet, contains('единицы'));
    });

    test('без formulas правила ФОРМУЛЫ нет', () {
      final String prompt = builder.build(
        const UserHardConstraints(
          allowedContentTypes: <ContentTypeConstraint>{
            ContentTypeConstraint.numbers,
          },
        ),
        GenerationMode.standardQA,
        base,
      );
      expect(prompt, isNot(contains('ФОРМУЛЫ')));
      expect(prompt, isNot(contains('ТОЛЬКО математическое выражение')));
    });

    test('порядок секций стабилен: ФОРМУЛЫ в hard, жаргон в style', () {
      final String prompt = builder.build(
        const UserHardConstraints(
          allowedContentTypes: <ContentTypeConstraint>{
            ContentTypeConstraint.formulas,
          },
          pedagogicalStyle: PedagogicalStyle.eli5,
        ),
        GenerationMode.eli5,
        base,
      );
      final int hard = _sectionIndex(prompt, '[HARD CONSTRAINT]');
      final int formulas = _lineIndexOf(prompt, 'ФОРМУЛЫ');
      final int style = _sectionIndex(prompt, '[PEDAGOGICAL STYLE]');
      final int jargon = _lineIndexOf(prompt, 'ПРАВИЛО ЖАРГОНА');
      final int baseIndex = _sectionIndex(prompt, '[BASE TEMPLATE]');
      expect(formulas, greaterThan(hard));
      expect(style, greaterThan(formulas));
      expect(jargon, greaterThan(style));
      expect(jargon, lessThan(baseIndex));
    });

    test('ФОРМУЛЫ: примеры ХОРОШО/ПЛОХО и структурные цифры', () {
      final String prompt = builder.build(
        const UserHardConstraints(
          allowedContentTypes: <ContentTypeConstraint>{
            ContentTypeConstraint.formulas,
          },
        ),
        GenerationMode.standardQA,
        base,
      );
      expect(prompt, contains(r'ХОРОШО: back «$F = ma$»'));
      expect(prompt, contains(r'ХОРОШО: back «$E_k = \frac{mv^2}{2}$»'));
      expect(prompt, contains(r'ПЛОХО: back «$F = 5\ \text{Н}$»'));
      expect(prompt, contains(r'ПЛОХО: back «$E^0 = +0{,}82\ \text{В}$»'));
      expect(prompt, contains('химическая реакция с коэффициентами'));
      expect(
        prompt,
        contains('степень, индекс, числовой коэффициент (^2, _0, 1/2)'),
      );
      expect(prompt, contains('единицы измерения (В, А, Н, Дж, К, моль)'));
    });

    test('formula mode + ELI5: стиль не добавляет пояснения в back', () {
      final String prompt = builder.build(
        const UserHardConstraints(
          allowedContentTypes: <ContentTypeConstraint>{
            ContentTypeConstraint.formulas,
          },
          pedagogicalStyle: PedagogicalStyle.eli5,
        ),
        GenerationMode.eli5,
        base,
      );
      expect(prompt, contains('Стиль меняет только front и hint.'));
      expect(
        prompt,
        contains(
          'back карточки с формулой — всегда одна чистая формула без слов, '
          'чисел и единиц',
        ),
      );
      // Жаргон по-прежнему объясняется — но только во front/hint.
      expect(prompt, contains('ПРАВИЛО ЖАРГОНА'));
    });

    test('НАПОМИНАНИЕ доставляется в <rules> и содержит капс-формулу', () {
      final String rules = builder.build(
        const UserHardConstraints(
          allowedContentTypes: <ContentTypeConstraint>{
            ContentTypeConstraint.formulas,
          },
        ),
        GenerationMode.standardQA,
        base,
        includeBaseTemplate: false,
      );
      expect(_sectionIndex(rules, '[BASE TEMPLATE]'), -1);
      final int reminder = _sectionIndex(
        rules,
        '[HARD CONSTRAINT · НАПОМИНАНИЕ]',
      );
      expect(reminder, greaterThan(0));
      expect(rules, contains('СТОП. ЕЩЁ РАЗ ПРОВЕРЬ BACK КАЖДОЙ КАРТОЧКИ'));
      expect(rules, contains('ЧИСЕЛ-ЗНАЧЕНИЙ, ЕДИНИЦ (В, А, МОЛЬ)'));
      expect(rules, contains('ЛУЧШЕ 3 ЧИСТЫЕ ФОРМУЛЫ, ЧЕМ 10 С ЧИСЛАМИ.'));
      // В полном промпте напоминание — после базового шаблона.
      final String full = builder.build(
        const UserHardConstraints(
          allowedContentTypes: <ContentTypeConstraint>{
            ContentTypeConstraint.formulas,
          },
        ),
        GenerationMode.standardQA,
        base,
      );
      expect(
        _sectionIndex(full, '[HARD CONSTRAINT · НАПОМИНАНИЕ]'),
        greaterThan(_sectionIndex(full, '[BASE TEMPLATE]')),
      );
    });

    test('cloze + формулы: правило чистого back не применяется', () {
      final String prompt = builder.build(
        const UserHardConstraints(
          allowedContentTypes: <ContentTypeConstraint>{
            ContentTypeConstraint.formulas,
          },
          forcedCardFormat: CardFormat.cloze,
        ),
        GenerationMode.clozeOnly,
        base,
      );
      expect(prompt, contains('card_type "cloze"'));
      expect(prompt, isNot(contains('ТОЛЬКО математическое выражение')));
      expect(prompt, isNot(contains('- ФОРМУЛЫ:')));
    });
  });
}
