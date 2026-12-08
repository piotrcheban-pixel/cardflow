# GH-02 — Exact Quantity: независимое ревью

**Режим:** только чтение исходников; сборки/тесты/git-команды не запускались (правила GH-02).
**Дата:** 2026-12-07.
**Вердикт:** **REJECT** — 1 blocker, 3 major. Основная линия «50 → ровно 50» на уровне домена
работает, но в production-конфигурации с P7 (`planStore` подключён всегда) новый путь
перераспределения квоты может **уронить прогон** на checkpoint и оставить его нерезюмируемым.

---

## 1. Итог

| # | Находка | Тяжесть | Ключевые точки |
|---|---|---|---|
| B1 | Перераспределение квоты может дать `acceptedByUnit > quotaTarget`; `saveRoundCheckpoint` бросает `ArgumentError`, прогон падает, snapshot становится нерезюмируемым | **blocker** | `round_loop.dart:1302-1351`, `:893-913`; `generation_p_path.dart:525`, `:1964-1969`; `drift_generation_plan_store.dart:533-541`; `round_loop.dart:664-679` |
| M1 | Любой `shortfall_reason` (`duplicates`, `outOfScope`) схлопывается в `fewFacts` → юнит помечается исчерпанным, квота перераспределяется, отчёт говорит `exhaustedMaterial`; причина модели теряется | **major** | `unit_cards_generator.dart:224`; `prompt_only_cards_generator.dart:114`; `round_loop.dart:1302-1314`; `generation_p_path.dart:1821-1825` |
| M2 | Первая волна с нулём карточек без `fewFacts` останавливает цикл **после одной** волны; `noProgress` без отказов выдаётся за `exhaustedMaterial`; ADR обещает две волны | **major** | `round_loop.dart:526-542`; `round_result.dart:14-17`; `generation_p_path.dart:1798-1801`; `ADR-084:38-40` |
| M3 | `materialCapacity < requested` перекрывает явную причину `roundsExhausted`/`truncated` в сводке предпросмотра → «в материале меньше фактов»; ровно та подмена, которую GH-02 должен был убрать | **major** | `generation_p_path.dart:585`; `generation_result_summary.dart:129-141`; ARB `generationResultSummaryFewFacts` (`app_ru.arb:2226`) |
| m1 | Мёртвые «предохранители»: `maxGeneratorCallsPerWave`, `maxRedistributionsPerWave`, `maxExpandedRetriesPerUnitPerEpisode` нигде не применяются; при repair волна может сделать 5 вызовов, а тест «ограничены четырьмя» проверяет лишь один сценарий | minor | `round_loop.dart:300-306`; `round_loop_test.dart:443-478` |
| m2 | Стоимость: `requestNextFor` просит не меньше остатка, поэтому `topUpPerRoundCapFor` больше не является жёстким пределом; тест фиксирует 167 запрошенных карточек на заказ 50; реальный `UnitCardsGenerator` вдобавок может сделать много последовательных частей без объявленного `shortfall` | minor | `round_loop.dart:378-395`; `round_loop_exact_quantity_test.dart:132-137`; `unit_cards_generator.dart:206-229` |
| m3 | Документация: шапка `round_loop.dart` утверждает, что добор ограничен cap (уже неверно), ссылается на несуществующий `maxRounds`; doc `noProgress` не соответствует коду; `docs/analysis/generation-baseline.md` всё ещё говорит `maxRounds = 2` | minor | `round_loop.dart:1-7`; `round_result.dart:14-17`; `docs/analysis/generation-baseline.md:341-349` |
| m4 | `materialCapacity` не заполняется на resume (`report` после resume теряет строку «материала примерно на M»); ADR-084 п.2.1 говорит, что отчёт получает его | minor | `generation_p_path.dart:1116-1128` (нет `materialCapacity`) vs `:585` |
| m5 | `ShortfallKind.roundsExhausted` добавлен в `GenerationLedger`-приоритет, но production-код нигде не вызывает `markCause(roundsExhausted)`; приоритет и `GenerationLedger.shortfall` для него не тестируются | minor | `generation_ledger.dart:62`, `:319-336`; `generation_ledger_test.dart:46-72` |
| m6 | Нет end-to-end теста на проброс `truncatedChunks/salvagedCards` из part → UnitReply → RoundResult → RunResult; нет теста частичного ответа prompt-only; проверки salvage — только на уровне сервиса | minor (test gap) | `unit_cards_generator.dart:219-244`; `prompt_only_cards_generator.dart:108-132`; `round_loop.dart:953-954`, `:1404-1405`; `generation_p_path.dart:1780-1781` |
| m7 | Остаются residual-пункты аудита: F9 (карточки сверх `requested` молча отбрасываются) и F11 (partial с долгом терминален, «Продолжить» не работает) | minor / known | `round_loop.dart:1011-1069`; `generation_p_path.dart:594-595`; `drift_generation_plan_store.dart:441-485`; `generation_plan_snapshot.dart:198-202` |

