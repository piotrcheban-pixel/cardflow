/// Скриптованный `GenerationTransport`: ответы DeepSeek без сети + журнал вызовов.
///
/// Подменён **только** транспорт (`lib/api/http/generation_http_client.dart:17-23`),
/// поэтому стенд меряет настоящую проводку: `CardGenerationService` → адаптер →
/// `parseResponse` → схема A8.4 → приёмка P4/P5/P6. Ответы строятся из текста
/// `<materials>` **этого** запроса (пропуск самого длинного слова), поэтому
/// `source_excerpt` всегда из своего юнита и provenance P5 работает по-настоящему.
/// `usage` считается оценщиком приложения; скриптованный ответ несёт
/// `prompt_cache_hit_tokens`/`prompt_cache_miss_tokens` как у DeepSeek (K1),
/// поэтому строка jsonl помечается `cache: actual` и хранит прочитанные
/// адаптером числа, а не оценку стенда. Кэш-хита offline нет: `hit = 0`.
///
/// M1: `wave` не выдумывается. Номер раунда P4 наружу не выходит (A2.0/G9),
/// поэтому в журнале `wave: null` + `wave_unobservable: true`, а число
/// cards-вызовов юнита пишется отдельным полем `cards_calls_per_unit` (сводка).
/// M2: `prefix_sha256_first_4k` — хеш начала **user**-сообщения (`prefix_scope`).
library;

import 'dart:convert';
import 'dart:math' as math;

import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';

import 'package:tezo/api/http/generation_http_client.dart';
import 'package:tezo/api/prompts/critic_prompt.dart';
import 'package:tezo/api/prompts/image_stage_prompt.dart';
import 'package:tezo/api/prompts/intent_router_prompt.dart';
import 'package:tezo/api/providers/generation_provider_adapter.dart';
import 'package:tezo/domain/generation/content_token_estimator.dart';
import 'package:tezo/domain/generation/token_estimator.dart';

import 'pricing.dart';

/// Предел карточек за ответ (8192 `max_tokens` ≈ 20 карточек): заказ 50
/// приходит несколькими запросами, остаток добирает P4.
const int kScriptedMaxCardsPerCall = 20;

/// Транспорт-скрипт: детерминированные ответы + запись каждого вызова.
class ScriptedTransport implements GenerationTransport {
  /// [unitTexts] — `id → текст` юнитов плана: сам запрос P-пути id юнита не несёт.
  ///
  /// Доли [badTrivia], [badNearDup], [badAnswerInFront], [badSchema] (0…1) —
  /// M4: транспорт обязан отдавать карточки, которые **реально** ловят стадии
  /// приёмки (`detectCardTrivia`, near-dup, `detectAnswerInFront`, структура),
  /// иначе `acceptance_by_stage` всегда 0 и «стадия не упражнялась» не отличить
  /// от «стадия не нужна».
  ScriptedTransport({
    required Map<String, String> unitTexts,
    this.model = 'deepseek-flash',
    this.seed = 1,
    this.badTrivia = 0,
    this.badNearDup = 0,
    this.badAnswerInFront = 0,
    this.badSchema = 0,
  }) : _units = unitTexts {
    for (final MapEntry<String, String> entry in unitTexts.entries) {
      _byPrefix.putIfAbsent(_prefixKey(entry.value), () => entry.key);
    }
  }

  final String model;
  final int seed;

  /// Доли «плохих» карточек на ответ по стадиям приёмки (M4).
  final double badTrivia;
  final double badNearDup;
  final double badAnswerInFront;
  final double badSchema;
  final Map<String, String> _units;
  final Map<String, String> _byPrefix = <String, String>{};

  /// Записи вызовов = строки jsonl (поля DoD п.2 + подпись классификации).
  final List<Map<String, Object?>> calls = <Map<String, Object?>>[];

  /// Тип вызова → сколько раз.
  final Map<String, int> callsByType = <String, int>{};

  final Map<String, int> _cursor = <String, int>{};
  final Map<String, Set<String>> _prefixes = <String, Set<String>>{};

