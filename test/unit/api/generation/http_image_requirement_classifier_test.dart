import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';

import 'package:cardflow/api/generation/http_image_requirement_classifier.dart';
import 'package:cardflow/domain/generation/card_image_kind.dart';
import 'package:cardflow/domain/generation/generation_error.dart';
import 'package:cardflow/domain/generation/images/image_stage_models.dart';
import 'package:cardflow/domain/generation/provider_account.dart';
import 'package:cardflow/domain/generation/provider_protocol.dart';

import '../../../helpers/generation_fakes.dart';

/// P8, шаг 4: HTTP-классификатор `image_required` на существующих адаптерах.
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

  HttpImageRequirementClassifier classifierWith(Map<String, Object?> response) {
    return HttpImageRequirementClassifier(
      transport: FakeGenerationTransport(response: response),
      apiKeyStore: FakeApiKeyStore(<String, String>{'acc-1': 'test-key'}),
    );
  }

  test('разбирает решения: true с запросом, false без запроса', () async {
    final List<ImageRequirement> result = await classifierWith(
      providerPayload(<String, Object?>{
        'decisions': <Object?>[
          <String, Object?>{
            'index': 0,
            'image_needed': true,
            'reason': 'Прибор узнаваем по внешнему виду.',
            'query': 'vernier caliper measuring instrument',
            'fallback_query': 'vernier caliper',
            'kind': 'photo',
          },
          <String, Object?>{
            'index': 1,
            'image_needed': false,
            'reason': 'Абстрактный термин.',
            'query': null,
            'fallback_query': null,
            'kind': 'photo',
          },
        ],
      }),
    ).classify(cards, account: account);

    expect(result, hasLength(2));
    expect(result[0].imageRequired, isTrue);
    expect(result[0].query, 'vernier caliper measuring instrument');
    expect(result[0].fallbackQuery, 'vernier caliper');
    expect(result[0].kind, GeneratedCardImageKind.photo);
    expect(result[1].imageRequired, isFalse);
    expect(result[1].query, isNull);
  });

  test('неверное число решений — invalidResponse', () async {
    expect(
      () => classifierWith(
        providerPayload(<String, Object?>{
          'decisions': <Object?>[
            <String, Object?>{
              'index': 0,
              'image_needed': false,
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

  test('не по схеме (нет kind) — invalidResponse', () async {
    expect(
      () => classifierWith(
        providerPayload(<String, Object?>{
          'decisions': <Object?>[
            <String, Object?>{
              'index': 0,
              'image_needed': false,
              'reason': null,
              'query': null,
              'fallback_query': null,
            },
            <String, Object?>{
              'index': 1,
              'image_needed': false,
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
}
