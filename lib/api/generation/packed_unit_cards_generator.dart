/// Генератор карточек P4 с упаковкой юнитов (S2-R2).
///
/// Цикл P4 присылает [RoundRequest] с запросами по юнитам; этот генератор
/// группирует юниты одного документа в паки ([planUnitPacks]) и делает **один**
/// HTTP-вызов на пак. Ответ остаётся каноническим A8.4 (`{"cards":[…],
/// "source_exhausted":…, "shortfall_reason":…}`) — схема и парсер не меняются:
/// раскладку карточек по юнитам выполняет приложение ([routePackReply]) тем же
/// предикатом цитаты, что и приёмка, поэтому `crossUnitLeak == 0` по
/// построению.
///
/// Совместимость: пак из одного юнита (и весь запрос без паков) делегируется
/// старому [UnitCardsGenerator] — байты запроса и число вызовов прежние (S1).
/// Юниты с изображениями/вложениями не упаковываются (GH-04).
///
/// Предохранитель: если на первых двух паках доля карточек без подтверждённой
/// цитаты (`unrouted`) выше [kPackUnsafeUnroutedShare], остаток прогона
/// обслуживается по одному юниту — упаковка не должна ронять качество, если
/// модель не держит блоки `<units>`.
library;

import 'dart:math' as math;

import 'package:tezo/api/generation/cards_part_generator.dart';
import 'package:tezo/api/generation/payload_card_caller.dart';
import 'package:tezo/api/generation/unit_cards_generator.dart';
import 'package:tezo/domain/generation/acceptance/pipeline.dart';
import 'package:tezo/domain/generation/acceptance/round_loop.dart';
import 'package:tezo/domain/generation/coverage/coverage_prompt.dart';
import 'package:tezo/domain/generation/document_image.dart';
import 'package:tezo/domain/generation/generation_attachment.dart';
import 'package:tezo/domain/generation/generation_request.dart';
import 'package:tezo/domain/generation/generation_result.dart';
import 'package:tezo/domain/generation/plan/selected_units.dart';
import 'package:tezo/domain/generation/plan/unit.dart';
import 'package:tezo/domain/generation/plan/unit_pack.dart';
import 'package:tezo/domain/generation/provider_account.dart';
import 'package:tezo/domain/generation/shortfall_reason.dart';
import 'package:tezo/domain/generation/token_estimator.dart';

/// Доля `unrouted` на первых двух паках, после которой упаковка выключается.
const double kPackUnsafeUnroutedShare = 0.35;

/// Бюджет `<coverage>` пака в токен-эквивалентах (2 × одиночный лимит).
const int kPackCoverageTokenBudget = 2 * kCoveragePromptTokenLimit;

/// Генератор карточек с упаковкой юнитов в общий cards-вызов.
class PackedUnitCardsGenerator implements GenerationRoundGenerator {
  /// Создаёт генератор; параметры совпадают с [UnitCardsGenerator].
  PackedUnitCardsGenerator({
    required this.caller,
    required this.account,
    required Map<String, Unit> units,
    this.wishes,
    this.attachments = const <GenerationAttachment>[],
    this.documentImagesByUnit = const <String, List<DocumentImage>>{},
    this.outputTokensPerCard = kRoundDefaultOutputTokensPerCard,
    this.concurrency = kUnitGenerationConcurrency,
    this.limits = const UnitPackLimits(),
  }) : _units = Map<String, Unit>.unmodifiable(units),
       assert(concurrency >= 1, 'Конкурентность должна быть не меньше 1');

  /// Production-сервис вызова модели.
  final PayloadCardCaller caller;

  /// Аккаунт провайдера.
  final ProviderAccount account;

  /// Пожелания пользователя.
  final String? wishes;

  /// Вложения запуска.
  final List<GenerationAttachment> attachments;

  /// Каталог изображений документа по юнитам (GH-04).
  final Map<String, List<DocumentImage>> documentImagesByUnit;

  /// Оценка вывода на карточку при расчёте `max_tokens`.
  final int outputTokensPerCard;

  /// Сколько паков запрашивается одновременно.
  final int concurrency;

  /// Лимиты упаковки.
  final UnitPackLimits limits;

  final Map<String, Unit> _units;

  TokenUsage? _usage;

  /// Суммарный расход провайдера за прогон; `null` — ни один ответ не сообщил.
  TokenUsage? get usage => _usage;

  int _httpCalls = 0;

  /// Сколько HTTP-вызовов сделано (включая повторы после обрыва).
  int get httpCalls => _httpCalls;

  int _returnedCards = 0;

  /// Сколько карточек вернула модель (прошло схему).
  int get returnedCards => _returnedCards;

  final Map<String, int> _returnedByUnit = <String, int>{};

