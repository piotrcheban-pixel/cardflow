/// Сборка выборки конструктора (SPEC A6.7/A7.19/A7.20, ADR-018).
///
/// Чистые функции без Flutter и БД: UI отдаёт снимок карточек, конфиг и
/// счётчики провалов — домен решает, какие карточки и в каком порядке войдут
/// в сессию. Порядок операций: фильтры → базовый порядок → разминка →
/// перемешивание → интерливинг → лимит (ADR-018 §2).
library;

import 'dart:convert';

import 'package:tezo/domain/cards/card.dart';
import 'package:tezo/domain/session/leech_repository.dart';
import 'package:tezo/domain/session/session_config.dart';
import 'package:tezo/domain/session/session_origin.dart';
import 'package:tezo/domain/session/session_plan.dart';
import 'package:tezo/domain/session/session_seed.dart';
import 'package:tezo/domain/study/study_fsrs_policy.dart';

/// Чистая сборка очереди конструктора.
abstract final class SessionBuilder {
  /// Сколько карточек поднимает разминка (середина диапазона 3–5 A7.19).
  static const int warmupSize = 4;

  /// Отбирает карточки по фильтрам в базовом порядке (без разминки,
  /// перемешивания и лимита) — для счётчика «доступно» и тестов.
  ///
  /// Приостановленные (`suspended`) карточки не входят никогда (ADR-008/ADR-018);
  /// отложенные (`buriedUntil > now`) — только в плановое изучение, лента их
  /// показывает (F-10/RM-12, решение A). Для [SessionMode.classic] дополнительно
  /// действует FSRS-eligibility (SM-001): в выборку попадают только новые
  /// карточки и карточки с наступившим сроком (`isDueForStudy`), иначе Classic
  /// перепланировал бы будущую карточку. Лента — свободный просмотр без FSRS
  /// (ADR-044), поэтому её `due` не ограничивает.
  static List<Card> select({
    required Iterable<Card> cards,
    required SessionConfig config,
    required Map<String, int> failureCounts,
    required DateTime now,
  }) {
    if (config.deckIds.isEmpty) return const <Card>[];
    final DateTime utcNow = now.toUtc();
    final Set<String> decks = config.deckIds.toSet();
    final List<Card> filtered = <Card>[
      for (final Card card in cards)
        if (_matches(
          card,
          config: config,
          decks: decks,
          failureCounts: failureCounts,
          now: utcNow,
        ))
          card,
    ];
    return List<Card>.unmodifiable(_baseOrder(filtered));
  }

  /// Собирает очередь сессии: фильтры → базовый порядок → разминка →
  /// перемешивание → интерливинг → лимит (ADR-018 §2); [seed] фиксирует
  /// перемешивание (тесты/воспроизводимость).
  ///
  /// `seed == null` — **не перемешивать** (базовый порядок ADR-008): так ведут
  /// себя тесты механических свойств конструктора и диагностические вызовы.
  /// Production передаёт seed новой сессии из `sessionSeedSourceProvider`
  /// (P5, ADR-088), поэтому каждый новый запуск получает новый порядок.
  ///
  /// Для [SessionMode.feed] возвращает **фиксированный пул** ленты, а не
  /// очередь показа: `N cards` задаёт размер пула, а порядок циклов
  /// генерирует движок ленты (ADR-080).
  static List<Card> build({
    required Iterable<Card> cards,
    required SessionConfig config,
    required Map<String, int> failureCounts,
    required DateTime now,
    int? seed,
  }) {
    if (config.mode == SessionMode.feed) {
      return _feedPool(
        cards: cards,
        config: config,
        failureCounts: failureCounts,
        now: now,
      ).cards;
    }
    return _classicQueue(
      cards: cards,
      config: config,
      failureCounts: failureCounts,
      now: now,
      seed: seed,
    );
  }

