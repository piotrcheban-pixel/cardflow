import 'package:flutter_test/flutter_test.dart';

import 'package:tezo/api/generation/provider_schema.dart';
import 'package:tezo/api/providers/generation_provider_adapter.dart';
import 'package:tezo/api/providers/openai_compatible_adapter.dart';
import 'package:tezo/domain/generation/generation_error.dart';
import 'package:tezo/domain/generation/generation_provider.dart';
import 'package:tezo/domain/generation/generation_result.dart';
import 'package:tezo/domain/generation/reasoning_mode.dart';

/// Адаптер OpenAI-совместимого сервера (ADR-013): копия логики OpenAI,
/// но endpoint, модель и необязательный ключ — из настроек.
void main() {
  const adapter = OpenAiCompatibleAdapter();

  ProviderRequest build({
    String apiKey = 'test-key',
    String baseUrl = 'http://localhost:11434/v1',
    bool strictSchema = true,
    bool sendMaxTokens = true,
    int maxOutputTokens = 4096,
    ReasoningMode reasoning = ReasoningMode.providerDefault,
  }) {
    return adapter.buildRequest(
      apiKey: apiKey,
      model: 'local-model',
      systemPrompt: 'СИСТЕМНЫЙ ПРОМПТ',
      userContent: 'ПОЛЬЗОВАТЕЛЬСКИЙ ТЕКСТ',
      maxOutputTokens: maxOutputTokens,
      baseUrl: baseUrl,
      strictSchema: strictSchema,
      sendMaxTokens: sendMaxTokens,
      reasoning: reasoning,
    );
  }

  Matcher throwsGeneration(GenerationErrorCode code) => throwsA(
    isA<GenerationException>().having(
      (exception) => exception.code,
      'code',
      code,
    ),
  );

  group('buildRequest', () {
    test('provider = openaiCompatible, endpoint из base_url', () {
      expect(adapter.provider, GenerationProvider.openaiCompatible);
      expect(
        build(baseUrl: 'https://api.deepseek.com').uri.toString(),
        'https://api.deepseek.com/chat/completions',
      );
      expect(
        build().uri.toString(),
        'http://localhost:11434/v1/chat/completions',
      );
    });

    test('ключ опционален: пустой → нет Authorization', () {
      for (final key in <String>['', '   ']) {
        final request = build(apiKey: key);
        expect(
          request.headers.containsKey('Authorization'),
          isFalse,
          reason: 'key="$key"',
        );
        expect(request.headers['Content-Type'], 'application/json');
      }
      expect(
        build(apiKey: ' test-key ').headers['Authorization'],
        'Bearer test-key',
      );
    });

    test('body как у OpenAI: model, system+user, strict json_schema', () {
      final request = build();
      expect(request.body['model'], 'local-model');
      final messages = request.body['messages']! as List<Object?>;
      expect(messages, hasLength(2));
      expect((messages[0]! as Map<String, Object?>)['role'], 'system');
      expect(
        (messages[0]! as Map<String, Object?>)['content'],
        'СИСТЕМНЫЙ ПРОМПТ',
      );
      expect((messages[1]! as Map<String, Object?>)['role'], 'user');
      final format = request.body['response_format']! as Map<String, Object?>;
      expect(format['type'], 'json_schema');
      final strict = format['json_schema']! as Map<String, Object?>;
      expect(strict['name'], 'cards_response');
      expect(strict['strict'], isTrue);
      expect(strict['schema'], openAiStrictCardSchema());
    });

    test('max_tokens передаётся: серверный дефолт DeepSeek (4096) мал', () {
      expect(build().body['max_tokens'], 4096);
      expect(build(maxOutputTokens: 8192).body['max_tokens'], 8192);
    });

    // S2-R3-1: Thinking Mode у DeepSeek включён API по умолчанию и забирает
    // ~70 % счёта; выключается только явным полем запроса.
    test('thinking: disabled → {"type":"disabled"}, default → поля нет', () {
      expect(
        build(reasoning: ReasoningMode.disabled).body['thinking'],
        <String, Object?>{'type': 'disabled'},
      );
      expect(
        build().body.containsKey('thinking'),
        isFalse,
        reason: 'providerDefault не передаёт поле — поведение API по умолчанию',
      );
      // Лестница совместимости (ADR-021) снимает response_format/max_tokens,
      // но выключение рассуждения обязано остаться во всех ступенях.
      expect(
        build(
          strictSchema: false,
          sendMaxTokens: false,
          reasoning: ReasoningMode.disabled,
        ).body['thinking'],
        <String, Object?>{'type': 'disabled'},
      );
    });

    // S3-A2: гибридный режим — первый запрос юнита с Thinking включён, но на
    // низком усилии; доборы выключают рассуждение совсем.
    test('lowEffort: thinking.enabled + reasoning_effort low', () {
      final request = build(reasoning: ReasoningMode.lowEffort);
      expect(request.body['thinking'], <String, Object?>{'type': 'enabled'});
      expect(request.body['reasoning_effort'], 'low');
      expect(
        ReasoningMode.lowEffort.wireName,
        'low',
        reason: 'wire-имя режима в JSON аккаунта',
      );
      // providerDefault по-прежнему не передаёт ни одного из полей.
      final defaultRequest = build();
      expect(defaultRequest.body.containsKey('thinking'), isFalse);
      expect(defaultRequest.body.containsKey('reasoning_effort'), isFalse);
    });

    test('fallback без strict: response_format отсутствует, max_tokens нет '
        'только при sendMaxTokens=false', () {
      final withBudget = build(strictSchema: false);
      expect(withBudget.body.containsKey('response_format'), isFalse);
      expect(withBudget.body['max_tokens'], 4096);
      expect(withBudget.body['model'], 'local-model');
      expect(withBudget.body['messages'], hasLength(2));

      final plain = build(strictSchema: false, sendMaxTokens: false);
      expect(plain.body.containsKey('max_tokens'), isFalse);
      expect(plain.body.containsKey('response_format'), isFalse);
    });

    test('некорректный base_url → ArgumentError, запрос не строится', () {
      for (final baseUrl in <String>['', 'ftp://x', 'https://user:pass@x']) {
        expect(
          () => build(baseUrl: baseUrl),
          throwsArgumentError,
          reason: baseUrl,
        );
      }
    });
  });

  group('parseResponse', () {
    test('content → cardsJson, usage', () {
      final response = adapter.parseResponse(<String, Object?>{
        'choices': <Object?>[
          <String, Object?>{
            'message': <String, Object?>{
              'role': 'assistant',
              'content': '{"cards":[]}',
            },
            'finish_reason': 'stop',
          },
        ],
        'usage': <String, Object?>{
          'prompt_tokens': 11,
          'completion_tokens': 22,
          'total_tokens': 33,
        },
      });
      expect(response.cardsJson, '{"cards":[]}');
      expect(response.usage.totalTokens, 33);
    });

    test('refusal → refused; length → truncated-ответ, не исключение', () {
      expect(
        () => adapter.parseResponse(<String, Object?>{
          'choices': <Object?>[
            <String, Object?>{
              'message': <String, Object?>{
                'content': null,
                'refusal': 'Не могу помочь',
              },
              'finish_reason': 'stop',
            },
          ],
        }),
        throwsGeneration(GenerationErrorCode.refused),
      );
      // TASK 04: обрыв по лимиту вывода больше не выбрасывает уже полученные
      // карточки — сервис спасает полные карточки из прерванного JSON.
      final response = adapter.parseResponse(<String, Object?>{
        'choices': <Object?>[
          <String, Object?>{
            'message': <String, Object?>{'content': '{"cards":['},
            'finish_reason': 'length',
          },
        ],
      });
      expect(response.truncated, isTrue);
      expect(response.cardsJson, '{"cards":[');
      // Без контента спасать нечего — остаётся доменная ошибка восстановления.
      expect(
        () => adapter.parseResponse(<String, Object?>{
          'choices': <Object?>[
            <String, Object?>{
              'message': <String, Object?>{'content': null},
              'finish_reason': 'length',
            },
          ],
        }),
        throwsGeneration(GenerationErrorCode.truncated),
      );
    });

    test('пустой/отсутствующий content → emptyResponse', () {
      for (final content in <Object?>[null, '', '   ']) {
        expect(
          () => adapter.parseResponse(<String, Object?>{
            'choices': <Object?>[
              <String, Object?>{
                'message': <String, Object?>{'content': content},
                'finish_reason': 'stop',
              },
            ],
          }),
          throwsGeneration(GenerationErrorCode.emptyResponse),
          reason: 'content=$content',
        );
      }
    });

    test('битый envelope → invalidResponse', () {
      for (final payload in <Map<String, Object?>>[
        <String, Object?>{},
        <String, Object?>{'choices': <Object?>[]},
        <String, Object?>{'choices': 'нет'},
        <String, Object?>{
          'choices': <Object?>[
            <String, Object?>{'message': 'нет'},
          ],
        },
      ]) {
        expect(
          () => adapter.parseResponse(payload),
          throwsGeneration(GenerationErrorCode.invalidResponse),
          reason: 'payload=$payload',
        );
      }
    });
  });

  // COST_PLAN §5 K1 («кэш видим»): DeepSeek сообщает usage.prompt_cache_hit_tokens /
  // prompt_cache_miss_tokens; адаптер обязан отдать их в TokenUsage, а hit-токены
  // ВХОДЯТ в promptTokens, не складываются с ним.
  group('cache usage', () {
    ProviderRawResponse parse(Map<String, Object?> usage) {
      return adapter.parseResponse(<String, Object?>{
        'choices': <Object?>[
          <String, Object?>{
            'message': <String, Object?>{'content': '{"cards":[]}'},
            'finish_reason': 'stop',
          },
        ],
        'usage': usage,
      });
    }

    test('(а) prompt_cache_hit/miss → cacheHitTokens/cacheMissTokens', () {
      final usage = parse(<String, Object?>{
        'prompt_tokens': 25000,
        'completion_tokens': 900,
        'prompt_cache_hit_tokens': 20000,
        'prompt_cache_miss_tokens': 5000,
      }).usage;
      expect(usage.promptTokens, 25000);
      expect(usage.completionTokens, 900);
      expect(usage.cacheHitTokens, 20000);
      expect(usage.cacheMissTokens, 5000);
      // K1: hit входят в promptTokens, а не прибавляются к нему.
      expect(usage.cacheHitTokens! + usage.cacheMissTokens!, 25000);
    });

    test('(б) usage без cache-полей → оба null (обратная совместимость)', () {
      final usage = parse(<String, Object?>{
        'prompt_tokens': 11,
        'completion_tokens': 22,
        'total_tokens': 33,
      }).usage;
      expect(usage.cacheHitTokens, isNull);
      expect(usage.cacheMissTokens, isNull);
      expect(usage.promptTokens, 11);
    });

    test('(в) cache-поля без prompt_tokens → promptTokens = hit + miss', () {
      final usage = parse(<String, Object?>{
        'completion_tokens': 7,
        'prompt_cache_hit_tokens': 8000,
        'prompt_cache_miss_tokens': 1000,
      }).usage;
      expect(usage.cacheHitTokens, 8000);
      expect(usage.cacheMissTokens, 1000);
      // K1: fallback только при отсутствии prompt_tokens, не поверх него.
      expect(usage.promptTokens, 9000);
    });

    // F3 из W1.1-T: без cache-полей в == два разных кэша сравнялись бы равными.
    test('(г) cache-поля входят в ==, hashCode и toString', () {
      const TokenUsage hit = TokenUsage(
        promptTokens: 9000,
        cacheHitTokens: 8000,
        cacheMissTokens: 1000,
      );
      const TokenUsage allMiss = TokenUsage(
        promptTokens: 9000,
        cacheHitTokens: 0,
        cacheMissTokens: 9000,
      );
      expect(hit, isNot(allMiss));
      final TokenUsage same = TokenUsage(
        promptTokens: 9000,
        cacheHitTokens: 8000,
        cacheMissTokens: 1000,
      );
      expect(hit, same);
      expect(hit.hashCode, same.hashCode);
      expect(hit.toString(), contains('cacheHit: 8000'));
      expect(hit.toString(), contains('cacheMiss: 1000'));
    });
  });

  // S2-R3-1: рассуждение оплачивается по цене ответа (¥4/1M), и без поля в
  // `TokenUsage` «сколько стоило думать» не видно ни в отчёте, ни в стенде.
  group('reasoning usage', () {
    ProviderRawResponse parse(Map<String, Object?> usage) {
      return adapter.parseResponse(<String, Object?>{
        'choices': <Object?>[
          <String, Object?>{
            'message': <String, Object?>{'content': '{"cards":[]}'},
            'finish_reason': 'stop',
          },
        ],
        'usage': usage,
      });
    }

    test('completion_tokens_details.reasoning_tokens → reasoningTokens', () {
      final TokenUsage usage = parse(<String, Object?>{
        'prompt_tokens': 25000,
        'completion_tokens': 2507,
        'total_tokens': 27507,
        'completion_tokens_details': <String, Object?>{
          'reasoning_tokens': 1443,
        },
      }).usage;
      expect(usage.reasoningTokens, 1443);
      expect(
        usage.completionTokens,
        2507,
        reason: 'reasoning входит в completion_tokens, не прибавляется',
      );
    });

    test('fallback на плоское usage.reasoning_tokens; нет данных → null', () {
      expect(
        parse(<String, Object?>{
          'completion_tokens': 100,
          'reasoning_tokens': 60,
        }).usage.reasoningTokens,
        60,
      );
      expect(
        parse(<String, Object?>{'completion_tokens': 5}).usage.reasoningTokens,
        isNull,
      );
    });

    test('reasoningTokens входит в ==, hashCode и toString', () {
      const TokenUsage withReasoning = TokenUsage(
        completionTokens: 100,
        reasoningTokens: 60,
      );
      const TokenUsage without = TokenUsage(completionTokens: 100);
      expect(withReasoning, isNot(without));
      expect(
        withReasoning,
        const TokenUsage(completionTokens: 100, reasoningTokens: 60),
      );
      expect(
        withReasoning.hashCode,
        const TokenUsage(completionTokens: 100, reasoningTokens: 60).hashCode,
      );
      expect(withReasoning.toString(), contains('reasoning: 60'));
    });
  });
}
