/// Один запрос части квоты юнита и повтор после обрыва ответа.
///
/// Общий механизм P-пути: и генератор материалов (`UnitCardsGenerator`), и
/// генератор без материала (`PromptOnlyCardsGenerator`) шлют модель одним и
/// тем же production-сервисом `PayloadCardCaller`, режут заказ на части
/// [kRoundMaxCardsPerRequest] и повторяют обрыв по лимиту вывода с
/// [kRoundMinRetryOutputTokens]×2 (не более [kRoundRetryOutputTokens] и лимита
/// аккаунта).
library;

import 'dart:math' as math;

import 'package:tezo/api/generation/payload_card_caller.dart';
import 'package:tezo/domain/generation/document_image.dart';
import 'package:tezo/domain/generation/generation_attachment.dart';
import 'package:tezo/domain/generation/generation_error.dart';
import 'package:tezo/domain/generation/generation_request.dart';
import 'package:tezo/domain/generation/generation_result.dart';
import 'package:tezo/domain/generation/provider_account.dart';
import 'package:tezo/domain/generation/reasoning_mode.dart';
import 'package:tezo/domain/generation/shortfall_reason.dart';

/// Запас вывода поверх оценки «карточка × N» (служебные поля ответа).
///
/// S2-R3-2: 2048 → 512. Запас покрывает корень JSON (15–59 символов), запятые
/// и разброс длин карточек; 2048 был рассчитан на рассуждение, которое теперь
/// учитывается отдельным [kRoundReasoningFloorTokens] и только при включённом
/// reasoning (S2-R3-plan §4.2).
const int kRoundOutputReserveTokens = 512;

/// Сколько токенов вывода оценивать на карточку, если аккаунт не сообщает.
///
/// S2-R3-2: 700 → 250 — измеренный видимый ответ карточки (`source_excerpt` +
/// `front`/`back`/`hint`/`tags`/`image`, живой прогон S2-R3-plan §1.1). Прежние
/// 700 включали рассуждение и давали «запас 1,0» на N=1: 10,3 % ответов
/// упирались в `max_tokens` (§4.1). Минимальная оценка — 250 × 1,2 = 300, т.е.
/// ровно `GenerationPlanningConfig.tokensPerCard` плана.
const int kRoundDefaultOutputTokensPerCard = 250;

/// Сколько карточек просить в одном ответе: большая квота юнита делится.
///
/// P3 (ADR-096): 15 → 25. Системный промпт (27 929 симв. ≈ 11 тыс. токенов)
/// уходит в каждом запросе, поэтому квота 50 — это 4 запроса с промптом при
/// 15 карточках и только 2 при 25: минус ~56 тыс. симв. входа на прогон.
/// Бюджет вывода это позволяет: 25 × 250 × 1,2 + 512 = 8 012 < 8 192
/// (`maxOutputTokens` DeepSeek по умолчанию); обрыв по-прежнему спасается
/// `salvageCards` + добор, приёмка не меняется.
const int kRoundMaxCardsPerRequest = 25;

/// Потолок лимита вывода повторного запроса после обрыва `truncated`
/// (рассуждение модели съело `max_tokens`, а `content` пришёл пустым).
///
/// S2-R3-2: сам повтор больше не прыгает сразу на 32 768 (это стоило до ¥0,13
/// за инцидент) — лимит эскалируется от текущего; 32 768 остаётся верхней
/// границей и потолком для аккаунтов без `maxOutputTokens`.
const int kRoundRetryOutputTokens = 32768;

/// Нижняя граница `max_tokens` одного запроса части (S2-R3-2).
///
/// Ниже неё служебный резерв и разброс длин карточек теряют смысл: запрос
/// N=1 при выключенном рассуждении оценивается в 812 токенов и поднимается
/// до 1024.
const int kRoundMinOutputTokens = 1024;

/// Минимум лимита повторного запроса после обрыва (S2-R3-2).
const int kRoundMinRetryOutputTokens = 2048;

