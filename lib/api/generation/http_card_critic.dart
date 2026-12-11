/// HTTP-реализация семантического критика P6 (ADR-067/ADR-072).
///
/// Один батч-запрос на порцию `CriticStage`: фрагменты текста юнита (окна
/// вокруг цитат), `<coverage>` и карточки. Промпт `critic-v4`, строгая
/// JSON-схема rejected-only, `temperature: 0`, рассуждение выключено. Запрос
/// отправляется тем же `GenerationTransport`, что и генерация, и тем же
/// аккаунтом/ключом.
///
/// Адаптер не решает судьбу прогона: любая ошибка — `GenerationException`,
/// которую `CriticStage` превращает в fail-open (детерминированные стадии P5
/// продолжают работать).
library;

import 'package:json_schema/json_schema.dart';

import 'package:tezo/api/generation/cards_json_extractor.dart';
import 'package:tezo/api/generation/generation_audit.dart';
import 'package:tezo/api/generation/provider_result.dart';
import 'package:tezo/api/generation/provider_schema.dart';
import 'package:tezo/api/http/generation_http_client.dart';
import 'package:tezo/api/prompts/critic_prompt.dart';
import 'package:tezo/api/providers/generation_adapters.dart';
import 'package:tezo/api/providers/generation_provider_adapter.dart';
import 'package:tezo/domain/generation/acceptance/critic_stage.dart';
import 'package:tezo/domain/generation/api_key_store.dart';
import 'package:tezo/domain/generation/generation_error.dart';
import 'package:tezo/domain/generation/generation_provider.dart';
import 'package:tezo/domain/generation/generation_result.dart';
import 'package:tezo/domain/generation/provider_account.dart';
import 'package:tezo/domain/generation/provider_protocol.dart';
import 'package:tezo/domain/generation/reasoning_mode.dart';
import 'package:tezo/domain/generation/schema_compat_profile.dart';

/// Схема ответа критика под протокол аккаунта.
Map<String, Object?> cardCriticSchemaFor(ProviderSchemaFlavor flavor) =>
    projectCardSchema(flavor, canonicalSchema: cardCriticResponseSchema);

/// HTTP-критик поверх адаптеров и транспорта.
class HttpCardCritic implements CardCritic {
  /// Создаёт критик для конкретного аккаунта.
  HttpCardCritic({
    required this.transport,
    required this.apiKeyStore,
    required this.account,
    this.adapters = generationAdapters,
    this.normalizer = const ProviderResponseNormalizer(),
    this.extractor = const CardsJsonExtractor(),
    // S3-A3: rejected-only ответ — ~10 токенов на отклонённую карточку;
    // 40 карточек даже при полном отказе ≈ 400 токенов. 8192 было запасом
    // под многословные вердикты + рассуждение, которых больше нет.
    this.maxOutputTokens = 2000,
    this.audit,
    SchemaCompatProfile? compat,
  }) : compat = compat ?? SchemaCompatProfile();

  /// Транспорт запросов провайдера.
  final GenerationTransport transport;

  /// Хранилище ключей API по аккаунтам.
  final ApiKeyStore apiKeyStore;

  /// Аккаунт провайдера (протокол, адрес, модель, id ключа).
  final ProviderAccount account;

  /// Адаптеры провайдеров.
  final List<GenerationProviderAdapter> adapters;

  /// Нормализация ответа адаптера.
  final ProviderResponseNormalizer normalizer;

  /// Извлекатель JSON из текста ответа.
  final CardsJsonExtractor extractor;

  /// Лимит вывода: rejected-only, 40 отклонённых карточек ≈ 400 токенов.
  final int maxOutputTokens;

  /// Память о совместимости strict-схемы (лестница ADR-021).
  final SchemaCompatProfile compat;

  /// Видимый журнал диагностики (ADR-073); `null` в чистых unit-тестах.
  final GenerationAuditLog? audit;

