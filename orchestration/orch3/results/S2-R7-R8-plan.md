# S2-R7-R8 · План скорости (R7) и подсказки о тарифе (R8)

**Роль:** Auditor (read-only) · **Дата:** 2026-12-10 · **Ветка** `main`, HEAD `fbbae9c0`
**Метод:** только чтение (`read/grep/glob`). `flutter analyze/test/run` **не запускались**, `lib/`/`test/`/`tool/` не менялись.
Изменён ровно один файл — этот план. Все `file:line` проверены чтением в этой сессии (номера строк актуальны для HEAD `fbbae9c0`).
Каждая цифра помечена: **ФАКТ** (из артефакта/кода) или **ОЦЕНКА** (формула/экстраполяция).

---

## 0. Резюме для реализующего агента

| # | Работа | Выигрыш | Цена работы | Порядок |
|---|---|---|---|---|
| R7-0 | Диагностика: `FIRST_CARD`, `unitCalls`, `throttles` в журнал | 0 (мерило) | ~40 строк, поведение не меняется | 1 |
| R7-A | concurrency из аккаунта/профиля → P-путь + AIMD на 429/5xx | 1,4× (c=8, барьеры на месте) | 3 файла + 1 новый домен + проводка | 2 |
| R7-B | Стриминг «юнит/часть → приёмка+критик+progress» (закрывает R7-г и R7-б) | 2,5–3,1× (c=8 + снят барьер волны) | 2 доменных файла + 1 api-файл, аккуратная сериализация | 3 |
| R7-C | `ImageStage` параллельно приёмке | 3,4–4,3× | новый приватный пайплайн + 2 шва в `ImageStage` | 4 |
| R8 | Подсказка «пиковый тариф ×2, дешевле с HH:MM» до старта | — | домен-расписание + `clockProvider` + виджет + 2 строки ARB | параллельно R7-A |

Потолок ускорения **≈ 4×** (C6 §5, ОЦЕНКА): жёсткий пол — роутер + один раунд генерации + один ответ критика + поиск картинок.

**Живой замер, на котором всё считается** (`orchestration/genopt/runs/baseline_now/fixture5/summary.json`, ФАКТ):
30 юнитов, 50 карточек, `wall_ms = 190 971`, **`first_card_ms = 82 909`**, 32 cards-вызова, 2 critic, 2 image_classifier,
`cache_hit_pct = 89,55`, `cost_cny = 0,240174`, `tariff = off_peak`, `critic_unreliable = true`.

---

## 1. Карта кода: где что стоит (одна таблица, чтобы не переоткрывать)

| Что | `file:line` | Комментарий |
|---|---|---|
| Цикл волн P4 | `lib/domain/generation/acceptance/round_loop.dart:526-604` (`_execute`) | волна → приёмка → проверка прогресса |
| Одна волна | `:827-955` (`_runWave`) | `_call` initial `:844-849`, `_processReply` `:857`, expandedRetry `:867`, redistribution `:894`, repair `:941` |
| Вызов генератора (барьер) | `:984-1031` (`_call`) → `:1018` `await generator.generate(request)` | волна ждёт **все** юниты |
| Приёмка по юнитам (последовательно) | `:1037-1152` (`_processReply`), `pipeline.evaluateAll` `:1079-1082`, цикл приёма `:1084-1140` | `await` внутри `for` по юнитам |
| Принятие карточки → `onAccepted` | `:1154-1178` (`_acceptCard`, `:1176`) | единственный выход «карточка принята» |
| Пул воркеров генератора | `lib/api/generation/unit_cards_generator.dart:140-160` | `Future.wait` = барьер `:158-160`; `workers = min(concurrency, units.length)` `:154-157` |
| Части квоты юнита (последовательно) | `:208-234` | часть ≤ `kRoundMaxCardsPerRequest = 25` (`cards_part_generator.dart:37`) |
| `kUnitGenerationConcurrency = 3` | `unit_cards_generator.dart:41-46`, дефолт `:64`, assert `:66` | константа, не настройка |
| Шов `unitConcurrency` уже есть | `lib/api/generation/generation_p_path.dart:218`, поле `:275-276`, `_generatorFor` `:1371-1394` (`:1392`) | **проводка отсутствует** (см. §3) |
| Проводка production | `lib/ui/state/app_providers.dart:522-570` | `unitConcurrency` не передаётся (ФАКТ) |
| Профиль модели (deepseek c=2) | `lib/domain/generation/model_profile.dart:120-135`; единственный потребитель — legacy `allocation.dart:769-774` | в P-пути не читается |
| Прогресс per card | `generation_p_path.dart:611-629` (эмиссия `:621-628`); `GenerationProgress` — `generation_run.dart:116-145` | **уже поштучно** (см. §2) |
| UI живых карточек | `lib/ui/generation/generation_screen.dart:1502-1515` (`_buildBody`), `:2431-2485` (`_LiveCardsStrip`) | читает `_progress.cards` |
| ImageStage (хвост) | `generation_p_path.dart:659-671`, `_runImageStage` `:1844-1870`, `_updateDraftImages` `:1873-1884`; resume `:1309-1316` | после `loop.run()`, после `saveRoundFinal` |
| Политика ImageStage | `lib/domain/generation/images/image_stage_models.dart:309-334` | `classifyBatchSize 40`, `classifyConcurrency 2`, `searchConcurrency 3`, `searchBudget 180 с` |
| Леджер/бюджет внутри `run()` | `image_stage.dart:70-81` (seed), `:290-297` (reserve), `:216-219` (spent) | **на каждый вызов `run()` новый** — критично для §5 |
| Критик = batch-стадия | `lib/domain/generation/acceptance/pipeline.dart:181-230`; сборка `generation_p_path.dart:572-577` | `batchStages: [nearDuplicate, critic]` |
| Порции критика | `lib/domain/generation/acceptance/critic_stage.dart:216` (`maxCardsPerBatch 40`), `:328-378` (`evaluateBatch`), `:341-366` | находка F1 (§4) |
| 429/5xx: транспорт | `lib/api/http/generation_http_client.dart:56-90` (цикл), `:279-293` (маппинг 429/5xx), `:96-115` (`_waitBeforeRetry`) | backoff занимает слот воркера |
| `RetryPolicy` дефолты | `lib/api/http/retry_policy.dart:62-68`, `decide` `:104-121`, backoff `:125-134` | 4 попытки, `Retry-After > 60 с` → `giveUp` |
| Повтор части внутри юнита | `lib/api/generation/cards_part_generator.dart:110-157` (`:149-155` — rethrow) | 429/5xx **пробрасывается наружу** |
| Отчёт/метрики | `generation_p_path.dart:1533-1555` (`_audit`, `_logTimings`), `_GenerationStats` `:2206` | `FIRST_CARD` в журнале отсутствует |
| Тестовый шов P-пути | `test/integration/generation_p_path_injection_test.dart:46-74` | пик конкурентности уже измеряется |
| Фейковый транспорт | `test/helpers/generation_fakes.dart:306-351` (`FakeGenerationTransport`) | офлайн-тесты R7 |
| Фейковый caller с задержкой | `test/unit/api/generation/unit_cards_generator_concurrency_test.dart:89-135` (`_TrackingCaller`) | заготовка для AIMD/стриминга |