  /// Момент **ответа** первого вызова с карточками (m4: время до ответа, а не
  /// до начала запроса).
  DateTime? firstCardsResponseAt;

  static const TokenEstimator _estimator = TokenEstimator();

  /// Вызовов модели в прогоне.
  int get callCount => calls.length;

  int get inputTokens => calls.fold<int>(
    0,
    (int sum, Map<String, Object?> call) =>
        sum + (call['input_tokens_est']! as int),
  );

  int get outputTokens => calls.fold<int>(
    0,
    (int sum, Map<String, Object?> call) =>
        sum + (call['output_tokens']! as int),
  );

  double get costCny => calls.fold<double>(
    0,
    (double sum, Map<String, Object?> call) =>
        sum + (call['cost_cny']! as double),
  );

  @override
  Future<Map<String, Object?>> postJson(
    ProviderRequest request, {
    CancelToken? cancelToken,
  }) async {
    final DateTime startedAt = DateTime.now().toUtc();
    final Stopwatch watch = Stopwatch()..start();
    final String system = _systemOf(request);
    final String user = _userOf(request);
    // M2: хешируем начало **user**-сообщения, а не `system + user`: системный
    // промпт gen-ru-v13 (27 926 симв.) занимал всё окно 4k, и хеш был
    // одинаковым у всех generation-вызовов любого сценария.
    final String prefixSha = sha256
        .convert(utf8.encode(_head4k(user)))
        .toString();
    final (int parts, int bytes) = _imageStats(request);
    final int inputTokensEst =
        _estimator.estimate(system) +
        _estimator.estimate(user) +
        (bytes / kImageBytesPerToken).ceil();
    // Подпись тела: разная форма = лестница совместимости ADR-021.
    final String bodySign =
        'rf:${request.body.containsKey('response_format')}'
        ';mt:${request.body.containsKey('max_tokens')}';
    final String callType = _classify(system, user, prefixSha, bodySign);
    final String? unitId = _unitIdOf(user);
    final List<String> unitIds = _unitIdsOf(user);
    final _Reply reply = switch (callType) {
      'critic' || 'critic_recheck' => _criticReply(user),
      'intent' => const _Reply('{"status":"all","unit_ids":[]}', 'router'),
      'image_classifier' => const _Reply(
        '{"strategy":"none"}',
        'image_strategy',
      ),
      _ => _cardsReply(user),
    };
    final int outputTokens = _estimator.estimate(reply.content);
    final BenchTariff tariff = tariffFor(startedAt);
    // K1: те же cache-поля, что отдаёт DeepSeek (hit=0 — кэша offline нет,
    // miss = весь оценённый вход). Числа попадают и в ответ (`usage`), и в
    // jsonl — стенд пишет то, что прочитает адаптер, а не отдельную оценку.
    const int cacheHitTokens = 0;
    final int cacheMissTokens = inputTokensEst;
    final double cost = costCnyOf(
      inputTokens: inputTokensEst,
      cacheHitTokens: cacheHitTokens,
      outputTokens: outputTokens,
      price: priceForTariff(tariff),
    );
    watch.stop();
    final DateTime finishedAt = DateTime.now().toUtc();
    if (reply.cards > 0 && firstCardsResponseAt == null) {
      firstCardsResponseAt = finishedAt;
    }
    calls.add(<String, Object?>{
      // id прогона проставляет стенд после `run` (передаётся в jsonl/json/csv).
      'run_id': '',
      'call_seq': calls.length + 1,
      'call_type': callType,
      // M1: номер раунда P4 не наблюдаем (A2.0/G9) — не выдаём партию за волну.
      'wave': null,
      'wave_unobservable': true,
      'unit_id': unitId,
      // R11: упакованный запрос несёт несколько юнитов; `unit_id` — только
      // первый (обратная совместимость), полный список — здесь.
      'unit_ids': unitIds,
      'pack_size': unitIds.length,
      'input_tokens_est': inputTokensEst,
      'image_parts': parts,
      'image_bytes': bytes,
      'max_tokens': request.body['max_tokens'],
      'output_tokens': outputTokens,
      'prefix_sha256_first_4k': prefixSha,
      'prefix_scope': 'user_first_4k',
      'started_at': startedAt.toIso8601String(),
      'latency_ms': watch.elapsedMilliseconds,
      'currency': 'CNY',
      'tariff': tariff.wireName,
      'cost_cny': cost,
      'price_table_version': kPriceTableVersion,
      'cache': 'actual',
      'cache_hit_tokens': cacheHitTokens,
      'cache_miss_tokens': cacheMissTokens,
      'request_tags': _requestTags(user),
      'response_kind': reply.kind,
      'response_items': reply.items,
    });
    callsByType[callType] = (callsByType[callType] ?? 0) + 1;
    return <String, Object?>{
      'id': 'bench-${calls.length}',
      'object': 'chat.completion',
      'created': startedAt.millisecondsSinceEpoch ~/ 1000,
      'model': model,
      'choices': <Object?>[
        <String, Object?>{
          'index': 0,
          'message': <String, Object?>{
            'role': 'assistant',
            'content': reply.content,
          },
          'finish_reason': 'stop',
        },
      ],
      'usage': <String, Object?>{
        'prompt_tokens': inputTokensEst,
        // K1: DeepSeek-форма ответа — адаптер читает эти поля в TokenUsage.
        'prompt_cache_hit_tokens': cacheHitTokens,
        'prompt_cache_miss_tokens': cacheMissTokens,
        'completion_tokens': outputTokens,
        'total_tokens': inputTokensEst + outputTokens,
      },
    };
  }