---

## 2. Что действительно выполнено (проверено по коду и тестам)

- **`requestNextFor` больше не просит меньше долга.** `max(remaining, min(ceil(remaining/rate), cap))`
  (`round_loop.dart:378-395`) — свойство закреплено тестом
  `round_loop_exact_quantity_test.dart:140-159` (было бы красно на старом `40` при `remaining=50`,
  зафиксированном аудитом `GH-02_AUDIT.md` F3).
- **`maxRounds` — масштабируемый предохранитель**, а не жёсткие 2 волны:
  `max(4, min(12, ceil(planned/15)+2))` (`round_loop.dart:293-297`, `:465`). На N=50 при yield 0.3
  цикл закрывает 50 ровно за 4 волны (`round_loop_exact_quantity_test.dart:118-138`;
  `round_loop_test.dart:214-238`). Тест 1 на старом коде дал бы 27/50.
- **Частичный ответ без `shortfall` больше не обрывает остаток квоты**:
  `remaining -= produced < part ? produced : part; break` только при `produced == 0` или явном
  `shortfall` (`unit_cards_generator.dart:206-229`; `prompt_only_cards_generator.dart:98-119`).
  Это подтверждено интеграционным тестом с реальным `UnitCardsGenerator`:
  `_FakeUnitCaller(cardsPerRequest: 1, stopAfter: 5)` → принято ровно 5
  (`test/integration/generation_p_path_test.dart:152-186`). На старом `break` принято было бы 1.
- **`fewFacts`-частичная выдача теперь доходит до исчерпания/перераспределения**:
  `_updateStreaks` (`round_loop.dart:1290-1320`) и `_exhaustUnits` (`:1322-1351`);
  тесты `round_loop_exact_quantity_test.dart:161-192`, `:194-222`;
  `round_loop_test.dart:366-405`, `:541-570`.
- **`noProgress` — отдельная причина остановки** (не `maxRounds`); тесты
  `round_loop_exact_quantity_test.dart:224-249`, `round_loop_test.dart:331-364`, `:509-537`.
- **`roundsExhausted` появился в `ShortfallKind`**, UI-строка есть
  (`generation_ledger.dart:38-66`; `generation_preview_screen.dart:1750-1761`;
  ARB `generationShortfallRoundsExhausted:1458`). Интеграционный тест «медленная модель»
  получает `roundsExhausted` и **не** получает `exhaustedMaterial`
  (`test/integration/generation_p_path_test.dart:188-225`) — это поведение на старом коде
  не выполнялось (`requestedCards` был 0, причина была `exhaustedMaterial`).
- **Диалог недобора оживлён по данным:** `_buildRunResult` передаёт
  `requestedCardsOverride`/`achievableCardsOverride` (`generation_p_path.dart:1741-1783`),
  getters учитывают их (`generation_run.dart:470-481`), экран проверяет
  `result.requestedCards` (`generation_screen.dart:1118-1163`). Интеграционный тест проверяет
  `result.requestedCards == 50` и `achievableCards == 50`
  (`test/integration/generation_p_path_test.dart:208-224`).