/// Резерв на рассуждение модели при **включённом** reasoning (S2-R3-2).
///
/// p99 измеренного рассуждения на вызов в живом прогоне — 3 568 токенов
/// (S2-R3-plan §4.1), 4 500 = 3 568 × 1,26. При `ReasoningMode.disabled`
/// резерв равен нулю: рассуждать нечего.
const int kRoundReasoningFloorTokens = 4500;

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
    this.rulesBlock,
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

  /// Блок жёстких правил UICE (`<rules>`); `null` — байты промпта не меняются.
  final String? rulesBlock;

  /// Выполняет запрос части [limit] карточек.
  ///
  /// Модель с рассуждением может потратить весь `max_tokens` на reasoning и
  /// вернуть пустой `content`; повтор с удвоенным лимитом спасает ответ, не
  /// меняя материал и не удваивая заказ.
  ///
  /// [alreadyCreated] — компактный дайджест front-ов своего юнита (S3-A1.4);
  /// [reasoningOverride] — гибридный режим запроса (S3-A2.4), `null` — режим
  /// аккаунта; [skeletonBlock] — подсказка `<skeleton>` юнита (W4), `null` —
  /// блока нет. Все поля уходят в [GenerationRequest] без изменений.
  Future<CardsPartResult> generate({
    required String materialsText,
    required String coverageBlock,
    required String outline,
    required int limit,
    List<GenerationUnitQuota> unitQuotas = const <GenerationUnitQuota>[],
    String? alreadyCreated,
    ReasoningMode? reasoningOverride,
    String? skeletonBlock,
  }) async {
    var maxOutputTokens = maxOutputTokensFor(limit);
    var retried = false;
    // S3: редкий сбой модели — невалидный JSON при finish_reason=stop (наблюдался
    // на юните с выключенным рассуждением: 1 из 30 вызовов S0). Один повтор тем
    // же лимитом дешевле, чем упавший прогон; второй сбой — ошибка фрагмента.
    var retriedJson = false;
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
            alreadyCreated: alreadyCreated,
            reasoningOverride: reasoningOverride,
            rulesBlock: rulesBlock,
            skeletonBlock: skeletonBlock,
            maxOutputTokens: maxOutputTokens,
            unitQuotas: unitQuotas,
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
        if (error.code == GenerationErrorCode.invalidResponse && !retriedJson) {
          retriedJson = true;
          continue;
        }
        // Один повтор на часть: второй обрыв — уже ошибка фрагмента. Раньше
        // условие «лимит < 32768» после первого повтора (сразу 32768) давало
        // ровно один повтор; при эскалации это надо фиксировать явно.
        final bool retryable =
            error.code == GenerationErrorCode.truncated && !retried;
        if (!retryable) rethrow;
        retried = true;
        final int nextLimit = retryOutputTokensFor(maxOutputTokens);
        // Если лимит аккаунта не даёт увеличить вывод, повтор — идентичный
        // платный запрос с тем же обрывом (S2-R312 review, minor). Не повторяем.
        if (nextLimit <= maxOutputTokens) rethrow;
        maxOutputTokens = nextLimit;
      }
    }
  }

  /// Лимит вывода запроса (S2-R3-2, S2-R3-plan §4.2):
  /// `clamp(ceil(N × tpc × 1,2) + 512 + reasoningFloor, 1024, лимит аккаунта)`.
  ///
  /// Резерв рассуждения ([kRoundReasoningFloorTokens]) добавляется только при
  /// включённом reasoning: baseline после A6 — `providerDefault` (рассуждение
  /// включено), а явный `disabled` аккаунта (шов R3-1) убирает резерв.
  /// `max_tokens` не тарифицируется — щедрый лимит при включённом reasoning
  /// бесплатен, а дешёвый при выключенном убирает пустые ретраи.
  int maxOutputTokensFor(int requested) {
    final int cards = math.max(1, requested);
    // ceil(cards × tpc × 1,2) целочисленно, без плавающей точки.
    final int answer = (cards * outputTokensPerCard * 12 + 9) ~/ 10;
    final int reasoningFloor = account.effectiveReasoning.isDisabled
        ? 0
        : kRoundReasoningFloorTokens;
    final int estimate = answer + kRoundOutputReserveTokens + reasoningFloor;
    final int upper = _upperOutputTokens();
    // Нижняя граница не выше верхней: у аккаунта с лимитом < 1024 (ошибочная
    // настройка) запрос всё равно не должен падать на clamp.
    final int lower = math.min(kRoundMinOutputTokens, upper);
    return math.min(math.max(estimate, lower), upper);
  }

  /// Лимит повтора после обрыва: эскалация от текущего, не больше удвоенного и
  /// не выше лимита аккаунта (и потолка [kRoundRetryOutputTokens]).
  ///
  /// Прежний повтор сразу просил 32 768 — в 16 раз больше плана для N=2 и до
  /// ¥0,13 за инцидент (§4.1); при этом лимит аккаунта игнорировался.
  int retryOutputTokensFor(int current) {
    final int escalated = math.max(current * 2, kRoundMinRetryOutputTokens);
    final int? accountLimit = account.maxOutputTokens;
    final int capped = accountLimit == null || accountLimit <= 0
        ? escalated
        : math.min(escalated, accountLimit);
    return math.min(capped, kRoundRetryOutputTokens);
  }

  /// Верхняя граница `max_tokens`: лимит аккаунта, а без него — потолок повтора.
  int _upperOutputTokens() {
    final int? accountLimit = account.maxOutputTokens;
    if (accountLimit == null || accountLimit <= 0) {
      return kRoundRetryOutputTokens;
    }
    return math.min(accountLimit, kRoundRetryOutputTokens);
  }

  /// Сумма расхода: неизвестное слагаемое делает сумму неизвестной, а не нулём
  /// (правило `TokenUsage` production-пути). cache-hit/cache-miss складываются
  /// отдельно: без них отчёт не может посчитать реальную цену прогона
  /// (S2-DoD-4).
  static TokenUsage? addUsage(TokenUsage? left, TokenUsage right) {
    if (left == null) return right;
    return TokenUsage(
      promptTokens: _addNullable(left.promptTokens, right.promptTokens),
      completionTokens: _addNullable(
        left.completionTokens,
        right.completionTokens,
      ),
      totalTokens: _addNullable(left.totalTokens, right.totalTokens),
      cacheHitTokens: _addNullable(left.cacheHitTokens, right.cacheHitTokens),
      cacheMissTokens: _addNullable(
        left.cacheMissTokens,
        right.cacheMissTokens,
      ),
      reasoningTokens: _addNullable(
        left.reasoningTokens,
        right.reasoningTokens,
      ),
    );
  }

  static int? _addNullable(int? left, int? right) {
    if (left == null || right == null) return null;
    return left + right;
  }
}
