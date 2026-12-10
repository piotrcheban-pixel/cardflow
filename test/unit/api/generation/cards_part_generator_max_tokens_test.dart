import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:tezo/api/generation/cards_part_generator.dart';
import 'package:tezo/api/generation/payload_card_caller.dart';
import 'package:tezo/domain/generation/generated_card.dart';
import 'package:tezo/domain/generation/generation_error.dart';
import 'package:tezo/domain/generation/generation_planning_config.dart';
import 'package:tezo/domain/generation/generation_provider.dart';
import 'package:tezo/domain/generation/generation_request.dart';
import 'package:tezo/domain/generation/generation_result.dart';
import 'package:tezo/domain/generation/provider_account.dart';
import 'package:tezo/domain/generation/provider_preset.dart';
import 'package:tezo/domain/generation/provider_protocol.dart';
import 'package:tezo/domain/generation/reasoning_mode.dart';

/// S2-R3-2: `max_tokens` — калибровка ×1,2 + резерв, ретрай с эскалацией.
///
/// До правки: `700·N + 2048`, повтор — сразу `32768` мимо лимита аккаунта.
/// Живой прогон (S2-R3-plan §4.1): 10,3 % ответов упирались в `max_tokens`,
/// потому что рассуждение не входило в оценку; повтор по 32 768 стоил до ¥0,13
/// за инцидент.
void main() {
  ProviderAccount deepseek({String modelId = 'deepseek-flash'}) =>
      ProviderAccount.fromPreset(
        providerPresetById('deepseek')!,
        id: 'deepseek',
        modelId: modelId,
      );

  /// Аккаунт без пресета: режим рассуждения — `providerDefault` (включён).
  ProviderAccount custom({int? maxOutputTokens}) {
    final ProviderAccount account = ProviderAccount(
      id: 'custom',
      label: 'Свой сервер',
      protocol: ProviderProtocol.openaiCompletions,
      baseUrl: 'http://localhost:1234/v1',
      modelId: 'qwen2.5',
    );
    return maxOutputTokens == null
        ? account
        : account.copyWith(maxOutputTokens: maxOutputTokens);
  }

  ProviderAccount limited(ProviderAccount account, int limit) =>
      account.copyWith(maxOutputTokens: limit);

  CardsPartGenerator generatorFor(
    ProviderAccount account, {
    PayloadCardCaller? caller,
    int outputTokensPerCard = kRoundDefaultOutputTokensPerCard,
  }) => CardsPartGenerator(
    caller: caller ?? _ScriptedCaller(),
    account: account,
    outputTokensPerCard: outputTokensPerCard,
  );

  group('формула max_tokens (N × 250 × 1,2 + 512 + резерв)', () {
    test('reasoning выключен явно: 1024…8012', () {
      // A6: у каталога DeepSeek снова providerDefault, поэтому ветка «без
      // резерва» проверяется явным выбором аккаунта (шов R3-1).
      final CardsPartGenerator generator = generatorFor(
        deepseek().copyWith(reasoning: ReasoningMode.disabled),
      );
      expect(generator.account.effectiveReasoning.isDisabled, isTrue);
      expect(generator.maxOutputTokensFor(1), 1024, reason: 'clamp снизу');
      expect(generator.maxOutputTokensFor(2), 1112);
      expect(generator.maxOutputTokensFor(3), 1412);
      expect(generator.maxOutputTokensFor(5), 2012);
      expect(generator.maxOutputTokensFor(25), 8012);
    });

    test('tpc=192 (сжатие ответа), reasoning выключен: 1024, 1204, 6272', () {
      final CardsPartGenerator generator = generatorFor(
        deepseek().copyWith(reasoning: ReasoningMode.disabled),
        outputTokensPerCard: 192,
      );
      expect(generator.maxOutputTokensFor(1), 1024);
      expect(generator.maxOutputTokensFor(3), 1204);
      expect(generator.maxOutputTokensFor(25), 6272);
    });

    test('reasoning включён по умолчанию (прод-дефолт A6): +4500', () {
      final CardsPartGenerator generator = generatorFor(deepseek());
      expect(generator.account.effectiveReasoning.isDisabled, isFalse);
      expect(generator.maxOutputTokensFor(1), 5312);
      expect(generator.maxOutputTokensFor(25), 12512);
      // Аккаунт без пресета — тот же режим провайдера по умолчанию.
      expect(generatorFor(custom()).maxOutputTokensFor(25), 12512);
    });

    test('лимит аккаунта ограничивает сверху; без лимита — потолок повтора', () {
      final CardsPartGenerator disabled = generatorFor(
        limited(deepseek().copyWith(reasoning: ReasoningMode.disabled), 8192),
      );
      expect(disabled.maxOutputTokensFor(25), 8012);
      expect(disabled.maxOutputTokensFor(200), 8192);
      expect(
        generatorFor(limited(custom(), 8192)).maxOutputTokensFor(25),
        8192,
        reason: '12512 при включённом reasoning срезается лимитом аккаунта',
      );
      // Аккаунт без maxOutputTokens: верхняя граница — kRoundRetryOutputTokens.
      expect(
        generatorFor(deepseek()).maxOutputTokensFor(200),
        lessThanOrEqualTo(kRoundRetryOutputTokens),
      );
      expect(
        generatorFor(custom()).maxOutputTokensFor(200),
        kRoundRetryOutputTokens,
        reason: '35012 оценка — срезается потолком повтора',
      );
    });

    test('инвариант: ≥1024 и ≥4500 при включённом reasoning', () {
      for (final int cards in <int>[1, 2, 5, 25]) {
        final int enabled = generatorFor(custom()).maxOutputTokensFor(cards);
        expect(enabled, greaterThanOrEqualTo(kRoundReasoningFloorTokens));
        expect(
          generatorFor(deepseek()).maxOutputTokensFor(cards),
          greaterThanOrEqualTo(kRoundMinOutputTokens),
        );
      }
    });

    test('константы согласованы с планом (GenerationPlanningConfig)', () {
      const GenerationPlanningConfig planning = GenerationPlanningConfig();
      expect(kRoundOutputReserveTokens, 512);
      expect(kRoundDefaultOutputTokensPerCard, 250);
      expect(kRoundReasoningFloorTokens, 4500);
      expect(
        kRoundDefaultOutputTokensPerCard * 6 ~/ 5,
        planning.tokensPerCard,
        reason: '250 × 1,2 = 300 — та же оценка на карточку, что в плане',
      );
      expect(kRoundReasoningFloorTokens, planning.reasoningReserveTokens);
    });
  });

  group('повтор после обрыва: эскалация вместо 32768', () {
    test('один повтор, ×2 и не выше лимита аккаунта', () async {
      final _ScriptedCaller caller = _ScriptedCaller(failTruncated: 1);
      final CardsPartGenerator generator = generatorFor(
        limited(deepseek().copyWith(reasoning: ReasoningMode.disabled), 4096),
        caller: caller,
      );
      final CardsPartResult result = await generator.generate(
        materialsText: 'Материал',
        coverageBlock: '',
        outline: '',
        limit: 1,
      );
      expect(caller.calls, 2, reason: 'ровно один повтор');
      expect(result.calls, 2);
      final int first = caller.requests[0].maxOutputTokens!;
      final int second = caller.requests[1].maxOutputTokens!;
      expect(first, 1024);
      expect(second, greaterThan(first));
      expect(second, lessThanOrEqualTo(first * 2));
      expect(second, lessThanOrEqualTo(4096));
    });

    test('повтор не уходит в бесконечность (второй обрыв — ошибка)', () async {
      final _ScriptedCaller caller = _ScriptedCaller(failTruncated: 10);
      final CardsPartGenerator generator = generatorFor(
        deepseek(),
        caller: caller,
      );
      await expectLater(
        generator.generate(
          materialsText: 'Материал',
          coverageBlock: '',
          outline: '',
          limit: 2,
        ),
        throwsA(
          isA<GenerationException>().having(
            (GenerationException error) => error.code,
            'code',
            GenerationErrorCode.truncated,
          ),
        ),
      );
      expect(caller.calls, 2, reason: 'не более одного повтора на часть');
    });

    test(
      'обрыв с непустым content: повтора нет, truncated и salvage видны',
      () async {
        final _ScriptedCaller caller = _ScriptedCaller(
          truncatedResult: GenerationResult(
            provider: GenerationProvider.openai,
            model: 'deepseek-flash',
            promptVersion: 'gen-ru-v13',
            cards: const <GeneratedCard>[],
            usage: const TokenUsage(completionTokens: 40),
            truncated: true,
            salvagedCards: 2,
          ),
        );
        final CardsPartResult result =
            await generatorFor(deepseek(), caller: caller).generate(
              materialsText: 'Материал',
              coverageBlock: '',
              outline: '',
              limit: 5,
            );
        expect(caller.calls, 1);
        expect(result.truncated, isTrue);
        expect(result.salvagedCards, 2);
      },
    );
  });
}

