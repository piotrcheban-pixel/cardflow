/// Семантический критик как стадия приёмки P6.
///
/// Детерминированные стадии (P5) проверяют структуру, ответ в вопросе,
/// происхождение. Они не ловят «поверхностное»: структура верна, цитата
/// найдена, ответа в вопросе нет, а карточка плохая. Критик — одна пакетная
/// стадия **существующего** конвейера: получает карточки, прошедшие
/// per-card стадии, текст юнита и `<coverage>` и возвращает короткий
/// машинный ответ:
///
/// `{id, relevance, grounding, educational, question, answer, clarity,
/// verdict ∈ ok|fix|drop, reason ∈ enum, fix_hint ≤ 80}`.
///
/// Домен не знает провайдера и сети: HTTP/промпт — отдельный адаптер
/// (порт [CardCritic]), в unit-тестах используется детерминированный фейк.
/// Решения:
/// - батч 15–20 карточек, один запрос на порцию;
/// - при доле `≠ ok` > 40 % перепроверяются **все** отклонённые, максимум
///   двумя дополнительными запросами; второго автоматического восстановления
///   «остальных» нет;
/// - второй проход снова > 40 % не-ok → circuit breaker: `criticUnreliable`,
///   решения критика не применяются, работают только детерминированные
///   стадии, третьего прохода нет;
/// - `drop` подтверждается вторым проходом **или** совпадением с дешёвой
///   детерминированной причиной (`detectCardTrivia`, `answerInFrontOverlap`);
/// - `fix` не выбрасывает карточку: уходит в раунд починки с `fix_hint`;
///   повторный `fix` — `drop`.
library;

import 'package:cardflow/domain/generation/acceptance/pipeline.dart';
import 'package:cardflow/domain/generation/answer_in_front.dart';
import 'package:cardflow/domain/generation/card_reason_code.dart';
import 'package:cardflow/domain/generation/card_trivia.dart';
import 'package:cardflow/domain/generation/generation_error.dart';

/// Вердикт критика по одной карточке (wire-формат ответа модели).
enum CriticVerdict {
  /// Карточка годна.
  ok('ok'),

  /// Карточку нужно исправить; слот не освобождается.
  fix('fix'),

  /// Карточка не годна; слот возвращается в квоту.
  drop('drop');

  const CriticVerdict(this.wireName);

  /// Машинное значение в ответе модели.
  final String wireName;
}

/// Причина вердикта — только enum, ответ критика не должен обрезаться.
enum CriticReason {
  /// Не по материалу юнита.
  irrelevant('irrelevant'),

  /// Ответ/вопрос не подтверждается текстом юнита.
  notGrounded('not_grounded'),

  /// Нет образовательной ценности (служебный вопрос).
  notEducational('not_educational'),

  /// Ответ уже виден в вопросе.
  answerInQuestion('answer_in_question'),

  /// Вопрос/ответ неясен.
  unclear('unclear'),

  /// Дубль уже созданной карточки.
  duplicate('duplicate'),

  /// Слишком широкий/неатомарный вопрос.
  tooBroad('too_broad'),

  /// Прочее; свободного текста нет.
  other('other');

  const CriticReason(this.wireName);

  /// Машинное значение в ответе модели.
  final String wireName;
}

/// Карточка в запросе критика.
final class CriticCardInput {
  /// Создаёт входную карточку.
  const CriticCardInput({
    required this.id,
    required this.front,
    required this.back,
    this.sourceExcerpt = '',
  });

  /// Стабильный id карточки в пределах порции.
  final String id;

  /// Вопрос.
  final String front;

  /// Ответ.
  final String back;

  /// Цитата-источник (если есть).
  final String sourceExcerpt;
}

/// Один запрос к критику: порция карточек + материал юнита.
final class CriticBatchRequest {
  /// Создаёт запрос.
  const CriticBatchRequest({
    required this.cards,
    required this.unitText,
    required this.coverageBlock,
    this.stricter = false,
    this.repair = false,
  });

  /// Карточки порции.
  final List<CriticCardInput> cards;

  /// Текст юнита — материал для relevance/grounding.
  final String unitText;

  /// Непокрытые элементы `<coverage>`.
  final String coverageBlock;

  /// true — более строгая формулировка второго прохода.
  final bool stricter;