  @override
  Future<CriticBatchResult> evaluate(CriticBatchRequest request) async {
    if (request.cards.isEmpty) {
      return const CriticBatchResult(items: <CriticVerdictItem>[]);
    }
    audit?.add(
      stage: 'critic',
      message:
          'HTTP-критик вызван: provider=${account.protocol.name}, '
          'model=${account.modelId}, карточек=${request.cards.length}, '
          'stricter=${request.stricter}, repair=${request.repair}',
    );
    final GenerationProviderAdapter adapter = _adapterFor(account.protocol);
    final String apiKey = await apiKeyStore.read(account.id) ?? '';
    final bool tolerantFallback =
        account.protocol == ProviderProtocol.openaiCompletions;
    final bool strictKnownRejected =
        tolerantFallback &&
        compat.isRejected(
          provider: account.protocol.name,
          model: account.modelId,
          schema: cardCriticPromptVersion,
          rung: SchemaCompatRung.strictSchema,
        );
    final List<({bool strictSchema, bool sendMaxTokens})> rungs =
        <({bool strictSchema, bool sendMaxTokens})>[
          if (!strictKnownRejected) (strictSchema: true, sendMaxTokens: true),
          if (tolerantFallback) (strictSchema: false, sendMaxTokens: true),
          if (tolerantFallback) (strictSchema: false, sendMaxTokens: false),
        ];
    final String userContent = buildCriticUserContent(request);
    final Map<String, Object?> schema = cardCriticSchemaFor(
      _flavorOf(account.protocol),
    );
    GenerationException? lastError;
    for (final ({bool strictSchema, bool sendMaxTokens}) rung in rungs) {
      final ProviderRequest providerRequest = adapter.buildRequest(
        apiKey: apiKey,
        model: account.modelId,
        systemPrompt: cardCriticSystemPrompt,
        userContent: userContent,
        maxOutputTokens: maxOutputTokens,
        baseUrl: account.baseUrl,
        strictSchema: rung.strictSchema,
        sendMaxTokens: rung.sendMaxTokens,
        responseSchema: schema,
        temperature: 0,
        // S3-A2: критик — классификация готовых карточек, рассуждение не
        // нужно и оплачивается как ответ; режим всегда `disabled`.
        reasoning: ReasoningMode.disabled,
      );
      try {
        final Map<String, Object?> json = await transport.postJson(
          providerRequest,
        );
        final ProviderResult result = normalizer.normalize(adapter, json);
        if (result.isTruncated) {
          throw const GenerationException(
            GenerationErrorCode.truncated,
            details: 'Ответ критика оборван по лимиту вывода',
          );
        }
        if (result.isError) {
          throw GenerationException(
            result.rawError ?? GenerationErrorCode.invalidResponse,
            details: result.detail,
          );
        }
        final CriticBatchResult parsed = _parse(
          result.content,
          request,
          tolerant: tolerantFallback,
          usage: result.usage,
        );
        audit?.add(
          stage: 'critic',
          message:
              'ответ критика: отклонено=${parsed.items.length}, '
              'вход=${parsed.promptTokens}, выход=${parsed.completionTokens}',
        );
        return parsed;
      } on GenerationException catch (error) {
        lastError = error;
        audit?.add(
          stage: 'critic',
          message:
              'ошибка критика: code=${error.code.name}'
              '${error.details == null ? '' : '; details=${error.details}'}'
              '${error.providerReason == null ? '' : '; provider=${error.providerReason}'}',
          level: GenerationAuditLevel.error,
        );
        if (error.code == GenerationErrorCode.cancelled) rethrow;
        if (tolerantFallback && error.code == GenerationErrorCode.badRequest) {
          if (rung.strictSchema) {
            compat.rememberRejected(
              provider: account.protocol.name,
              model: account.modelId,
              schema: cardCriticPromptVersion,
              rung: SchemaCompatRung.strictSchema,
            );
          }
          continue;
        }
        rethrow;
      }
    }
    throw lastError ??
        const GenerationException(GenerationErrorCode.invalidResponse);
  }

  /// Разбирает компактный rejected-only ответ `critic-v4`.
  ///
  /// Семантика (S3-A3):
  /// * карточка без item в `rejected` **принята** — успешные в ответ не входят;
  /// * неизвестный id и повторный id игнорируются (чужой item не отклоняет
  ///   карточку прогона);
  /// * невалидный JSON/схема/неизвестный reason — `invalidResponse`, который
  ///   стадия превращает в fail-open (карточки не теряются).
  CriticBatchResult _parse(
    String content,
    CriticBatchRequest request, {
    required bool tolerant,
    required TokenUsage usage,
  }) {
    final Object? decoded = extractor.decode(content, tolerant: tolerant);
    final JsonSchema schema = JsonSchema.create(cardCriticResponseSchema);
    if (!schema.validate(decoded).isValid) {
      throw GenerationException(
        GenerationErrorCode.invalidResponse,
        details: 'Ответ критика не по схеме $cardCriticPromptVersion',
      );
    }
    final Map<String, Object?> root = decoded! as Map<String, Object?>;
    final List<Object?> rawItems = root['rejected']! as List<Object?>;
    final Set<String> expected = <String>{
      for (final CriticCardInput card in request.cards) card.id,
    };
    final Map<String, CriticVerdictItem> byId = <String, CriticVerdictItem>{};
    for (final Object? raw in rawItems) {
      final Map<String, Object?> item = raw! as Map<String, Object?>;
      final String id = item['id']! as String;
      if (!expected.contains(id) || byId.containsKey(id)) continue;
      byId[id] = CriticVerdictItem(
        id: id,
        verdict: CriticVerdict.drop,
        reason: _reasonOf(item['reason']! as String),
      );
    }
    return CriticBatchResult(
      items: <CriticVerdictItem>[
        for (final CriticCardInput card in request.cards)
          if (byId[card.id] case final CriticVerdictItem item) item,
      ],
      promptTokens: usage.promptTokens ?? 0,
      completionTokens: usage.completionTokens ?? 0,
    );
  }

  /// Компактный код причины → доменная [CriticReason].
  ///
  /// `wrongAnswer` — ответ неверен/не подтверждён материалом (`notGrounded`);
  /// `tooVague` — вопрос расплывчат (`unclear`); `notFromSource` — не о
  /// материале юнита (`irrelevant`). `notEducational` и `duplicate`
  /// сохраняются как есть: по ним работает детерминированное подтверждение.
  static CriticReason _reasonOf(String wire) {
    switch (wire) {
      case 'notEducational':
        return CriticReason.notEducational;
      case 'duplicate':
        return CriticReason.duplicate;
      case 'wrongAnswer':
        return CriticReason.notGrounded;
      case 'tooVague':
        return CriticReason.unclear;
      case 'notFromSource':
        return CriticReason.irrelevant;
      default:
        throw GenerationException(
          GenerationErrorCode.invalidResponse,
          details: 'Неизвестный reason критика: $wire',
        );
    }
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