- **`truncated/salvaged` протянуты по цепочке** (проверено чтением кода):
  `CardsPartResult.truncated/salvagedCards` (`cards_part_generator.dart:37-66`, `:135-142`) →
  `UnitReply` (`round_loop.dart:135-159`) → `state` (`:952-954`) → `GenerationRoundResult`
  (`round_result.dart:109-110`, `:219-223`) → `GenerationRunResult`
  (`generation_p_path.dart:1780-1781`). End-to-end теста на это нет (m6).
- **Инвариант Σremaining не сломан:** `QuotaLedger.recordAccepted`/`exhaust`
  (`quota_ledger.dart:124-174`) сохраняют сумму; тесты
  `quota_ledger_test.dart:75-149`. Ошибок в арифметике не найдено.
- **Зацикливания нет:** внешний цикл ограничен `maxRounds` (`round_loop.dart:480-483`), внутренний
  цикл частей завершается при `produced == 0`/`shortfall`/уменьшении `remaining`
  (`unit_cards_generator.dart:206-229`). Бесконечности нет; стоимость — см. m2.

---

## 3. B1 (blocker): перераспределение квоты нарушает P7-контракт

### 3.1. Цепочка

1. Новая логика считает **частичную** выдачу с `fewFacts` исчерпанием:
   `_updateStreaks` (`round_loop.dart:1302-1314`) после повтора выставляет `streak >= 2` и
   `_exhaustUnits` (`:1322-1351`) переносит положительный остаток юнита.
2. Получатели в `QuotaLedger.exhaust` — **активные** юниты по `activeTargetByUnit > 0`
   (`quota_ledger.dart:143-174`), а `activeTarget` не уменьшается при приёме карточек. Поэтому
   получателем может стать юнит, который **уже принял всю свою исходную квоту**.
3. `_processReply` ограничивает приём только `ledger.remainingByUnit` и глобальным
   `state.accepted < quotas.plannedCards` (`round_loop.dart:1011-1069`); исходной `quota` юнита он
   не проверяет. Перераспределённые карточки принимаются сверх target.
4. Production всегда передаёт `onCheckpoint` (`generation_p_path.dart:525`;
   `_PlanPersistence.saveCheckpoint` `:1964-1969`). `_emitCheckpoint` отправляет **кумулятивный**
   `acceptedByUnit` (`round_loop.dart:893-913`).
5. `DriftGenerationPlanStore._writeRoundState` явно запрещает `accepted > quotaTarget`:
   `drift_generation_plan_store.dart:533-541`; `saveRoundCheckpoint` (`:416-432`) это исключение
   не ловит, `_emitCheckpoint` (`round_loop.dart:885`) — тоже. Исключение доходит до
   `GenerationPPathRunner.run` и прогон завершается ошибкой.
6. Принятые карточки к этому моменту уже записаны (`saveAccepted`,
   `drift_generation_plan_store.dart:150-299`; проверки `accepted > target` там нет), поэтому в БД
   остаются `quotaDone > quotaTarget`. `GenerationRoundLoop._validateResume`
   (`round_loop.dart:664-679`) на resume бросает `ArgumentError` «Принято больше квоты юнита …».
   `_finishPlanBestEffort` не достигается; job остаётся `running` (или уходит в фатальную ошибку),
   а «Продолжить» не работает.

### 3.2. Почему это не гипотеза, а конкретный сценарий

- Старый доменный тест **прямо фиксирует** превышение target:
  `round_loop_test.dart:366-405` — квоты `a=30, b=20` (`:381`), ожидание
  `acceptedByUnit['b'] == 50` (`:398`). P7-store такое значение принимает только до проверки
  `:533-541`, после чего бросает.
