/// HTTP-реализация классификатора стратегии иллюстрации (P8.1).
///
/// Отдельный LLM-вызов **до** поиска картинок, после приёмки карточек: промпт
/// `image-stage-v2`, схема `imageStageResponseSchema`. Запрос строится тем же
/// `buildRequest` адаптера и отправляется существующим [GenerationTransport]
/// (таймауты, отмена, редактирование логов); ответ нормализуется
/// [ProviderResponseNormalizer] и проверяется по схеме. Промпт карточек и
/// конвейер приёмки не меняются.
library;

import 'package:json_schema/json_schema.dart';

import 'package:tezo/api/generation/cards_batch_engine.dart';
import 'package:tezo/api/generation/cards_json_extractor.dart';
import 'package:tezo/api/generation/image_query_normalizer.dart';
import 'package:tezo/api/generation/provider_result.dart';
import 'package:tezo/api/generation/provider_schema.dart';
import 'package:tezo/api/http/generation_http_client.dart';
import 'package:tezo/api/http/retry_policy.dart';
import 'package:tezo/api/prompts/image_stage_prompt.dart';
import 'package:tezo/api/providers/generation_adapters.dart';
import 'package:tezo/api/providers/generation_provider_adapter.dart';
import 'package:tezo/domain/generation/api_key_store.dart';
import 'package:tezo/domain/generation/card_image_kind.dart';
import 'package:tezo/domain/generation/generation_error.dart';
import 'package:tezo/domain/generation/generation_provider.dart';
import 'package:tezo/domain/generation/images/image_stage_models.dart';
import 'package:tezo/domain/generation/images/image_stage_ports.dart';
import 'package:tezo/domain/generation/images/image_strategy.dart';
import 'package:tezo/domain/generation/provider_account.dart';
import 'package:tezo/domain/generation/provider_protocol.dart';
import 'package:tezo/domain/generation/reasoning_mode.dart';
import 'package:tezo/domain/generation/schema_compat_profile.dart';

/// Схема ответа классификатора под протокол аккаунта.
Map<String, Object?> imageStageSchemaFor(ProviderSchemaFlavor flavor) =>
    projectCardSchema(flavor, canonicalSchema: imageStageResponseSchema);

/// Классификатор стратегии поверх адаптеров и транспорта.
class HttpImageStrategyClassifier implements ImageStrategyClassifier {
  /// Создаёт классификатор.
  HttpImageStrategyClassifier({
    required this.transport,
    required this.apiKeyStore,
    this.adapters = generationAdapters,
    this.normalizer = const ProviderResponseNormalizer(),
    this.extractor = const CardsJsonExtractor(),
    this.maxOutputTokens = 4096,
    RetryPolicy? retryPolicy,
    Future<void> Function(Duration duration)? delay,
    SchemaCompatProfile? compat,
  }) : retryPolicy = retryPolicy ?? RetryPolicy(),
       delay = delay ?? Future<void>.delayed,
       compat = compat ?? SchemaCompatProfile();

  /// Транспорт запросов провайдера.
  final GenerationTransport transport;

  /// Хранилище ключей API по аккаунтам.
  final ApiKeyStore apiKeyStore;

  /// Адаптеры провайдеров.
  final List<GenerationProviderAdapter> adapters;

  /// Нормализация ответа адаптера.
  final ProviderResponseNormalizer normalizer;

  /// Извлекатель JSON из текста ответа.
  final CardsJsonExtractor extractor;

  /// Лимит вывода одного запроса классификатора.
  final int maxOutputTokens;

  /// Политика повторов (`Retry-After`, 5xx, таймаут).
  final RetryPolicy retryPolicy;

  /// Пауза перед повтором (инжектируется в тестах).
  final Future<void> Function(Duration duration) delay;

  /// Память о совместимости strict-схемы на прогон.
  final SchemaCompatProfile compat;

