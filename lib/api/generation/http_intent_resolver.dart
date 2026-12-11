/// HTTP-реализация LLM-роутера пожеланий (ADR-072).
///
/// Один короткий запрос к тому же провайдеру/аккаунту, что и генерация:
/// системный промпт `intent-router-v2`, строгая JSON-схема, `temperature: 0`.
/// Запрос собирается существующим `buildRequest` адаптера и отправляется
/// существующим `GenerationTransport` (таймауты, отмена, редактирование логов).
///
/// Любая ошибка (сеть, таймаут, невалидный JSON/схема) не роняет генерацию:
/// `GenerationPPathRunner` ловит её и уходит в legacy-regex fallback. Пустой
/// пожелания сюда не доходят — вызывающий слой берёт все юниты без запроса.
library;

import 'dart:async';

import 'package:dio/dio.dart';
import 'package:json_schema/json_schema.dart';

import 'package:tezo/api/generation/cards_json_extractor.dart';
import 'package:tezo/api/generation/generation_audit.dart';
import 'package:tezo/api/generation/generation_diagnostics.dart'
    show redactedDiagnosticText;
import 'package:tezo/api/generation/provider_result.dart';
import 'package:tezo/api/generation/provider_schema.dart';
import 'package:tezo/api/http/generation_http_client.dart';
import 'package:tezo/api/prompts/intent_router_prompt.dart';
import 'package:tezo/api/providers/generation_adapters.dart';
import 'package:tezo/api/providers/generation_provider_adapter.dart';
import 'package:tezo/domain/generation/api_key_store.dart';
import 'package:tezo/domain/generation/generation_error.dart';
import 'package:tezo/domain/generation/generation_provider.dart';
import 'package:tezo/domain/generation/intent_resolver.dart';
import 'package:tezo/domain/generation/plan/unit.dart';
import 'package:tezo/domain/generation/provider_account.dart';
import 'package:tezo/domain/generation/provider_protocol.dart';
import 'package:tezo/domain/generation/reasoning_mode.dart';
import 'package:tezo/domain/generation/schema_compat_profile.dart';

/// Схема ответа роутера под протокол аккаунта.
Map<String, Object?> intentRouterSchemaFor(ProviderSchemaFlavor flavor) =>
    projectCardSchema(flavor, canonicalSchema: intentRouterResponseSchema);