  /// Сколько карточек модели пришлось на каждый юнит.
  Map<String, int> get returnedByUnit =>
      Map<String, int>.unmodifiable(_returnedByUnit);

  int _packs = 0;

  /// Сколько паков (2+ юнита) обслужено одним HTTP-вызовом каждый.
  int get packs => _packs;

  int _unroutedCards = 0;

  /// Карточки, цитата которых не найдена ни в одном юните пака.
  int get unroutedCards => _unroutedCards;

  int _orderViolations = 0;

  /// Случаи «модель вернулась к предыдущему блоку».
  int get orderViolations => _orderViolations;

  int _overQuotaDropped = 0;

  /// Карточки сверх квоты своего юнита (цикл отсечёт их по слоту).
  int get overQuotaDropped => _overQuotaDropped;

  var _packedCallsSeen = 0;
  var _packedCardsSeen = 0;
  var _packUnsafe = false;

  /// Предохранитель: упаковка небезопасна (модель не держит блоки), остаток
  /// прогона обслуживается по одному юниту.
  bool get packUnsafe => _packUnsafe;

  @override
  Future<RoundReply> generate(RoundRequest request) async {
    // Раунд починки требует протокола правки, которого здесь нет (drop-only,
    // ADR-072/L271): проверяем до запросов, как [UnitCardsGenerator].
    for (final UnitCardRequest unitRequest in request.units) {
      if (unitRequest.repairItems.isNotEmpty) {
        throw UnsupportedError(
          'Раунд починки P6 требует адаптера критика: в генераторе юнитов '
          'протокола правки нет',
        );
      }
    }

    final List<UnitPack> packs = planUnitPacks(
      request.units,
      _units,
      limits: limits,
      documentImagesByUnit: documentImagesByUnit,
      attachments: attachments,
    );
    final bool hasPacked = packs.any(
      (UnitPack pack) => pack.units.length >= limits.minUnits,
    );
    if (!hasPacked) {
      // S1 и любой запрос без паков: байт-в-байт прежний генератор.
      return _delegate(request);
    }

    final Map<String, UnitReply> replies = <String, UnitReply>{};
    var calls = 0;
    var next = 0;

    Future<void> worker() async {
      while (true) {
        final int index = next;
        next++;
        if (index >= packs.length) return;
        final _PackOutcome outcome = await _runPack(packs[index]);
        calls += outcome.calls;
        for (final UnitReply reply in outcome.replies) {
          replies[reply.unitId] = reply;
        }
      }
    }

    final int workers = math.max(1, math.min(concurrency, packs.length));
    await Future.wait(<Future<void>>[
      for (var index = 0; index < workers; index++) worker(),
    ]);

    _httpCalls += calls;
    return RoundReply(
      units: <UnitReply>[
        for (final UnitCardRequest unitRequest in request.units)
          replies[unitRequest.unitId] ??
              UnitReply(unitId: unitRequest.unitId, fewFacts: true),
      ],
      httpCalls: calls,
    );
  }

  /// Запрос целиком через старый генератор (S1: байты и вызовы те же).
  Future<RoundReply> _delegate(RoundRequest request) async {
    final UnitCardsGenerator generator = _newSingleGenerator();
    final RoundReply reply = await generator.generate(request);
    _absorb(generator);
    return reply;
  }

  /// Новый [UnitCardsGenerator] на один паковый или одиночный запрос.
  ///
  /// Создаётся на вызов, а не переиспользуется: счётчики старого генератора
  /// кумулятивны, а здесь переносятся ровно дельты одного запроса.
  UnitCardsGenerator _newSingleGenerator() => UnitCardsGenerator(
    caller: caller,
    account: account,
    units: _units,
    wishes: wishes,
    attachments: attachments,
    documentImagesByUnit: documentImagesByUnit,
    outputTokensPerCard: outputTokensPerCard,
    concurrency: concurrency,
  );

  /// Переносит счётчики отдельного генератора в суммарные.
  void _absorb(UnitCardsGenerator generator) {
    final TokenUsage? usage = generator.usage;
    if (usage != null) {
      _usage = CardsPartGenerator.addUsage(_usage, usage);
    }
    _httpCalls += generator.httpCalls;
    _returnedCards += generator.returnedCards;
    for (final MapEntry<String, int> entry
        in generator.returnedByUnit.entries) {
      _returnedByUnit[entry.key] =
          (_returnedByUnit[entry.key] ?? 0) + entry.value;
    }
  }

  /// Один юнит в изоляции; возвращает ответ и число HTTP-вызовов.
  Future<({UnitReply reply, int calls})> _singleOutcome(
    UnitCardRequest request,
  ) async {
    final UnitCardsGenerator generator = _newSingleGenerator();
    final UnitReply reply = await generator.generateSingleUnit(request);
    _absorb(generator);
    return (reply: reply, calls: generator.httpCalls);
  }