  /// true — порция раунда починки (вердикт окончательный).
  final bool repair;
}

/// Ответ критика по одной карточке.
final class CriticVerdictItem {
  /// Создаёт элемент ответа.
  const CriticVerdictItem({
    required this.id,
    required this.verdict,
    this.reason = CriticReason.other,
    this.fixHint = '',
    this.relevance = 3,
    this.grounding = 3,
    this.educational = 3,
    this.question = 3,
    this.answer = 3,
    this.clarity = 3,
  });

  /// Id карточки из запроса.
  final String id;

  /// Вердикт.
  final CriticVerdict verdict;

  /// Причина (enum).
  final CriticReason reason;

  /// Подсказка для починки, ≤ 80 символов.
  final String fixHint;

  /// Оценка релевантности 1..5.
  final int relevance;

  /// Оценка обоснованности материалом 1..5.
  final int grounding;

  /// Оценка образовательной ценности 1..5.
  final int educational;

  /// Оценка качества вопроса 1..5.
  final int question;

  /// Оценка качества ответа 1..5.
  final int answer;

  /// Оценка ясности 1..5.
  final int clarity;
}

/// Ответ критика на порцию + стоимость запроса.
final class CriticBatchResult {
  /// Создаёт ответ.
  const CriticBatchResult({
    required this.items,
    this.promptTokens = 0,
    this.completionTokens = 0,
  });

  /// Вердикты по карточкам запроса.
  final List<CriticVerdictItem> items;

  /// Токенов входа (usage провайдера).
  final int promptTokens;

  /// Токенов выхода (usage провайдера).
  final int completionTokens;
}

/// Порт критика: адаптер провайдера/HTTP (вне домена) или фейк в тестах.
abstract interface class CardCritic {
  /// Оценивает порцию.
  Future<CriticBatchResult> evaluate(CriticBatchRequest request);
}

/// Настройки стадии.
final class CriticSettings {
  /// Создаёт настройки.
  const CriticSettings({
    this.minRunCards = 15,
    this.forceSmallRuns = false,
    this.maxCardsPerBatch = 20,
    this.nonOkShareThreshold = 0.4,
    this.maxRecheckRequests = 2,
    this.maxFixHintLength = 80,
    this.repairEnabled = true,
  });

  /// Порог включения по плану прогона: `plannedCards >= minRunCards`.
  final int minRunCards;

  /// «По настройке»: включать критик и на малых прогонах.
  final bool forceSmallRuns;

  /// Максимальный размер порции (батч 15–20).
  final int maxCardsPerBatch;

  /// Доля `≠ ok`, выше которой батч подозрителен.
  final double nonOkShareThreshold;

  /// Максимум дополнительных запросов перепроверки на порцию.
  final int maxRecheckRequests;

  /// Предел длины `fix_hint` (символы).
  final int maxFixHintLength;

  /// true — `fix` уходит в раунд починки.
  ///
  /// false — production-режим без протокола исправления: `fix` возвращает слот
  /// (`drop`), и добор запрашивает следующую карточку. Так P6 можно включить,
  /// не роняя прогон на `UnsupportedError` в генераторе, пока полноценный
  /// repair не реализован отдельным срезом (ADR-072).
  final bool repairEnabled;

  /// true — критик включён для прогона на `plannedCards` карточек.
  bool isEnabledFor(int plannedCards) =>
      forceSmallRuns || plannedCards >= minRunCards;
}

/// Стадия семантического критика (P6).
///
/// В production подключена через `HttpCardCritic` (ADR-072); `repairEnabled:
/// false` — drop-only, пока в генераторе нет протокола правки. Сбой адаптера
/// обрабатывается fail-open: порция принимается, критик отключается.
final class CriticStage implements CardBatchAcceptanceStage {
  /// Создаёт стадию.
  CriticStage({required this.critic, this.settings = const CriticSettings()});

  /// Порт критика.
  final CardCritic critic;

  /// Настройки.
  final CriticSettings settings;

  int _requests = 0;
  int _promptTokens = 0;
  int _completionTokens = 0;
  int _restoredCards = 0;
  int _confirmedDrops = 0;
  int _repairDrops = 0;
  int _fixes = 0;
  int _skippedAfterBreaker = 0;
  bool _unreliable = false;
  Duration _elapsed = Duration.zero;