  /// План сессии: очередь и бюджет времени из лимита минут.
  ///
  /// Для ленты план несёт фиксированный пул и метаданные циклов — seed,
  /// разминку первого цикла и interleave (ADR-080); для классики поведение
  /// прежнее (ADR-018).
  static SessionPlan plan({
    required Iterable<Card> cards,
    required SessionConfig config,
    required Map<String, int> failureCounts,
    required DateTime now,
    int? seed,
  }) {
    if (config.mode == SessionMode.feed) {
      final _FeedPool pool = _feedPool(
        cards: cards,
        config: config,
        failureCounts: failureCounts,
        now: now,
      );
      return SessionPlan(
        cards: pool.cards,
        origin: SessionOrigin.constructor,
        timeBudget: config.limit.timeBudget,
        mode: SessionMode.feed,
        feedSeed: seed,
        feedWarmupIds: pool.warmupIds,
        feedInterleave: config.interleave,
      );
    }
    return SessionPlan(
      cards: _classicQueue(
        cards: cards,
        config: config,
        failureCounts: failureCounts,
        now: now,
        seed: seed,
      ),
      origin: SessionOrigin.constructor,
      timeBudget: config.limit.timeBudget,
      mode: config.mode,
    );
  }

  /// Классическая очередь: фильтры → разминка → перемешивание → интерливинг
  /// → лимит карточек (ADR-018 §2). Поведение не менялось.
  static List<Card> _classicQueue({
    required Iterable<Card> cards,
    required SessionConfig config,
    required Map<String, int> failureCounts,
    required DateTime now,
    int? seed,
  }) {
    final List<Card> selected = select(
      cards: cards,
      config: config,
      failureCounts: failureCounts,
      now: now,
    );
    if (selected.isEmpty) return const <Card>[];

    List<Card> rest = selected;
    List<Card> warmup = const <Card>[];
    if (config.warmup) {
      warmup = _warmupCards(rest);
      final Set<String> warmCards = <String>{
        for (final Card card in warmup) card.id,
      };
      rest = <Card>[
        for (final Card card in rest)
          if (!warmCards.contains(card.id)) card,
      ];
    }

    // P5 (ADR-088): перемешивание только по явному seed-у. `null` — базовый
    // порядок ADR-008 (тесты механических свойств конструктора, диагностика).
    // Production-экран конструктора всегда передаёт seed новой сессии.
    if (config.shuffle && seed != null) {
      rest = _shuffle(rest, seed);
    }
    // Интерливинг после перемешивания: иначе случайный порядок снова смешал бы
    // колоды и чередование (A7.19) перестало бы работать.
    if (config.interleave) rest = _interleave(rest);

    final List<Card> ordered = <Card>[...warmup, ...rest];
    final int? cap = config.limit.isMinutes ? null : config.limit.value;
    final List<Card> limited = cap == null || ordered.length <= cap
        ? ordered
        : ordered.sublist(0, cap);
    return List<Card>.unmodifiable(limited);
  }

  /// Пул ленты: фильтры → разминка первого цикла → `N cards` как размер пула.
  ///
  /// Лимит минут пул не режет (время ограничивает длительность сессии, а не
  /// набор); `shuffle` для ленты не имеет смысла — каждый цикл перемешивается
  /// заново, поэтому флаг здесь игнорируется. Interleave и разминка уходят
  /// в метаданные плана и действуют в движке циклов.
  static _FeedPool _feedPool({
    required Iterable<Card> cards,
    required SessionConfig config,
    required Map<String, int> failureCounts,
    required DateTime now,
  }) {
    final List<Card> selected = select(
      cards: cards,
      config: config,
      failureCounts: failureCounts,
      now: now,
    );
    if (selected.isEmpty) {
      return const _FeedPool(cards: <Card>[], warmupIds: <String>[]);
    }

    List<Card> rest = selected;
    List<Card> warmup = const <Card>[];
    if (config.warmup) {
      warmup = _warmupCards(rest);
      final Set<String> warmCards = <String>{
        for (final Card card in warmup) card.id,
      };
      rest = <Card>[
        for (final Card card in rest)
          if (!warmCards.contains(card.id)) card,
      ];
    }

    // Разминка входит в пул первой: при малом N пользователь всё равно
    // получает обещанные «лёгкие» карточки в первом цикле.
    final List<Card> ordered = <Card>[...warmup, ...rest];
    final int? cap = config.limit.isMinutes ? null : config.limit.value;
    final List<Card> pool = cap == null || ordered.length <= cap
        ? ordered
        : ordered.sublist(0, cap);

    final Set<String> poolIds = <String>{for (final Card card in pool) card.id};
    return _FeedPool(
      cards: List<Card>.unmodifiable(pool),
      warmupIds: List<String>.unmodifiable(<String>[
        for (final Card card in warmup)
          if (poolIds.contains(card.id)) card.id,
      ]),
    );
  }