  /// Тип вызова по содержимому: system-промпт, теги, `<mode>` второго прохода.
  String _classify(String system, String user, String sha, String bodySign) {
    if (system.startsWith(_head(cardCriticSystemPrompt))) {
      return user.contains('более строгий проход')
          ? 'critic_recheck'
          : 'critic';
    }
    if (system.startsWith(_head(intentRouterSystemPrompt))) return 'intent';
    if (system.startsWith(_head(imageStageSystemPrompt))) {
      return 'image_classifier';
    }
    final Set<String>? seen = _prefixes[sha];
    if (seen == null) {
      _prefixes[sha] = <String>{bodySign};
      return 'cards';
    }
    // Тот же префикс + другая форма тела = ретрай лестницы ADR-021; та же форма
    // = следующая партия/волна P4 (добор повторяет запрос).
    if (!seen.contains(bodySign)) {
      seen.add(bodySign);
      return 'retry';
    }
    return 'cards';
  }

  /// Карточки из фактов юнита: курсор `_cursor` отдаёт **новые** факты волнам
  /// добора, поэтому near-dup P5 не ловит повтор выдачи, а `fewFacts` — только
  /// при реальном исчерпании материала.
  ///
  /// S2-R2: если в запросе есть блок `<units>` (упаковка юнитов), ответ идёт
  /// **блоками в порядке квот** — цитата каждой карточки из текста своего
  /// юнита, курсор на юнит. Так настоящая маршрутизация P-пути раскладывает
  /// карточки по своим юнитам, а не по первому.
  _Reply _cardsReply(String user) {
    final List<({String unitId, int cards})> packQuotas = _unitQuotasOf(user);
    if (packQuotas.length >= 2) return _packedCardsReply(user, packQuotas);
    final String materials =
        _between(user, '<materials>', '</materials>') ?? '';
    final String body = _stripHeaders(materials);
    final int limit = _intBetween(user, '<cards>', '</cards>') ?? 1;
    final List<String> pool = _factPool(body);
    final String key = _unitIdOf(user) ?? _prefixKey(body);
    final int cursor = _cursor[key] ?? 0;
    final int available = pool.length - cursor;
    if (available <= 0) {
      return const _Reply(
        '{"cards":[],"source_exhausted":true,"shortfall_reason":"fewFacts"}',
        'cards',
      );
    }
    final int take = math.min(
      limit,
      math.min(kScriptedMaxCardsPerCall, available),
    );
    final List<Map<String, Object?>> cards = _cardsOf(<String>[
      for (var index = 0; index < take; index++) pool[cursor + index],
    ]);
    _cursor[key] = cursor + take;
    final bool exhausted = available <= take;
    return _Reply(
      jsonEncode(<String, Object?>{
        'cards': cards,
        'source_exhausted': exhausted,
        'shortfall_reason': exhausted ? 'fewFacts' : null,
      }),
      'cards',
      cards: cards.length,
      items: cards.length,
    );
  }