  /// Сколько запросов к критику сделано.
  int get requests => _requests;

  /// Суммарное время HTTP-вызовов критика (для таймингов прогона).
  Duration get elapsed => _elapsed;

  /// Токенов входа за прогон.
  int get promptTokens => _promptTokens;

  /// Токенов выхода за прогон.
  int get completionTokens => _completionTokens;

  /// Сколько карточек восстановлено после перепроверки.
  int get restoredCards => _restoredCards;

  /// Сколько drop подтверждено.
  int get confirmedDrops => _confirmedDrops;

  /// Сколько карточек отброшено в раунде починки (повторный fix/drop).
  int get repairDrops => _repairDrops;

  /// Сколько карточек отправлено в починку.
  int get fixes => _fixes;

  /// Сколько карточек пропущено после circuit breaker.
  int get skippedAfterBreaker => _skippedAfterBreaker;

  /// true — критик отключён для прогона (circuit breaker).
  bool get criticUnreliable => _unreliable;

  /// Сбрасывает счётчики и circuit breaker — новый отрезок прогона (P7.2).
  ///
  /// После перезапуска приложения критик обязан проверять заново: breaker —
  /// защита от плохой сессии, а не разрешение принимать остаток плана без
  /// проверки (ADR-068 §7, вопрос 3).
  void reset() {
    _requests = 0;
    _promptTokens = 0;
    _completionTokens = 0;
    _restoredCards = 0;
    _confirmedDrops = 0;
    _repairDrops = 0;
    _fixes = 0;
    _skippedAfterBreaker = 0;
    _unreliable = false;
  }

  @override
  Future<List<CardVerdict>> evaluateBatch(
    List<AcceptanceCard> cards,
    CardBatchContext context,
  ) async {
    if (cards.isEmpty) return const <CardVerdict>[];
    if (!context.enabled && !context.force) {
      return _allAccepted(cards.length);
    }
    if (_unreliable) {
      _skippedAfterBreaker += cards.length;
      return _allAccepted(cards.length);
    }

    final List<CardVerdict> verdicts = <CardVerdict>[];
    for (
      var offset = 0;
      offset < cards.length;
      offset += settings.maxCardsPerBatch
    ) {
      final int end = offset + settings.maxCardsPerBatch < cards.length
          ? offset + settings.maxCardsPerBatch
          : cards.length;
      final List<AcceptanceCard> chunk = cards.sublist(offset, end);
      late final List<CardVerdict> chunkVerdicts;
      try {
        chunkVerdicts = context.force
            ? await _evaluateRepairChunk(chunk, context, firstId: offset)
            : await _evaluateChunk(chunk, context, firstId: offset);
      } on GenerationException catch (error) {
        // Критик — улучшение качества, а не условие прогона: сетевой сбой или
        // невалидный ответ не должны отменять уже полученные карточки.
        // Fail-open: порция принимается, критик отключается до конца прогона.
        if (error.code == GenerationErrorCode.cancelled) rethrow;
        _unreliable = true;
        chunkVerdicts = _allAccepted(chunk.length);
      }
      verdicts.addAll(chunkVerdicts);
      if (_unreliable) {
        final int rest = cards.length - end;
        if (rest > 0) {
          _skippedAfterBreaker += rest;
          verdicts.addAll(_allAccepted(rest));
        }
        break;
      }
    }
    return verdicts;
  }

  /// Проход раунда починки: вердикт окончательный, без перепроверки.
  Future<List<CardVerdict>> _evaluateRepairChunk(
    List<AcceptanceCard> chunk,
    CardBatchContext context, {
    required int firstId,
  }) async {
    final List<CriticCardInput> inputs = _inputs(chunk, firstId);
    final CriticBatchResult result = await _call(
      inputs,
      context,
      stricter: false,
      repair: true,
    );
    final Map<String, CriticVerdictItem> byId = _index(result, inputs);
    final List<CardVerdict> verdicts = <CardVerdict>[];
    for (final CriticCardInput input in inputs) {
      final CriticVerdictItem item = byId[input.id]!;
      if (item.verdict == CriticVerdict.ok) {
        verdicts.add(const CardVerdict.accepted());
      } else {
        // Повторный fix или drop после починки — drop без второго прохода.
        _repairDrops++;
        verdicts.add(const CardVerdict.rejected(CardReasonCode.criticRejected));
      }
    }
    return verdicts;
  }