  @override
  Future<List<ImageStrategyDecision>> classify(
    List<ImageClassifyCard> cards, {
    required ProviderAccount account,
  }) async {
    if (cards.isEmpty) return const <ImageStrategyDecision>[];
    final GenerationProviderAdapter adapter = _adapterFor(account.protocol);
    final String apiKey = await apiKeyStore.read(account.id) ?? '';
    final bool tolerantFallback =
        account.protocol == ProviderProtocol.openaiCompletions;
    final bool strictKnownRejected =
        tolerantFallback &&
        compat.isRejected(
          provider: account.protocol.name,
          model: account.modelId,
          schema: imageStagePromptVersion,
          rung: SchemaCompatRung.strictSchema,
        );
    final List<({bool strictSchema, bool sendMaxTokens})> rungs =
        <({bool strictSchema, bool sendMaxTokens})>[
          if (!strictKnownRejected) (strictSchema: true, sendMaxTokens: true),
          if (tolerantFallback) (strictSchema: false, sendMaxTokens: true),
          if (tolerantFallback) (strictSchema: false, sendMaxTokens: false),
        ];
    GenerationException? lastError;
    for (final ({bool strictSchema, bool sendMaxTokens}) rung in rungs) {
      final ProviderRequest request = adapter.buildRequest(
        apiKey: apiKey,
        model: account.modelId,
        systemPrompt: imageStageSystemPrompt,
        userContent: buildImageStageUserContent(cards),
        maxOutputTokens: maxOutputTokens,
        baseUrl: account.baseUrl,
        strictSchema: rung.strictSchema,
        sendMaxTokens: rung.sendMaxTokens,
        responseSchema: imageStageSchemaFor(_flavorOf(account.protocol)),
        // S3-A2: классификатор — короткое решение по карточке, рассуждение
        // не нужно. Режим всегда `disabled`, каталог не меняется.
        reasoning: ReasoningMode.disabled,
      );
      var retry = 1;
      while (true) {
        try {
          final Map<String, Object?> json = await transport.postJson(request);
          final ProviderResult result = normalizer.normalize(adapter, json);
          if (result.isTruncated) {
            throw const GenerationException(
              GenerationErrorCode.truncated,
              details: 'Ответ классификатора оборван по лимиту вывода',
            );
          }
          if (result.isError) {
            throw GenerationException(
              result.rawError ?? GenerationErrorCode.invalidResponse,
              details: result.detail,
            );
          }
          return _parse(result.content, cards, tolerant: tolerantFallback);
        } on GenerationException catch (error) {
          lastError = error;
          if (error.code == GenerationErrorCode.cancelled) rethrow;
          if (tolerantFallback &&
              error.code == GenerationErrorCode.badRequest) {
            if (rung.strictSchema) {
              compat.rememberRejected(
                provider: account.protocol.name,
                model: account.modelId,
                schema: imageStagePromptVersion,
                rung: SchemaCompatRung.strictSchema,
              );
            }
            break;
          }
          final RetryDecision decision = retryPolicy.decide(
            attempt: retry,
            statusCode: CardsBatchEngine.statusFor(error.code),
            isTimeout: error.code == GenerationErrorCode.timeout,
            isConnectionError: error.code == GenerationErrorCode.network,
            retryAfter: error.retryAfter,
          );
          if (!decision.shouldRetry) rethrow;
          await delay(decision.delay);
          retry++;
        }
      }
    }
    throw lastError ??
        const GenerationException(GenerationErrorCode.invalidResponse);
  }