  /// Ответ на упакованный запрос: блок на каждый юнит из `<units>`.
  ///
  /// Квоты берутся из блока (их просил паковщик), факты — из текста **своего**
  /// юнита, курсор — на юнит. Бюджет ответа — `<cards>` запроса.
  _Reply _packedCardsReply(
    String user,
    List<({String unitId, int cards})> quotas,
  ) {
    final int limit =
        _intBetween(user, '<cards>', '</cards>') ??
        quotas.fold<int>(
          0,
          (int sum, ({String unitId, int cards}) q) => sum + q.cards,
        );
    final List<Map<String, Object?>> cards = <Map<String, Object?>>[];
    var budget = limit;
    for (final ({String unitId, int cards}) quota in quotas) {
      if (budget <= 0) break;
      final List<String> pool = _factPool(
        _units[quota.unitId] ?? '',
        normalizeBreaks: true,
      );
      final int cursor = _cursor[quota.unitId] ?? 0;
      final int available = pool.length - cursor;
      if (available <= 0) continue;
      final int take = math.min(
        math.min(quota.cards, budget),
        math.min(kScriptedMaxCardsPerCall, available),
      );
      if (take <= 0) continue;
      cards.addAll(
        _cardsOf(<String>[
          for (var index = 0; index < take; index++) pool[cursor + index],
        ]),
      );
      _cursor[quota.unitId] = cursor + take;
      budget -= take;
    }
    final bool exhausted = quotas.every((({String unitId, int cards}) quota) {
      final List<String> pool = _factPool(
        _units[quota.unitId] ?? '',
        normalizeBreaks: true,
      );
      return (_cursor[quota.unitId] ?? 0) >= pool.length;
    });
    final bool fewFacts = exhausted && cards.length < limit;
    return _Reply(
      jsonEncode(<String, Object?>{
        'cards': cards,
        'source_exhausted': fewFacts,
        'shortfall_reason': fewFacts ? 'fewFacts' : null,
      }),
      'cards',
      cards: cards.length,
      items: cards.length,
    );
  }

  /// Ответ на [facts]: сначала годные карточки, затем — по долям M4 — «плохие».
  ///
  /// Порядок важен: near-dup-дубль идёт **после** годной карточки, чей `front`
  /// он повторяет (иначе индекс почти-дублей запомнит дубль первым и отклонит
  /// оригинал). Годные занимают первые `facts.length - plan.length` мест.
  List<Map<String, Object?>> _cardsOf(List<String> facts) {
    final int take = facts.length;
    final List<String> plan = <String>[
      for (var i = 0; i < _badCount(badSchema, take); i++) 'schema',
      for (var i = 0; i < _badCount(badAnswerInFront, take); i++)
        'answer_in_front',
      for (var i = 0; i < _badCount(badTrivia, take); i++) 'trivia',
      for (var i = 0; i < _badCount(badNearDup, take); i++) 'near_dup',
    ];
    // Минимум одна годная карточка остаётся — иначе ответ нечего приёмке дать,
    // а near-dup нечего дублировать.
    if (plan.length > take - 1) plan.length = math.max(0, take - 1);
    final int good = take - plan.length;
    final List<Map<String, Object?>> cards = <Map<String, Object?>>[
      for (var index = 0; index < good; index++) ?_cardOf(facts[index], index),
    ];
    final String? dupFront = cards.isEmpty
        ? null
        : cards.last['front'] as String?;
    for (var index = 0; index < plan.length; index++) {
      final String excerpt = facts[good + index];
      final Map<String, Object?>? card = switch (plan[index]) {
        'schema' => _schemaBadCard(excerpt),
        'answer_in_front' => _answerInFrontBadCard(excerpt),
        'trivia' => _triviaBadCard(excerpt),
        _ => dupFront == null ? null : _nearDuplicateBadCard(excerpt, dupFront),
      };
      if (card != null) cards.add(card);
    }
    return cards;
  }

