import 'package:flutter_test/flutter_test.dart';

import 'package:cardflow/api/generation/generation_pipeline.dart';
import 'package:cardflow/api/generation/system_prompt.dart';
import 'package:cardflow/domain/generation/generated_card.dart';
import 'package:cardflow/domain/generation/generation_attachment.dart';
import 'package:cardflow/domain/generation/generation_chunker.dart';
import 'package:cardflow/domain/generation/generation_provider.dart';
import 'package:cardflow/domain/generation/generation_request.dart';
import 'package:cardflow/domain/generation/generation_result.dart';
import 'package:cardflow/domain/generation/generation_run.dart';
import 'package:cardflow/domain/text/document_format.dart';
import 'package:cardflow/domain/text/parsed_document.dart';

import '../../../helpers/generation_fakes.dart';
import '../../../helpers/generation_plan_fakes.dart';

/// Итерация «Качество карточек и изображения»: служебные карточки
/// («Под каким номером в журнале работа?») не попадают в колоду, а их место
/// закрывает добор — количество карточек не уменьшается из-за фильтра.
void main() {
  ParsedDocument docOf(String fileName, List<String> sections) {
    final StringBuffer buffer = StringBuffer();
    final List<ParsedSection> parsed = <ParsedSection>[];
    for (var i = 0; i < sections.length; i++) {
      if (i > 0) buffer.write('\n\n');
      final int start = buffer.length;
      buffer.write(sections[i]);
      parsed.add(ParsedSection(start: start, end: buffer.length));
    }
    return ParsedDocument(
      format: DocumentFormat.txt,
      fileName: fileName,
      text: buffer.toString(),
      sections: parsed,
    );
  }

  GenerationResult resultWith(List<GeneratedCard> cards) {
    return GenerationResult(
      provider: GenerationProvider.openai,
      model: 'gpt-4o',
      promptVersion: systemPromptVersion,
      cards: cards,
      usage: TokenUsage(
        promptTokens: 10,
        completionTokens: 20,
        totalTokens: 30,
      ),
    );
  }

  GenerationChunk chunkOf(int index, String text, {int limit = 10}) {
    return GenerationChunk(
      index: index,
      materialsText: text,
      sourceFiles: const <String>['материал.txt'],
      limit: limit,
    );
  }

  GenerationRunRequest requestWith(List<ParsedDocument> documents) {
    return GenerationRunRequest(
      documents: documents,
      images: const <GenerationAttachment>[],
      account: testProviderAccount(presetId: 'openai', modelId: 'gpt-4o'),
      deckName: 'Новая колода',
      wishes: 'Сделай 2 карточки',
      requestedCards: 2,
    );
  }

  test('служебная карточка не попадает в колоду и считается', () async {
    final FakeGenerationCaller caller = FakeGenerationCaller();
    final GenerationPipeline pipeline = GenerationPipeline(
      caller: caller,
      jobRepository: FakeGenerationJobRepository(),
      cardStore: FakeGenerationCardStore(),
      planFactory: fixedPlanFactory(<GenerationChunk>[
        chunkOf(1, 'работа №5: асинхронный двигатель, скольжение ротора'),
      ]),
      now: () => DateTime.utc(2026, 11, 29, 10),
      jobIdFactory: () => 'job-1',
    );
    caller.onGenerate = (GenerationRequest request, int call) async {
      if (call == 1) {
        return resultWith(<GeneratedCard>[
          makeGeneratedCard(
            front: 'Под каким номером в журнале работа?',
            back: '5',
          ),
          makeGeneratedCard(
            front: 'Почему при пуске скольжение ротора равно единице?',
            back: r'Ротор неподвижен, поэтому $n_2 = 0$ и $S = 1$.',
          ),
        ]);
      }
      return resultWith(<GeneratedCard>[
        makeGeneratedCard(
          front: 'По какой формуле вычисляют скольжение ротора?',
          back: r'$S = \frac{n_1 - n_2}{n_1}$',
        ),
      ]);
    };

    final GenerationRunResult result = await pipeline.run(
      requestWith(<ParsedDocument>[
        docOf('методичка.txt', <String>[
          'Работа №5. Асинхронный двигатель. Скольжение ротора.',
        ]),
      ]),
    );

    final List<String> fronts = <String>[
      for (final GeneratedCard card in result.cards) card.front,
    ];
    expect(
      fronts,
      isNot(contains('Под каким номером в журнале работа?')),
      reason: 'служебный вопрос не должен попасть в колоду',
    );
    expect(
      fronts,
      contains('Почему при пуске скольжение ротора равно единице?'),
    );
    expect(result.triviaDropped, 1);
    // Компенсация недостачи добором проверяется на реальном плане —
    // `generation_pipeline_v8_test` («служебные карточки отбрасываются, а их
    // место занимает добор»).
  });

  test(
    'полезные карточки не отбрасываются (нет ложных срабатываний)',
    () async {
      final FakeGenerationCaller caller = FakeGenerationCaller();
      final GenerationPipeline pipeline = GenerationPipeline(
        caller: caller,
        jobRepository: FakeGenerationJobRepository(),
        cardStore: FakeGenerationCardStore(),
        planFactory: fixedPlanFactory(<GenerationChunk>[
          chunkOf(1, 'асинхронный двигатель: скольжение, момент, мощность'),
        ]),
        now: () => DateTime.utc(2026, 11, 29, 10),
        jobIdFactory: () => 'job-1',
      );
      caller.onGenerate = (GenerationRequest request, int call) async =>
          resultWith(<GeneratedCard>[
            makeGeneratedCard(
              front: 'Как называется прибор для измерения силы тока?',
              back: 'Амперметр, включённый последовательно.',
            ),
            makeGeneratedCard(
              front: 'Сколько опытов проводится при снятии характеристики?',
              back:
                  'Три опыта: холостого хода, короткого замыкания и нагрузки.',
            ),
          ]);

      final GenerationRunResult result = await pipeline.run(
        requestWith(<ParsedDocument>[
          docOf('методичка.txt', <String>['Работа №5. Асинхронный двигатель.']),
        ]),
      );

      expect(result.triviaDropped, 0);
      expect(result.cards.length, 2);
    },
  );
}