  /// Пак: один cards-вызов на несколько юнитов или одиночные запросы.
  Future<_PackOutcome> _runPack(UnitPack pack) async {
    if (_packUnsafe || pack.units.length < limits.minUnits) {
      final List<UnitReply> replies = <UnitReply>[];
      var calls = 0;
      for (final UnitCardRequest request in pack.units) {
        final ({UnitReply reply, int calls}) outcome = await _singleOutcome(
          request,
        );
        replies.add(outcome.reply);
        calls += outcome.calls;
      }
      return _PackOutcome(replies: replies, calls: calls);
    }

    final List<Unit> packUnits = <Unit>[
      for (final UnitCardRequest request in pack.units) _units[request.unitId]!,
    ];
    final SelectedUnits selected = SelectedUnits(units: packUnits);
    final CardsPartGenerator parts = CardsPartGenerator(
      caller: caller,
      account: account,
      wishes: wishes,
      outputTokensPerCard: outputTokensPerCard,
    );
    final CardsPartResult result = await parts.generate(
      materialsText: selected.renderMaterials(),
      coverageBlock: _coverageOf(pack.units),
      outline: selected.renderOutline(),
      limit: pack.requestedCards,
      unitQuotas: <GenerationUnitQuota>[
        for (final UnitCardRequest request in pack.units)
          GenerationUnitQuota(unitId: request.unitId, cards: request.requested),
      ],
    );
    final PackRoutingResult routed = routePackReply(
      packUnits: pack.units,
      units: _units,
      cards: result.payloads,
    );

    // §5.4: fewFacts — только когда модель сказала «материала мало», пак
    // недодал в сумме и **именно этот** юнит не получил ни карточки.
    final bool packSaidFewFacts = result.shortfall == ShortfallReason.fewFacts;
    final bool packUnderDelivered =
        result.payloads.length < pack.requestedCards;
    final List<UnitReply> replies = <UnitReply>[];
    for (var index = 0; index < pack.units.length; index++) {
      final UnitCardRequest request = pack.units[index];
      final List<Map<String, Object?>> cards =
          routed.cardsByUnit[request.unitId] ?? const <Map<String, Object?>>[];
      replies.add(
        UnitReply(
          unitId: request.unitId,
          cards: <AcceptanceCard>[
            for (final Map<String, Object?> payload in cards)
              AcceptanceCard(payload, sourceUnitId: request.unitId),
          ],
          fewFacts: packSaidFewFacts && packUnderDelivered && cards.isEmpty,
          // duplicates/outOfScope не освобождают квоту (GH-02).
          shortfallReason: null,
          // Точную принадлежность оборванного ответа восстановить нельзя:
          // считаем обрыв ровно один раз на пак (первый юнит).
          truncatedChunks: index == 0 && result.truncated ? 1 : 0,
          salvagedCards: index == 0 ? result.salvagedCards : 0,
        ),
      );
    }

    final TokenUsage usage = result.usage;
    _usage = CardsPartGenerator.addUsage(_usage, usage);
    _returnedCards += result.payloads.length;
    for (final MapEntry<String, List<Map<String, Object?>>> entry
        in routed.cardsByUnit.entries) {
      _returnedByUnit[entry.key] =
          (_returnedByUnit[entry.key] ?? 0) + entry.value.length;
    }
    _packs++;
    _packedCallsSeen++;
    _packedCardsSeen += result.payloads.length;
    _unroutedCards += routed.unrouted;
    _orderViolations += routed.orderViolations;
    _overQuotaDropped += routed.overQuotaDropped;
    if (!_packUnsafe &&
        _packedCallsSeen >= 2 &&
        _packedCardsSeen > 0 &&
        _unroutedCards / _packedCardsSeen > kPackUnsafeUnroutedShare) {
      _packUnsafe = true;
    }
    return _PackOutcome(replies: replies, calls: result.calls);
  }

  /// `<coverage>` пака: блоки юнитов с меткой; при переполнении — с конца.
  String _coverageOf(List<UnitCardRequest> units) {
    const TokenEstimator estimator = TokenEstimator();
    final List<String> blocks = <String>[];
    for (final UnitCardRequest request in units) {
      final String block = request.coverageBlock.trim();
      if (block.isEmpty) continue;
      blocks.add('юнит ${request.unitId} → $block');
    }
    while (blocks.isNotEmpty &&
        estimator.estimate(blocks.join('\n')) > kPackCoverageTokenBudget) {
      blocks.removeLast();
    }
    return blocks.join('\n');
  }
}

/// Итог обслуживания одного пака.
final class _PackOutcome {
  const _PackOutcome({required this.replies, required this.calls});

  /// Ответ на каждый юнит пака (в порядке пака).
  final List<UnitReply> replies;

  /// Сколько HTTP-вызовов сделано.
  final int calls;
}
