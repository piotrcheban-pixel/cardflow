import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';

import 'package:cardflow/api/generation/http_card_critic.dart';
import 'package:cardflow/domain/generation/acceptance/critic_stage.dart';
import 'package:cardflow/domain/generation/generation_error.dart';

import '../../../helpers/generation_fakes.dart';

Map<String, Object?> openAiResponse(String content) => <String, Object?>{
  'choices': <Object?>[
    <String, Object?>{
      'message': <String, Object?>{'content': content},
      'finish_reason': 'stop',
    },
  ],
  'usage': <String, Object?>{
    'prompt_tokens': 120,
    'completion_tokens': 40,
    'total_tokens': 160,
  },
};

CriticBatchRequest requestOf() => const CriticBatchRequest(
  cards: <CriticCardInput>[
    CriticCardInput(
      id: 'c0',
      front: 'Что такое скольжение?',
      back: 'Отношение разности частот.',
      sourceExcerpt: 'Скольжение ротора',
    ),
    CriticCardInput(
      id: 'c1',
      front: 'Как определяется КПД?',
      back: 'Отношением мощностей.',
      sourceExcerpt: 'КПД двигателя',
    ),
  ],
  unitText: 'Скольжение ротора и КПД двигателя — важные величины.',
  coverageBlock: '<element kind="definition">…</element>',
);

String verdictsJson({bool missingSecond = false}) =>
    jsonEncode(<String, Object?>{
      'items': <Object?>[
        <String, Object?>{
          'id': 'c0',
          'relevance': 5,
          'grounding': 4,
          'educational': 5,
          'question': 4,
          'answer': 5,
          'clarity': 4,
          'verdict': 'ok',
          'reason': 'other',
          'fix_hint': '',
        },
        if (!missingSecond)
          <String, Object?>{
            'id': 'c1',
            'relevance': 2,
            'grounding': 2,
            'educational': 3,
            'question': 2,
            'answer': 2,
            'clarity': 3,
            'verdict': 'drop',
            'reason': 'not_grounded',
            'fix_hint': '',
          },
      ],
    });

HttpCardCritic criticFor(FakeGenerationTransport transport) => HttpCardCritic(
  transport: transport,
  apiKeyStore: FakeApiKeyStore(<String, String>{'openai': 'sk-test'}),
  account: testProviderAccount(presetId: 'openai', modelId: 'gpt-4o-mini'),
);

void main() {
  test(
    'критик: temperature 0, карточки в запросе, вердикты и токены',
    () async {
      final FakeGenerationTransport transport = FakeGenerationTransport(
        response: openAiResponse(verdictsJson()),
      );
      final CriticBatchResult result = await criticFor(transport)
          .evaluate(requestOf());

      expect(result.items, hasLength(2));
      expect(result.items.first.verdict, CriticVerdict.ok);
      expect(result.items.last.verdict, CriticVerdict.drop);
      expect(result.items.last.reason, CriticReason.notGrounded);
      expect(result.promptTokens, 120);
      expect(result.completionTokens, 40);

      expect(transport.requests, hasLength(1));
      final Map<String, Object?> body = transport.requests.single.body;
      expect(body['temperature'], 0);
      final Map<String, Object?> user =
          (body['messages']! as List<Object?>).last as Map<String, Object?>;
      final String content = user['content']! as String;
      expect(content, contains('<unit>'));
      expect(content, contains('<card id="c0">'));
      expect(content, contains('<card id="c1">'));
    },
  );

  test(
    'критик: пропущенная карточка — invalidResponse для fail-open',
    () async {
      final FakeGenerationTransport transport = FakeGenerationTransport(
        response: openAiResponse(verdictsJson(missingSecond: true)),
      );

      await expectLater(
        criticFor(transport).evaluate(requestOf()),
        throwsA(
          isA<GenerationException>().having(
            (GenerationException error) => error.code,
            'code',
            GenerationErrorCode.invalidResponse,
          ),
        ),
      );
    },
  );
}