---

## 2. R7-г · «карточки по мере принятия»: `onProgress` уже это делает — но ждёт всю волну

**Ответ на вопрос задачи: ждать 50 карточек не нужно, но сейчас ждём всю первую волну — это хуже.**

ФАКТ по коду:
1. `onAccepted` вызывается на **каждую** принятую карточку (`round_loop.dart:1176`), и P-путь на ней же эмитит
   `GenerationProgress(phase: receiving, cards: accepted)` (`generation_p_path.dart:621-628`). Эмиссии после
   `sink.save` — то есть после записи черновика (правильно: показанное не должно теряться).
2. UI читает именно `_progress.cards` (`generation_screen.dart:1502-1515`, `:2485`) — полоса живых карточек и
   счётчик «Принято N из M» (`_ProgressView` `:2417-2421` → `GenerationV3ProgressView`) растут поштучно.
3. **Но** первая эмиссия физически не может случиться раньше, чем `UnitCardsGenerator.generate` вернёт ответ:
   `Future.wait(workers)` (`unit_cards_generator.dart:158-160`) не отдаёт управление, пока не закончат **все**
   юниты волны, а приёмка начинается только после `await generator.generate(...)` (`round_loop.dart:1018`,
   затем `_processReply` `:857`). Это C6 §2-B1 в коде.

ФАКТ по живому замеру (`baseline_now/fixture5`): 30 юнитов при `c=3` ⇒ волна 1 = ⌈30/3⌉ = **10 раундов**,
**первая карточка — 82,9 с** (82 909 мс), при `wall = 191 с`. Средняя латентность cards-вызова
`236 442/32 = 7,4 с`; 82,9 ≈ 10 × 8,3 с (ОЦЕНКА сходимости: латентность волны 1 выше средней).
Проверка «не 50 карточек»: карточки появляются **по одной, но все — сразу после конца волны**; между нажатием
«Сгенерировать» и первой карточкой проходит вся волна, а не один ответ модели.

**Цель R7-B:** первая карточка после **первого** ответа юнита (`≈ L_g ≈ 4–8 с`), а не после волны.

### 2.1 Правка: стриминг «юнит готов → приёмка сразу» (шов S1)

1. `round_loop.dart:109-134` — в `RoundRequest` добавить необязательный приёмник:
   ```dart
   /// Вызывается генератором, как только ответ ОДНОГО юнита готов.
   /// Контракт порта (`GenerationRoundGenerator`) не меняется.
   typedef RoundUnitReplySink = Future<void> Function(String unitId, UnitReply reply);
   // в RoundRequest:  this.onUnitReply
   final RoundUnitReplySink? onUnitReply;
   ```
2. `unit_cards_generator.dart:140-152` — в `worker()` после `_generateUnit(...)`:
   `await request.onUnitReply?.call(unitId, outcome.reply);` **до** записи в `replies[index]`.
   Ошибка приёмника пробрасывается (тихая потеря принятого недопустима — как у `onAccepted`).
3. `round_loop.dart:1037-1152` — вынести тело цикла `for (entry in allocation.entries)` (строки `:1045-1150`)
   в `Future<void> _processUnitReply(_RunState state, {required String unitId, required int requested, required UnitReply? unitReply})`
   без изменения логики (это механический перенос: контекст `:1070-1078`, `evaluateAll` `:1079-1082`, приём `:1084-1140`,
   `_emitUnitProgress` `:1142-1149`).
4. `_runWave` (`:844-849`) передаёт `onUnitReply`, который **ставит задачи в очередь с одним исполнителем**
   (см. §6, риск R-4) и запоминает обработанные `unitId` в локальном `Set<String> processedThisCall`;
   затем `_processReply(..., skipUnits: processedThisCall)` пропускает уже обработанные юниты.
5. `_updateStreaks` (`:1363-1393`) остаётся на собранном `RoundReply` — на потоковую приёмку не влияет.

**Почему нельзя просто «вызывать `_processReply` из воркера»:** `CriticStage` и `NearDuplicateCardStage` —
стадии с состоянием (`critic_stage.dart:315-325` `reset()`, счётчики/breaker;
`near_duplicate_stage.dart:25-43` — индекс фронтов + `remember`), плюс `sink.save` пишет в drift. Все они
обязаны исполняться **строго последовательно**
(один слот). Потоковыми могут быть только сетевые вызовы генератора. Это ограничение — в DoD.

### 2.2 Тесты R7-г
- `test/unit/api/generation/unit_cards_generator_streaming_test.dart` (новый): 3 юнита, задержка модели
  10/20/40 мс (`_TrackingCaller` из `unit_cards_generator_concurrency_test.dart:89-135`), круг `onUnitReply` →
  порядок вызовов = порядок завершения, а не порядок запроса; `replies` в `RoundReply` при этом в порядке запроса.