/// HTTP-роутер поверх адаптеров и транспорта.
class HttpIntentResolver implements IntentResolver {
  /// Создаёт роутер для конкретного аккаунта.
  HttpIntentResolver({
    required this.transport,
    required this.apiKeyStore,
    required this.account,
    this.adapters = generationAdapters,
    this.normalizer = const ProviderResponseNormalizer(),
    this.extractor = const CardsJsonExtractor(),
    this.maxOutputTokens = 4096,
    this.deadline = const Duration(seconds: 20),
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

  /// Лимит вывода роутера: ответ — маленький JSON.
  final int maxOutputTokens;

  /// Дедлайн одного запроса: дальше — fallback, а не долгое ожидание.
  final Duration deadline;

  /// Память о совместимости strict-схемы (лестница ADR-021).
  final SchemaCompatProfile compat;

  /// Видимый журнал диагностики (ADR-073); `null` в чистых unit-тестах.
  final GenerationAuditLog? audit;

  @override
  Future<IntentResolution> resolve({
    required String wishes,
    required List<Unit> units,
  }) async {
    audit?.add(
      stage: 'router',
      message:
          'HTTP-роутер вызван: provider=${account.protocol.name}, '
          'model=${account.modelId}, baseUrl=${account.baseUrl}, '
          'юнитов=${units.length}, '
          'пожелания="${redactedDiagnosticText(wishes, maxLength: 240)}"',
    );
    if (units.isEmpty) {
      audit?.add(
        stage: 'router',
        message: 'юнитов нет — status=all без запроса к провайдеру',
      );
      return IntentResolution.all(explanation: 'В материале нет юнитов');
    }
    final GenerationProviderAdapter adapter = _adapterFor(account.protocol);
    final String apiKey = await apiKeyStore.read(account.id) ?? '';
    final bool tolerantFallback =
        account.protocol == ProviderProtocol.openaiCompletions;
    final bool strictKnownRejected =
        tolerantFallback &&
        compat.isRejected(
          provider: account.protocol.name,
          model: account.modelId,
          schema: intentRouterPromptVersion,
          rung: SchemaCompatRung.strictSchema,
        );
    final List<({bool strictSchema, bool sendMaxTokens})> rungs =
        <({bool strictSchema, bool sendMaxTokens})>[
          if (!strictKnownRejected) (strictSchema: true, sendMaxTokens: true),
          if (tolerantFallback) (strictSchema: false, sendMaxTokens: true),
          if (tolerantFallback) (strictSchema: false, sendMaxTokens: false),
        ];
    final String userContent = buildIntentRouterUserContent(
      wishes: wishes,
      units: units,
    );
    final Map<String, Object?> schema = intentRouterSchemaFor(
      _flavorOf(account.protocol),
    );
    GenerationException? lastError;
    for (var attempt = 1; attempt <= rungs.length; attempt++) {
      final ({bool strictSchema, bool sendMaxTokens}) rung = rungs[attempt - 1];
      audit?.add(
        stage: 'router',
        message:
            'попытка $attempt/${rungs.length}: protocol='
            '${account.protocol.name}, strictSchema=${rung.strictSchema}, '
            'max_tokens=${rung.sendMaxTokens}',
      );
      final ProviderRequest request = adapter.buildRequest(
        apiKey: apiKey,
        model: account.modelId,
        systemPrompt: intentRouterSystemPrompt,
        userContent: userContent,
        maxOutputTokens: maxOutputTokens,
        baseUrl: account.baseUrl,
        strictSchema: rung.strictSchema,
        sendMaxTokens: rung.sendMaxTokens,
        responseSchema: schema,
        temperature: 0,
        // S3-A2: роутер — детерминированный разбор пожеланий; рассуждение
        // не нужно. Режим всегда `disabled`, каталог не меняется.
        reasoning: ReasoningMode.disabled,
      );
      try {
        final Map<String, Object?> json = await _post(request);
        final ProviderResult result = normalizer.normalize(adapter, json);
        if (result.content.trim().isNotEmpty) {
          audit?.add(
            stage: 'router',
            message: 'сырой ответ LLM (попытка $attempt)',
            details: result.content,
          );
        }
        if (result.isTruncated) {
          audit?.add(
            stage: 'router',
            message: 'ответ роутера оборван по лимиту вывода',
            level: GenerationAuditLevel.error,
          );
          throw const GenerationException(
            GenerationErrorCode.truncated,
            details: 'Ответ роутера оборван по лимиту вывода',
          );
        }
        if (result.isError) {
          audit?.add(
            stage: 'router',
            message:
                'провайдер вернул ошибку: code='
                '${result.rawError?.name ?? 'unknown'}, '
                'detail=${result.detail ?? '—'}',
            level: GenerationAuditLevel.error,
          );
          throw GenerationException(
            result.rawError ?? GenerationErrorCode.invalidResponse,
            details: result.detail,
          );
        }
        final IntentResolution resolution = _parse(
          result.content,
          tolerant: tolerantFallback,
        );
        audit?.add(
          stage: 'router',
          message:
              'ответ LLM: status=${resolution.status.name}, '
              'ids=${resolution.selectedUnitIds.length}, '
              'explanation="${resolution.explanation}"',
        );
        return resolution;
      } on GenerationException catch (error) {
        lastError = error;
        audit?.add(
          stage: 'router',
          message: 'ошибка попытки $attempt: ${_describeError(error)}',
          level: GenerationAuditLevel.error,
        );
        if (error.code == GenerationErrorCode.cancelled) rethrow;
        if (tolerantFallback && error.code == GenerationErrorCode.badRequest) {
          if (rung.strictSchema) {
            audit?.add(
              stage: 'router',
              message:
                  'strict JSON-схема отвергнута провайдером (400); '
                  'переход на следующую ступень без response_format',
              level: GenerationAuditLevel.warning,
            );
            compat.rememberRejected(
              provider: account.protocol.name,
              model: account.modelId,
              schema: intentRouterPromptVersion,
              rung: SchemaCompatRung.strictSchema,
            );
          } else {
            audit?.add(
              stage: 'router',
              message:
                  'провайдер отверг запрос без strict-схемы (400); '
                  'следующая ступень без max_tokens',
              level: GenerationAuditLevel.warning,
            );
          }
          continue;
        }
        // Роутер — необязательный шаг: повтор не нужен, вызывающий слой
        // уйдёт в regex fallback.
        rethrow;
      }
    }
    audit?.add(
      stage: 'router',
      message: 'все попытки запроса исчерпаны: ${_describeError(lastError)}',
      level: GenerationAuditLevel.error,
    );
    throw lastError ??
        const GenerationException(GenerationErrorCode.invalidResponse);
  }

  /// Текст ошибки для журнала: код, детали, причина провайдера, Retry-After.
  String _describeError(GenerationException? error) {
    if (error == null) return 'unknown';
    final StringBuffer buffer = StringBuffer('code=${error.code.name}');
    if (error.details != null) {
      buffer.write('; details=${error.details}');
    }
    if (error.providerReason != null) {
      buffer.write('; provider=${error.providerReason}');
    }
    if (error.retryAfter != null) {
      buffer.write('; retryAfter=${error.retryAfter!.inSeconds}s');
    }
    return buffer.toString();
  }

  /// Отправляет запрос с дедлайном; по истечении отменяет HTTP-вызов.
  Future<Map<String, Object?>> _post(ProviderRequest request) async {
    final CancelToken token = CancelToken();
    final Timer timer = Timer(deadline, () {
      if (!token.isCancelled) {
        audit?.add(
          stage: 'router',
          message:
              'дедлайн ${deadline.inSeconds} с истёк — запрос к провайдеру '
              'отменён (timeout)',
          level: GenerationAuditLevel.error,
        );
        token.cancel('intent resolver deadline');
      }
    });
    try {
      return await transport.postJson(request, cancelToken: token);
    } finally {
      timer.cancel();
    }
  }

  /// Разбирает и валидирует ответ роутера.
  IntentResolution _parse(String content, {required bool tolerant}) {
    final Object? decoded = extractor.decode(content, tolerant: tolerant);
    final JsonSchema schema = JsonSchema.create(intentRouterResponseSchema);
    if (!schema.validate(decoded).isValid) {
      throw const GenerationException(
        GenerationErrorCode.invalidResponse,
        details: 'Ответ роутера не по схеме $intentRouterPromptVersion',
      );
    }
    final Map<String, Object?> root = decoded! as Map<String, Object?>;
    final String rawStatus = root['status']! as String;
    final String explanation = (root['explanation'] as String?)?.trim() ?? '';
    final List<String> selected = <String>[
      for (final Object? value in root['selectedUnitIds']! as List<Object?>)
        if (value is String) value,
    ];
    return switch (rawStatus) {
      'resolved' =>
        selected.isEmpty
            ? throw const GenerationException(
                GenerationErrorCode.invalidResponse,
                details: 'Роутер вернул resolved без selectedUnitIds',
              )
            : IntentResolution.resolved(
                selectedUnitIds: selected,
                explanation: explanation,
              ),
      'all' => IntentResolution.all(explanation: explanation),
      'ambiguous' => IntentResolution.ambiguous(explanation: explanation),
      _ => throw GenerationException(
        GenerationErrorCode.invalidResponse,
        details: 'Неизвестный статус роутера: $rawStatus',
      ),
    };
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
