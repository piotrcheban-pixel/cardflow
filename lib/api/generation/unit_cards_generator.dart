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

import 'package:tezo/api/generation/cards_part_generator.dart';
import 'package:tezo/api/generation/payload_card_caller.dart';
import 'package:tezo/core/intent/filter_mask.dart';
import 'package:tezo/domain/generation/acceptance/pipeline.dart';
import 'package:tezo/domain/generation/acceptance/round_loop.dart';
import 'package:tezo/domain/generation/coverage/coverage_prompt.dart';
import 'package:tezo/domain/generation/coverage/coverage_state.dart';
import 'package:tezo/domain/generation/document_image.dart';
import 'package:tezo/domain/generation/generation_attachment.dart';
import 'package:tezo/domain/generation/generation_result.dart';
import 'package:tezo/domain/generation/plan/concept_skeleton.dart';
import 'package:tezo/domain/generation/plan/selected_units.dart';
import 'package:tezo/domain/generation/plan/unit.dart';
import 'package:tezo/domain/generation/provider_account.dart';
import 'package:tezo/domain/generation/reasoning_mode.dart';
import 'package:tezo/domain/generation/shortfall_reason.dart';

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

/// Сколько карточек просит «структурный» первый запрос крупного юнита (S3-A2).
///
/// 10 — компромисс: модель успевает заложить широкие понятия и ключевые связи
/// (ради этого и включается reasoning), но платит за рассуждение один раз на
/// небольшом ответе; детали добираются частями без рассуждения.
const int kHybridStructureCards = 10;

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
    this.documentImagesByUnit = const <String, List<DocumentImage>>{},
    this.outputTokensPerCard = kRoundDefaultOutputTokensPerCard,
    this.concurrency = kUnitGenerationConcurrency,
    this.hybridReasoning = false,
    this.includeAlreadyCreated = false,
    this.baseReasoning,
    this.rulesBlock,
    this.skeletonCaller,
    this.skeletonSettings,
    this.skeletonCache,
    this.skeletonMask = FilterMask.empty,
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

  /// Изображения документов по юнитам (GH-04): каталог `<images>` и
  /// Vision-части запроса своего юнита.
  final Map<String, List<DocumentImage>> documentImagesByUnit;

  /// Оценка вывода на карточку при расчёте `max_tokens`.
  final int outputTokensPerCard;

  /// Сколько юнитов запрашивается одновременно.
  final int concurrency;

  /// Гибридный режим рассуждения (S3-A2) — **экспериментальный шов**.
  ///
  /// S3-REVERT (A6): прод-дефолт `false` — baseline сессии 2: части квоты
  /// делятся только [kRoundMaxCardsPerRequest], `reasoningOverride` не
  /// передаётся (действует режим аккаунта), квота юнита не режется на
  /// [kHybridStructureCards]. `true` включает «структурный» первый запрос с
  /// рассуждением и дайджест `<already_created>`: гейт A6 показал потерю
  /// концептов, поэтому прод-путь параметр не передаёт.
  final bool hybridReasoning;

  /// Передавать ли `<already_created>` (S3-A1.4) в повторные части/доборы.
  ///
  /// Прод-дефолт — `false`: блок менял байты запроса относительно baseline и
  /// входил в стек A1, не прошедший A6 отдельной проверкой. Шов и тесты
  /// сохранены; включать только вместе со следующим A6.
  final bool includeAlreadyCreated;

  /// Режим reasoning базовых (не repair) запросов (сессия 4, two-phase).
  ///
  /// `null` — не переопределять режим аккаунта (baseline). Фаза 1 двухфазного
  /// пайплайна передаёт [ReasoningMode.disabled]; точечные repair-запросы
  /// всегда идут с [ReasoningMode.providerDefault] (см. `repairReasoning` в
  /// [UnitCardRequest]).
  final ReasoningMode? baseReasoning;

  /// Блок жёстких правил UICE (`<rules>`); `null` — байты промпта не меняются.
  final String? rulesBlock;

  /// Порт скелета концептов (W4); `null` — W4 выключен.
  ///
  /// Вместе с [skeletonSettings] включает подсказку `<skeleton>` в наливочных
  /// запросах. Скелет строится **без reasoning** (D-035: deepseek-flash
  /// выжигает лимит thinking и не отдаёт content), поэтому и наливка переходит
  /// на [ReasoningMode.disabled]: reasoning в стадии W4 не тратится вовсе.
  final ConceptSkeletonCaller? skeletonCaller;

  /// Настройки скелета (W4); `null` — W4 выключен.
  final ConceptSkeletonSettings? skeletonSettings;

  /// Общий на прогон кэш скелетов по unitId (W4).
  ///
  /// `null` — кэш живёт в генераторе (per-instance): один прогон, одна
  /// проводка. Даже пустой скелет кэшируется: fail-open вызывателя не
  /// повторяет платный скелет-запрос (он идёт без reasoning, D-035).
  final Map<String, ConceptSkeleton>? skeletonCache;

  /// Маска фильтрации концептов до промпта (W4): типы из
  /// `excludedFromGoldPlan` в `<skeleton>` не попадают.
  final FilterMask skeletonMask;

  final Map<String, Unit> _units;

  /// Внутренний кэш скелетов, если общий не передан.
  final Map<String, ConceptSkeleton> _ownSkeletonCache =
      <String, ConceptSkeleton>{};

  Map<String, ConceptSkeleton> get _skeletonCache =>
      skeletonCache ?? _ownSkeletonCache;

  /// Front-ы уже сгенерированных карточек по юнитам (S3-A1.4).
  ///
  /// Генератор живёт весь прогон: дайджест переживает части одной квоты и
  /// волны добора, поэтому модель видит, какие вопросы она уже задавала.
  /// Хранится не больше [kAlreadyCreatedMaxFronts] строк на юнит.
  final Map<String, List<String>> _generatedFrontsByUnit =
      <String, List<String>>{};

  /// Юниты, у которых уже был хотя бы один запрос (S3-A2.4).
  ///
  /// Первый запрос юнита — [ReasoningMode.lowEffort] (рассуждение на низком
  /// усилии), все последующие части и доборы — [ReasoningMode.disabled].
  final Set<String> _reasoningStartedUnits = <String>{};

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
      rulesBlock: rulesBlock,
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

  /// Один юнит вне общего запроса (пак из одного юнита в упакованном раунде).
  ///
  /// Поведение байт-в-байт совпадает с прежним `_generateUnit`: материалы,
  /// изображения и квота — только своего юнита. Счётчики генератора
  /// пополняются так же, как при [generate].
  Future<UnitReply> generateSingleUnit(UnitCardRequest unitRequest) async {
    final CardsPartGenerator parts = CardsPartGenerator(
      caller: caller,
      account: account,
      wishes: wishes,
      outputTokensPerCard: outputTokensPerCard,
      rulesBlock: rulesBlock,
    );
    final _UnitOutcome outcome = await _generateUnit(unitRequest, parts);
    _httpCalls += outcome.calls;
    return outcome.reply;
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
      documentImages:
          documentImagesByUnit[unitRequest.unitId] ?? const <DocumentImage>[],
      outputTokensPerCard: parts.outputTokensPerCard,
      rulesBlock: parts.rulesBlock,
    );
    final List<Map<String, Object?>> payloads = <Map<String, Object?>>[];
    var fewFacts = false;
    ShortfallReason? modelShortfall;
    var truncatedChunks = 0;
    var salvagedCards = 0;
    var remaining = unitRequest.requested;
    var calls = 0;
    // S3-A2.5: «структурный» первый запрос. Мелкий юнит (1–2 карточки) — это
    // простой факт: рассуждение не нужно вообще. Крупный юнит получает один
    // первый запрос с полным рассуждением, но не более [kHybridStructureCards]
    // карточек — именно там закладывается смысловой костяк колоды (широкие
    // понятия); остальное — доборы без рассуждения. Так reasoning не платится
    // ни за детали, ни за каждую часть большой квоты.
    //
    // S3-REVERT (A6): режим гибрида — шов, не прод-дефолт. При
    // `hybridReasoning == false` части квоты делятся только
    // [kRoundMaxCardsPerRequest], `reasoningOverride` не передаётся (решает
    // режим аккаунта), поэтому первый запрос — те же байты, что в baseline.
    final bool simpleUnit = unitRequest.requested <= 2;
    final bool targetedRepair = unitRequest.targetedRepair != null;
    // W4: скелет строится один раз на юнит **до** наливки (кэш — на прогон):
    // части квоты и волны добора берут готовую подсказку, повторного
    // скелет-вызова нет. Скелет строится без reasoning (D-035), поэтому и
    // наливка идёт с ReasoningMode.disabled. Пустой скелет — fail-open:
    // наливка как без него.
    final bool skeletonActive =
        skeletonCaller != null && skeletonSettings != null;
    final String? skeletonBlock = skeletonActive
        ? await _skeletonBlockFor(unitRequest.unitId, materials)
        : null;
    while (remaining > 0) {
      final bool firstRequest = _reasoningStartedUnits.add(unitRequest.unitId);
      final int structureLimit = hybridReasoning && firstRequest && !simpleUnit
          ? kHybridStructureCards
          : kRoundMaxCardsPerRequest;
      final int part = remaining < structureLimit ? remaining : structureLimit;
      final ReasoningMode? reasoningOverride;
      if (targetedRepair) {
        // Точечный добор: reasoning только на один концепт (A6). Repair имеет
        // приоритет над W4.
        reasoningOverride =
            unitRequest.repairReasoning ?? ReasoningMode.providerDefault;
      } else if (skeletonActive) {
        // W4: скелет строится без reasoning (D-035), наливка идёт без
        // рассуждения (и при hybrid, и при baseReasoning): reasoning-вызовов
        // стадия не делает.
        reasoningOverride = ReasoningMode.disabled;
      } else if (baseReasoning != null) {
        // Фаза 1 two-phase: база без рассуждения.
        reasoningOverride = baseReasoning;
      } else if (!hybridReasoning) {
        reasoningOverride = null;
      } else if (simpleUnit) {
        reasoningOverride = ReasoningMode.disabled;
      } else if (firstRequest) {
        reasoningOverride = ReasoningMode.providerDefault;
      } else {
        reasoningOverride = ReasoningMode.disabled;
      }
      final CardsPartResult result = await unitParts.generate(
        materialsText: materials,
        coverageBlock: unitRequest.coverageBlock,
        outline: outline,
        limit: part,
        alreadyCreated: targetedRepair || includeAlreadyCreated
            ? _alreadyCreatedDigest(unitRequest.unitId)
            : null,
        reasoningOverride: reasoningOverride,
        skeletonBlock: skeletonBlock,
      );
      _rememberFronts(unitRequest.unitId, result.payloads);
      calls += result.calls;
      truncatedChunks += result.truncated ? 1 : 0;
      salvagedCards += result.salvagedCards;
      _usage = CardsPartGenerator.addUsage(_usage, result.usage);
      final int produced = result.payloads.length;
      payloads.addAll(result.payloads);
      modelShortfall ??= result.shortfall;
      // GH-02: исчерпание материала — только `fewFacts`; `duplicates` и
      // `outOfScope` не освобождают квоту юнита.
      fewFacts = fewFacts || result.shortfall == ShortfallReason.fewFacts;
      // GH-02: частичный ответ **без** сообщения о нехватке материала не
      // обрывает добор остатка квоты: 13 из 15 больше не теряют 2 карточки.
      remaining -= produced < part ? produced : part;
      if (produced == 0 || result.shortfall != null) break;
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
        // решает, когда юнит исчерпан (нулевая/частичная выдача → серия).
        fewFacts: fewFacts,
        shortfallReason: modelShortfall,
        truncatedChunks: truncatedChunks,
        salvagedCards: salvagedCards,
      ),
      calls: calls,
    );
  }

  /// Подсказка `<skeleton>` юнита (W4): один скелет-вызов на unitId за прогон.
  ///
  /// Кэш общий на прогон (передан раннером) либо внутренний: части квоты,
  /// волны добора и повторные генераторы прогона не повторяют скелет-вызов
  /// (reasoning отключён, D-035).
  /// Пустой скелет тоже кэшируется — fail-open вызывателя не тратит запрос
  /// второй раз. Концепты отсекаются [skeletonMask] по типу до промпта и
  /// ограничиваются `maxConcepts`; пустой результат — `null` (блока нет).
  Future<String?> _skeletonBlockFor(String unitId, String material) async {
    final Map<String, ConceptSkeleton> cache = _skeletonCache;
    ConceptSkeleton? skeleton = cache[unitId];
    if (skeleton == null) {
      skeleton = await skeletonCaller!.buildSkeleton(
        unitId: unitId,
        material: material,
      );
      cache[unitId] = skeleton;
    }
    final int maxConcepts = skeletonSettings!.maxConcepts;
    final List<SkeletonConcept> filtered = <SkeletonConcept>[
      for (final SkeletonConcept concept in skeleton.concepts)
        if (!_isConceptMasked(concept)) concept,
    ];
    final ConceptSkeleton hint = ConceptSkeleton(
      unitId: unitId,
      concepts: List<SkeletonConcept>.unmodifiable(
        filtered.length <= maxConcepts ? filtered : filtered.take(maxConcepts),
      ),
    );
    return hint.promptBlock;
  }

  /// Исключён ли концепт маской (тип из `excludedFromGoldPlan`).
  bool _isConceptMasked(SkeletonConcept concept) {
    final ConceptType? type = ConceptType.fromWire(concept.kind.wireName);
    return type != null && skeletonMask.excludedFromGoldPlan.contains(type);
  }

  /// Компактный `<already_created>` своего юнита (S3-A1.4).
  ///
  /// Дайджест строится доменным сборщиком ([buildPromptContextBlocks]) — тот
  /// же бюджет и пределы, что у `<coverage>`: строки `- <front>`, front ≤ 80
  /// символов, не больше [kAlreadyCreatedMaxFronts]. Пусто → `null`: блок не
  /// выводится, байты промпта не меняются.
  String? _alreadyCreatedDigest(String unitId) {
    final List<String>? fronts = _generatedFrontsByUnit[unitId];
    if (fronts == null || fronts.isEmpty) return null;
    final PromptContextBlocks blocks = buildPromptContextBlocks(
      coverage: CoverageState.empty(),
      createdFronts: fronts,
    );
    return blocks.alreadyCreated.isEmpty ? null : blocks.alreadyCreated;
  }

  /// Запоминает front-ы ответа юнита для следующих запросов.
  void _rememberFronts(String unitId, List<Map<String, Object?>> payloads) {
    if (payloads.isEmpty) return;
    final List<String> stored = _generatedFrontsByUnit.putIfAbsent(
      unitId,
      () => <String>[],
    );
    for (final Map<String, Object?> payload in payloads) {
      if (stored.length >= kAlreadyCreatedMaxFronts) break;
      final Object? front = payload['front'];
      if (front is! String) continue;
      final String trimmed = front.trim();
      if (trimmed.isEmpty) continue;
      stored.add(trimmed);
    }
  }
}

/// Итог генерации одного юнита.
class _UnitOutcome {
  const _UnitOutcome({required this.reply, required this.calls});

  final UnitReply reply;
  final int calls;
}