- `test/integration/generation_p_path_streaming_test.dart` (новый, по образцу `generation_p_path_injection_test.dart:46-74`):
  `GenerationPPathRunner` + `FakeGenerationTransport`-подобный caller, 3 юнита с задержкой; рекордер `onProgress`.
  Ассерты: (а) первый `GenerationProgress.cards.isNotEmpty` приходит **до** завершения последнего юнита
  (`firstProgressMs < totalMs / 2`, assertion-level сообщение с обоими числами); (б) число progress-событий
  с непустыми карточками ≥ числа принятых карточек; (в) `result.cards` совпадает по составу с
  непрерывным прогоном (те же `front`), т.е. стриминг не меняет результат.
- `test/unit/domain/generation/round_loop_streaming_test.dart` (новый): приёмка не задваивается при
  «стрим + полный reply» (защита от двойного приёма): `state.accepted` равен числу карточек, `planCardId`
  в наборе `acceptedIds` не повторяются.
- Добавить в журнал `FIRST_CARD` (§R7-0) и использовать его в приёмке задачи.

---

## 3. R7-а · Конкурентность: профиль/аккаунт → P-путь + AIMD на 429/5xx

### 3.1 Проброс значения (ФАКТ: сегодня дойти не может)

Сегодня `GenerationPPathRunner.unitConcurrency` (`generation_p_path.dart:218`, `:275-276`) в production не
передаётся (`app_providers.dart:542-570`) ⇒ всегда `kUnitGenerationConcurrency = 3`
(`unit_cards_generator.dart:46`, `:1392`). Профиль `concurrency: 2` (`model_profile.dart:126`) потребляет только
legacy `allocation.dart:769-774`.

**Правка (3 шага):**
1. `lib/domain/generation/provider_account.dart` — новое поле `int? unitConcurrency`:
   конструктор `:30-49`, поле рядом с `:126`, `copyWith` `:152-169`, `toJson` `:259-279`
   (ключ `'unit_concurrency'`), `fromJson` `:286-338` (через `_positiveIntFromJson`, `null` при отсутствии/≤0),
   `==`/`hashCode` `:340-395`. Формат JSON остаётся совместимым (v1/v2 читаются, новое поле аддитивно).
2. `lib/domain/generation/unit_concurrency.dart` (новый, чистый Dart, без Flutter):
   ```dart
   /// max = явное значение аккаунта → ModelProfile.concurrency → kUnitGenerationConcurrency(3)
   /// clamp: 1..16 (защита от «12» в JSON и от нуля).
   int resolveUnitConcurrency(ProviderAccount account);
   ```
   Профиль ищется как в `model_profile.dart` (по `modelId`, затем по `presetId`/провайдеру), **не** по протоколу.
3. `app_providers.dart:542-570` — `generationPPathProvider` читает `effectiveProviderAccountsProvider`
   выбранного аккаунта **нельзя** (runner на весь прогон), поэтому `unitConcurrency` передаётся из запроса:
   самый дешёвый шов — `GenerationRequest`/`GenerationRunRequest` уже несут аккаунт
   (`generation_p_path.dart:306` `request.account.id`), значит `_generatorFor` может вызвать
   `resolveUnitConcurrency(scope.account)` вместо `unitConcurrency ?? kUnitGenerationConcurrency`
   (`generation_p_path.dart:1392`). Приоритет: явный шов `unitConcurrency` (стенд/абляция, как сейчас) →
   аккаунт/профиль → 3. **Проводку менять не нужно**; меняется одна строка `:1392` + импорт.

Дефолт поведения: **3** (как сейчас) для аккаунтов без явного значения ⇒ регресс S1/50 = ¥0.199770 сохраняется
(`test/integration/generation_p_path_injection_test.dart:76-103` обязан остаться зелёным).

### 3.2 Живой подбор 4/8/12

| c | раундов ⌈30/c⌉ | first card, ОЦЕНКА | wall, ОЦЕНКА | 429-риск |
|---|---|---|---|---|
| 3 (сейчас) | 10 | **82,9 с** (ФАКТ) | **191 с** (ФАКТ) | низкий (0 ошибок в live) |
| 4 | 8 | ≈ 66 с | ≈ 155 с | низкий |
| 8 | 4 | ≈ 33 с | ≈ 105 с | средний |
| 12 | 3 | ≈ 25 с | ≈ 95 с | высокий |

ОЦЕНКА получена масштабированием живой волны (8,3 с/раунд); `wall` — минус независящий хвост ImageStage
(классификатор 34,6 с ФАКТ). Сверка с C6 §5: «только c=8» = 1,4×, «c=8 + снят барьер» = 2,5–3,1×,
«+ImageStage» = 3,4–4,3× — сходится по порядку величины.

Стенд уже умеет: `CB_CONCURRENCY` → `config.unitConcurrency`, в summary пишется `concurrency`
(`tool/orch3/cost_bench/bench.dart:430`), в `budget`: одна S2-подобная live-сессия ≈ **¥0,24** (ФАКТ
`fixture5`), значит A/B {3,4,8,12} ≈ **¥1,0** — в бюджете ¥13 допустимо.
Метрики для выбора: `first_card_ms`, `wall_ms`, `llm_errors`, `retry_after` (нет в jsonl — см. R7-0),
`cache_hit_pct`, `cost_per_accepted_cny`.

### 3.3 AIMD (адаптивная конкурентность)

`lib/domain/generation/concurrency/adaptive_concurrency.dart` (новый, чистый Dart, `ports.dart` `Clock`):

