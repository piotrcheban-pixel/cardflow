/// HTTP-генератор карточек по юнитам P1 для цикла раундов P4.
///
/// Цикл P4 присылает [RoundRequest] — запросы по юнитам с готовым `<coverage>`
/// и квотой; порт обязан вернуть `UnitReply` **на каждый** запрошенный юнит.
/// Здесь один запрос провайдера на юнит: материал — только текст этого юнита
/// (`SelectedUnits.renderMaterials`, P1), поэтому текст другого юнита физически
/// не может попасть в промпт.
///
/// Генерация идёт через **production-сервис** (`CardGenerationService`) — тот
/// же, что у legacy-пути: промпт `gen-ru-v13`, каноническая схема A8.4,
/// лестница совместимости ADR-021, повтор/таймауты транспорта. Новых правил
/// здесь нет; приложение лишь собирает сообщение по юниту и забирает **сырые**
/// карточки через `payloadSink` для конвейера приёмки P4/P5.
library;

import 'dart:math' as math;

import 'package:cardflow/api/generation/payload_card_caller.dart';
import 'package:cardflow/domain/generation/acceptance/round_loop.dart';
import 'package:cardflow/domain/generation/acceptance/pipeline.dart';
import 'package:cardflow/domain/generation/generation_error.dart';
import 'package:cardflow/domain/generation/generation_request.dart';
import 'package:cardflow/domain/generation/generation_result.dart';
import 'package:cardflow/domain/generation/plan/selected_units.dart';
import 'package:cardflow/domain/generation/plan/unit.dart';
import 'package:cardflow/domain/generation/provider_account.dart';
import 'package:cardflow/domain/generation/shortfall_reason.dart';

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

/// Генератор карточек по юнитам P1 (порт [GenerationRoundGenerator]).
class UnitCardsGenerator implements GenerationRoundGenerator {
  /// Создаёт генератор.
  ///
  /// [units] — все выбранные юниты плана по id: материал запроса не может
  /// выйти за их текст. [wishes] — пожелания пользователя (передаются как есть,
  /// ограничение уже применено к юнитам).
  UnitCardsGenerator({
    required this.caller,
    required this.account,
    required Map<String, Unit> units,
    this.wishes,
    this.outputTokensPerCard = kRoundDefaultOutputTokensPerCard,
  }) : _units = Map<String, Unit>.unmodifiable(units);

  /// Production-сервис вызова модели.
  final PayloadCardCaller caller;

  /// Аккаунт провайдера (протокол, адрес, модель).
  final ProviderAccount account;

  /// Пожелания пользователя (мягкий текст, ограничение — в юнитах).
  final String? wishes;

  /// Оценка вывода на карточку при расчёте `max_tokens`.
  final int outputTokensPerCard;

  final Map<String, Unit> _units;

  TokenUsage? _usage;

  /// Суммарный расход провайдера за прогон; `null` — ни один ответ не сообщил.
  TokenUsage? get usage => _usage;

  int _httpCalls = 0;

  /// Сколько HTTP-вызовов сделано.
  int get httpCalls => _httpCalls;

  int _returnedCards = 0;

  /// Сколько карточек вернула модель (прошло схему, включая отклонённые позже).
  int get returnedCards => _returnedCards;

  final Map<String, int> _returnedByUnit = <String, int>{};

  /// Сколько карточек модели пришлось на каждый юнит.
  Map<String, int> get returnedByUnit =>
      Map<String, int>.unmodifiable(_returnedByUnit);

