/// Адаптер Google Gemini `generateContent` со структурированным выводом (SPEC A8.2).
library;

import 'package:tezo/api/generation/provider_schema.dart';
import 'package:tezo/api/providers/attachment_parts.dart';
import 'package:tezo/api/providers/generation_provider_adapter.dart';
import 'package:tezo/api/providers/provider_endpoint.dart';
import 'package:tezo/api/providers/provider_json.dart';
import 'package:tezo/domain/generation/generation_attachment.dart';
import 'package:tezo/domain/generation/generation_error.dart';
import 'package:tezo/domain/generation/generation_failure_reason.dart';
import 'package:tezo/domain/generation/generation_provider.dart';
import 'package:tezo/domain/generation/generation_result.dart';
import 'package:tezo/domain/generation/provider_protocol.dart';
import 'package:tezo/domain/generation/reasoning_mode.dart';

/// Причины остановки Gemini, означающие отказ/safety-фильтр (SPEC A8.2).
const Set<String> _refusalFinishReasons = <String>{
  'SAFETY',
  'RECITATION',
  'BLOCKLIST',
  'PROHIBITED_CONTENT',
  'SPII',
};

/// Gemini: `POST https://generativelanguage.googleapis.com/v1beta/models/{model}:generateContent`,
/// ключ — только в заголовке `x-goog-api-key` (SPEC A8.6: не в URL),
/// `generationConfig: {responseMimeType: "application/json", responseSchema: …}`.
///
/// Проверки ответа (A8.2): `candidates[0]` (нет/пусто → `emptyResponse`),
/// `finishReason` (`MAX_TOKENS` → `truncated`; `SAFETY`/`RECITATION`/`BLOCKLIST`/
/// `PROHIBITED_CONTENT`/`SPII` → `refused`), `promptFeedback.blockReason` (→ `refused`).
class GeminiAdapter implements GenerationProviderAdapter {
  /// Создаёт адаптер.
  const GeminiAdapter();

  @override
  GenerationProvider get provider => GenerationProvider.gemini;

  @override
  ProviderRequest buildRequest({
    required String apiKey,
    required String model,
    required String systemPrompt,
    required String userContent,
    required int maxOutputTokens,
    String? baseUrl,
    bool strictSchema = true,
    bool sendMaxTokens = true,
    List<GenerationAttachment> images = const <GenerationAttachment>[],
    Map<String, Object?>? responseSchema,
    double? temperature,
    ReasoningMode reasoning = ReasoningMode.providerDefault,
  }) {
    final ProviderEndpoint endpoint = ProviderEndpoint.parse(
      protocol: ProviderProtocol.geminiGenerateContent,
      baseUrl: baseUrl ?? '',
      model: model,
    );
    final Uri? uri = endpoint.uri;
    if (uri == null) {
      throw ArgumentError.value(
        baseUrl,
        'baseUrl',
        'Некорректный адрес Gemini',
      );
    }
    return ProviderRequest(
      uri: uri,
      headers: <String, String>{
        'Content-Type': 'application/json',
        'x-goog-api-key': apiKey,
      },
      body: <String, Object?>{
        'systemInstruction': <String, Object?>{
          'parts': <Object?>[
            <String, Object?>{'text': systemPrompt},
          ],
        },
        'contents': <Object?>[
          <String, Object?>{
            'role': 'user',
            'parts': geminiParts(userContent, images),
          },
        ],
        'generationConfig': <String, Object?>{
          'responseMimeType': 'application/json',
          'responseSchema': responseSchema ?? geminiCardSchema(),
          'maxOutputTokens': maxOutputTokens,
          'temperature': ?temperature,
        },
      },
    );
  }

  @override
  ProviderRawResponse parseResponse(Map<String, Object?> json) {
    final promptFeedback = jsonObjectOrNull(json['promptFeedback']);
    final blockReason = promptFeedback?['blockReason'];
    if (blockReason is String && blockReason.isNotEmpty) {
      throw const GenerationException(
        GenerationErrorCode.refused,
        failureReason: GenerationFailureReason.safety,
      );
    }

    final rawCandidates = json['candidates'];
    if (rawCandidates == null) {
      throw const GenerationException(GenerationErrorCode.emptyResponse);
    }
    final candidates = jsonListOrNull(rawCandidates);
    if (candidates == null) {
      throw invalidProviderResponse('Gemini', 'candidates не список');
    }
    if (candidates.isEmpty) {
      throw const GenerationException(GenerationErrorCode.emptyResponse);
    }
    final candidate = jsonObjectOrNull(candidates.first);
    if (candidate == null) {
      throw invalidProviderResponse('Gemini', 'candidates[0] не объект');
    }

    // TASK 04: `MAX_TOKENS` — обрыв вывода, а не отказ: полные карточки из
    // прерванного JSON спасает сервис.
    final finishReason = candidate['finishReason'];
    final bool truncated = finishReason == 'MAX_TOKENS';
    if (finishReason is String &&
        _refusalFinishReasons.contains(finishReason)) {
      throw const GenerationException(
        GenerationErrorCode.refused,
        failureReason: GenerationFailureReason.safety,
      );
    }

    final content = jsonObjectOrNull(candidate['content']);
    if (content == null) {
      if (truncated) {
        throw const GenerationException(GenerationErrorCode.truncated);
      }
      throw const GenerationException(GenerationErrorCode.emptyResponse);
    }
    final rawParts = content['parts'];
    if (rawParts == null) {
      if (truncated) {
        throw const GenerationException(GenerationErrorCode.truncated);
      }
      throw const GenerationException(GenerationErrorCode.emptyResponse);
    }
    final parts = jsonListOrNull(rawParts);
    if (parts == null) {
      throw invalidProviderResponse(
        'Gemini',
        'candidates[0].content.parts не список',
      );
    }
    final buffer = StringBuffer();
    for (final rawPart in parts) {
      final part = jsonObjectOrNull(rawPart);
      if (part == null) {
        throw invalidProviderResponse(
          'Gemini',
          'candidates[0].content.parts[] не объект',
        );
      }
      final text = part['text'];
      if (text == null) continue;
      if (text is! String) {
        throw invalidProviderResponse(
          'Gemini',
          'candidates[0].content.parts[].text не строка',
        );
      }
      buffer.write(text);
    }
    final cardsJson = buffer.toString();
    if (cardsJson.trim().isEmpty) {
      if (truncated) {
        throw const GenerationException(GenerationErrorCode.truncated);
      }
      throw const GenerationException(GenerationErrorCode.emptyResponse);
    }
    return ProviderRawResponse(
      cardsJson: cardsJson,
      usage: _parseUsage(json['usageMetadata']),
      truncated: truncated,
    );
  }
}

TokenUsage _parseUsage(Object? value) {
  final usage = jsonObjectOrNull(value);
  if (usage == null) return const TokenUsage();
  return TokenUsage(
    promptTokens: jsonIntOrNull(usage['promptTokenCount']),
    completionTokens: jsonIntOrNull(usage['candidatesTokenCount']),
    totalTokens: jsonIntOrNull(usage['totalTokenCount']),
  );
}