  /// Первый проход + (при необходимости) перепроверка одной порции.
  Future<List<CardVerdict>> _evaluateChunk(
    List<AcceptanceCard> chunk,
    CardBatchContext context, {
    required int firstId,
  }) async {
    final List<CriticCardInput> inputs = _inputs(chunk, firstId);

    final CriticBatchResult first = await _call(
      inputs,
      context,
      stricter: false,
      repair: false,
    );
    final Map<String, CriticVerdictItem> firstById = _index(first, inputs);

    final int nonOk = firstById.values
        .where((CriticVerdictItem item) => item.verdict != CriticVerdict.ok)
        .length;
    final bool suspicious =
        nonOk / inputs.length > settings.nonOkShareThreshold;

    final Map<String, CardReasonCode> deterministic =
        <String, CardReasonCode>{};
    final List<CriticCardInput> recheck = <CriticCardInput>[];
    for (final CriticCardInput input in inputs) {
      final CriticVerdictItem item = firstById[input.id]!;
      if (item.verdict == CriticVerdict.drop) {
        final CardReasonCode? code = _deterministicReason(input, item.reason);
        if (code != null) {
          deterministic[input.id] = code;
        } else {
          recheck.add(input);
        }
      } else if (item.verdict == CriticVerdict.fix && suspicious) {
        recheck.add(input);
      }
    }

    final Map<String, CriticVerdictItem> secondById =
        <String, CriticVerdictItem>{};
    for (final List<CriticCardInput> part in _splitRecheck(recheck)) {
      final CriticBatchResult second = await _call(
        part,
        context,
        stricter: true,
        repair: false,
      );
      secondById.addAll(_index(second, part));
    }

    if (suspicious && secondById.isNotEmpty) {
      final int nonOkSecond = secondById.values
          .where((CriticVerdictItem item) => item.verdict != CriticVerdict.ok)
          .length;
      if (nonOkSecond / secondById.length > settings.nonOkShareThreshold) {
        // Circuit breaker: решения критика не применяются, третьего прохода нет.
        _unreliable = true;
        return _allAccepted(chunk.length);
      }
    }

    return <CardVerdict>[
      for (final CriticCardInput input in inputs)
        _verdictFor(
          first: firstById[input.id]!,
          second: secondById[input.id],
          deterministicCode: deterministic[input.id],
        ),
    ];
  }

  CardVerdict _verdictFor({
    required CriticVerdictItem first,
    required CriticVerdictItem? second,
    required CardReasonCode? deterministicCode,
  }) {
    if (first.verdict == CriticVerdict.ok) {
      return const CardVerdict.accepted();
    }

    if (first.verdict == CriticVerdict.fix) {
      if (!settings.repairEnabled) {
        // Production без протокола правки: fix не занимает слот, добор берёт
        // следующую карточку. До этой ветки прогон падал бы на repair.
        _confirmedDrops++;
        return const CardVerdict.rejected(CardReasonCode.criticRejected);
      }
      if (second != null) {
        if (second.verdict == CriticVerdict.ok) {
          _restoredCards++;
          return const CardVerdict.accepted();
        }
        if (second.verdict == CriticVerdict.drop) {
          _confirmedDrops++;
          return const CardVerdict.rejected(CardReasonCode.criticRejected);
        }
        _fixes++;
        return CardVerdict.needsFix(_hint(second));
      }
      _fixes++;
      return CardVerdict.needsFix(_hint(first));
    }

    // first.verdict == drop
    if (deterministicCode != null) {
      _confirmedDrops++;
      return CardVerdict.rejected(deterministicCode);
    }
    if (second == null) {
      // Нет подтверждения — молча не восстанавливаем.
      _confirmedDrops++;
      return const CardVerdict.rejected(CardReasonCode.criticRejected);
    }
    if (second.verdict == CriticVerdict.ok) {
      _restoredCards++;
      return const CardVerdict.accepted();
    }
    if (second.verdict == CriticVerdict.fix) {
      if (!settings.repairEnabled) {
        _confirmedDrops++;
        return const CardVerdict.rejected(CardReasonCode.criticRejected);
      }
      _fixes++;
      return CardVerdict.needsFix(_hint(second));
    }
    _confirmedDrops++;
    return const CardVerdict.rejected(CardReasonCode.criticRejected);
  }