- Новый exact-тест создаёт ровно ту же ситуацию: квоты `a=20, b=30`
  (`round_loop_exact_quantity_test.dart:211`), A отдаёт 5+3, B забирает остаток A (12) и получает
  `acceptedByUnit['b'] = 42 > 30`; тест проверяет только сумму 50 (`:216-221`) и не подключает
  `onCheckpoint`.
- ADR-068:198-200 прямо говорит: «`accepted > quotaTarget` там запрещён». ADR-084 при этом
  добавляет перераспределение квоты, но не меняет P7-контракт и не упоминает конфликт.
- Production-проводка `planStore` — не тестовый шов:
  `lib/ui/state/app_providers.dart:497-538` (`generationRunnerProvider`/`generationPPathProvider`
  всегда передают `generationPlanStoreProvider`).

### 3.3. Почему тесты этого не ловят

- `generation_p_path_test.dart:63-67, 161-165, 190-196` создаёт `GenerationPPathRunner` **без**
  `planStore`; P7-checkpoint там отсутствует.
- `generation_p_path_wiring_test.dart:100-112` использует `planStore`, но сценарий не доходит до
  перераспределения (первая волна отдаёт 1 карточку, дальше 0 без `fewFacts`).
- `generation_plan_production_resume_test` работает с планом, но без `fewFacts`/redistribution.
- `drift_generation_plan_store_test.dart:1013-1063` проверяет checkpoint только с
  `acceptedByUnit` внутри target.
- Точный тест «сухой юнит» (`round_loop_exact_quantity_test.dart:194-222`) не передаёт
  `onCheckpoint`; если добавить туда sink, повторяющий проверку `:533-541`, тест упадёт.

### 3.4. Что нужно исправить

- Либо перераспределять только в юниты с положительным **remaining** (тогда `accepted` не превысит
  исходный target, P7 остаётся в силе; но при полном получателе exact quantity может не закрыться).
- Либо разрешить «рост» target в P7: обновлять `quota_target` при перераспределении и
  согласовать это с `saveAccepted`, checkpoint, snapshot и `_validateResume` (ADR-068 §7),
  чтобы resume не отвергал собственный прогон.
- В любом варианте — интеграционный тест с реальным `DriftGenerationPlanStore`, dry-юнитом и
  `fewFacts`, где после прогона `acceptedByUnit[unit] <= quotaTarget` (или target обновлён) и
  `loadSnapshot/resume` не бросает.

---

## 4. Major-находки

### M1. `duplicates`/`outOfScope` превращаются в «материал исчерпан»

`ShortfallReason` различает `fewFacts`, `duplicates`, `outOfScope`
(`shortfall_reason.dart:10-18`), но генератор складывает **любую** причину в boolean
`fewFacts`:

- `unit_cards_generator.dart:224`: `fewFacts = fewFacts || result.shortfall != null`;
- `prompt_only_cards_generator.dart:114`: то же.

Далее `_updateStreaks` (`round_loop.dart:1302-1314`) трактует этот boolean как исчерпание
материала: после двух недодач помечает юнит `exhausted`, `_exhaustUnits` переносит квоту
(`:1322-1351`), а `_shortfallOf` при остановке `exhaustedMaterial` пишет
`ShortfallKind.exhaustedMaterial` (`generation_p_path.dart:1821-1825`). Информация о
`duplicates`/`outOfScope` никуда не доходит. ADR-084:42 говорит именно про `fewFacts`, но код
срабатывает на любую причину. Тест на `duplicates`/`outOfScope` в цикле отсутствует (парсинг
причин есть только в `card_schema_test.dart`).

Следствие: юнит, у которого модель сказала «дубли/вне темы», получает статус «материал
исчерпан» и лишается квоты; отчёт и UI называют причину, которой модель не называла.
Это прямо противоречит критерию «причина не подменяется».

### M2. Первая волна с нулём карточек: остановка после одной волны и ложная причина