  /// Сколько «плохих» карточек отдать при доле [share] и размере ответа [take].
  ///
  /// Доля > 0 всегда даёт хотя бы одну карточку: иначе на малых ответах стадия
  /// не упражняется и маркер `stage_exercised` врёт.
  static int _badCount(double share, int take) {
    if (share <= 0 || take <= 0) return 0;
    final int count = (share * take).round();
    return count < 1 ? 1 : count;
  }

  /// Схема/структура: пустой `front` — `StructuralCardStage` отклонит его
  /// кодом `emptyFront` (`card_validator_stages.dart:51-71`).
  static Map<String, Object?> _schemaBadCard(String excerpt) => _card(
    front: '',
    back: _longestWord(excerpt) ?? 'термин',
    excerpt: excerpt,
  );

  /// Ответ уже виден в вопросе: термин `back` присутствует во `front`
  /// (доля ключевых термов 1,0 ≥ порога 0,6 `answer_in_front.dart:28`).
  static Map<String, Object?> _answerInFrontBadCard(String excerpt) {
    final String term = _longestWord(excerpt) ?? 'понятие';
    return _card(
      front: 'Объясните, что означает термин «$term» в материале.',
      back: term,
      excerpt: excerpt,
    );
  }

  /// Служебный вопрос о документе — `detectCardTrivia` (`card_trivia.dart:124`).
  static Map<String, Object?> _triviaBadCard(String excerpt) => _card(
    front: 'Под каким номером в журнале эта работа?',
    back: '5',
    excerpt: excerpt,
  );

  /// Почти-дубль: тот же `front`, что у принятой карточки ответа
  /// (`NearDuplicateCardStage`, порог 3 бита `near_duplicate.dart:20`).
  static Map<String, Object?> _nearDuplicateBadCard(
    String excerpt,
    String front,
  ) {
    final Map<String, Object?> base =
        _cardOf(excerpt, 0) ??
        _card(
          front: front,
          back: _longestWord(excerpt) ?? 'термин',
          excerpt: excerpt,
        );
    return <String, Object?>{...base, 'front': front};
  }

  /// Карточка «заполни пропуск»: front — цитата без термина, back — термин.
  static Map<String, Object?>? _cardOf(String excerpt, int index) {
    final String? term = _longestWord(excerpt);
    if (term == null) return null;
    final String text = excerpt.length <= 300
        ? excerpt
        : '${excerpt.substring(0, 300)}…';
    final String blanked = text.replaceAll(
      RegExp(RegExp.escape(term), caseSensitive: false),
      '_____',
    );
    const List<String> templates = <String>[
      'Заполните пропуск в утверждении из материала: «%s»',
      'Восстановите пропущенный термин: «%s»',
      'Какое слово пропущено в утверждении материала: «%s»?',
      'Вставьте термин на место пропуска: «%s»',
    ];
    return _card(
      front: templates[index % templates.length].replaceAll('%s', blanked),
      back: term,
      excerpt: excerpt,
    );
  }

  /// Payload карточки схемы A8.4 (все поля, которые ждёт локальная схема).
  static Map<String, Object?> _card({
    required String front,
    required String back,
    required String excerpt,
  }) => <String, Object?>{
    'front': front,
    'back': back,
    'hint': null,
    'tags': <String>['материал'],
    'card_type': 'basic',
    'source_excerpt': excerpt,
    'source_file': null,
    'section_id': null,
    'question_image_ids': <String>[],
    'answer_image_ids': <String>[],
    'image': null,
  };

  /// Критик: компактный rejected-only ответ `critic-v3`.
  ///
  /// Скриптовая модель не отклоняет карточки по смыслу (`critic_rejected=0`
  /// в baseline), поэтому отвечает `{"rejected":[]}` — успешные карточки в
  /// ответ не входят (S3-A3). Формат читается `HttpCardCritic._parse`.
  _Reply _criticReply(String user) {
    return const _Reply('{"rejected":[]}', 'critic_items');
  }

