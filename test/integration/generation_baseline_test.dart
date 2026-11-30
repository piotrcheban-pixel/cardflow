import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:cardflow/api/generation/card_generation_service.dart';
import 'package:cardflow/api/generation/acceptance/card_validator_stages.dart';
import 'package:cardflow/api/generation/generation_diagnostics.dart';
import 'package:cardflow/api/generation/generation_pipeline.dart';
import 'package:cardflow/api/generation/validation/card_validator.dart'
    hide CardVerdict;
import 'package:cardflow/api/http/generation_http_client.dart';
import 'package:cardflow/api/providers/generation_adapters.dart';
import 'package:cardflow/api/providers/generation_provider_adapter.dart';
import 'package:cardflow/domain/generation/acceptance/pipeline.dart';
import 'package:cardflow/domain/generation/acceptance/quota_contract.dart';
import 'package:cardflow/domain/generation/acceptance/round_loop.dart';
import 'package:cardflow/domain/generation/acceptance/round_result.dart';
import 'package:cardflow/domain/generation/generation_job.dart';
import 'package:cardflow/domain/generation/generation_run.dart';
import 'package:cardflow/domain/text/document_format.dart';
import 'package:cardflow/domain/text/parsed_document.dart';

import '../helpers/generation_fakes.dart';

void main() {
  test('production baseline: provider returns 60% of requested, N=50', () async {
    final String text = File('test/fixtures/documents/lab_works_extract.txt')
        .readAsStringSync();
    final ParsedDocument document = ParsedDocument(
      format: DocumentFormat.txt,
      fileName: 'lab_works_extract.txt',
      text: text,
      sections: <ParsedSection>[ParsedSection(start: 0, end: text.length)],
    );
    final transport = _SixtyPercentTransport();
    final service = CardGenerationService(
      adapters: generationAdapters,
      apiKeyStore: FakeApiKeyStore(<String, String>{'openai': 'test-key'}),
      httpClient: transport,
      diagnostics: GenerationDiagnostics(enabled: false),
    );
    final pipeline = GenerationPipeline(
      caller: service,
      jobRepository: FakeGenerationJobRepository(),
      cardStore: FakeGenerationCardStore(),
      imageFinder: FakeCardImageFinder(),
      diagnostics: GenerationDiagnostics(enabled: false),
      now: () => DateTime.utc(2026, 11, 30, 10),
      jobIdFactory: () => 'baseline-job',
    );
    final GenerationRunResult result = await pipeline.run(
      GenerationRunRequest(
        documents: <ParsedDocument>[document],
        account: testProviderAccount(
          presetId: 'openai',
          id: 'openai',
          modelId: 'gpt-4o',
        ),
        deckName: 'Baseline',
        requestedCards: 50,
      ),
    );
    // ignore: avoid_print
    print(
      'PRODUCTION accepted=${result.cards.length} '
      'requests=${transport.requested.length} '
      'requestedLimits=${transport.requested} '
      'requestedTotal=${transport.requested.fold<int>(0, (a, b) => a + b)} '
      'recoveryRequests=${result.recoveryRequestsUsed} '
      'chunks=${result.chunkCount} '
      'planRequested=${result.plan?.requestedCards} '
      'planChunkLimits=${result.plan?.chunks.map((c) => c.limit).toList()} '
      'rejected=${result.rejectedCards} '
      'duplicates=${result.duplicatesRemoved} '
      'trivia=${result.triviaDropped} '
      'trimmed=${result.trimmedCards} '
      'shortfall=${result.shortfallCards} '
      'status=${result.status} '
      'yhat=${result.cards.length / transport.requested.fold<int>(0, (a, b) => a + b)}',
    );

    final int requestedTotal = transport.requested.fold<int>(
      0,
      (int sum, int value) => sum + value,
    );
    expect(result.cards, hasLength(49));
    expect(transport.requested, <int>[22, 22, 6, 21, 9, 4, 2, 1]);
    expect(requestedTotal, 87);
    expect(result.recoveryRequestsUsed, 5);
    expect(result.chunkCount, 8);
    expect(result.rejectedCards, 0);
    expect(result.duplicatesRemoved, 0);
    expect(result.status, GenerationJobStatus.partial);
    expect(result.cards.length / requestedTotal, closeTo(49 / 87, 1e-9));
  });

  test('P4 round loop (не подключён): фейковый провайдер 60%, N=50 → 50/84, '
      '2 раунда, ŷ=50/84', () async {
    final _SixtyPercentGenerator generator = _SixtyPercentGenerator();
    final GenerationRoundResult result = await GenerationRoundLoop(
      quotas: GenerationQuotas(
        plannedCards: 50,
        units: const <UnitQuota>[UnitQuota(id: 'u', quota: 50)],
      ),
      generator: generator,
      pipeline: buildStandardAcceptancePipeline(
        validator: CardValidator(latexChecker: (String _) => true),
      ),
    ).run();

    // ignore: avoid_print
    print(
      'P4 accepted=${result.accepted} '
      'requests=${result.generatorCalls} '
      'requestedCards=${generator.requestedCards} '
      'requestedTotal=${result.requestedTotal} '
      'rounds=${result.rounds} '
      'stop=${result.stopReason.name} '
      'yhat=${result.yHat}',
    );

    expect(generator.requestedCards, <int>[50, 34]);
    expect(result.accepted, 50);
    expect(result.requestedTotal, 84);
    expect(result.generatorCalls, 2);
    expect(result.httpCalls, 2);
    expect(result.rounds, 2);
    expect(result.remaining, 0);
    expect(result.stopReason, RoundStopReason.done);
    expect(result.yHat, closeTo(50 / 84, 1e-9));
    expect(result.roundYields.first.acceptanceRate, 0.6);
    expect(result.roundYields.last.acceptanceRate, closeTo(20 / 34, 1e-9));
  });
}