`_execute` (`round_loop.dart:526-542`) считает волну «прогрессом» только если принятые
карточки > 0 или есть produced/детерминированные/перераспределение/исчерпание/очередь починки.
Если генератор вернул **0 карточек** без `fewFacts` (валидный пустой `cards`), то:

- `acceptedProgress == false`, `materialProgress == false`;
- `stop = RoundStopReason.noProgress` уже после **первой** волны (`round_loop.dart:541`);
- `_stopReasonOf` при пустом `rejectedByReason` выдаёт `ReplenishStopReason.exhaustedMaterial`
  (`generation_p_path.dart:1798-1801`);
- `_shortfallOf` — `ShortfallKind.exhaustedMaterial` (`:1821-1823`);
- сводка — `GenerationResultSummary.outcome.fewFacts` («в материале меньше фактов»,
  `generation_result_summary.dart:78-79`, ARB `:2226`).

Это противоречит заявленному правилу «две волны без принятых карточек — остановка»
(ADR-084:38-40; комментарий `round_loop.dart:521-525`) и аудиту F2: старый цикл гарантированно
делал вторую волну (maxRounds=2), новый — нет. Для транзиентного пустого ответа модели это
регрессия: accepted < requested при не-maxRounds и без доказанного исчерпания материала.
Теста на такую волну нет: `round_loop_exact_quantity_test.dart:224-249` для второй волны
специально возвращает 50 **отклонённых** карточек (materialProgress=true), а
`generation_p_path_wiring_test.dart:100-112` — 1 принятую в первой волне.

Дополнительно: юнит, который стабильно возвращает 0 без `fewFacts`, вообще не попадает в
`_updateStreaks`-исчерпание; его квота остаётся «активной» и запрашивается каждую волну, пока
другие юниты дают прогресс, а затем `maxRounds`/`noProgress` закрывает прогон с недобором.
Это второй способ получить accepted < requested при живом материале.

### M3. Сводка предпросмотра подменяет причину через `materialCapacity`

GH-02 начал передавать `materialCapacity: quotaPlan.estimatedCapacity`
(`generation_p_path.dart:585`). `GenerationResultSummary._materialLimited`
(`generation_result_summary.dart:129-141`) возвращает `true`, если
`report.materialCapacity < requested`, **не проверяя явные причины**. Поэтому для заказа 50,
оценки ёмкости 40 и остановки `roundsExhausted` (или `truncated`) итогом сводки станет
`GenerationResultOutcome.fewFacts` — «в материале меньше фактов, чем нужно»
(ARB `app_ru.arb:2226`), хотя `report.shortfallReasons` содержит `rounds_exhausted`.
Это ровно та подмена причины, которую GH-02 должен был убрать; отчёт под сводкой показывает
`rounds_exhausted`, то есть пользователь видит два противоречащих сообщения.

`estimatedCapacity` — по определению «только UI, не предел» (`quota_planner.dart:1-12`,
`generation_p_path.dart:585`; `GH-02_AUDIT.md` §5 K6), а не доказательство исчерпания. Интеграционный тест
`generation_p_path_test.dart:188-225` проверяет только `report.shortfallReasons`, но не
`GenerationResultSummary`; в `test/unit/domain/generation/generation_result_summary_test.dart`
ветка `capacity < requested` не покрыта вообще.

---

## 5. Прочие замечания (minor/notes)

1. **Документация не соответствует коду.** Шапка `round_loop.dart:3-7` утверждает «добор
   ограничен `topUpPerRoundCapFor`» (теперь `max(remaining, …)` — cap не предел) и ссылается
   на несуществующий `GenerationRoundLoop.maxRounds`. `RoundStopReason.noProgress` doc
   (`round_result.dart:14-17`) говорит «причина — отказы/исчерпание», хотя noProgress бывает
   без отказов и без доказанного исчерпания (M2). `docs/analysis/generation-baseline.md:341-349`
   всё ещё описывает `maxRounds = 2`.