```dart
final class AdaptiveConcurrency {
  AdaptiveConcurrency({
    required int max,                 // resolveUnitConcurrency(account)
    int initial = 3,
    int min = 1,
    double decreaseFactor = 0.7,
    int increaseAfterSuccesses = 6,
    Duration cooldown = const Duration(seconds: 20),
    Clock clock = const SystemClock(),
  });

  int get current;      // действующий лимит
  int get peak;         // максимум за прогон
  int get throttles;    // 429 (после исчерпания RetryPolicy)
  int get serverErrors; // 5xx
  int get increases; int get decreases;

  Future<void> acquire();   // ждёт «слот» по current (FIFO, без busy-wait)
  void release();
  void onSuccess();
  void onThrottle({Duration? retryAfter});
  void onServerError();
}
```

Правила (AIMD, ровно так):
- **уменьшение (MD)**: `onThrottle` → `current = max(min, (current * 0.7).floor())`, `successStreak = 0`,
  `cooldownUntil = now + max(retryAfter ?? 5 с, cooldown)`, `throttles++`. `onServerError` — то же,
  но `cooldown = 10 с`, `serverErrors++` (5xx — перегрузка, а не лимит).
- **увеличение (AI)**: `onSuccess` → `successStreak++`; если `current < max` **и** `successStreak >= 6`
  **и** `now >= cooldownUntil` → `current++`, `successStreak = 0`, `increases++`.
- таймауты/соединение — **не** сигнал лимита: только счётчики, лимит не меняется (иначе один флап сети режет пул).
- инварианты: `min <= current <= max` всегда; `acquire()` не блокируется навсегда при уменьшении `current`,
  пока есть ждущие (`release()` будит следующего, если `active < current`).
- **где хранить:** экземпляр создаётся **на прогон** внутри `UnitCardsGenerator` (поле `final AdaptiveConcurrency? governor`)
  и передаётся из `_generatorFor` (`generation_p_path.dart:1371-1394`); персистентности в БД в этой задаче нет
  (фаза 2 — писать наблюдённый peak в `generation.model_capabilities`, ADR-039, без изменения схемы БД).
- **где сигналы:** `unit_cards_generator.dart:214-219` — вокруг `unitParts.generate(...)`:
  ```dart
  try { final r = await unitParts.generate(...); governor?.onSuccess(); ... }
  on GenerationException catch (e) {
    switch (e.code) {
      case GenerationErrorCode.rateLimited:  governor?.onThrottle(retryAfter: e.retryAfter); return _failedUnit(...);
      case GenerationErrorCode.serverUnavailable: governor?.onServerError(); return _failedUnit(...);
      default: rethrow;   // 401/402/413/400 — не «давление», решение пользователя
    }
  }
  ```
  `_failedUnit` возвращает `UnitReply(unitId: unitId, cards: const [], fewFacts: false)` — **`fewFacts: false`
  обязательно**: иначе `_updateStreaks` (`round_loop.dart:1379-1387`) пометит юнит исчерпанным и план
  потеряет квоту навсегда (это была бы тихая потеря заказа).

**Ключевой факт, почему это в scope R7-а, а не «улучшение»:** сегодня 429, переживший 4 попытки
`RetryPolicy` (`retry_policy.dart:62-68`), через `cards_part_generator.dart:149-155` улетает из воркера в
`Future.wait` (`unit_cards_generator.dart:158`) и **роняет весь прогон**. При c=8–12 это происходит заметно
чаще; без изоляции мы обменяем время на потерянные прогоны.

### 3.4 Метрики (журнал `GenerationAuditLog`, ADR-073) — одна строка на прогон
`concurrency: start=… peak=… min=… throttles=… 5xx=… increases=… decreases=… unitCalls=… firstCardMs=…`
Плюс `GenerationDiagnostics` (debug-only, ADR-024) — код/retryAfter каждого троттла. Публично ничего нового.

### 3.5 Тесты R7-а
1. `test/unit/domain/generation/adaptive_concurrency_test.dart` (новый): MD floor 1; AI только после 6 успехов
   и после cooldown; не выше `max`; `acquire/release` FIFO; уменьшение при живых ждущих не вешает очередь;
   таймаут не меняет лимит; `peak`/счётчики.
2. `test/unit/domain/generation/unit_concurrency_test.dart` (новый): приоритет аккаунт → профиль → 3;
   клампы (`0`, `-1`, `99` → соответственно 3/3/16, `null` → профиль).
3. `test/unit/api/generation/unit_cards_generator_aimd_test.dart` (новый): фейковый caller бросает
   `GenerationException(rateLimited)` первые K вызовов → (а) `generate` **не бросает**, (б) reply юнита пустой и
   `fewFacts == false`, (в) `governor.current` уменьшился, (г) принятые из успешных юнитов не потеряны,
   (д) следующий вызов идёт с меньшей параллельностью (замер `maxActive`).
4. `test/integration/generation_p_path_injection_test.dart:46-74` — расширить: `account.unitConcurrency = 2`
   (без явного шва) даёт пик 2; `null` — пик 3.
5. Офлайн-429 на локальном endpoint — переиспользовать образец
   `test/integration/generation_recovery_http_test.dart` (уже есть per AGENTS.md), новый файл не обязателен.

---

## 4. R7-б · Критик конвейером на каждую готовую часть

ФАКТ: критик — batch-стадия конвейера (`generation_p_path.dart:572-577`), вызывается из `_processReply`
(`round_loop.dart:1079-1082`) **на юнит**, то есть стартует после конца **всей** волны (B1) и далее идёт
строго по юнитам (B2, `await` внутри цикла `:1045-1150`).

**Находка F1 (minor, для реализующего — не забыть):** `critic_stage.dart:341-366` задуман как
«порции идут bounded-параллельно» (комментарий `:343-345`), но `end = offset + batch`, поэтому внутренний
`for (index = offset; index < end; index += batch)` исполняется **ровно один раз** и `Future.wait` ждёт один
chunk; 50 карточек = 40 + 10 последовательно. Правка (если решим чинить): предвычислить список чанков
`sublist`-ами и отправить их все в `Future.wait`. В рамках R7-б это **не обязательно**, но убирает лишний `L_c`
на больших квотах и делает комментарий правдой. Отдельный тест: `critic_stage_parallel_test.dart` с фейковым
`CardCritic`, замеряющим одновременность (как `_TrackingCaller`).