class _SixtyPercentTransport implements GenerationTransport {
  final List<int> requested = <int>[];

  @override
  Future<Map<String, Object?>> postJson(
    ProviderRequest request, {
    CancelToken? cancelToken,
  }) async {
    final List<Object?> messages = request.body['messages']! as List<Object?>;
    final String user =
        (messages[1]! as Map<String, Object?>)['content']! as String;
    final int limit = int.parse(
      RegExp(r'<cards>(\d+)</cards>').firstMatch(user)!.group(1)!,
    );
    requested.add(limit);
    final int count = (limit * 0.6).floor();
    final int call = requested.length;
    final List<Map<String, Object?>> cards = <Map<String, Object?>>[
      for (var index = 0; index < count; index++)
        <String, Object?>{
          'front':
              'Вопрос ${_ruToken(call * 1000 + index)} про электрическую цепь?',
          'back': 'Ответ ${_ruToken(index)}: закон Ома.',
          'hint': null,
          'tags': <String>['электричество'],
          'card_type': 'basic',
          'source_excerpt': null,
          'source_file': null,
          'section_id': null,
          'question_image_ids': <String>[],
          'answer_image_ids': <String>[],
          'image': null,
        },
    ];
    return <String, Object?>{
      'choices': <Object?>[
        <String, Object?>{
          'message': <String, Object?>{
            'role': 'assistant',
            'content': jsonEncode(<String, Object?>{
              'cards': cards,
              'source_exhausted': false,
              'shortfall_reason': null,
            }),
          },
          'finish_reason': 'stop',
        },
      ],
      'usage': <String, Object?>{
        'prompt_tokens': 100,
        'completion_tokens': 100,
        'total_tokens': 200,
      },
    };
  }
}

/// Фейковый порт генерации P4: сырой ответ «провайдера» — ровно 60% запроса.
final class _SixtyPercentGenerator implements GenerationRoundGenerator {
  final List<int> requestedCards = <int>[];

  @override
  Future<RoundReply> generate(RoundRequest request) async {
    requestedCards.add(request.requestedCards);
    return RoundReply(
      units: <UnitReply>[
        for (final UnitCardRequest unit in request.units)
          UnitReply(
            unitId: unit.unitId,
            cards: <AcceptanceCard>[
              for (
                var index = 0;
                index < (unit.requested * 0.6).floor();
                index++
              )
                AcceptanceCard(<String, Object?>{
                  'front':
                      'Вопрос ${_ruToken(requestedCards.length * 1000 + index)} '
                      'про электрическую цепь?',
                  'back': 'Ответ ${_ruToken(index)}: закон Ома.',
                  'hint': null,
                  'tags': <String>['электричество'],
                  'card_type': 'basic',
                  'source_excerpt': null,
                  'source_file': null,
                  'section_id': null,
                  'question_image_ids': <String>[],
                  'answer_image_ids': <String>[],
                  'image': null,
                }),
            ],
          ),
      ],
    );
  }
}

/// Уникальный кириллический токен без цифр: дедуп нормализует текст и цифры
/// могут быть отброшены (тогда разные карточки стали бы «дублями»).
String _ruToken(int value) {
  const String letters = 'абвгдежзиклмнопрстуфхцчшщэюя';
  var current = value;
  final StringBuffer buffer = StringBuffer();
  do {
    buffer.write(letters[current % letters.length]);
    current ~/= letters.length;
  } while (current > 0);
  return buffer.toString();
}
