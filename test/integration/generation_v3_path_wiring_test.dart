import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:cardflow/api/generation/generation_cancellation.dart';
import 'package:cardflow/api/generation/generation_v3_path.dart';
import 'package:cardflow/api/generation/generation_v3_facade.dart';
import 'package:cardflow/api/http/generation_http_client.dart';
import 'package:cardflow/api/prompts/system_prompt.dart';
import 'package:cardflow/api/prompts/understanding_prompt.dart';
import 'package:cardflow/api/providers/generation_provider_adapter.dart';
import 'package:cardflow/data/db/app_database.dart';
import 'package:cardflow/data/generation/drift_generation_run_store.dart';
import 'package:cardflow/data/generation/drift_knowledge_map_cache.dart';
import 'package:cardflow/domain/cards/card.dart';
import 'package:cardflow/domain/generation/allocation.dart';
import 'package:cardflow/domain/generation/completion_verdict.dart';
import 'package:cardflow/domain/generation/generated_card.dart';
import 'package:cardflow/domain/generation/generation_job.dart';
import 'package:cardflow/domain/generation/generation_report.dart';
import 'package:cardflow/domain/generation/generation_result.dart';
import 'package:cardflow/domain/generation/generation_run.dart';
import 'package:cardflow/domain/generation/knowledge_map.dart';
import 'package:cardflow/domain/generation/model_profile.dart';
import 'package:cardflow/domain/generation/ports.dart';
import 'package:cardflow/domain/generation/replenish_stage.dart';
import 'package:cardflow/domain/text/document_format.dart';
import 'package:cardflow/domain/text/parsed_document.dart';

import '../helpers/generation_fakes.dart';

/// Срез 11, часть 3: production-проводка пути v3 на реальной drift-БД и
/// фейковом HTTP-транспорте (без сети). Проверяет п. 7–9:
/// - второй прогон того же материала **не делает запросов Understanding**
///   (кэш карты в БД подключён к проводке, а не только к сервису);
/// - отчёт [GenerationRunResult.report] доезжает до результата прогона.
void main() {
  late AppDatabase database;
  late _RoutingTransport transport;

  setUp(() {
    database = AppDatabase.inMemory();
    transport = _RoutingTransport();
  });

  tearDown(() async {
    await database.close();
  });

  GenerationV3PathRunner runner() => GenerationV3PathRunner(
    apiKeyStore: FakeApiKeyStore(<String, String>{'deepseek': 'sk-test'}),
    transport: transport,
    runStore: DriftGenerationRunStore(database),
    knowledgeMapCache: DriftKnowledgeMapCache(database),
    importer: (String runId, String? deckId, String deckName) async => 0,
    clock: const _FixedClock(),
  );

  GenerationRunRequest requestOf() {
    const String text =
        'Момент силы равен произведению силы на плечо.\n'
        'Импульс тела равен произведению массы на скорость.';
    return GenerationRunRequest(
      documents: <ParsedDocument>[
        ParsedDocument(
          format: DocumentFormat.txt,
          fileName: 'лекция.txt',
          text: text,
          sections: <ParsedSection>[ParsedSection(start: 0, end: text.length)],
        ),
      ],
      account: testProviderAccount(modelId: 'deepseek-chat'),
      deckName: 'Колода',
      requestedCards: 1,
    );
  }

  test('299 из 300 при stage ready — статус partial, а не ложный done', () {
    const ModelProfile profile = ModelProfile(
      id: 'deepseek-flash',
      provider: 'deepseek',
      contextWindow: 1000000,
      maxOutputTokens: 384000,
      supportsJsonSchema: true,
      supportsVision: true,
      concurrency: 1,
    );
    final GenerationV3Run run = GenerationV3Run(
      runId: 'run-partial',
      map: KnowledgeMap(documentId: 'материал.txt'),
      plan: AllocationPlan(
        requested: 2,
        profile: profile,
        units: const <UnitBudget>[],
        cards: const <AllocatedCard>[],
        batches: const <AllocationBatch>[],
      ),
      report: GenerationReport(
        requested: 2,
        accepted: 1,
        stage: GenerationStage.ready,
        reason: ReplenishStopReason.complete,
        reasons: const <String>[],
        unitCoverage: const <UnitCoverage>[],
        tokensByStage: const <GenerationStage, TokenUsage>{},
        promptVersions: const <String, String>{},
        duration: Duration.zero,
        passes: 0,
        requests: 1,
      ),
      acceptedCards: const <GeneratedCard>[
        GeneratedCard(
          front: 'Вопрос?',
          back: 'Ответ',
          cardType: CardType.basic,
        ),
      ],
      blockedCards: const <GeneratedCard>[],
      imported: 0,
    );

    final GenerationRunResult result = runner().runResultOf(
      run: run,
      requestedCards: 2,
    );

    expect(result.status, GenerationJobStatus.partial);
    expect(result.verdict!.outcome, CompletionOutcome.partial);
    expect(result.report!.isComplete, isFalse);
  });

  test(
    'материал идёт P-пайплайном: без Understanding, отчёт в результате',
    () async {
      final GenerationV3PathRunner path = runner();

      final GenerationRunResult first = await path.run(
        requestOf(),
        runId: 'run-v3-1',
        cancellation: GenerationCancellation(),
      );

      expect(
        transport.mapCalls,
        0,
        reason: 'P1 строит юниты детерминированно: Understanding не нужен',
      );
      expect(transport.cardCalls, 1, reason: 'один запрос на юнит плана');
      expect(first.report, isNotNull, reason: 'отчёт доезжает до результата');
      expect(first.report!.requested, 1);
      expect(first.report!.accepted, 1);
      expect(first.report!.isComplete, isTrue);
      expect(first.cards, hasLength(1));
      expect(
        first.cards.single.unitId,
        isNotNull,
        reason: 'источник карточки назначает приложение (P5)',
      );
      expect(
        first.report!.tokensByStage.keys,
        contains(GenerationStage.generating),
        reason: 'расход генерации в отчёте',
      );
      expect(first.crossUnitLeak, 0);

      final GenerationRunResult second = await path.run(
        requestOf(),
        runId: 'run-v3-2',
        cancellation: GenerationCancellation(),
      );

      expect(transport.mapCalls, 0, reason: 'Understanding в пути P нет');
      expect(transport.cardCalls, 2, reason: 'генерация снова просит карточки');
      expect(second.report, isNotNull);
      expect(second.report!.accepted, 1);
    },
  );
}