2. **Мёртвые константы-предохранители.** `maxExpandedRetriesPerUnitPerEpisode`,
   `maxRedistributionsPerWave`, `maxGeneratorCallsPerWave` (`round_loop.dart:300-306`) нигде не
   читаются, кроме тестового assertion на один сценарий
   (`round_loop_test.dart:468`). Фактически волна может сделать initial + expanded +
   redistribution + second expanded + repair = 5 вызовов; тест «ограничены четырьмя» это не
   проверяет. Название теста вводит в заблуждение.
3. **Стоимость/дороговизна.** `requestNextFor` по построению просит не меньше остатка, поэтому
   тест GH-02 фиксирует 167 запрошенных карточек на 50 (`round_loop_exact_quantity_test.dart:132-137`,
   `round_loop_test.dart:226-237`). Это осознанная плата за точность, но в ADR/документации нет
   предупреждения о кратности; `topUpPerRoundCap` в шапке назван пределом, которым не является.
   В реальном `UnitCardsGenerator` внутренний цикл частей не ограничен числом вызовов
   (`unit_cards_generator.dart:206-229`): модель, отдающая 30 % от каждой части без
   `shortfall`, заставит делать десятки последовательных HTTP-вызовов на юнит в одной волне.
4. **`materialCapacity` не заполняется на resume** (`generation_p_path.dart:1116-1128`), хотя
   ADR-084 п.2.1 говорит, что отчёт его получает; после resume предпросмотр теряет строку
   «материала примерно на M».
5. **`roundsExhausted` в `GenerationLedger` — мёртвый приоритет:** production нигде не вызывает
   `markCause(ShortfallKind.roundsExhausted)`; P-путь использует `_shortfallOf`, а не ledger.
   Тест проверяет только состав wire-имён (`generation_ledger_test.dart:46-72`), не приоритет;
   комментарий «как в TASK.txt» теперь неточен — в `TASK.txt` этого значения нет.
6. **Нет end-to-end теста на truncated/salvaged.** Код протянут (см. §2), но проверки salvage
   есть только на уровне `CardGenerationService` (`generation_truncation_task04_test.dart:75-137`),
   а сценария «ответ с 7 спасёнными из 15 → `truncatedChunks==1`, `salvagedCards==7`, добор
   закрывает остаток» нет. Ветка `_shortfallOf` `truncated` (`generation_p_path.dart:1827-1829`)
   не покрыта.
7. **Prompt-only частичный ответ не тестируется.** Новый цикл в
   `prompt_only_cards_generator.dart:98-119` симметричен `UnitCardsGenerator`, но prompt-only
   тесты (`generation_p_path_wiring_test.dart:114-137`) используют fake caller, отдающий ровно
   `limit`; частичный ответ/несколько частей не проверяются.
8. **F9/F11 (residual аудита).** Карточки сверх `requested` по-прежнему молча отбрасываются
   (`round_loop.dart:1011-1069`): не считаются ни отказом, ни вкладом в долг другого юнита.
   Partial с остатком по-прежнему терминален: `_finishPlanBestEffort` закрывает план
   (`generation_p_path.dart:594-595`), а `isResumable` требует `running`
   (`generation_plan_snapshot.dart:198-202`). ADR-084 «Ограничения» этого не упоминает;
   если это сознательно вне GH-02 — нужно записать в known limitations.
9. **Мелочи тестов:** заголовок `round_loop_test.dart:332` всё ещё говорит `maxRounds`, хотя
   ожидание — `noProgress` (`:358`); тест `maxRoundsFor` проверяет только границы, не точную
   формулу (`round_loop_exact_quantity_test.dart:251-260`); `15` в `maxRoundsFor` — магическое
   число, дублирующее `kRoundMaxCardsPerRequest` из API-слоя.

---

## 6. Качество тестов

