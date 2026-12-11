/// HTTP-вызыватель скелета концептов (W4, S5-P1a).
///
/// Один запрос на юнит: промпт `concept-skeleton-v1` и strict-схема ответа
/// `{concepts:[…]}`. Запрос строится существующим адаптером провайдера и
/// уходит тем же [GenerationTransport], что и генерация карточек, с тем же
/// аккаунтом и ключом (`apiKeyStore.read(account.id)`).
///
/// Скелет — подсказка, а не условие генерации, поэтому адаптер **fail-open**:
/// битый, пустой, оборванный ответ, отказ провайдера или отказ strict-схемы на
/// OpenAI-совместимом сервере дают пустой [ConceptSkeleton], а не исключение.
/// Пробрасывается только отмена ([GenerationErrorCode.cancelled]) — прогон не
/// должен продолжать платные запросы после неё.
library;

import 'package:tezo/api/generation/cards_json_extractor.dart';
import 'package:tezo/api/generation/generation_audit.dart';
import 'package:tezo/api/generation/provider_result.dart';
import 'package:tezo/api/generation/provider_schema.dart';
import 'package:tezo/api/http/generation_http_client.dart';
import 'package:tezo/api/prompts/concept_skeleton_prompt.dart';
import 'package:tezo/api/providers/generation_adapters.dart';
import 'package:tezo/api/providers/generation_provider_adapter.dart';
import 'package:tezo/domain/generation/api_key_store.dart';
import 'package:tezo/domain/generation/coverage/coverage_element.dart';
import 'package:tezo/domain/generation/generation_error.dart';
import 'package:tezo/domain/generation/generation_provider.dart';
import 'package:tezo/domain/generation/plan/concept_skeleton.dart';
import 'package:tezo/domain/generation/provider_account.dart';
import 'package:tezo/domain/generation/provider_protocol.dart';
import 'package:tezo/domain/generation/reasoning_mode.dart';
import 'package:tezo/domain/generation/schema_compat_profile.dart';

/// Схема ответа скелета под протокол аккаунта.
Map<String, Object?> conceptSkeletonSchemaFor(ProviderSchemaFlavor flavor) =>
    projectCardSchema(flavor, canonicalSchema: conceptSkeletonResponseSchema);