**Правка R7-б (после R7-B, тот же шов):**
1. Стриминговый приёмник получает не «готовый юнит», а **каждую готовую часть**: в
   `unit_cards_generator.dart:208-234` после `result = await unitParts.generate(...)` и накопления `payloads`
   вызывать `request.onUnitReply?.call(...)` с текущим срезом `AcceptanceCard` (нужен вариант приёмника
   `RoundPartReplySink(unitId, cards, partIndex)`; приёмник юнита оставить для совместимости тестов).
2. `_processUnitReply` принимает `List<AcceptanceCard> cards` и `int requestedQuota` (= аллокация **волны** для
   юнита, `allocation[unitId]`). Локальный `acceptedHere` из `:1084-1140` переезжает в `_RunState`
   (`Map<String,int> acceptedInCallByUnit`), **сбрасывается в начале каждого `_call`** (`:984-1031`), а лимит на
   часть = `min(requestedQuota − acceptedInCallByUnit[unitId], остаток квоты юнита)`. Без этого части одной
   волны смогут суммарно принять больше аллокации (нарушение `quotaDone <= quotaTarget`, `:722-728`).
3. `<coverage>` для контекста критика пересчитывается перед каждой частью
   (`buildPromptContextBlocks`, `:1073-1076`) — это дешёвая чистая функция.
4. `_emitUnitProgress` (`:1189-1217`) вызывается на часть: `partIndex` сейчас жёстко `0` (`:1209`) —
   передавать реальный индекс части (поле уже есть в `UnitRoundProgress`).

**Риск качества/стоимости:** критик на 25 карточек — те же 1–2 запроса, что и на 50 (порог 40 в
`critic_stage.dart:216`), поэтому **число вызовов не растёт**. Проверить в live-замере `critic.calls`
(в `fixture5` было 2 — ФАКТ). Отдельно: в `fixture5` `critic_unreliable = true` при 2 вызовах и
`critic_rejected = 0` (ФАКТ) — это дефект качества критика, R7-б его **не** лечит и не должен маскировать.

**Тесты R7-б:** `test/unit/domain/generation/round_loop_part_streaming_test.dart` — 1 юнит, квота 50
⇒ 2 части по 25; ассерты: критик вызван 2 раза (фейковый `CardBatchAcceptanceStage` с журналом),
первый вызов критика происходит **до** генерации второй части (порядок событий), `requested` для частей
не превышает квоту, `accepted` = 50.

---

## 5. R7-в · `ImageStage` параллельно приёмке

ФАКТ: сегодня строго хвост — `await loop.run()` (`generation_p_path.dart:645`) → `_saveRoundFinal` (`:649`)
→ `_runImageStage` (`:661`). В `fixture5` классификатор картинок = 2 вызова, 34,6 с (ФАКТ) — это `≈18 %`
от `wall`, целиком в хвосте.

**Правка: приватный насос `_ImagePump` в `generation_p_path.dart`** (не в домене: нужны `sink`, `onProgress`, часы):

```dart
void add(GeneratedCard card);              // вызывается из onAccepted (:618) после sink.save
Future<ImageStageOutcome?> finish();       // ждёт in-flight, мержит по исходному индексу
```
- очередь копит карточки; при накоплении `chunkSize` (по умолчанию 10) **или** простое ≥ `idleFlush` (5 с)
  запускается `stage.run(chunk, runId:…, account:…)` в фоне; **не более 1 in-flight** (иначе классификатор
  конкурирует за лимит с генерацией, см. `image_stage_models.dart:323-327` — комментарий прямо предполагает,
  что P8 идёт ПОСЛЕ P4).
- мерж по **исходному индексу** в `accepted` (не по hash: `GeneratedCard` не имеет `contentHash`, только
  `front/back/unitId`; `ImageStageOutcome.cards` сохраняет порядок `image_stage.dart:330-340`).
- `updateDraftImages` по каждому готовому чанку (раньше — по всем в конце, `:671`), ошибка черновика не валит прогон
  (как `:1873-1884`).
- `shuffleCards` — после мержа (как сейчас `:667-670`).

**Два обязательных шва в `ImageStage` (иначе тихая порча данных):**
1. `image_stage.dart:70-81` — `ImageIdentityLedger` создаётся **внутри** `run()` ⇒ при разбиении на чанки
   дедупликация картинок между чанками исчезнет (одно фото у двух карточек). Шов: необязательный параметр
   `ImageIdentityLedger? ledger` в `run(...)`; насос передаёт один общий экземпляр.
2. `image_stage.dart:216-219` — `spent`/`searchBudget` локальны ⇒ каждый чанк получил бы свои 180 с
   (то есть бюджет × число чанков). Шов: необязательный `ImageSearchBudget? budget` (изменяемый объект с
   `spent`/`limit`), общий на прогон; либо `searchBudgetOverride` и деление лимита на число чанков.
3. Дополнительно: классификатор при перекрытии должен идти с `classifyConcurrency = 1`
   (политика уже параметризована, `image_stage_models.dart:315`) и его 429 — в тот же `AdaptiveConcurrency`
   (`onThrottle`), чтобы перекрытие не удваивало давление на провайдера.

**Флаг:** `GenerationPPathRunner.imageOverlap` (по образцу R-INJ, `generation_p_path.dart:272-282`) — `false` =
текущее поведение (хвост), `true` = насос. После live A/B дефолт переключается, стенд обязан сохранить
воспроизводимость S1/50 = ¥0,199770 (число и порядок вызовов при `false` не меняются).