/// Фейк модели: заданное число первых вызовов «обрывается» по лимиту вывода,
/// затем отдаёт одну карточку. Запоминает запросы (лимит вывода в них).
class _ScriptedCaller implements PayloadCardCaller {
  _ScriptedCaller({this.failTruncated = 0, this.truncatedResult});

  final int failTruncated;
  final GenerationResult? truncatedResult;
  final List<GenerationRequest> requests = <GenerationRequest>[];
  int calls = 0;

  @override
  String get promptVersion => 'gen-ru-v13';

  @override
  Future<GenerationResult> generate(
    GenerationRequest request, {
    CancelToken? cancelToken,
    CardPayloadSink? payloadSink,
  }) async {
    calls++;
    requests.add(request);
    if (calls <= failTruncated) {
      throw const GenerationException(
        GenerationErrorCode.truncated,
        details: 'fake: упёрлись в max_tokens',
      );
    }
    payloadSink?.call(<Map<String, Object?>>[
      <String, Object?>{
        'front': 'Вопрос',
        'back': 'Ответ',
        'card_type': 'basic',
        'source_excerpt': 'цитата',
      },
    ], null);
    return truncatedResult ??
        GenerationResult(
          provider: GenerationProvider.openai,
          model: request.account.modelId,
          promptVersion: promptVersion,
          cards: const <GeneratedCard>[],
          usage: const TokenUsage(completionTokens: 100),
        );
  }
}