  @override
  Future<RoundReply> generate(RoundRequest request) async {
    final List<UnitReply> replies = <UnitReply>[];
    var httpCalls = 0;
    for (final UnitCardRequest unitRequest in request.units) {
      if (unitRequest.repairItems.isNotEmpty) {
        // P6: раунд починки требует протокола правки, которого в генераторе
        // юнитов нет (production работает drop-only, ADR-072/L271). Молча
        // вернуть пустоту значило бы объявить материал исчерпанным вместо
        // ошибки конфигурации.
        throw UnsupportedError(
          'Раунд починки P6 требует адаптера критика: в генераторе юнитов '
          'протокола правки нет',
        );
      }
      final Unit? unit = _units[unitRequest.unitId];
      if (unit == null) {
        // Юнит запрошен, но текста нет (ошибка плана) — не выдумываем материал.
        replies.add(UnitReply(unitId: unitRequest.unitId, fewFacts: true));
        continue;
      }
      final SelectedUnits selected = SelectedUnits(units: <Unit>[unit]);
      final String materials = selected.renderMaterials();
      final String outline = selected.renderOutline();
      final List<Map<String, Object?>> payloads = <Map<String, Object?>>[];
      var fewFacts = false;
      var remaining = unitRequest.requested;
      while (remaining > 0) {
        // Большая квота юнита не умещается в один ответ: части делятся по
        // [kRoundMaxCardsPerRequest], ответы склеиваются в один `UnitReply`.
        final int part = remaining < kRoundMaxCardsPerRequest
            ? remaining
            : kRoundMaxCardsPerRequest;
        final _UnitPartResult result = await _generatePart(
          unitId: unitRequest.unitId,
          materials: materials,
          outline: outline,
          coverageBlock: unitRequest.coverageBlock,
          limit: part,
        );
        httpCalls += result.calls;
        _usage = _addUsage(_usage, result.usage);
        payloads.addAll(result.payloads);
        fewFacts = fewFacts || result.shortfall != null;
        if (result.payloads.length < part) break;
        remaining -= part;
      }
      _returnedCards += payloads.length;
      _returnedByUnit[unitRequest.unitId] =
          (_returnedByUnit[unitRequest.unitId] ?? 0) + payloads.length;
      replies.add(
        UnitReply(
          unitId: unitRequest.unitId,
          cards: <AcceptanceCard>[
            for (final Map<String, Object?> payload in payloads)
              AcceptanceCard(payload, sourceUnitId: unitRequest.unitId),
          ],
          // Модель сообщила причину недобора (`shortfall_reason`): цикл сам
          // решает, когда юнит исчерпан (zero cards → серия fewFacts).
          fewFacts: fewFacts,
        ),
      );
    }
    _httpCalls += httpCalls;
    return RoundReply(units: replies, httpCalls: httpCalls);
  }

  /// Один запрос части квоты юнита; обрыв по лимиту — повтор с большим лимитом.
  ///
  /// Модель с рассуждением может потратить весь `max_tokens` на reasoning и
  /// вернуть пустой `content`; повтор с удвоенным лимитом спасает ответ, не
  /// меняя материал и не удваивая заказ.
  Future<_UnitPartResult> _generatePart({
    required String unitId,
    required String materials,
    required String outline,
    required String coverageBlock,
    required int limit,
  }) async {
    var maxOutputTokens = _maxOutputTokensFor(limit);
    var calls = 0;
    while (true) {
      final List<Map<String, Object?>> payloads = <Map<String, Object?>>[];
      ShortfallReason? shortfall;
      calls++;
      try {
        final GenerationResult result = await caller.generate(
          GenerationRequest(
            account: account,
            materialsText: materials,
            limit: limit,
            wishes: wishes,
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
        return _UnitPartResult(
          payloads: List<Map<String, Object?>>.unmodifiable(payloads),
          shortfall: shortfall,
          usage: result.usage,
          calls: calls,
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
  int _maxOutputTokensFor(int requested) {
    final int estimate =
        math.max(1, requested) * outputTokensPerCard +
        kRoundOutputReserveTokens;
    final int? accountLimit = account.maxOutputTokens;
    if (accountLimit == null || accountLimit <= 0) return estimate;
    return math.min(estimate, accountLimit);
  }

  /// Сумма расхода: неизвестное слагаемое делает сумму неизвестной, а не нулём
  /// (правило `TokenUsage` production-пути).
  static TokenUsage? _addUsage(TokenUsage? left, TokenUsage right) {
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

/// Итог одного запроса части квоты.
class _UnitPartResult {
  const _UnitPartResult({
    required this.payloads,
    required this.shortfall,
    required this.usage,
    required this.calls,
  });

  /// Сырые карточки ответа (после схемы).
  final List<Map<String, Object?>> payloads;

  /// Причина недобора из ответа (`shortfall_reason`).
  final ShortfallReason? shortfall;

  /// Расход провайдера.
  final TokenUsage usage;

  /// Сколько HTTP-вызовов сделано (включая повтор после обрыва).
  final int calls;
}
