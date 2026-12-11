import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';

import 'package:tezo/api/generation/http_card_critic.dart';
import 'package:tezo/domain/generation/acceptance/critic_stage.dart';
import 'package:tezo/domain/generation/generation_error.dart';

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

/// Компактный ответ `critic-v4`: только отклонённые карточки.
String rejectedJson(
  List<Map<String, Object?>> rejected, {
  bool withRejected = true,
}) => jsonEncode(<String, Object?>{if (withRejected) 'rejected': rejected});

HttpCardCritic criticFor(FakeGenerationTransport transport) => HttpCardCritic(
  transport: transport,
  apiKeyStore: FakeApiKeyStore(<String, String>{'openai': 'sk-test'}),
  account: testProviderAccount(presetId: 'openai', modelId: 'gpt-4o-mini'),
);

void main() {
  test(
    'компактный ответ: отклонённые карточки и reason → домен, temperature 0',
    () async {
      final FakeGenerationTransport transport = FakeGenerationTransport(
        response: openAiResponse(
          rejectedJson(<Map<String, Object?>>[
            <String, Object?>{'id': 'c1', 'reason': 'wrongAnswer'},
          ]),
        ),
      );
      final CriticBatchResult result = await criticFor(transport)
          .evaluate(requestOf());

      expect(result.items, hasLength(1), reason: 'успешная c0 не в ответе');
      expect(result.items.single.id, 'c1');
      expect(result.items.single.verdict, CriticVerdict.drop);
      expect(result.items.single.reason, CriticReason.notGrounded);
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

  test('пустой rejected — все карточки приняты (items пуст)', () async {
    final FakeGenerationTransport transport = FakeGenerationTransport(
      response: openAiResponse(rejectedJson(const <Map<String, Object?>>[])),
    );

    final CriticBatchResult result = await criticFor(transport)
        .evaluate(requestOf());

    expect(result.items, isEmpty);
    expect(result.promptTokens, 120);
  });

  test('неизвестный id игнорируется, дубль id — первое вхождение', () async {
    final FakeGenerationTransport transport = FakeGenerationTransport(
      response: openAiResponse(
        rejectedJson(<Map<String, Object?>>[
          <String, Object?>{'id': 'zz9', 'reason': 'duplicate'},
          <String, Object?>{'id': 'c1', 'reason': 'notFromSource'},
          <String, Object?>{'id': 'c1', 'reason': 'wrongAnswer'},
        ]),
      ),
    );

    final CriticBatchResult result = await criticFor(transport)
        .evaluate(requestOf());

    expect(
      result.items,
      hasLength(1),
      reason: 'чужой id не отклоняет карточку',
    );
    expect(result.items.single.id, 'c1');
    expect(result.items.single.reason, CriticReason.irrelevant);
  });

  test('все пять кодов сопоставлены доменным причинам', () async {
    const Map<String, CriticReason> expected = <String, CriticReason>{
      'notEducational': CriticReason.notEducational,
      'duplicate': CriticReason.duplicate,
      'wrongAnswer': CriticReason.notGrounded,
      'tooVague': CriticReason.unclear,
      'notFromSource': CriticReason.irrelevant,
    };
    for (final MapEntry<String, CriticReason> entry in expected.entries) {
      final FakeGenerationTransport transport = FakeGenerationTransport(
        response: openAiResponse(
          rejectedJson(<Map<String, Object?>>[
            <String, Object?>{'id': 'c0', 'reason': entry.key},
          ]),
        ),
      );
      final CriticBatchResult result = await criticFor(transport)
          .evaluate(requestOf());
      expect(result.items.single.reason, entry.value, reason: entry.key);
    }
  });

  test('невалидный JSON — invalidResponse (стадия делает fail-open)', () async {
    final FakeGenerationTransport transport = FakeGenerationTransport(
      response: openAiResponse('это не JSON'),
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
  });

  test('нет поля rejected — invalidResponse', () async {
    final FakeGenerationTransport transport = FakeGenerationTransport(
      response: openAiResponse(
        rejectedJson(const <Map<String, Object?>>[], withRejected: false),
      ),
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
  });

  test('неизвестный reason — invalidResponse, а не молчаливый drop', () async {
    final FakeGenerationTransport transport = FakeGenerationTransport(
      response: openAiResponse(
        rejectedJson(<Map<String, Object?>>[
          <String, Object?>{'id': 'c1', 'reason': 'badVibes'},
        ]),
      ),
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
  });

  // S3-A2/A3: критик не рассуждает (классификация по готовым карточкам), а
  // ответ компактный: 40 карточек помещаются в ~400 токенов, 8192 не нужен.
  test('критик: reasoning disabled, temperature 0, max_tokens 2000', () async {
    final FakeGenerationTransport transport = FakeGenerationTransport(
      response: openAiResponse(rejectedJson(const <Map<String, Object?>>[])),
    );
    final HttpCardCritic critic = HttpCardCritic(
      transport: transport,
      apiKeyStore: FakeApiKeyStore(<String, String>{'deepseek': 'sk-test'}),
      account: testProviderAccount(modelId: 'deepseek-flash'),
    );

    await critic.evaluate(requestOf());

    final Map<String, Object?> body = transport.requests.single.body;
    expect(body['temperature'], 0);
    expect(body['thinking'], <String, Object?>{'type': 'disabled'});
    expect(body.containsKey('reasoning_effort'), isFalse);
    expect(body['max_tokens'], 2000);
  });
}
