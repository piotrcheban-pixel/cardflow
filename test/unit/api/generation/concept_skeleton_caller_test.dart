import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';

import 'package:tezo/api/generation/generation_audit.dart';
import 'package:tezo/api/generation/http_concept_skeleton_caller.dart';
import 'package:tezo/domain/generation/coverage/coverage_element.dart';
import 'package:tezo/domain/generation/plan/concept_skeleton.dart';

import '../../../helpers/generation_fakes.dart';

Map<String, Object?> openAiResponse(String content) => <String, Object?>{
  'choices': <Object?>[
    <String, Object?>{
      'message': <String, Object?>{'content': content},
      'finish_reason': 'stop',
    },
  ],
  'usage': <String, Object?>{
    'prompt_tokens': 100,
    'completion_tokens': 50,
    'total_tokens': 150,
  },
};

String conceptsJson(List<Map<String, Object?>> concepts) =>
    jsonEncode(<String, Object?>{'concepts': concepts});

HttpConceptSkeletonCaller callerFor(
  FakeGenerationTransport transport, {
  GenerationAuditLog? audit,
}) => HttpConceptSkeletonCaller(
  transport: transport,
  apiKeyStore: FakeApiKeyStore(<String, String>{'openai': 'sk-test'}),
  account: testProviderAccount(presetId: 'openai', modelId: 'gpt-4o-mini'),
  audit: audit,
);

void main() {
  test('успешный JSON: kind → TargetKind, id сохранены, promptBlock', () async {
    final FakeGenerationTransport transport = FakeGenerationTransport(
      response: openAiResponse(
        conceptsJson(<Map<String, Object?>>[
          <String, Object?>{
            'id': 'c1',
            'text': 'виды потерь',
            'kind': 'classification',
          },
          <String, Object?>{
            'id': 'c2',
            'text': 'формула КПД',
            'kind': 'formula',
          },
        ]),
      ),
    );

    final ConceptSkeleton skeleton = await callerFor(transport).buildSkeleton(
      unitId: 'u1',
      material: 'Виды потерь и формула КПД двигателя.',
    );

    expect(skeleton.unitId, 'u1');
    expect(skeleton.isEmpty, isFalse);
    expect(skeleton.concepts, hasLength(2));
    expect(skeleton.concepts[0].id, 'c1');
    expect(skeleton.concepts[0].text, 'виды потерь');
    expect(skeleton.concepts[0].kind, TargetKind.classification);
    expect(skeleton.concepts[1].id, 'c2');
    expect(skeleton.concepts[1].kind, TargetKind.formula);
    final String block = skeleton.promptBlock!;
    expect(block, contains('виды потерь'));
    expect(block, contains('формула КПД'));
  });

  test(
    'тело запроса: temperature 0, reasoning disabled, max_tokens 1200, схема',
    () async {
      final FakeGenerationTransport transport = FakeGenerationTransport(
        response: openAiResponse(conceptsJson(const <Map<String, Object?>>[])),
      );
      final HttpConceptSkeletonCaller caller = HttpConceptSkeletonCaller(
        transport: transport,
        apiKeyStore: FakeApiKeyStore(<String, String>{'deepseek': 'sk-test'}),
        account: testProviderAccount(modelId: 'deepseek-chat'),
      );

      await caller.buildSkeleton(unitId: 'u1', material: 'Скольжение ротора.');

      expect(transport.requests, hasLength(1));
      final Map<String, Object?> body = transport.requests.single.body;
      expect(body['temperature'], 0);
      // Скелет строится БЕЗ reasoning (D-035). Причина — live-смоук
      // 2026-12-11: deepseek-flash при включённом reasoning тратит ВЕСЬ
      // max_tokens (проверены 3000 и 4000) на reasoning_tokens, content
      // приходит пустым, finish_reason=length — скелет уходит в fail-open и
      // юнит остаётся без подсказки. Поэтому ReasoningMode.disabled:
      // OpenAI-совместимый адаптер обязан писать `thinking.type = disabled`.
      expect(body['thinking'], <String, Object?>{'type': 'disabled'});
      // Потолок 1200 (600–1000 токенов ответа плюс запас): ответ скелета
      // короткий, а прежние 2048–4096 при включённом reasoning целиком
      // сгорали на reasoning_tokens.
      final Object? maxTokens =
          body['max_tokens'] ?? body['max_completion_tokens'];
      expect(maxTokens, isA<int>());
      expect(maxTokens! as int, inInclusiveRange(1000, 1200));
      expect(body['response_format'], isNotNull);

      final List<Object?> messages = body['messages']! as List<Object?>;
      final String system =
          (messages.first as Map<String, Object?>)['content']! as String;
      final String user =
          (messages.last as Map<String, Object?>)['content']! as String;
      expect(
        '$system\n$user',
        contains('"concepts"'),
        reason:
            'маркер JSON-схемы скелета в системном или пользовательском тексте',
      );
      expect(user, contains('Скольжение ротора'));
    },
  );

  test('невалидный JSON — fail-open: пустой скелет без исключения', () async {
    final FakeGenerationTransport transport = FakeGenerationTransport(
      response: openAiResponse('not json'),
    );

    final ConceptSkeleton skeleton = await callerFor(transport)
        .buildSkeleton(unitId: 'u1', material: 'Материал юнита.');

    expect(skeleton.isEmpty, isTrue);
    expect(skeleton.concepts, isEmpty);
  });

  test(
    'неизвестный kind, пустой и слишком длинный text отбрасываются',
    () async {
      final FakeGenerationTransport transport = FakeGenerationTransport(
        response: openAiResponse(
          conceptsJson(<Map<String, Object?>>[
            <String, Object?>{
              'id': 'c1',
              'text': 'виды потерь',
              'kind': 'classification',
            },
            <String, Object?>{
              'id': 'c2',
              'text': 'формула КПД',
              'kind': 'unknown_kind',
            },
            <String, Object?>{'id': 'c3', 'text': '  ', 'kind': 'definition'},
            <String, Object?>{
              'id': 'c4',
              'text': 'я' * 130,
              'kind': 'definition',
            },
          ]),
        ),
      );

      final ConceptSkeleton skeleton = await callerFor(transport)
          .buildSkeleton(unitId: 'u1', material: 'Материал юнита.');

      expect(skeleton.concepts, hasLength(1));
      expect(skeleton.concepts.single.id, 'c1');
      expect(skeleton.concepts.single.text, 'виды потерь');
    },
  );

  test('audit: вызов скелета пишется стадией skeleton', () async {
    final List<String> lines = <String>[];
    final GenerationAuditLog audit = GenerationAuditLog(onLine: lines.add);
    final FakeGenerationTransport transport = FakeGenerationTransport(
      response: openAiResponse(
        conceptsJson(<Map<String, Object?>>[
          <String, Object?>{
            'id': 'c1',
            'text': 'виды потерь',
            'kind': 'classification',
          },
        ]),
      ),
    );

    await callerFor(
      transport,
      audit: audit,
    ).buildSkeleton(unitId: 'u1', material: 'Материал юнита.');

    expect(
      audit.entries.map((GenerationAuditEntry entry) => entry.stage),
      contains('skeleton'),
    );
    audit.dispose();
  });
}