  /// Юнит запроса: для карточек — `## [<id>]` из `<materials>` (`SelectedUnits`),
  /// для критика — по префиксу текста `<unit>` (id юнита в запросе нет).
  String? _unitIdOf(String user) {
    final String? materials = _between(user, '<materials>', '</materials>');
    if (materials != null && materials.isNotEmpty) {
      final RegExpMatch? header = RegExp(
        r'^## \[([^\]\n]+)\]',
        multiLine: true,
      ).firstMatch(materials);
      final String? id = header?.group(1)?.trim();
      if (id != null && id.isNotEmpty) return id;
      final String? direct = _byPrefix[_prefixKey(_stripHeaders(materials))];
      if (direct != null) return direct;
    }
    final String? unitText = _between(user, '<unit>', '</unit>');
    if (unitText == null || unitText.isEmpty) return null;
    final String key = _prefixKey(unitText);
    final String? direct = _byPrefix[key];
    if (direct != null) return direct;
    for (final MapEntry<String, String> entry in _units.entries) {
      if (_prefixKey(entry.value) == key) return entry.key;
    }
    return null;
  }

  /// Все юниты запроса: заголовки `## [<id>]` из `<materials>` по порядку.
  ///
  /// R11: упакованный веер несёт несколько юнитов; первый — для обратной
  /// совместимости `unit_id`, полный список — `unit_ids`.
  static List<String> _unitIdsOf(String user) {
    final String? materials = _between(user, '<materials>', '</materials>');
    if (materials == null || materials.isEmpty) return const <String>[];
    return <String>[
      for (final RegExpMatch match in RegExp(
        r'^## \[([^\]\n]+)\]',
        multiLine: true,
      ).allMatches(materials))
        if (match.group(1)!.trim().isNotEmpty) match.group(1)!.trim(),
    ];
  }

  /// Квоты блока `<units>` (S2-R2): `(unitId, cards)` в порядке блоков.
  static List<({String unitId, int cards})> _unitQuotasOf(String user) {
    final String? block = _between(user, '<units>', '</units>');
    if (block == null || block.isEmpty) {
      return const <({String unitId, int cards})>[];
    }
    final List<({String unitId, int cards})> quotas =
        <({String unitId, int cards})>[];
    for (final String line in block.split('\n')) {
      final RegExpMatch? match = RegExp(r'^- (\S+) — (\d+)$')
          .firstMatch(line.trim());
      if (match == null) continue;
      quotas.add((
        unitId: match.group(1)!.trim(),
        cards: int.parse(match.group(2)!),
      ));
    }
    return quotas;
  }

  /// Пул фактов юнита: строки, предложения и клаузы ≥ 60 символов.
  ///
  /// [normalizeBreaks] снимает переносы (`-` на переносе строки, мягкий
  /// перенос): сценарии стенда — PDF-тексты с переносами, и «цитата строки»
  /// с висящим дефисом не находилась бы предикатом провенанса (он снимает
  /// перенос в тексте юнита, но не в цитате). Для одиночного пути поведение
  /// прежнее — S1 остаётся байт-в-байт.
  static List<String> _factPool(
    String materials, {
    bool normalizeBreaks = false,
  }) {
    if (materials.trim().isEmpty) return const <String>[];
    final String source = normalizeBreaks
        ? materials
              .replaceAll(RegExp('[\u00AD\u200B\u200C\u200D\u2060\uFEFF]'), '')
              .replaceAll(RegExp(r'-\s*[\r\n]+\s*'), '')
        : materials;
    final String flat = source.replaceAll(RegExp(r'\s+'), ' ');
    final Set<String> pool = <String>{};
    void addAll(Iterable<String> candidates) {
      for (final String candidate in candidates) {
        final String text = candidate.trim();
        if (text.length >= 60) pool.add(text);
      }
    }

    addAll(source.split('\n'));
    addAll(flat.split(RegExp(r'(?<=[.!?])\s+')));
    addAll(flat.split(RegExp(r'[,;:]\s+')));
    return pool.toList(growable: false);
  }