**Тесты R7-в:** `test/integration/generation_p_path_image_overlap_test.dart` (новый, in-memory БД):
(a) `imageOverlap: true` — первый вызов `ImageStage.run` происходит **до** завершения цикла волн
(фейковая стадия с журналом вызовов и задержкой); (b) итоговый порядок/состав карточек совпадает с
`imageOverlap: false` (сравнение по `front`, без учёта перемешивания — фиксированный seed);
(c) сбой стадии не теряет карточки (как `generation_p_path.dart:1851-1869`); (d) общий леджер: два чанка с одинаковым URL дают
одну картинку (фейковый `CardImageFinder` возвращает один URL); (e) бюджет не умножается: суммарный
`spent` ≤ 180 с (фейковые часы).

---

## 6. R7-0 · Диагностика (делать первым, поведение не меняется)

1. `generation_p_path.dart:611-629` — в `onAccepted` запомнить первый момент непустого `accepted` и в конце
   `_logTimings` (`:1543-1555`) дописать `FIRST_CARD=$ms ms` и `LAST_CARD=$ms`. Строки журнала уже
   `ROUTER/PLAN/GENERATION/CRITIC/IMAGES` — добавление `FIRST_CARD` совместимо (парсер журнала — человек).
2. `unit_cards_generator.dart` — счётчик `unitCalls` и `throttles` (429/5xx, увиденные воркером).
3. Одна сводная строка `concurrency: …` (§3.4).
4. Стенд `tool/orch3/cost_bench` **не менять** (см. риск R-9): `first_card_s` стенда = момент первого
   *ответа модели с карточками* (`scripted_transport.dart:159-160`, `bench.dart:379`), а не принятой карточки —
   это разные величины, и в отчётах их нужно называть по-разному.

Тест: `test/integration/generation_p_path_audit_test.dart` (новый или расширение injection-теста): подменить
`GenerationAuditLog`, прогнать 3 юнита на фейковом caller, проверить наличие строк с `FIRST_CARD=`,
`concurrency:` и что `FIRST_CARD <= GENERATION`.

---

## 7. R8 · Подсказка о тарифе перед запуском

### 7.1 Что известно (ФАКТ)
Правило тарифа DeepSeek: пик — Beijing (UTC+8) Mon–Fri **09:00–12:00** и **14:00–18:00**, иначе off-peak;
пиковый тариф = **×2** к off-peak по всем трём компонентам
(`tool/orch3/cost_bench/pricing.dart:33-58`; `orchestration/orch3/baseline/pricing_notes.md`).
Сейчас `ProviderAccount.pricing` (`generation_pricing.dart:26-119`) — **пусто** у каталога: «в `lib/` цен нет»
(D-005/A2.0), `provider_preset.dart` цен не содержит (проверено: 0 вхождений price/cost).

### 7.2 Домен: расписание, а не цены
`lib/domain/generation/tariff/tariff_window.dart` (новый, без Flutter):
```dart
enum GenerationTariff { peak, offPeak }

final class TariffSchedule {
  const TariffSchedule({
    required this.utcOffset,      // Duration(hours: 8)
    required this.peakWindows,    // [(startMinute: 540, endMinute: 720), (840, 1080)]
    required this.peakMultiplier, // 2 — ОТНОШЕНИЕ тарифов, не цена
    this.sourceRef, this.verifiedOn, // как у ProviderPresetModel (provider_preset.dart:36-45)
  });
  GenerationTariff tariffAt(DateTime instant);        // weekend → offPeak
  DateTime? nextOffPeakStart(DateTime instant);       // конец текущего пикового окна (UTC) / null
}

const TariffSchedule kDeepSeekTariffSchedule = TariffSchedule(… '2026-12-10');

/// null — расписание неизвестно (все, кроме deepseek): подсказку не показываем.
TariffSchedule? tariffScheduleFor(ProviderAccount account) =>
    providerPresetByBaseUrl(account.baseUrl)?.id == 'deepseek' ? kDeepSeekTariffSchedule : null;
```
Версия правила берётся из `pricing.dart:51-58` дословно (включая «праздники КНР не моделируются» —
это известное ограничение, его надо повторить в doc-комментарии).
**Решение D-R8-1 (требует подтверждения оркестратора):** `peakMultiplier = 2` — единственное числовое
ценовое отношение, попадающее в `lib/`. Это не цена (нет ¥/$), поэтому D-005 формально не нарушен, но если
владелец настаивает на «0 ценовых чисел в lib», вариант B: убрать `peakMultiplier`, а в ARB писать
«цена выше» без числа — тогда требование задачи («цена ×2») не выполняется. Рекомендация: вариант A.

### 7.3 Время: `Clock` (единственный источник «сейчас»)
- `lib/ui/state/app_providers.dart` — новый провайдер по образцу `sessionSeedSourceProvider:176-184`:
  ```dart
  /// Часы UI (подменяются в тестах): тарифное окно считается по ним.
  final clockProvider = Provider<Clock>((ref) => const SystemClock());
  ```
- Экран читает `ref.watch(clockProvider).now()`; **`DateTime.now()` в виджетах не появляется** (иначе
  widget-тест недетерминирован).
- Пересчёт — на rebuild (никаких `Timer`/периодических анимаций: AGENTS запрещает постоянные анимации).
  Известное ограничение: экран, открытый через границу окна, обновит подсказку только при следующей перерисовке
  (ввод/прикрепление файла). Зафиксировать в `journal/KNOWN_LIMITATIONS.md` или в doc-комментарии виджета.

### 7.4 Тексты (ARB, только ru, без латиницы)
Вставить в `lib/l10n/app_ru.arb` сразу после `generationStart` (`:1154-1157`):
```json
"generationTariffPeakHint": "Сейчас пиковый тариф {provider}: цена ×{times}.",
"@generationTariffPeakHint": { "description": "…", "placeholders": { "provider": {"type":"String"}, "times": {"type":"String"} } },
"generationTariffNextOffPeak": "Дешевле с {hour}:{minute} по местному времени.",
"@generationTariffNextOffPeak": { "description": "…", "placeholders": { "hour": {"type":"String"}, "minute": {"type":"String"} } }
```
Почему так:
- `{provider}` подставляется из `account.label` (**данные**, не литерал) ⇒ в ARB нет «DeepSeek» —
  иначе guard `test/guards/ru_strings_test.dart:15-47,137-157` упадёт: `DeepSeek` **не** в `allowedLatinTokens`.