**Что хорошо.** Новые тесты поведенческие, а не «на константы»: exact-тест 50→50 с yield 0.3,
property-тест `requestNextFor ≥ remaining`, частичный/fewFacts/перераспределение, noProgress,
scale `maxRounds`; интеграционные — реальный генератор с частичными ответами и `roundsExhausted`
вместо `exhaustedMaterial`. По старому коду они бы падали:

- exact-тест 1: старые 2 волны → 27/50, а не 50 (`round_loop.dart:465` сейчас, аудит F2 — 2);
- property-тест: старый `requestNextFor(remaining:50, planned:50)` → 40 < 50 (аудит F3);
- partial-fewFacts: старый сброс серии при карточках → другие запросы/волны;
- dry-юнит: старый redistribution только при 0 карточках → не 50 за 1 волну;
- noProgress: старый → `maxRounds`, а не `noProgress`;
- интеграционный `cardsPerRequest:1, stopAfter:5`: старый `break` на первой неполной части → 1,
  а не 5;
- интеграционный «медленная модель»: старый `requestedCards == 0`, причина `exhaustedMaterial`.

**Что не покрыто (существенно).**

1. **P7 + redistribution** — из-за этого blocker B1 не виден ни одному тесту.
2. **Первая волна с 0 карточек** (M2) — нет ни одного теста; существующие сценарии
   специально дают material progress, чтобы дожить до второй волны.
3. **`duplicates`/`outOfScope`** (M1) — нет теста, что они не должны называться
   `exhaustedMaterial`/исчерпанием.
4. **`GenerationResultSummary` + `materialCapacity < requested`** (M3) — нет теста.
5. **truncated/salvaged end-to-end**, **prompt-only part loop** (m6/m7).
6. **Реальный `UnitCardsGenerator` + sub-1 yield до 50** — интеграционный «50 карточек» идёт с
   yield 1.0 (`generation_p_path_test.dart:58-150`), а «медленная модель» использует
   инжектированный генератор (`:188-225`). Точный 50→50 с production-генератором и моделью,
   отдающей, например, 50–70 %, не проверен; unit-тест с `_factorReply` обходит внутренний
   part-loop. Это важно и для стоимости (m2).

**Старые тесты не ослаблены.** В просмотренных изменённых файлах не найдено удалённых
утверждений; `requestNextFor` усилен (40→50), stopReason-ожидания приведены к новой семантике
(`maxRounds`→`noProgress`/`exhaustedMaterial`), что обосновано кодом; заголовки местами
остались старыми (`round_loop_test.dart:332`). Отдельно отмечу: тест `round_loop_test.dart:366-405`
закрепляет `acceptedByUnit > quotaTarget`, что противоречит P7-контракту (B1) — это не
ослабление, а незамеченный cross-layer конфликт.

**Полный прогон не проверялся** (read-only, тесты/сборки запрещены); утверждения о «1533 + 335
зелёных» из task board кодом не подтверждаются и не опровергаются. Но даже зелёный suite не
проверяет B1/M2/M3, поэтому он не является доказательством production-контракта.

---

## 7. Итоговая оценка контракта GH-02

| Контракт | Вердикт |
|---|---|
| «При пригодном материале — ровно N или partial с машинно-доказанной причиной» | **не выполнен в production** из-за B1; в домене — работает для равномерного yield |
| «`requestNextFor` не меньше остатка» | **выполнен**, тест есть |
| «`maxRounds` — предохранитель, причина `roundsExhausted` не маскируется» | **выполнен для maxRounds** (тест), но **не для noProgress** (M2) и **перекрывается сводкой** при `capacity < requested` (M3) |
| «Причина модели не подменяется» | **не выполнен** для `duplicates`/`outOfScope` (M1); сводка подменяет `roundsExhausted`/`truncated` (M3) |
| «Resume/P7 не сломаны» | **сломан** для перераспределения (B1): checkpoint бросает, resume отвергает snapshot |
| «Диалог недобора жив» | **выполнен** по данным/коду; widget-тест P-пути отсутствует, но интеграционный тест подтверждает поля |
| «Тесты падали бы на старом коде» | для новых ключевых тестов — **да** (см. §6); покрытие дыр — нет |
| «Ограничения задокументированы честно» | **частично**: ADR-084 честно называет часть ограничений, но не упоминает P7-конфликт, стоимость/кратность запросов, F9/F11; шапка `round_loop.dart` вводит в заблуждение |

