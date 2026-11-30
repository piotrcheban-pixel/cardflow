import 'package:flutter_test/flutter_test.dart';

import 'package:cardflow/api/generation/generation_pipeline.dart';
import 'package:cardflow/api/prompts/system_prompt.dart';
import 'package:cardflow/domain/cards/card.dart';
import 'package:cardflow/domain/generation/generated_card.dart';
import 'package:cardflow/domain/generation/generation_provider.dart';
import 'package:cardflow/domain/generation/generation_request.dart';
import 'package:cardflow/domain/generation/generation_result.dart';
import 'package:cardflow/domain/generation/generation_run.dart';
import 'package:cardflow/domain/generation/input_planner.dart';
import 'package:cardflow/domain/generation/plan/selected_units.dart';
import 'package:cardflow/domain/generation/plan/unit.dart';
import 'package:cardflow/domain/generation/plan/unit_builder.dart';
import 'package:cardflow/domain/text/document_format.dart';
import 'package:cardflow/domain/text/parsed_document.dart';

import '../../../helpers/generation_fakes.dart';

/// P4: `<coverage>` строится из смысловых юнитов P1 (`CoverageState.fromUnits`),
/// а не из legacy-разделов парсера (`CoverageState.fromCoverageUnits`).
///
/// Юнит принадлежит партии, если его диапазон в тексте документа пересекается
/// с диапазоном раздела партии: юнит целиком лежит внутри раздела, разделы —
/// те же `ParsedDocument.sections`, из которых собран план.
void main() {
  /// Документ из разделов: каждый раздел — определение с уникальным якорем.
  ParsedDocument definitionDoc(int sections) {
    final StringBuffer buffer = StringBuffer();
    final List<ParsedSection> parsed = <ParsedSection>[];
    for (var index = 0; index < sections; index++) {
      if (index > 0) buffer.write('\n\n');
      final int start = buffer.length;
      buffer.write('Понятие$index — это определение номер $index.');
      parsed.add(ParsedSection(start: start, end: buffer.length));
    }
    final String text = buffer.toString();
    return ParsedDocument(
      format: DocumentFormat.txt,
      fileName: 'определения.txt',
      text: text,
      sections: parsed,
    );
  }

  /// Раздел инвентаря плана для того же документа (`s1`, `s2`, …).
  InputSection inputSectionOf(ParsedDocument document, int index) {
    final ParsedSection section = document.sections[index];
    return InputSection(
      id: 'doc:${document.fileName}#$index',
      shortId: 's${index + 1}',
      title: section.title ?? '',
      text: document.text.substring(section.start, section.end),
      tokens: 1,
      documentName: document.fileName,
    );
  }

  List<Unit> unitsOf(ParsedDocument document) =>
      const UnitBuilder().build(<ParsedDocument>[document]);

  group('unitsForSections', () {
    test('юнит попадает в партию только из пересекающегося раздела', () {
      final ParsedDocument document = definitionDoc(3);
      final List<Unit> all = unitsOf(document);
      expect(all, hasLength(3));

      final List<Unit> first = unitsForSections(
        units: SelectedUnits(units: all),
        documents: <ParsedDocument>[document],
        sections: <InputSection>[inputSectionOf(document, 0)],
      );
      expect(first, hasLength(1));
      expect(first.single.text, contains('Понятие0'));
      expect(first.single.text, isNot(contains('Понятие1')));

      final List<Unit> secondAndThird = unitsForSections(
        units: SelectedUnits(units: all),
        documents: <ParsedDocument>[document],
        sections: <InputSection>[
          inputSectionOf(document, 1),
          inputSectionOf(document, 2),
        ],
      );
      expect(secondAndThird, hasLength(2));
      expect(secondAndThird[0].text, contains('Понятие1'));
      expect(secondAndThird[1].text, contains('Понятие2'));
    });

    test('нет юнитов — пусто, ничего не додумывается', () {
      final ParsedDocument document = definitionDoc(1);
      expect(
        unitsForSections(
          units: null,
          documents: <ParsedDocument>[document],
          sections: <InputSection>[inputSectionOf(document, 0)],
        ),
        isEmpty,
      );
      expect(
        unitsForSections(
          units: SelectedUnits.empty,
          documents: <ParsedDocument>[document],
          sections: <InputSection>[inputSectionOf(document, 0)],
        ),
        isEmpty,
      );
    });

    test('неизвестный раздел не подменяет материал', () {
      final ParsedDocument document = definitionDoc(1);
      final InputSection unknown = InputSection(
        id: 'doc:${document.fileName}#9',
        shortId: 's9',
        text: 'Посторонний текст — это не из документа.',
        tokens: 1,
        documentName: document.fileName,
      );
      expect(
        unitsForSections(
          units: SelectedUnits(units: unitsOf(document)),
          documents: <ParsedDocument>[document],
          sections: <InputSection>[unknown],
        ),
        isEmpty,
      );
    });
  });

  group('пайплайн', () {
    late FakeGenerationCaller caller;
    late FakeGenerationJobRepository jobs;
    late FakeGenerationCardStore store;

    GenerationPipeline pipeline() {
      caller = FakeGenerationCaller();
      jobs = FakeGenerationJobRepository();
      store = FakeGenerationCardStore();
      return GenerationPipeline(
        caller: caller,
        jobRepository: jobs,
        cardStore: store,
        now: () => DateTime.utc(2026, 11, 30, 12),
        jobIdFactory: () => 'job-p4-coverage',
      );
    }

    test(
      'якоря <coverage> — из смысловых юнитов P1, а не из разделов',
      () async {
        final ParsedDocument document = definitionDoc(3);
        final SelectedUnits units = SelectedUnits(units: unitsOf(document));
        final GenerationPipeline runner = pipeline();
        caller.onGenerate = (GenerationRequest request, int call) async =>
            GenerationResult(
              provider: GenerationProvider.openai,
              model: 'test',
              promptVersion: systemPromptVersion,
              cards: <GeneratedCard>[
                for (var index = 0; index < request.limit; index++)
                  GeneratedCard(
                    front: 'Что такое понятие$index?',
                    back: 'Понятие$index — это определение номер $index.',
                    cardType: CardType.basic,
                  ),
              ],
              usage: const TokenUsage(completionTokens: 100),
            );

        await runner.run(
          GenerationRunRequest(
            documents: <ParsedDocument>[document],
            account: testProviderAccount(modelId: 'deepseek-chat'),
            deckName: 'Колода',
            requestedCards: 3,
          ),
        );

        final GenerationRequest request = caller.requests.first;
        expect(request.coverage, isNotNull);
        final List<String> anchors = coverageAnchorsOf(request.coverage!);
        expect(anchors, isNotEmpty);
        for (final String anchor in anchors) {
          expect(
            units.units.any((Unit unit) => unit.text.contains(anchor)),
            isTrue,
            reason: 'якорь «$anchor» обязан быть подстрокой unit.text',
          );
        }
      },
    );

    test('якоря не выходят за материал партии', () async {
      final ParsedDocument document = definitionDoc(3);
      final GenerationPipeline runner = pipeline();
      caller.onGenerate = (GenerationRequest request, int call) async =>
          GenerationResult(
            provider: GenerationProvider.openai,
            model: 'test',
            promptVersion: systemPromptVersion,
            cards: <GeneratedCard>[
              GeneratedCard(
                front: 'Вопрос $call',
                back: 'Ответ $call',
                cardType: CardType.basic,
              ),
            ],
            usage: const TokenUsage(completionTokens: 100),
          );

      await runner.run(
        GenerationRunRequest(
          documents: <ParsedDocument>[document],
          account: testProviderAccount(modelId: 'deepseek-chat'),
          deckName: 'Колода',
          requestedCards: 1,
        ),
      );

      final GenerationRequest request = caller.requests.first;
      expect(request.coverage, isNotNull);
      final List<String> anchors = coverageAnchorsOf(request.coverage!);
      expect(anchors, isNotEmpty);
      for (final String anchor in anchors) {
        expect(
          request.materialsText,
          contains(anchor),
          reason: 'якорь «$anchor» обязан быть в материалах партии',
        );
      }
    });
  });
}

/// Якоря, перечисленные в блоке `<coverage>` (без сокращённого хвоста `…`).
List<String> coverageAnchorsOf(String block) {
  return <String>[
    for (final RegExpMatch match in RegExp('якорь: ([^)]+)').allMatches(block))
      match.group(1)!.trim().replaceAll(RegExp(r'…$'), '').trim(),
  ];
}
