/// Результат генерации карточек (SPEC A8.5 шаг 7, A8.6 счётчик токенов).
library;

import 'package:tezo/domain/generation/generated_card.dart';
import 'package:tezo/domain/generation/generation_provider.dart';
import 'package:tezo/domain/generation/shortfall_reason.dart';

/// Расход токенов провайдером (факт после ответа; оценка до — итерация 3c).
class TokenUsage {
  /// Создаёт расход; неизвестные поля — `null`.
  const TokenUsage({
    this.promptTokens,
    this.completionTokens,
    this.totalTokens,
    this.cacheHitTokens,
    this.cacheMissTokens,
    this.reasoningTokens,
  });

  /// Токены запроса (материалы + системный промпт).
  final int? promptTokens;

  /// Токены ответа модели.
  final int? completionTokens;

  /// Всего токенов, если провайдер сообщает.
  final int? totalTokens;

  /// Токены запроса, попавшие в кэш провайдера
  /// (`usage.prompt_cache_hit_tokens`, K1/COST_PLAN §5).
  ///
  /// [promptTokens] уже включает эти токены (hit **входят**, не складываются);
  /// `null` — провайдер кэш не сообщает.
  final int? cacheHitTokens;

  /// Токены запроса, не попавшие в кэш (`usage.prompt_cache_miss_tokens`).
  ///
  /// Если провайдер не прислал `prompt_tokens`, сумма hit + miss — единственный
  /// источник размера запроса. `null` — провайдер кэш не сообщает.
  final int? cacheMissTokens;

  /// Токены рассуждения модели внутри [completionTokens] (S2-R3-1).
  ///
  /// Источник — `usage.completion_tokens_details.reasoning_tokens` (fallback
  /// `usage.reasoning_tokens`). Рассуждение оплачивается по цене ответа, и без
  /// этого поля «сколько стоило думать» не видно ни в отчёте, ни в живом
  /// стенде. `null` — провайдер таких данных не сообщает.
  final int? reasoningTokens;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is TokenUsage &&
          other.promptTokens == promptTokens &&
          other.completionTokens == completionTokens &&
          other.totalTokens == totalTokens &&
          other.cacheHitTokens == cacheHitTokens &&
          other.cacheMissTokens == cacheMissTokens &&
          other.reasoningTokens == reasoningTokens;

  @override
  int get hashCode => Object.hash(
    promptTokens,
    completionTokens,
    totalTokens,
    cacheHitTokens,
    cacheMissTokens,
    reasoningTokens,
  );

  @override
  String toString() =>
      'TokenUsage(prompt: $promptTokens, completion: $completionTokens, '
      'total: $totalTokens, cacheHit: $cacheHitTokens, '
      'cacheMiss: $cacheMissTokens, reasoning: $reasoningTokens)';
}

/// Результат одного вызова модели: карточки, пометки и расход.
class GenerationResult {
  /// Создаёт результат.
  const GenerationResult({
    required this.provider,
    required this.model,
    required this.promptVersion,
    required this.cards,
    required this.usage,
    this.rejectedCards = 0,
    this.estimatedInputTokens,
    this.estimatedOutputTokens,
    this.estimatorVersion,
    this.sentDocumentImageIds = const <String>[],
    this.skippedDocumentImageIds = const <String>[],
    this.sourceExhausted = false,
    this.shortfallReason,
    this.requestBytes,
    this.truncated = false,
    this.salvagedCards = 0,
  });

  /// Провайдер ответа.
  final GenerationProvider provider;

  /// Модель ответа.
  final String model;

  /// Версия встроенного системного промпта (`generation_jobs.prompt_version`).
  final String promptVersion;

  /// Карточки в порядке ответа модели (с пометками качества A8.4).
  final List<GeneratedCard> cards;

  /// Фактический расход токенов (если провайдер вернул).
  final TokenUsage usage;

  /// Сколько карточек отброшено поштучно (схема/структура), fix-gen Д6.
  final int rejectedCards;

  /// Оценка входа по фактически собранному запросу (TASK 03), эвристика.
  ///
  /// `null` — исполнитель не считал (старый путь/тест). Это **не** факт:
  /// фактический расход — [usage].
  final int? estimatedInputTokens;

  /// Бюджетный резерв вывода, отправленный в запросе (`max_tokens`).
  final int? estimatedOutputTokens;

  /// Версия оценщика, которой посчитан [estimatedInputTokens].
  final String? estimatorVersion;

  /// id изображений документов, реально вошедших image-частями в запрос.
  final List<String> sentDocumentImageIds;

  /// id изображений, исключённых исполнителем (сверх плана) по лимитам.
  final List<String> skippedDocumentImageIds;

  /// Модель сообщила, что материал focus исчерпан (`source_exhausted`, v8).
  final bool sourceExhausted;

  /// Причина недобора карточек (`shortfall_reason`, `gen-ru-v13`).
  ///
  /// `null` — цель `<cards>` достигнута либо причина не указана (старый
  /// промпт/ответ). [sourceExhausted] выводится из `fewFacts`, но остаётся
  /// совместимым с legacy-полем `source_exhausted`.
  final ShortfallReason? shortfallReason;

  /// Фактический размер сериализованного тела запроса, байт (§3.4).
  ///
  /// Это **измерение** готового payload после адаптера (UTF-8 JSON), а не
  /// оценка плана: по нему проверяется `maxRequestBytes`.
  final int? requestBytes;

  /// Ответ модели оборван по лимиту вывода (TASK 04).
  ///
  /// Раньше обрезанный ответ превращался в `GenerationException(truncated)` и
  /// **все** полученные карточки фрагмента терялись. Теперь сервис отдаёт
  /// полные карточки из прерванного JSON, а пайплайн добирает недостачу.
  final bool truncated;

  /// Сколько карточек спасено из оборванного JSON (TASK 04, диагностика).
  ///
  /// `0` — ответ не был оборван или полных частей не нашлось.
  final int salvagedCards;

  @override
  String toString() =>
      'GenerationResult(provider: ${provider.wireName}, model: $model, '
      'cards: ${cards.length}, rejected: $rejectedCards, '
      'truncated: $truncated, promptVersion: $promptVersion)';
}