- `{times}` — строка `'2'` (не `int`), чтобы gen-l10n не форматировал число по локали.
- `{hour}`/`{minute}` — уже дополненные до 2 знаков строки (`padLeft(2,'0')` в коде): ARB-плейсхолдеры типа
  `int` дали бы «9:0». Двоеточие внутри ARB — не литерал интерфейса в виджете.
- Время — **локальное** (`DateTime.toLocal()` от границы окна в UTC): пользователь планирует работу в своём
  поясе; подпись «по местному времени» снимает неоднозначность без названий поясов (их нельзя хардкодить).
- Никаких ¥/$/сумм: подсказка — про **относительную** цену, не про смету.

После правки ARB **обязателен** `fvm flutter gen-l10n` (`l10n.yaml:1-5`; сгенерированные
`lib/l10n/app_localizations*.dart` коммитятся).

### 7.5 Где показывать
- Файл `lib/ui/generation/generation_tariff_hint.dart` (новый): `StatelessWidget` c `ValueKey('generation-tariff-hint')`,
  принимает `(String providerLabel, String times, DateTime offPeakLocal)` и печатает **только** `Text` из ARB
  (никаких литералов: guard `ru_strings_test.dart:174-199`).
- Вставка в нижнюю панель: `lib/ui/generation/generation_screen.dart:1441-1477` — первым ребёнком `Column`
  (перед `Center(child: ConstrainedBox(... FilledButton ...))`), то есть **над кнопкой «Сгенерировать»**
  и до старта; при `_generating` ветка `:1411-1430` возвращается раньше ⇒ подсказка не мешает прогрессу.
- Условия показа (все одновременно): `_account != null`, `tariffScheduleFor(account) != null`,
  `schedule.tariffAt(now) == peak`, `canGenerate` (`:1434` — есть материал или тема), `!_generating`.
  В off-peak — **ничего** (иначе это шум; задача просит подсказку «сейчас пиковый»).
- Не гейтить через `_technicalUi` (`:125`, ADR-090): это не техническая деталь, а деньги пользователя.
- Порядок вычисления в `_buildActions`: `final now = ref.watch(clockProvider).now();` →
  `final hint = generationTariffHint(...)` (чистая функция возвращает `({String provider, String times, DateTime offPeakLocal})?`)
  → вставить виджет.

### 7.6 Тесты R8
1. `test/unit/domain/generation/tariff_window_test.dart` (новый, все моменты в UTC, TZ-независимо):
   Beijing 08:59/09:00/11:59/12:00/13:59/14:00/17:59/18:00 Mon; Sat 10:00 и Sun 10:00 → offPeak;
   `nextOffPeakStart` для 10:30 → 12:00 Beijing (= 04:00 UTC), для 16:00 → 18:00 (= 10:00 UTC), в off-peak → `null`;
   `tariffScheduleFor(openai-аккаунт)` → `null`.
2. `test/widget/generation/generation_tariff_hint_test.dart` (новый, `appWithHome` из `test/helpers/pump_app.dart:147-164`):
   - оверрайд `clockProvider` → `FixedClock(DateTime.utc(2026,12,14,2,0))` (Mon 10:00 Beijing) и аккаунт
     `testProviderAccount()` (deepseek): найден `ValueKey('generation-tariff-hint')`,
     текст = `l10nOf(tester).generationTariffPeakHint('DeepSeek', '2')` и
     `generationTariffNextOffPeak(expectedHour, expectedMinute)`, где ожидание считается в тесте как
     `DateTime.utc(2026,12,14,4).toLocal()` (не хардкодить час — тест должен проходить в любом поясе);
   - `FixedClock(DateTime.utc(2026,12,14,6,0))` (Mon 14:00 Beijing = 06:00 UTC) → подсказка есть, время 18:00 Beijing;
   - `FixedClock(DateTime.utc(2026,12,14,5,0))` (13:00 Beijing, off-peak) → подсказки **нет**
     (`findsNothing` по ключу);
   - аккаунт без известного расписания (`testProviderAccount(presetId: 'openai', id: 'openai')`,
     `test/helpers/generation_fakes.dart:118-130`) в пике → подсказки нет;
   - во время генерации (фейковый раннер, `_generating = true`) → подсказки нет.
3. Guard-прогоны (обязательны в приёмке): `test/guards/ru_strings_test.dart` (нет латиницы вне allow-list,
   нет `Text('…')` в `lib/ui`), `test/guards/architecture_test.dart` (домен без Flutter), `flutter analyze` = 0.
4. Ручная проверка текста: «Сейчас пиковый тариф DeepSeek: цена ×2.» / «Дешевле с 07:00 по местному времени.»
   (для MSK при 10:00 Beijing→12:00 Beijing нижняя граница = 07:00 MSK; в тесте — вычисляется, не литерал).

---

## 8. Порядок внедрения и приёмка (для Implementer'а)

| Шаг | Что | Проверка (команды выполняет Verifier) |
|---|---|---|
| 1 | R7-0 диагностика | `fvm flutter test test/integration/generation_p_path_audit_test.dart`; журнал содержит `FIRST_CARD`, `concurrency:` |
| 2 | R8 (домен+ARB+виджет+часы) | `fvm flutter gen-l10n`, `test/unit/domain/generation/tariff_window_test.dart`, `test/widget/generation/generation_tariff_hint_test.dart`, `test/guards/ru_strings_test.dart` |
| 3 | R7-A (аккаунт→P-путь, AIMD, изоляция юнита) | `test/unit/domain/generation/adaptive_concurrency_test.dart`, `unit_concurrency_test.dart`, `test/unit/api/generation/unit_cards_generator_aimd_test.dart`, `test/integration/generation_p_path_injection_test.dart` (S1/50 = ¥0.199770 без изменений) |
| 4 | R7-B (стриминг юнит/часть) | `test/unit/api/generation/unit_cards_generator_streaming_test.dart`, `test/unit/domain/generation/round_loop_streaming_test.dart`, `round_loop_part_streaming_test.dart`, `test/integration/generation_p_path_streaming_test.dart` |
| 5 | R7-C (насос ImageStage) | `test/integration/generation_p_path_image_overlap_test.dart`; `imageOverlap:false` = прежние цифры стенда |
| 6 | Live A/B | c ∈ {3,4,8,12} × {overlap off/on}, по 1 прогону S2-подобного fixture (≈¥0,24/прогон, бюджет ¥13); фиксировать `first_card_ms`, `wall_ms`, `llm_errors`, `cache_hit_pct`, `cost_per_accepted_cny` |

