/// HTTP-генератор карточек по юнитам P1 для цикла раундов P4.
///
/// Цикл P4 присылает [RoundRequest] — запросы по юнитам с готовым `<coverage>`
/// и квотой; порт обязан вернуть `UnitReply` **на каждый** запрошенный юнит.
/// Запросы по разным юнитам идут **параллельно** с ограниченной
/// конкурентностью [kUnitGenerationConcurrency]: последовательные запросы
/// растягивали 50 карточек на «число юнитов × ожидание модели». Части одной
/// квоты остаются последовательными — иначе модель дублировала бы карточки
/// между частями, а недобор не останавливал бы остаток.
///
/// Материал запроса — только текст своего юнита (`SelectedUnits.renderMaterials`,
/// P1), поэтому текст другого юнита физически не может попасть в промпт.
///
/// Генерация идёт через **production-сервис** (`CardGenerationService`) — тот
/// же, что у P-пути: промпт `gen-ru-v13`, каноническая схема A8.4, лестница
/// совместимости ADR-021, повтор/таймауты транспорта (429 — экспоненциальный
/// backoff `RetryPolicy`). Новых правил здесь нет.
library;

import 'dart:math' as math;

import 'package:cardflow/api/generation/cards_part_generator.dart';
import 'package:cardflow/api/generation/payload_card_caller.dart';
import 'package:cardflow/domain/generation/acceptance/pipeline.dart';
import 'package:cardflow/domain/generation/acceptance/round_loop.dart';
import 'package:cardflow/domain/generation/generation_attachment.dart';
import 'package:cardflow/domain/generation/generation_result.dart';
import 'package:cardflow/domain/generation/plan/selected_units.dart';
import 'package:cardflow/domain/generation/plan/unit.dart';
import 'package:cardflow/domain/generation/provider_account.dart';

export 'cards_part_generator.dart'
    show
        kRoundDefaultOutputTokensPerCard,
        kRoundMaxCardsPerRequest,
        kRoundOutputReserveTokens,
        kRoundRetryOutputTokens;

/// Сколько запросов по юнитам выполняется одновременно.
///
/// 3 — компромисс: заметное ускорение и соблюдение rate limit провайдеров
/// (429 приходит уже на 3–4 одновременных запросах у части аккаунтов; повтор
/// делает `RetryPolicy` транспорта).
const int kUnitGenerationConcurrency = 3;

/// Генератор карточек по юнитам P1 (порт [GenerationRoundGenerator]).
class UnitCardsGenerator implements GenerationRoundGenerator {
  /// Создаёт генератор.
  ///
  /// [units] — все выбранные юниты плана по id: материал запроса не может
  /// выйти за их текст. [wishes] — пожелания пользователя (передаются как есть,
  /// ограничение уже применено к юнитам). [attachments] — вложения запуска:
  /// юниту уходят только файлы с тем же именем, что у его документа.
  UnitCardsGenerator({
    required this.caller,
    required this.account,
    required Map<String, Unit> units,
    this.wishes,
    this.attachments = const <GenerationAttachment>[],
    this.outputTokensPerCard = kRoundDefaultOutputTokensPerCard,
    this.concurrency = kUnitGenerationConcurrency,
  }) : _units = Map<String, Unit>.unmodifiable(units),
       assert(concurrency >= 1, 'Конкурентность должна быть не меньше 1');

  /// Production-сервис вызова модели.
  final PayloadCardCaller caller;

  /// Аккаунт провайдера (протокол, адрес, модель).
  final ProviderAccount account;

  /// Пожелания пользователя (мягкий текст, ограничение — в юнитах).
  final String? wishes;

  /// Вложения запуска (сканы/изображения); фильтруются по имени файла юнита.
  final List<GenerationAttachment> attachments;

  /// Оценка вывода на карточку при расчёте `max_tokens`.
  final int outputTokensPerCard;

  /// Сколько юнитов запрашивается одновременно.
  final int concurrency;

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
    // Раунд починки требует протокола правки, которого в генераторе юнитов нет
    // (production работает drop-only, ADR-072/L271). Проверяем до запросов,
    // чтобы параллельная волна не потратила часть вызовов впустую.
    for (final UnitCardRequest unitRequest in request.units) {
      if (unitRequest.repairItems.isNotEmpty) {
        throw UnsupportedError(
          'Раунд починки P6 требует адаптера критика: в генераторе юнитов '
          'протокола правки нет',
        );
      }
    }