  /// Разбирает и валидирует решения классификатора.
  List<ImageStrategyDecision> _parse(
    String content,
    List<ImageClassifyCard> cards, {
    required bool tolerant,
  }) {
    final Object? decoded = extractor.decode(content, tolerant: tolerant);
    final JsonSchema schema = JsonSchema.create(imageStageResponseSchema);
    if (!schema.validate(decoded).isValid) {
      throw const GenerationException(
        GenerationErrorCode.invalidResponse,
        details: 'Ответ классификатора не по схеме $imageStagePromptVersion',
      );
    }
    final Map<String, Object?> root = decoded! as Map<String, Object?>;
    final List<Object?> rawDecisions = root['decisions']! as List<Object?>;
    if (rawDecisions.length != cards.length) {
      throw GenerationException(
        GenerationErrorCode.invalidResponse,
        details:
            'Классификатор вернул ${rawDecisions.length} решений '
            'на ${cards.length} карточек',
      );
    }
    final Map<int, Map<String, Object?>> byIndex =
        <int, Map<String, Object?>>{};
    // Ключ карточки в батче — не обязательно 0..N−1: стадия режет 50 карточек
    // на батчи по 20, и второй батч несёт ключи 20..39 (промпт: «index
    // совпадает с index во входе»). Поэтому index ответа разрешается по ключу
    // входной карточки; локальный 0-based индекс принимается как совместимость.
    final Map<String, int> positionByKey = <String, int>{
      for (var position = 0; position < cards.length; position++)
        cards[position].key: position,
    };
    for (final Object? raw in rawDecisions) {
      final Map<String, Object?> item = raw! as Map<String, Object?>;
      final int index = item['index']! as int;
      final int? byKey = positionByKey['$index'];
      final int position =
          byKey ?? (index >= 0 && index < cards.length ? index : -1);
      if (position < 0 || byIndex.containsKey(position)) {
        throw GenerationException(
          GenerationErrorCode.invalidResponse,
          details: 'Некорректный index решения классификатора: $index',
        );
      }
      byIndex[position] = item;
    }
    if (byIndex.length != cards.length) {
      throw const GenerationException(
        GenerationErrorCode.invalidResponse,
        details: 'Классификатор пропустил карточки',
      );
    }
    return <ImageStrategyDecision>[
      for (var index = 0; index < cards.length; index++)
        _decisionOf(byIndex[index]!, cards[index]),
    ];
  }

  /// Решение по одной карточке с проверкой enum и нормализацией запроса.
  ImageStrategyDecision _decisionOf(
    Map<String, Object?> raw,
    ImageClassifyCard card,
  ) {
    final String rawStrategy = raw['image_strategy']! as String;
    final ImageStrategy strategy =
        ImageStrategy.tryParse(rawStrategy) ??
        (throw GenerationException(
          GenerationErrorCode.invalidResponse,
          details: 'Неизвестная image_strategy: $rawStrategy',
        ));
    final String? reason = raw['reason'] is String
        ? (raw['reason']! as String).trim()
        : null;
    if (strategy == ImageStrategy.none) {
      return ImageStrategyDecision.none(reason: reason);
    }
    final GeneratedCardImageKind kind =
        GeneratedCardImageKind.tryParse(raw['kind']) ??
        GeneratedCardImageKind.photo;
    final NormalizedImageSpec spec = normalizeImageSpec(
      image: <String, Object?>{
        'query': raw['query'],
        'fallback_query': raw['fallback_query'],
        'kind': kind.wireName,
      },
      front: card.front,
      back: card.back,
    );
    return ImageStrategyDecision(
      strategy: strategy,
      reason: reason,
      query: spec.query,
      fallbackQuery: spec.fallbackQuery,
      kind: spec.kind,
    );
  }

  GenerationProviderAdapter _adapterFor(ProviderProtocol protocol) {
    final GenerationProvider provider = protocol.adapterProvider;
    for (final GenerationProviderAdapter adapter in adapters) {
      if (adapter.provider == provider) return adapter;
    }
    throw ArgumentError.value(
      provider,
      'protocol',
      'Нет адаптера для протокола провайдера',
    );
  }

  static ProviderSchemaFlavor _flavorOf(ProviderProtocol protocol) =>
      switch (protocol) {
        ProviderProtocol.openai ||
        ProviderProtocol.openaiCompletions => ProviderSchemaFlavor.openAi,
        ProviderProtocol.geminiGenerateContent => ProviderSchemaFlavor.gemini,
        ProviderProtocol.anthropicMessages => ProviderSchemaFlavor.anthropic,
      };
}
