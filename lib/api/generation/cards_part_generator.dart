/// Один запрос части квоты юнита и повтор после обрыва ответа.
///
/// Общий механизм P-пути: и генератор материалов (`UnitCardsGenerator`), и
/// генератор без материала (`PromptOnlyCardsGenerator`) шлют модель одним и
/// тем же production-сервисом `PayloadCardCaller`, режут заказ на части
/// [kRoundMaxCardsPerRequest] и повторяют обрыв по лимиту вывода с
/// [kRoundRetryOutputTokens].
library;

import 'dart:math' as math;

import 'package:tezo/api/generation/payload_card_caller.dart';
import 'package:tezo/domain/generation/document_image.dart';
import 'package:tezo/domain/generation/generation_attachment.dart';
import 'package:tezo/domain/generation/generation_error.dart';
import 'package:tezo/domain/generation/generation_request.dart';
import 'package:tezo/domain/generation/generation_result.dart';
import 'package:tezo/domain/generation/provider_account.dart';
import 'package:tezo/domain/generation/shortfall_reason.dart';

/// Запас вывода поверх оценки «карточка × N» (служебные поля ответа).
const int kRoundOutputReserveTokens = 2048;

/// Сколько токенов вывода оценивать на карточку, если аккаунт не сообщает.
///
/// Оценка консервативная: `gen-ru-v13` разрешает ответ до 2000 символов, а
/// модель с рассуждением тратит часть `max_tokens` до первого символа ответа.
const int kRoundDefaultOutputTokensPerCard = 700;

/// Сколько карточек просить в одном ответе: большая квота юнита делится.
const int kRoundMaxCardsPerRequest = 15;

/// Лимит вывода повторного запроса после обрыва `truncated` (рассуждение
/// модели съело `max_tokens`, а `content` пришёл пустым).
const int kRoundRetryOutputTokens = 32768;

/// Итог одного запроса части квоты.
class CardsPartResult {
  /// Создаёт итог.
  const CardsPartResult({
    required this.payloads,
    required this.shortfall,
    required this.usage,
    required this.calls,
    this.truncated = false,
    this.salvagedCards = 0,
  });

  /// Сырые карточки ответа (после схемы).
  final List<Map<String, Object?>> payloads;

  /// Причина недобора из ответа (`shortfall_reason`).
  final ShortfallReason? shortfall;

  /// Расход провайдера.
  final TokenUsage usage;

  /// Сколько HTTP-вызовов сделано (включая повтор после обрыва).
  final int calls;

  /// Ответ был оборван по лимиту вывода (карточки частично спасены).
  final bool truncated;

  /// Сколько карточек спасено из оборванного ответа.
  final int salvagedCards;
}

/// Выполняет один запрос части квоты; обрыв по лимиту — повтор с большим
/// лимитом.
class CardsPartGenerator {
  /// Создаёт исполнитель части.
  const CardsPartGenerator({
    required this.caller,
    required this.account,
    this.wishes,
    this.attachments = const <GenerationAttachment>[],
    this.documentImages = const <DocumentImage>[],
    this.outputTokensPerCard = kRoundDefaultOutputTokensPerCard,
  });

  /// Production-сервис вызова модели.
  final PayloadCardCaller caller;

  /// Аккаунт провайдера (протокол, адрес, модель).
  final ProviderAccount account;

  /// Пожелания пользователя.
  final String? wishes;

  /// Вложения части (сканы/изображения своей единицы материала).
  final List<GenerationAttachment> attachments;

  /// Каталог изображений документов части (`<images>`).
  final List<DocumentImage> documentImages;

  /// Оценка вывода на карточку при расчёте `max_tokens`.
  final int outputTokensPerCard;

  /// Выполняет запрос части [limit] карточек.
  ///
  /// Модель с рассуждением может потратить весь `max_tokens` на reasoning и
  /// вернуть пустой `content`; повтор с удвоенным лимитом спасает ответ, не
  /// меняя материал и не удваивая заказ.
  Future<CardsPartResult> generate({
    required String materialsText,
    required String coverageBlock,
    required String outline,
    required int limit,
  }) async {
    var maxOutputTokens = maxOutputTokensFor(limit);
    var calls = 0;
    while (true) {
      final List<Map<String, Object?>> payloads = <Map<String, Object?>>[];
      ShortfallReason? shortfall;
      calls++;
      try {
        final GenerationResult result = await caller.generate(
          GenerationRequest(
            account: account,
            materialsText: materialsText,
            limit: limit,
            wishes: wishes,
            images: attachments,
            documentImages: documentImages,
            coverage: coverageBlock.isEmpty ? null : coverageBlock,
            outline: outline.isEmpty ? null : outline,
            maxOutputTokens: maxOutputTokens,
          ),
          payloadSink:
              (List<Map<String, Object?>> cards, ShortfallReason? reason) {
                payloads.addAll(cards);
                shortfall = reason;
              },
        );
        return CardsPartResult(
          payloads: List<Map<String, Object?>>.unmodifiable(payloads),
          shortfall: shortfall,
          usage: result.usage,
          calls: calls,
          truncated: result.truncated,
          salvagedCards: result.salvagedCards,
        );
      } on GenerationException catch (error) {
        final bool retryable =
            error.code == GenerationErrorCode.truncated &&
            maxOutputTokens < kRoundRetryOutputTokens;
        if (!retryable) rethrow;
        maxOutputTokens = kRoundRetryOutputTokens;
      }
    }
  }

  /// Лимит вывода запроса: оценка «карточка × N» плюс служебный запас.
  int maxOutputTokensFor(int requested) {
    final int estimate =
        math.max(1, requested) * outputTokensPerCard +
        kRoundOutputReserveTokens;
    final int? accountLimit = account.maxOutputTokens;
    if (accountLimit == null || accountLimit <= 0) return estimate;
    return math.min(estimate, accountLimit);
  }

  /// Сумма расхода: неизвестное слагаемое делает сумму неизвестной, а не нулём
  /// (правило `TokenUsage` production-пути).
  static TokenUsage? addUsage(TokenUsage? left, TokenUsage right) {
    if (left == null) return right;
    return TokenUsage(
      promptTokens: _addNullable(left.promptTokens, right.promptTokens),
      completionTokens: _addNullable(
        left.completionTokens,
        right.completionTokens,
      ),
      totalTokens: _addNullable(left.totalTokens, right.totalTokens),
    );
  }

  static int? _addNullable(int? left, int? right) {
    if (left == null || right == null) return null;
    return left + right;
  }
}