    final List<UnitReply?> replies = List<UnitReply?>.filled(
      request.units.length,
      null,
    );
    final CardsPartGenerator parts = CardsPartGenerator(
      caller: caller,
      account: account,
      wishes: wishes,
      outputTokensPerCard: outputTokensPerCard,
    );
    var next = 0;
    var httpCalls = 0;

    Future<void> worker() async {
      while (true) {
        final int index = next;
        next++;
        if (index >= request.units.length) return;
        final _UnitOutcome outcome = await _generateUnit(
          request.units[index],
          parts,
        );
        replies[index] = outcome.reply;
        httpCalls += outcome.calls;
      }
    }

    final int workers = math.max(
      1,
      math.min(concurrency, request.units.length),
    );
    await Future.wait(<Future<void>>[
      for (var workerIndex = 0; workerIndex < workers; workerIndex++) worker(),
    ]);

    _httpCalls += httpCalls;
    return RoundReply(
      units: <UnitReply>[
        for (final UnitReply? reply in replies)
          reply ?? UnitReply(unitId: '', fewFacts: true),
      ],
      httpCalls: httpCalls,
    );
  }

  /// Один юнит: все части его квоты последовательно.
  Future<_UnitOutcome> _generateUnit(
    UnitCardRequest unitRequest,
    CardsPartGenerator parts,
  ) async {
    final Unit? unit = _units[unitRequest.unitId];
    if (unit == null) {
      // Юнит запрошен, но текста нет (ошибка плана) — не выдумываем материал.
      return _UnitOutcome(
        reply: UnitReply(unitId: unitRequest.unitId, fewFacts: true),
        calls: 0,
      );
    }
    final SelectedUnits selected = SelectedUnits(units: <Unit>[unit]);
    final String materials = selected.renderMaterials();
    final String outline = selected.renderOutline();
    final List<GenerationAttachment> unitAttachments = <GenerationAttachment>[
      for (final GenerationAttachment attachment in attachments)
        if (attachment.fileName == unit.fileName) attachment,
    ];
    final CardsPartGenerator unitParts = CardsPartGenerator(
      caller: parts.caller,
      account: parts.account,
      wishes: parts.wishes,
      attachments: unitAttachments,
      documentImages: parts.documentImages,
      outputTokensPerCard: parts.outputTokensPerCard,
    );
    final List<Map<String, Object?>> payloads = <Map<String, Object?>>[];
    var fewFacts = false;
    var remaining = unitRequest.requested;
    var calls = 0;
    while (remaining > 0) {
      // Большая квота юнита не умещается в один ответ: части делятся по
      // [kRoundMaxCardsPerRequest], ответы склеиваются в один `UnitReply`.
      final int part = remaining < kRoundMaxCardsPerRequest
          ? remaining
          : kRoundMaxCardsPerRequest;
      final CardsPartResult result = await unitParts.generate(
        materialsText: materials,
        coverageBlock: unitRequest.coverageBlock,
        outline: outline,
        limit: part,
      );
      calls += result.calls;
      _usage = CardsPartGenerator.addUsage(_usage, result.usage);
      payloads.addAll(result.payloads);
      fewFacts = fewFacts || result.shortfall != null;
      if (result.payloads.length < part) break;
      remaining -= part;
    }
    _returnedCards += payloads.length;
    _returnedByUnit[unitRequest.unitId] =
        (_returnedByUnit[unitRequest.unitId] ?? 0) + payloads.length;
    return _UnitOutcome(
      reply: UnitReply(
        unitId: unitRequest.unitId,
        cards: <AcceptanceCard>[
          for (final Map<String, Object?> payload in payloads)
            AcceptanceCard(payload, sourceUnitId: unitRequest.unitId),
        ],
        // Модель сообщила причину недобора (`shortfall_reason`): цикл сам
        // решает, когда юнит исчерпан (zero cards → серия fewFacts).
        fewFacts: fewFacts,
      ),
      calls: calls,
    );
  }
}

/// Итог генерации одного юнита.
class _UnitOutcome {
  const _UnitOutcome({required this.reply, required this.calls});

  final UnitReply reply;
  final int calls;
}
