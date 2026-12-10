import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';

import 'package:tezo/api/generation/http_image_strategy_classifier.dart';
import 'package:tezo/domain/generation/generation_error.dart';
import 'package:tezo/domain/generation/images/image_stage_models.dart';
import 'package:tezo/domain/generation/images/image_strategy.dart';
import 'package:tezo/domain/generation/provider_account.dart';
import 'package:tezo/domain/generation/provider_protocol.dart';

import '../../../helpers/generation_fakes.dart';

/// P8.1: HTTP-классификатор стратегий `concrete | abstract | none`.
void main() {
  const ProviderAccount account = ProviderAccount(
    id: 'acc-1',
    label: 'OpenAI',
    protocol: ProviderProtocol.openai,
    baseUrl: 'https://api.openai.com/v1',
    modelId: 'gpt-4o',
  );

  final List<ImageClassifyCard> cards = <ImageClassifyCard>[
    const ImageClassifyCard(
      key: '0',
      front: 'Какой прибор измеряет диаметр детали?',
      back: 'Штангенциркуль.',
      tags: <String>['приборы'],
      cardType: 'basic',
    ),
    const ImageClassifyCard(
      key: '1',
      front: 'Что такое интерливинг?',
      back: 'Перемешивание карточек разных тем.',
      tags: <String>['термины'],
      cardType: 'basic',
    ),
    const ImageClassifyCard(
      key: '2',
      front: 'В каком году вышел стандарт?',
      back: 'В 2012 году.',
      tags: <String>['даты'],
      cardType: 'basic',
    ),
  ];

  Map<String, Object?> providerPayload(Object? decisions) => <String, Object?>{
    'choices': <Object?>[
      <String, Object?>{
        'message': <String, Object?>{
          'role': 'assistant',
          'content': jsonEncode(decisions),
        },
        'finish_reason': 'stop',
      },
    ],
    'usage': <String, Object?>{
      'prompt_tokens': 100,
      'completion_tokens': 50,
      'total_tokens': 150,
    },
  };

  HttpImageStrategyClassifier classifierWith(Map<String, Object?> response) {
    return HttpImageStrategyClassifier(
      transport: FakeGenerationTransport(response: response),
      apiKeyStore: FakeApiKeyStore(<String, String>{'acc-1': 'test-key'}),
    );
  }

  test('concrete/abstract/none: стратегии и запросы', () async {
    final List<ImageStrategyDecision> result = await classifierWith(
      providerPayload(<String, Object?>{
        'decisions': <Object?>[
          <String, Object?>{
            'index': 0,
            'image_strategy': 'concrete',
            'reason': 'Прибор узнаваем по внешнему виду.',
            'query': 'vernier caliper measuring instrument',
            'fallback_query': 'vernier caliper',
            'kind': 'photo',
          },
          <String, Object?>{
            'index': 1,
            'image_strategy': 'abstract',
            'reason': 'Схема помогает запомнить смысл.',
            'query': 'interleaving study diagram',
            'fallback_query': 'interleaving learning',
            'kind': 'illustration',
          },
          <String, Object?>{
            'index': 2,
            'image_strategy': 'none',
            'reason': 'Простая дата, картинка отвлекает.',
            'query': null,
            'fallback_query': null,
            'kind': 'photo',
          },
        ],
      }),
    ).classify(cards, account: account);

    expect(result, hasLength(3));
    expect(result[0].strategy, ImageStrategy.concrete);
    expect(result[0].query, 'vernier caliper measuring instrument');
    expect(result[1].strategy, ImageStrategy.abstract);
    expect(result[1].kind.wireName, 'illustration');
    expect(result[2].strategy, ImageStrategy.none);
    expect(result[2].query, isNull);
  });

  test('батч не с нуля: index ответа совпадает с ключом входа', () async {
    // P8-стадия режет 50 карточек на батчи по 20: второй батч несёт ключи
    // 20..39, и модель обязана вернуть эти же index (промпт: «index совпадает
    // с index во входе»). Парсер не должен считать их выходом за границы.
    final List<ImageClassifyCard> secondBatch = <ImageClassifyCard>[
      const ImageClassifyCard(
        key: '20',
        front: 'Вопрос двадцать?',
        back: 'Ответ.',
        tags: <String>['тест'],
        cardType: 'basic',
      ),
      const ImageClassifyCard(
        key: '21',
        front: 'Вопрос двадцать один?',
        back: 'Ответ.',
        tags: <String>['тест'],
        cardType: 'basic',
      ),
    ];
    final List<ImageStrategyDecision> result = await classifierWith(
      providerPayload(<String, Object?>{
        'decisions': <Object?>[
          <String, Object?>{
            'index': 20,
            'image_strategy': 'concrete',
            'reason': 'Объект.',
            'query': 'study lamp device',
            'fallback_query': 'study lamp',
            'kind': 'photo',
          },
          <String, Object?>{
            'index': 21,
            'image_strategy': 'none',
            'reason': 'Простой факт.',
            'query': null,
            'fallback_query': null,
            'kind': 'photo',
          },
        ],
      }),
    ).classify(secondBatch, account: account);

    expect(result, hasLength(2));
    expect(result[0].strategy, ImageStrategy.concrete);
    expect(result[1].strategy, ImageStrategy.none);
  });

  test('неизвестная стратегия — invalidResponse (валидатор enum)', () async {
    expect(
      () => classifierWith(
        providerPayload(<String, Object?>{
          'decisions': <Object?>[
            <String, Object?>{
              'index': 0,
              'image_strategy': 'maybe',
              'reason': null,
              'query': null,
              'fallback_query': null,
              'kind': 'photo',
            },
            <String, Object?>{
              'index': 1,
              'image_strategy': 'none',
              'reason': null,
              'query': null,
              'fallback_query': null,
              'kind': 'photo',
            },
            <String, Object?>{
              'index': 2,
              'image_strategy': 'none',
              'reason': null,
              'query': null,
              'fallback_query': null,
              'kind': 'photo',
            },
          ],
        }),
      ).classify(cards, account: account),
      throwsA(isA<GenerationException>()),
    );
  });

  test('неверное число решений — invalidResponse', () async {
    expect(
      () => classifierWith(
        providerPayload(<String, Object?>{
          'decisions': <Object?>[
            <String, Object?>{
              'index': 0,
              'image_strategy': 'none',
              'reason': null,
              'query': null,
              'fallback_query': null,
              'kind': 'photo',
            },
          ],
        }),
      ).classify(cards, account: account),
      throwsA(
        isA<GenerationException>().having(
          (GenerationException error) => error.code,
          'code',
          GenerationErrorCode.invalidResponse,
        ),
      ),
    );
  });

  // S3-A2: классификатор стратегии — короткое решение по каждой карточке;
  // рассуждение ему не нужно. Режим передаётся явно `disabled`.
  test('классификатор: reasoning disabled в теле запроса', () async {
    final FakeGenerationTransport transport = FakeGenerationTransport(
      response: providerPayload(<String, Object?>{
        'decisions': <Object?>[
          for (var index = 0; index < 3; index++)
            <String, Object?>{
              'index': index,
              'image_strategy': 'none',
              'reason': null,
              'query': null,
              'fallback_query': null,
              'kind': 'photo',
            },
        ],
      }),
    );
    final HttpImageStrategyClassifier classifier = HttpImageStrategyClassifier(
      transport: transport,
      apiKeyStore: FakeApiKeyStore(<String, String>{'deepseek': 'sk-test'}),
    );

    await classifier.classify(
      cards,
      account: testProviderAccount(modelId: 'deepseek-flash'),
    );

    final Map<String, Object?> body = transport.requests.single.body;
    expect(body['thinking'], <String, Object?>{'type': 'disabled'});
    expect(body.containsKey('reasoning_effort'), isFalse);
  });
}