  /// Дешёвое детерминированное подтверждение причины drop.
  ///
  /// Только две причины (условие P6): `notEducational` → `detectCardTrivia`,
  /// `answerInQuestion` → `answerInFrontOverlap`. Остальные drop требует
  /// второго прохода.
  CardReasonCode? _deterministicReason(
    CriticCardInput input,
    CriticReason reason,
  ) {
    switch (reason) {
      case CriticReason.notEducational:
        final CardTriviaVerdict verdict = detectCardTrivia(
          front: input.front,
          back: input.back,
        );
        return verdict.isTrivia ? CardReasonCode.organizationalTrivia : null;
      case CriticReason.answerInQuestion:
        final double overlap = answerInFrontOverlap(
          front: input.front,
          back: input.back,
        );
        return overlap >= kAnswerInFrontOverlapThreshold
            ? CardReasonCode.answerInFront
            : null;
      case CriticReason.irrelevant:
      case CriticReason.notGrounded:
      case CriticReason.unclear:
      case CriticReason.duplicate:
      case CriticReason.tooBroad:
      case CriticReason.other:
        return null;
    }
  }

  /// Суб-батчи перепроверки: 5–8 при возможности, не более 2 запросов.
  ///
  /// При > 16 отклонённых жёсткий предел двух запросов важнее диапазона 5–8:
  /// оба суб-батча получаются больше восьми, но ни одна карточка не теряется.
  List<List<CriticCardInput>> _splitRecheck(List<CriticCardInput> inputs) {
    if (inputs.isEmpty) return const <List<CriticCardInput>>[];
    if (inputs.length <= 8 || settings.maxRecheckRequests < 2) {
      return <List<CriticCardInput>>[inputs];
    }
    final int first = (inputs.length + 1) ~/ 2;
    return <List<CriticCardInput>>[
      inputs.sublist(0, first),
      inputs.sublist(first),
    ];
  }

  Future<CriticBatchResult> _call(
    List<CriticCardInput> inputs,
    CardBatchContext context, {
    required bool stricter,
    required bool repair,
  }) async {
    final CriticBatchRequest request = CriticBatchRequest(
      cards: List<CriticCardInput>.unmodifiable(inputs),
      unitText: context.unitText,
      coverageBlock: context.coverageBlock,
      stricter: stricter,
      repair: repair,
    );
    _requests++;
    final Stopwatch watch = Stopwatch()..start();
    final CriticBatchResult result = await critic.evaluate(request);
    watch.stop();
    _elapsed += watch.elapsed;
    _promptTokens += result.promptTokens;
    _completionTokens += result.completionTokens;
    return result;
  }

  Map<String, CriticVerdictItem> _index(
    CriticBatchResult result,
    List<CriticCardInput> inputs,
  ) {
    final Map<String, CriticVerdictItem> byId = <String, CriticVerdictItem>{};
    for (final CriticVerdictItem item in result.items) {
      if (byId.containsKey(item.id)) {
        throw StateError('Критик вернул дубль id ${item.id}');
      }
      byId[item.id] = item;
    }
    for (final CriticCardInput input in inputs) {
      if (!byId.containsKey(input.id)) {
        throw StateError('Критик не вернул вердикт для ${input.id}');
      }
    }
    return byId;
  }

  List<CriticCardInput> _inputs(List<AcceptanceCard> cards, int firstId) {
    return <CriticCardInput>[
      for (var index = 0; index < cards.length; index++)
        CriticCardInput(
          id: 'c${firstId + index}',
          front: cards[index].front,
          back: cards[index].back,
          sourceExcerpt: _sourceExcerpt(cards[index]),
        ),
    ];
  }

  static String _sourceExcerpt(AcceptanceCard card) {
    final Object? value = card.payload['source_excerpt'];
    return value is String ? value : '';
  }

  String _hint(CriticVerdictItem item) {
    final String hint = item.fixHint.trim();
    if (hint.length <= settings.maxFixHintLength) return hint;
    return hint.substring(0, settings.maxFixHintLength);
  }

  static List<CardVerdict> _allAccepted(int count) =>
      List<CardVerdict>.filled(count, const CardVerdict.accepted());
}