/// HTTP-вызыватель скелета поверх адаптеров и транспорта.
class HttpConceptSkeletonCaller implements ConceptSkeletonCaller {
  /// Создаёт вызыватель для конкретного аккаунта.
  ///
  /// [maxOutputTokens] — 1200: 600–1000 токенов ответа плюс запас. live
  /// 2026-12-11: deepseek-flash при включённом reasoning выжигает весь лимит
  /// и не отдаёт content (finish_reason=length); скелет строится без
  /// reasoning.
  HttpConceptSkeletonCaller({
    required this.transport,
    required this.apiKeyStore,
    required this.account,
    this.adapters = generationAdapters,
    this.normalizer = const ProviderResponseNormalizer(),
    this.extractor = const CardsJsonExtractor(),
    this.maxOutputTokens = 1200,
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

  /// Лимит токенов ответа (1200 — 600–1000 токенов ответа плюс запас).
  final int maxOutputTokens;

  /// Память о совместимости strict-схемы (лестница ADR-021).
  final SchemaCompatProfile compat;

  /// Видимый журнал диагностики (ADR-073); `null` в чистых unit-тестах.
  final GenerationAuditLog? audit;

  @override
  Future<ConceptSkeleton> buildSkeleton({
    required String unitId,
    required String material,
  }) async {
    final GenerationProviderAdapter adapter = _adapterFor(account.protocol);
    // Послабление разбора ответа — только для OpenAI-совместимых серверов
    // (ADR-021): нативные протоколы со strict-схемой дают чистый JSON.
    final bool tolerant =
        account.protocol == ProviderProtocol.openaiCompletions;
    final bool strictKnownRejected =
        tolerant &&
        compat.isRejected(
          provider: account.protocol.name,
          model: account.modelId,
          schema: conceptSkeletonPromptVersion,
          rung: SchemaCompatRung.strictSchema,
        );
    try {
      final String apiKey = await apiKeyStore.read(account.id) ?? '';
      final ProviderRequest request = adapter.buildRequest(
        apiKey: apiKey,
        model: account.modelId,
        systemPrompt: conceptSkeletonSystemPrompt,
        userContent: buildConceptSkeletonUserContent(material: material),
        maxOutputTokens: maxOutputTokens,
        baseUrl: account.baseUrl,
        // Профиль совместимости: strict уже отвергнут этим провайдером/моделью
        // на этой схеме — второй заведомо отказной запрос не тратим.
        strictSchema: !strictKnownRejected,
        sendMaxTokens: true,
        responseSchema: conceptSkeletonSchemaFor(_flavorOf(account.protocol)),
        temperature: 0,
        // live 2026-12-11: deepseek-flash при включённом reasoning выжигает
        // весь лимит и не отдаёт content (finish_reason=length); скелет
        // строится без reasoning.
        reasoning: ReasoningMode.disabled,
      );
      final Map<String, Object?> json = await transport.postJson(request);
      final ProviderResult result = normalizer.normalize(adapter, json);
      if (result.isTruncated) {
        throw const GenerationException(
          GenerationErrorCode.truncated,
          details: 'Ответ скелета оборван по лимиту вывода',
        );
      }
      if (result.isError) {
        throw GenerationException(
          result.rawError ?? GenerationErrorCode.invalidResponse,
          details: result.detail,
        );
      }
      final ConceptSkeleton skeleton = _parse(
        result.content,
        unitId: unitId,
        tolerant: tolerant,
      );
      audit?.add(
        stage: 'skeleton',
        message:
            'HTTP-скелет: provider=${account.protocol.name}, '
            'model=${account.modelId}, unit=$unitId, '
            'концептов=${skeleton.concepts.length}, '
            'вход=${result.usage.promptTokens ?? 0}, '
            'выход=${result.usage.completionTokens ?? 0}',
      );
      return skeleton;
    } on GenerationException catch (error) {
      if (error.code == GenerationErrorCode.cancelled) rethrow;
      if (tolerant &&
          error.code == GenerationErrorCode.badRequest &&
          !strictKnownRejected) {
        compat.rememberRejected(
          provider: account.protocol.name,
          model: account.modelId,
          schema: conceptSkeletonPromptVersion,
          rung: SchemaCompatRung.strictSchema,
        );
      }
      audit?.add(
        stage: 'skeleton',
        message:
            'Скелет юнита $unitId: fail-open, '
            'code=${error.code.name}'
            '${error.details == null ? '' : '; details=${error.details}'}',
        level: GenerationAuditLevel.error,
      );
      return _empty(unitId);
    } on FormatException {
      // Транспорт-заглушка/локальный сбой до нормализации: fail-open.
      audit?.add(
        stage: 'skeleton',
        message: 'Скелет юнита $unitId: fail-open, битый ответ транспорта',
        level: GenerationAuditLevel.error,
      );
      return _empty(unitId);
    }
  }

  /// Пустой скелет юнита: генерация продолжается без подсказки.
  static ConceptSkeleton _empty(String unitId) =>
      ConceptSkeleton(unitId: unitId, concepts: const <SkeletonConcept>[]);

  /// Разбирает `{"concepts":[...]}` и отбрасывает негодные концепты.
  ///
  /// Ответ не валидируется по strict-схеме целиком: один концепт с неизвестным
  /// `kind` не должен обнулять скелет юнита. Отбрасываются: элемент не объект,
  /// пустой `id`/`text`, `text` длиннее [kSkeletonConceptTextLimit], неизвестный
  /// `kind`, повторный `id`. Невалидный JSON — пустой скелет (fail-open выше).
  ConceptSkeleton _parse(
    String content, {
    required String unitId,
    required bool tolerant,
  }) {
    final Object? decoded = extractor.decode(content, tolerant: tolerant);
    if (decoded is! Map) return _empty(unitId);
    final Object? rawConcepts = decoded['concepts'];
    if (rawConcepts is! List) return _empty(unitId);
    final Set<String> ids = <String>{};
    final List<SkeletonConcept> concepts = <SkeletonConcept>[];
    for (final Object? raw in rawConcepts) {
      if (raw is! Map) continue;
      final Object? rawId = raw['id'];
      final Object? rawText = raw['text'];
      final Object? rawKind = raw['kind'];
      if (rawId is! String || rawText is! String || rawKind is! String) {
        continue;
      }
      final String id = rawId.trim();
      final String text = rawText.trim();
      final TargetKind? kind = TargetKind.fromWire(rawKind.trim());
      if (id.isEmpty || text.isEmpty || kind == null) continue;
      if (text.length > kSkeletonConceptTextLimit) continue;
      if (!ids.add(id)) continue;
      concepts.add(SkeletonConcept(id: id, text: text, kind: kind));
    }
    return ConceptSkeleton(
      unitId: unitId,
      concepts: List<SkeletonConcept>.unmodifiable(concepts),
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