  /// Самое длинное слово цитаты (≥ 5 букв) — оно и станет термином карточки.
  static String? _longestWord(String text) {
    String? best;
    for (final RegExpMatch match in RegExp(
      r'[A-Za-zА-Яа-яЁё]{5,}',
    ).allMatches(text)) {
      final String word = match.group(0)!;
      if (best == null || word.length > best.length) best = word;
    }
    return best;
  }

  /// Теги пользовательского сообщения — безопасная подпись классификации.
  static List<String> _requestTags(String user) => <String>[
    for (final String tag in const <String>[
      'materials',
      'images',
      'outline',
      'wishes',
      'task',
      'part',
      'focus',
      'cards',
      'context_only',
      'coverage',
      'already_created',
      'unit',
      'units',
    ])
      if (user.contains('<$tag>')) tag,
    if (user.contains('более строгий проход')) 'mode_stricter',
  ];

  static String _systemOf(ProviderRequest request) {
    final Object? messages = request.body['messages'];
    if (messages is! List || messages.isEmpty) return '';
    final Object? first = messages.first;
    if (first is! Map) return '';
    final Object? content = first['content'];
    return content is String ? content : '';
  }

  static String _userOf(ProviderRequest request) {
    final Object? messages = request.body['messages'];
    if (messages is! List || messages.isEmpty) return '';
    final Object? last = messages.last;
    if (last is! Map) return '';
    final Object? content = last['content'];
    if (content is String) return content;
    if (content is! List) return '';
    final StringBuffer buffer = StringBuffer();
    for (final Object? part in content) {
      if (part is Map && part['text'] is String) {
        buffer.write(part['text'] as String);
      }
    }
    return buffer.toString();
  }

  /// (число image-частей, байты base64) пользовательского сообщения.
  static (int, int) _imageStats(ProviderRequest request) {
    final Object? messages = request.body['messages'];
    if (messages is! List || messages.isEmpty) return (0, 0);
    final Object? last = messages.last;
    if (last is! Map) return (0, 0);
    final Object? content = last['content'];
    if (content is! List) return (0, 0);
    var parts = 0;
    var bytes = 0;
    for (final Object? part in content) {
      if (part is! Map || part['type'] != 'image_url') continue;
      parts++;
      final Object? image = part['image_url'];
      if (image is! Map || image['url'] is! String) continue;
      final String url = image['url'] as String;
      final int comma = url.indexOf(',');
      if (comma < 0) continue;
      try {
        bytes += base64Decode(url.substring(comma + 1)).length;
      } on FormatException {
        continue;
      }
    }
    return (parts, bytes);
  }

  /// Служебные строки прод-формата `<materials>` (`Файл: …`, `## [id] …`).
  static String _stripHeaders(String materials) => materials
      .split('\n')
      .where(
        (String line) => !line.startsWith('Файл: ') && !line.startsWith('## ['),
      )
      .join('\n')
      .trim();

  static String? _between(String text, String open, String close) {
    final int start = text.indexOf(open);
    if (start < 0) return null;
    final int from = start + open.length;
    final int end = text.indexOf(close, from);
    return end < 0 ? null : text.substring(from, end).trim();
  }

  static int? _intBetween(String text, String open, String close) =>
      int.tryParse(_between(text, open, close) ?? '');

  static String _prefixKey(String text) {
    final String flat = text.replaceAll(RegExp(r'\s+'), ' ').trim();
    return flat.substring(0, math.min(120, flat.length));
  }

  static String _head4k(String text) =>
      text.length <= 4096 ? text : text.substring(0, 4096);

  static String _head(String prompt) =>
      prompt.length <= 64 ? prompt : prompt.substring(0, 64);
}

/// Скриптованный ответ: содержимое модели и его машинная подпись.
class _Reply {
  const _Reply(this.content, this.kind, {this.cards = 0, this.items = 0});

  final String content;
  final String kind;
  final int cards;
  final int items;
}