  /// Разминка: выученные карточки с максимальной FSRS-стабильностью.
  static List<Card> _warmupCards(List<Card> cards) {
    final List<Card> learned = <Card>[
      for (final Card card in cards)
        if (card.state == CardState.review) card,
    ]..sort(_compareWarmup);
    final int count = learned.length < warmupSize ? learned.length : warmupSize;
    return learned.sublist(0, count);
  }

  static bool _matches(
    Card card, {
    required SessionConfig config,
    required Set<String> decks,
    required Map<String, int> failureCounts,
    required DateTime now,
  }) {
    if (!decks.contains(card.deckId)) return false;
    if (card.suspended) return false;
    // F-10 / RM-12, решение владельца A (2026-12-07): `buriedUntil`
    // ограничивает плановое изучение (ADR-008/ADR-018), но **не** ленту —
    // лента самостоятельный режим свободного просмотра (ADR-044, ADR-080),
    // и правило одинаково для обоих её входов: `FeedSessionEngine.start`
    // (prebuilt-пул) и `buildBrowseQueue` (из колоды) фильтруют только
    // `suspended`. Граница та же, что в `ReviewQueue.build` и
    // `ReviewSessionEngine._isBuried`: момент, равный `buriedUntil`, доступен
    // (`isAfter`, а не `isAtSameMoment`).
    if (config.mode == SessionMode.classic) {
      final DateTime? buried = card.buriedUntil;
      if (buried != null && buried.toUtc().isAfter(now)) return false;
    }
    // Classic планирует только новые карточки и карточки, срок которых наступил
    // (SM-001). Правило то же, что у Study-режимов (`isDueForStudy`), и стоит
    // до разминки/перемешивания/лимита: будущий `due` не может попасть в план
    // ни через один фильтр. Лента — просмотр без FSRS, её due не ограничивает.
    if (config.mode == SessionMode.classic && !isDueForStudy(card, now)) {
      return false;
    }
    if (config.tags.isNotEmpty && !card.tags.any(config.tags.contains)) {
      return false;
    }
    if (config.cardTypes.isNotEmpty &&
        !config.cardTypes.contains(card.cardType)) {
      return false;
    }
    if (config.states.isNotEmpty) {
      bool matchesAny = false;
      for (final SessionStateFilter filter in config.states) {
        if (_matchesState(card, filter, failureCounts)) {
          matchesAny = true;
          break;
        }
      }
      if (!matchesAny) return false;
    }
    return true;
  }

  static bool _matchesState(
    Card card,
    SessionStateFilter filter,
    Map<String, int> failureCounts,
  ) {
    return switch (filter) {
      SessionStateFilter.newCards => card.state == CardState.newCard,
      SessionStateFilter.inProgress =>
        card.state == CardState.learning || card.state == CardState.relearning,
      SessionStateFilter.review => card.state == CardState.review,
      SessionStateFilter.leeches =>
        (failureCounts[card.id] ?? 0) >= leechFailureThreshold,
    };
  }