**Рекомендация:** не принимать GH-02 как готовый. Сначала устранить B1 (согласовать
перераспределение с P7 `quotaTarget` или ограничить его remaining), затем M1–M3 и добавить
тесты из §6; после этого — повторная полная регрессия.

---

## 8. Проверенные `file:line` (основное)

- `orchestration/audit/GH-02_AUDIT.md` (F1–F14) — весь;
- `docs/decisions/ADR-084-generation-harness-exact-contracts.md:34-53, 106-127`;
- `docs/decisions/ADR-068-generation-plan-persistence-p7.md:165-205`;
- `docs/analysis/generation-baseline.md:341-349`;
- `lib/domain/generation/acceptance/round_loop.dart:1-7, 229-306, 369-395, 463-547,
  664-679, 731-913, 963-1079, 1290-1351, 1353-1416, 1432-1488`;
- `lib/domain/generation/acceptance/round_result.dart:1-24, 27-71, 74-223`;
- `lib/domain/generation/acceptance/quota_ledger.dart:20-236`;
- `lib/domain/generation/acceptance/quota_contract.dart:15-144`;
- `lib/domain/generation/acceptance/pipeline.dart:125-231`;
- `lib/domain/generation/acceptance/critic_stage.dart:320-529`;
- `lib/api/generation/generation_p_path.dart:249-614, 716-869, 877-1155, 1668-1835,
  1927-1970`;
- `lib/api/generation/unit_cards_generator.dart:112-249`;
- `lib/api/generation/prompt_only_cards_generator.dart:73-138`;
- `lib/api/generation/cards_part_generator.dart:37-151`;
- `lib/api/generation/card_generation_service.dart:248-321`;
- `lib/domain/generation/generation_run.dart:261-308, 461-482`;
- `lib/domain/generation/generation_ledger.dart:38-82, 130-336`;
- `lib/domain/generation/generation_report.dart:150-209, 514-524`;
- `lib/domain/generation/completion_verdict.dart:90-148`;
- `lib/domain/generation/generation_result_summary.dart:55-141`;
- `lib/domain/generation/persistence/generation_plan_snapshot.dart:148-202`;
- `lib/data/generation/drift_generation_plan_store.dart:150-299, 362-492, 495-582`;
- `lib/ui/state/app_providers.dart:497-538`;
- `lib/ui/generation/generation_screen.dart:1112-1163`;
- `lib/ui/generation/generation_preview_screen.dart:740-813, 1749-1837`;
- `test/unit/domain/generation/acceptance/round_loop_exact_quantity_test.dart:112-261`;
- `test/unit/domain/generation/acceptance/round_loop_test.dart:159-238, 331-478, 480-538,
  541-626, 646-723, 766-833`;
- `test/unit/domain/generation/acceptance/round_loop_resume_test.dart:245-380, 598-712`;
- `test/unit/domain/generation/acceptance/quota_ledger_test.dart:75-150`;
- `test/unit/domain/generation/acceptance/round_loop_critic_test.dart:124-362`;
- `test/integration/generation_p_path_test.dart:58-186, 188-225`;
- `test/integration/generation_p_path_wiring_test.dart:100-137`;
- `test/unit/data/generation/drift_generation_plan_store_test.dart:1013-1063`;
- `test/widget/generation/generation_screen_test.dart:1552-1663`;
- `test/widget/generation/generation_result_summary_test.dart:197-231`;
- `test/unit/domain/generation/generation_ledger_test.dart:46-72`;
- `test/unit/api/generation/unit_cards_generator_concurrency_test.dart:19-71`.