**DoD (обязательное, иначе задача не принята):**
- дефолты не меняют S1/50 (`calls=5`, `¥0.199770`) и `round_limits`/`acceptance` — регресс не допускается;
- приёмка **сериализована** (один исполнитель): `CriticStage`/`NearDuplicateCardStage`/`sink.save` не вызываются
  конкурентно (тест: одновременность приёмки = 1);
- ни один 429/5xx не теряет принятое и не помечает юнит исчерпанным (`fewFacts` false у сбойного юнита);
- `flutter analyze` = 0, `dart format` применён, guard-тесты зелёные, покрытие рукописного ≥ 80 %;
- подсказка R8: только ARB, только ru, нет латиницы вне allow-list, нет `DateTime.now()` в `lib/ui`.

---

## 9. Риски (нумерованы для журнала)

| # | Риск | Почему реален (факт) | Что делает план |
|---|---|---|---|
| R-1 | **429 при c=8–12 роняет прогон** | `cards_part_generator.dart:149-155` → `unit_cards_generator.dart:158` → прогон падает; `RetryPolicy` 4 попытки, `Retry-After>60 с` → `giveUp` (`retry_policy.dart:62-68,104-121`) | изоляция юнита + AIMD (§3.3); 401/402/413/400 по-прежнему роняют |
| R-2 | **Backoff занимает слот** | `generation_http_client.dart:86-87` ждёт внутри воркера, до 30 с | AIMD уменьшает лимит, слоты не простаивают «молча»; метрика `throttles` |
| R-3 | **Падение cache-hit от параллельности** | live: `cache_hit_pct=89,55`, 3 первых вызова из 32 стартовали в 211/220/221 мс и уже имели hit 8832 ток. (ФАКТ `calls.jsonl:1-3`) — на тёплом кэше параллельность не вредит; на холодном кэше все одновременные промахнутся | в live A/B обязательный замер `cache_hit_pct`; при просадке — ограничить c до 4–6 для первой волны |
| R-4 | **Гонки приёмки** (дубли/повреждение покрытия) | `CriticStage`/`NearDuplicateCardStage` с состоянием (`critic_stage.dart:315-325`), `sink.save` — запись в drift | приёмка через один исполнитель (очередь), сеть — параллельно; тест «одновременность приёмки = 1» |
| R-5 | **Дубли карточек** | потоковый приём не меняет карточки, но c↑ увеличивает шанс смысловых дублей между юнитами | `NearDuplicateCardStage` уже включён (`generation_p_path.dart:569-571`); `source_unit_id` назначает приложение; после A/B сверить `duplicates_removed` |
| R-6 | **ImageStage: дедуп и бюджет при чанках** | `image_stage.dart:70-81` (леджер на вызов), `:216-219` (spent на вызов) | общие `ImageIdentityLedger` + бюджет через необязательные параметры `run()` (§5) |
| R-7 | **Классификатор конкурирует с генерацией** | `image_stage_models.dart:323-327` прямо утверждает, что P8 идёт после P4 | `classifyConcurrency = 1` при перекрытии + 429 классификатора в AIMD |
| R-8 | **`critic_unreliable` в live** | `fixture5`: 2 вызова критика, breaker сработал, `critic_rejected=0` (ФАКТ) | R7-б — только латентность; дефект качества критика вынести отдельной задачей (иначе «ускорим» бесполезный критик) |
| R-9 | **Смешение величин `first_card`** | стенд меряет первый *ответ модели* (`scripted_transport.dart:145,181`), UI — первую *принятую* карточку | R7-0 добавляет `FIRST_CARD` в журнал; в отчётах различать «ответ» и «принято»; `tool/` не менять |
| R-10 | **D-005 «цен в lib нет» vs `×2`** | `generation_pricing.dart:1-8`, A2.0/D-005 | D-R8-1: множитель — отношение, не цена; при запрете — вариант B без числа (теряется требование задачи) |
| R-11 | **Часовой пояс подсказки** | тариф официально в Beijing (UTC+8), пользователь в MSK | показываем **локальное** время + подпись «по местному времени»; тесты считают ожидание из UTC (TZ-независимо) |
| R-12 | **Устаревание подсказки без таймера** | AGENTS запрещает постоянные таймеры/анимации | пересчёт на rebuild; ограничение в doc-комментарии/KNOWN_LIMITATIONS |
| R-13 | **Стоимость от «оживления» упавших юнитов** | изолированный 429 не роняет прогон ⇒ возможна лишняя волна добора (до `maxRoundsFor` ≤ 12, `round_loop.dart:347-351`) | в A/B фиксировать `rounds` и `cost_per_accepted_cny`; при росте — считать 429-волну за счёт `topUpCap` |

**Что делать нельзя (прямые запреты плана):** параллелить стадии приёмки; убирать `fewFacts=false` у сбойного
юнита; менять `kRoundMaxCardsPerRequest`/`maxCardsPerBatch` ради скорости; поднимать `classifyConcurrency`
при перекрытии; хардкодить «DeepSeek»/время/цены в виджетах; использовать `DateTime.now()` в `lib/ui`;
трогать `tool/` в рамках R7 (стенд — вход, а не объект оптимизации).