  /// Базовый порядок ADR-008: карточки с `due` — по `due` ASC, затем новые —
  /// по `createdAt` ASC; тай-брек везде `id` ASC (детерминизм тестов).
  ///
  /// С итерации 7.11 новая карточка тоже имеет `due` (момент создания), поэтому
  /// различие — по `state`, а не по `due == null`: иначе новые карточки
  /// сортировались бы по времени создания вперемешку с запланированными.
  static List<Card> _baseOrder(List<Card> cards) {
    final List<Card> scheduled =
        <Card>[
          for (final Card card in cards)
            if (card.state != CardState.newCard) card,
        ]..sort((Card a, Card b) {
          final int byDue = (a.due ?? a.createdAt).compareTo(
            b.due ?? b.createdAt,
          );
          return byDue != 0 ? byDue : a.id.compareTo(b.id);
        });
    final List<Card> unscheduled =
        <Card>[
          for (final Card card in cards)
            if (card.state == CardState.newCard) card,
        ]..sort((Card a, Card b) {
          final int byCreated = a.createdAt.compareTo(b.createdAt);
          return byCreated != 0 ? byCreated : a.id.compareTo(b.id);
        });
    return <Card>[...scheduled, ...unscheduled];
  }

  /// Сравнение карточек разминки: стабильность DESC, затем `due` ASC, `id`.
  ///
  /// Битый `fsrs_json` не роняет сборку (карточка считается «не лёгкой»).
  static int _compareWarmup(Card a, Card b) {
    final int byStability = _stabilityOf(b).compareTo(_stabilityOf(a));
    if (byStability != 0) return byStability;
    final DateTime? dueA = a.due;
    final DateTime? dueB = b.due;
    if (dueA != null && dueB != null) {
      final int byDue = dueA.compareTo(dueB);
      if (byDue != 0) return byDue;
    } else if (dueA != null) {
      return -1;
    } else if (dueB != null) {
      return 1;
    }
    return a.id.compareTo(b.id);
  }

  static double _stabilityOf(Card card) {
    final String? raw = card.fsrsJson;
    if (raw == null) return 0;
    try {
      final Object? decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) return 0;
      final Object? stability = decoded['stability'];
      return stability is num ? stability.toDouble() : 0;
    } catch (_) {
      // Битый fsrs_json — карточка не считается лёгкой (ADR-018 §2).
      return 0;
    }
  }

  /// Round-robin по колодам (≈50/50, A7.19): порядок колод — по первому
  /// появлению в базовом порядке, внутри колоды порядок сохраняется.
  static List<Card> _interleave(List<Card> cards) {
    final Map<String, List<Card>> byDeck = <String, List<Card>>{};
    for (final Card card in cards) {
      byDeck.putIfAbsent(card.deckId, () => <Card>[]).add(card);
    }
    if (byDeck.length < 2) return cards;
    final List<List<Card>> queues = byDeck.values.toList(growable: false);
    final List<Card> result = <Card>[];
    for (int round = 0; ; round++) {
      bool added = false;
      for (final List<Card> queue in queues) {
        if (round < queue.length) {
          result.add(queue[round]);
          added = true;
        }
      }
      if (!added) break;
    }
    return result;
  }

  /// Fisher–Yates с `Random(seed)` — детерминированный порядок при заданном
  /// seed (тесты) и случайный в production (seed из времени).
  ///
  /// Реализация — общая `shuffleForSession` (P5, ADR-088): порядок сессии не
  /// зависит от того, какой сборщик её создал.
  static List<Card> _shuffle(List<Card> cards, int seed) =>
      shuffleForSession(cards, seed);
}

/// Фиксированный пул ленты и карточки разминки первого цикла (ADR-080).
class _FeedPool {
  const _FeedPool({required this.cards, required this.warmupIds});

  /// Пул: `N cards` после фильтров; минуты размер пула не режут.
  final List<Card> cards;

  /// Карточки разминки, входящие в [cards] (порядок разминки).
  final List<String> warmupIds;
}
