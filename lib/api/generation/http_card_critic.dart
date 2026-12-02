/// HTTP-реализация семантического критика P6 (ADR-067/ADR-072).
///
/// Один батч-запрос на порцию `CriticStage`: текст юнита, `<coverage>` и
/// карточки. Промпт `critic-v1`, строгая JSON-схема, `temperature: 0`. Запрос
/// отправляется тем же `GenerationTransport`, что и генерация, и тем же
/// аккаунтом/ключом.
///
/// Адаптер не решает судьбу прогона: любая ошибка — `GenerationException`,
/// которую `CriticStage` превращает в fail-open (детерминированные стадии P5
/// продолжают работать).
library;

import 'package:json_schema/json_schema.dart';

import 'package:cardflow/api/generation/cards_json_extractor.dart';
import 'package:cardflow/api/generation/generation_audit.dart';
import 'package:cardflow/api/generation/provider_result.dart';
import 'package:cardflow/api/generation/provider_schema.dart';
import 'package:cardflow/api/http/generation_http_client.dart';
import 'package:cardflow/api/prompts/critic_prompt.dart';
import 'package:cardflow/api/providers/generation_adapters.dart';
import 'package:cardflow/api/providers/generation_provider_adapter.dart';
import 'package:cardflow/domain/generation/acceptance/critic_stage.dart';
import 'package:cardflow/domain/generation/api_key_store.dart';
import 'package:cardflow/domain/generation/generation_error.dart';
import 'package:cardflow/domain/generation/generation_provider.dart';
import 'package:cardflow/domain/generation/generation_result.dart';
import 'package:cardflow/domain/generation/provider_account.dart';
import 'package:cardflow/domain/generation/provider_protocol.dart';
import 'package:cardflow/domain/generation/schema_compat_profile.dart';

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
    this.maxOutputTokens = 8192,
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

  /// Лимит вывода: 20 карточек × короткий вердикт + возможное рассуждение.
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
              'ответ критика: карточек=${parsed.items.length}, '
              'вход=${parsed.promptTokens}, выход=${parsed.completionTokens}, '
              'drop=${parsed.items.where((CriticVerdictItem i) => i.verdict == CriticVerdict.drop).length}, '
              'fix=${parsed.items.where((CriticVerdictItem i) => i.verdict == CriticVerdict.fix).length}',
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

  /// Разбирает ответ: ровно один вердикт на каждую карточку, id совпадают.
  CriticBatchResult _parse(
    String content,
    CriticBatchRequest request, {
    required bool tolerant,
    required TokenUsage usage,
  }) {
    final Object? decoded = extractor.decode(content, tolerant: tolerant);
    final JsonSchema schema = JsonSchema.create(cardCriticResponseSchema);
    if (!schema.validate(decoded).isValid) {
      throw const GenerationException(
        GenerationErrorCode.invalidResponse,
        details: 'Ответ критика не по схеме critic-v1',
      );
    }
    final Map<String, Object?> root = decoded! as Map<String, Object?>;
    final List<Object?> rawItems = root['items']! as List<Object?>;
    if (rawItems.length != request.cards.length) {
      throw GenerationException(
        GenerationErrorCode.invalidResponse,
        details:
            'Критик вернул ${rawItems.length} вердиктов '
            'на ${request.cards.length} карточек',
      );
    }
    final Set<String> expected = <String>{
      for (final CriticCardInput card in request.cards) card.id,
    };
    final Map<String, CriticVerdictItem> byId = <String, CriticVerdictItem>{};
    for (final Object? raw in rawItems) {
      final Map<String, Object?> item = raw! as Map<String, Object?>;
      final String id = item['id']! as String;
      if (!expected.contains(id) || byId.containsKey(id)) {
        throw GenerationException(
          GenerationErrorCode.invalidResponse,
          details: 'Критик вернул неизвестный/дублирующийся id: $id',
        );
      }
      byId[id] = _itemOf(item);
    }
    if (byId.length != expected.length) {
      throw const GenerationException(
        GenerationErrorCode.invalidResponse,
        details: 'Критик пропустил карточки',
      );
    }
    return CriticBatchResult(
      items: <CriticVerdictItem>[
        for (final CriticCardInput card in request.cards) byId[card.id]!,
      ],
      promptTokens: usage.promptTokens ?? 0,
      completionTokens: usage.completionTokens ?? 0,
    );
  }

  CriticVerdictItem _itemOf(Map<String, Object?> raw) {
    final String id = raw['id']! as String;
    final CriticVerdict verdict =
        CriticVerdict.values
            .where((CriticVerdict value) => value.wireName == raw['verdict'])
            .firstOrNull ??
        (throw GenerationException(
          GenerationErrorCode.invalidResponse,
          details: 'Неизвестный verdict критика: ${raw['verdict']}',
        ));
    final CriticReason reason =
        CriticReason.values
            .where((CriticReason value) => value.wireName == raw['reason'])
            .firstOrNull ??
        (throw GenerationException(
          GenerationErrorCode.invalidResponse,
          details: 'Неизвестный reason критика: ${raw['reason']}',
        ));
    final String fixHint = (raw['fix_hint'] as String?)?.trim() ?? '';
    return CriticVerdictItem(
      id: id,
      verdict: verdict,
      reason: reason,
      fixHint: fixHint,
      relevance: _score(raw['relevance']),
      grounding: _score(raw['grounding']),
      educational: _score(raw['educational']),
      question: _score(raw['question']),
      answer: _score(raw['answer']),
      clarity: _score(raw['clarity']),
    );
  }

  int _score(Object? value) {
    final int score = value! as int;
    if (score < 1 || score > 5) {
      throw GenerationException(
        GenerationErrorCode.invalidResponse,
        details: 'Оценка критика вне диапазона 1..5: $score',
      );
    }
    return score;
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
