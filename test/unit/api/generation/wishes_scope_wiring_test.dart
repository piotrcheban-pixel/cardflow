import 'package:flutter_test/flutter_test.dart';

import 'package:cardflow/api/generation/generation_plan_builder.dart';
import 'package:cardflow/api/generation/generation_plan_entry.dart';
import 'package:cardflow/api/prompts/understanding_prompt.dart';
import 'package:cardflow/domain/generation/generation_attachment.dart';
import 'package:cardflow/domain/generation/generation_plan.dart';
import 'package:cardflow/domain/generation/generation_run.dart';
import 'package:cardflow/domain/generation/model_capabilities.dart';
import 'package:cardflow/domain/generation/wishes_scope.dart';
import 'package:cardflow/domain/text/document_format.dart';
import 'package:cardflow/domain/text/parsed_document.dart';

import '../../../helpers/generation_fakes.dart';

/// Строгое ограничение материала `<wishes>` на production-путях плана:
/// предпросмотр и конвейер строят план одной функцией ([buildRunPlan]),
/// поэтому ограничение обязано применяться именно там — иначе модель снова
/// увидит весь журнал.
void main() {
  ParsedDocument journal() {
    final List<String> sections = <String>[
      'Оформление отчёта. Все надписи выполняют чернилами.',
      'Работа №4. Трансформатор. Опыт холостого хода.',
      'Работа №5. Асинхронный двигатель с короткозамкнутым ротором.',
      'Протокол измерений работы №5: n1 = 1500 об/мин.',
      'Работа №2. Резонанс напряжений.',
    ];
    final StringBuffer buffer = StringBuffer();
    final List<ParsedSection> parsed = <ParsedSection>[];
    for (var index = 0; index < sections.length; index++) {
      if (index > 0) buffer.write('\n\n');
      final int start = buffer.length;
      buffer.write(sections[index]);
      parsed.add(
        ParsedSection(start: start, end: buffer.length, title: null),
      );
    }
    return ParsedDocument(
      format: DocumentFormat.pdf,
      fileName: 'журнал.pdf',
      text: buffer.toString(),
      sections: parsed,
    );
  }

  ModelCapabilities capabilities() => const ModelCapabilities(
    contextWindowTokens: 128000,
    contextSource: CapabilitySource.officialCatalog,
    pricing: null,
    pricingSource: CapabilitySource.unknown,
  );

  GenerationRunRequest request({String? wishes, int? requestedCards}) =>
      GenerationRunRequest(
        documents: <ParsedDocument>[journal()],
        images: const <GenerationAttachment>[],
        account: testProviderAccount(),
        deckName: 'Электротехника',
        wishes: wishes,
        requestedCards: requestedCards,
      );

  String materialTextOf(GenerationPlan plan) => plan.chunks
      .map((PlannedChunk chunk) => chunk.materialsText)
      .join('\n');

  group('buildRunPlan применяет ограничение <wishes>', () {
    test('«только по работе №5»: в план попадает только работа №5', () {
      final GenerationPlan plan = buildRunPlan(
        builder: const GenerationPlanBuilder(),
        request: request(
          wishes: 'Сделай 10 карточек только по работе №5',
          requestedCards: 10,
        ),
        capabilities: capabilities(),
      )!;
      final String text = materialTextOf(plan);
      expect(text, contains('Работа №5'));
      expect(text, contains('Протокол измерений'));
      expect(
        text,
        isNot(contains('Трансформатор')),
        reason: 'материал вне ограничения не должен уходить модели',
      );
      expect(text, isNot(contains('Резонанс')));
      expect(text, isNot(contains('Оформление отчёта')));
    });

    test('без ограничения материал идёт целиком', () {
      final GenerationPlan plan = buildRunPlan(
        builder: const GenerationPlanBuilder(),
        request: request(wishes: 'Сделай 40 карточек', requestedCards: 40),
        capabilities: capabilities(),
      )!;
      final String text = materialTextOf(plan);
      expect(text, contains('Трансформатор'));
      expect(text, contains('Резонанс'));
      expect(text, contains('Работа №5'));
    });

    test('тематическое ограничение: только разделы по теме', () {
      final GenerationPlan plan = buildRunPlan(
        builder: const GenerationPlanBuilder(),
        request: request(
          wishes: 'Только про трансформаторы, 5 карточек',
          requestedCards: 5,
        ),
        capabilities: capabilities(),
      )!;
      final String text = materialTextOf(plan);
      expect(text, contains('Трансформатор'));
      expect(text, isNot(contains('асинхронный двигатель')));
    });

    test('scopeDocumentsForRun сообщает о применённом ограничении', () {
      final ScopedDocuments scoped = scopeDocumentsForRun(
        request(wishes: 'Только работа №5', requestedCards: 5),
      );
      expect(scoped.applied, isTrue);
      expect(scoped.scope.kind, WishesScopeKind.work);
      expect(scoped.sectionsKept, lessThan(scoped.sectionsTotal));
      expect(scoped.diagnosticsLabel(), contains('разделов'));
    });
  });

  group('промпт понимания знает про <wishes>', () {
    test('версия gen-map-v2 и жёсткое правило фильтрации', () {
      expect(understandingPromptVersion, 'gen-map-v2');
      expect(
        understandingSystemPromptGenMapV2,
        contains('ты ОБЯЗАН извлекать факты ТОЛЬКО по этой теме'),
      );
      expect(
        understandingSystemPromptGenMapV2,
        contains('Все остальные факты из текста игнорируй'),
      );
      expect(understandingSystemPromptGenMapV2, contains('<wishes>'));
    });
  });
}