/// Транспорт без сети: отвечает на Understanding и Generation по промпту.
class _RoutingTransport implements GenerationTransport {
  int mapCalls = 0;
  int cardCalls = 0;

  @override
  Future<Map<String, Object?>> postJson(
    ProviderRequest request, {
    CancelToken? cancelToken,
  }) async {
    final List<Object?> messages = request.body['messages']! as List<Object?>;
    final String system =
        (messages.first! as Map<String, Object?>)['content']! as String;
    if (system == understandingSystemPrompt) {
      mapCalls++;
      return _openAiResponse(_mapJson(messages));
    }
    cardCalls++;
    expect(system, systemPromptGenRuV13);
    return _openAiResponse(_cardsJson(messages));
  }

  static Map<String, Object?> _openAiResponse(String content) =>
      <String, Object?>{
        'choices': <Object?>[
          <String, Object?>{
            'message': <String, Object?>{'content': content},
            'finish_reason': 'stop',
          },
        ],
        'usage': <String, Object?>{
          'prompt_tokens': 50,
          'completion_tokens': 25,
          'total_tokens': 75,
        },
      };

  /// Карта: одна единица на первый блок раздела (P-путь её не запрашивает).
  static String _mapJson(List<Object?> messages) {
    final String user =
        (messages[1]! as Map<String, Object?>)['content']! as String;
    final RegExpMatch first = RegExp('<block id="([^"]+)">([^<]+)</block>')
        .firstMatch(user)!;
    return jsonEncode(<String, Object?>{
      'units': <Map<String, Object?>>[
        <String, Object?>{
          'section_id': null,
          'topic': 'тема',
          'kind': 'fact',
          'statement': first.group(2),
          'anchors': <Map<String, Object?>>[
            <String, Object?>{
              'block_id': first.group(1),
              'quote': first.group(2),
            },
          ],
          'salience': 0.9,
          'splittable': false,
        },
      ],
    });
  }

  /// Карточка по канону A8.4: цитата — первая содержательная строка юнита.
  static String _cardsJson(List<Object?> messages) {
    final String user =
        (messages[1]! as Map<String, Object?>)['content']! as String;
    final String materials = RegExp('<materials>([\\s\\S]*?)</materials>')
        .firstMatch(user)!
        .group(1)!;
    final String excerpt = materials
        .split('\n')
        .map((String line) => line.trim())
        .firstWhere(
          (String line) =>
              line.isNotEmpty &&
              !line.startsWith('#') &&
              !line.startsWith('Файл:'),
        );
    return jsonEncode(<String, Object?>{
      'cards': <Map<String, Object?>>[
        <String, Object?>{
          'front': 'Что равен момент силы?',
          'back': 'Произведению силы на плечо.',
          'card_type': 'basic',
          'source_excerpt': excerpt,
          'tags': <String>['механика'],
        },
      ],
    });
  }
}

/// Фиксированные часы прогона.
class _FixedClock implements Clock {
  const _FixedClock();

  @override
  DateTime now() => DateTime.utc(2026, 11, 28, 12);
}
